class_name ContentStore
extends RefCounted
## Manages RePhoenix's local imported content store under user:// (Phase 2B).
## Implements the startup content-readiness gate (D-08), manifest validation,
## path-traversal defense, quick/deep integrity checks, and atomic staging promotion.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const DEFAULT_ROOT_DIR := "user://imported/agyp_v0"
const DEFAULT_STAGING_ROOT := "user://staging"
const MANIFEST_NAME := "manifest.json"
const SCHEMA_VERSION := 1
const IMPORTER_VERSION := "2b.1"

const STATUS_READY := "ready"
const STATUS_NOT_IMPORTED := "not_imported"
const STATUS_CORRUPT := "corrupt"
const STATUS_INCOMPATIBLE := "incompatible"

var _root_dir: String
var _staging_root: String
var _manifest: Dictionary = {}
var _status_code: String = STATUS_NOT_IMPORTED
var _status_message: String = "No imported game content found. Select a supported .nds ROM to import."
var _last_issues: PackedStringArray = PackedStringArray()


func _init(root_dir: String = DEFAULT_ROOT_DIR, staging_root: String = DEFAULT_STAGING_ROOT) -> void:
	_root_dir = root_dir.trim_suffix("/")
	_staging_root = staging_root.trim_suffix("/")
	refresh_status()


func get_root_dir() -> String:
	return _root_dir


func get_staging_root() -> String:
	return _staging_root


func get_manifest_path() -> String:
	return _root_dir.path_join(MANIFEST_NAME)


func get_manifest() -> Dictionary:
	return _manifest.duplicate(true)


func is_content_ready() -> bool:
	return _status_code == STATUS_READY


func get_status_code() -> String:
	return _status_code


func get_status_message() -> String:
	return _status_message


func get_last_issues() -> PackedStringArray:
	return _last_issues.duplicate()


func refresh_status() -> bool:
	var report := verify_store_dir(_root_dir, false)
	_apply_report(report)
	return is_content_ready()


func verify_integrity(deep_hash_check: bool = true) -> Dictionary:
	var report := verify_store_dir(_root_dir, deep_hash_check)
	_apply_report(report)
	return report


func get_asset_path(rel_path: String) -> String:
	if not is_safe_relative_path(rel_path):
		return ""
	return _root_dir.path_join(rel_path)


func cleanup_stale_staging() -> int:
	var abs_root := ProjectSettings.globalize_path(_staging_root)
	if not DirAccess.dir_exists_absolute(abs_root):
		return 0
	var removed := 0
	var dir := DirAccess.open(_staging_root)
	if dir == null:
		return 0
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var target := _staging_root.path_join(entry)
			if remove_tree_recursive(target):
				removed += 1
		entry = dir.get_next()
	dir.list_dir_end()
	return removed


func promote_staging(staging_dir: String, deep_verify_before_commit: bool = true) -> Dictionary:
	var check := verify_store_dir(staging_dir, deep_verify_before_commit)
	if not bool(check.get("ok", false)):
		return check

	var parent_dir := _root_dir.get_base_dir()
	var abs_parent := ProjectSettings.globalize_path(parent_dir)
	var mk_err := DirAccess.make_dir_recursive_absolute(abs_parent)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return {"ok": false, "status": STATUS_CORRUPT, "message": "Could not create content parent directory (error %d)." % mk_err, "issues": PackedStringArray()}

	var abs_live := ProjectSettings.globalize_path(_root_dir)
	var abs_stage := ProjectSettings.globalize_path(staging_dir)
	var backup_dir := _root_dir + ".prev_bak"
	var abs_backup := ProjectSettings.globalize_path(backup_dir)

	if DirAccess.dir_exists_absolute(abs_backup):
		remove_tree_recursive(backup_dir)

	var had_live := DirAccess.dir_exists_absolute(abs_live)
	if had_live:
		var bak_err := DirAccess.rename_absolute(abs_live, abs_backup)
		if bak_err != OK:
			return {"ok": false, "status": STATUS_CORRUPT, "message": "Could not back up existing content store (error %d)." % bak_err, "issues": PackedStringArray()}

	var move_err := DirAccess.rename_absolute(abs_stage, abs_live)
	if move_err != OK:
		# Roll back previous live install immediately.
		if had_live and DirAccess.dir_exists_absolute(abs_backup):
			DirAccess.rename_absolute(abs_backup, abs_live)
		return {"ok": false, "status": STATUS_CORRUPT, "message": "Could not promote staged content into live store (error %d)." % move_err, "issues": PackedStringArray()}

	if had_live and DirAccess.dir_exists_absolute(abs_backup):
		remove_tree_recursive(backup_dir)

	refresh_status()
	return {"ok": is_content_ready(), "status": _status_code, "message": _status_message, "issues": _last_issues.duplicate()}


static func is_safe_relative_path(rel_path: String) -> bool:
	if rel_path.is_empty():
		return false
	if rel_path.begins_with("/") or rel_path.begins_with("\\") or rel_path.contains(":"):
		return false
	if rel_path.contains("\\"):
		return false
	for seg: String in rel_path.split("/"):
		if seg.is_empty() or seg == "." or seg == "..":
			return false
	return true


