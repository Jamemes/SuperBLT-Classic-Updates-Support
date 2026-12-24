-- Protect inert placeholders created by SavefileManager:ported_data_fix().
-- They contain only valid proxy data; the original incompatible item is kept
-- under sblt_cus_incompatible_data and is never passed to gameplay systems.

local function is_inert(item)
	return type(item) == "table" and item.sblt_cus_incompatible == true
end

local function original_item(item)
	if type(item) == "table" and type(item.sblt_cus_incompatible_data) == "table" then
		return item.sblt_cus_incompatible_data
	end
	return item or {}
end

local function localize_item_name(item, category)
	item = original_item(item)
	local item_id = category == "masks" and item.mask_id or item.weapon_id
	local item_tweak
	if category == "masks" then
		item_tweak = tweak_data.blackmarket.masks[item_id]
	else
		item_tweak = tweak_data.weapon[item_id]
	end
	local name
	if item.custom_name and item.custom_name ~= "" then
		name = item.custom_name
	elseif item_tweak and item_tweak.name_id then
		local ok, value = pcall(managers.localization.text, managers.localization, item_tweak.name_id)
		if ok and value and value ~= "" then
			name = value
		end
	end
	if not name and category ~= "masks" and item.factory_id then
		local ok, value = pcall(managers.weapon_factory.get_weapon_name_by_factory_id, managers.weapon_factory, item.factory_id)
		if ok and value and value ~= "" then
			name = value
		end
	end
	return name or tostring(item_id or item.factory_id or "Unknown item")
end

local function incompatible_reason_text(item, category)
	local reason_id = type(item.sblt_cus_incompatible_reason) == "string" and item.sblt_cus_incompatible_reason or "unknown"
	local key = "sblt_cus_incompatible_reason_" .. reason_id
	local item_id = category == "masks" and original_item(item).mask_id or original_item(item).weapon_id
	local ok, value = pcall(managers.localization.text, managers.localization, key, {ITEM = tostring(item_id or "unknown")})
	if ok and value and value ~= "" and value ~= key then
		return value
	end
	return managers.localization:text("sblt_cus_incompatible_reason_unknown")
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
-- Older saves may contain boolean weapon registry entries. Never let the
-- inventory UI index one as if it were a BlackMarketManager weapon record.
if BlackMarketManager and Hooks and not BlackMarketManager._sblt_cus_weapon_registry_guard_installed then
	local original_weapon_unlocked = Hooks:GetFunction(BlackMarketManager, "weapon_unlocked")
	if type(original_weapon_unlocked) == "function" then
		Hooks:OverrideFunction(BlackMarketManager, "weapon_unlocked", function(self, weapon_id)
			local registry = self._global and self._global.weapons
			local record = type(registry) == "table" and registry[weapon_id]
			if type(record) ~= "table" then
				return false
			end
			return original_weapon_unlocked(self, weapon_id)
		end)
	end

	local original_weapon_unlocked_by_crafted = Hooks:GetFunction(BlackMarketManager, "weapon_unlocked_by_crafted")
	if type(original_weapon_unlocked_by_crafted) == "function" then
		Hooks:OverrideFunction(BlackMarketManager, "weapon_unlocked_by_crafted", function(self, category, slot)
			local crafted_items = self._global and self._global.crafted_items
			local category_items = type(crafted_items) == "table" and crafted_items[category]
			local crafted = type(category_items) == "table" and category_items[slot]
			if type(crafted) ~= "table" then
				return false
			end

			local registry = self._global and self._global.weapons
			local record = type(registry) == "table" and registry[crafted.weapon_id]
			if type(record) ~= "table" then
				return false
			end
			return original_weapon_unlocked_by_crafted(self, category, slot)
		end)
	end

	BlackMarketManager._sblt_cus_weapon_registry_guard_installed = true
end

