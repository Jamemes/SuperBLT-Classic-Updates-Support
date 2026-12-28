-- Local periodic backups for SuperBLT-CUS.
--
-- Backups are byte-for-byte copies of a native local_hdd save of the current
-- progress slot. They are kept in %LOCALAPPDATA%/PAYDAY 2/saves/<SteamID64>/
-- SuperBLT-CUS, outside Steam Cloud's userdata/<account>/218620/remote directory.

local BACKUP_PREFIX = "[SBLT CUS Save Backup] "
local LOCAL_SAVE_SYSTEM = "local_hdd"
local BACKUP_FOLDER_NAME = "SuperBLT-CUS"
local GROUPS = {
	daily = {directory = "Daily", retention = 7, pattern = "^%d%d%d%d%-%d%d%-%d%d%.sav$"},
	weekly = {directory = "Weekly", retention = 4, pattern = "^%d%d%d%d%-W%d%d%.sav$"},
	monthly = {directory = "Monthly", retention = 12, pattern = "^%d%d%d%d%-%d%d%.sav$"}
}
local GROUP_ORDER = {"daily", "weekly", "monthly"}

local function log_backup(message, is_error)
	local text = BACKUP_PREFIX .. tostring(message)
	if BLT and BLT.Log and LogLevel then
		BLT:Log(is_error and LogLevel.ERROR or LogLevel.INFO, text)
	elseif Application and Application.debug then
		Application:debug(text)
	end
end

local function normalize_path(path)
	return tostring(path or ""):gsub("\\", "/"):gsub("/+", "/"):gsub("/$", "")
end

local function get_steam_id()
	local user_id
	if type(Steam) == "userdata" then
		pcall(function()
			user_id = Steam:userid()
		end)
	end
	if not user_id and managers and managers.network and managers.network.account then
		pcall(function()
			user_id = managers.network.account:player_id()
		end)
	end
	user_id = tostring(user_id or "")
	if not user_id:match("^%d+$") or #user_id < 8 or #user_id > 20 then
		return nil
	end
	return user_id
end

local function get_local_profile_directory()
	local local_app_data = os.getenv("LOCALAPPDATA")
	local steam_id = get_steam_id()
	if not local_app_data or local_app_data == "" or not steam_id then
		return nil, "LOCALAPPDATA or a valid Steam profile ID is unavailable"
	end
	return normalize_path(local_app_data) .. "/PAYDAY 2/saves/" .. steam_id
end

local function directory_exists(path)
	if not file or type(file.DirectoryExists) ~= "function" then
		return false
	end
	local ok, exists = pcall(file.DirectoryExists, path)
	return ok and exists == true
end

local function ensure_directory(path)
	path = normalize_path(path)
	if directory_exists(path) then
		return true
	end
	if not file or type(file.CreateDirectory) ~= "function" then
		return false, "file.CreateDirectory is unavailable"
	end
	local ok, result = pcall(file.CreateDirectory, path)
	if not ok then
		return false, result
	end
	if directory_exists(path) then
		return true
	end
	return false, "directory was not created"
end

local function file_size(path)
	local handle = io.open(path, "rb")
	if not handle then
		return nil
	end
	local size = handle:seek("end")
	handle:close()
	return size
end

local function file_exists(path)
	local handle = io.open(path, "rb")
	if not handle then
		return false
	end
	handle:close()
	return true
end

local function make_directories(profile_directory)
	local saves_directory = profile_directory:match("^(.*)/[^/]+$")
	local payday_directory = saves_directory and saves_directory:match("^(.*)/saves$")
	local root = profile_directory .. "/" .. BACKUP_FOLDER_NAME
	local paths = {
		payday_directory,
		saves_directory,
		profile_directory,
		root,
		root .. "/Daily",
		root .. "/Weekly",
		root .. "/Monthly"
	}
	for _, path in ipairs(paths) do
		local ok, error_text = ensure_directory(path)
		if not ok then
			return nil, error_text
		end
	end
	return root
end

