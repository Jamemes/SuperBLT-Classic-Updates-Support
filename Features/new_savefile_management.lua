
SavefileManager.SAVE_SYSTEM = type(Steam) ~= "userdata" and "local_hdd" or "steam_cloud"
SavefileManager.PROGRESS_SLOT = 2013
SavefileManager.BACKUP_SLOT = 2013
SavefileManager._task_queue = {}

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

local function is_reserved_slot_key(key)
	return key == "current_slot" or key == "_sblt_cus_slot_names"
end

local function is_slot_key(key)
	return type(key) == "number" and key > 0 and key == math.floor(key)
end

local function get_save_slot_keys(save_slots)
	local keys = {}
	if type(save_slots) ~= "table" then
		return keys
	end

	for key, data in pairs(save_slots) do
		if is_slot_key(key) and type(data) == "table" then
			table.insert(keys, key)
		end
	end
	table.sort(keys)
	return keys
end

-- Convert profiles created by the short-lived string-ID build back to numeric
-- table keys. Preserve the former text ID as a display name so older game
-- versions can continue reading Global.save_slots[1], Global.save_slots[2], etc.
local function migrate_save_slot_ids(save_slots)
	if type(save_slots) ~= "table" then
		return false
	end

	local old_names = type(save_slots._sblt_cus_slot_names) == "table" and save_slots._sblt_cus_slot_names or {}
	local names = {}
	for key, name in pairs(old_names) do
		if is_slot_key(key) and type(name) == "string" and name ~= "" then
			names[key] = name
		end
	end
	local current_slot = save_slots.current_slot
	local text_slots = {}
	local key_mapping = {}
	local used_slots = {}

	for key, data in pairs(save_slots) do
		if is_slot_key(key) and type(data) == "table" then
			used_slots[key] = true
		end
	end

	for key, data in pairs(save_slots) do
		if type(key) == "string" and not is_reserved_slot_key(key) and type(data) == "table" then
			table.insert(text_slots, {key = key, data = data})
		end
	end
	table.sort(text_slots, function(a, b)
		return utf8.to_lower(tostring(a.key)) < utf8.to_lower(tostring(b.key))
	end)

	local changed = false
	for _, entry in ipairs(text_slots) do
		local old_key = entry.key
		local preferred_index = tonumber(old_key)
		local new_index
		if preferred_index and preferred_index > 0 and preferred_index == math.floor(preferred_index) and not used_slots[preferred_index] then
			new_index = preferred_index
		else
			new_index = 1
			while used_slots[new_index] do
				new_index = new_index + 1
			end
		end

		used_slots[new_index] = true
		key_mapping[old_key] = new_index
		save_slots[new_index] = entry.data
		save_slots[old_key] = nil
		local previous_name = old_names[old_key]
		if type(previous_name) ~= "string" or previous_name == "" then
			previous_name = old_key
		end
		names[new_index] = previous_name
		entry.data._sblt_cus_slot_name = nil
		changed = true
	end

	for key, data in pairs(save_slots) do
		if is_slot_key(key) and type(data) == "table" then
			if type(names[key]) ~= "string" or names[key] == "" then
				if type(data._sblt_cus_slot_name) == "string" and data._sblt_cus_slot_name ~= "" then
					names[key] = data._sblt_cus_slot_name
					changed = true
				end
			end
			data._sblt_cus_slot_name = nil
		end
	end

	if current_slot ~= nil then
		local previous_current_slot = current_slot
		current_slot = key_mapping[current_slot] or current_slot
		if not is_slot_key(current_slot) or type(save_slots[current_slot]) ~= "table" then
			current_slot = nil
		end
		if current_slot ~= previous_current_slot then
			changed = true
		end
	end
	save_slots.current_slot = current_slot
	if next(names) ~= nil then
		save_slots._sblt_cus_slot_names = names
	elseif save_slots._sblt_cus_slot_names == nil then
		save_slots._sblt_cus_slot_names = nil
	end

	return changed
end

local function get_next_save_slot_index(save_slots)
	local slot = 1
	while type(save_slots) == "table" and type(save_slots[slot]) == "table" do
		slot = slot + 1
	end
	return slot
end

function SavefileManager:storage_changed()
	self:_load()
end

