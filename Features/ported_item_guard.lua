-- Protect inert placeholders created by SavefileManager:ported_data_fix().
-- They contain only valid proxy data; the original incompatible item is kept
-- under sblt_cus_incompatible_data and is never passed to gameplay systems.

local function is_inert(item)
	return type(item) == "table" and item.sblt_cus_incompatible == true
end

local function inert_default_weapon(category)
	local weapon_id = category == "primaries" and "amcar" or "glock_17"
	if not tweak_data.weapon[weapon_id] then
		return nil
	end
	local factory_id = managers.weapon_factory:get_factory_id_by_weapon_id(weapon_id)
	if not factory_id or not tweak_data.weapon.factory[factory_id] then
		return nil
	end
	return {
		weapon_id = weapon_id,
		factory_id = factory_id,
		blueprint = deep_clone(managers.weapon_factory:get_default_blueprint_by_factory_id(factory_id) or {}),
		global_values = {},
		equipped = true
	}
end

local function verify_inert_category(self, category)
	local items = self._global and self._global.crafted_items and self._global.crafted_items[category]
	if type(items) ~= "table" then
		return false
	end

	local is_weapon = category == "primaries" or category == "secondaries"
	local selected_slot
	for slot, item in pairs(items) do
		if is_inert(item) then
			item.equipped = false
		elseif type(item) == "table" and item.equipped then
			local usable = true
			if is_weapon then
				local ok, unlocked = pcall(self.weapon_unlocked_by_crafted, self, category, slot)
				usable = ok and unlocked == true
			end
			if usable then
				selected_slot = slot
				break
			end
			item.equipped = false
		end
	end

	if not selected_slot then
		for slot, item in pairs(items) do
			if not is_inert(item) and type(item) == "table" then
				local usable = true
				if is_weapon then
					local ok, unlocked = pcall(self.weapon_unlocked_by_crafted, self, category, slot)
					usable = ok and unlocked == true
				else
					usable = item.mask_id and tweak_data.blackmarket.masks[item.mask_id] ~= nil
				end
				if usable then
					selected_slot = slot
					break
				end
			end
		end
	end

	if selected_slot then
		for slot, item in pairs(items) do
			if type(item) == "table" then
				item.equipped = slot == selected_slot
			end
		end
		return true
	end

	if is_weapon then
		local fallback = inert_default_weapon(category)
		if not fallback then
			return true
		end
		local slot = self:_get_free_weapon_slot(category)
		if not slot or items[slot] then
			slot = 1
			for existing_slot in pairs(items) do
				if type(existing_slot) == "number" and existing_slot >= slot then
					slot = existing_slot + 1
				end
			end
		end
		items[slot] = fallback
		if managers.money then
			managers.money:on_buy_weapon_platform(fallback.weapon_id, true)
		end
		if managers.statistics then
			managers.statistics:publish_equipped_to_steam()
		end
		return true
	end

	-- The masks category must always retain a valid equipped mask. Slot 1 is
	-- reserved for the default mask and is kept separate from inert entries.
	local mask_id = self._defaults and self._defaults.mask
	local mask_tweak = mask_id and tweak_data.blackmarket.masks[mask_id]
	if mask_tweak then
		local default_blueprint = managers.blackmarket:get_default_mask_blueprint()
		items[1] = {
			mask_id = mask_id,
			global_value = "normal",
			blueprint = deep_clone(mask_tweak.default_blueprint or default_blueprint),
			equipped = true
		}
	end
	return true
end

if BlackMarketManager and Hooks and not BlackMarketManager._sblt_cus_inert_verify_installed then
	local original_verify = Hooks:GetFunction(BlackMarketManager, "_verfify_equipped_category")
	if type(original_verify) == "function" then
		Hooks:OverrideFunction(BlackMarketManager, "_verfify_equipped_category", function(self, category)
			if category == "primaries" or category == "secondaries" or category == "masks" then
				if verify_inert_category(self, category) then
					return
				end
			end
			return original_verify(self, category)
		end)
		BlackMarketManager._sblt_cus_inert_verify_installed = true
	end
end

local function patch_inventory_rows(gui, category, rows)
	if type(rows) ~= "table" or not managers.blackmarket then
		return
	end

	local held = managers.blackmarket:get_hold_crafted_item()
	for _, row in pairs(rows) do
		if type(row) == "table" and row.slot then
			local item = managers.blackmarket:get_crafted_category_slot(category, row.slot)
			if is_inert(item) then
				row.name_localized = managers.localization:text("sblt_cus_incompatible_item")
				row.raw_name_localized = row.name_localized
				row.custom_name_text = nil
				row.custom_name_text_right = nil
				row.custom_name_text_width = nil
				row.unlocked = false
				row.equipped = false
				row.price = 0
				row.comparision_data = nil
				row.mini_icons = {}
				row.new_drop_data = nil
				row.dlc_locked = "sblt_cus_incompatible_item"
				if type(gui.get_lock_icon) == "function" then
					local ok, lock = pcall(gui.get_lock_icon, gui, row, "guis/textures/pd2/lock_incompatible")
					if ok and lock then
						row.lock_texture = lock
					end
				end

				for index = #row, 1, -1 do
					if type(row[index]) == "string" then
						table.remove(row, index)
					end
				end

				if held and held.category == category then
					if held.slot == row.slot then
						table.insert(row, "i_stop_move")
					else
						table.insert(row, category == "masks" and "m_swap" or "w_swap")
						table.insert(row, "i_stop_move")
					end
				elseif category == "masks" then
					if tonumber(row.slot) ~= 1 then
						table.insert(row, "m_move")
						table.insert(row, "m_remove")
					end
				else
					table.insert(row, "w_move")
					table.insert(row, "w_sell")
				end
			end
		end
	end
end

if BlackMarketGui and Hooks and not BlackMarketGui._sblt_cus_inert_rows_installed then
	local function install_post_hook(method, category_arg)
		if type(BlackMarketGui[method]) ~= "function" then
			return
		end
		Hooks:PostHook(BlackMarketGui, method, "SBLT_CUS_Inert_" .. method, function(self, first, second)
			local category = category_arg or first
			local rows = category_arg and first or second
			if method == "populate_weapon_category_new" or method == "populate_masks_new" then
				category = first.category or category
				rows = first
			end
			patch_inventory_rows(self, category, rows)
		end)
	end

	install_post_hook("populate_weapon_category", nil)
	install_post_hook("populate_weapon_category_new", nil)
	install_post_hook("populate_masks", "masks")
	install_post_hook("populate_masks_new", "masks")
	BlackMarketGui._sblt_cus_inert_rows_installed = true
end