local function copy_file_atomic(source_path, destination_path)
	local source, source_error = io.open(source_path, "rb")
	if not source then
		return false, "cannot open source: " .. tostring(source_error)
	end

	local source_size = source:seek("end")
	if not source_size or source_size <= 0 then
		source:close()
		return false, "source save is empty or its size cannot be read"
	end
	local seek_ok = source:seek("set", 0)
	if not seek_ok then
		source:close()
		return false, "cannot rewind source save"
	end

	local temporary_path = destination_path .. ".tmp"
	local previous_path = destination_path .. ".previous"
	if file_exists(previous_path) then
		if file_exists(destination_path) then
			os.remove(previous_path)
		else
			local recovered, recovery_error = os.rename(previous_path, destination_path)
			if not recovered then
				source:close()
				return false, "could not recover previous backup: " .. tostring(recovery_error)
			end
		end
	end
	os.remove(temporary_path)
	local destination, destination_error = io.open(temporary_path, "wb")
	if not destination then
		source:close()
		return false, "cannot create temporary backup: " .. tostring(destination_error)
	end

	local copied = 0
	local write_error
	while true do
		local chunk = source:read(65536)
		if not chunk then
			break
		end
		local ok, error_text = destination:write(chunk)
		if not ok then
			write_error = error_text or "write failed"
			break
		end
		copied = copied + #chunk
	end
	source:close()

	if not write_error then
		local flush_ok, flush_error = destination:flush()
		if not flush_ok then
			write_error = flush_error or "flush failed"
		end
	end
	local close_ok, close_error = destination:close()
	if not close_ok and not write_error then
		write_error = close_error or "close failed"
	end
	if write_error then
		os.remove(temporary_path)
		return false, "could not write temporary backup: " .. tostring(write_error)
	end

	if copied ~= source_size or file_size(temporary_path) ~= source_size then
		os.remove(temporary_path)
		return false, string.format("backup size mismatch (source=%s, copied=%s)", tostring(source_size), tostring(copied))
	end

	local had_previous = file_exists(destination_path)
	if had_previous then
		local moved, move_error = os.rename(destination_path, previous_path)
		if not moved then
			os.remove(temporary_path)
			return false, "could not protect previous backup: " .. tostring(move_error)
		end
	end

	local committed, commit_error = os.rename(temporary_path, destination_path)
	if not committed then
		if had_previous then
			os.rename(previous_path, destination_path)
		end
		os.remove(temporary_path)
		return false, "could not commit backup file: " .. tostring(commit_error)
	end

	if had_previous then
		os.remove(previous_path)
	end
	return true, source_size
end

local function positive_mod(value, divisor)
	return ((value % divisor) + divisor) % divisor
end

local function days_from_civil(year, month, day)
	year = year - (month <= 2 and 1 or 0)
	local era = math.floor(year / 400)
	local year_of_era = year - era * 400
	local adjusted_month = month + (month > 2 and -3 or 9)
	local day_of_year = math.floor((153 * adjusted_month + 2) / 5) + day - 1
	local day_of_era = year_of_era * 365 + math.floor(year_of_era / 4) - math.floor(year_of_era / 100) + day_of_year
	return era * 146097 + day_of_era - 719468
end

local function civil_from_days(days)
	local z = days + 719468
	local era = math.floor(z / 146097)
	local day_of_era = z - era * 146097
	local year_of_era = math.floor((day_of_era - math.floor(day_of_era / 1460) + math.floor(day_of_era / 36524) - math.floor(day_of_era / 146096)) / 365)
	local year = year_of_era + era * 400
	local day_of_year = day_of_era - (365 * year_of_era + math.floor(year_of_era / 4) - math.floor(year_of_era / 100))
	local month_prime = math.floor((5 * day_of_year + 2) / 153)
	local day = day_of_year - math.floor((153 * month_prime + 2) / 5) + 1
	local month = month_prime + (month_prime < 10 and 3 or -9)
	year = year + (month <= 2 and 1 or 0)
	return year, month, day
end

local function get_period_keys()
	local now = os.date("*t")
	local days = days_from_civil(now.year, now.month, now.day)
	local weekday = positive_mod(days + 3, 7) -- Monday = 0
	local thursday = days + (3 - weekday)
	local iso_year = civil_from_days(thursday)
	local jan4 = days_from_civil(iso_year, 1, 4)
	local jan4_weekday = positive_mod(jan4 + 3, 7)
	local week_one_monday = jan4 - jan4_weekday
	local iso_week = math.floor((thursday - week_one_monday) / 7) + 1

	return {
		daily = string.format("%04d-%02d-%02d", now.year, now.month, now.day),
		weekly = string.format("%04d-W%02d", iso_year, iso_week),
		monthly = string.format("%04d-%02d", now.year, now.month)
	}
