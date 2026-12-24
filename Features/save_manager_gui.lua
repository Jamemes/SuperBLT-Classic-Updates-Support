-- SuperBLT-CUS Save Manager.
-- Dedicated MenuGuiComponentGeneric and CoreMenuData node, following the
-- custom-component architecture used by TweakData Browser.

SaveManagerGui = SaveManagerGui or class(MenuGuiComponentGeneric)

local SAVE_MANAGER_NODE = "sblt_cus_save_manager"
local LEFT_MOUSE = Idstring("0")
local ROW_HEIGHT = 36
local UI = {
	background = Color("111720"),
	panel = Color("1A2430"),
	panel_alt = Color("202D3A"),
	border = Color("354657"),
	accent = Color("40C7B5"),
	text = Color("E7EDF3"),
	muted = Color("91A2B4"),
	warning = Color("E4B65B"),
	red = Color("D66B70"),
	green = Color("62C98A"),
	blue = Color("70BCE5")
}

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

local function manager()
	return managers.savefile
end

local function loc(key, macros)
	return managers.localization:text(key, macros)
end

local function count_items(data)
	local count = 0
	if type(data) == "table" then
		for _ in pairs(data) do count = count + 1 end
	end
	return count
end

local function format_size(size)
	size = tonumber(size) or 0
	if size >= 1048576 then
		return string.format("%.1f MB", size / 1048576)
	end
	return string.format("%.0f KB", size / 1024)
end

local function error_hint(status)
	status = tostring(status or "")
	if status == "FILE_NOT_FOUND" then
		return loc("sblt_cus_save_manager_error_missing")
	elseif status == "NO_RESULT" then
		return loc("sblt_cus_save_manager_error_no_result")
	elseif status:find("CORRUPT", 1, true) then
		return loc("sblt_cus_save_manager_error_corrupt")
	elseif status:find("CLOUD", 1, true) then
		return loc("sblt_cus_save_manager_error_cloud")
	elseif status == "UNKNOWN_ERROR" then
		return loc("sblt_cus_save_manager_error_unknown")
	end
	return loc("sblt_cus_save_manager_error_hint")
end

function SaveManagerGui:_setup(is_start_page, component_data)
	SaveManagerGui.super._setup(self, is_start_page, component_data)

	self._title_text:hide()
	self._outline_panel:hide()

	self._root = self._panel:panel({
		name = "sblt_cus_save_manager_root",
		layer = 200
	})

	-- Keep the native BACK [ESC] control inside the manager's own footer.
	-- It remains the original MenuGuiComponentGeneric control, so both mouse
	-- clicks and the engine's normal Esc navigation keep working.
	local back_button = self._panel:child("back_button")
	local save_manager = manager()
	if alive(back_button) and save_manager and type(save_manager._save_manager_requires_slot_selection) == "function" and save_manager:_save_manager_requires_slot_selection() then
		back_button:set_text(utf8.to_upper(loc("sblt_cus_slot_selection_exit_button")))
		self:make_fine_text(back_button)
		back_button:set_right(self._panel:w())
		back_button:set_bottom(self._panel:h())
	end
	if alive(back_button) then
		local footer_padding_x = 12
		local footer_padding_y = 6
		local footer_width = back_button:w() + footer_padding_x * 2
		local footer_height = back_button:h() + footer_padding_y * 2
		local footer_x = self._panel:w() - footer_width - 10
		local footer_y = self._panel:h() - footer_height - 8

		self._back_button_footer = self._panel:panel({
			name = "sblt_cus_save_manager_back_footer",
			x = footer_x,
			y = footer_y,
			w = footer_width,
			h = footer_height,
			layer = 205
		})
		self._back_button_footer:rect({
			color = UI.panel_alt,
			alpha = 0.98,
			layer = -1
		})
		self._back_button_footer:rect({
			color = UI.border,
			h = 2,
			layer = 1
		})

		back_button:set_layer(210)
		back_button:set_right(footer_x + footer_width - footer_padding_x)
		back_button:set_bottom(footer_y + footer_height - footer_padding_y)
	end
	self._import_page = 1
	self._backup_page = 1
	self._actions = {}
	self._hovered_action = nil
	self:refresh()
end

