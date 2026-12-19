extends RefCounted
## Recovery & reliability unit tests for ContentStore (Phase 2C).
## Simulates unexpected shutdowns, interrupted commits, corrupt backups,
## corrupt staging data, atomic manifest writes, and stale staging cleanup.
## Contains zero copyrighted ROM data.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const ContentImportServiceScript := preload("res://src/core/import/content_import_service.gd")
const ImportFlowPanelScript := preload("res://src/ui/import_flow_panel.gd")

var _failures: Array[String] = []


func get_failure_count() -> int:
	return _failures.size()


func get_recent_failures(count: int) -> Array[String]:
	var start := maxi(0, _failures.size() - count)
	return _failures.slice(start)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _assert_eq(actual: Variant, expected: Variant, label: String) -> void:
	_assert(actual == expected, "%s: expected %s, got %s" % [label, str(expected), str(actual)])


func test_recover_missing_live_from_valid_backup(_tree: SceneTree) -> void:
	var root := "user://test_rec_missing_live"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)

	# Simulate crash right after renaming live/ -> live.prev_bak/ and before staging/ -> live/
	var bak := live + ContentStoreScript.BACKUP_SUFFIX
	_stage_valid_store(bak, "saved-content-v1")

	var store := ContentStoreScript.new(live, staging)
	_assert_eq(store.is_content_ready(), true, "Live store recovered from valid backup")
	_assert(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(bak)), "Backup moved back to live")
	_assert(not store.get_recovery_notice().is_empty(), "Recovery notice surfaced")
	_assert_eq(FileAccess.get_file_as_string(store.get_asset_path("data/sample.txt")), "saved-content-v1", "Recovered payload intact")

	ContentStoreScript.remove_tree_recursive(root)


func test_recover_removes_stale_backup_when_live_valid(_tree: SceneTree) -> void:
	var root := "user://test_rec_stale_bak"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)

	# Simulate crash after staging/ -> live/ succeeded but before .prev_bak cleanup
	_stage_valid_store(live, "new-live-v2")
	var bak := live + ContentStoreScript.BACKUP_SUFFIX
	_stage_valid_store(bak, "old-backup-v1")

	var store := ContentStoreScript.new(live, staging)
	_assert_eq(store.is_content_ready(), true, "Valid live store stays ready")
	_assert(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(bak)), "Stale backup cleaned up")
	_assert_eq(FileAccess.get_file_as_string(store.get_asset_path("data/sample.txt")), "new-live-v2", "New live payload preserved")

	ContentStoreScript.remove_tree_recursive(root)


func test_recover_replaces_corrupt_live_with_valid_backup(_tree: SceneTree) -> void:
	var root := "user://test_rec_corrupt_live"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)

	# Live exists but missing manifest.json (partial crash write); backup is valid.
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(live.path_join("data")))
	_write_bytes(live.path_join("data/sample.txt"), "HALF_WRITTEN".to_utf8_buffer())
	var bak := live + ContentStoreScript.BACKUP_SUFFIX
	_stage_valid_store(bak, "good-backup-v1")

	var store := ContentStoreScript.new(live, staging)
	_assert_eq(store.is_content_ready(), true, "Recovered good backup over corrupt live")
	_assert_eq(FileAccess.get_file_as_string(store.get_asset_path("data/sample.txt")), "good-backup-v1", "Good backup payload restored")
	_assert(not store.get_recovery_notice().is_empty(), "Recovery notice surfaced")

	ContentStoreScript.remove_tree_recursive(root)


func test_recover_fails_safe_when_live_and_backup_corrupt(_tree: SceneTree) -> void:
	var root := "user://test_rec_both_corrupt"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(live))
	_write_bytes(live.path_join("manifest.json"), "{broken".to_utf8_buffer())
	var bak := live + ContentStoreScript.BACKUP_SUFFIX
	_stage_valid_store(bak, "expected")
	_write_bytes(bak.path_join("data/sample.txt"), "TAMPERED".to_utf8_buffer())

	var store := ContentStoreScript.new(live, staging)
	_assert_eq(store.is_content_ready(), false, "Does not mark store ready when both corrupt")
	_assert_eq(store.get_status_code(), ContentStoreScript.STATUS_CORRUPT, "Reports corrupt status")
	_assert(not store.get_recovery_notice().is_empty(), "Reports damaged backup notice")

	ContentStoreScript.remove_tree_recursive(root)


func test_corrupt_staging_variants_preserve_live_and_cleanup(_tree: SceneTree) -> void:
	var root := "user://test_rec_staging"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)

	var store := ContentStoreScript.new(live, staging)
	var good_job := staging.path_join("job_good")
	_stage_valid_store(good_job, "live-original")
	_assert_eq(store.promote_staging(good_job, true)["ok"], true, "Initial live store installed")

	# 1. Missing staging directory (failed promote simulation)
	var missing_res := store.promote_staging(staging.path_join("does_not_exist"), true)
	_assert_eq(missing_res["ok"], false, "Missing staging rejected")
	_assert_eq(FileAccess.get_file_as_string(store.get_asset_path("data/sample.txt")), "live-original", "Live untouched on missing staging")

	# 2. Truncated manifest JSON in staging
	var bad_json_job := staging.path_join("job_bad_json")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(bad_json_job))
	_write_bytes(bad_json_job.path_join("manifest.json"), "{\"schema_version\": 1".to_utf8_buffer())
	_assert_eq(store.promote_staging(bad_json_job, true)["ok"], false, "Truncated staging manifest rejected")

	# 3. Manifest with unsafe traversal path in files map
	var trav_job := staging.path_join("job_trav")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(trav_job))
	_assert_eq(ContentStoreScript.write_manifest(trav_job, {
		"schema_version": ContentStoreScript.SCHEMA_VERSION,
		"files": {"../escape.txt": "0".repeat(64)},
	}), OK, "Write traversal fixture manifest")
	var trav_res := store.promote_staging(trav_job, true)
	_assert_eq(trav_res["ok"], false, "Traversal manifest rejected")
	_assert(not FileAccess.file_exists(trav_job.path_join("manifest.json.tmp")), "No leftover manifest.json.tmp")

	# 4. Cleanup removes all abandoned staging directories while keeping live intact
	var cleaned := store.cleanup_stale_staging()
	_assert_eq(cleaned, 2, "Cleaned 2 abandoned staging directories")
	_assert_eq(store.is_content_ready(), true, "Live store still ready after staging cleanup")
	_assert_eq(FileAccess.get_file_as_string(store.get_asset_path("data/sample.txt")), "live-original", "Live data intact")

	ContentStoreScript.remove_tree_recursive(root)


