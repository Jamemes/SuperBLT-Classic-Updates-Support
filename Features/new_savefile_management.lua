
SavefileManager.SAVE_SYSTEM = type(Steam) ~= "userdata" and "local_hdd" or "steam_cloud"
SavefileManager.PROGRESS_SLOT = 2013
SavefileManager.BACKUP_SLOT = 2013
SavefileManager._task_queue = {}
SavefileManager.max_slots = 10

local managers_list = {
	"user",
	"music",
	"blackmarket",
	"upgrades",
	"experience",
	"player",
	"money",
	"challenges",
	"statistics",
	"event_jobs",
	"skilltree",
	"mission",
	"job",
	"dlc",
	"infamy",
	"features",
	"gage_assignment",
	"challenge",
	"multi_profile",
	"ban_list",
	"crimenet",
	"custom_safehouse",
	"butler_mirroring",
	"mutators",
	"tango",
	"crime_spree",
	"achievment",
	"story",
	"promo_unlocks",
	"generic_side_jobs",
	"skirmish",
	"socialhub",
}

if _G.IS_VR then
	table.insert(managers_list, 3, "vr")
end

local function savefile_name(slot)
	return string.format("save%s.sav", string.rep("0", 3 - string.len(slot)) .. slot)
end

local function message_dialog(title, text, func, ok_button_text)
	local button_ok = {text = ok_button_text or managers.localization:text("dialog_ok")}

	if func then
		button_ok.callback_func = func
	end

	managers.system_menu:show({
		title = title,
		text = text,
		button_list = {button_ok}
	})
end

local slot_names = {
	[0] = "Vanilla Settings",
	[98] = "Vanilla",
	[97] = "Tournament",
	[11] = "Update 24.2",
	[37] = "Update 37.1",
	[76] = "Update 76",
	[77] = "Restoration Mod",
	[24] = "Original Pack",
	[26] = "Classic Heisting",
	[21] = "Eclipse",
	[96] = "VR Beta",
	[12] = "VR Settings",
}

function SavefileManager:storage_changed()
	self:_load()
end

