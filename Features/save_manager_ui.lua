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

local function save_manager_main_time()
	local ok, value = pcall(function()
		return TimerManager:main():time()
	end)
	return ok and tonumber(value) or os.clock()
end

local function log_manager(message, is_error)
	if BLT and BLT.Log and LogLevel then
		BLT:Log(is_error and LogLevel.ERROR or LogLevel.INFO, "[SBLT CUS Save Manager] " .. tostring(message))
	end
end

local function get_manager_component()
	local component_manager = managers and managers.menu_component
	if not component_manager then return nil end
	local getter = component_manager.open_sblt_cus_save_manager_gui
	if type(getter) ~= "function" then return nil end
	local ok, component = pcall(getter, component_manager)
	return ok and component or nil
end

local function refresh_manager_component()
	local component = get_manager_component()
	if component and type(component.refresh) == "function" then
		pcall(component.refresh, component)
		return true
	end
	return false
end

function SavefileManager:_save_manager_cancel_slot_name_edit()
	local component = get_manager_component()
	if component and component._slot_name_edit and type(component._finish_inline_name_edit) == "function" then
		component:_finish_inline_name_edit(false)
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

local function is_slot_key(slot)
	return type(slot) == "number" and slot > 0 and slot == math.floor(slot)
end

local function slot_exists(slots, slot)
	return type(slots) == "table" and is_slot_key(slot) and type(slots[slot]) == "table"
end

local function get_occupied_slot_indices(slots)
	local indices = {}
	if type(slots) ~= "table" then
		return indices
	end

	for key, data in pairs(slots) do
		-- Include empty numeric placeholders created by Add Slot.
		if is_slot_key(key) and type(data) == "table" then
			table.insert(indices, key)
		end
	end
	table.sort(indices)
	return indices
end

local function get_next_slot_index(slots)
	local slot = 1
	while type(slots) == "table" and type(slots[slot]) == "table" do
		slot = slot + 1
	end
	return slot
end

local function default_slot_name(slot)
	return loc("sblt_cus_save_manager_default_slot_name", {SLOT = tostring(slot)})
end

local function get_slot_name(slots, data, slot)
	local names = type(slots) == "table" and slots._sblt_cus_slot_names
	local name = type(names) == "table" and names[slot]
	if type(name) ~= "string" or name:gsub("%s", "") == "" then
		name = type(data) == "table" and data._sblt_cus_slot_name
	end
	if type(name) ~= "string" or name:gsub("%s", "") == "" then
		return default_slot_name(slot)
	end
	return name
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

function SavefileManager:_save_manager_requires_slot_selection()
	local slots = Global and Global.save_slots
	local progress_loaded = Global and Global.savefile_manager and Global.savefile_manager.progress_loaded == true
	local active_slot = type(slots) == "table" and slots.current_slot or nil
	return self._save_manager_selection_required == true and not (progress_loaded and active_slot ~= nil)
end
function SavefileManager:_save_manager_sync_back_lock()
	local menu_manager = managers and managers.menu
	local active = menu_manager and type(menu_manager.active_menu) == "function" and menu_manager:active_menu()
	local input = active and active.input
	if input and type(input.set_back_enabled) == "function" then
		input:set_back_enabled(not self:_save_manager_requires_slot_selection())
	end
end