end

local function get_backup_file_path(root, kind, key)
	return root .. "/" .. GROUPS[kind].directory .. "/" .. key .. ".sav"
end

local function list_directory_files(path)
	if not file or type(file.GetFiles) ~= "function" then
		return {}
	end
	local query_path = normalize_path(path) .. "/"
	local ok, files = pcall(file.GetFiles, query_path)
	return ok and type(files) == "table" and files or {}
end

local function trim_backup_directory(path, kind)
	local group = GROUPS[kind]
	local names = {}
	for _, name in pairs(list_directory_files(path)) do
		if type(name) == "string" and name:match(group.pattern) then
			table.insert(names, name)
		end
	end
	table.sort(names, function(a, b)
		return a > b
	end)
	for index = group.retention + 1, #names do
		local remove_path = path .. "/" .. names[index]
		local ok, error_text = os.remove(remove_path)
		if not ok then
			log_backup("could not remove expired " .. kind .. " backup " .. remove_path .. ": " .. tostring(error_text), true)
		end
	end
end

local function get_restore_entries(root)
	local entries = {}
	for _, kind in ipairs(GROUP_ORDER) do
		local directory = root .. "/" .. GROUPS[kind].directory
		for _, name in pairs(list_directory_files(directory)) do
			if type(name) == "string" and name:match(GROUPS[kind].pattern) then
				local key = name:gsub("%.sav$", "")
				table.insert(entries, {
					kind = kind,
					key = key,
					path = directory .. "/" .. name
				})
			end
		end
	end
	table.sort(entries, function(a, b)
		if a.key == b.key then
			return a.kind < b.kind
		end
		return a.key > b.key
	end)
	return entries
end

function SavefileManager:get_local_periodic_backup_entries()
	local profile_directory, path_error = get_local_profile_directory()
	if not profile_directory then
		return {}, path_error
	end
	local root = profile_directory .. "/" .. BACKUP_FOLDER_NAME
	local entries = get_restore_entries(root)
	local usable = {}
	for _, entry in ipairs(entries) do
		local size = file_size(entry.path)
		if size and size > 0 then
			entry.size = size
			table.insert(usable, entry)
		end
	end
	return usable
end

function SavefileManager:has_local_periodic_backups()
	local profile_directory = get_local_profile_directory()
	if not profile_directory then
		return false
	end

	local root = profile_directory .. "/" .. BACKUP_FOLDER_NAME
	for _, entry in ipairs(get_restore_entries(root)) do
		if (file_size(entry.path) or 0) > 0 then
			return true
		end
	end

	return false
end

local function get_save_status(save_data)
	if not save_data then
		return nil
	end
	local ok, status = pcall(function()
		return table.get_key(SaveData, save_data:status())
	end)
	return ok and status or nil
end

local function has_progress_slot_data(data)
	if type(data) ~= "table" then
		return false
	end

	for key, value in pairs(data) do
		if key ~= "current_slot" and key ~= "_sblt_cus_slot_names" and type(value) == "table" then
			local numeric_key = tonumber(key)
			if numeric_key then
				if numeric_key > 0 and numeric_key == math.floor(numeric_key) then
					return true
				end
			elseif type(key) == "string" and key ~= "" then
				-- Older profiles used non-numeric string identifiers. They are
				-- migrated to positive numeric indices by perform_load().
				return true
			end
		end
	end

	return false
end

local function source_save_path(profile_directory, manager)
	return profile_directory .. "/save" .. tostring(manager.PROGRESS_SLOT or 2013) .. ".sav"
end

local function local_progress_slot(manager)
	return manager.PROGRESS_SLOT or 2013
end