function SavefileManager:ported_data_fix()
	local save_slot = Global.save_slots.current_slot
	local data = Global.save_slots[save_slot]
	if type(data) ~= "table" then
		return
	end

	local skill_data = data.SkillTreeManager
	if type(skill_data) == "table" and skill_data.VERSION and managers.skilltree and skill_data.VERSION ~= managers.skilltree.VERSION then
		data["SkillTreeManager" .. tostring(skill_data.VERSION)] = skill_data
		if data["SkillTreeManager" .. tostring(managers.skilltree.VERSION)] then
			data.SkillTreeManager = data["SkillTreeManager" .. tostring(managers.skilltree.VERSION)]
		elseif data.PlayerManager and data.PlayerManager.kit then
			managers.skilltree:save(data)
			if managers.menu and managers.menu.show_skilltree_reseted then
				managers.menu:show_skilltree_reseted()
			end
			data.PlayerManager.kit.equipment_slots = {}
		end
	end

	local blackmarket = data.blackmarket
	if type(blackmarket) ~= "table" then
		data.inventory_version = SBLT_CUS:game_version()
		data.job_preserved = nil
		return
	end

	blackmarket.crafted_items = type(blackmarket.crafted_items) == "table" and blackmarket.crafted_items or {}
	local crafted_items = blackmarket.crafted_items
	crafted_items.masks = type(crafted_items.masks) == "table" and crafted_items.masks or {}
	crafted_items.primaries = type(crafted_items.primaries) == "table" and crafted_items.primaries or {}
	crafted_items.secondaries = type(crafted_items.secondaries) == "table" and crafted_items.secondaries or {}
	data.stashed_items = type(data.stashed_items) == "table" and data.stashed_items or {}

	local default_mask_blueprint = managers.blackmarket:get_default_mask_blueprint()
	local blueprint_categories = {
		color = "colors",
		color_a = "colors",
		color_b = "colors",
		color_c = "colors",
		material = "materials",
		pattern = "textures"
	}

	local function inspect_weapon_compatibility(item, category)
		local state = {
			base_valid = false,
			fully_compatible = false,
			reason = "invalid_weapon_data",
			incompatible_parts = {},
			blueprint = {},
			global_values = {}
		}
		if type(item) ~= "table" or type(item.weapon_id) ~= "string" then
			return state
		end

		local weapon_tweak = tweak_data.weapon[item.weapon_id]
		if not weapon_tweak then
			state.reason = "missing_weapon"
			return state
		end

		local expected_selection = category == "primaries" and 2 or category == "secondaries" and 1
		if expected_selection and (not weapon_tweak.use_data or weapon_tweak.use_data.selection_index ~= expected_selection) then
			state.reason = "invalid_weapon_category"
			return state
		end
		if not tweak_data.lootdrop.global_values[weapon_tweak.global_value or "normal"] then
			state.reason = "invalid_weapon_global_value"
			return state
		end

		-- Always use the factory currently mapped to this weapon. A save from an
		-- older build may contain a factory id that has since been renamed.
		local factory_id = managers.weapon_factory:get_factory_id_by_weapon_id(item.weapon_id)
		local factory_tweak = factory_id and tweak_data.weapon.factory[factory_id]
		if not factory_tweak then
			state.reason = "missing_weapon_factory"
			return state
		end
		state.base_valid = true
		state.reason = nil
		state.factory_id = factory_id

		local cosmetic = type(item.cosmetics) == "table" and item.cosmetics or nil
		if item.cosmetics and not cosmetic then
			state.reason = "missing_weapon_cosmetic"
		end
		if cosmetic then
			local skin = cosmetic.id and tweak_data.blackmarket.weapon_skins[cosmetic.id]
			if not skin or skin.weapon_id ~= item.weapon_id then
				cosmetic = nil
				state.reason = "missing_weapon_cosmetic"
			end
		end
		state.cosmetics = type(cosmetic) == "table" and deep_clone(cosmetic) or nil

		if item.factory_id ~= factory_id then
			state.reason = "weapon_factory_mismatch"
		end

		local allowed_parts = {}
		for _, part_id in ipairs(factory_tweak.uses_parts or {}) do
			allowed_parts[part_id] = true
		end

		-- Start from the current factory's default blueprint. This keeps the
		-- weapon's required barrel, receiver, stock and other base components.
		local default_blueprint = deep_clone(managers.weapon_factory:get_default_blueprint_by_factory_id(factory_id) or {})
		if type(default_blueprint) ~= "table" or #default_blueprint == 0 then
			state.base_valid = false
			state.reason = "invalid_weapon_blueprint"
			return state
		end
		for _, part_id in ipairs(default_blueprint) do
			if type(part_id) ~= "string" or not tweak_data.weapon.factory.parts[part_id] or not allowed_parts[part_id] then
				state.base_valid = false
				state.reason = "invalid_weapon_blueprint"
				return state
			end
		end
		local safe_blueprint = deep_clone(default_blueprint)
		local saved_global_values = type(item.global_values) == "table" and item.global_values or {}
		local incompatible_lookup = {}

		local function keep_incompatible_part(part_id, global_value, reason)
			local key = tostring(part_id) .. ":" .. tostring(global_value)
			if not incompatible_lookup[key] then
				incompatible_lookup[key] = true
				table.insert(state.incompatible_parts, {
					id = part_id,
					global_value = global_value or "normal",
					reason = reason or "weapon_part_not_supported"
				})
			end
		end

		local source_blueprint = type(item.blueprint) == "table" and item.blueprint or nil
		if not source_blueprint or #source_blueprint == 0 then
			state.reason = state.reason or "invalid_weapon_blueprint"
		else
			for _, part_id in ipairs(source_blueprint) do
				local global_value = type(part_id) == "string" and saved_global_values[part_id] or nil
				local part_reason
				if type(part_id) ~= "string" then
					part_reason = "invalid_weapon_blueprint"
				elseif not tweak_data.weapon.factory.parts[part_id] then
					part_reason = "missing_weapon_part"
				elseif not allowed_parts[part_id] then
					part_reason = "weapon_part_not_supported"
				elseif global_value and not tweak_data.lootdrop.global_values[global_value] then
					if not table.contains(default_blueprint, part_id) then
						part_reason = "invalid_weapon_part_global_value"
					end
				elseif not table.contains(safe_blueprint, part_id) then
					local before_blueprint = deep_clone(safe_blueprint)
					local ok, changed = pcall(managers.weapon_factory.change_part_blueprint_only, managers.weapon_factory, factory_id, part_id, safe_blueprint, false)
					if not ok or changed ~= true then
						part_reason = "weapon_part_not_supported"
					else
						-- A later saved part can replace an earlier optional part.
						-- Return any displaced non-default part instead of losing it.
						for _, previous_part in ipairs(before_blueprint) do
							if not table.contains(safe_blueprint, previous_part) and not table.contains(default_blueprint, previous_part) then
								keep_incompatible_part(previous_part, saved_global_values[previous_part], "weapon_part_not_supported")
							end
						end
					end
				end
				if part_reason then
					keep_incompatible_part(part_id, global_value, part_reason)
				end
			end
		end

		-- Keep only global-value records for parts that survived in the safe
		-- blueprint. Invalid value ids must never be passed to the inventory API.
		for _, part_id in ipairs(safe_blueprint) do
			local global_value = saved_global_values[part_id]
			if global_value and tweak_data.lootdrop.global_values[global_value] then
				state.global_values[part_id] = global_value
			end
		end
		state.blueprint = safe_blueprint

		if not source_blueprint or #source_blueprint == 0 then
			state.reason = state.reason or "invalid_weapon_blueprint"
		elseif #state.incompatible_parts > 0 then
			state.reason = "weapon_parts"
		end
		state.fully_compatible = state.reason == nil and #state.incompatible_parts == 0
		return state
	end

	local function weapon_is_compatible(item, category)
		local state = inspect_weapon_compatibility(item, category)
		return state.fully_compatible, state.reason
	end

	local function mask_is_compatible(item)
		if type(item) ~= "table" or type(item.mask_id) ~= "string" then
			return false, "invalid_mask_data"
		end
		local mask_tweak = tweak_data.blackmarket.masks[item.mask_id]
		if not mask_tweak then
			return false, "missing_mask"
		end
		if mask_tweak.inaccessible then
			return false, "inaccessible_mask"
		end
		if not tweak_data.lootdrop.global_values[item.global_value or "normal"] then
			return false, "invalid_mask_global_value"
		end
		if type(item.blueprint) ~= "table" then
			return false, "invalid_mask_blueprint"
		end
		local blueprint = item.blueprint
		for type_id, saved_part in pairs(blueprint) do
			if not blueprint_categories[type_id] then
				return false, "unsupported_mask_component_type"
			end
			if type(saved_part) ~= "table" then
				return false, "invalid_mask_blueprint"
			end
		end
		for type_id, category in pairs(blueprint_categories) do
			local default_part = default_mask_blueprint[type_id]
			local saved_part = blueprint[type_id]
			if not default_part and saved_part then
				return false, "unsupported_mask_component"
			end
			if default_part and not saved_part then
				return false, "incomplete_mask_blueprint"
			end
			if saved_part then
				if type(saved_part) ~= "table" or not saved_part.id then
					return false, "invalid_mask_blueprint"
				end
				local part_id = saved_part.id
				if not tweak_data.blackmarket[category] or not tweak_data.blackmarket[category][part_id] then
					return false, "missing_mask_component"
				end
				if not tweak_data.lootdrop.global_values[saved_part.global_value or "normal"] then
					return false, "invalid_mask_component_global_value"
				end
			end
		end
		return true
	end

	local function item_is_compatible(category, item)
		if category == "masks" then
			return mask_is_compatible(item)
		end
		return weapon_is_compatible(item, category)
	end

	local function get_default_weapon(category)
		local preferred = category == "primaries" and "amcar" or "glock_17"
		if not tweak_data.weapon[preferred] then
			for weapon_id, weapon_tweak in pairs(tweak_data.weapon) do
				local selection_index = weapon_tweak.use_data and weapon_tweak.use_data.selection_index
				if selection_index == (category == "primaries" and 2 or 1) then
					local factory_id = managers.weapon_factory:get_factory_id_by_weapon_id(weapon_id)
					if factory_id and tweak_data.weapon.factory[factory_id] then
						preferred = weapon_id
						break
					end
				end
			end
		end
		local factory_id = managers.weapon_factory:get_factory_id_by_weapon_id(preferred)
		if not factory_id or not tweak_data.weapon.factory[factory_id] then
			return nil
		end
		return {
			weapon_id = preferred,
			factory_id = factory_id,
			blueprint = deep_clone(managers.weapon_factory:get_default_blueprint_by_factory_id(factory_id) or {}),
			global_values = {},
			equipped = false
		}
	end

	local function get_default_mask()
		local mask_id = managers.blackmarket._defaults and managers.blackmarket._defaults.mask
		if not mask_id or not tweak_data.blackmarket.masks[mask_id] then
			for id in pairs(tweak_data.blackmarket.masks) do
				mask_id = id
				break
			end
		end
		local mask_tweak = mask_id and tweak_data.blackmarket.masks[mask_id]
		if not mask_tweak then
			return nil
		end
		return {
			mask_id = mask_id,
			global_value = "normal",
			blueprint = deep_clone(default_mask_blueprint),
			equipped = false
		}
	end

	local function make_incompatible_item(category, slot, item)
		local original = type(item.sblt_cus_incompatible_data) == "table" and deep_clone(item.sblt_cus_incompatible_data) or deep_clone(item)
		local proxy
		local reason
		if category == "masks" then
			proxy = get_default_mask()
		else
			local weapon_state = inspect_weapon_compatibility(original, category)
			reason = weapon_state.reason
			if weapon_state.base_valid then
				-- Keep the real weapon and a valid current-version blueprint so
				-- its own icon/model can be displayed safely in the inventory.
				proxy = deep_clone(original)
				proxy.factory_id = weapon_state.factory_id
				proxy.blueprint = deep_clone(weapon_state.blueprint)
				proxy.global_values = deep_clone(weapon_state.global_values)
				proxy.cosmetics = type(weapon_state.cosmetics) == "table" and deep_clone(weapon_state.cosmetics) or nil
				proxy.sblt_cus_incompatible_type = "weapon_parts"
				proxy.sblt_cus_incompatible_parts = deep_clone(weapon_state.incompatible_parts)
				proxy.sblt_cus_restore_available = true
			else
				-- Missing weapons/factories get one consistent, safe placeholder.
				proxy = get_default_weapon(category)
				if proxy then
					proxy.sblt_cus_incompatible_type = "missing_weapon"
				end
			end
		end
		if not proxy then
			return nil
		end
		proxy.category = category
		proxy.slot = slot
		proxy.equipped = false
		proxy.sblt_cus_incompatible = true
		proxy.sblt_cus_incompatible_data = original
		proxy.sblt_cus_incompatible_reason = item.sblt_cus_incompatible_reason or reason or "unknown"
		return proxy
	end

	-- When a weapon is restored, parts that are still absent from this build
	-- remain attached to the crafted item as pending data. Return them to the
	-- saved weapon-mod inventory automatically once a later build contains them.
	local function add_weapon_mod_to_saved_inventory(part_data)
		local part_id = type(part_data) == "table" and part_data.id
		local global_value = type(part_data) == "table" and part_data.global_value or "normal"
		if type(part_id) ~= "string" or not tweak_data.weapon.factory.parts[part_id] or not tweak_data.lootdrop.global_values[global_value] then
			return false
		end
		blackmarket.inventory = type(blackmarket.inventory) == "table" and blackmarket.inventory or {}
		blackmarket.inventory[global_value] = type(blackmarket.inventory[global_value]) == "table" and blackmarket.inventory[global_value] or {}
		blackmarket.inventory[global_value].weapon_mods = type(blackmarket.inventory[global_value].weapon_mods) == "table" and blackmarket.inventory[global_value].weapon_mods or {}
		blackmarket.inventory[global_value].weapon_mods[part_id] = (blackmarket.inventory[global_value].weapon_mods[part_id] or 0) + 1
		return true
	end

	for _, category in ipairs({"primaries", "secondaries"}) do
		for _, item in pairs(crafted_items[category]) do
			local pending = type(item) == "table" and item.sblt_cus_pending_weapon_mods
			if type(pending) == "table" then
				for index = #pending, 1, -1 do
					if add_weapon_mod_to_saved_inventory(pending[index]) then
						table.remove(pending, index)
					end
				end
				if #pending == 0 then
					item.sblt_cus_pending_weapon_mods = nil
				end
			end
		end
	end

	local function next_free_slot(category, start_slot)
		local items = crafted_items[category]
		local slot = math.max(tonumber(start_slot) or 1, 1)
		while items[slot] do
			slot = slot + 1
		end
		return slot
	end

	local function place_inert(category, slot, item)
		slot = tonumber(slot) or next_free_slot(category, 1)
		-- Mask slot 1 is the mandatory default mask and cannot be removed.
		if category == "masks" and slot == 1 then
			slot = next_free_slot(category, 2)
		elseif crafted_items[category][slot] then
			slot = next_free_slot(category, slot + 1)
		end
		local inert = make_incompatible_item(category, slot, item)
		if not inert then
			return false
		end
		crafted_items[category][slot] = inert
		return true
	end

	-- First recover older items that previous versions moved to stashed_items.
	-- Compatible items return to their recorded slot; incompatible ones become
	-- inert placeholders and keep their original slot occupied.
	for stash_id, item in pairs(data.stashed_items) do
		if type(item) == "table" and (item.mask_id or item.weapon_id) then
			local category = item.category
			if category == "masks" or category == "primaries" or category == "secondaries" then
				local original = type(item.sblt_cus_incompatible_data) == "table" and item.sblt_cus_incompatible_data or item
				local slot = tonumber(item.slot)
				if item_is_compatible(category, original) and slot and not crafted_items[category][slot] then
					local restored = deep_clone(original)
					restored.equipped = restored.equipped == true
					crafted_items[category][slot] = restored
					data.stashed_items[stash_id] = nil
				elseif not item_is_compatible(category, original) and place_inert(category, slot, item) then
					data.stashed_items[stash_id] = nil
				end
			end
		end
	end

	-- Keep every crafted slot occupied. Invalid items are represented by a
	-- harmless, valid proxy while their complete original data is preserved.
	for _, category in ipairs({"masks", "primaries", "secondaries"}) do
		for slot, item in pairs(crafted_items[category]) do
			if type(item) == "table" then
				local original = type(item.sblt_cus_incompatible_data) == "table" and item.sblt_cus_incompatible_data or item
				if item_is_compatible(category, original) then
					if item.sblt_cus_incompatible then
						local restored = deep_clone(original)
						restored.sblt_cus_incompatible = nil
						restored.sblt_cus_incompatible_data = nil
						crafted_items[category][slot] = restored
					end
				elseif category == "masks" and tonumber(slot) == 1 then
					-- Preserve an invalid first mask as a removable inert entry,
					-- while keeping the mandatory default mask in slot 1.
					local inert = make_incompatible_item(category, next_free_slot(category, 2), item)
					local default_mask = get_default_mask()
					if inert and default_mask then
						crafted_items[category][next_free_slot(category, 2)] = inert
						default_mask.equipped = true
						crafted_items[category][1] = default_mask
					end
				else
					local inert = make_incompatible_item(category, slot, item)
					if inert then
						crafted_items[category][slot] = inert
					end
				end
			end
		end
	end

	-- Do not leave incompatible entries equipped or assigned as deployables.
	for _, category in ipairs({"masks", "primaries", "secondaries"}) do
		for _, item in pairs(crafted_items[category]) do
			if type(item) == "table" and item.sblt_cus_incompatible then
				item.equipped = false
			end
		end
	end

	local equipment_slots = data.PlayerManager and data.PlayerManager.kit and data.PlayerManager.kit.equipment_slots
	if type(equipment_slots) == "table" then
		for index = #equipment_slots, 1, -1 do
			local deployable = equipment_slots[index]
			if not tweak_data.equipments[deployable] then
				table.remove(equipment_slots, index)
			end
		end
	end

	blackmarket.new_item_type_unlocked = {}
	data.inventory_version = SBLT_CUS:game_version()
	data.job_preserved = nil
