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

	self:_sync_startup_exit_button()

	self._import_page = 1
	self._slot_page = 1
	self._backup_page_by_kind = {daily = 1, weekly = 1, monthly = 1}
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

function SaveManagerGui:_sync_startup_exit_button()
	local save_manager = manager()
	local requires_slot_selection = save_manager
		and type(save_manager._save_manager_requires_slot_selection) == "function"
		and save_manager:_save_manager_requires_slot_selection()

	if not requires_slot_selection then
		return
	end

	local back_button = self._panel:child("back_button")
	if alive(back_button) then
		-- Remove the native hit target as well as its text. The base class
		-- checks this child directly in mouse_clicked(), even when hidden.
		self._panel:remove(back_button)
	end

	local fullscreen_back = self._fullscreen_panel and self._fullscreen_panel:child("back_button")
	if alive(fullscreen_back) then
		fullscreen_back:hide()
	end

	if alive(self._startup_exit_button) then
		return
	end

	local exit_width = math.min(300, self._panel:w() - 24)
	local exit_height = math.max(36, tweak_data.menu.pd2_large_font_size + 4)
	self._startup_exit_button = self._panel:panel({
		name = "sblt_cus_save_manager_startup_exit",
		x = self._panel:w() - exit_width - 12,
		y = self._panel:h() - exit_height - 6,
		w = exit_width,
		h = exit_height,
		layer = 220
	})
	self._startup_exit_button:text({
		name = "label",
		x = 0,
		y = 0,
		w = exit_width,
		h = exit_height,
		text = utf8.to_upper(loc("sblt_cus_slot_selection_exit_button")),
		font = tweak_data.menu.pd2_large_font,
		font_size = tweak_data.menu.pd2_large_font_size,
		color = tweak_data.screen_colors.button_stage_3 or UI.accent,
		align = "right",
		vertical = "center",
		blend_mode = "add",
		layer = 1
	})
end

function SaveManagerGui:_add_button(parent, label, x, y, w, h, action, data, color, disabled)
	local button = parent:panel({
		x = x, y = y, w = w, h = h,
		layer = 20
	})
	local base_color = color or UI.panel_alt
	local background = button:rect({
		color = base_color,
		alpha = 1,
		layer = -1
	})
	self:_add_text(button, "label", label, 6, 0, w - 12, h, tweak_data.menu.pd2_small_font_size, disabled and UI.muted or UI.text, "center")
	if action and not disabled then
		self._actions[#self._actions + 1] = {
			panel = button,
			background = background,
			action = action,
			data = data,
			base_color = base_color
		}
	end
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
	local has_subtitle = subtitle and subtitle ~= ""
	local title_y = has_subtitle and 1 or 0
	local title_h = has_subtitle and math.floor(h * 0.55) or h
	self:_add_text(row, "title", title, 10, title_y, w - 18, title_h, tweak_data.menu.pd2_small_font_size, UI.text)
	if has_subtitle then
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

function SaveManagerGui:_add_slot_row(parent, slot, title, subtitle, x, y, w, h, accent)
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

	local delete_width = 27
	local text_width = w - delete_width - 35
	local title_height = math.floor(h * 0.56)
	local title_text = self:_add_text(row, "title", tostring(slot), 10, 0, text_width, title_height, tweak_data.menu.pd2_small_font_size, UI.text)
	if subtitle and subtitle ~= "" then
		self:_add_text(row, "subtitle", subtitle, 10, math.floor(h * 0.52), text_width, math.floor(h * 0.44), math.max(11, tweak_data.menu.pd2_small_font_size - 4), UI.muted)
	end

	-- Clicking the row body selects it. Clicking its identifier edits the
	-- actual table key in-place rather than a separate display label.
	self._actions[#self._actions + 1] = {
		panel = row,
		background = background,
		action = "select_slot",
		data = slot,
		base_color = UI.panel_alt
	}
	local edit_hit_area = row:panel({
		x = 6, y = 0, w = text_width + 8, h = h,
		layer = 12
	})
	self._actions[#self._actions + 1] = {
		panel = edit_hit_area,
		action = "edit_slot_id",
		data = {
			slot = slot,
			row = row,
			title_text = title_text,
			text_width = text_width,
			title_height = title_height,
			height = h
		}
	}

	self:_add_button(
		row,
		"X",
		w - delete_width - 4,
		4,
		delete_width,
		h - 8,
		"delete_slot",
		slot,
		Color("56343A")
	)
	return row