-- Update 2's BlackMarketManager load path can leave boolean values in
-- crafted_items. Later name/stat accessors expect a table and index fields
-- such as .custom_name/.factory_id, causing the inventory to crash.
if BlackMarketManager and Hooks and not BlackMarketManager._sblt_cus_crafted_slot_sanitizer_installed then
	local function sanitize_crafted_category(crafted_items, category, stash)
		local items = type(crafted_items) == "table" and crafted_items[category]
		if type(items) ~= "table" then
			return
		end

		for slot, item in pairs(items) do
			if type(item) ~= "table" then
				if type(stash) == "table" then
					local stash_key = "sblt_invalid_crafted_" .. tostring(category) .. "_" .. tostring(slot)
					stash[stash_key] = {
						category = category,
						slot = slot,
						invalid_value_type = type(item),
						invalid_value = tostring(item)
					}
				end
				items[slot] = nil
			end
		end
	end

	local function sanitize_weapon_registry(registry)
		if type(registry) ~= "table" then
			return
		end

		for weapon_id, state in pairs(registry) do
			if type(state) ~= "table" then
				local weapon_tweak = type(weapon_id) == "string" and tweak_data.weapon[weapon_id]
				if type(weapon_tweak) ~= "table" then
					registry[weapon_id] = nil
				else
					local factory_id
					if managers.weapon_factory and type(managers.weapon_factory.get_factory_id_by_weapon_id) == "function" then
						local ok, result = pcall(managers.weapon_factory.get_factory_id_by_weapon_id, managers.weapon_factory, weapon_id)
						if ok then
							factory_id = result
						end
					end

					local is_default, level, got_parent = false, 0, false
					if managers.upgrades and type(managers.upgrades.get_value) == "function" then
						local ok, default_value, level_value, parent_value = pcall(managers.upgrades.get_value, managers.upgrades, weapon_id)
						if ok then
							is_default = default_value == true
							level = tonumber(level_value) or 0
							got_parent = parent_value == true
						end
					end

					local use_data = type(weapon_tweak.use_data) == "table" and weapon_tweak.use_data
					local unlocked = state == true
					registry[weapon_id] = {
						owned = unlocked,
						unlocked = unlocked,
						equipped = false,
						factory_id = factory_id,
						selection_index = use_data and use_data.selection_index,
						level = level,
						skill_based = got_parent or (not is_default and level == 0 and not weapon_tweak.global_value)
					}
				end
			end
		end
	end

	-- check_will_have_free_slot() in the stock manager indexes weapon.unlocked,
	-- weapon.level and weapon.skill_based. Some legacy saves contain boolean
	-- values in _global.weapons, so normalize the registry before the stock
	-- implementation runs. Valid stock entries are left unchanged.
	local original_check_will_have_free_slot = Hooks:GetFunction(BlackMarketManager, "check_will_have_free_slot")
	if type(original_check_will_have_free_slot) == "function" then
		Hooks:OverrideFunction(BlackMarketManager, "check_will_have_free_slot", function(self, category, ...)
			if type(self._global) ~= "table" then
				self._global = {}
			end
			if type(self._global.weapons) ~= "table" then
				self._global.weapons = {}
			end

			sanitize_weapon_registry(self._global.weapons)
			return original_check_will_have_free_slot(self, category, ...)
		end)
	end

	local original_blackmarket_load = Hooks:GetFunction(BlackMarketManager, "load")
	if type(original_blackmarket_load) == "function" then
		Hooks:PreHook(BlackMarketManager, "load", "SBLT_CUS_SanitizeLegacyBlackMarketBeforeLoad", function(self, data)
			local stash = type(data) == "table" and type(data.stashed_items) == "table" and data.stashed_items or nil
			local incoming_blackmarket = type(data) == "table" and data.blackmarket
			if type(incoming_blackmarket) == "table" then
				sanitize_crafted_category(incoming_blackmarket.crafted_items, "primaries", stash)
				sanitize_crafted_category(incoming_blackmarket.crafted_items, "secondaries", stash)
				sanitize_crafted_category(incoming_blackmarket.crafted_items, "masks", stash)
				sanitize_weapon_registry(incoming_blackmarket.weapons)
			end

			local current_global = self._global
			if type(current_global) == "table" then
				sanitize_crafted_category(current_global.crafted_items, "primaries", stash)
				sanitize_crafted_category(current_global.crafted_items, "secondaries", stash)
				sanitize_crafted_category(current_global.crafted_items, "masks", stash)
				sanitize_weapon_registry(current_global.weapons)
			end
		end)

		Hooks:PostHook(BlackMarketManager, "load", "SBLT_CUS_RepairLegacyBlackMarketAfterLoad", function(self)
			local current_global = self._global
			if type(current_global) ~= "table" then
				return
			end
			sanitize_crafted_category(current_global.crafted_items, "primaries")
			sanitize_crafted_category(current_global.crafted_items, "secondaries")
			sanitize_crafted_category(current_global.crafted_items, "masks")
			sanitize_weapon_registry(current_global.weapons)

			-- Re-establish a valid default only when a malformed slot left the
			-- category with no usable crafted weapon/mask.
			for _, category in ipairs({"primaries", "secondaries", "masks"}) do
				local ok, err = pcall(verify_inert_category, self, category)
				if not ok then
					Application:error("[SBLT-CUS] Could not verify sanitized crafted category", category, err)
				end
			end
		end)
	end

	BlackMarketManager._sblt_cus_crafted_slot_sanitizer_installed = true

	-- BlackMarketGui is loaded after the save managers on some Update 2 builds.
	-- In that case the PreHook above is installed too late for the already-loaded
	-- save, so sanitize the live manager immediately as well.
	local live_blackmarket = managers and managers.blackmarket
	local live_global = live_blackmarket and live_blackmarket._global
	if type(live_global) == "table" then
		if type(live_global.crafted_items) ~= "table" then
			live_global.crafted_items = {}
		end
		sanitize_crafted_category(live_global.crafted_items, "primaries")
		sanitize_crafted_category(live_global.crafted_items, "secondaries")
		sanitize_crafted_category(live_global.crafted_items, "masks")
		if type(live_global.weapons) ~= "table" then
			live_global.weapons = {}
		end
		sanitize_weapon_registry(live_global.weapons)

		for _, category in ipairs({"primaries", "secondaries", "masks"}) do
			local ok, err = pcall(verify_inert_category, live_blackmarket, category)
			if not ok then
				Application:error("[SBLT-CUS] Could not verify live sanitized category", category, err)
			end
		end
	end