function SavefileManager:ported_data_fix()
	local save_slot = Global.save_slots.current_slot
	if not Global.save_slots[save_slot] then
		return
	end

	if Global.save_slots[save_slot].SkillTreeManager.VERSION ~= managers.skilltree.VERSION then
		Global.save_slots[save_slot]["SkillTreeManager" .. Global.save_slots[save_slot].SkillTreeManager.VERSION] = Global.save_slots[save_slot].SkillTreeManager
		if Global.save_slots[save_slot]["SkillTreeManager" .. managers.skilltree.VERSION] then
			Global.save_slots[save_slot].SkillTreeManager = Global.save_slots[save_slot]["SkillTreeManager" .. managers.skilltree.VERSION]
		else
			managers.skilltree:save(Global.save_slots[save_slot])
			managers.menu:show_skilltree_reseted()
			Global.save_slots[save_slot].PlayerManager.kit.equipment_slots = {}
		end
	end
	
	Global.save_slots[save_slot].stashed_items = Global.save_slots[save_slot].stashed_items or {}

	local default = managers.blackmarket:get_default_mask_blueprint()
	local blueprint_items = {
		color = "colors",
		color_a = "colors",
		color_b = "colors",
		color_c = "colors",
		material = "materials",
		pattern = "textures",
	}
	
	local returned_items = ""
	local used_slots = {}
	for id, item in pairs(Global.save_slots[save_slot].stashed_items) do
		local return_from_stash_allowed = true

		if item.mask_id then
			if tweak_data.blackmarket.masks[item.mask_id] then
				for type_id, blueprints_tweak in pairs(blueprint_items) do
					if not default[type_id] and item.blueprint[type_id] then
						return_from_stash_allowed = false
					end
					
					if (default[type_id] and not item.blueprint[type_id]) or (item.blueprint[type_id] and default[type_id] and not tweak_data.blackmarket[blueprints_tweak][item.blueprint[type_id].id]) then
						return_from_stash_allowed = false
					end
				end
			end
		else
			if not tweak_data.weapon[item.weapon_id] then
				return_from_stash_allowed = false
			else
				for _, part_id in pairs(item.blueprint) do
					if not tweak_data.weapon.factory.parts[part_id] then
						return_from_stash_allowed = false
						break
					end
				end
			end
		end

		if return_from_stash_allowed then
			local item_name = (item.mask_id and tweak_data.blackmarket.masks[item.mask_id] and managers.localization:text(tweak_data.blackmarket.masks[item.mask_id].name_id)) or (item.weapon_id and tweak_data.weapon[item.weapon_id] and managers.localization:text(tweak_data.weapon[item.weapon_id].name_id))

			local used_slot_item = Global.save_slots[save_slot].blackmarket.crafted_items[item.category][item.slot]
			if used_slot_item then
				used_slot_item.category = item.category
				table.insert(used_slots, used_slot_item)
			end
			Global.save_slots[save_slot].blackmarket.crafted_items[item.category][item.slot] = item
			
			returned_items = returned_items .. string.format("[Slot %s] %s (%s)", item.slot, item_name, item.category:capitalize()) .. "\n"
			Global.save_slots[save_slot].stashed_items[id] = nil
		end
	end

	if table.size(used_slots) > 0 then
		for _, moved_item in pairs(used_slots) do
			table.insert(Global.save_slots[save_slot].blackmarket.crafted_items[moved_item.category], moved_item)
		end
	end

	if returned_items ~= "" then
		message_dialog(managers.localization:text("sblt_cus_returned_title"), managers.localization:text("sblt_cus_returned_text") .. "\n\n" .. returned_items)
	end

	local stashed_items = ""
	local function add_to_stash(category, id, item)
		if not self["stashed_equipped_" .. category] then
			self["stashed_equipped_" .. category] = item.equipped
		end
		
		item.category = category
		item.slot = id
		item.equipped = false
		table.insert(Global.save_slots[save_slot].stashed_items, item)
		Global.save_slots[save_slot].blackmarket.crafted_items[category][id] = nil
		stashed_items = stashed_items .. string.format("[Slot %s] %s (%s)", id, item.mask_id or item.weapon_id, category:capitalize()) .. "\n"
	end

	for category, data in pairs(Global.save_slots[save_slot].blackmarket.crafted_items) do
		for id, item in pairs(Global.save_slots[save_slot].blackmarket.crafted_items[category]) do
			if item.mask_id then
				if not tweak_data.blackmarket.masks[item.mask_id] then
					add_to_stash("masks", id, item)
				else
					if id == 1 then
						Global.save_slots[save_slot].blackmarket.crafted_items[category][id].blueprint = default
					else
						for type_id, blueprints_tweak in pairs(blueprint_items) do
							if not default[type_id] and item.blueprint[type_id] then
								add_to_stash("masks", id, item)
							elseif (default[type_id] and not item.blueprint[type_id]) or (item.blueprint[type_id] and default[type_id] and not tweak_data.blackmarket[blueprints_tweak][item.blueprint[type_id].id]) then
								add_to_stash("masks", id, item)
							end
						end
					end
				end
			else
				if not tweak_data.weapon[item.weapon_id] then
					add_to_stash(category, id, item)
				else
					for _, part_id in pairs(Global.save_slots[save_slot].blackmarket.crafted_items[category][id].blueprint) do
						if not tweak_data.weapon.factory.parts[part_id] then
							add_to_stash(category, id, item)
							break
						end
					end
				end
			end
		end

		if self["stashed_equipped_" .. category] then
			if category == "masks" then
				Global.save_slots[save_slot].blackmarket.crafted_items[category][1].equipped = true
			else
				local weapon_id = category == "primaries" and "amcar" or "glock_17"
				local factory_id = managers.weapon_factory:get_factory_id_by_weapon_id(weapon_id)
				local blueprint = deep_clone(managers.weapon_factory:get_default_blueprint_by_factory_id(factory_id))
				
				table.insert(Global.save_slots[save_slot].blackmarket.crafted_items[category], {
					weapon_id = weapon_id,
					factory_id = factory_id,
					blueprint = blueprint,
					equipped = true
				})
			end
		end
	end

	if stashed_items ~= "" then
		message_dialog(managers.localization:text("sblt_cus_stashed_title"), managers.localization:text("sblt_cus_stashed_text") .. "\n\n" .. stashed_items)
	end

	for _, deployable in pairs(Global.save_slots[save_slot].PlayerManager.kit.equipment_slots) do
		if not tweak_data.equipments[deployable] then
			table.delete(Global.save_slots[save_slot].PlayerManager.kit.equipment_slots, deployable)
		end
	end

	Global.save_slots[save_slot].blackmarket.new_item_type_unlocked = {}
	Global.save_slots[save_slot].inventory_version = SBLT_CUS:game_version()
	Global.save_slots[save_slot].job_preserved = nil