function SavefileManager:_save_manager_confirm_slot_selection_exit()
	if not self:_save_manager_requires_slot_selection() then
		return false
	end

	-- Escape may be delivered once more after the system dialog consumes it
	-- as the cancel/"No" action. Ignore that trailing input so the same dialog
	-- does not immediately reopen.
	local now = save_manager_main_time()
	if self._save_manager_quit_dialog_suppress_until and now < self._save_manager_quit_dialog_suppress_until then
		return true
	end
	if self._save_manager_quit_dialog_open then
		return true
	end

	self._save_manager_quit_dialog_open = true
	local function close_dialog()
		self._save_manager_quit_dialog_open = nil
		self._save_manager_quit_dialog_suppress_until = save_manager_main_time() + 0.75
		self:_save_manager_sync_back_lock()
	end

	managers.system_menu:show({
		title = loc("sblt_cus_slot_selection_exit_title"),
		text = loc("sblt_cus_slot_selection_exit_text"),
		focus_button = 2,
		button_list = {
			{
				text = loc("dialog_yes"),
				callback_func = function()
					self._save_manager_quit_dialog_open = nil
					if setup and type(setup.quit) == "function" then
						setup:quit()
					elseif MenuCallbackHandler and type(MenuCallbackHandler._dialog_quit_yes) == "function" then
						MenuCallbackHandler:_dialog_quit_yes()
					end
				end
			},
			{
				text = loc("dialog_no"),
				cancel_button = true,
				callback_func = close_dialog
			}
		}
	})
	return true
end

local function get_save_manager_node(logic)
	local nodes = logic and logic._data and logic._data._nodes
	if type(nodes) == "table" and nodes[SAVE_MANAGER_NODE] then
		return nodes[SAVE_MANAGER_NODE]
	end
	if logic and type(logic.get_node) == "function" then
		local ok, node = pcall(logic.get_node, logic, SAVE_MANAGER_NODE)
		if ok then return node end
	end
	return nil
end

local function get_selected_node_name(logic)
	if not logic or type(logic.selected_node) ~= "function" then
		return nil
	end
	local ok, node = pcall(logic.selected_node, logic)
	if not ok or not node or type(node.parameters) ~= "function" then
		return nil
	end
	local parameters_ok, parameters = pcall(node.parameters, node)
	return parameters_ok and parameters and parameters.name or nil
end

function SavefileManager:_save_manager_try_open_startup()
	if not self._save_manager_pending_startup or self._save_manager_startup_opening then
		return false
	end

	if not self._save_manager_sources and not self._save_manager_scan_loading and type(self._save_manager_scan_sources) == "function" then
		self:_save_manager_scan_sources()
	end

	local menu_manager = managers and managers.menu
	if not menu_manager or type(menu_manager.active_menu) ~= "function" or type(menu_manager.open_node) ~= "function" then
		return false
	end

	local active_ok, active = pcall(menu_manager.active_menu, menu_manager)
	if not active_ok or not active or not active.logic then
		return false
	end

	-- If the node is already active, finish the startup hand-off without
	-- opening it again. Both MenuManagerOnOpenMenu and MenuUpdate can call
	-- this function during the same transition.
	if get_selected_node_name(active.logic) == SAVE_MANAGER_NODE then
		self._save_manager_pending_startup = nil
		self._save_manager_startup_last_error = nil
		self._save_manager_startup_open_requested = nil
		self:_save_manager_sync_back_lock()
		self:_save_manager_refresh()
		self:_save_manager_show_startup_notice()
		log_manager("startup Save Manager is active")
		return true
	end

	-- Once open_node has been requested, do not issue another request every
	-- frame while the menu stack is still transitioning.
	if self._save_manager_startup_open_requested then
		return false
	end

	-- Menu nodes are stored in MenuLogic._data._nodes in this build.
	-- Do not depend on a get_node helper which is not present in every update.
	if not get_save_manager_node(active.logic) then
		return false
	end

	self._save_manager_startup_opening = true
	self._save_manager_startup_open_requested = true
	local opened, open_error = pcall(menu_manager.open_node, menu_manager, SAVE_MANAGER_NODE)
	self._save_manager_startup_opening = nil
	if not opened or open_error == false then
		self._save_manager_startup_open_requested = nil
		if self._save_manager_startup_last_error ~= tostring(open_error) then
			self._save_manager_startup_last_error = tostring(open_error)
			log_manager("could not open startup Save Manager: " .. tostring(open_error), true)
		end
		return false
	end

	local verify_ok, verify_active = pcall(menu_manager.active_menu, menu_manager)
	if verify_ok and verify_active and verify_active.logic and get_selected_node_name(verify_active.logic) == SAVE_MANAGER_NODE then
		self._save_manager_pending_startup = nil
		self._save_manager_startup_last_error = nil
		self._save_manager_startup_open_requested = nil
		self:_save_manager_sync_back_lock()
		self:_save_manager_refresh()
		self:_save_manager_show_startup_notice()
		log_manager("opened startup Save Manager")
		return true
	end

	-- The engine may finish changing the selected node on the next menu
	-- update. Keep the request latched; the retry hook will only verify it.
	return false