end


-- Update 2 can store weapon registry entries as booleans, while later
-- BlackMarketManager code expects a record with unlocked/level/skill_based.
-- Normalize those entries on every load (not only during version migration).
local function normalize_update2_weapon_registry(save_data)
	local blackmarket_data = type(save_data) == "table" and save_data.blackmarket
	local registry = type(blackmarket_data) == "table" and blackmarket_data.weapons
	if type(registry) ~= "table" then
		return
	end

	local archive = type(blackmarket_data.sblt_cus_update2_weapon_registry) == "table"
		and blackmarket_data.sblt_cus_update2_weapon_registry or {}

	local function make_record(weapon_id, saved_state)
		if type(weapon_id) ~= "string" or type(saved_state) ~= "boolean" then
			return nil
		end

		local weapon_tweak = tweak_data and tweak_data.weapon and tweak_data.weapon[weapon_id]
		if type(weapon_tweak) ~= "table" then
			return nil
		end

		local live_registry = managers and managers.blackmarket
			and managers.blackmarket._global and managers.blackmarket._global.weapons
		local live_record = type(live_registry) == "table" and live_registry[weapon_id]
		local record = type(live_record) == "table" and deep_clone(live_record) or {}

		local use_data = type(weapon_tweak.use_data) == "table" and weapon_tweak.use_data or nil
		local factory_id = record.factory_id
		if not factory_id and managers and managers.weapon_factory
			and type(managers.weapon_factory.get_factory_id_by_weapon_id) == "function" then
			local ok, value = pcall(managers.weapon_factory.get_factory_id_by_weapon_id, managers.weapon_factory, weapon_id)
			if ok then
				factory_id = value
			end
		end

		record.owned = saved_state or record.owned == true
		record.unlocked = saved_state
		record.factory_id = record.factory_id or factory_id
		record.selection_index = record.selection_index or (use_data and use_data.selection_index)
		record.level = tonumber(record.level) or 0
		record.skill_based = record.skill_based == true
		record._sblt_cus_update2_legacy_weapon = true

		return record
	end

	for weapon_id, state in pairs(registry) do
		if type(state) == "boolean" then
			local record = make_record(weapon_id, state)
			if record then
				registry[weapon_id] = record
			else
				archive[weapon_id] = state
				registry[weapon_id] = nil
			end
		elseif type(state) ~= "table" then
			archive[weapon_id] = state
			registry[weapon_id] = nil
		end
	end

	-- Keep unsupported entries intact. If a later build adds the weapon back,
	-- the original boolean state can be converted and restored automatically.
	for weapon_id, state in pairs(archive) do
		if registry[weapon_id] == nil then
			local record = make_record(weapon_id, state)
			if record then
				registry[weapon_id] = record
				archive[weapon_id] = nil
			end
		end
	end

	blackmarket_data.sblt_cus_update2_weapon_registry =
		next(archive) and archive or nil
