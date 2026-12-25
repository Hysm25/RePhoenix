class_name ContentImportService
extends RefCounted
## Orchestrates mandatory in-app .nds ROM import, staging, integrity verification,
## atomic promotion, cooperative cancellation, and repair/re-import (Phase 2B).
## Runs extraction off the main thread so UI remains responsive; poll get_snapshot()
## from the main thread to update progress and detect completion.

const RomValidatorScript := preload("res://src/core/import/rom_validator.gd")
const BgExtractorScript := preload("res://src/core/import/bg_extractor.gd")
const CharExtractorScript := preload("res://src/core/import/char_extractor.gd")
const NametagExtractorScript := preload("res://src/core/import/nametag_extractor.gd")
const ScriptExtractorScript := preload("res://src/core/import/script_extractor.gd")
const SdatExtractorScript := preload("res://src/core/import/sdat_extractor.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")

enum State {
	IDLE,
	VALIDATING,
	EXTRACTING,
	VERIFYING,
	COMMITTING,
	SUCCEEDED,
	FAILED,
	CANCELLED,
}

var _store: ContentStoreScript
var _mutex := Mutex.new()
var _thread: Thread
var _state: int = State.IDLE
var _stage_label: String = ""
var _progress: float = 0.0
var _error_code: String = ""
var _error_message: String = ""
var _cancel_requested: bool = false
var _summary: Dictionary = {}


func _init(store: ContentStoreScript) -> void:
	_store = store


func is_running() -> bool:
	_mutex.lock()
	var running := _state in [State.VALIDATING, State.EXTRACTING, State.VERIFYING, State.COMMITTING]
	_mutex.unlock()
	return running


func get_snapshot() -> Dictionary:
	_mutex.lock()
	var snap := {
		"state": _state,
		"stage_label": _stage_label,
		"progress": _progress,
		"error_code": _error_code,
		"error_message": _error_message,
		"summary": _summary.duplicate(true),
	}
	_mutex.unlock()
	return snap


func request_cancel() -> void:
	_mutex.lock()
	_cancel_requested = true
	_mutex.unlock()


func wait_for_completion() -> Dictionary:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
		_thread = null
	return get_snapshot()


func cancel_and_wait() -> Dictionary:
	if is_running():
		request_cancel()
	return wait_for_completion()


func start_verify(run_async: bool = true) -> bool:
	if is_running():
		return false
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
		_thread = null

	_mutex.lock()
	_state = State.VERIFYING
	_stage_label = "Verifying imported content checksums..."
	_progress = 0.25
	_error_code = ""
	_error_message = ""
	_cancel_requested = false
	_summary = {}
	_mutex.unlock()

	if run_async:
		_thread = Thread.new()
		var err := _thread.start(_run_verify_job)
		if err != OK:
			_finish_error("io_error", "Could not start verification thread (error %d)." % err)
			return false
		return true

	_run_verify_job()
	return true


func start_import(
	rom_path: String,
	delete_temp_source_after: bool = false,
	run_async: bool = true,
	options: Dictionary = {}
) -> bool:
	if is_running():
		return false
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
		_thread = null

	_mutex.lock()
	_state = State.VALIDATING
	_stage_label = "Validating ROM..."
	_progress = 0.02
	_error_code = ""
	_error_message = ""
	_cancel_requested = false
	_summary = {}
	_mutex.unlock()

	var job := {
		"rom_path": rom_path,
		"delete_temp_source": delete_temp_source_after,
		"verify_sha256": bool(options.get("verify_sha256", true)),
		"allowed_profile": options.get("allowed_profile", {}),
		"skip_bg": bool(options.get("skip_bg", false)),
		"skip_chars": bool(options.get("skip_chars", false)),
		"skip_nametags": bool(options.get("skip_nametags", false)),
		"skip_scripts": bool(options.get("skip_scripts", false)),
		"skip_audio": bool(options.get("skip_audio", false)),
		"bg_scan_start": int(options.get("bg_scan_start", BgExtractorScript.DEFAULT_SCAN_START)),
		"bg_scan_end": int(options.get("bg_scan_end", BgExtractorScript.DEFAULT_SCAN_END)),
		"char_table_offset": int(options.get("char_table_offset", CharExtractorScript.DEFAULT_CHAR_TABLE_OFFSET)),
		"nametag_pal_offset": int(options.get("nametag_pal_offset", NametagExtractorScript.DEFAULT_PAL_OFFSET)),
		"nametag_en_origin": int(options.get("nametag_en_origin", NametagExtractorScript.DEFAULT_EN_ORIGIN)),
		"nametag_fr_origin": int(options.get("nametag_fr_origin", NametagExtractorScript.DEFAULT_FR_ORIGIN)),
		"nametag_count": int(options.get("nametag_count", NametagExtractorScript.DEFAULT_TAG_COUNT)),
	}

	if run_async:
		_thread = Thread.new()
		var err := _thread.start(_run_import_job.bind(job))
		if err != OK:
			_finish_error("io_error", "Could not start import worker thread (error %d)." % err)
			return false
		return true

	_run_import_job(job)
	return true