end
function SaveManagerGui:_add_add_slot_row(parent, x, y, w, h)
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
		color = UI.accent,
		layer = 1
	})
	self:_add_text(
		row,
		"add_slot_title",
		loc("sblt_cus_save_manager_add_slot_row"),
		10,
		0,
		w - 18,
		h,
		tweak_data.menu.pd2_small_font_size,
		UI.text
	)
	self._actions[#self._actions + 1] = {
		panel = row,
		background = background,
		action = "add_slot",
		base_color = UI.panel_alt
	}
	return row
end

function SaveManagerGui:_begin_slot_identifier_edit(data)
	if self._slot_identifier_edit or type(data) ~= "table" or not alive(data.row) then
		return false
	end

	if alive(data.title_text) then
		data.title_text:hide()
	end

	local width = math.max(48, data.text_width or data.row:w() - 44)
	local height = math.max(18, data.title_height or math.floor(data.row:h() * 0.56))
	local panel = data.row:panel({
		x = 7,
		y = 0,
		w = width,
		h = height,
		layer = 25
	})
	panel:rect({color = UI.background, alpha = 1, layer = -1})
	panel:rect({color = UI.accent, h = 1, layer = 1})
	local text = panel:text({
		x = 6,
		y = 0,
		w = width - 12,
		h = height,
		text = tostring(data.slot),
		font = tweak_data.menu.pd2_medium_font,
		font_size = tweak_data.menu.pd2_small_font_size,
		color = UI.text,
		align = "left",
		vertical = "center",
		layer = 2
	})
	local length = utf8.len(text:text())
	text:set_selection(0, length)
	local caret = panel:rect({
		name = "slot_identifier_caret",
		x = 0,
		y = 2,
		w = 2,
		h = height - 4,
		color = UI.accent,
		layer = 5
	})

	local active_menu = managers.menu and managers.menu:active_menu()
	local menu_input = active_menu and active_menu.input
	self._slot_identifier_edit = {
		slot = data.slot,
		panel = panel,
		text = text,
		caret = caret,
		menu_input = menu_input
	}

	if menu_input then
		menu_input:set_back_enabled(false)
		menu_input:accept_input(false)
		menu_input:deactivate_mouse()
	end
	self._ws:connect_keyboard(Input:keyboard())
	panel:key_press(callback(self, self, "_slot_identifier_key_press"))
	panel:enter_text(callback(self, self, "_slot_identifier_enter_text"))
	panel:key_release(callback(self, self, "_slot_identifier_key_release"))
	self:_update_slot_identifier_caret()
	if managers.menu_component then
		managers.menu_component:post_event("menu_enter")
	end
	return true
end

function SaveManagerGui:_update_slot_identifier_caret()
	local edit = self._slot_identifier_edit
	if not edit or not alive(edit.text) or not alive(edit.caret) then
		return
	end

	local x, y, w, h = edit.text:selection_rect()
	if utf8.len(edit.text:text()) == 0 then
		x = edit.text:world_x()
		y = edit.text:world_y()
	end
	h = edit.text:h()
	edit.caret:set_world_shape(x, y + 2, math.max(2, w), math.max(1, h - 4))
end

function SaveManagerGui:_replace_slot_identifier_text(value)
	local edit = self._slot_identifier_edit
	if not edit or type(value) ~= "string" then
		return
	end

	value = value:gsub("[%c]", "")
	local selection_start, selection_end = edit.text:selection()
	local current_length = utf8.len(edit.text:text()) - math.abs(selection_end - selection_start)
	local available = math.max(0, 48 - current_length)
	if available <= 0 then
		return
	end

	edit.text:replace_text(utf8.sub(value, 1, available))
	self:_update_slot_identifier_caret()
end

function SaveManagerGui:_slot_identifier_enter_text(o, value)
	self:_replace_slot_identifier_text(value)
end