end

function SavefileManager:perform_load(cache, progress_port, allow_version_mismatch)
	local matchmake_key = managers.network.matchmake._BUILD_SEARCH_INTEREST_KEY
	local migrated_slot_ids = false
	if not progress_port then
		Global.save_slots = cache or {}
		migrated_slot_ids = migrate_save_slot_ids(Global.save_slots)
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


	Global.savefile_manager = Global.savefile_manager or {}

	local initial_slot = Global.save_slots.current_slot
	if initial_slot == nil then
		initial_slot = get_save_slot_keys(Global.save_slots)[1]
	end
	local data = initial_slot and Global.save_slots[initial_slot] or nil

	-- A normal boot should reuse a profile created for this matchmaking build.
	-- Keep the previous active slot when it still matches; otherwise choose the
	-- first matching logical slot in ascending order. Only require manual
	-- selection when no slot contains the current matchmaking key.
	if not progress_port and not self._local_restore_busy then
		local preferred_data = initial_slot and Global.save_slots[initial_slot] or nil
		local version_matched

		if matchmake_key and type(preferred_data) == "table" and preferred_data.game_version == matchmake_key then
			version_matched = initial_slot
		else
			local matching_slots = {}
			for key, slot_data in pairs(Global.save_slots) do
				if is_slot_key(key) and type(slot_data) == "table"
					and matchmake_key and slot_data.game_version == matchmake_key then
					table.insert(matching_slots, key)
				end
			end
			table.sort(matching_slots)
			version_matched = matching_slots[1]
		end

		if version_matched then
			Global.save_slots.current_slot = version_matched
			self._save_manager_selection_required = nil
			self._save_manager_pending_startup = nil
			self._save_manager_startup_opening = nil
			self._save_manager_startup_open_requested = nil
			self._save_manager_startup_notice = nil
			self._save_manager_quit_dialog_open = nil
			data = Global.save_slots[version_matched]
		else
			local saved_game_version = type(data) == "table" and data.game_version or nil
			local version_mismatch = saved_game_version ~= matchmake_key
			local notice_title
			local notice_text

			if version_mismatch then
				notice_title = managers.localization:text("sblt_cus_game_version_changed")
				notice_text = managers.localization:text("sblt_cus_game_version_slot_not_found")
			else
				notice_title = managers.localization:text("sblt_cus_select_progress_slot_title")
				notice_text = managers.localization:text("sblt_cus_select_progress_slot_text")
			end

			-- No slot is made active on a mismatch. The manager will ask the
			-- player to choose an existing profile or initialize an empty one.
			Global.save_slots.current_slot = nil
			Global.savefile_manager = Global.savefile_manager or {}
			Global.savefile_manager.progress_loaded = true
			self._save_manager_selection_required = true
			self._save_manager_pending_startup = true
			self._save_manager_target_slot = nil
			self._save_manager_startup_notice = {
				title = notice_title,
				text = notice_text
			}

			if migrated_slot_ids then
				self._save_manager_metadata_dirty = true
				self:_save()
			end

			if type(self.show_save_manager) == "function" then
				self:show_save_manager({
					target_slot = nil,
					startup_notice = self._save_manager_startup_notice,
					defer_until_main_menu = true,
					refresh = true
				})
			end
			return
		end
	end

	data = Global.save_slots[Global.save_slots.current_slot]
	if not data then
		self:port_progress()
		return
	end

	if type(data) == "table" and table.size(data) > 0 then
		if progress_port then
			managers.menu:do_clear_progress()
			Global.save_slots[Global.save_slots.current_slot] = data
		end

		if not data.inventory_version or (data.inventory_version and data.inventory_version ~= SBLT_CUS:game_version()) then
			self:ported_data_fix()
		end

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

	if migrated_slot_ids then
		self._save_manager_metadata_dirty = true
		self:_save()
	end

	if self._save_manager_selection_required and Global.save_slots and Global.save_slots.current_slot ~= nil then
		self._save_manager_selection_required = nil
		self._save_manager_pending_startup = nil
		self._save_manager_startup_opening = nil
		self._save_manager_startup_notice = nil
		self._save_manager_quit_dialog_open = nil
		if type(self._save_manager_sync_back_lock) == "function" then
			self:_save_manager_sync_back_lock()
		end
	end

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
	-- Save the currently active profile before changing the live manager state.
	local save_slots = Global and Global.save_slots
	local active_slot = type(save_slots) == "table" and tonumber(save_slots.current_slot) or nil
	local progress_loaded = Global and Global.savefile_manager and Global.savefile_manager.progress_loaded == true
	if preserve_slots and active_slot and progress_loaded then
		self:_save()
	end

	-- Clear live managers now; the placeholder stays empty until explicit Load.
	if managers.menu and type(managers.menu.do_clear_progress) == "function" then
		local clear_ok, clear_error = pcall(managers.menu.do_clear_progress, managers.menu)
		if not clear_ok then
			error("could not clear live progress before creating a clean slot: " .. tostring(clear_error))
		end
	end

	local requested_slot = tonumber(target_slot)
	local slot
	if requested_slot and requested_slot > 0 and requested_slot == math.floor(requested_slot)
		and preserve_slots and type(save_slots) == "table" and type(save_slots[requested_slot]) == "table" then
		slot = requested_slot
	else
		slot = get_next_save_slot_index(preserve_slots and save_slots or nil)
	end
	if preserve_slots and type(save_slots) == "table" then
		save_slots[slot] = save_slots[slot] or {}
		save_slots.current_slot = slot
		Global.save_slots = save_slots
	else
		Global.save_slots = {[slot] = {}, current_slot = slot}
	end
	Global.savefile_manager = Global.savefile_manager or {}
	Global.savefile_manager.progress_loaded = false
	self._empty_slot = nil

	-- Save a clean snapshot after the live managers have been reset.
	local new_data = {}
	self:perform_save(new_data)
	if new_data.UserManager then
		new_data.UserManager[10] = false
		new_data.UserManager[36] = 1.4
	end
	Global.save_slots[slot] = new_data
	self:perform_load(new_data, "port_progress")