func poll_thread_cleanup() -> void:
	if _thread != null and _thread.is_started() and not _thread.is_alive():
		_thread.wait_to_finish()
		_thread = null


func _is_cancelled() -> bool:
	_mutex.lock()
	var c := _cancel_requested
	_mutex.unlock()
	return c


func _update(state: int, label: String, progress: float) -> void:
	_mutex.lock()
	_state = state
	_stage_label = label
	_progress = clampf(progress, 0.0, 1.0)
	_mutex.unlock()


func _finish_error(code: String, message: String) -> void:
	_mutex.lock()
	_state = State.FAILED
	_stage_label = "Import failed"
	_error_code = code
	_error_message = message
	_mutex.unlock()


func _finish_cancelled() -> void:
	_mutex.lock()
	_state = State.CANCELLED
	_stage_label = "Import cancelled"
	_error_code = "cancelled"
	_error_message = "Import was cancelled. Any existing valid content was left untouched."
	_mutex.unlock()


func _finish_success(summary: Dictionary) -> void:
	_mutex.lock()
	_state = State.SUCCEEDED
	_stage_label = "Import complete"
	_progress = 1.0
	_error_code = ""
	_error_message = ""
	_summary = summary.duplicate(true)
	_mutex.unlock()


func _run_verify_job() -> void:
	_update(State.VERIFYING, "Verifying imported content checksums...", 0.5)
	var report := _store.verify_integrity(true)
	if bool(report.get("ok", false)):
		_finish_success({
			"verified": true,
			"status": str(report.get("status", "")),
			"message": str(report.get("message", "")),
		})
	else:
		_finish_error(str(report.get("status", "corrupt")), str(report.get("message", "Integrity verification failed.")))