static func verify_store_dir(store_dir: String, deep_hash_check: bool) -> Dictionary:
	var issues: PackedStringArray = PackedStringArray()
	var manifest_path := store_dir.path_join(MANIFEST_NAME)
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(store_dir)):
		return {
			"ok": false,
			"status": STATUS_NOT_IMPORTED,
			"message": "No imported game content found. Select a supported .nds ROM to import.",
			"manifest": {},
			"issues": issues,
		}
	if not FileAccess.file_exists(manifest_path):
		issues.append("Missing manifest.json")
		return {
			"ok": false,
			"status": STATUS_CORRUPT,
			"message": "Imported content is missing manifest.json. Re-import or repair from your ROM.",
			"manifest": {},
			"issues": issues,
		}

	var raw_text := FileAccess.get_file_as_string(manifest_path)
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		issues.append("Invalid JSON in manifest.json")
		return {
			"ok": false,
			"status": STATUS_CORRUPT,
			"message": "manifest.json is corrupted. Re-import or repair from your ROM.",
			"manifest": {},
			"issues": issues,
		}

	var manifest: Dictionary = parsed
	var schema_ver := int(manifest.get("schema_version", 0))
	if schema_ver <= 0:
		issues.append("Missing schema_version in manifest.json")
		return {
			"ok": false,
			"status": STATUS_CORRUPT,
			"message": "manifest.json is missing a valid schema version.",
			"manifest": manifest,
			"issues": issues,
		}
	if schema_ver != SCHEMA_VERSION:
		issues.append("Unsupported schema_version %d (expected %d)" % [schema_ver, SCHEMA_VERSION])
		return {
			"ok": false,
			"status": STATUS_INCOMPATIBLE,
			"message": "Imported content uses schema v%d (app expects v%d). Please re-import." % [schema_ver, SCHEMA_VERSION],
			"manifest": manifest,
			"issues": issues,
		}

	var files_val: Variant = manifest.get("files", null)
	if typeof(files_val) != TYPE_DICTIONARY or (files_val as Dictionary).is_empty():
		issues.append("Manifest files map is missing or empty")
		return {
			"ok": false,
			"status": STATUS_CORRUPT,
			"message": "manifest.json contains no file records. Please re-import.",
			"manifest": manifest,
			"issues": issues,
		}

	var files_map: Dictionary = files_val
	for rel_key: Variant in files_map.keys():
		var rel_path := str(rel_key)
		if not is_safe_relative_path(rel_path):
			issues.append("Unsafe path in manifest: %s" % rel_path)
			continue
		var full_path := store_dir.path_join(rel_path)
		if not FileAccess.file_exists(full_path):
			issues.append("Missing file: %s" % rel_path)
			continue
		if deep_hash_check:
			var expected_hash := str(files_map[rel_key]).to_lower()
			var actual_hash := NdsCodecScript.sha256_file(full_path)
			if expected_hash.length() != 64 or actual_hash != expected_hash:
				issues.append("Checksum mismatch: %s" % rel_path)

	if not issues.is_empty():
		return {
			"ok": false,
			"status": STATUS_CORRUPT,
			"message": "Imported content failed integrity verification (%d issue(s)). Repair or re-import required." % issues.size(),
			"manifest": manifest,
			"issues": issues,
		}

	return {
		"ok": true,
		"status": STATUS_READY,
		"message": "Imported content ready (%s v%d, %d files)." % [
			str(manifest.get("rom_game_code", "UNKNOWN")),
			int(manifest.get("rom_version", -1)),
			files_map.size(),
		],
		"manifest": manifest,
		"issues": issues,
	}


static func write_manifest(store_dir: String, manifest: Dictionary) -> Error:
	var manifest_path := store_dir.path_join(MANIFEST_NAME)
	var f := FileAccess.open(manifest_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(manifest, "\t"))
	f.close()
	return OK


static func remove_tree_recursive(path: String) -> bool:
	var abs_path := ProjectSettings.globalize_path(path)
	if not DirAccess.dir_exists_absolute(abs_path):
		if FileAccess.file_exists(path):
			return DirAccess.remove_absolute(abs_path) == OK
		return true
	var dir := DirAccess.open(path)
	if dir == null:
		return false
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child := path.path_join(entry)
			if dir.current_is_dir():
				remove_tree_recursive(child)
			else:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(child))
		entry = dir.get_next()
	dir.list_dir_end()
	return DirAccess.remove_absolute(abs_path) == OK


func _apply_report(report: Dictionary) -> void:
	_status_code = str(report.get("status", STATUS_CORRUPT))
	_status_message = str(report.get("message", ""))
	var m: Variant = report.get("manifest", {})
	_manifest = (m as Dictionary).duplicate(true) if typeof(m) == TYPE_DICTIONARY else {}
	var iss: Variant = report.get("issues", PackedStringArray())
	_last_issues = (iss as PackedStringArray).duplicate() if typeof(iss) == TYPE_PACKED_STRING_ARRAY else PackedStringArray()
