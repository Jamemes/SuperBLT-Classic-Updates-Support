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

local function refresh_active_menu()
	if not managers or not managers.menu then
		return
	end
	local active = managers.menu:active_menu()
	if active and active.logic and type(active.logic.refresh_node) == "function" then
		pcall(active.logic.refresh_node, active.logic)
	end
end

local function menu_item(node, name, text, help, callback_name, enabled)
	local params = {
		name = name,
		text_id = text or "",
		help_id = help or "",
		callback = callback_name,
		localize = false,
		localize_help = false
	}
	local item = node:create_item({type = "CoreMenuItem.Item"}, params)
	node:add_item(item)
	if enabled == false then
		item:set_enabled(false)
	end
	return item
end

local function menu_divider(node, name, text)
	local item = node:create_item({type = "MenuItemDivider"}, {
		name = name,
		text_id = text or "",
		localize = false
	})
	node:add_item(item)
	return item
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

function SavefileManager:_save_manager_refresh()
	refresh_active_menu()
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

	local ok, error_text = pcall(function()
		if not managers or not managers.menu or type(managers.menu.open_node) ~= "function" then
			error("MenuManager:open_node is unavailable")
		end
		managers.menu:open_node(SAVE_MANAGER_NODE)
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

function SavefileManager:_save_manager_load_selected_slot(target_slot)
	local data = Global.save_slots and Global.save_slots[target_slot]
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

	local ok, error_text = pcall(function()
		if Global.save_slots.current_slot ~= target_slot then
			self:perform_slot_change(target_slot)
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

function SavefileManager:_save_manager_render_node(node)
	local slots = Global.save_slots
	if type(slots) ~= "table" then
		slots = {current_slot = 1}
		Global.save_slots = slots
	end
	Global.savefile_manager = Global.savefile_manager or {}

	local current_slot = tonumber(slots.current_slot) or 1
	local target_slot = tonumber(self._save_manager_target_slot) or current_slot
	if target_slot < 1 or target_slot > (self.max_slots or 10) then
		target_slot = current_slot
	end
	self._save_manager_target_slot = target_slot

	node:clean_items()

	if self._save_manager_error_status then
		menu_divider(node, "sblt_save_manager_error_header", loc("sblt_cus_save_manager_error_header"))
		local error_status = tostring(self._save_manager_error_status)
		local help = loc("sblt_cus_save_manager_error_hint")
		if error_status == "FILE_NOT_FOUND" then
			help = loc("sblt_cus_save_manager_error_missing")
		elseif error_status == "NO_RESULT" then
			help = loc("sblt_cus_save_manager_error_no_result")
		elseif error_status:find("CORRUPT", 1, true) then
			help = loc("sblt_cus_save_manager_error_corrupt")
		elseif error_status:find("CLOUD", 1, true) then
			help = loc("sblt_cus_save_manager_error_cloud")
		elseif error_status == "UNKNOWN_ERROR" then
			help = loc("sblt_cus_save_manager_error_unknown")
		end
		if self._save_manager_error_detail then
			help = help .. " " .. tostring(self._save_manager_error_detail)
		end
		menu_item(
			node,
			"sblt_save_manager_error_status",
			loc("sblt_cus_save_manager_error_status", {STATUS = tostring(self._save_manager_error_status)}),
			help,
			nil,
			false
		)
		if self._save_manager_retry_slot ~= nil then
			menu_item(
				node,
				"sblt_save_manager_retry",
				loc("sblt_cus_save_manager_retry"),
				loc("sblt_cus_save_manager_retry_help"),
				"sblt_cus_save_manager_retry"
			)
		end
	end

	menu_divider(node, "sblt_save_manager_slots_header", loc("sblt_cus_save_manager_slots_header"))
	menu_item(
		node,
		"sblt_save_manager_slot_summary",
		loc("sblt_cus_save_manager_slot_summary", {
			ACTIVE = tostring(current_slot),
			TARGET = tostring(target_slot)
		}),
		loc("sblt_cus_save_manager_slots_help"),
		nil,
		false
	)

	for index = 1, self.max_slots or 10 do
		local slot = index
		local data = slots[slot]
		local used = slot_has_data(data)
		local markers = ""
		if slot == current_slot then
			markers = markers .. " [ACTIVE]"
		end
		if slot == target_slot then
			markers = markers .. " [TARGET]"
		end
		local state = used and self:current_slot(data, slot) or loc("sblt_cus_save_manager_empty")
		local text = string.format("Slot %02d%s - %s", slot, markers, state)
		menu_item(
			node,
			"sblt_save_manager_slot_" .. tostring(slot),
			text,
			used and loc("sblt_cus_save_manager_slot_filled_help") or loc("sblt_cus_save_manager_slot_empty_help"),
			"sblt_cus_save_manager_select_slot"
		)
	end

	menu_item(
		node,
		"sblt_save_manager_load_selected",
		loc("sblt_cus_save_manager_load_selected"),
		loc("sblt_cus_save_manager_load_selected_help"),
		"sblt_cus_save_manager_load_selected"
	)
	menu_item(
		node,
		"sblt_save_manager_start_fresh",
		loc("sblt_cus_save_manager_start_fresh"),
		loc("sblt_cus_save_manager_start_fresh_help"),
		"sblt_cus_save_manager_start_fresh"
	)

	menu_divider(node, "sblt_save_manager_import_header", loc("sblt_cus_save_manager_import_header"))
	if self._save_manager_scan_loading then
		menu_item(node, "sblt_save_manager_scanning", loc("sblt_cus_save_manager_scanning"), "", nil, false)
	elseif self._save_manager_scan_error then
		menu_item(
			node,
			"sblt_save_manager_scan_error",
			loc("sblt_cus_save_manager_scan_error"),
			tostring(self._save_manager_scan_error),
			nil,
			false
		)
	else
		local source_slots = {}
		for source_slot, source_data in pairs(self._save_manager_sources or {}) do
			local number = tonumber(source_slot)
			if number and number ~= self.PROGRESS_SLOT and external_slot_exists(source_data) then
				table.insert(source_slots, number)
			end
		end
		table.sort(source_slots, function(a, b) return a > b end)
		if #source_slots == 0 then
			menu_item(node, "sblt_save_manager_no_imports", loc("sblt_cus_save_manager_no_external"), "", nil, false)
		else
			for _, source_slot_value in ipairs(source_slots) do
				local source_slot = source_slot_value
				local label = external_slot_names[source_slot] or loc("sblt_cus_save_manager_external")
				local text = string.format("save%03d.sav - %s", source_slot, label)
				menu_item(
					node,
					"sblt_save_manager_import_" .. tostring(source_slot),
					text,
					loc("sblt_cus_save_manager_import_help", {SLOT = tostring(target_slot)}),
					"sblt_cus_save_manager_import"
				)
			end
		end
	end

	menu_divider(node, "sblt_save_manager_backups_header", loc("sblt_cus_save_manager_backups_header"))
	local backups, backup_error = {}, nil
	if type(self.get_local_periodic_backup_entries) == "function" then
		backups, backup_error = self:get_local_periodic_backup_entries()
	end
	self._save_manager_backup_entries = type(backups) == "table" and backups or {}
	if #self._save_manager_backup_entries == 0 then
		menu_item(
			node,
			"sblt_save_manager_no_backups",
			loc("sblt_cus_save_manager_no_backups"),
			backup_error and tostring(backup_error) or loc("sblt_cus_save_manager_backups_help"),
			nil,
			false
		)
	else
		for index, entry in ipairs(self._save_manager_backup_entries) do
			local size = tonumber(entry.size) or 0
			local size_text
			if size >= 1048576 then
				size_text = string.format("%.1f MB", size / 1048576)
			else
				size_text = string.format("%.0f KB", size / 1024)
			end
			local kind = loc("sblt_cus_backup_" .. tostring(entry.kind))
			local text = string.format("%s - %s - %s", kind, tostring(entry.key), size_text)
			menu_item(
				node,
				"sblt_save_manager_backup_" .. tostring(index),
				text,
				loc("sblt_cus_save_manager_backup_help"),
				"sblt_cus_save_manager_restore_backup"
			)
		end
	end

	menu_divider(node, "sblt_save_manager_actions_header", loc("sblt_cus_save_manager_actions_header"))
	menu_item(
		node,
		"sblt_save_manager_refresh",
		loc("sblt_cus_save_manager_refresh"),
		loc("sblt_cus_save_manager_refresh_help"),
		"sblt_cus_save_manager_refresh"
	)
	local back_item = node:create_item(nil, {
		visible_callback = "is_pc_controller",
		name = "back",
		back = true,
		text_id = "menu_back",
		last_item = true,
		previous_node = true
	})
	node:add_item(back_item)
	return node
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

SBLTCUSSaveManagerInitiator = SBLTCUSSaveManagerInitiator or class()

function SBLTCUSSaveManagerInitiator:modify_node(node)
	return managers.savefile:_save_manager_render_node(node)
end

function SBLTCUSSaveManagerInitiator:refresh_node(node)
	return self:modify_node(node)
end

function MenuCallbackHandler:sblt_cus_save_manager_select_slot(item)
	local slot = tonumber(item:parameters().name:match("(%d+)$"))
	if not slot then
		return
	end
	managers.savefile._save_manager_target_slot = slot
	refresh_active_menu()
end

function MenuCallbackHandler:sblt_cus_save_manager_load_selected()
	local manager = managers.savefile
	manager:_save_manager_load_selected_slot(manager._save_manager_target_slot or 1)
end

function MenuCallbackHandler:sblt_cus_save_manager_start_fresh()
	local manager = managers.savefile
	manager:_save_manager_start_fresh(manager._save_manager_target_slot or 1)
end

function MenuCallbackHandler:sblt_cus_save_manager_import(item)
	local source_slot = tonumber(item:parameters().name:match("(%d+)$"))
	local target_slot = managers.savefile._save_manager_target_slot or 1
	if source_slot then
		managers.savefile:_save_manager_import(source_slot, target_slot)
	end
end

function MenuCallbackHandler:sblt_cus_save_manager_restore_backup(item)
	local index = tonumber(item:parameters().name:match("(%d+)$"))
	local manager = managers.savefile
	local entry = index and manager._save_manager_backup_entries and manager._save_manager_backup_entries[index]
	if entry then
		manager:_save_manager_restore_backup(entry, manager._save_manager_target_slot or 1)
	end
end

function MenuCallbackHandler:sblt_cus_save_manager_retry()
	managers.savefile:_save_manager_retry()
end

function MenuCallbackHandler:sblt_cus_save_manager_refresh()
	managers.savefile:show_save_manager({
		target_slot = managers.savefile._save_manager_target_slot or 1,
		refresh = true
	})
end

function MenuCallbackHandler:sblt_cus_save_manager_back()
	-- Intentionally empty; the menu system returns to Options through the back item.
end

Hooks:Add("MenuManagerSetupCustomMenus", "SBLT_CUS.SaveManager.Setup", function(menu_manager, nodes)
	-- This hook runs once for menu_main and once for menu_pause. Build a
	-- separate cloned node for each menu tree.
	MenuHelper:NewMenu(SAVE_MANAGER_NODE)
end)

Hooks:Add("MenuManagerBuildCustomMenus", "SBLT_CUS.SaveManager.Build", function(menu_manager, nodes)
	if not nodes or not nodes.options then
		return
	end
	if not MenuHelper.menus or not MenuHelper.menus[SAVE_MANAGER_NODE] then
		return
	end

	local menu = MenuHelper:BuildMenu(SAVE_MANAGER_NODE, {
		back_callback = "sblt_cus_save_manager_back"
	})
	menu._parameters = menu._parameters or {}
	local function update_save_manager_node(node)
		return managers.savefile:_save_manager_render_node(node)
	end
	-- CoreMenuData:get_node() and CoreMenuLogic:_refresh_node() iterate these
	-- parameters with ipairs(), so they must be arrays of callable functions.
	menu._parameters.modifier = {update_save_manager_node}
	menu._parameters.refresh = {update_save_manager_node}
	nodes[SAVE_MANAGER_NODE] = menu

	if not nodes.options:item(SAVE_MANAGER_NODE) then
		MenuHelper:AddMenuItem(
			nodes.options,
			SAVE_MANAGER_NODE,
			"sblt_cus_save_manager_menu",
			"sblt_cus_save_manager_help"
		)
	end
end)

Hooks:Add("MenuManagerBuildCustomMenus", "SBLT_CUS.SaveManager.LegacyCallbacks", function()
	MenuCallbackHandler.port_progress_call = function()
		managers.savefile:show_save_manager()
	end
	MenuCallbackHandler.change_slot_call = function()
		managers.savefile:show_save_manager()
	end
	MenuCallbackHandler.sblt_cus_save_backups_call = function()
		managers.savefile:show_save_manager()
	end
end)