func _run_import_job(job: Dictionary) -> void:
	var rom_path: String = str(job["rom_path"])
	var delete_temp: bool = bool(job["delete_temp_source"])
	var staging_dir := _store.get_staging_root().path_join("job_%d_%d" % [Time.get_ticks_msec(), randi()])
	var abs_staging := ProjectSettings.globalize_path(staging_dir)

	var mk_err := DirAccess.make_dir_recursive_absolute(abs_staging)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		_cleanup_temp_source(rom_path, delete_temp)
		_finish_error("io_error", "Could not create staging directory (error %d)." % mk_err)
		return

	# 1. Validate ROM (read-only)
	_update(State.VALIDATING, "Validating ROM header, checksums, and revision...", 0.05)
	var val := RomValidatorScript.validate_rom(
		rom_path,
		bool(job["verify_sha256"]),
		job["allowed_profile"] if typeof(job["allowed_profile"]) == TYPE_DICTIONARY else {}
	)
	if _is_cancelled():
		ContentStoreScript.remove_tree_recursive(staging_dir)
		_cleanup_temp_source(rom_path, delete_temp)
		_finish_cancelled()
		return
	if not bool(val.get("ok", false)):
		ContentStoreScript.remove_tree_recursive(staging_dir)
		_cleanup_temp_source(rom_path, delete_temp)
		_finish_error(str(val.get("error_code", "corrupt_file")), str(val.get("error_message", "Invalid ROM.")))
		return

	var fat: Array = val["fat_entries"]
	var files_map: Dictionary = {}
	var stats: Dictionary = {}
	var cancel_cb := Callable(self, "_is_cancelled")

	# 2. Extract file_00.bin (Backgrounds + Character Atlases)
	if (not bool(job["skip_bg"]) or not bool(job["skip_chars"])) and fat.size() > 0:
		_update(State.EXTRACTING, "Reading graphics archive (file_00.bin)...", 0.10)
		var file0 := RomValidatorScript.read_fat_file(rom_path, fat[0])
		if file0.is_empty():
			ContentStoreScript.remove_tree_recursive(staging_dir)
			_cleanup_temp_source(rom_path, delete_temp)
			_finish_error("io_error", "Failed to read file_00.bin from ROM.")
			return

		if not bool(job["skip_bg"]):
			var arm9 := RomValidatorScript.read_arm9_bytes(rom_path)
			var bg_prog := func(done: int, total: int) -> void:
				_update(State.EXTRACTING, "Extracting backgrounds (%d/%d)..." % [done, total], 0.12 + 0.30 * (float(done) / maxf(1.0, float(total))))
			var bg_res := BgExtractorScript.extract_all(file0, staging_dir, files_map, int(job["bg_scan_start"]), int(job["bg_scan_end"]), cancel_cb, bg_prog, arm9)
			if bool(bg_res.get("cancelled", false)):
				ContentStoreScript.remove_tree_recursive(staging_dir)
				_cleanup_temp_source(rom_path, delete_temp)
				_finish_cancelled()
				return
			if not bool(bg_res.get("ok", false)):
				ContentStoreScript.remove_tree_recursive(staging_dir)
				_cleanup_temp_source(rom_path, delete_temp)
				_finish_error("extraction_error", str(bg_res.get("error", "Background extraction failed.")))
				return
			stats["backgrounds"] = int(bg_res.get("count", 0))

		if not bool(job["skip_chars"]):
			var ch_prog := func(done: int, total: int) -> void:
				_update(State.EXTRACTING, "Extracting character atlases (%d/%d)..." % [done, total], 0.42 + 0.36 * (float(done) / maxf(1.0, float(total))))
			var ch_res := CharExtractorScript.extract_all(file0, staging_dir, files_map, int(job["char_table_offset"]), cancel_cb, ch_prog)
			if bool(ch_res.get("cancelled", false)):
				ContentStoreScript.remove_tree_recursive(staging_dir)
				_cleanup_temp_source(rom_path, delete_temp)
				_finish_cancelled()
				return
			if not bool(ch_res.get("ok", false)):
				ContentStoreScript.remove_tree_recursive(staging_dir)
				_cleanup_temp_source(rom_path, delete_temp)
				_finish_error("extraction_error", str(ch_res.get("error", "Character extraction failed.")))
				return
			stats["character_pairs"] = int(ch_res.get("pairs", 0))
			stats["animation_tables"] = int(ch_res.get("tables", 0))
			stats["animation_frames"] = int(ch_res.get("frames", 0))

		if not bool(job["skip_nametags"]):
			_update(State.EXTRACTING, "Extracting localized speaker nametags...", 0.78)
			var nt_res := NametagExtractorScript.extract_all(
				file0,
				staging_dir,
				files_map,
				int(job["nametag_pal_offset"]),
				int(job["nametag_en_origin"]),
				int(job["nametag_fr_origin"]),
				int(job["nametag_count"])
			)
			if not bool(nt_res.get("ok", false)):
				ContentStoreScript.remove_tree_recursive(staging_dir)
				_cleanup_temp_source(rom_path, delete_temp)
				_finish_error("extraction_error", str(nt_res.get("error", "Nametag extraction failed.")))
				return
			stats["nametags"] = int(nt_res.get("count", 0))

		file0 = PackedByteArray()

	# 3. Extract file_01.bin (Scripts)
	if not bool(job["skip_scripts"]) and fat.size() > 1:
		_update(State.EXTRACTING, "Extracting scripts (file_01.bin)...", 0.80)
		var file1 := RomValidatorScript.read_fat_file(rom_path, fat[1])
		if file1.is_empty():
			ContentStoreScript.remove_tree_recursive(staging_dir)
			_cleanup_temp_source(rom_path, delete_temp)
			_finish_error("io_error", "Failed to read file_01.bin from ROM.")
			return
		var sc_res := ScriptExtractorScript.extract_all(file1, staging_dir, files_map, cancel_cb)
		if bool(sc_res.get("cancelled", false)):
			ContentStoreScript.remove_tree_recursive(staging_dir)
			_cleanup_temp_source(rom_path, delete_temp)
			_finish_cancelled()
			return
		if not bool(sc_res.get("ok", false)):
			ContentStoreScript.remove_tree_recursive(staging_dir)
			_cleanup_temp_source(rom_path, delete_temp)
			_finish_error("extraction_error", str(sc_res.get("error", "Script extraction failed.")))
			return
		stats["scripts"] = int(sc_res.get("count", 0))
		stats["script_pairs"] = int(sc_res.get("pairs", 0))

	# 4. Extract file_02.bin (SDAT Audio)
	if not bool(job["skip_audio"]) and fat.size() > 2:
		_update(State.EXTRACTING, "Validating and storing audio archive (SDAT)...", 0.88)
		var file2 := RomValidatorScript.read_fat_file(rom_path, fat[2])
		if file2.is_empty():
			ContentStoreScript.remove_tree_recursive(staging_dir)
			_cleanup_temp_source(rom_path, delete_temp)
			_finish_error("io_error", "Failed to read file_02.bin from ROM.")
			return
		var sdat_res := SdatExtractorScript.extract(file2, staging_dir, files_map)
		if not bool(sdat_res.get("ok", false)):
			ContentStoreScript.remove_tree_recursive(staging_dir)
			_cleanup_temp_source(rom_path, delete_temp)
			_finish_error("extraction_error", str(sdat_res.get("error", "Audio extraction failed.")))
			return
		stats["sequences"] = int(sdat_res.get("sequences", 0))
		stats["banks"] = int(sdat_res.get("banks", 0))
		stats["wave_archives"] = int(sdat_res.get("wave_archives", 0))

	if _is_cancelled():
		ContentStoreScript.remove_tree_recursive(staging_dir)
		_cleanup_temp_source(rom_path, delete_temp)
		_finish_cancelled()
		return

	# 5. Write manifest, verify staged store, promote atomically
	_update(State.VERIFYING, "Verifying extracted content integrity...", 0.93)
	var manifest := {
		"schema_version": ContentStoreScript.SCHEMA_VERSION,
		"importer_version": ContentStoreScript.IMPORTER_VERSION,
		"imported_at_unix": int(Time.get_unix_time_from_system()),
		"rom_title": str(val.get("title", "")),
		"rom_game_code": str(val.get("game_code", "")),
		"rom_version": int(val.get("version", -1)),
		"rom_size": int(val.get("size", 0)),
		"rom_sha256": str(val.get("sha256", "")),
		"stats": stats,
		"files": files_map,
	}
	var m_err := ContentStoreScript.write_manifest(staging_dir, manifest)
	if m_err != OK:
		ContentStoreScript.remove_tree_recursive(staging_dir)
		_cleanup_temp_source(rom_path, delete_temp)
		_finish_error("io_error", "Failed to write manifest.json (error %d)." % m_err)
		return

	_update(State.COMMITTING, "Activating imported content store...", 0.97)
	var promote := _store.promote_staging(staging_dir, true)
	if not bool(promote.get("ok", false)):
		ContentStoreScript.remove_tree_recursive(staging_dir)
		_cleanup_temp_source(rom_path, delete_temp)
		_finish_error("validation_failure", str(promote.get("message", "Staged content verification failed.")))
		return

	_cleanup_temp_source(rom_path, delete_temp)
	_finish_success({
		"rom_game_code": manifest["rom_game_code"],
		"rom_version": manifest["rom_version"],
		"file_count": files_map.size(),
		"stats": stats,
	})


func _cleanup_temp_source(rom_path: String, should_delete: bool) -> void:
	if not should_delete or rom_path.is_empty():
		return
	if FileAccess.file_exists(rom_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(rom_path))