end

function SavefileManager:_continue_without_loading_save()
	-- Never read or reuse the failed save. Use the exact same initialization
	-- routine as the first-run "clear progress" action.
	self:_start_new_progress(self._save_manager_target_slot or get_next_save_slot_index(Global and Global.save_slots or {}), false)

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
				-- The missing primary progress file is handled by the startup slot manager.
				if selected_slot == nil then
					self:perform_load(slot_data.data, selected_slot)
				else
					message_dialog(
						managers.localization:text("sblt_cus_new_save_system"),
						string.format(managers.localization:text("sblt_cus_savefile_not_found"), slot_data.status),
						function()
							self:perform_load(slot_data.data, selected_slot)
						end
					)
				end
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

function SavefileManager:_save(_, _, save_system, on_complete)
	local completion_called = false
	local function complete_save(success, status)
		if completion_called then
			return
		end
		completion_called = true
		if type(on_complete) == "function" then
			on_complete(success == true, status or (success and "OK" or "UNKNOWN_ERROR"))
		end
	end

	local save_slots = Global and Global.save_slots
	if type(save_slots) ~= "table" then
		complete_save(false, "NO_SAVE_SLOT_TABLE")
		return
	end

	local slot = save_slots.current_slot
	local metadata_only = slot == nil
	if metadata_only and not self._save_manager_metadata_dirty then
		-- Startup is waiting for the player to select a progress slot.
		complete_save(false, "NO_ACTIVE_SLOT_OR_DIRTY_METADATA")
		return
	end

	if not metadata_only then
		save_slots[slot] = save_slots[slot] or {}
		self:perform_save(save_slots[slot])
	end

	local suppress_local_backup = self._suppress_local_backup_once == true
	self._suppress_local_backup_once = nil
	self._save_manager_metadata_dirty = nil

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
			local status = result and result.status or "NO_RESULT"
			if status == "OK" and not metadata_only and not suppress_local_backup and type(self._schedule_local_periodic_backups) == "function" then
				local backup_ok, backup_error = pcall(self._schedule_local_periodic_backups, self)
				if not backup_ok and BLT and BLT.Log then
					BLT:Log(LogLevel.ERROR, "[SBLT CUS Save Backup] backup after save failed: " .. tostring(backup_error))
				end
			end
			complete_save(status == "OK", status)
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
		local task_error = type(on_complete) == "function" and function(reason)
			complete_save(false, reason or "SAVE_FAILED")
		end or nil
		SavefileTaskHandler:new(NewSave:save(save_data, param_map), 3, function(result_data)
			local status_ok, status = pcall(function()
				return table.get_key(SaveData, result_data:status())
			end)
			local resolved_status = status_ok and status or "UNKNOWN_ERROR"
			if status_ok and status == "OK" and not metadata_only and not suppress_local_backup and type(self._schedule_local_periodic_backups) == "function" then
				local backup_ok, backup_error = pcall(self._schedule_local_periodic_backups, self)
				if not backup_ok and BLT and BLT.Log then
					BLT:Log(LogLevel.ERROR, "[SBLT CUS Save Backup] backup after save failed: " .. tostring(backup_error))
				end
			end
			complete_save(status_ok and status == "OK", resolved_status)
		end, task_error, "progress")
	else
		complete_save(false, "NO_SUPPORTED_SAVE_HANDLER")
	end

	self:refresh_current_slot_name(true)
	if not metadata_only then
		self:show_icon(utf8.to_upper(managers.localization:text("savefile_saving")))
	end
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
			target_slot = Global.save_slots and Global.save_slots.current_slot
		})
	end