function SavefileManager:_finish_local_periodic_backups(success, reason)
	local profile_directory = self._local_backup_profile_directory
	local root = self._local_backup_root
	local queue = self._local_backup_queue or {}
	local source_path = profile_directory and source_save_path(profile_directory, self)

	if success and profile_directory and root and source_path then
		local source_size = file_size(source_path)
		if not source_size or source_size <= 0 then
			log_backup("local native save reported success, but its file is missing or empty: " .. source_path, true)
		else
			for _, item in ipairs(queue) do
				local copied, copy_result = copy_file_atomic(source_path, item.path)
				if copied then
					trim_backup_directory(root .. "/" .. GROUPS[item.kind].directory, item.kind)
					log_backup(string.format("created local %s backup %s (%d bytes)", item.kind, item.key, copy_result))
				else
					log_backup(string.format("failed to copy %s backup %s: %s", item.kind, item.key, tostring(copy_result)), true)
				end
			end
		end
	else
		log_backup("local native backup save failed: " .. tostring(reason or "unknown error"), true)
	end

	self._local_backup_busy = nil
	self._local_backup_queue = nil
	self._local_backup_snapshot = nil
	self._local_backup_profile_directory = nil
	self._local_backup_root = nil
end

function SavefileManager:_start_local_periodic_backups()
	local queue = self._local_backup_queue
	local snapshot = self._local_backup_snapshot
	local profile_directory = self._local_backup_profile_directory
	if type(queue) ~= "table" or #queue == 0 or type(snapshot) ~= "table" or not profile_directory then
		self:_finish_local_periodic_backups(false, "backup task data is incomplete")
		return
	end

	local slot = local_progress_slot(self)
	if type(SaveGameManager) == "userdata" then
		local task_data = {
			queued_in_save_manager = true,
			task_type = 3,
			first_slot = slot,
			max_queue_size = 1,
			date_format = "%c",
			subtitle = "SuperBLT-CUS local backup",
			details = "Local-only periodic backup",
			save_system = LOCAL_SAVE_SYSTEM,
			data = {snapshot}
		}
		local ok, error_text = pcall(function()
			SaveGameManager:save(task_data, function(_, result_data)
				local result = type(result_data) == "table" and result_data[slot]
				local success = result and result.status == "OK"
				self:_finish_local_periodic_backups(success, result and result.status or "no result")
			end)
		end)
		if not ok then
			self:_finish_local_periodic_backups(false, error_text)
		end
	elseif type(NewSave) == "userdata" then
		local ok, error_text = pcall(function()
			local save_data = NewSave:create_save_data()
			save_data:set_subtitle("SuperBLT-CUS local backup")
			save_data:set_details("Local-only periodic backup")
			save_data:set_information(snapshot)
			local task = NewSave:save(save_data, {
				save_slots = slot,
				save_system = LOCAL_SAVE_SYSTEM
			})
			table.insert(self._task_queue, SavefileTaskHandler:new(task, 3, function(result_data)
				local status = get_save_status(result_data)
				self:_finish_local_periodic_backups(status == "OK", status or "no result")
			end, nil, "local_backup"))
		end)
		if not ok then
			self:_finish_local_periodic_backups(false, error_text)
		end
	else
		self:_finish_local_periodic_backups(false, "no supported native save handler")
	end
end

