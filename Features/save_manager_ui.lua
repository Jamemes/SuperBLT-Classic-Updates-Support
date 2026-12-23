-- Unified SuperBLT-CUS Save Manager.
-- Native PAYDAY 2 menu node: progress slots, native save imports and local backups.

local SAVE_MANAGER_NODE = "sblt_cus_save_manager"

local external_slot_names = {
	[98] = "Vanilla",
	[97] = "Tournament",
	[37] = "Update 37.1",
	[69] = "Update 69",
	[76] = "Update 76",
	[77] = "Restoration Mod",
	[24] = "Original Pack",
	[26] = "Classic Heisting",
	[21] = "Eclipse",
	[96] = "VR Beta",
	[12] = "VR Settings",
	[11] = "Update 24.2",
	[0] = "Vanilla Settings"
}

local function loc(key, macros)
	return managers.localization:text(key, macros)
end

local function log_manager(message, is_error)
	if BLT and BLT.Log and LogLevel then
		BLT:Log(is_error and LogLevel.ERROR or LogLevel.INFO, "[SBLT CUS Save Manager] " .. tostring(message))
	end
end

local function refresh_manager_component()
	local component_manager = managers and managers.menu_component
	if not component_manager then return false end
	local getter = component_manager.open_sblt_cus_save_manager_gui
	if type(getter) ~= "function" then return false end
	local ok, component = pcall(getter, component_manager)
	if ok and component and type(component.refresh) == "function" then
		pcall(component.refresh, component)
		return true
	end
	return false
end

function SavefileManager:_save_manager_refresh()
	refresh_manager_component()
end

local function slot_has_data(data)
	return type(data) == "table" and table.size(data) > 0
end

local function external_slot_exists(slot_data)
	if slot_data == true then
		return true
	end
	if type(slot_data) == "table" then
		return slot_data.status ~= "FILE_NOT_FOUND" and slot_data.status ~= "NO_RESULT"
	end
	return false
end

function SavefileManager:_save_manager_scan_sources()
	if self._save_manager_scan_loading then
		return
	end

	self._save_manager_scan_loading = true
	self._save_manager_sources = nil
	self._save_manager_scan_error = nil

	local function finish(result_data, error_text)
		self._save_manager_scan_loading = nil
		self._save_manager_sources = type(result_data) == "table" and result_data or {}
		self._save_manager_scan_error = error_text
		self:_save_manager_refresh()
	end

	if type(SaveGameManager) == "userdata" then
		local min_slot = tonumber(self.MIN_SLOT) or 0
		local max_slot = tonumber(self.MAX_SLOT) or 99
		local ok, error_text = pcall(function()
			SaveGameManager:iterate_savegame_slots({
				queued_in_save_manager = true,
				task_type = 6,
				save_system = self.SAVE_SYSTEM,
				first_slot = min_slot,
				last_slot = max_slot
			}, function(_, result_data)
				finish(result_data or {})
			end)
		end)
		if not ok then
			finish({}, error_text)
		end
	elseif type(NewSave) == "userdata" then
		local result_data = {}
		local ok, error_text = pcall(function()
			table.insert(self._task_queue, SavefileTaskHandler:new(
				NewSave:all_slots({save_system = self.SAVE_SYSTEM}),
				1,
				function(slot)
					result_data[slot] = true
				end,
				function()
					finish(result_data)
				end
			))
		end)
		if not ok then
			finish({}, error_text)
		end
	else
		finish({}, "No supported native save enumeration API")
	end
end