end

-- Defensive accessor guard for any malformed slot introduced after load.
if BlackMarketManager and Hooks and not BlackMarketManager._sblt_cus_crafted_accessor_guard_installed then
	local original_get_crafted_slot = Hooks:GetFunction(BlackMarketManager, "get_crafted_category_slot")
	if type(original_get_crafted_slot) == "function" then
		Hooks:OverrideFunction(BlackMarketManager, "get_crafted_category_slot", function(self, category, slot, ...)
			local item = original_get_crafted_slot(self, category, slot, ...)
			if item ~= nil and type(item) ~= "table" then
				return nil
			end
			return item
		end)
	end
	BlackMarketManager._sblt_cus_crafted_accessor_guard_installed = true
end

-- Some Update 2 branches read crafted_items directly instead of using
-- get_crafted_category_slot. Guard the name helpers at their public boundary.
if BlackMarketManager and Hooks and not BlackMarketManager._sblt_cus_crafted_name_guard_installed then
	local function make_crafted_name_guard(original_method)
		return function(self, category, slot, ...)
			local crafted_items = self._global and self._global.crafted_items
			local category_items = type(crafted_items) == "table" and crafted_items[category]
			local item = type(category_items) == "table" and category_items[slot]
			if item ~= nil and type(item) ~= "table" then
				return ""
			end
			return original_method(self, category, slot, ...)
		end
	end
	local guarded_name_methods = {
		"get_weapon_name_by_category_slot",
		"get_mask_name_by_category_slot",
		"get_crafted_custom_name"
	}
	for _, method in ipairs(guarded_name_methods) do
		local original_method = Hooks:GetFunction(BlackMarketManager, method)
		if type(original_method) == "function" then
			Hooks:OverrideFunction(BlackMarketManager, method, make_crafted_name_guard(original_method))
		end
	end
	BlackMarketManager._sblt_cus_crafted_name_guard_installed = true
