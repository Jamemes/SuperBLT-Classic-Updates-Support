Hooks:PostHook(MenuInput, "init", "add_MenuItemInput.TYPE", function(self)
	if not self._item_input_action_map[MenuItemInput.TYPE] then
		self._item_input_action_map[MenuItemInput.TYPE] = callback(self, self, "input_item")
	end
end)

function MenuInput:set_back_enabled(enabled)
	self._back_disabled = not enabled
end

local data = MenuInput.back
function MenuInput:back(...)
	local save_manager = managers and managers.savefile
	if save_manager then
		-- If the row callback already handled this Escape press, consume the
		-- matching menu-back event instead of closing the save manager.
		local ignore_until = tonumber(save_manager._save_manager_ignore_back_until)
		if ignore_until then
			save_manager._save_manager_ignore_back_until = nil
			if os.clock() <= ignore_until then
				return
			end
		end

		-- Some input paths reach MenuInput:back before the row receives key_press.
		-- Cancel inline editing here and consume Escape in that case as well.
		if type(save_manager._save_manager_cancel_slot_name_edit) == "function" then
			local cancel_ok, cancelled = pcall(save_manager._save_manager_cancel_slot_name_edit, save_manager)
			if cancel_ok and cancelled then
				return
			end
		end
	end

	if save_manager and type(save_manager._save_manager_requires_slot_selection) == "function" then
		local check_ok, required = pcall(save_manager._save_manager_requires_slot_selection, save_manager)
		if check_ok and required then
			save_manager:_save_manager_confirm_slot_selection_exit()
			return
		end
	end

	if self._back_disabled then
		return
	end

	return data(self, ...)
end