function SavefileManager:_save_manager_open_fallback()
	local buttons = {}
	local error_status = self._save_manager_error_status
	local retry_slot = self._save_manager_retry_slot

	if error_status then
		table.insert(buttons, {
			text = loc("sblt_cus_save_manager_retry"),
			callback_func = function()
				self:_load(retry_slot)
			end
		})
	end
	if type(self.show_local_periodic_backup_menu) == "function" then
		table.insert(buttons, {
			text = loc("sblt_cus_save_manager_open_backups"),
			callback_func = function()
				self:show_local_periodic_backup_menu(function()
					self:_save_manager_open_fallback()
				end)
			end
		})
	end
	table.insert(buttons, {
		text = loc("sblt_cus_continue_fresh"),
		callback_func = function()
			self:_confirm_continue_without_loading_save(error_status, retry_slot)
		end
	})
	table.insert(buttons, {
		text = loc("sblt_cus_quit_game"),
		callback_func = function()
			if setup and type(setup.quit) == "function" then
				setup:quit()
			elseif MenuCallbackHandler and MenuCallbackHandler._dialog_quit_yes then
				MenuCallbackHandler:_dialog_quit_yes()
			end
		end
	})
	table.insert(buttons, {
		text = loc("dialog_ok"),
		cancel_button = true
	})

	managers.system_menu:show_buttons({
		title = loc("sblt_cus_save_manager_title"),
		text = loc("sblt_cus_save_manager_fallback_text", {STATUS = tostring(error_status or "N/A")}),
		focus_button = 1,
		button_list = buttons
	})
end

function SavefileManager:show_save_manager(options)
	options = options or {}
	if _G.LuaNetworking and _G.LuaNetworking:IsMultiplayer() then
		managers.system_menu:show({
			title = loc("sblt_cus_save_manager_title"),
			text = loc("sblt_cus_forbid_in_lobby"),
			button_list = {{text = loc("dialog_ok")}}
		})
		return
	end

	if options.target_slot then
		self._save_manager_target_slot = tonumber(options.target_slot)
	end
	if options.error_status then
		self._save_manager_error_status = tostring(options.error_status)
		self._save_manager_retry_slot = options.retry_slot
		self._save_manager_error_detail = options.error_detail
	elseif options.clear_error then
		self._save_manager_error_status = nil
		self._save_manager_retry_slot = nil
		self._save_manager_error_detail = nil
	end

	if options.refresh or not self._save_manager_sources then
		self:_save_manager_scan_sources()
	end

	local function open_native_manager()
		local ok, error_text = pcall(function()
			if not managers or not managers.menu or type(managers.menu.open_node) ~= "function" then
				error("MenuManager:open_node is unavailable")
			end
			if not managers.menu:is_active() then
				error("MenuManager is not active; no menu tree is available")
			end
			local active = managers.menu:active_menu()
			if not active then
				error("MenuManager has no active menu tree")
			end
			local active_node = active.logic and active.logic:selected_node()
			local is_open = active_node and active_node:parameters() and active_node:parameters().name == SAVE_MANAGER_NODE
			if is_open then
				refresh_manager_component()
			else
				managers.menu:open_node(SAVE_MANAGER_NODE)
			end
		end)
		if not ok then
			log_manager("could not open native manager menu: " .. tostring(error_text), true)
			self:_save_manager_open_fallback()
		end
	end

	-- During startup, the title screen has not opened menu_main yet. The
	-- version-mismatch path intentionally leaves progress_loaded false, so the
	-- title screen would otherwise wait forever. Switch to menu_main first,
	-- then open the custom node after MenuMainState has created the menu tree.
	local state_machine = rawget(_G, "game_state_machine")
	local state_name
	if state_machine then
		local state_ok, current_name = pcall(function()
			return state_machine:current_state_name()
		end)
		if state_ok then
			state_name = current_name
		end
	end

	local menu_active = false
	pcall(function()
		menu_active = managers.menu and managers.menu:is_active() and managers.menu:active_menu() ~= nil or false
	end)

	if state_name == "menu_titlescreen" or (state_name == "menu_main" and not menu_active) then
		if self._save_manager_startup_opening then
			return
		end
		self._save_manager_startup_opening = true
		self._save_manager_startup_transition_requested = nil

		local attempts = 0
		local delayed_id = "SBLT_CUS_SaveManager.OpenAfterTitleScreen"
		local function try_open_after_title_screen()
			attempts = attempts + 1
			local machine = rawget(_G, "game_state_machine")
			local current_state
			if machine then
				local state_ok, name = pcall(function()
					return machine:current_state_name()
				end)
				if state_ok then
					current_state = name
				end
			end

			if current_state == "menu_titlescreen" and not self._save_manager_startup_transition_requested then
				self._save_manager_startup_transition_requested = true
				local transition_ok, transition_error = pcall(function()
					machine:change_state_by_name("menu_main")
				end)
				if not transition_ok then
					log_manager("could not leave title screen: " .. tostring(transition_error), true)
				end
			end

			local current_menu_active = false
			pcall(function()
				current_menu_active = managers.menu and managers.menu:is_active() and managers.menu:active_menu() ~= nil or false
			end)

			if current_state == "menu_main" and current_menu_active then
				self._save_manager_startup_opening = nil
				self._save_manager_startup_transition_requested = nil
				open_native_manager()
				return
			elseif current_state ~= "menu_titlescreen" and current_menu_active then
				self._save_manager_startup_opening = nil
				self._save_manager_startup_transition_requested = nil
				open_native_manager()
				return
			end

			if attempts < 200 and DelayedCalls and type(DelayedCalls.Add) == "function" then
				DelayedCalls:Add(delayed_id, 0.1, try_open_after_title_screen)
			else
				self._save_manager_startup_opening = nil
				self._save_manager_startup_transition_requested = nil
				log_manager("timed out waiting for the main menu to open the save manager", true)
				self:_save_manager_open_fallback()
			end
		end
		if DelayedCalls and type(DelayedCalls.Add) == "function" then
			DelayedCalls:Add(delayed_id, 0.1, try_open_after_title_screen)
		else
			self._save_manager_startup_opening = nil
			self:_save_manager_open_fallback()
		end
		return
	end

	open_native_manager()