end

local function finalize_update2_weapon_registry()
	local blackmarket = managers and managers.blackmarket
	local registry = blackmarket and blackmarket._global and blackmarket._global.weapons
	if type(registry) ~= "table" then
		return
	end

	for weapon_id, record in pairs(registry) do
		if type(record) == "table" and record._sblt_cus_update2_legacy_weapon then
			local weapon_tweak = tweak_data and tweak_data.weapon and tweak_data.weapon[weapon_id]
			local is_default, weapon_level, got_parent = false, 0, false
			if managers and managers.upgrades and type(managers.upgrades.get_value) == "function" then
				local ok, default_value, level_value, parent_value =
					pcall(managers.upgrades.get_value, managers.upgrades, weapon_id)
				if ok then
					is_default = default_value == true
					weapon_level = tonumber(level_value) or 0
					got_parent = parent_value == true
				end
			end

			record.level = weapon_level
			record.skill_based = got_parent or (not is_default and weapon_level == 0
				and type(weapon_tweak) == "table" and not weapon_tweak.global_value)
			record._sblt_cus_update2_legacy_weapon = nil
		end
	end
end


function SavefileManager:perform_load(cache, progress_port, allow_version_mismatch)
	local matchmake_key = managers.network.matchmake._BUILD_SEARCH_INTEREST_KEY
	if not progress_port then
		Global.save_slots = cache or {}
		Global.save_slots.current_slot = Global.save_slots.current_slot or 1
	end

	if progress_port and cache then
		if not cache.UserManager then
			managers.user:save(cache)
			cache.UserManager[10] = false
			cache.UserManager[36] = 1.4
		end

		Global.save_slots[Global.save_slots.current_slot] = cache
		Global.save_slots[Global.save_slots.current_slot].game_version = matchmake_key
	end


	local data = Global.save_slots[Global.save_slots.current_slot]
	if not data then
		self:port_progress()
		
		return
	end

	local game_version = Global.save_slots[Global.save_slots.current_slot].game_version
	if game_version ~= matchmake_key and not allow_version_mismatch then
		local version_matched = nil
		for slot, slot_data in pairs(Global.save_slots) do
			if type(slot_data) == "table" and slot_data.game_version and slot_data.game_version == matchmake_key then
				version_matched = slot
			end
		end

		if version_matched then
			message_dialog(managers.localization:text("sblt_cus_game_version_changed"), managers.localization:text("sblt_cus_slot_switched"))
			data = Global.save_slots[version_matched]
			Global.save_slots.current_slot = version_matched
		else
			-- Open the save manager only after the informational dialog closes.
			-- Opening a menu node while a system-menu dialog is active can be
			-- swallowed by the menu stack, leaving the player at the title screen.
			message_dialog(
				managers.localization:text("sblt_cus_game_version_changed"),
				managers.localization:text("sblt_cus_slot_not_found"),
				function()
					self:change_slot()
				end
			)
			return
		end
	end

	if type(data) == "table" and table.size(data) > 0 then
		if progress_port then
			managers.menu:do_clear_progress()
			Global.save_slots[Global.save_slots.current_slot] = data
		end

		if not data.inventory_version or (data.inventory_version and data.inventory_version ~= SBLT_CUS:game_version()) then
			self:ported_data_fix()
		end

		-- This is deliberately independent of inventory_version: old Update 2
		-- saves can already carry the current marker but retain boolean entries.
		normalize_update2_weapon_registry(data)

		for _, class in pairs(managers_list) do
			if managers[class] then
				if type(managers[class].load) == "function" and class ~= "music" then
					managers[class]:load(data)
				end

				if type(managers[class].load_savedata) == "function" then
					managers[class]:load_savedata(data)
				end

				if type(managers[class].load_settings) == "function" then
					managers[class]:load_settings(data)
				end

				if type(managers[class].load_job_values) == "function" then
					managers[class]:load_job_values(data)
				end

				if type(managers[class].load_profile) == "function" then
					if class == "music" then
						managers[class]:load_profile(data.music_profile or {})
					else
						managers[class]:load_profile(data)
					end
				end
			end
		end

		-- Upgrades are loaded after BlackMarketManager in managers_list, so
		-- finalize migrated weapon progression data only after all managers load.
		finalize_update2_weapon_registry()

		if managers.menu_scene then
			managers.menu_scene:on_blackmarket_reset()
		end

		if managers.menu_component then
			managers.menu_component:refresh_player_profile_gui()
		end

		self:refresh_current_slot_name()

		managers.blackmarket:verify_dlc_items()
	end

	if progress_port then
		self:_save()
	end

	Global.savefile_manager.progress_loaded = true

	-- Snapshot the successfully loaded progress into a local-only native save,
	-- then copy its bytes into the periodic backup folders.
	if not progress_port and not self._local_restore_busy and type(self._schedule_local_periodic_backups) == "function" then
		local backup_ok, backup_error = pcall(self._schedule_local_periodic_backups, self)
		if not backup_ok and BLT and BLT.Log then
			BLT:Log(LogLevel.ERROR, "[SBLT CUS Save Backup] backup after load failed: " .. tostring(backup_error))
		end
	end

	if data.job_preserved then
		self.show_continue_job_button = data
		self:preserved_job_dialog(data)
	end