end

-- Always normalize the weapon index before the inventory asks for a category.
if BlackMarketManager and Hooks and not BlackMarketManager._sblt_cus_weapon_category_guard_installed then
	local original_get_weapon_category = Hooks:GetFunction(BlackMarketManager, "get_weapon_category")
	if type(original_get_weapon_category) == "function" then
		Hooks:OverrideFunction(BlackMarketManager, "get_weapon_category", function(self, category, ...)
			if type(self._global) ~= "table" then
				self._global = {}
			end
			if type(self._global.weapons) ~= "table" then
				self._global.weapons = {}
			end
			for weapon_id, weapon_data in pairs(self._global.weapons) do
				if type(weapon_data) ~= "table" then
					self._global.weapons[weapon_id] = nil
				end
			end
			return original_get_weapon_category(self, category, ...)
		end)
	end
	BlackMarketManager._sblt_cus_weapon_category_guard_installed = true
end

local function get_compatible_weapon_icon_path(weapon_id, cosmetics)
	if type(weapon_id) ~= "string" then
		return nil
	end

	-- Some Classic Update builds do not expose this BlackMarketManager helper.
	-- Use it only when present; otherwise reproduce the game's texture path
	-- lookup directly from the weapon/skin tweak data.
	local blackmarket = managers.blackmarket
	if blackmarket and type(blackmarket.get_weapon_icon_path) == "function" then
		local ok, texture, background = pcall(blackmarket.get_weapon_icon_path, blackmarket, weapon_id, cosmetics)
		if ok and texture then
			return texture, background
		end
	end

	local use_cosmetics = type(cosmetics) == "table" and cosmetics.id and cosmetics.id ~= "nil"
	local source = use_cosmetics and tweak_data.blackmarket.weapon_skins or tweak_data.weapon
	local id = use_cosmetics and cosmetics.id or weapon_id
	local path = use_cosmetics and "weapon_skins/" or "textures/pd2/blackmarket/icons/weapons/"
	local entry = source and source[id]

	if use_cosmetics and entry and entry.weapon_id ~= weapon_id then
		return get_compatible_weapon_icon_path(weapon_id, nil)
	end
	if not entry then
		return nil
	end

	local guis_catalog = "guis/"
	local bundle_folder = entry.texture_bundle_folder
	if bundle_folder then
		guis_catalog = guis_catalog .. "dlcs/" .. tostring(bundle_folder) .. "/"
	end
	local texture_name = entry.texture_name or tostring(id)
	local texture_path = guis_catalog .. path .. texture_name
	local rarity_path

	if use_cosmetics then
		local rarity = entry.rarity or "common"
		local rarity_data = tweak_data.economy and tweak_data.economy.rarities and tweak_data.economy.rarities[rarity]
		rarity_path = rarity_data and rarity_data.bg_texture
	end

	return texture_path, rarity_path
end

local function get_crafted_inventory_item(blackmarket, category, slot)
	if type(blackmarket.get_crafted_category_slot) == "function" then
		local ok, item = pcall(blackmarket.get_crafted_category_slot, blackmarket, category, slot)
		if ok then
			return item
		end
	end

	-- Older PAYDAY 2 builds expose the crafted inventory table but do not
	-- provide every accessor that later BlackMarketManager versions added.
	local global_data = blackmarket._global
	local crafted_items = type(global_data) == "table" and global_data.crafted_items
	local category_items = type(crafted_items) == "table" and crafted_items[category]
	if type(category_items) ~= "table" then
		return nil
	end

	return category_items[slot] or category_items[tonumber(slot)]
