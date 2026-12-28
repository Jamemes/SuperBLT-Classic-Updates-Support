-- SuperBLT-CUS Save Manager.
-- Dedicated MenuGuiComponentGeneric and CoreMenuData node, following the
-- custom-component architecture used by TweakData Browser.

SaveManagerGui = SaveManagerGui or class(MenuGuiComponentGeneric)

local SAVE_MANAGER_NODE = "sblt_cus_save_manager"
local LEFT_MOUSE = Idstring("0")
local RIGHT_MOUSE = Idstring("1")
local ROW_HEIGHT = 36
local SLOT_NAME_MAX_LENGTH = 32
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
	self._slot_rows = {}
	self._hovered_action = nil
	self._dragging_slot = nil
	self._slot_drag_pending = nil
	self._drag_hover_slot = nil
	self._drag_ghost = nil
	self._drag_ghost_snapshot = nil
	self._slot_name_edit = nil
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

function SaveManagerGui:close()
	if self._slot_name_edit then
		self:_clear_inline_name_edit()
	end
	self._dragging_slot = nil
	self._slot_drag_pending = nil
	self._drag_hover_slot = nil
	self._drag_ghost_snapshot = nil
	self:_remove_drag_ghost()
	return SaveManagerGui.super.close(self)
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

function SaveManagerGui:_add_button(parent, label, x, y, w, h, action, data, color, disabled, fit_mode)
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
	local label_text = self:_add_text(button, "label", label, 6, 0, w - 12, h, tweak_data.menu.pd2_small_font_size, disabled and UI.muted or UI.text, "center")
	if fit_mode then
		-- Measure the rendered label with the same fine-text helper used by the UI.
		ExtendedPanel.make_fine_text(label_text)
		local label_width = label_text:w()
		local label_height = label_text:h()
		local fitted_width = math.ceil(label_width) + 12
		label_text:set_y(math.floor((h - label_height) / 2))
		button:set_size(fitted_width, h)
		background:set_size(fitted_width, h)
		if fit_mode == "right" then
			button:set_x(parent:w() - fitted_width - 12)
		end
	end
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

function SaveManagerGui:_add_import_slot_row(parent, source_slot, origin, x, y, w, h, action, data, accent)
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
		color = accent or UI.blue,
		layer = 1
	})

	local title_width = math.min(150, math.floor(w * 0.32))
	self:_add_text(
		row,
		"import_filename",
		string.format("save%03d.sav", source_slot),
		10,
		0,
		title_width,
		h,
		tweak_data.menu.pd2_small_font_size,
		UI.text
	)
	if type(origin) == "string" and origin ~= "" then
		local description = self:_add_text(
			row,
			"import_origin",
			loc("sblt_cus_save_manager_import_slot_origin", {ORIGIN = origin}),
			title_width + 18,
			0,
			math.max(20, w - title_width - 30),
			h,
			math.max(8, math.floor(tweak_data.menu.pd2_small_font_size * 0.7)),
			Color("C0C7CF"),
			"right"
		)
		description:set_alpha(0.6)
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

function SaveManagerGui:_add_slot_status_badge(parent, label, right_edge, y, h, color)
	local display_text = tostring(label or "")
	local font_size = math.max(9, tweak_data.menu.pd2_small_font_size - 6)
	local character_count = utf8.len(display_text) or #display_text
	local badge_width = math.max(32, math.ceil(character_count * font_size * 0.56 + 8))
	local x = right_edge - badge_width
	local badge = parent:panel({
		x = x,
		y = y,
		w = badge_width,
		h = h,
		layer = 18
	})
	badge:rect({
		color = color,
		alpha = 1,
		layer = -1
	})
	self:_add_text(badge, "label", display_text, 3, 0, badge_width - 6, h, font_size, UI.background, "center")
	return x - 3
end


function SaveManagerGui:_measure_slot_legend_text(parent, value, font_size)
	local measure = parent:text({
		text = tostring(value or ""),
		x = 0,
		y = 0,
		w = 1024,
		h = 32,
		font = tweak_data.menu.pd2_medium_font,
		font_size = font_size,
		color = UI.muted,
		word_wrap = false,
		layer = 1
	})
	ExtendedPanel.make_fine_text(measure)
	local measured_width = math.ceil(measure:w())
	parent:remove(measure)
	return measured_width
end

function SaveManagerGui:_measure_slot_legend_entry(parent, key_labels, description, font_size)
	local labels = type(key_labels) == "table" and key_labels or {key_labels}
	local control_width = 0
	local plus_width = self:_measure_slot_legend_text(parent, "+", font_size)

	for index, key_label in ipairs(labels) do
		control_width = control_width + self:_measure_slot_legend_text(parent, key_label, font_size) + 10
		if index < #labels then
			control_width = control_width + plus_width + 4
		end
	end

	return {
		key_labels = labels,
		description = description,
		control_width = control_width,
		description_width = self:_measure_slot_legend_text(parent, description, font_size)
	}