end

function SavefileManager:_save_manager_finish_slot_selection(target_slot, close_after_load)
	local slots = Global and Global.save_slots
	local progress_loaded = Global and Global.savefile_manager and Global.savefile_manager.progress_loaded == true
	local active_slot = type(slots) == "table" and slots.current_slot or nil

	if not progress_loaded or tostring(active_slot) ~= tostring(target_slot) then
		self:show_save_manager({target_slot = target_slot})
		return false
	end

	self._save_manager_target_slot = target_slot
	self._save_manager_startup_notice = nil
	self._save_manager_error_status = nil
	self._save_manager_retry_slot = nil
	self._save_manager_error_detail = nil
	self._save_manager_pending_startup = nil
	self._save_manager_selection_required = nil
	self._save_manager_startup_open_requested = nil
	self._save_manager_quit_dialog_open = nil
	self._save_manager_quit_dialog_suppress_until = nil
	self:_save_manager_sync_back_lock()

	if not close_after_load then
		self:show_save_manager({target_slot = target_slot})
		return true
	end

	-- Startup selection is complete: pop the Save Manager node and return to
	-- the menu that opened it. Its back callback closes the custom GUI component.
	local menu_manager = managers and managers.menu
	if menu_manager and type(menu_manager.active_menu) == "function" then
		local active_ok, active = pcall(menu_manager.active_menu, menu_manager)
		if active_ok and active and active.logic and get_selected_node_name(active.logic) == SAVE_MANAGER_NODE then
			local backed, back_error = pcall(menu_manager.back, menu_manager)
			if not backed then
				log_manager("could not return from startup Save Manager: " .. tostring(back_error), true)
			end

			local verify_ok, verify_active = pcall(menu_manager.active_menu, menu_manager)
			if verify_ok and verify_active and verify_active.logic and get_selected_node_name(verify_active.logic) == SAVE_MANAGER_NODE then
				local logic = verify_active.logic
				if type(logic.navigate_back) == "function" then
					local navigate_ok, navigate_error = pcall(logic.navigate_back, logic, true)
					if not navigate_ok then
						log_manager("fallback menu navigation failed: " .. tostring(navigate_error), true)
					end
				end
			end
		end
	end

	self:_save_manager_sync_back_lock()
	log_manager("startup slot selected; returned to the main menu")
	return true
end
function SavefileManager:_save_manager_show_startup_notice()
	local notice = self._save_manager_startup_notice
	if not notice or self._save_manager_startup_notice_shown then
		return false
	end

	if not managers or not managers.system_menu or type(managers.system_menu.show) ~= "function" then
		return false
	end

	local shown = pcall(function()
		managers.system_menu:show({
			title = notice.title,
			text = notice.text,
			button_list = {
				{
					text = loc("dialog_ok"),
					cancel_button = true
				}
			}
		})
	end)

	if shown then
		self._save_manager_startup_notice_shown = true
		log_manager("displayed startup version notice")
		return true
	end

	return false
end