function SaveManagerGui:_add_text(parent, name, value, x, y, w, h, size, color, align, word_wrap)
	return parent:text({
		name = name,
		text = tostring(value or ""),
		x = x, y = y, w = w, h = h,
		font = tweak_data.menu.pd2_medium_font,
		font_size = size or tweak_data.menu.pd2_small_font_size,
		color = color or UI.text,
		align = align or "left",
		vertical = "center",
		word_wrap = word_wrap == true,
		layer = 5
	})
end

function SaveManagerGui:_add_button(parent, label, x, y, w, h, action, data, color)
	local button = parent:panel({
		x = x, y = y, w = w, h = h,
		layer = 20
	})
	local background = button:rect({
		color = color or UI.panel_alt,
		alpha = 1,
		layer = -1
	})
	self:_add_text(button, "label", label, 6, 0, w - 12, h, tweak_data.menu.pd2_small_font_size, UI.text, "center")
	self._actions[#self._actions + 1] = {
		panel = button,
		background = background,
		action = action,
		data = data,
		base_color = color or UI.panel_alt
	}
	return button
end

function SaveManagerGui:_add_row(parent, title, subtitle, x, y, w, h, action, data, accent)
	local row = parent:panel({
		x = x, y = y, w = w, h = h,
		layer = 10
	})
	local background = row:rect({
		color = UI.panel_alt,
		alpha = 1,
		layer = -1
	})
	row:rect({
		x = 0, y = 0, w = 3, h = h,
		color = accent or UI.accent,
		layer = 1
	})
	self:_add_text(row, "title", title, 10, 1, w - 18, math.floor(h * 0.55), tweak_data.menu.pd2_small_font_size, UI.text)
	if subtitle and subtitle ~= "" then
		self:_add_text(row, "subtitle", subtitle, 10, math.floor(h * 0.48), w - 18, math.floor(h * 0.48), math.max(12, tweak_data.menu.pd2_small_font_size - 3), UI.muted)
	end
	if action then
		self._actions[#self._actions + 1] = {
			panel = row,
			background = background,
			action = action,
			data = data,
			base_color = UI.panel_alt
		}
	end
	return row
end

function SaveManagerGui:_add_section(parent, title, x, y, w, h)
	local panel = parent:panel({
		x = x, y = y, w = w, h = h,
		layer = 5
	})
	panel:rect({ color = UI.panel, alpha = 0.97, layer = -1 })
	panel:rect({ color = UI.border, h = 2, layer = 1 })
	self:_add_text(panel, "section_title", title, 10, 4, w - 20, 27, tweak_data.menu.pd2_small_font_size, UI.accent)
	return panel
end

function SaveManagerGui:_get_source_slots()
	local source_list = {}
	local manager_instance = manager()
	for slot, source_data in pairs(manager_instance._save_manager_sources or {}) do
		local number = tonumber(slot)
		local exists = source_data == true or (type(source_data) == "table" and source_data.status ~= "FILE_NOT_FOUND" and source_data.status ~= "NO_RESULT")
		if number and number ~= manager_instance.PROGRESS_SLOT and exists then
			table.insert(source_list, number)
		end
	end
	table.sort(source_list, function(a, b) return a > b end)
	return source_list
end

function SaveManagerGui:_get_backups()
	local manager_instance = manager()
	if type(manager_instance.get_local_periodic_backup_entries) ~= "function" then
		return {}, "Backup listing is unavailable"
	end
	local ok, entries, error_text = pcall(manager_instance.get_local_periodic_backup_entries, manager_instance)
	if not ok then
		return {}, tostring(entries)
	end
	return type(entries) == "table" and entries or {}, error_text
end