function SavefileManager:_schedule_local_periodic_backups()
	if self._local_backup_busy or self._local_restore_busy then
		return
	end
	if not Global or type(Global.save_slots) ~= "table" or not Global.save_slots.current_slot then
		log_backup("skipped local backup: progress data is not loaded", true)
		return
	end

	local profile_directory, path_error = get_local_profile_directory()
	if not profile_directory then
		if not self._local_backup_path_warning then
			self._local_backup_path_warning = true
			log_backup("local backup path unavailable; backups are disabled: " .. tostring(path_error), true)
		end
		return
	end

	local root, directory_error = make_directories(profile_directory)
	if not root then
		log_backup("could not create local backup directories: " .. tostring(directory_error), true)
		return
	end

	local periods = get_period_keys()
	local queue = {}
	for _, kind in ipairs(GROUP_ORDER) do
		local path = get_backup_file_path(root, kind, periods[kind])
		if not file_exists(path) or (file_size(path) or 0) <= 0 then
			table.insert(queue, {kind = kind, key = periods[kind], path = path})
		end
	end
	if #queue == 0 then
		return
	end

	local ok, snapshot = pcall(deep_clone, Global.save_slots)
	if not ok or type(snapshot) ~= "table" then
		log_backup("could not snapshot current save data: " .. tostring(snapshot), true)
		return
	end

	self._local_backup_busy = true
	self._local_backup_queue = queue
	self._local_backup_snapshot = snapshot
	self._local_backup_profile_directory = profile_directory
	self._local_backup_root = root
	log_backup(string.format("writing %d local backup source file(s) to local_hdd slot %s", #queue, tostring(local_progress_slot(self))))
	self:_start_local_periodic_backups()
end

local function choose_restore_active_slot(manager, data)
	local current_slot = data.current_slot
	local current_numeric = tonumber(current_slot)
	local current_is_valid_key = current_slot ~= nil
		and (not current_numeric or (current_numeric > 0 and current_numeric == math.floor(current_numeric)))
	if current_is_valid_key and type(data[current_slot]) == "table" then
		return current_slot
	end

	local preferred_slot = tonumber(manager._save_manager_target_slot)
	if preferred_slot and preferred_slot > 0 and preferred_slot == math.floor(preferred_slot)
		and type(data[preferred_slot]) == "table" then
		data.current_slot = preferred_slot
		log_backup("backup had no valid active slot; using the selected target slot " .. tostring(preferred_slot))
		return preferred_slot
	end

	local first_numeric_key
	local first_string_key
	for key, value in pairs(data) do
		if key ~= "current_slot" and key ~= "_sblt_cus_slot_names" and type(value) == "table" then
			local numeric_key = tonumber(key)
			if numeric_key and numeric_key > 0 and numeric_key == math.floor(numeric_key) then
				if not first_numeric_key or numeric_key < tonumber(first_numeric_key) then
					first_numeric_key = key
				end
			elseif type(key) == "string" and key ~= "" and not numeric_key
				and (not first_string_key or key < first_string_key) then
				first_string_key = key
			end
		end
	end

	local fallback_slot = first_numeric_key or first_string_key
	if fallback_slot ~= nil then
		data.current_slot = fallback_slot
		log_backup("backup had no valid active slot; selected the first available profile " .. tostring(fallback_slot))
	end
	return fallback_slot
end

local function apply_restored_data(manager, data, entry, on_success, on_failure)
	if not has_progress_slot_data(data) then
		log_backup("selected backup does not contain a valid progress-slot set", true)
		manager._local_restore_busy = nil
		manager._local_restore_profile_directory = nil
		if type(on_failure) == "function" then on_failure("INVALID_BACKUP_DATA") end
		return
	end
	if choose_restore_active_slot(manager, data) == nil then
		manager._local_restore_busy = nil
		manager._local_restore_profile_directory = nil
		if type(on_failure) == "function" then on_failure("NO_RESTORABLE_PROGRESS_SLOT") end
		return
	end

	-- perform_load marks this flag only after the selected profile and its
	-- managers have been loaded. Clear the previous value so an exception from
	-- an old load cannot be mistaken for a completed restore.
	Global.savefile_manager = type(Global.savefile_manager) == "table" and Global.savefile_manager or {}
	local savefile_state = Global.savefile_manager
	savefile_state.progress_loaded = false

	local load_ok, load_error = pcall(function()
		manager:perform_load(data, nil)
	end)
	local load_completed = Global.save_slots == data
		and Global.savefile_manager == savefile_state
		and savefile_state.progress_loaded == true

	manager._local_restore_profile_directory = nil
	manager._local_restore_busy = nil

	if not load_completed then
		local reason = load_ok and "LOAD_NOT_COMPLETED" or load_error
		log_backup("could not apply local backup " .. tostring(entry.key) .. ": " .. tostring(reason), true)
		if type(on_failure) == "function" then on_failure(reason) end
		return
	end

	-- Some builds throw from a post-load UI hook after all managers and the
	-- progress-loaded flag have already been updated. Keep the restored data
	-- and continue with the primary save instead of reporting a false load
	-- failure in that case.
	if not load_ok then
		log_backup("backup data was loaded, but a post-load callback raised an error: " .. tostring(load_error), true)
	end

	manager._save_manager_metadata_dirty = true
	manager._suppress_local_backup_once = true
	local completion_called = false
	local save_started, save_error = pcall(function()
		manager:_save(nil, nil, nil, function(success, status)
			if completion_called then
				return
			end
			completion_called = true

			if not success then
				manager._suppress_local_backup_once = nil
				manager._save_manager_metadata_dirty = true
				log_backup("backup was loaded, but could not be written to the primary save system: " .. tostring(status or "unknown error"), true)
				if type(on_failure) == "function" then
					on_failure("PRIMARY_SAVE_FAILED: " .. tostring(status or "unknown error"))
				end
				return
			end

			log_backup(string.format("restored local %s backup %s and saved it to the primary save system", entry.kind, entry.key))
			if type(on_success) == "function" then
				local callback_ok, callback_error = pcall(on_success)
				if not callback_ok then
					log_backup("post-restore callback failed: " .. tostring(callback_error), true)
				end
			end
		end)
	end)

	if not save_started and not completion_called then
		manager._suppress_local_backup_once = nil
		log_backup("backup was loaded, but the primary save could not be started: " .. tostring(save_error), true)
		if type(on_failure) == "function" then
			on_failure("PRIMARY_SAVE_START_FAILED: " .. tostring(save_error))
		end
	end
end

function SavefileManager:restore_local_periodic_backup(entry, on_success, on_failure)
	if type(entry) ~= "table" or type(entry.path) ~= "string" then
		if type(on_failure) == "function" then on_failure("INVALID_BACKUP_ENTRY") end
		return
	end
	if self._local_restore_busy or self._local_backup_busy then
		log_backup("cannot restore while another local backup operation is active", true)
		if type(on_failure) == "function" then on_failure("BACKUP_OPERATION_BUSY") end
		return
	end

	local profile_directory, path_error = get_local_profile_directory()
	if not profile_directory then
		log_backup("cannot restore local backup: " .. tostring(path_error), true)
		if type(on_failure) == "function" then on_failure(path_error) end
		return
	end
	local root, directory_error = make_directories(profile_directory)
	if not root then
		log_backup("cannot access local save profile directory: " .. tostring(directory_error), true)
		if type(on_failure) == "function" then on_failure(directory_error) end
		return
	end

	local scratch_path = source_save_path(profile_directory, self)
	local copied, copy_error = copy_file_atomic(entry.path, scratch_path)
	if not copied then
		log_backup("could not stage selected backup for restore: " .. tostring(copy_error), true)
		if type(on_failure) == "function" then on_failure(copy_error) end
		return
	end
	self._local_restore_busy = true
	self._local_restore_profile_directory = profile_directory

	local function on_loaded(data, status)
		if has_progress_slot_data(data) then
			if status ~= "OK" then
				-- A few legacy handlers can return a decoded information table
				-- together with a non-OK/unknown status. The slot table itself is
				-- the authoritative payload check; do not discard valid progress.
				log_backup("native backup loader returned status " .. tostring(status or "unknown")
					.. " together with a valid progress-slot table; continuing with the decoded data")
			end
			apply_restored_data(self, data, entry, on_success, on_failure)
		else
			self._local_restore_profile_directory = nil
			self._local_restore_busy = nil
			local reason = status == "OK" and "INVALID_BACKUP_DATA" or status or "NO_RESULT"
			log_backup("could not decode a valid progress-slot table from the staged local backup: " .. tostring(reason), true)
			if type(on_failure) == "function" then on_failure(reason) end
		end
	end

	if type(SaveGameManager) == "userdata" then
		local started, start_error = pcall(function()
			SaveGameManager:load({
				queued_in_save_manager = true,
				task_type = 2,
				first_slot = local_progress_slot(self),
				save_system = LOCAL_SAVE_SYSTEM
			}, function(_, result_data)
				local result = type(result_data) == "table" and result_data[local_progress_slot(self)]
				on_loaded(result and result.data, result and result.status or "no result")
			end)
		end)
		if not started then
			self._local_restore_profile_directory = nil
			self._local_restore_busy = nil
			log_backup("could not start local backup load: " .. tostring(start_error), true)
			if type(on_failure) == "function" then on_failure(start_error) end
		end
	elseif type(NewSave) == "userdata" then
		local started, start_error = pcall(function()
			local task = NewSave:load({save_slots = local_progress_slot(self), save_system = LOCAL_SAVE_SYSTEM})
			table.insert(self._task_queue, SavefileTaskHandler:new(task, 2, function(save_data)
				on_loaded(save_data and save_data:information(), get_save_status(save_data))
			end, function(reason)
				self._local_restore_profile_directory = nil
				self._local_restore_busy = nil
				log_backup("local backup load task failed: " .. tostring(reason or "unknown error"), true)
				if type(on_failure) == "function" then on_failure(reason or "LOAD_FAILED") end
			end, "local_backup_restore"))
		end)
		if not started then
			self._local_restore_profile_directory = nil
			self._local_restore_busy = nil
			log_backup("could not start local backup load: " .. tostring(start_error), true)
			if type(on_failure) == "function" then on_failure(start_error) end
		end
	else
		self._local_restore_profile_directory = nil
		self._local_restore_busy = nil
		log_backup("no supported native save handler for local restore", true)
		if type(on_failure) == "function" then on_failure("NO_SUPPORTED_SAVE_HANDLER") end
	end
end

function SavefileManager:show_local_periodic_backup_menu(on_back, on_restore_success)
	local function show_menu_error(text)
		local back_button
		if type(on_back) == "function" then
			back_button = {
				text = managers.localization:text("menu_back"),
				cancel_button = true,
				callback_func = function()
					on_back()
				end
			}
		else
			back_button = {
				text = managers.localization:text("dialog_ok"),
				cancel_button = true
			}
		end

		managers.system_menu:show({
			title = managers.localization:text("sblt_cus_backup_title"),
			text = text,
			button_list = {back_button}
		})
	end

	local profile_directory, path_error = get_local_profile_directory()
	if not profile_directory then
		show_menu_error(managers.localization:text("sblt_cus_backup_path_error"))
		log_backup("backup menu could not locate local backup directory: " .. tostring(path_error), true)
		return
	end
	local root, directory_error = make_directories(profile_directory)
	if not root then
		show_menu_error(managers.localization:text("sblt_cus_backup_path_error"))
		log_backup("backup menu could not create local backup directory: " .. tostring(directory_error), true)
		return
	end

	local labels = {
		daily = managers.localization:text("sblt_cus_backup_daily"),
		weekly = managers.localization:text("sblt_cus_backup_weekly"),
		monthly = managers.localization:text("sblt_cus_backup_monthly")
	}
	local entries = get_restore_entries(root)
	local buttons = {}
	if #entries == 0 then
		table.insert(buttons, {text = managers.localization:text("sblt_cus_backup_empty"), no_close = true})
	else
		for _, entry in ipairs(entries) do
			local selected = entry
			table.insert(buttons, {
				text = string.format("%s - %s", labels[selected.kind], selected.key),
				callback_func = function()
					managers.system_menu:show({
						title = managers.localization:text("sblt_cus_backup_title"),
						text = managers.localization:text("sblt_cus_backup_restore_confirm"),
						focus_button = 1,
						button_list = {
							{text = managers.localization:text("dialog_yes"), callback_func = function()
								self:restore_local_periodic_backup(selected, on_restore_success)
							end},
							{text = managers.localization:text("dialog_no"), cancel_button = true, callback_func = function()
								self:show_local_periodic_backup_menu(on_back, on_restore_success)
							end}
						}
					})
				end
			})
		end
	end

	table.insert(buttons, {
		text = managers.localization:text("menu_back"),
		cancel_button = true,
		callback_func = type(on_back) == "function" and function()
			on_back()
		end or nil
	})
	managers.system_menu:show({
		title = managers.localization:text("sblt_cus_backup_title"),
		button_list = buttons
	})
end

local function register_backup_menu_callback()
	local callback_handler = rawget(_G, "MenuCallbackHandler")
	if type(callback_handler) ~= "table" then
		return false
	end
	callback_handler.sblt_cus_save_backups_call = function()
		if managers and managers.savefile and type(managers.savefile.show_save_manager) == "function" then
			managers.savefile:show_save_manager()
		end
	end
	return true
end

Hooks:Add("MenuManagerBuildCustomMenus", "SBLT_CUS.add_local_save_backup_menu", function()
	-- Backups are integrated into the unified Save Manager node.
	register_backup_menu_callback()
end)