end

function SavefileManager:preserved_job_dialog(data)
	local button_list = {}
	table.insert(button_list, {text = managers.localization:text("dialog_yes"), callback_func = function()
			self.job_preserved = true

			Global.job_manager = data.job_preserved.job_manager
			Global.game_settings = data.job_preserved.game_settings
			Global.loot_manager = data.job_preserved.loot_manager
			Global.asset_manager = data.job_preserved.asset_manager
			Global.mission_manager = data.job_preserved.mission_manager

			if Global.game_settings.single_player then
				MenuCallbackHandler:play_single_player()
				MenuCallbackHandler:start_single_player_job({
					difficulty = Global.game_settings.difficulty,
					job_id = Global.job_manager.current_job.job_id
				})
			else
				if managers.job:activate_job(Global.job_manager.current_job.job_id) then
					managers.network.matchmake:create_lobby(MenuCallbackHandler:get_matchmake_attributes())
				end
			end
		end
	})
	table.insert(button_list, {text = managers.localization:text("dialog_no"), cancel_button = self.preserved_job_canceled, callback_func = function() self.preserved_job_canceled = true end})

	local job = data.job_preserved.job_manager.current_job
	local contract_info = {}
	table.insert(contract_info, string.format("%s %s", managers.localization:text(tweak_data.narrative.jobs[job.job_id].name_id), tweak_data.narrative.jobs[job.job_id].professional and "[" .. managers.localization:to_upper_text("cn_menu_pro_job") .. "]" or ""))

	if job.stages and job.stages > 1 then
		table.insert(contract_info, managers.localization:text("hud_days_title", {DAY = job.current_stage, DAYS = job.stages}))
	end
	
	table.insert(contract_info, string.rep("", tweak_data:difficulty_to_index(data.job_preserved.game_settings.difficulty) - 2))
	
	managers.system_menu:show({
		title = managers.localization:text("sblt_cus_preserved_contract"),
		text = managers.localization:text("sblt_cus_preserved_contract_text") .. "\n\n" .. table.concat(contract_info, "\n"),
		button_list = button_list
	})