end

function SavefileManager:_save_manager_refresh_sources()
	self._save_manager_sources = nil
	self._save_manager_scan_error = nil
	self:_save_manager_scan_sources()
end

function SavefileManager:_save_manager_import(source_slot, target_slot)
	local source_name = string.format("save%03d.sav", source_slot)
	managers.system_menu:show({
		title = loc("sblt_cus_save_manager_import_title"),
		text = loc("sblt_cus_save_manager_import_confirm", {
			SOURCE = source_name,
			TARGET = tostring(target_slot)
		}),
		focus_button = 2,
		button_list = {
			{
				text = loc("dialog_yes"),
				callback_func = function()
					Global.save_slots = type(Global.save_slots) == "table" and Global.save_slots or {current_slot = 1}
					Global.save_slots.current_slot = target_slot
					Global.savefile_manager = Global.savefile_manager or {}
					Global.savefile_manager.progress_loaded = true
					self._save_manager_target_slot = target_slot
					self:_load(source_slot, function()
						self._save_manager_error_status = nil
						self._save_manager_retry_slot = nil
						self._save_manager_error_detail = nil
						self:show_save_manager({target_slot = target_slot, refresh = true})
					end)
				end
			},
			{
				text = loc("dialog_no"),
				cancel_button = true,
				callback_func = function()
					self:show_save_manager({target_slot = target_slot})
				end
			}
		}
	})
end

function SavefileManager:_save_manager_restore_backup(entry, target_slot)
	managers.system_menu:show({
		title = loc("sblt_cus_save_manager_backup_title"),
		text = loc("sblt_cus_save_manager_backup_confirm", {
			KIND = loc("sblt_cus_backup_" .. tostring(entry.kind)),
			KEY = tostring(entry.key)
		}),
		focus_button = 2,
		button_list = {
			{
				text = loc("dialog_yes"),
				callback_func = function()
					self:restore_local_periodic_backup(entry, function()
						self._save_manager_error_status = nil
						self._save_manager_retry_slot = nil
						self._save_manager_error_detail = nil
						self._save_manager_target_slot = Global.save_slots and Global.save_slots.current_slot or target_slot
						self:show_save_manager({target_slot = self._save_manager_target_slot, refresh = true})
					end, function(reason)
						self:show_save_manager({
							target_slot = target_slot,
							error_status = "BACKUP_RESTORE_FAILED",
							error_detail = tostring(reason),
							refresh = true
						})
					end)
				end
			},
			{
				text = loc("dialog_no"),
				cancel_button = true,
				callback_func = function()
					self:show_save_manager({target_slot = target_slot})
				end
			}
		}
	})
end