function SavefileManager:_save_manager_set_slot_name(target_slot, input_text)
	local slot = tonumber(target_slot)
	local slots = Global and Global.save_slots
	if not slot or not slot_exists(slots, slot) or type(input_text) ~= "string" then
		return false
	end

	local name = input_text:gsub("^%s+", ""):gsub("%s+$", "")
	local fallback = default_slot_name(slot)
	slots._sblt_cus_slot_names = type(slots._sblt_cus_slot_names) == "table" and slots._sblt_cus_slot_names or {}

	-- A blank value or the visible default SLOT N means that no custom name
	-- is assigned. The GUI will render the default label again.
	if name == "" or name == fallback then
		slots._sblt_cus_slot_names[slot] = nil
	else
		slots._sblt_cus_slot_names[slot] = name
	end
	slots[slot]._sblt_cus_slot_name = nil

	self._save_manager_metadata_dirty = true
	self:_save()
	self:_save_manager_refresh()
	return true
end

function SavefileManager:_save_manager_swap_slots(source_slot, target_slot)
	local source = tonumber(source_slot)
	local target = tonumber(target_slot)
	local slots = Global and Global.save_slots
	if not source or not target or source == target or type(slots) ~= "table"
		or not slot_exists(slots, source) or not slot_exists(slots, target) then
		return false
	end

	-- Swap profile records, not the numeric table keys. This preserves the
	-- native PAYDAY 2 save-slot structure while changing their visible order.
	slots[source], slots[target] = slots[target], slots[source]

	-- Custom names are profile metadata and must move with their profile.
	local names = type(slots._sblt_cus_slot_names) == "table" and slots._sblt_cus_slot_names
	if names then
		names[source], names[target] = names[target], names[source]
	end

	local function swap_slot_reference(value)
		local reference = tonumber(value)
		if reference == source then
			return target
		elseif reference == target then
			return source
		end
		return value
	end

	-- Keep references attached to the same profile after the drop.
	slots.current_slot = swap_slot_reference(slots.current_slot)
	if self._save_manager_target_slot ~= nil then
		self._save_manager_target_slot = swap_slot_reference(self._save_manager_target_slot)
	end
	if self._save_manager_retry_slot ~= nil then
		self._save_manager_retry_slot = swap_slot_reference(self._save_manager_retry_slot)
	end

	self._save_manager_metadata_dirty = true
	self:_save()

	local component = get_manager_component()
	if component then
		local visible_slots = type(component._get_progress_slots) == "function" and component:_get_progress_slots(slots) or {}
		local rows_per_page = math.max(1, tonumber(component._slot_rows_per_page) or #visible_slots)
		for index, slot_id in ipairs(visible_slots) do
			if tonumber(slot_id) == target then
				component._slot_page = math.floor((index - 1) / rows_per_page) + 1
				break
			end
		end
	end

	self:_save_manager_refresh()
	return true
end

function SavefileManager:_save_manager_add_slot()
	local slots = Global and Global.save_slots
	if type(slots) ~= "table" then
		slots = {current_slot = nil}
		Global.save_slots = slots
	end

	local function show_add_confirmation()
		local current_slots = Global and Global.save_slots
		if type(current_slots) ~= "table" then
			return false
		end

		-- Recalculate after the warning dialog in case the slot collection changed.
		local new_slot_id = get_next_slot_index(current_slots)
		managers.system_menu:show({
			title = loc("sblt_cus_save_manager_add_slot_title"),
			text = loc("sblt_cus_save_manager_add_slot_confirm", {SLOT = tostring(new_slot_id)}),
			focus_button = 2,
			button_list = {
				{
					text = loc("dialog_yes"),
					callback_func = function()
						local latest_slots = Global and Global.save_slots
						if type(latest_slots) ~= "table" or latest_slots[new_slot_id] ~= nil then
							return
						end

						-- Keep a numeric empty placeholder; the player must load it before
						-- any live progress data is created for this profile.
						latest_slots[new_slot_id] = {}
						self._save_manager_target_slot = new_slot_id
						self._save_manager_metadata_dirty = true
						self:_save()

						local component = get_manager_component()
						if component then
							local visible_slots = type(component._get_progress_slots) == "function" and component:_get_progress_slots(latest_slots) or {}
							local rows_per_page = math.max(1, tonumber(component._slot_rows_per_page) or #visible_slots)
							for index, slot_id in ipairs(visible_slots) do
								if slot_id == new_slot_id then
									component._slot_page = math.floor((index - 1) / rows_per_page) + 1
									break
								end
							end
						end
						self:_save_manager_refresh()
					end
				},
				{
					text = loc("dialog_no"),
					cancel_button = true
				}
			}
		})
		return true
	end

	local existing_slot_count = #get_occupied_slot_indices(slots)
	if existing_slot_count >= 10 then
		managers.system_menu:show({
			title = loc("sblt_cus_save_manager_many_slots_warning_title"),
			text = loc("sblt_cus_save_manager_many_slots_warning", {
				COUNT = tostring(existing_slot_count)
			}),
			focus_button = 2,
			button_list = {
				{
					text = loc("sblt_cus_save_manager_many_slots_continue"),
					callback_func = show_add_confirmation
				},
				{
					text = loc("dialog_no"),
					cancel_button = true
				}
			}
		})
		return true
	end

	return show_add_confirmation()
end

function SavefileManager:_save_manager_delete_slot(target_slot)
	local slot = tonumber(target_slot)
	local slots = Global and Global.save_slots
	if not slot or not slot_exists(slots, slot) then
		return false
	end

	local slot_name = get_slot_name(slots, slots[slot], slot)
	managers.system_menu:show({
		title = loc("sblt_cus_save_manager_delete_slot_title"),
		text = loc("sblt_cus_save_manager_delete_slot_confirm", {SLOT = tostring(slot), NAME = slot_name}),
		focus_button = 2,
		button_list = {
			{
				text = loc("dialog_yes"),
				callback_func = function()
					local current_slots = Global and Global.save_slots
					if not slot_exists(current_slots, slot) then
						return
					end

					local was_active = tonumber(current_slots.current_slot) == slot
					current_slots[slot] = nil
					if type(current_slots._sblt_cus_slot_names) == "table" then
						current_slots._sblt_cus_slot_names[slot] = nil
					end
					self._save_manager_metadata_dirty = true

					if was_active then
						current_slots.current_slot = nil
						Global.savefile_manager = Global.savefile_manager or {}
						Global.savefile_manager.progress_loaded = true
						self._save_manager_selection_required = true
						self._save_manager_pending_startup = nil
						self._save_manager_target_slot = nil
						self._save_manager_startup_notice = {
							title = loc("sblt_cus_select_progress_slot_title"),
							text = loc("sblt_cus_select_progress_slot_text")
						}
						self._save_manager_quit_dialog_open = nil
						self._save_manager_quit_dialog_suppress_until = nil

						local component = get_manager_component()
						if component then
							component._slot_page = 1
						end

						self:_save()
						self:_save_manager_sync_back_lock()
				else
						self:_save()
						if tonumber(self._save_manager_target_slot) == slot then
							self._save_manager_target_slot = tonumber(current_slots.current_slot) or get_occupied_slot_indices(current_slots)[1]
						end
					end

					self:_save_manager_refresh()
				end
			},
			{
				text = loc("dialog_no"),
				cancel_button = true
			}
		}
	})
	return true
end
function SavefileManager:_save_manager_clear_startup_notice()
	self._save_manager_startup_notice = nil
	self._save_manager_startup_notice_shown = nil
	self._save_manager_pending_startup = nil
	self:_save_manager_refresh()
end

-- The title screen has no active menu before the player presses a key.
-- Retry after the main menu opens and while MenuSetup updates, instead of
-- falling back to another system dialog when open_node is called too early.
local function retry_startup_save_manager()
	local save_manager = managers and managers.savefile
	if save_manager then
		if type(save_manager._save_manager_sync_back_lock) == "function" then
			save_manager:_save_manager_sync_back_lock()
		end
		if save_manager._save_manager_pending_startup then
			local ok, error_text = pcall(save_manager._save_manager_try_open_startup, save_manager)
			if not ok and save_manager._save_manager_startup_last_error ~= tostring(error_text) then
				save_manager._save_manager_startup_last_error = tostring(error_text)
				log_manager("startup Save Manager retry failed: " .. tostring(error_text), true)
			end
		end
	end
end

Hooks:Add("MenuManagerOnOpenMenu", "SBLT_CUS_SaveManager.OpenStartupManager", retry_startup_save_manager)
Hooks:Add("MenuUpdate", "SBLT_CUS_SaveManager.RetryStartupManager", retry_startup_save_manager)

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

	if options.target_slot ~= nil then
		self._save_manager_target_slot = options.target_slot
	end
	if options.startup_notice then
		self._save_manager_startup_notice = options.startup_notice
	end
	if options.defer_until_main_menu then
		self._save_manager_pending_startup = true
		self._save_manager_selection_required = true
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

	if self._save_manager_pending_startup then
		self:_save_manager_try_open_startup()
		return
	end

	local ok, error_text = pcall(function()
		if not managers or not managers.menu or type(managers.menu.open_node) ~= "function" then
			error("MenuManager:open_node is unavailable")
		end
		local active = managers.menu:active_menu()
		local active_node = active and active.logic and active.logic:selected_node()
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
	local close_after_load = self:_save_manager_requires_slot_selection()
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
					Global.save_slots = type(Global.save_slots) == "table" and Global.save_slots or {current_slot = nil}
					Global.save_slots[target_slot] = Global.save_slots[target_slot] or {}
					Global.save_slots.current_slot = target_slot
					Global.savefile_manager = Global.savefile_manager or {}
					Global.savefile_manager.progress_loaded = true
					self._save_manager_target_slot = target_slot
					self:_load(source_slot, function()
						local imported_data = Global.save_slots and Global.save_slots[target_slot]
						if type(imported_data) == "table" then
							imported_data._sblt_cus_slot_name = nil
							self._save_manager_metadata_dirty = true
							self:_save()
						end
						self._save_manager_startup_notice = nil
						self._save_manager_error_status = nil
						self._save_manager_retry_slot = nil
						self._save_manager_error_detail = nil
						self:_save_manager_finish_slot_selection(target_slot, close_after_load)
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
	local close_after_load = self:_save_manager_requires_slot_selection()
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
						self._save_manager_startup_notice = nil
						self._save_manager_error_status = nil
						self._save_manager_retry_slot = nil
						self._save_manager_error_detail = nil
						self._save_manager_target_slot = Global.save_slots and Global.save_slots.current_slot or target_slot
						self:_save_manager_finish_slot_selection(self._save_manager_target_slot, close_after_load)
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
	local close_after_load = self:_save_manager_requires_slot_selection()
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

	self:_save_manager_finish_slot_selection(target_slot, close_after_load)
end

function SavefileManager:_save_manager_load_selected_slot(target_slot)
	local close_after_load = self:_save_manager_requires_slot_selection()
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
						self._save_manager_startup_notice = nil
						self._save_manager_target_slot = target_slot
						self._save_manager_error_status = nil
						self._save_manager_retry_slot = nil
						self:_save_manager_finish_slot_selection(target_slot, close_after_load)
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
	local needs_load = slots.current_slot ~= target_slot or not (Global.savefile_manager and Global.savefile_manager.progress_loaded)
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
	local close_after_load = self:_save_manager_requires_slot_selection()
	managers.system_menu:show({
		title = loc("sblt_cus_fresh_save_confirm_title"),
		text = loc("sblt_cus_save_manager_fresh_confirm", {SLOT = tostring(target_slot)}),
		focus_button = 2,
		button_list = {
			{
				text = loc("dialog_yes"),
				callback_func = function()
					self:_start_new_progress(target_slot, true)
					self._save_manager_startup_notice = nil
					self._save_manager_target_slot = target_slot
					self._save_manager_error_status = nil
					self._save_manager_retry_slot = nil
					self:_save_manager_finish_slot_selection(target_slot, close_after_load)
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