end

function SavefileManager:_start_new_progress(target_slot, preserve_slots)
	-- A failed first save load can leave Global.save_slots uninitialized.
	-- For startup recovery, discard the broken profile; for an empty slot in
	-- the manager, preserve the other logical slots and reset only the target.
	local slot = tonumber(target_slot) or 1
	if preserve_slots and type(Global.save_slots) == "table" then
		Global.save_slots.current_slot = slot
	else
		Global.save_slots = {current_slot = slot}
	end
	Global.savefile_manager = Global.savefile_manager or {}
	Global.savefile_manager.progress_loaded = false
	self._empty_slot = nil

	-- Use the same clean-progress initialization as the first-run clear action.
	local new_data = {}
	self:perform_save(new_data)
	if new_data.UserManager then
		new_data.UserManager[10] = false
		new_data.UserManager[36] = 1.4
	end
	self:perform_load(new_data, "port_progress")
end

function SavefileManager:_continue_without_loading_save()
	-- Never read or reuse the failed save. Use the exact same initialization
	-- routine as the first-run "clear progress" action.
	self:_start_new_progress(self._save_manager_target_slot or 1, false)

	if self._save_manager_startup_overlay and type(self._save_manager_finish_startup) == "function"
		and self:_save_manager_finish_startup() then
		return
	end

	-- Complete the title-screen transition normally performed after loading.
	local state_machine = rawget(_G, "game_state_machine")
	if state_machine then
		local state_ok, state_name = pcall(function()
			return state_machine:current_state_name()
		end)
		if state_ok and state_name == "menu_titlescreen" then
			local transition_ok, transition_error = pcall(function()
				state_machine:change_state_by_name("menu_main")
			end)
			if not transition_ok and BLT and BLT.Log then
				BLT:Log(LogLevel.ERROR, "[SBLT CUS] Could not leave the title screen after starting with fresh progress: " .. tostring(transition_error))
			end
		end
	end
end

function SavefileManager:_confirm_continue_without_loading_save(status, selected_slot)
	managers.system_menu:show({
		title = managers.localization:text("sblt_cus_fresh_save_confirm_title"),
		text = managers.localization:text("sblt_cus_fresh_save_confirm_text"),
		focus_button = 2,
		button_list = {
			{
				text = managers.localization:text("dialog_yes"),
				callback_func = function()
					self:_continue_without_loading_save()
				end
			},
			{
				text = managers.localization:text("dialog_no"),
				cancel_button = true,
				callback_func = function()
					self:_show_save_read_error_dialog(status, selected_slot)
				end
			}
		}
	})
end

function SavefileManager:_show_save_read_error_dialog(status, selected_slot)
	if type(self.show_save_manager) == "function" then
		self:show_save_manager({
			error_status = status,
			retry_slot = selected_slot,
			target_slot = self._save_manager_target_slot
		})
	else
		managers.system_menu:show({
			title = managers.localization:text("sblt_cus_save_read_warning_title"),
			text = string.format(managers.localization:text("sblt_cus_save_not_loaded"), tostring(status)),
			button_list = {{text = managers.localization:text("dialog_ok")}}
		})
	end
end

function SavefileManager:_handle_save_read_error(status, selected_slot)
	if BLT and BLT.Log then
		BLT:Log(LogLevel.ERROR, "[SBLT CUS] Save read failed: " .. tostring(status))
	end

	self:_show_save_read_error_dialog(status, selected_slot)
end

local function get_save_load_status(save_data)
	if not save_data then
		return "NO_RESULT"
	end

	local ok, status = pcall(function()
		return table.get_key(SaveData, save_data:status())
	end)

	return ok and status or "UNKNOWN_ERROR"
end