end

-- Restore the stock accessor on early game builds that do not define it.
-- Preserve the original game implementation whenever it is already available.
if type(BlackMarketManager) == "table"
	and type(BlackMarketManager.get_hold_crafted_item) ~= "function" then
	function BlackMarketManager:get_hold_crafted_item()
		return self._hold_crafted_item
	end
end

local function get_held_crafted_item(blackmarket)
	if type(blackmarket.get_hold_crafted_item) == "function" then
		local ok, held = pcall(blackmarket.get_hold_crafted_item, blackmarket)
		if ok then
			return held
		end
	end

	-- Update 2 and other early builds may not implement get_hold_crafted_item.
	-- Reading the backing field is optional; nil simply means no item is being moved.
	if type(blackmarket._hold_crafted_item) == "table" then
		return blackmarket._hold_crafted_item
	end
end

local function patch_inventory_rows(gui, category, rows)
	local blackmarket = managers and managers.blackmarket
	if type(rows) ~= "table" or not blackmarket then
		return
	end

	local held = get_held_crafted_item(blackmarket)
	for _, row in pairs(rows) do
		if type(row) == "table" and row.slot then
			local item = get_crafted_inventory_item(blackmarket, category, row.slot)
			if is_inert(item) then
				local original = original_item(item)
				local item_name = localize_item_name(item, category)
				local incompatible_suffix = category == "masks" and managers.localization:text("sblt_cus_incompatible_suffix") or nil
				row.sblt_cus_incompatible = true
				row.sblt_cus_incompatible_reason = item.sblt_cus_incompatible_reason or "unknown"
				row.sblt_cus_incompatible_item_name = item_name
				-- Keep weapon titles clean; masks retain their existing suffix.
				row.name_localized = incompatible_suffix and (item_name .. " " .. incompatible_suffix) or item_name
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
				row.sblt_cus_incompatible_description = incompatible_reason_text(item, category)
				if category ~= "masks" then
					row.sblt_cus_existing_weapon = type(original.weapon_id) == "string" and tweak_data.weapon[original.weapon_id] ~= nil
					-- The lock icon normally fades the entire weapon thumbnail to 35%.
					-- Keep the weapon art fully opaque and white while retaining its lock badge.
					row.bitmap_color = Color.white
					row.bitmap_alpha = 1
					row.bitmap_locked_color = Color.white
					row.bitmap_locked_alpha = 1
					row.bitmap_locked_blend_mode = "normal"
					row.sblt_cus_original_weapon_id = original.weapon_id
					row.sblt_cus_restore_available = item.sblt_cus_incompatible_type == "weapon_parts"

					local icon_path
					if type(original.weapon_id) == "string" and tweak_data.weapon[original.weapon_id] then
						local cosmetics = type(original.cosmetics) == "table" and original.cosmetics or nil
						local skin = cosmetics and cosmetics.id and tweak_data.blackmarket.weapon_skins[cosmetics.id]
						if not skin or skin.weapon_id ~= original.weapon_id then
							cosmetics = nil
						end
						local texture, background = get_compatible_weapon_icon_path(original.weapon_id, cosmetics)
						if texture then
							icon_path = texture
							row.bg_texture = background
						end
					end

					-- Only weapons absent from the current build use the generic
					-- fallback. Existing weapons keep their own base-game/DLC icon.
					if not icon_path then
						icon_path = "guis/textures/pd2/blackmarket/icons/weapons/amcar"
						row.bg_texture = nil
					end
					row.bitmap_texture = icon_path
				end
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