function SavefileManager:_save_manager_activate_slot(target_slot, allow_version_mismatch)
	local ok, error_text = pcall(function()
		if Global.save_slots.current_slot ~= target_slot or not Global.savefile_manager.progress_loaded then
			self:perform_slot_change(target_slot, allow_version_mismatch == true)
		end
	end)
	if not ok then
		self:show_save_manager({
			target_slot = target_slot,
			error_status = "SLOT_SWITCH_FAILED",
			error_detail = tostring(error_text)
		})
		return
	end
	self._save_manager_target_slot = target_slot
	self._save_manager_error_status = nil
	self._save_manager_retry_slot = nil
	self:show_save_manager({target_slot = target_slot})
end

function SavefileManager:_save_manager_load_selected_slot(target_slot)
	local slots = Global.save_slots or {}
	local data = slots[target_slot]
	if not slot_has_data(data) then
		managers.system_menu:show({
			title = loc("sblt_cus_save_manager_title"),
			text = loc("sblt_cus_save_manager_empty_slot_confirm", {SLOT = tostring(target_slot)}),
			focus_button = 2,
			button_list = {
				{
					text = loc("dialog_yes"),
					callback_func = function()
						self:_start_new_progress(target_slot, true)
						self._save_manager_target_slot = target_slot
						self._save_manager_error_status = nil
						self._save_manager_retry_slot = nil
						self:show_save_manager({target_slot = target_slot, refresh = true})
					end
				},
				{
					text = loc("dialog_no"),
					cancel_button = true,
					callback_func = function()
						self:show_save_manager({target_slot = target_slot})
					end
				}
			}
		})
		return
	end

	local current_key = managers.network and managers.network.matchmake and managers.network.matchmake._BUILD_SEARCH_INTEREST_KEY
	local saved_key = data.game_version
	local needs_load = tonumber(slots.current_slot) ~= tonumber(target_slot) or not (Global.savefile_manager and Global.savefile_manager.progress_loaded)
	if needs_load and saved_key and current_key and saved_key ~= current_key then
		managers.system_menu:show({
			title = loc("sblt_cus_save_manager_key_mismatch_title"),
			text = loc("sblt_cus_save_manager_key_mismatch", {
				SLOT = tostring(target_slot),
				SAVED_KEY = tostring(saved_key),
				CURRENT_KEY = tostring(current_key)
			}),
			focus_button = 2,
			button_list = {
				{
					text = loc("dialog_yes"),
					callback_func = function()
						self:_save_manager_activate_slot(target_slot, true)
					end
				},
				{
					text = loc("dialog_no"),
					cancel_button = true,
					callback_func = function()
						self:show_save_manager({target_slot = target_slot})
					end
				}
			}
		})
		return
	end

	self:_save_manager_activate_slot(target_slot, false)
end

function SavefileManager:_save_manager_start_fresh(target_slot)
	managers.system_menu:show({
		title = loc("sblt_cus_fresh_save_confirm_title"),
		text = loc("sblt_cus_save_manager_fresh_confirm", {SLOT = tostring(target_slot)}),
		focus_button = 2,
		button_list = {
			{
				text = loc("dialog_yes"),
				callback_func = function()
					self:_start_new_progress(target_slot, true)
					self._save_manager_target_slot = target_slot
					self._save_manager_error_status = nil
					self._save_manager_retry_slot = nil
					self:show_save_manager({target_slot = target_slot, refresh = true})
				end
			},
			{
				text = loc("dialog_no"),
				cancel_button = true,
				callback_func = function()
					self:show_save_manager({target_slot = target_slot})
				end
			}
		}
	})
end

function SavefileManager:_save_manager_retry()
	local retry_slot = self._save_manager_retry_slot
	self:_load(retry_slot, function()
		self._save_manager_error_status = nil
		self._save_manager_retry_slot = nil
		self._save_manager_error_detail = nil
		self:show_save_manager({
			target_slot = self._save_manager_target_slot or 1,
			refresh = true
		})
	end)
end


-- Register the dedicated SaveManagerGui component and its CoreMenuData node.
dofile(SBLT_CUS.path .. "Features/save_manager_gui.lua")
