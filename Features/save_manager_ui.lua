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

function SavefileManager:_save_manager_close_startup_overlay()
	if not self._save_manager_startup_overlay then
		return false
	end

	self._save_manager_startup_overlay = nil
	self._save_manager_startup_initialized = nil
	self._save_manager_startup_opening = nil
	self._save_manager_startup_node_requested = nil

	local component_manager = managers and managers.menu_component
	if component_manager and type(component_manager.close_open_sblt_cus_save_manager_gui) == "function" then
		local ok, close_error = pcall(component_manager.close_open_sblt_cus_save_manager_gui, component_manager)
		if not ok then
			log_manager("could not close startup save manager: " .. tostring(close_error), true)
		end
	end

	if self._save_manager_startup_root_menu_open and managers and managers.menu then
		local close_ok, close_error = pcall(managers.menu.close_menu, managers.menu, "menu_main")
		if not close_ok then
			log_manager("could not close temporary startup menu root: " .. tostring(close_error), true)
		end
		self._save_manager_startup_root_menu_open = nil
	end

	return true
end

function SavefileManager:_save_manager_finish_startup()
	if not self._save_manager_startup_overlay then
		return false
	end
	if not (Global.savefile_manager and Global.savefile_manager.progress_loaded) then
		return false
	end

	-- The title-screen state resumes its normal transition as soon as it sees
	-- progress_loaded. Closing the overlay here lets it proceed on the next tick.
	return self:_save_manager_close_startup_overlay()
end

function SavefileManager:_save_manager_exit_startup()
	self:_save_manager_close_startup_overlay()

	local game_setup = rawget(_G, "setup")
	if game_setup and type(game_setup.quit) == "function" then
		game_setup:quit()
	elseif MenuCallbackHandler and MenuCallbackHandler._dialog_quit_yes then
		MenuCallbackHandler:_dialog_quit_yes()
	end
end

function SavefileManager:_save_manager_open_startup_overlay()
	if self._save_manager_startup_opening then
		return
	end
	self._save_manager_startup_opening = true

	local attempts = 0
	local delayed_id = "SBLT_CUS_SaveManager.OpenOnTitleScreen"
	local function try_open()
		attempts = attempts + 1
		local menu = managers and managers.menu
		local component_manager = managers and managers.menu_component
		local get_component = component_manager and component_manager.open_sblt_cus_save_manager_gui

		if menu and type(menu.open_menu) == "function" and type(menu.open_node) == "function"
			and type(menu.input_enabled) == "function" and component_manager and type(get_component) == "function" then
			local ok, error_text = pcall(function()
				local active = menu:active_menu()
				if not active then
					-- Build the regular menu renderer/input route, but keep the game
					-- state on menu_titlescreen. The save manager node stays on top.
					menu:open_menu("menu_main")
					self._save_manager_startup_root_menu_open = true
					active = menu:active_menu()
				end
				if not active then
					error("main menu did not create an active menu tree")
				end

				menu:input_enabled(true)
				local active_node = active.logic and active.logic:selected_node()
				local node_is_open = active_node and active_node:parameters()
					and active_node:parameters().name == SAVE_MANAGER_NODE

				if not node_is_open and not self._save_manager_startup_node_requested then
					self._save_manager_startup_node_requested = true
					menu:open_node(SAVE_MANAGER_NODE)
				end
			end)

			if not ok then
				log_manager("could not open startup save manager node: " .. tostring(error_text), true)
			else
				local active = menu:active_menu()
				local active_node = active and active.logic and active.logic:selected_node()
				local node_is_open = active_node and active_node:parameters()
					and active_node:parameters().name == SAVE_MANAGER_NODE
				local component = get_component(component_manager)
				if node_is_open and component then
					if type(component.refresh) == "function" then
						pcall(component.refresh, component)
					end
					self._save_manager_startup_opening = nil
					log_manager("startup save manager node opened before leaving menu_titlescreen")
					return
				end
			end
		end

		if attempts < 200 and DelayedCalls and type(DelayedCalls.Add) == "function" then
			DelayedCalls:Add(delayed_id, 0.1, try_open)
		else
			self._save_manager_startup_opening = nil
			self._save_manager_startup_node_requested = nil
			log_manager("timed out waiting for the startup save manager node", true)
			self:_save_manager_open_fallback()
		end
	end

	try_open()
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

	local startup_overlay = options.startup_overlay == true
		or self._save_manager_startup_overlay == true
		or state_name == "menu_titlescreen"
	local first_startup_open = startup_overlay and not self._save_manager_startup_initialized

	if startup_overlay then
		self._save_manager_startup_overlay = true
		if first_startup_open then
			self._save_manager_startup_initialized = true
			self._save_manager_target_slot = nil
			Global.save_slots = type(Global.save_slots) == "table" and Global.save_slots or {}
			-- Keep the cached cursor for code that reads it, but do not display
			-- that slot as selected in the startup manager before user input.
			Global.savefile_manager = Global.savefile_manager or {}
			Global.savefile_manager.progress_loaded = false
		elseif options.target_slot ~= nil then
			self._save_manager_target_slot = tonumber(options.target_slot)
		end
	else
		if options.target_slot ~= nil then
			self._save_manager_target_slot = tonumber(options.target_slot)
		end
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

	if startup_overlay then
		self:_save_manager_open_startup_overlay()
		return
	end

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
					self._save_manager_target_slot = target_slot
					self:_load(source_slot, function()
						self._save_manager_error_status = nil
						self._save_manager_retry_slot = nil
						self._save_manager_error_detail = nil
						if self._save_manager_startup_overlay and self:_save_manager_finish_startup() then
							return
						end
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
						if self._save_manager_startup_overlay and self:_save_manager_finish_startup() then
							return
						end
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
	if self._save_manager_startup_overlay and self:_save_manager_finish_startup() then
		return
	end
	self:show_save_manager({target_slot = target_slot})
end

function SavefileManager:_save_manager_load_selected_slot(target_slot)
	target_slot = tonumber(target_slot)
	if not target_slot then
		return
	end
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
						if self._save_manager_startup_overlay and self:_save_manager_finish_startup() then
							return
						end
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
	if needs_load and saved_key ~= current_key then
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
					if self._save_manager_startup_overlay and self:_save_manager_finish_startup() then
						return
					end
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
		if self._save_manager_startup_overlay and self:_save_manager_finish_startup() then
			return
		end
		self:show_save_manager({
			target_slot = self._save_manager_target_slot,
			refresh = true
		})
	end)
end


-- Register the dedicated SaveManagerGui component and its CoreMenuData node.
dofile(SBLT_CUS.path .. "Features/save_manager_gui.lua")