function SaveManagerGui:_slot_identifier_key_press(o, key)
	local edit = self._slot_identifier_edit
	if not edit then
		return
	end

	if key == Idstring("enter") then
		self:_finish_slot_identifier_edit(true)
		return
	elseif key == Idstring("esc") then
		self:_finish_slot_identifier_edit(false)
		return
	end

	local text = edit.text
	local selection_start, selection_end = text:selection()
	local length = utf8.len(text:text())

	if key == Idstring("backspace") then
		if selection_start == selection_end and selection_start > 0 then
			text:set_selection(selection_start - 1, selection_end)
		end
		text:replace_text("")
	elseif key == Idstring("delete") then
		if selection_start == selection_end and selection_start < length then
			text:set_selection(selection_start, selection_end + 1)
		end
		text:replace_text("")
	elseif key == Idstring("left") then
		if selection_start < selection_end then
			text:set_selection(selection_start, selection_start)
		elseif selection_start > 0 then
			text:set_selection(selection_start - 1, selection_start - 1)
		end
	elseif key == Idstring("right") then
		if selection_start < selection_end then
			text:set_selection(selection_end, selection_end)
		elseif selection_start < length then
			text:set_selection(selection_start + 1, selection_start + 1)
		end
	elseif key == Idstring("home") then
		text:set_selection(0, 0)
	elseif key == Idstring("end") then
		text:set_selection(length, length)
	elseif key == Idstring("a") and self._slot_identifier_ctrl then
		text:set_selection(0, length)
	elseif key == Idstring("insert") or (key == Idstring("v") and self._slot_identifier_ctrl) then
		local clipboard = Application:get_clipboard() or ""
		self:_replace_slot_identifier_text(clipboard)
		return
	elseif key == Idstring("left ctrl") or key == Idstring("right ctrl") then
		self._slot_identifier_ctrl = true
	end
	self:_update_slot_identifier_caret()
end

function SaveManagerGui:_slot_identifier_key_release(o, key)
	if key == Idstring("left ctrl") or key == Idstring("right ctrl") then
		self._slot_identifier_ctrl = false
	end
end

function SaveManagerGui:_finish_slot_identifier_edit(commit)
	local edit = self._slot_identifier_edit
	if not edit then
		return false
	end

	local new_id = edit.text:text()
	self._slot_identifier_edit = nil
	self._slot_identifier_ctrl = nil
	self._ws:disconnect_keyboard()
	if alive(edit.panel) then
		edit.panel:key_press(nil)
		edit.panel:enter_text(nil)
		edit.panel:key_release(nil)
	end

	if edit.menu_input then
		edit.menu_input:activate_mouse()
		edit.menu_input:accept_input(true)
		local save_manager = manager()
		local back_enabled = not (save_manager
			and type(save_manager._save_manager_requires_slot_selection) == "function"
			and save_manager:_save_manager_requires_slot_selection())
		edit.menu_input:set_back_enabled(back_enabled)
	end
	if managers.menu_component then
		managers.menu_component:post_event("menu_exit")
	end

	if commit then
		manager():_save_manager_rename_slot(edit.slot, new_id)
	end
	self:refresh()
	return true
end

function SaveManagerGui:_get_progress_slots(slots)
	local indices = {}
	for key, data in pairs(slots or {}) do
		local valid_key = (type(key) == "number" and key > 0 and key == math.floor(key))
			or (type(key) == "string" and key ~= "" and tonumber(key) == nil and key ~= "current_slot" and key ~= "_sblt_cus_slot_names")
		if valid_key and type(data) == "table" then
			-- Include empty placeholders created by Add Slot.
			table.insert(indices, key)
		end
	end
	table.sort(indices, function(a, b)
		return utf8.to_lower(tostring(a)) < utf8.to_lower(tostring(b))
	end)
	return indices
end