local function restore_incompatible_weapon(gui, data)
	local category = data and data.category
	local slot = data and data.slot
	if (category ~= "primaries" and category ~= "secondaries") or not slot or not managers.blackmarket then
		return false
	end
	local items = managers.blackmarket._global and managers.blackmarket._global.crafted_items and managers.blackmarket._global.crafted_items[category]
	local item = items and items[slot]
	if not is_inert(item) or item.sblt_cus_incompatible_type ~= "weapon_parts" then
		return false
	end

	local pending = {}
	for _, part_data in ipairs(item.sblt_cus_incompatible_parts or {}) do
		local part_id = type(part_data) == "table" and part_data.id
		local global_value = type(part_data) == "table" and part_data.global_value or "normal"
		local returned = false
		if type(part_id) == "string" and tweak_data.weapon.factory.parts[part_id] and tweak_data.lootdrop.global_values[global_value] then
			local ok = pcall(managers.blackmarket.add_to_inventory, managers.blackmarket, global_value, "weapon_mods", part_id, true)
			returned = ok
		end
		if not returned then
			table.insert(pending, deep_clone(part_data))
		end
	end

	local restored = deep_clone(item)
	restored.sblt_cus_incompatible = nil
	restored.sblt_cus_incompatible_data = nil
	restored.sblt_cus_incompatible_reason = nil
	restored.sblt_cus_incompatible_type = nil
	restored.sblt_cus_incompatible_parts = nil
	restored.sblt_cus_restore_available = nil
	restored.sblt_cus_pending_weapon_mods = #pending > 0 and pending or nil
	restored.equipped = false
	items[slot] = restored

	-- Rebuild the inventory screen so the weapon immediately becomes selectable.
	if type(gui.reload) == "function" then
		gui:reload()
	end
	return true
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

	-- The standard weapon sell button becomes a restore action for weapons whose
	-- base exists but whose saved attachments do not.
	local original_sell_item_callback = Hooks:GetFunction(BlackMarketGui, "sell_item_callback")
	if type(original_sell_item_callback) == "function" and not BlackMarketGui._sblt_cus_restore_callback_installed then
		Hooks:OverrideFunction(BlackMarketGui, "sell_item_callback", function(self, data)
			if data and data.sblt_cus_restore_available then
				local category = data.category
				local slot = data.slot
				managers.system_menu:show({
					title = managers.localization:text("sblt_cus_restore_weapon_confirm_title"),
					text = managers.localization:text("sblt_cus_restore_weapon_confirm_text"),
					button_list = {
						{
							text = managers.localization:text("dialog_yes"),
						callback_func = function()
							restore_incompatible_weapon(self, {category = category, slot = slot})
						end
					},
						{
							text = managers.localization:text("dialog_no"),
						cancel_button = true
					}
					}
				})
				return
			end
			return original_sell_item_callback(self, data)
		end)
		BlackMarketGui._sblt_cus_restore_callback_installed = true
	end

	if type(BlackMarketGui.show_btns) == "function" and not BlackMarketGui._sblt_cus_restore_label_installed then
		Hooks:PreHook(BlackMarketGui, "show_btns", "SBLT_CUS_Restore_Incompatible_Weapon_Label", function(self, slot)
			local button = self._btns and self._btns.w_sell
			if button then
				button._sblt_cus_original_text_id = button._sblt_cus_original_text_id or button._btn_text_id or "bm_menu_btn_sell"
				button._btn_text_id = slot and slot._data and slot._data.sblt_cus_restore_available and "sblt_cus_restore_weapon" or button._sblt_cus_original_text_id
			end
		end)
		BlackMarketGui._sblt_cus_restore_label_installed = true
	end
end