function SavefileManager:_load(selected_slot, on_success)
	if type(SaveGameManager) == "userdata" then
		local task_data = {
			queued_in_save_manager = true,
			task_type = 2,
			first_slot = selected_slot or self.PROGRESS_SLOT,
			save_system = self.SAVE_SYSTEM
		}

		SaveGameManager:load(task_data, function(_, result_data)
			local slot_data = type_name(result_data) == "table" and result_data[selected_slot or self.PROGRESS_SLOT]
			if not slot_data then
				self:_handle_save_read_error("NO_RESULT", selected_slot)
				return
			end

			if slot_data.status == "FILE_NOT_FOUND" then
				if type(on_success) == "function" then
					self:_handle_save_read_error("FILE_NOT_FOUND", selected_slot)
					return
				end
				-- A missing primary progress file uses the existing first-run flow.
				message_dialog(
					managers.localization:text("sblt_cus_new_save_system"),
					string.format(managers.localization:text("sblt_cus_savefile_not_found"), slot_data.status),
					function()
						self:perform_load(slot_data.data, selected_slot)
					end
				)
			elseif slot_data.status ~= "OK" then
				self:_handle_save_read_error(slot_data.status, selected_slot)
			else
				self:perform_load(slot_data.data, selected_slot)
				if type(on_success) == "function" then
					local callback_ok, callback_error = pcall(on_success)
					if not callback_ok and BLT and BLT.Log then
						BLT:Log(LogLevel.ERROR, "[SBLT CUS] Post-load callback failed: " .. tostring(callback_error))
					end
				end
			end
		end)
	elseif type(NewSave) == "userdata" then
		local task = NewSave:load({
			save_slots = selected_slot or self.PROGRESS_SLOT,
			save_system = self.SAVE_SYSTEM
		})

		table.insert(self._task_queue, SavefileTaskHandler:new(task, 2, function(save_data)
			local status = get_save_load_status(save_data)
			if status == "FILE_NOT_FOUND" then
				if type(on_success) == "function" then
					self:_handle_save_read_error("FILE_NOT_FOUND", selected_slot)
					return
				end
				-- A missing primary progress file uses the existing first-run flow.
				self:perform_load(save_data and save_data:information(), selected_slot)
			elseif status ~= "OK" then
				self:_handle_save_read_error(status, selected_slot)
			else
				self:perform_load(save_data:information(), selected_slot)
				if type(on_success) == "function" then
					local callback_ok, callback_error = pcall(on_success)
					if not callback_ok and BLT and BLT.Log then
						BLT:Log(LogLevel.ERROR, "[SBLT CUS] Post-load callback failed: " .. tostring(callback_error))
					end
				end
			end
		end, function() end))
	end
end

function SavefileManager:perform_save(save_tbl)
	save_tbl.save_time = os.date()
	local old_data = deep_clone(save_tbl)
	for _, class in pairs(managers_list) do
		if managers[class] then
			if type(managers[class].save) == "function" then
				managers[class]:save(save_tbl)
			end

			if type(managers[class].save_savedata) == "function" then
				managers[class]:save_savedata(save_tbl)
			end

			if type(managers[class].save_settings) == "function" then
				managers[class]:save_settings(save_tbl)
			end

			if type(managers[class].save_job_values) == "function" then
				managers[class]:save_job_values(save_tbl)
			end

			if type(managers[class].save_profile) == "function" then
				if class == "music" then
					save_tbl.music_profile = save_tbl.music_profile or {}
					managers[class]:save_profile(save_tbl.music_profile)
				else
					managers[class]:save_profile(save_tbl)
				end
			end
		end
	end

	if not managers.infamy and old_data.ExperienceManager then
		save_tbl.ExperienceManager.rank = old_data.ExperienceManager.rank
	end

	if not save_tbl.game_version then
		save_tbl.game_version = managers.network.matchmake._BUILD_SEARCH_INTEREST_KEY
	end
end

function SavefileManager:_save(_, _, save_system)
	local slot = Global.save_slots.current_slot
	Global.save_slots[slot] = Global.save_slots[slot] or {}
	self:perform_save(Global.save_slots[slot])
	local suppress_local_backup = self._suppress_local_backup_once == true
	self._suppress_local_backup_once = nil

	if type(SaveGameManager) == "userdata" then
		SaveGameManager:save({
			queued_in_save_manager = true,
			date_format = "%c",
			max_queue_size = 1,
			first_slot = self.PROGRESS_SLOT,
			task_type = 3,
			subtitle = "",
			details = "",
			save_system = save_system or self.SAVE_SYSTEM,
			data = {Global.save_slots}
		}, function(_, result_data)
			local result = type(result_data) == "table" and result_data[self.PROGRESS_SLOT]
			if result and result.status == "OK" and not suppress_local_backup and type(self._schedule_local_periodic_backups) == "function" then
				local backup_ok, backup_error = pcall(self._schedule_local_periodic_backups, self)
				if not backup_ok and BLT and BLT.Log then
					BLT:Log(LogLevel.ERROR, "[SBLT CUS Save Backup] backup after save failed: " .. tostring(backup_error))
				end
			end
		end)
	elseif type(NewSave) == "userdata" then
		local param_map = {
			save_slots = self.PROGRESS_SLOT,
			save_system = save_system or self.SAVE_SYSTEM
		}
		local save_data = NewSave:create_save_data()
		save_data:set_subtitle("")
		save_data:set_details("")
		save_data:set_information(Global.save_slots)
		SavefileTaskHandler:new(NewSave:save(save_data, param_map), 3, function(result_data)
			local status_ok, status = pcall(function()
				return table.get_key(SaveData, result_data:status())
			end)
			if status_ok and status == "OK" and not suppress_local_backup and type(self._schedule_local_periodic_backups) == "function" then
				local backup_ok, backup_error = pcall(self._schedule_local_periodic_backups, self)
				if not backup_ok and BLT and BLT.Log then
					BLT:Log(LogLevel.ERROR, "[SBLT CUS Save Backup] backup after save failed: " .. tostring(backup_error))
				end
			end
		end, nil, "progress")
	end

	self:refresh_current_slot_name(true)
	self:show_icon(utf8.to_upper(managers.localization:text("savefile_saving")))
end