function SaveManagerGui:_add_section(parent, title, x, y, w, h, description)
	local panel = parent:panel({
		x = x, y = y, w = w, h = h,
		layer = 5
	})
	panel:rect({ color = UI.panel, alpha = 0.97, layer = -1 })
	panel:rect({ color = UI.border, h = 2, layer = 1 })
	self:_add_text(panel, "section_title", title, 10, 3, w - 20, 23, tweak_data.menu.pd2_small_font_size, UI.accent)
	if description and description ~= "" then
		self:_add_text(panel, "section_description", description, 10, 25, w - 20, 19, math.max(12, tweak_data.menu.pd2_small_font_size - 3), UI.muted)
	end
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

	self:_sync_startup_exit_button()
	self._root:clear()
	self._actions = {}
	self._hovered_action = nil

	local save_manager = manager()
	local slots = Global.save_slots or {}
	local progress_loaded = Global.savefile_manager and Global.savefile_manager.progress_loaded == true
	local active_slot = progress_loaded and slots.current_slot or nil
	local occupied_slots = self:_get_progress_slots(slots)
	local selection_required = save_manager
		and type(save_manager._save_manager_requires_slot_selection) == "function"
		and save_manager:_save_manager_requires_slot_selection()
	local target_slot = save_manager._save_manager_target_slot or active_slot
	if not target_slot and not selection_required then
		target_slot = occupied_slots[1]
	end
	local active_slot_label = active_slot and tostring(active_slot) or loc("sblt_cus_save_manager_no_active_slot")
	local target_slot_label = target_slot and tostring(target_slot) or loc("sblt_cus_choose_slot")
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
		TARGET = target_slot_label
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

	-- Progress slots use their actual editable table keys as identifiers.
	-- Empty placeholders are listed but initialized only after explicit loading.
	local slots_panel = self:_add_section(
		self._root,
		loc("sblt_cus_save_manager_slots_header"),
		margin,
		content_y,
		left_w,
		content_h,
		loc("sblt_cus_save_manager_slots_help")
	)
	local slot_summary = loc("sblt_cus_save_manager_slot_summary", {
		ACTIVE = active_slot_label,
		TARGET = target_slot_label
})
	self:_add_text(slots_panel, "slot_summary", slot_summary, 10, 44, left_w - 108, 18, math.max(11, tweak_data.menu.pd2_small_font_size - 3), UI.muted)

	local slot_button_y = content_h - 68
	local start_fresh_button_y = content_h - 35
	local add_slot_row_height = 36
	local add_slot_y_limit = content_h - 103
	local slot_area_y = 66
	local slot_row_height = 36
	local slot_rows_h = slot_row_height + 3
	-- Reserve space for one Add Slot row, placed only after the final profile.
	local slot_area_h = math.max(slot_rows_h, add_slot_y_limit - slot_area_y - add_slot_row_height - 7)
	local slot_rows_per_page = math.max(1, math.floor(slot_area_h / slot_rows_h))
	local slot_pages = math.max(1, math.ceil(#occupied_slots / slot_rows_per_page))
	self._slot_page = math.max(1, math.min(tonumber(self._slot_page) or 1, slot_pages))
	self._slot_page_count = slot_pages
	self._slot_rows_per_page = slot_rows_per_page

	if slot_pages > 1 then
		self:_add_button(slots_panel, "<", left_w - 94, 42, 24, 22, "page_slots", -1, Color("263744"))
		self:_add_text(slots_panel, "slot_page", string.format("%d/%d", self._slot_page, slot_pages), left_w - 68, 42, 38, 22, math.max(11, tweak_data.menu.pd2_small_font_size - 4), UI.muted, "center")
		self:_add_button(slots_panel, ">", left_w - 29, 42, 21, 22, "page_slots", 1, Color("263744"))
	end

	if #occupied_slots == 0 then
		self:_add_text(
			slots_panel,
			"slot_list_empty",
			loc("sblt_cus_save_manager_no_progress_slots"),
			12,
			slot_area_y + 18,
			left_w - 24,
			52,
			math.max(12, tweak_data.menu.pd2_small_font_size - 2),
			UI.muted,
			"center",
			true
		)
	else
		local first = (self._slot_page - 1) * slot_rows_per_page + 1
		local last = math.min(#occupied_slots, first + slot_rows_per_page - 1)
		for index = first, last do
			local slot = occupied_slots[index]
			local data = slots[slot]
			local is_active = active_slot ~= nil and slot == active_slot
			local is_target = target_slot ~= nil and tostring(slot) == tostring(target_slot)
			local markers = ""
			if is_active then markers = markers .. "  [" .. loc("sblt_cus_save_manager_marker_active") .. "]" end
			if is_target then markers = markers .. "  [" .. loc("sblt_cus_save_manager_marker_target") .. "]" end
			local title = tostring(slot) .. markers
			local subtitle = data.game_version and tostring(data.game_version) or ""
			if data.save_time then
				subtitle = subtitle ~= "" and (subtitle .. "  |  " .. tostring(data.save_time)) or tostring(data.save_time)
			elseif count_items(data) == 0 then
				subtitle = loc("sblt_cus_save_manager_empty")
			end
			local accent = is_active and UI.green or (is_target and UI.accent or UI.blue)
			self:_add_slot_row(
				slots_panel,
				slot,
				title,
				subtitle,
				8,
				slot_area_y + (index - first) * slot_rows_h,
				left_w - 16,
				slot_row_height,
				accent
			)
		end
	end

	local visible_slot_count = math.min(#occupied_slots - (self._slot_page - 1) * slot_rows_per_page, slot_rows_per_page)
	local is_last_slot_page = self._slot_page == slot_pages
	if is_last_slot_page then
		local add_slot_y = slot_area_y + visible_slot_count * slot_rows_h + 3
		if #occupied_slots == 0 then
			add_slot_y = slot_area_y + 76
		end
		self:_add_add_slot_row(slots_panel, 8, add_slot_y, left_w - 16, add_slot_row_height)
	end

	local load_label = target_slot and loc("sblt_cus_save_manager_load_selected") or loc("sblt_cus_choose_slot")
	self:_add_button(
		slots_panel,
		load_label,
		8,
		slot_button_y,
		left_w - 16,
		28,
		target_slot and "load_slot" or nil,
		target_slot,
		target_slot and Color("245247") or Color("303943"),
		not target_slot
	)
	self:_add_button(
		slots_panel,
		loc("sblt_cus_save_manager_start_fresh"),
		8,
		start_fresh_button_y,
		left_w - 16,
		27,
		target_slot and "fresh_slot" or nil,
		target_slot,
		target_slot and Color("49353A") or Color("303943"),
		not target_slot
	)

	-- Native save imports.
	local right_gap = 10
	local import_h = math.floor((content_h - right_gap) * 0.57)
	local backup_h = content_h - import_h - right_gap
	local imports_panel = self:_add_section(
		self._root,
		loc("sblt_cus_save_manager_import_header"),
		right_x,
		content_y,
		right_w,
		import_h,
		loc("sblt_cus_save_manager_import_help", {SLOT = target_slot_label})
	)
	local import_slots = self:_get_source_slots()
	local import_row_y = 51
	local import_rows_h = import_h - 86
	local import_row_height = 27
	local import_row_count = math.max(1, math.floor(import_rows_h / (import_row_height + 3)))
	local import_pages = math.max(1, math.ceil(#import_slots / import_row_count))
	self._import_page = math.max(1, math.min(self._import_page or 1, import_pages))
	if save_manager._save_manager_scan_loading then
		self:_add_text(imports_panel, "import_scanning", loc("sblt_cus_save_manager_scanning"), 12, 52, right_w - 24, 34, tweak_data.menu.pd2_small_font_size, UI.muted)
	elseif save_manager._save_manager_scan_error then
		self:_add_text(imports_panel, "import_error", loc("sblt_cus_save_manager_scan_error") .. ": " .. tostring(save_manager._save_manager_scan_error), 12, 52, right_w - 24, 42, tweak_data.menu.pd2_small_font_size, UI.red)
	elseif #import_slots == 0 then
		self:_add_text(imports_panel, "import_empty", loc("sblt_cus_save_manager_no_external"), 12, 52, right_w - 24, 34, tweak_data.menu.pd2_small_font_size, UI.muted)
	else
		local first = (self._import_page - 1) * import_row_count + 1
		local last = math.min(#import_slots, first + import_row_count - 1)
		for index = first, last do
			local source_slot = import_slots[index]
			local source_label = external_slot_names[source_slot] or loc("sblt_cus_save_manager_external")
			local title = string.format("save%03d.sav  -  %s", source_slot, source_label)
			self:_add_row(imports_panel, title, nil, 8, import_row_y + (index - first) * (import_row_height + 3), right_w - 16, import_row_height, target_slot and "import" or nil, source_slot, UI.blue)
		end
	end
	if import_pages > 1 then
		self:_add_button(imports_panel, "<", right_w - 104, import_h - 29, 38, 23, "page_import", -1)
		self:_add_text(imports_panel, "import_page", string.format("%d / %d", self._import_page, import_pages), right_w - 64, import_h - 29, 28, 23, tweak_data.menu.pd2_small_font_size, UI.muted, "center")
		self:_add_button(imports_panel, ">", right_w - 32, import_h - 29, 24, 23, "page_import", 1)
	end

	-- Local backups are grouped into independent Daily, Weekly and Monthly columns.
	local backups_panel = self:_add_section(
		self._root,
		loc("sblt_cus_save_manager_backups_header"),
		right_x,
		content_y + import_h + right_gap,
		right_w,
		backup_h,
		loc("sblt_cus_save_manager_backups_help")
	)
	local all_backups, backup_error = self:_get_backups()
	local backup_groups = {daily = {}, weekly = {}, monthly = {}}
	for _, entry in ipairs(all_backups) do
		local group = backup_groups[entry.kind]
		if group then
			table.insert(group, entry)
		end
	end

	local backup_kinds = {"daily", "weekly", "monthly"}
	local backup_flat = {}
	local backup_indices = {daily = {}, weekly = {}, monthly = {}}
	for _, kind in ipairs(backup_kinds) do
		local group = backup_groups[kind]
		-- Keys are zero-padded ISO dates/weeks/months, so descending string
		-- order is chronological with the newest backup at the top.
		table.sort(group, function(a, b)
			return tostring(a.key) > tostring(b.key)
		end)
		for _, entry in ipairs(group) do
			table.insert(backup_flat, entry)
			backup_indices[kind][#backup_indices[kind] + 1] = #backup_flat
		end
	end
	save_manager._save_manager_backup_entries = backup_flat

	local column_gap = 8
	local column_width = math.floor((right_w - column_gap * 2) / 3)
	local column_header_y = 49
	local backup_row_y = 73
	local backup_row_height = 24
	local pager_y = backup_h - 28
	local backup_rows_h = math.max(backup_row_height, pager_y - backup_row_y - 5)
	local backup_row_count = math.max(1, math.floor(backup_rows_h / (backup_row_height + 3)))

	for column_index, kind in ipairs(backup_kinds) do
		local column_x = (column_index - 1) * (column_width + column_gap) + 4
		if column_index > 1 then
			backups_panel:rect({
				x = column_x - math.floor(column_gap / 2),
				y = 49,
				w = 1,
				h = backup_h - 58,
				color = UI.border,
				layer = 2
			})
		end
		self:_add_text(
			backups_panel,
			"backup_group_" .. kind,
			loc("sblt_cus_save_manager_backup_" .. kind),
			column_x,
			column_header_y,
			column_width - 10,
			20,
			tweak_data.menu.pd2_small_font_size,
			UI.warning
		)

		local group = backup_groups[kind]
		local page = math.max(1, tonumber(self._backup_page_by_kind[kind]) or 1)
		local page_count = math.max(1, math.ceil(#group / backup_row_count))
		page = math.min(page, page_count)
		self._backup_page_by_kind[kind] = page

		if #group == 0 then
			local empty_text = loc("sblt_cus_save_manager_no_backups")
			if backup_error then empty_text = empty_text .. " " .. tostring(backup_error) end
			self:_add_text(backups_panel, "backup_empty_" .. kind, empty_text, column_x, backup_row_y, column_width - 10, 36, math.max(12, tweak_data.menu.pd2_small_font_size - 3), UI.muted, "left", true)
		else
			local first = (page - 1) * backup_row_count + 1
			local last = math.min(#group, first + backup_row_count - 1)
			for index = first, last do
				local entry = group[index]
				local title = string.format("%s  -  %s", tostring(entry.key), format_size(entry.size))
				self:_add_row(
					backups_panel,
					title,
					nil,
					column_x,
					backup_row_y + (index - first) * (backup_row_height + 3),
					column_width - 12,
					backup_row_height,
					target_slot and "restore_backup" or nil,
					backup_indices[kind][index],
					UI.warning
				)
			end
		end

		if page_count > 1 then
			local pager_x = column_x + column_width - 80
			self:_add_button(backups_panel, "<", pager_x, pager_y, 23, 21, "page_backup", {kind = kind, delta = -1})
			self:_add_text(backups_panel, "backup_page_" .. kind, string.format("%d/%d", page, page_count), pager_x + 25, pager_y, 25, 21, math.max(11, tweak_data.menu.pd2_small_font_size - 4), UI.muted, "center")
			self:_add_button(backups_panel, ">", pager_x + 51, pager_y, 23, 21, "page_backup", {kind = kind, delta = 1})
		end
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
	local target_slot = save_manager._save_manager_target_slot
	local data = action.data

	if action.action == "select_slot" then
		save_manager._save_manager_target_slot = data
		self:refresh()
	elseif action.action == "edit_slot_id" then
		save_manager._save_manager_target_slot = data.slot
		self:_begin_slot_identifier_edit(data)
	elseif action.action == "load_slot" then
		if target_slot then
			save_manager:_save_manager_load_selected_slot(target_slot)
		end
	elseif action.action == "delete_slot" then
		save_manager:_save_manager_delete_slot(data)
	elseif action.action == "add_slot" then
		save_manager:_save_manager_add_slot()
	elseif action.action == "fresh_slot" then
		if target_slot then
			save_manager:_save_manager_start_fresh(target_slot)
		end
	elseif action.action == "import" then
		if target_slot then
			save_manager:_save_manager_import(tonumber(data), target_slot)
		end
	elseif action.action == "restore_backup" then
		local entry = save_manager._save_manager_backup_entries and save_manager._save_manager_backup_entries[tonumber(data)]
		if entry and target_slot then
			save_manager:_save_manager_restore_backup(entry, target_slot)
		end
	elseif action.action == "retry" then
		save_manager:_save_manager_retry()
	elseif action.action == "refresh" then
		save_manager:_save_manager_refresh_sources()
	elseif action.action == "page_import" then
		self._import_page = math.max(1, self._import_page + tonumber(data))
		self:refresh()
	elseif action.action == "page_slots" then
		self._slot_page = math.max(1, math.min(self._slot_page + tonumber(data), self._slot_page_count or 1))
		self:refresh()
	elseif action.action == "page_backup" then
		if type(data) == "table" and self._backup_page_by_kind[data.kind] then
			self._backup_page_by_kind[data.kind] = math.max(1, self._backup_page_by_kind[data.kind] + (tonumber(data.delta) or 0))
			self:refresh()
		end
	end
end

function SaveManagerGui:mouse_moved(button, x, y)
	if self._slot_identifier_edit then
		return true, "arrow"
	end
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
	if self._slot_identifier_edit then
		return true
	end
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
	if self._slot_identifier_edit then
		return true
	end
	local save_manager = manager()
	local exit_button = self._startup_exit_button
	if exit_button and alive(exit_button) and exit_button:inside(x, y)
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
	if self._slot_identifier_edit or not alive(self._root) or not self._root:inside(x, y) then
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
	local right_w = width - right_x - margin
	local import_h = math.floor((content_h - 10) * 0.57)
	local backup_y = content_y + import_h + 10

	if x < right_x then
		if y >= content_y and y < content_y + content_h then
			self._slot_page = math.max(1, math.min((self._slot_page or 1) + direction, self._slot_page_count or 1))
			self:refresh()
		end
		return
	elseif y >= backup_y then
		local column_gap = 8
		local column_width = math.floor((right_w - column_gap * 2) / 3)
		local column_index = math.floor((x - right_x) / (column_width + column_gap)) + 1
		local kinds = {"daily", "weekly", "monthly"}
		local kind = kinds[math.max(1, math.min(3, column_index))]
		self._backup_page_by_kind[kind] = math.max(1, (self._backup_page_by_kind[kind] or 1) + direction)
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