end

function SaveManagerGui:_add_slot_legend_item(parent, entry, x, y, control_width, description_width, color, font_size)
	local h = 16
	local labels = entry.key_labels
	local cursor_x = x
	local key_gap = 2
	local plus_width = self:_measure_slot_legend_text(parent, "+", font_size)

	for index, key_label in ipairs(labels) do
		local key_text = tostring(key_label or "")
		local key_width = self:_measure_slot_legend_text(parent, key_text, font_size) + 10
		local badge = parent:panel({
			x = cursor_x,
			y = y,
			w = key_width,
			h = h,
			layer = 12
		})
		badge:rect({
			color = Color("263744"),
			alpha = 1,
			layer = -1
		})
		badge:rect({
			color = color or UI.accent,
			w = 2,
			layer = 1
		})
		local key_object = self:_add_text(badge, "key", key_text, 3, 0, key_width - 6, h, font_size, color or UI.accent, "center")
		ExtendedPanel.make_fine_text(key_object)
		key_object:set_x(math.floor((key_width - key_object:w()) / 2))
		cursor_x = cursor_x + key_width

		if index < #labels then
			local plus_x = cursor_x + key_gap
			self:_add_text(parent, "legend_plus_" .. tostring(y), "+", plus_x, y, plus_width, h, font_size, UI.muted, "center")
			cursor_x = plus_x + plus_width + key_gap
		end
	end

	local description_right = x + control_width + 8 + description_width
	local description_object = self:_add_text(
		parent,
		"legend_" .. table.concat(labels, "_"):lower(),
		entry.description,
		description_right - entry.description_width,
		y,
		entry.description_width,
		h,
		font_size,
		UI.muted,
		"right"
	)
	ExtendedPanel.make_fine_text(description_object)
	description_object:set_x(description_right - description_object:w())
end