func test_manifest_atomic_write_and_type_validation(_tree: SceneTree) -> void:
	var dir := "user://test_rec_manifest"
	ContentStoreScript.remove_tree_recursive(dir)

	var err := ContentStoreScript.write_manifest(dir, {
		"schema_version": ContentStoreScript.SCHEMA_VERSION,
		"files": {"data/sample.txt": "a".repeat(64)},
	})
	_assert_eq(err, OK, "Atomic manifest write ok")
	_assert(FileAccess.file_exists(dir.path_join("manifest.json")), "manifest.json created")
	_assert(not FileAccess.file_exists(dir.path_join("manifest.json.tmp")), "No leftover .tmp")
	_assert(not FileAccess.file_exists(dir.path_join("manifest.json.bak")), "No leftover .bak")

	# String schema_version rejected as corrupt
	var f := FileAccess.open(dir.path_join("manifest.json"), FileAccess.WRITE)
	f.store_string("{\"schema_version\": \"one\", \"files\": {\"a\": \"b\"}}")
	f.close()
	var res := ContentStoreScript.verify_store_dir(dir, false)
	_assert_eq(res["status"], ContentStoreScript.STATUS_CORRUPT, "Reject non-numeric schema_version")

	ContentStoreScript.remove_tree_recursive(dir)


func test_async_verify_detects_ok_and_corrupt(_tree: SceneTree) -> void:
	var root := "user://test_rec_async_verify"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)
	_stage_valid_store(live, "verify-me")

	var store := ContentStoreScript.new(live, staging)
	var importer := ContentImportServiceScript.new(store)

	_assert_eq(importer.start_verify(true), true, "Async verify started")
	var snap_ok := importer.wait_for_completion()
	_assert_eq(snap_ok["state"], ContentImportServiceScript.State.SUCCEEDED, "Async verify succeeds on intact store")
	_assert_eq(store.is_content_ready(), true, "Store remains ready after async verify")

	_write_bytes(store.get_asset_path("data/sample.txt"), "CORRUPTED".to_utf8_buffer())
	_assert_eq(importer.start_verify(true), true, "Async verify restarted")
	var snap_bad := importer.wait_for_completion()
	_assert_eq(snap_bad["state"], ContentImportServiceScript.State.FAILED, "Async verify fails on tampered store")
	_assert_eq(store.get_status_code(), ContentStoreScript.STATUS_CORRUPT, "Store flagged corrupt")
	_assert(store.get_last_issues().size() >= 1, "Issue list populated")

	ContentStoreScript.remove_tree_recursive(root)


func test_import_flow_panel_desktop_fallback_and_notices(tree: SceneTree) -> void:
	var root := "user://test_rec_panel"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)
	var bak := live + ContentStoreScript.BACKUP_SUFFIX
	_stage_valid_store(bak, "recovered-for-ui")

	var store := ContentStoreScript.new(live, staging)
	var importer := ContentImportServiceScript.new(store)
	var panel := ImportFlowPanelScript.new(store, importer)
	tree.root.add_child(panel)

	var mode := panel.get_file_picker_mode()
	if OS.get_name() != "Android" and not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		_assert_eq(mode, "builtin", "Headless/portal-less Linux falls back to built-in FileDialog")
	_assert(not panel.get_primary_button().disabled, "Primary import button enabled when idle")
	_assert(panel._error_label.visible and not panel._error_label.text.is_empty(), "Recovery notice displayed in panel")

	# Verify built-in FileDialog configures *.nds filter cleanly without crashing.
	panel._open_builtin_file_dialog(PackedStringArray(["*.nds ; Nintendo DS ROM"]))
	_assert(panel._fallback_dialog != null, "Fallback FileDialog created")
	_assert_eq(panel._fallback_dialog.access, FileDialog.ACCESS_FILESYSTEM, "FileDialog uses filesystem access")
	_assert_eq(panel._fallback_dialog.file_mode, FileDialog.FILE_MODE_OPEN_FILE, "FileDialog opens single file")

	tree.root.remove_child(panel)
	panel.free()
	ContentStoreScript.remove_tree_recursive(root)


static func _stage_valid_store(store_dir: String, payload_text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(store_dir.path_join("data")))
	var data := payload_text.to_utf8_buffer()
	_write_bytes(store_dir.path_join("data/sample.txt"), data)
	ContentStoreScript.write_manifest(store_dir, {
		"schema_version": ContentStoreScript.SCHEMA_VERSION,
		"importer_version": ContentStoreScript.IMPORTER_VERSION,
		"rom_game_code": "TEST",
		"rom_version": 0,
		"rom_sha256": "b".repeat(64),
		"files": {"data/sample.txt": NdsCodecScript.sha256_bytes(data)},
	})


static func _write_bytes(path: String, data: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