if BlackMarketGui and Hooks and not BlackMarketGui._sblt_cus_inert_description_installed then
	if type(BlackMarketGui.update_info_text) == "function" then
		Hooks:PostHook(BlackMarketGui, "update_info_text", "SBLT_CUS_Inert_Description", function(self)
			local slot_data = self._slot_data
			if not slot_data or not slot_data.sblt_cus_incompatible then
				return
			end
			if slot_data.category ~= "primaries" and slot_data.category ~= "secondaries" then
				return
			end

			local info_texts = self._info_texts
			local lock_text = info_texts and info_texts[3]
			local description = info_texts and info_texts[4]
			if not alive(lock_text) or not alive(description) then
				return
			end

			-- Write into the actual red lock label control after the game's
			-- update pass. Some Classic Update builds ignore slot_data.lock_text.
			local lock_message = managers.localization:to_upper_text("sblt_cus_incompatible_item")
			self:set_info_text(3, "     " .. lock_message)
			local _, _, _, lock_height = lock_text:text_rect()
			local old_description_top = description:top()
			local old_description_height = description:h()
			lock_text:set_h(lock_height)

			local reason = slot_data.sblt_cus_incompatible_description
			if not reason or reason == "" then
				reason = managers.localization:text("sblt_cus_incompatible_reason_unknown")
			end
			local current_text = description:text() or ""
			local separator = current_text ~= "" and "\n\n" or ""
			self:set_info_text(4, current_text .. separator .. reason)
			local _, _, _, description_height = description:text_rect()
			description:set_h(description_height)

			-- Keep the detailed reason below the newly populated red lock line.
			description:set_top(lock_text:bottom() + 10)
			local vertical_shift = description:top() - old_description_top + description:h() - old_description_height
			for index = 5, #info_texts do
				local text = info_texts[index]
				if alive(text) then
					text:set_y(text:y() + vertical_shift)
					local background = self._info_texts_bg and self._info_texts_bg[index]
					if alive(background) then
						background:set_shape(text:shape())
					end
				end
			end

			for index = 3, 4 do
				local background = self._info_texts_bg and self._info_texts_bg[index]
				if alive(background) then
					background:set_shape(info_texts[index]:shape())
				end
			end
		end)
	end
	BlackMarketGui._sblt_cus_inert_description_installed = true
end
-- Weapon thumbnails are faded by BlackMarketGuiSlotItem:init after the row
-- has been populated. Reapply the white/opaque override at the renderer itself
-- so both immediate and asynchronous texture loads use the same appearance.
if BlackMarketGuiSlotItem and Hooks and not BlackMarketGuiSlotItem._sblt_cus_white_incompatible_icon_installed then
	local function force_white_weapon_icon(data)
		if type(data) ~= "table" or data.sblt_cus_incompatible ~= true or data.sblt_cus_existing_weapon ~= true then
			return false
		end

		data.bitmap_color = Color.white
		data.bitmap_alpha = 1
		data.bitmap_locked_color = Color.white
		data.bitmap_locked_alpha = 1
		data.bitmap_locked_blend_mode = "normal"
		return true
	end

	if type(BlackMarketGuiSlotItem.init) == "function" then
		Hooks:PreHook(BlackMarketGuiSlotItem, "init", "SBLT_CUS_White_Incompatible_Weapon_Icon_Data", function(self, main_panel, data)
			force_white_weapon_icon(data)
		end)

		Hooks:PostHook(BlackMarketGuiSlotItem, "init", "SBLT_CUS_White_Incompatible_Weapon_Icon_Render", function(self)
			if not self._data or not force_white_weapon_icon(self._data) then
				return
			end

			if self._loading_texture then
				self._post_load_color = Color.white
				self._post_load_alpha = 1
				self._post_load_blend_mode = "normal"
			end

			if alive(self._bitmap) then
				self._bitmap:set_color(Color.white)
				self._bitmap:set_alpha(1)
				self._bitmap:set_blend_mode("normal")
			end
			if alive(self._akimbo_bitmap) then
				self._akimbo_bitmap:set_color(Color.white)
				self._akimbo_bitmap:set_alpha(1)
				self._akimbo_bitmap:set_blend_mode("normal")
			end
		end)
	end

	BlackMarketGuiSlotItem._sblt_cus_white_incompatible_icon_installed = true
end