end

function SavefileManager:perform_slot_change(slot, allow_version_mismatch)
	if Global.save_slots.current_slot ~= slot or not Global.savefile_manager.progress_loaded then
		local slot_data = Global.save_slots[slot]
		if type(slot_data) == "table" and table.size(slot_data) > 0 then
			Global.save_slots.current_slot = slot
			self:perform_load(slot_data, true, allow_version_mismatch)
			if Global.save_slots[slot] and Global.savefile_manager.progress_loaded then
				self:show_icon("SLOT CHANGED")
			end
		else
			-- Empty placeholders are only initialized when selected and loaded.
			self._empty_slot = slot
			self:port_progress()
		end
	end
end
function SavefileManager:change_slot(target_slot)
	if type(self.show_save_manager) == "function" then
		local current_slot = Global.save_slots and Global.save_slots.current_slot
		self:show_save_manager({
			target_slot = target_slot or current_slot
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

	local slot_names = Global and Global.save_slots and Global.save_slots._sblt_cus_slot_names
	local numeric_slot = tonumber(slot)
	local slot_name = type(slot_names) == "table" and numeric_slot and slot_names[numeric_slot]
	if type(slot_name) ~= "string" or slot_name:gsub("%s", "") == "" then
		slot_name = type(save_data) == "table" and save_data._sblt_cus_slot_name
	end
	if type(slot_name) ~= "string" or slot_name:gsub("%s", "") == "" then
		slot_name = managers.localization:text("sblt_cus_save_manager_default_slot_name", {
			SLOT = tostring(numeric_slot or 0)
		})
	end
	if type(slot_name) == "string" and slot_name ~= "" then
		text = slot_name .. "     |     " .. text
	end

	return string.format("%s     [Slot %02d]", text, tonumber(slot) or 0)
end

	function SavefileManager:refresh_current_slot_name(current_node)
	local active_menu = managers.menu:active_menu()
	local logic = active_menu and active_menu.logic
	if logic then
		local node = logic:get_node("options")
		if node and node:parameters().name == "options" then
			local item = node:item("current_slot")
			if item then
				local slot = Global.save_slots and Global.save_slots.current_slot
				local text = slot and self:current_slot(Global.save_slots[slot], slot) or managers.localization:text("sblt_cus_save_manager_no_active_slot")
				item:set_parameter("text_id", text)
				logic:refresh_node()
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