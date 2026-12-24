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