function SaveManagerGui:_add_slot_row(parent, slot, title, subtitle, save_time, x, y, w, h, accent, edit_value, edit_prefix, is_active, is_target)
	local row = parent:panel({
		x = x, y = y, w = w, h = h,
		layer = 10
	})
	local target_color = Color("596571")
	local row_base_color = is_target and target_color or UI.panel_alt
	local background = row:rect({
		color = row_base_color,
		alpha = 1,
		layer = -1
	})
	row:rect({
		x = 0, y = 0, w = 3, h = h,
		color = accent or UI.accent,
		layer = 1
	})

	local delete_width = 27
	local delete_x = w - delete_width - 4
	local badge_height = math.max(15, math.min(20, h - 12))
	local badge_y = math.floor((h - badge_height) / 2)
	local text_right_edge = delete_x - 8
	local active_badge_left
	if is_active then
		text_right_edge = self:_add_slot_status_badge(
			row,
			loc("sblt_cus_save_manager_marker_active"),
			delete_x - 6,
			badge_y,
			badge_height,
			UI.green
		)
		active_badge_left = text_right_edge + 3
	end

	-- Keep the save timestamp centered on the same horizontal line as ACTIVE,
	-- using the neutral gray used by the rest of the slot metadata.
	local date_time_x
	local date_time_width = 0
	if type(save_time) == "string" and save_time ~= "" then
		local row_center = math.floor(w / 2)
		local date_time_right_limit = active_badge_left and (active_badge_left - 8) or (w - 12)
		local available_center_width = math.max(0, (date_time_right_limit - row_center) * 2)
		date_time_width = math.min(170, math.floor(w * 0.38), available_center_width)
		if date_time_width >= 60 then
			date_time_x = math.floor(row_center - date_time_width / 2)
			self:_add_text(
				row,
				"save_time",
				save_time,
				date_time_x,
				badge_y,
				date_time_width,
				badge_height,
				math.max(9, tweak_data.menu.pd2_small_font_size - 5),
				UI.muted,
				"center"
			)
		else
			date_time_x = nil
		end
	end

	local text_width = math.max(50, text_right_edge - 10)
	if date_time_x then
		text_width = math.max(50, math.min(text_width, date_time_x - 18))
	end
	local title_height = math.floor(h * 0.56)
	local title_text = self:_add_text(row, "title", title, 10, 0, text_width, title_height, tweak_data.menu.pd2_small_font_size, UI.text)
	local subtitle_text
	if subtitle and subtitle ~= "" then
		subtitle_text = self:_add_text(row, "subtitle", subtitle, 10, math.floor(h * 0.52), text_width, math.floor(h * 0.44), math.max(11, tweak_data.menu.pd2_small_font_size - 4), UI.muted)
	end

	self._slot_rows[slot] = {
		panel = row,
		background = background,
		base_color = row_base_color,
		is_target = is_target == true,
		title_text = title_text,
		subtitle_text = subtitle_text,
		display_title = title,
		subtitle = subtitle,
		edit_value = edit_value or title,
		edit_prefix = edit_prefix or "",
		text_width = text_width,
		title_height = title_height
	}
	self._actions[#self._actions + 1] = {
		panel = row,
		background = background,
		action = "select_slot",
		data = slot,
		base_color = row_base_color,
		preserve_base_on_hover = is_target == true
	}

	-- Right-click the title to edit it inline. The field is attached to this
	-- same row; the title is never sent to a modal keyboard dialog.
	local title_hitbox = row:panel({
		name = "slot_title_hitbox_" .. tostring(slot),
		x = 10,
		y = 0,
		w = text_width,
		h = title_height,
		layer = 25
	})
	self._actions[#self._actions + 1] = {
		panel = title_hitbox,
		action = "slot_name",
		data = slot
	}

	local delete_button = self:_add_button(
		row,
		"X",
		delete_x,
		4,
		delete_width,
		h - 8,
		"delete_slot",
		slot,
		Color("56343A")
	)
	delete_button:set_visible(false)
	local delete_action = self._actions[#self._actions]
	if delete_action then
		delete_action.hover_only = true
		delete_action.hover_visible = false
	end
	self._slot_rows[slot].delete_button = delete_button
	self._slot_rows[slot].delete_action = delete_action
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
		utf8.to_upper(loc("sblt_cus_save_manager_add_slot_row")),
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

function SaveManagerGui:_get_progress_slots(slots)
	local indices = {}
	for key, data in pairs(slots or {}) do
		if type(key) == "number" and key > 0 and key == math.floor(key) and type(data) == "table" then
			table.insert(indices, key)
		end
	end
	table.sort(indices)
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
	self._slot_rows = {}
	self._hovered_action = nil
	self._slot_drag_pending = nil
	self._drag_ghost = nil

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
	local left_w = math.floor((width - margin * 2 - gap) * 0.52)
	local right_x = margin + left_w + gap
	local right_w = width - right_x - margin

	-- Header
	local header = self._root:panel({ name = "header", x = 0, y = 0, w = width, h = header_h, layer = 205 })
	header:rect({ color = UI.background, alpha = 0.97, layer = -1 })
	local refresh_button = self:_add_button(header, utf8.to_upper(loc("sblt_cus_save_manager_refresh")), width - 224, 12, 212, 34, "refresh", nil, Color("245247"), false, "right")
	local header_text_width = math.max(0, width - refresh_button:w() - 38)
	self:_add_text(header, "manager_title", loc("sblt_cus_save_manager_title"), 12, 4, header_text_width, 28, tweak_data.menu.pd2_medium_font_size, UI.text)
	local active_summary = loc("sblt_cus_save_manager_slot_summary", {
		ACTIVE = active_slot_label,
		TARGET = target_slot_label
})
	self:_add_text(header, "active_summary", active_summary, 12, 29, header_text_width, 22, tweak_data.menu.pd2_small_font_size, UI.muted)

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

	local slot_area_y = 72
	local legend_font_size = math.max(9, math.min(10, math.floor(tweak_data.menu.pd2_small_font_size * 0.5)))
	local selection_legend = {
		{{"LMB"}, loc("sblt_cus_save_manager_legend_select")},
		{{"LMB", "DRAG"}, loc("sblt_cus_save_manager_legend_swap")},
		{{"WHEEL"}, loc("sblt_cus_save_manager_legend_pages")}
	}
	local editing_legend = {
		{{"RMB"}, loc("sblt_cus_save_manager_legend_rename")},
		{{"ENTER"}, loc("sblt_cus_save_manager_legend_save")},
		{{"ESC"}, loc("sblt_cus_save_manager_legend_cancel")}
	}

	local function measure_legend_column(entries)
		local metrics = {
			entries = {},
			control_width = 0,
			description_width = 0
		}
		for index, entry in ipairs(entries) do
			local measured = self:_measure_slot_legend_entry(slots_panel, entry[1], entry[2], legend_font_size)
			metrics.entries[index] = measured
			metrics.control_width = math.max(metrics.control_width, measured.control_width)
			metrics.description_width = math.max(metrics.description_width, measured.description_width)
		end
		metrics.width = metrics.control_width + 8 + metrics.description_width
		return metrics
	end

	local selection_metrics = measure_legend_column(selection_legend)
	local editing_metrics = measure_legend_column(editing_legend)
	local legend_gap = 12
	local right_padding = 14
	local legend_total_width = selection_metrics.width + legend_gap + editing_metrics.width
	local legend_start_x = math.max(10, left_w - right_padding - legend_total_width)
	local legend_x = {legend_start_x, legend_start_x + selection_metrics.width + legend_gap}

	local section_description = slots_panel:child("section_description")
	if alive(section_description) then
		local description_width_limit = math.max(80, legend_start_x - 20)
		local description_font_size = section_description:font_size()
		ExtendedPanel.make_fine_text(section_description)
		while section_description:w() > description_width_limit and description_font_size > 9 do
			description_font_size = description_font_size - 1
			section_description:set_font_size(description_font_size)
			ExtendedPanel.make_fine_text(section_description)
		end
		section_description:set_x(10)
	end

	local legend_top = 10
	local legend_item_height = 16
	local legend_row_gap = 2
	local function legend_row_y(index)
		return legend_top + (index - 1) * (legend_item_height + legend_row_gap)
	end

	for index, entry in ipairs(selection_metrics.entries) do
		self:_add_slot_legend_item(
			slots_panel,
			entry,
			legend_x[1],
			legend_row_y(index),
			selection_metrics.control_width,
			selection_metrics.description_width,
			UI.blue,
			legend_font_size
		)
	end
	for index, entry in ipairs(editing_metrics.entries) do
		self:_add_slot_legend_item(
			slots_panel,
			entry,
			legend_x[2],
			legend_row_y(index),
			editing_metrics.control_width,
			editing_metrics.description_width,
			UI.accent,
			legend_font_size
		)
	end

	local slot_button_y = content_h - 68
	local start_fresh_button_y = content_h - 35
	local add_slot_row_height = 28
	-- Always show ten progress slots per page. Row height adapts to the
	-- available panel height, while reserving room for Add Slot on the last page.
	local slot_area_bottom = slot_button_y - 8
	local available_for_ten_slots = slot_area_bottom - slot_area_y - add_slot_row_height - 3
	local slot_rows_h = math.max(19, math.min(35, math.floor(available_for_ten_slots / 10)))
	local slot_row_height = math.max(16, slot_rows_h - 3)
	slot_rows_h = slot_row_height + 3
	local slot_rows_per_page = 10
	local slot_pages = math.max(1, math.ceil(#occupied_slots / slot_rows_per_page))
	self._slot_page = math.max(1, math.min(tonumber(self._slot_page) or 1, slot_pages))
	self._slot_page_count = slot_pages
	self._slot_rows_per_page = slot_rows_per_page

	if slot_pages > 1 then
		self:_add_button(slots_panel, "<", 10, 46, 24, 22, "page_slots", -1, Color("263744"))
		self:_add_text(slots_panel, "slot_page", string.format("%d/%d", self._slot_page, slot_pages), 36, 46, 38, 22, math.max(11, tweak_data.menu.pd2_small_font_size - 4), UI.muted, "center")
		self:_add_button(slots_panel, ">", 76, 46, 21, 22, "page_slots", 1, Color("263744"))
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
			local slot_names = type(slots._sblt_cus_slot_names) == "table" and slots._sblt_cus_slot_names or {}
			local slot_name = slot_names[slot]
			if type(slot_name) ~= "string" or slot_name:gsub("%s", "") == "" then
				slot_name = type(data._sblt_cus_slot_name) == "string" and data._sblt_cus_slot_name or nil
			end
			local has_custom_name = type(slot_name) == "string" and slot_name:gsub("%s", "") ~= ""
			if not has_custom_name then
				slot_name = loc("sblt_cus_save_manager_default_slot_name", {SLOT = tostring(slot)})
			end
			local title = slot_name
			local edit_prefix = ""
			local subtitle = data.game_version and tostring(data.game_version) or ""
			local save_time = data.save_time and tostring(data.save_time) or nil
			if subtitle == "" and count_items(data) == 0 then
				subtitle = loc("sblt_cus_save_manager_empty")
			end
			local accent = is_active and UI.green or (is_target and Color("AEB7C1") or UI.blue)
			self:_add_slot_row(
				slots_panel,
				slot,
				title,
				subtitle,
				save_time,
				8,
				slot_area_y + (index - first) * slot_rows_h,
				left_w - 16,
				slot_row_height,
				accent,
				slot_name,
				edit_prefix,
				is_active,
				is_target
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
		add_slot_y = math.min(add_slot_y, slot_button_y - add_slot_row_height - 8)
		self:_add_add_slot_row(slots_panel, 8, add_slot_y, left_w - 16, add_slot_row_height)
	end

	local load_label = utf8.to_upper(target_slot and loc("sblt_cus_save_manager_load_selected") or loc("sblt_cus_choose_slot"))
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
		utf8.to_upper(loc("sblt_cus_save_manager_start_fresh")),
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
			local source_label = external_slot_names[source_slot]
			if not source_label or source_label == loc("sblt_cus_save_manager_external") then
				source_label = nil
			end
			self:_add_import_slot_row(
				imports_panel,
				source_slot,
				source_label,
				8,
				import_row_y + (index - first) * (import_row_height + 3),
				right_w - 16,
				import_row_height,
				target_slot and "import" or nil,
				source_slot,
				UI.blue
			)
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
		local hover_allowed = not action.hover_only or action.hover_visible == true
		if hover_allowed and action.panel and alive(action.panel) and action.panel:inside(x, y) then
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
	elseif action.action == "load_slot" then
		if target_slot then
			save_manager:_save_manager_load_selected_slot(target_slot)
		end
	elseif action.action == "move_slot" then
		if type(data) == "table" then
			save_manager:_save_manager_move_slot(data.slot, data.direction)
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

function SaveManagerGui:_remove_drag_ghost()
	if alive(self._drag_ghost) and alive(self._root) then
		self._root:remove(self._drag_ghost)
	end
	self._drag_ghost = nil
end

function SaveManagerGui:_update_drag_ghost(x, y)
	if self._dragging_slot == nil or not alive(self._root) then
		self:_remove_drag_ghost()
		return
	end

	local snapshot = self._drag_ghost_snapshot or {}
	if not alive(self._drag_ghost) then
		local ghost_w = math.min(245, math.max(150, self._root:w() - 16))
		local ghost_h = ROW_HEIGHT
		local ghost = self._root:panel({
			name = "sblt_cus_save_manager_drag_shadow",
			x = 0,
			y = 0,
			w = ghost_w,
			h = ghost_h,
			layer = 300
		})
		ghost:rect({
			color = UI.panel_alt:with_alpha(0.88),
			alpha = 0.92,
			layer = -1
		})
		ghost:rect({
			color = UI.accent:with_alpha(0.95),
			w = 3,
			layer = 2
		})
		ghost:rect({
			color = UI.border:with_alpha(0.95),
			x = 3,
			w = ghost_w - 3,
			h = 1,
			layer = 2
		})
		-- Three small bars form a compact slot/grip silhouette.
		for index = 1, 3 do
			ghost:rect({
				color = UI.muted:with_alpha(0.9),
				x = 9,
				y = 10 + (index - 1) * 6,
				w = 8,
				h = 2,
				layer = 3
			})
		end
		self:_add_text(ghost, "drag_title", snapshot.title or ("SLOT " .. tostring(self._dragging_slot)), 25, 1, ghost_w - 31, 20, tweak_data.menu.pd2_small_font_size, UI.text)
		if snapshot.subtitle and snapshot.subtitle ~= "" then
			self:_add_text(ghost, "drag_subtitle", snapshot.subtitle, 25, 19, ghost_w - 31, 14, math.max(10, tweak_data.menu.pd2_small_font_size - 5), UI.muted)
		end
		ghost:set_alpha(0.82)
		self._drag_ghost = ghost
	end

	local local_x = x - self._root:world_x()
	local local_y = y - self._root:world_y()
	local width = self._drag_ghost:w()
	local height = self._drag_ghost:h()
	local ghost_x = math.max(4, math.min(local_x + 18, self._root:w() - width - 4))
	local ghost_y = math.max(4, math.min(local_y + 16, self._root:h() - height - 4))
	self._drag_ghost:set_position(ghost_x, ghost_y)
end

function SaveManagerGui:_set_inline_name_edit_input(active)
	local edit = self._slot_name_edit
	if not edit then
		return
	end

	local row = edit.row
	if alive(row) then
		row:key_press(active and callback(self, self, "_slot_name_key_press") or nil)
		row:key_release(active and callback(self, self, "_slot_name_key_release") or nil)
		row:enter_text(active and callback(self, self, "_slot_name_enter_text") or nil)
	end

	if active then
		self._ws:connect_keyboard(Input:keyboard())
		local menu = managers.menu and managers.menu:active_menu()
		local input = menu and menu.input
		if input then
			if type(input.set_back_enabled) == "function" then
				input:set_back_enabled(false)
			end
			if type(input.accept_input) == "function" then
				input:accept_input(false)
			end
			if type(input.deactivate_mouse) == "function" then
				input:deactivate_mouse()
			end
			edit.menu_input = input
		end
		if _G.IS_VR then
			Input:keyboard():show_with_text(edit.text:text(), SLOT_NAME_MAX_LENGTH)
		end
	else
		if self._ws then
			self._ws:disconnect_keyboard()
		end
		local input = edit.menu_input
		if input then
			if type(input.activate_mouse) == "function" then
				input:activate_mouse()
			end
			if type(input.accept_input) == "function" then
				input:accept_input(true)
			end
			if type(input.set_back_enabled) == "function" then
				input:set_back_enabled(true)
			end
		end
	end
end

function SaveManagerGui:_update_inline_name_caret()
	local edit = self._slot_name_edit
	if not edit or not alive(edit.text) or not alive(edit.caret) then
		return
	end

	local selection_start, selection_end = edit.text:selection()
	local x, y, w, h = edit.text:selection_rect()
	if selection_start == selection_end then
		if w < 3 then
			w = 3
		end
		edit.caret:set_world_shape(x, y + 2, w, h - 4)
		if not edit.blinking then
			edit.caret:animate(self.slot_name_caret_blink)
			edit.blinking = true
		end
	else
		edit.caret:stop()
		edit.caret:set_alpha(0)
		edit.blinking = false
	end
end

function SaveManagerGui.slot_name_caret_blink(o)
	while true do
		o:set_alpha(1)
		wait(0.35)
		o:set_alpha(0.2)
		wait(0.35)
	end
end

function SaveManagerGui:_begin_inline_name_edit(slot)
	if self._slot_name_edit then
		self:_finish_inline_name_edit(true)
	end

	local row_data = self._slot_rows and self._slot_rows[slot]
	if not row_data or not alive(row_data.panel) or not alive(row_data.title_text) then
		return false
	end

	local value = tostring(row_data.edit_value or "")
	local text = row_data.title_text
	local prefix
	local prefix_width = 0

	text:set_text(value)
	text:set_x(10)
	text:set_w(row_data.text_width)
	if row_data.edit_prefix ~= "" then
		prefix = self:_add_text(
			row_data.panel,
			"slot_name_edit_prefix",
			row_data.edit_prefix,
			10,
			0,
			row_data.text_width,
			row_data.title_height,
			tweak_data.menu.pd2_small_font_size,
			UI.muted
		)
		local _, _, measured_width = prefix:text_rect()
		prefix_width = math.min(row_data.text_width - 48, math.max(0, measured_width))
		prefix:set_w(prefix_width + 4)
		text:set_x(10 + prefix_width + 6)
		text:set_w(math.max(40, row_data.text_width - prefix_width - 6))
	end

	local length = utf8.len(value) or 0
	text:set_selection(length, length)
	local caret = row_data.panel:rect({
		name = "slot_name_edit_caret",
		x = text:x(),
		y = text:y() + 3,
		w = 2,
		h = math.max(8, text:h() - 6),
		color = UI.accent,
		layer = 90
	})

	self._slot_name_edit = {
		slot = slot,
		row = row_data.panel,
		text = text,
		caret = caret,
		prefix = prefix,
		original_value = value,
		key_pressed = nil
	}
	row_data.background:set_color(UI.border)
	self:_set_inline_name_edit_input(true)
	self:_update_inline_name_caret()
	managers.menu_component:post_event("menu_enter")
	return true
end

function SaveManagerGui:_clear_inline_name_edit()
	local edit = self._slot_name_edit
	if not edit then
		return nil
	end

	if alive(edit.text) then
		edit.text:stop()
	end
	self:_set_inline_name_edit_input(false)
	if alive(edit.caret) and alive(edit.row) then
		edit.row:remove(edit.caret)
	end
	if alive(edit.prefix) and alive(edit.row) then
		edit.row:remove(edit.prefix)
	end
	self._slot_name_edit = nil
	managers.menu_component:post_event("menu_exit")
	return edit
end

function SaveManagerGui:_finish_inline_name_edit(save_changes)
	local edit = self._slot_name_edit
	if not edit then
		return false
	end

	local slot = edit.slot
	local value = edit.text and alive(edit.text) and edit.text:text() or edit.original_value
	local original_value = tostring(edit.original_value or "")
	local normalized_value = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local normalized_original = original_value:gsub("^%s+", ""):gsub("%s+$", "")
	local has_changes = normalized_value ~= normalized_original

	self:_clear_inline_name_edit()
	if save_changes and has_changes then
		local save_manager = manager()
		if save_manager and type(save_manager._save_manager_set_slot_name) == "function" then
			save_manager:_save_manager_set_slot_name(slot, value)
		else
			self:refresh()
		end
	else
		-- Refresh the row without touching save metadata when the text did not
		-- meaningfully change (including an unchanged empty value).
		self:refresh()
	end
	return true
end

function SaveManagerGui:_slot_name_enter_text(o, value)
	local edit = self._slot_name_edit
	if not edit or not alive(edit.text) or type(value) ~= "string" then
		return
	end

	local byte = string.byte(value)
	if byte and byte < 32 then
		return
	end

	if _G.IS_VR then
		edit.text:set_text(utf8.sub(value, 1, SLOT_NAME_MAX_LENGTH))
	else
		local current_length = utf8.len(edit.text:text()) or 0
		local selection_start, selection_end = edit.text:selection()
		local selected_length = math.abs((selection_end or selection_start or 0) - (selection_start or 0))
		local remaining = SLOT_NAME_MAX_LENGTH - current_length + selected_length
		if remaining > 0 then
			local clipped = utf8.sub(value, 1, remaining)
			if clipped and clipped ~= "" then
				edit.text:replace_text(clipped)
			end
		end
	end
	self:_update_inline_name_caret()
end

function SaveManagerGui:_apply_inline_name_key(edit, key)
	if not edit or not alive(edit.text) then
		return false
	end

	local text = edit.text
	local selection_start, selection_end = text:selection()
	local length = utf8.len(text:text()) or 0
	local selection_min = math.min(selection_start, selection_end)
	local selection_max = math.max(selection_start, selection_end)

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
		if selection_start ~= selection_end then
			text:set_selection(selection_min, selection_min)
		elseif selection_start > 0 then
			text:set_selection(selection_start - 1, selection_start - 1)
		end
	elseif key == Idstring("right") then
		if selection_start ~= selection_end then
			text:set_selection(selection_max, selection_max)
		elseif selection_start < length then
			text:set_selection(selection_start + 1, selection_start + 1)
		end
	elseif key == Idstring("home") then
		text:set_selection(0, 0)
	elseif key == Idstring("end") then
		text:set_selection(length, length)
	else
		return false
	end

	self:_update_inline_name_caret()
	return true
end

function SaveManagerGui:_slot_name_key_repeat(o, key)
	wait(0.6)
	while self._slot_name_edit and self._slot_name_edit.key_pressed == key do
		local edit = self._slot_name_edit
		if not self:_apply_inline_name_key(edit, key) then
			edit.key_pressed = false
			break
		end
		wait(0.03)
	end
end

function SaveManagerGui:_slot_name_key_press(o, key)
	local edit = self._slot_name_edit
	if not edit or not alive(edit.text) then
		return
	end

	if key == Idstring("enter") then
		self:_finish_inline_name_edit(true)
		return
	elseif key == Idstring("esc") then
		local save_manager = manager()
		if save_manager then
			-- The same Escape press may bubble from this panel into MenuInput:back.
			-- Consume that trailing back event so it cannot close the save manager.
			save_manager._save_manager_ignore_back_until = os.clock() + 0.25
		end
		self:_finish_inline_name_edit(false)
		return
	end

	local repeatable_key = key == Idstring("backspace")
		or key == Idstring("delete")
		or key == Idstring("left")
		or key == Idstring("right")
		or key == Idstring("home")
		or key == Idstring("end")

	if repeatable_key then
		edit.key_pressed = key
		edit.text:stop()
		edit.text:animate(callback(self, self, "_slot_name_key_repeat"), key)
		self:_apply_inline_name_key(edit, key)
	end
end

function SaveManagerGui:_slot_name_key_release(o, key)
	local edit = self._slot_name_edit
	if not edit then
		return
	end
	if edit.key_pressed == key then
		edit.key_pressed = false
	end
	self:_update_inline_name_caret()
end

function SaveManagerGui:_find_slot_row(x, y)
	for slot, row_data in pairs(self._slot_rows or {}) do
		if row_data.panel and alive(row_data.panel) and row_data.panel:inside(x, y) then
			return slot
		end
	end
	return nil
end

function SaveManagerGui:_update_slot_delete_hover(x, y, enabled)
	local hovered_slot = enabled and self:_find_slot_row(x, y) or nil
	for slot, row_data in pairs(self._slot_rows or {}) do
		local visible = hovered_slot ~= nil and slot == hovered_slot
		if row_data.delete_button and alive(row_data.delete_button) then
			row_data.delete_button:set_visible(visible)
		end
		if row_data.delete_action then
			row_data.delete_action.hover_visible = visible
		end
	end
end

function SaveManagerGui:mouse_moved(button, x, y)
	if self._slot_name_edit then
		self:_update_slot_delete_hover(nil, nil, false)
		return true, "arrow"
	end

	if self._slot_drag_pending and self._dragging_slot == nil then
		local pending = self._slot_drag_pending
		local dx = x - pending.start_x
		local dy = y - pending.start_y
		local threshold = 6
		if dx * dx + dy * dy >= threshold * threshold then
			self._slot_drag_pending = nil
			self._dragging_slot = pending.slot
			self._drag_hover_slot = pending.slot
			local row_data = self._slot_rows and self._slot_rows[pending.slot]
			if row_data then
				row_data.background:set_color(UI.accent)
				self._drag_ghost_snapshot = {
					title = row_data.display_title,
					subtitle = row_data.subtitle
				}
			end
		end
	end

	if self._dragging_slot ~= nil then
		self:_update_slot_delete_hover(nil, nil, false)
		self:_update_drag_ghost(x, y)
		local target_slot = self:_find_slot_row(x, y)
		self._drag_hover_slot = target_slot

		for slot, row_data in pairs(self._slot_rows or {}) do
			if row_data.background and alive(row_data.background) then
				if slot == self._dragging_slot then
					row_data.background:set_color(UI.accent)
				elseif target_slot ~= nil and slot == target_slot then
					row_data.background:set_color(UI.warning)
				else
					row_data.background:set_color(row_data.base_color or UI.panel_alt)
				end
			end
		end
		return true, "link"
	end

	local used, pointer = SaveManagerGui.super.mouse_moved(self, button, x, y)
	if used then return used, pointer end
	if managers.menu_scene and managers.menu_scene:input_focus() then
		self:_update_slot_delete_hover(nil, nil, false)
		return false
	end

	self:_update_slot_delete_hover(x, y, true)

	local hovered
	for index = #self._actions, 1, -1 do
		local action = self._actions[index]
		if action.panel and alive(action.panel) then
			local inside = action.panel:inside(x, y)
			if inside then
				hovered = action
			end
			if action.background then
				local hover_color = inside and (action.preserve_base_on_hover and action.base_color or UI.border) or action.base_color
				action.background:set_color(hover_color)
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
	if self._slot_name_edit then
		return true
	end
	if managers.menu_scene and managers.menu_scene:input_focus() then return false end

	local action = self:_find_action(x, y)
	-- Right-click begins editing in the row itself.
	if button == RIGHT_MOUSE then
		if action and action.action == "slot_name" then
			self:_begin_inline_name_edit(action.data)
			return true
		end
		return false
	end

	SaveManagerGui.super.mouse_pressed(self, button, x, y)
	if button ~= LEFT_MOUSE then return end
	if action then
		if action.action == "slot_name" or action.action == "select_slot" then
			local save_manager = manager()
			if save_manager then
				save_manager._save_manager_target_slot = action.data
				self._slot_drag_pending = {
					slot = action.data,
					start_x = x,
					start_y = y
				}
				self._dragging_slot = nil
				self._drag_hover_slot = action.data
				self._drag_ghost_snapshot = nil
			end
			return true
		end

		self:_handle_action(action)
		return true
	end
end

function SaveManagerGui:mouse_clicked(o, button, x, y)
	-- Right-click is consumed when it starts the inline text editor.
	if button == RIGHT_MOUSE then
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

function SaveManagerGui:mouse_released(o, button, x, y)
	if button == RIGHT_MOUSE then
		return true
	end
	if button ~= LEFT_MOUSE then
		return SaveManagerGui.super.mouse_released(self, o, button, x, y)
	end

	if self._slot_drag_pending and self._dragging_slot == nil then
		local pending = self._slot_drag_pending
		self._slot_drag_pending = nil
		SaveManagerGui.super.mouse_released(self, o, button, x, y)
		local save_manager = manager()
		if save_manager then
			save_manager._save_manager_target_slot = pending.slot
			self:refresh()
		end
		return true
	end

	if self._dragging_slot == nil then
		return SaveManagerGui.super.mouse_released(self, o, button, x, y)
	end

	local source_slot = self._dragging_slot
	-- PAYDAY 2 passes mouse release as (o, button, x, y). Keep the object
	-- argument so the pointer coordinates are not shifted.
	local target_slot = self:_find_slot_row(x, y)
	self._dragging_slot = nil
	self._drag_hover_slot = nil
	self:_remove_drag_ghost()
	self._drag_ghost_snapshot = nil
	SaveManagerGui.super.mouse_released(self, o, button, x, y)

	local save_manager = manager()
	if save_manager then
		if target_slot ~= nil and target_slot ~= source_slot then
			save_manager:_save_manager_swap_slots(source_slot, target_slot)
		else
			save_manager._save_manager_target_slot = source_slot
			self:refresh()
		end
	end

	return true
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
	local left_w = math.floor((width - margin * 2 - gap) * 0.52)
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