function SavefileManager:port_confirm_dialog(result_data, slot)
	local dialog_data = {
		button_list = {}
	}
	if slot then
		dialog_data.title = managers.localization:text("sblt_cus_confirm_changes")
		dialog_data.text = string.format(managers.localization:text("sblt_cus_port_from_savefile"), savefile_name(slot))
	else
		dialog_data.title = managers.localization:text("dialog_warning_title")
		dialog_data.text = managers.localization:text("dialog_are_you_sure_you_want_to_clear_progress")
	end

	table.insert(dialog_data.button_list, {
		text = managers.localization:text("dialog_yes"),
		callback_func = function()
			if self._empty_slot then
				Global.save_slots.current_slot = self._empty_slot
				self._empty_slot = nil
				self:show_icon(utf8.to_upper(managers.localization:text("sblt_cus_slot_changed")))
			end
			
			if slot then
				self:_load(slot)
			else
				self:_start_new_progress()
			end
		end
	})

	table.insert(dialog_data.button_list, {
		text = managers.localization:text("dialog_no"),
		cancel_button = true,
		callback_func = function()
			self:port_progress_dialog(result_data)
		end
	})

	managers.system_menu:show(dialog_data)
end

function SavefileManager:port_progress_dialog(result_data)
	local dialog_data = {
		title = managers.localization:text("sblt_cus_port_progress"),
		text = managers.localization:text("sblt_cus_port_dialog"),
		button_list = {}
	}

	for slot, _ in pairs(result_data) do
		local slot_name_text = slot_names[slot] and string.format("(%s)  ", slot_names[slot]) or ""
		table.insert(dialog_data.button_list, {
			text = string.format("%s%s", slot_name_text, tostring(slot)),
			num = slot,
			callback_func = function()
				self:port_confirm_dialog(result_data, slot)
			end,
		})
	end
	table.sort(dialog_data.button_list, function(a, b)
		return a.num > b.num
	end)

	if not Global.savefile_manager.progress_loaded then
		table.insert(dialog_data.button_list, {callback_func = function()
			self:port_progress_dialog(result_data)
		end})

		table.insert(dialog_data.button_list, {
			text = managers.localization:text("menu_clear_progress"),
			callback_func = function()
				self:port_confirm_dialog(result_data)
			end,
		})
	end

	if Global.savefile_manager.progress_loaded or self._empty_slot then
		table.insert(dialog_data.button_list, {callback_func = function()
			self:port_progress_dialog(result_data)
		end})

		local cancel_button = {
			text = managers.localization:text("menu_back"),
			cancel_button = true
		}

		if self._empty_slot then
			cancel_button.callback_func = function()
				self:change_slot()
				self._empty_slot = nil
			end
		end

		table.insert(dialog_data.button_list, cancel_button)
	end

	managers.system_menu:show_buttons(dialog_data)
end

function SavefileManager:port_progress()
	if type(self.show_save_manager) == "function" then
		self:show_save_manager({
			target_slot = Global.save_slots and Global.save_slots.current_slot or 1
		})
	end
end

function SavefileManager:perform_slot_change(slot, allow_version_mismatch)
	if Global.save_slots.current_slot ~= slot or not Global.savefile_manager.progress_loaded then
		if Global.save_slots[slot] then
			Global.save_slots.current_slot = slot
			self:perform_load(Global.save_slots[slot], true, allow_version_mismatch)
			if Global.save_slots[slot] and Global.savefile_manager.progress_loaded then
				self:show_icon("SLOT CHANGED")
			end
		elseif not Global.save_slots[slot] then
			self._empty_slot = slot
			self:port_progress()
		end
	end
end

function SavefileManager:change_slot()
	if type(self.show_save_manager) == "function" then
		self:show_save_manager({
			target_slot = Global.save_slots and Global.save_slots.current_slot or 1
		})
	end
end

function SavefileManager:show_icon(text)
	self._workspace:show()
	self._hide_gui_time = nil
	self._show_gui_time = TimerManager:main():time()
	self._gui_script:set_text(text)
	self._gui_script.indicator:animate(self._gui_script.saving)
end

function SavefileManager:current_slot(save_data, slot)
	local text = "Empty"
	if save_data then
		text = save_data.save_time or "--/--/--"

		if save_data.game_version then
			text = "(" .. save_data.game_version .. ")     " .. text
		end
	end

	return string.format("%s     [Slot %s]", text, string.rep("0", math.max(2 - string.len(slot), 0)) .. slot)
end

function SavefileManager:refresh_current_slot_name(current_node)
	local logic = managers.menu:active_menu() and managers.menu:active_menu().logic
	if logic then
		local node = logic:get_node("options")
		if node and node:parameters().name == "options" then
			local item = node:item("current_slot")
			if item then
				local slot = Global.save_slots.current_slot
				item:set_parameter("text_id", self:current_slot(Global.save_slots[slot], slot))
				managers.menu:active_menu().logic:refresh_node()
			end
		end
	end
end

function SavefileManager:update(t, dt)
	while self._task_queue[1] do
		if not self._task_handler then
			self._task_handler = self._task_queue[1]
			table.remove(self._task_queue, 1)
		end
	end

	while self._task_handler do
		if self._task_handler:update() then
			self._task_handler:destroy()
			self._task_handler = nil
		end
	end

	if self._hide_gui_time and TimerManager:main():time() >= self._hide_gui_time then
		self._workspace:hide()
		self._gui_script:set_text("")
		self._hide_gui_time = nil
	end

	if self._show_gui_time then
		local main_time = TimerManager:main():time()
		local check_t = 3
		if check_t < main_time - self._show_gui_time then
			self._hide_gui_time = main_time
		elseif main_time - self._show_gui_time > 1 then
			self._hide_gui_time = self._show_gui_time + check_t
		else
			self._hide_gui_time = self._show_gui_time + check_t
		end
		self._show_gui_time = nil
	end

end

function SavefileManager:is_in_loading_sequence()
	return not Global.savefile_manager.progress_loaded
end

function SavefileManager:load_progress()
end

function SavefileManager:load_game()
end

function SavefileManager:load_settings()
end

-- Keep the local-only backup feature isolated from the original save handler.
dofile(SBLT_CUS.path .. "Features/save_backup_manager.lua")