function SaveManagerGui:refresh()
	if not alive(self._root) then
		return
	end

	self._root:clear()
	self._actions = {}
	self._hovered_action = nil

	local save_manager = manager()
	local slots = Global.save_slots or {}
	local progress_loaded = Global.savefile_manager and Global.savefile_manager.progress_loaded == true
	local active_slot = progress_loaded and tonumber(slots.current_slot) or nil
	local target_slot = tonumber(save_manager._save_manager_target_slot) or active_slot or 1
	local active_slot_label = active_slot and tostring(active_slot) or loc("sblt_cus_save_manager_no_active_slot")
	local max_slots = tonumber(save_manager.max_slots) or 10
	target_slot = math.max(1, math.min(max_slots, target_slot))
	save_manager._save_manager_target_slot = target_slot

	local width = self._root:w()
	local height = self._root:h()
	local margin = 10
	local gap = 12
	local header_h = 58
	local notice_h = save_manager._save_manager_startup_notice and 66 or 0
	local error_h = save_manager._save_manager_error_status and 58 or 0
	local content_y = header_h + notice_h + error_h + (error_h > 0 and 8 or 0) + 6
	local content_h = math.max(150, height - content_y - margin - 44)
	local left_w = math.floor((width - margin * 2 - gap) * 0.39)
	local right_x = margin + left_w + gap
	local right_w = width - right_x - margin

	-- Header
	local header = self._root:panel({ name = "header", x = 0, y = 0, w = width, h = header_h, layer = 205 })
	header:rect({ color = UI.background, alpha = 0.97, layer = -1 })
	self:_add_text(header, "manager_title", loc("sblt_cus_save_manager_title"), 12, 4, width - 250, 28, tweak_data.menu.pd2_medium_font_size, UI.text)
	local active_summary = loc("sblt_cus_save_manager_slot_summary", {
		ACTIVE = active_slot_label,
		TARGET = tostring(target_slot)
	})
	self:_add_text(header, "active_summary", active_summary, 12, 29, width - 250, 22, tweak_data.menu.pd2_small_font_size, UI.muted)
	self:_add_button(header, loc("sblt_cus_save_manager_refresh"), width - 224, 12, 212, 34, "refresh", nil, Color("245247"))

	-- Startup game-version notice replaces the old blocking system dialog.
	local startup_notice = save_manager._save_manager_startup_notice
	if startup_notice then
		local notice = self._root:panel({
			name = "startup_game_version_notice",
			x = margin,
			y = header_h,
			w = width - margin * 2,
			h = notice_h,
			layer = 205
		})
		notice:rect({ color = Color("263544"), alpha = 0.98, layer = -1 })
		notice:rect({ color = UI.warning, w = 3, layer = 1 })
		self:_add_text(notice, "startup_notice_title", startup_notice.title, 12, 2, notice:w() - 24, 22, tweak_data.menu.pd2_small_font_size, UI.warning)
		self:_add_text(notice, "startup_notice_text", startup_notice.text, 12, 25, notice:w() - 24, 38, math.max(12, tweak_data.menu.pd2_small_font_size - 2), UI.text, "left", true)
	end

	-- Error banner
	if error_h > 0 then
		local banner = self._root:panel({ name = "error_banner", x = margin, y = header_h + notice_h, w = width - margin * 2, h = error_h, layer = 205 })
		banner:rect({ color = Color("3C292D"), alpha = 0.98, layer = -1 })
		banner:rect({ color = UI.red, w = 3, layer = 1 })
		self:_add_text(banner, "error_title", loc("sblt_cus_save_manager_error_status", {
			STATUS = tostring(save_manager._save_manager_error_status)
		}), 12, 2, banner:w() - 250, 22, tweak_data.menu.pd2_small_font_size, UI.red)
		local hint = error_hint(save_manager._save_manager_error_status)
		if save_manager._save_manager_error_detail then
			hint = hint .. " " .. tostring(save_manager._save_manager_error_detail)
		end
		self:_add_text(banner, "error_hint", hint, 12, 24, banner:w() - 250, 30, math.max(12, tweak_data.menu.pd2_small_font_size - 2), UI.text)
		if save_manager._save_manager_retry_slot ~= nil then
			self:_add_button(banner, loc("sblt_cus_save_manager_retry"), banner:w() - 232, 5, 220, 30, "retry", nil, Color("56343A"))
		end
	end

	-- Progress slots
	local slots_panel = self:_add_section(self._root, loc("sblt_cus_save_manager_slots_header"), margin, content_y, left_w, content_h)
	local slot_summary = loc("sblt_cus_save_manager_slot_summary", {
		ACTIVE = active_slot_label,
		TARGET = tostring(target_slot)
	})
	self:_add_text(slots_panel, "slot_summary", slot_summary, 10, 31, left_w - 20, 22, tweak_data.menu.pd2_small_font_size, UI.muted)

	local slot_button_y = content_h - 83
	local slot_area_y = 58
	local slot_area_h = math.max(70, slot_button_y - slot_area_y - 8)
	local slot_row_h = math.min(ROW_HEIGHT, math.floor(slot_area_h / math.max(1, max_slots)))
	for slot = 1, max_slots do
		local data = slots[slot]
		local is_filled = type(data) == "table" and count_items(data) > 0
		local is_active = active_slot ~= nil and slot == active_slot
		local is_target = slot == target_slot
		local markers = ""
		if is_active then markers = markers .. "  [" .. loc("sblt_cus_save_manager_marker_active") .. "]" end
		if is_target then markers = markers .. "  [" .. loc("sblt_cus_save_manager_marker_target") .. "]" end
		local title = string.format("%s %02d%s", loc("sblt_cus_save_manager_slot_prefix"), slot, markers)
		local subtitle = loc("sblt_cus_save_manager_empty")
		local accent = UI.muted
		if is_filled then
			subtitle = data.game_version and tostring(data.game_version) or ""
			if data.save_time then
				subtitle = subtitle ~= "" and (subtitle .. "  |  " .. tostring(data.save_time)) or tostring(data.save_time)
			end
			if subtitle == "" then subtitle = loc("sblt_cus_save_manager_slot_filled_help") end
			accent = is_active and UI.green or (is_target and UI.accent or UI.blue)
		end
		self:_add_row(slots_panel, title, subtitle, 8, slot_area_y + (slot - 1) * slot_row_h, left_w - 16, slot_row_h - 2, "select_slot", slot, accent)
	end

	self:_add_button(slots_panel, loc("sblt_cus_save_manager_load_selected"), 8, content_h - 77, left_w - 16, 32, "load_slot", target_slot, Color("245247"))
	self:_add_button(slots_panel, loc("sblt_cus_save_manager_start_fresh"), 8, content_h - 39, left_w - 16, 30, "fresh_slot", target_slot, Color("49353A"))

	-- Import list and local backups share the right column.
	local right_gap = 10
	local import_h = math.floor((content_h - right_gap) * 0.57)
	local backup_h = content_h - import_h - right_gap
	local imports_panel = self:_add_section(self._root, loc("sblt_cus_save_manager_import_header"), right_x, content_y, right_w, import_h)
	local import_slots = self:_get_source_slots()
	local import_row_y = 38
	local import_rows_h = import_h - 72
	local import_row_count = math.max(1, math.floor(import_rows_h / 31))
	local import_pages = math.max(1, math.ceil(#import_slots / import_row_count))
	self._import_page = math.max(1, math.min(self._import_page or 1, import_pages))
	if save_manager._save_manager_scan_loading then
		self:_add_text(imports_panel, "import_scanning", loc("sblt_cus_save_manager_scanning"), 12, 43, right_w - 24, 34, tweak_data.menu.pd2_small_font_size, UI.muted)
	elseif save_manager._save_manager_scan_error then
		self:_add_text(imports_panel, "import_error", loc("sblt_cus_save_manager_scan_error") .. ": " .. tostring(save_manager._save_manager_scan_error), 12, 43, right_w - 24, 42, tweak_data.menu.pd2_small_font_size, UI.red)
	elseif #import_slots == 0 then
		self:_add_text(imports_panel, "import_empty", loc("sblt_cus_save_manager_no_external"), 12, 43, right_w - 24, 34, tweak_data.menu.pd2_small_font_size, UI.muted)
	else
		local first = (self._import_page - 1) * import_row_count + 1
		local last = math.min(#import_slots, first + import_row_count - 1)
		for index = first, last do
			local source_slot = import_slots[index]
			local source_label = external_slot_names[source_slot] or loc("sblt_cus_save_manager_external")
			local title = string.format("save%03d.sav  -  %s", source_slot, source_label)
			local subtitle = loc("sblt_cus_save_manager_import_help", {SLOT = tostring(target_slot)})
			self:_add_row(imports_panel, title, subtitle, 8, import_row_y + (index - first) * 31, right_w - 16, 29, "import", source_slot, UI.blue)
		end
	end
	if import_pages > 1 then
		self:_add_button(imports_panel, "<", right_w - 104, import_h - 29, 38, 23, "page_import", -1)
		self:_add_text(imports_panel, "import_page", string.format("%d / %d", self._import_page, import_pages), right_w - 64, import_h - 29, 28, 23, tweak_data.menu.pd2_small_font_size, UI.muted, "center")
		self:_add_button(imports_panel, ">", right_w - 32, import_h - 29, 24, 23, "page_import", 1)
	end

	local backups_panel = self:_add_section(self._root, loc("sblt_cus_save_manager_backups_header"), right_x, content_y + import_h + right_gap, right_w, backup_h)
	local backups, backup_error = self:_get_backups()
	save_manager._save_manager_backup_entries = backups
	local backup_row_y = 38
	local backup_rows_h = backup_h - 72
	local backup_row_count = math.max(1, math.floor(backup_rows_h / 31))
	local backup_pages = math.max(1, math.ceil(#backups / backup_row_count))
	self._backup_page = math.max(1, math.min(self._backup_page or 1, backup_pages))
	if #backups == 0 then
		local empty_text = loc("sblt_cus_save_manager_no_backups")
		if backup_error then empty_text = empty_text .. "  " .. tostring(backup_error) end
		self:_add_text(backups_panel, "backup_empty", empty_text, 12, 43, right_w - 24, 34, tweak_data.menu.pd2_small_font_size, UI.muted)
	else
		local first = (self._backup_page - 1) * backup_row_count + 1
		local last = math.min(#backups, first + backup_row_count - 1)
		for index = first, last do
			local entry = backups[index]
			local kind = loc("sblt_cus_backup_" .. tostring(entry.kind))
			local title = string.format("%s  -  %s  -  %s", kind, tostring(entry.key), format_size(entry.size))
			local subtitle = loc("sblt_cus_save_manager_backup_help")
			self:_add_row(backups_panel, title, subtitle, 8, backup_row_y + (index - first) * 31, right_w - 16, 29, "restore_backup", index, UI.warning)
		end
	end
	if backup_pages > 1 then
		self:_add_button(backups_panel, "<", right_w - 104, backup_h - 29, 38, 23, "page_backup", -1)
		self:_add_text(backups_panel, "backup_page", string.format("%d / %d", self._backup_page, backup_pages), right_w - 64, backup_h - 29, 28, 23, tweak_data.menu.pd2_small_font_size, UI.muted, "center")
		self:_add_button(backups_panel, ">", right_w - 32, backup_h - 29, 24, 23, "page_backup", 1)
	end
end

function SaveManagerGui:_find_action(x, y)
	for index = #self._actions, 1, -1 do
		local action = self._actions[index]
		if action.panel and alive(action.panel) and action.panel:inside(x, y) then
			return action
		end
	end
	return nil
end

function SaveManagerGui:_handle_action(action)
	local save_manager = manager()
	local target_slot = tonumber(save_manager._save_manager_target_slot) or 1
	local data = action.data

	if action.action == "select_slot" then
		save_manager._save_manager_target_slot = tonumber(data) or target_slot
		self:refresh()
	elseif action.action == "load_slot" then
		save_manager:_save_manager_load_selected_slot(target_slot)
	elseif action.action == "fresh_slot" then
		save_manager:_save_manager_start_fresh(target_slot)
	elseif action.action == "import" then
		save_manager:_save_manager_import(tonumber(data), target_slot)
	elseif action.action == "restore_backup" then
		local entry = save_manager._save_manager_backup_entries and save_manager._save_manager_backup_entries[tonumber(data)]
		if entry then
			save_manager:_save_manager_restore_backup(entry, target_slot)
		end
	elseif action.action == "retry" then
		save_manager:_save_manager_retry()
	elseif action.action == "refresh" then
		save_manager:_save_manager_refresh_sources()
	elseif action.action == "page_import" then
		self._import_page = math.max(1, self._import_page + tonumber(data))
		self:refresh()
	elseif action.action == "page_backup" then
		self._backup_page = math.max(1, self._backup_page + tonumber(data))
		self:refresh()
	end
end

function SaveManagerGui:mouse_moved(button, x, y)
	local used, pointer = SaveManagerGui.super.mouse_moved(self, button, x, y)
	if used then return used, pointer end
	if managers.menu_scene and managers.menu_scene:input_focus() then return false end

	local hovered
	for index = #self._actions, 1, -1 do
		local action = self._actions[index]
		if action.panel and alive(action.panel) then
			local inside = action.panel:inside(x, y)
			if inside then
				hovered = action
			end
			if action.background then
				action.background:set_color(inside and UI.border or action.base_color)
			end
		end
	end

	if hovered and hovered ~= self._hovered_action then
		self._hovered_action = hovered
		if managers.menu_component then managers.menu_component:post_event("highlight") end
	elseif not hovered then
		self._hovered_action = nil
	end
	return hovered ~= nil, hovered and "link" or nil
end

function SaveManagerGui:mouse_pressed(button, x, y)
	SaveManagerGui.super.mouse_pressed(self, button, x, y)
	if button ~= LEFT_MOUSE then return end
	if managers.menu_scene and managers.menu_scene:input_focus() then return false end

	local action = self:_find_action(x, y)
	if action then
		self:_handle_action(action)
		return true
	end
end

function SaveManagerGui:mouse_clicked(o, button, x, y)
	local back_button = self._panel and self._panel:child("back_button")
	local save_manager = manager()
	if back_button and alive(back_button) and back_button:inside(x, y)
		and save_manager and type(save_manager._save_manager_requires_slot_selection) == "function"
		and save_manager:_save_manager_requires_slot_selection() then
		save_manager:_save_manager_confirm_slot_selection_exit()
		return true
	end

	return SaveManagerGui.super.mouse_clicked(self, o, button, x, y)
end

function SaveManagerGui:mouse_released(button, x, y)
	return SaveManagerGui.super.mouse_released(self, button, x, y)
end

function SaveManagerGui:_scroll_list(direction, x, y)
	if not alive(self._root) or not self._root:inside(x, y) then
		return
	end

	local width = self._root:w()
	local height = self._root:h()
	local margin = 10
	local gap = 12
	local header_h = 58
	local save_manager = manager()
	local notice_h = save_manager._save_manager_startup_notice and 66 or 0
	local error_h = save_manager._save_manager_error_status and 58 or 0
	local content_y = header_h + notice_h + error_h + (error_h > 0 and 8 or 0) + 6
	local content_h = math.max(150, height - content_y - margin - 44)
	local left_w = math.floor((width - margin * 2 - gap) * 0.39)
	local right_x = margin + left_w + gap
	local import_h = math.floor((content_h - 10) * 0.57)
	local backup_y = content_y + import_h + 10

	if x < right_x then
		return
	elseif y >= backup_y then
		self._backup_page = math.max(1, self._backup_page + direction)
	else
		self._import_page = math.max(1, self._import_page + direction)
	end
	self:refresh()
end

function SaveManagerGui:mouse_wheel_up(x, y)
	self:_scroll_list(-1, x, y)
end

function SaveManagerGui:mouse_wheel_down(x, y)
	self:_scroll_list(1, x, y)
end

-- CoreMenuData loads this node into both the main menu and pause menu trees.
Hooks:Add("CoreMenuData.LoadDataMenu", "SBLT_CUS_SaveManager.LoadDataMenu", function(menu_id, menu)
	if menu_id == "start_menu" or menu_id == "menu_main" or menu_id == "pause_menu" then
		table.insert(menu, {
			["_meta"] = "node",
			["name"] = SAVE_MANAGER_NODE,
			["menu_components"] = "open_sblt_cus_save_manager",
			["back_callback"] = "sblt_cus_save_manager_back",
			["no_item_parent"] = true,
			["no_menu_wrapper"] = true,
			["scene_state"] = menu_id == "start_menu" and "blackmarket_item" or nil,
			[1] = { ["_meta"] = "default_item", ["name"] = "back" }
		})
	end
end)

local function add_save_manager_menu_item(options_node)
	if not options_node then
		return
	end

	-- The manager belongs inside Options, above every regular setting.
	if not options_node:item(SAVE_MANAGER_NODE) then
		MenuHelper:AddMenuItem(
			options_node,
			SAVE_MANAGER_NODE,
			"sblt_cus_save_manager_menu",
			"sblt_cus_save_manager_help",
			1
		)
	end

	-- Keep a visible gap between the manager shortcut and normal Options entries.
	if not options_node:item("sblt_cus_save_manager_spacing") then
		local divider = options_node:create_item({
			type = "MenuItemDivider",
			size = 18,
			no_text = true
		}, {
			name = "sblt_cus_save_manager_spacing",
			text_id = "",
			localize = false
		})
		options_node:insert_item(divider, 2)
	end
end

Hooks:Add("MenuManagerBuildCustomMenus", "SBLT_CUS_SaveManager.AddMenuItems", function(_, nodes)
	if not nodes then return end
	add_save_manager_menu_item(nodes.options)
end)

-- The parent Options node has no menu_components entry of its own, so the
-- engine does not automatically call set_active_components() when navigating
-- back to it. Close the custom component explicitly before the node is popped.
function MenuCallbackHandler:sblt_cus_save_manager_back()
	local component_manager = managers and managers.menu_component
	if component_manager and type(component_manager.close_open_sblt_cus_save_manager_gui) == "function" then
		component_manager:close_open_sblt_cus_save_manager_gui()
	end
end

MenuHelper:AddComponent("open_sblt_cus_save_manager", SaveManagerGui)
