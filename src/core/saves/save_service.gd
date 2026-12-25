class_name SaveService
extends RefCounted
## Versioned scenario save/restore service aligned with D-13:
##   - 6 manual slots (1..6)
##   - 1 rolling autosave slot (0)
##   - Hidden previous-good backup (.bak) per slot for corruption recovery
## Atomic temp-write -> read-back verify -> rename. Never serializes Node trees.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const DEFAULT_SAVE_DIR := "user://saves"
const FORMAT_MARKER := "rephoenix_save"
const SCHEMA_VERSION := 1
const AUTOSAVE_SLOT := 0
const MAX_MANUAL_SLOT := 6

var _save_dir: String


func _init(save_dir: String = DEFAULT_SAVE_DIR) -> void:
	_save_dir = save_dir.trim_suffix("/")


func is_valid_slot(slot: int) -> bool:
	return slot >= AUTOSAVE_SLOT and slot <= MAX_MANUAL_SLOT


func get_slot_path(slot: int) -> String:
	if slot == AUTOSAVE_SLOT:
		return _save_dir.path_join("autosave.json")
	return _save_dir.path_join("slot_%02d.json" % slot)


func get_backup_path(slot: int) -> String:
	return get_slot_path(slot) + ".bak"


func has_slot(slot: int) -> bool:
	return is_valid_slot(slot) and (FileAccess.file_exists(get_slot_path(slot)) or FileAccess.file_exists(get_backup_path(slot)))


func save_slot(slot: int, payload: Dictionary, label: String = "", content_version: int = 1) -> Dictionary:
	if not is_valid_slot(slot):
		return {"ok": false, "error_code": "invalid_slot", "error_message": "Invalid save slot %d." % slot}

	var abs_dir := ProjectSettings.globalize_path(_save_dir)
	var mk_err := DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return {"ok": false, "error_code": "io_error", "error_message": "Could not create save directory (error %d)." % mk_err}

	var payload_json := JSON.stringify(payload)
	var envelope := {
		"format": FORMAT_MARKER,
		"schema_version": SCHEMA_VERSION,
		"content_version": content_version,
		"slot": slot,
		"label": label,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"payload_sha256": NdsCodecScript.sha256_bytes(payload_json.to_utf8_buffer()),
		"payload_json": payload_json,
	}

	var live_path := get_slot_path(slot)
	var tmp_path := live_path + ".tmp"
	var bak_path := get_backup_path(slot)
	var serialized := JSON.stringify(envelope, "\t")

	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error_code": "io_error", "error_message": "Could not open temp save file (error %d)." % FileAccess.get_open_error()}
	f.store_string(serialized)
	f.close()

	# Read-back verify the staged save before replacing live file.
	var v := _read_and_validate_envelope(tmp_path)
	if not bool(v.get("ok", false)):
		_remove_if_exists(tmp_path)
		return {"ok": false, "error_code": "verify_failed", "error_message": "Save verification failed before commit."}

	# Preserve previous valid live copy as hidden backup (.bak).
	var abs_live := ProjectSettings.globalize_path(live_path)
	var abs_tmp := ProjectSettings.globalize_path(tmp_path)
	var abs_bak := ProjectSettings.globalize_path(bak_path)
	if FileAccess.file_exists(live_path):
		var old_valid := bool(_read_and_validate_envelope(live_path).get("ok", false))
		if old_valid:
			if FileAccess.file_exists(bak_path):
				DirAccess.remove_absolute(abs_bak)
			var bak_err := DirAccess.rename_absolute(abs_live, abs_bak)
			if bak_err != OK:
				_remove_if_exists(tmp_path)
				return {"ok": false, "error_code": "io_error", "error_message": "Could not rotate save backup (error %d)." % bak_err}
		else:
			DirAccess.remove_absolute(abs_live)

	var move_err := DirAccess.rename_absolute(abs_tmp, abs_live)
	if move_err != OK:
		# Restore previous good backup immediately.
		if not FileAccess.file_exists(live_path) and FileAccess.file_exists(bak_path):
			DirAccess.rename_absolute(abs_bak, abs_live)
		_remove_if_exists(tmp_path)
		return {"ok": false, "error_code": "io_error", "error_message": "Could not commit save file (error %d)." % move_err}

	return {"ok": true, "slot": slot, "saved_at_unix": int(envelope["saved_at_unix"])}


func load_slot(slot: int, allow_backup_recovery: bool = true) -> Dictionary:
	if not is_valid_slot(slot):
		return {"ok": false, "error_code": "invalid_slot", "error_message": "Invalid save slot %d." % slot}

	var live_path := get_slot_path(slot)
	var bak_path := get_backup_path(slot)
	if not FileAccess.file_exists(live_path):
		if allow_backup_recovery and FileAccess.file_exists(bak_path):
			var b := _read_and_validate_envelope(bak_path)
			if bool(b.get("ok", false)):
				b["recovered_from_backup"] = true
				return b
		return {"ok": false, "error_code": "not_found", "error_message": "Save slot is empty."}

	var res := _read_and_validate_envelope(live_path)
	if bool(res.get("ok", false)):
		res["recovered_from_backup"] = false
		return res

	# Preserve future-schema saves untouched instead of falling back or overwriting.
	if str(res.get("error_code", "")) == "future_schema":
		return res

	if allow_backup_recovery and FileAccess.file_exists(bak_path):
		var b := _read_and_validate_envelope(bak_path)
		if bool(b.get("ok", false)):
			# Keep corrupt file for diagnostics before reporting recovery.
			var corrupt_path := live_path + ".corrupt"
			if FileAccess.file_exists(corrupt_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(corrupt_path))
			DirAccess.rename_absolute(ProjectSettings.globalize_path(live_path), ProjectSettings.globalize_path(corrupt_path))
			b["recovered_from_backup"] = true
			b["corrupt_preserved_at"] = corrupt_path
			return b

	return res


func list_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot in range(AUTOSAVE_SLOT, MAX_MANUAL_SLOT + 1):
		var info := {"slot": slot, "is_autosave": slot == AUTOSAVE_SLOT, "exists": false, "corrupt": false, "label": "", "saved_at_unix": 0}
		if has_slot(slot):
			var res := load_slot(slot, false)
			info["exists"] = true
			if bool(res.get("ok", false)):
				var env: Dictionary = res["envelope"]
				info["label"] = str(env.get("label", ""))
				info["saved_at_unix"] = int(env.get("saved_at_unix", 0))
			else:
				info["corrupt"] = true
		out.append(info)
	return out


func delete_slot(slot: int) -> bool:
	if not is_valid_slot(slot):
		return false
	_remove_if_exists(get_slot_path(slot))
	_remove_if_exists(get_backup_path(slot))
	_remove_if_exists(get_slot_path(slot) + ".tmp")
	return true


func _read_and_validate_envelope(path: String) -> Dictionary:
	var raw := FileAccess.get_file_as_string(path)
	var j := JSON.new()
	if j.parse(raw) != OK or typeof(j.data) != TYPE_DICTIONARY:
		return {"ok": false, "error_code": "corrupt", "error_message": "Save file is corrupted or unreadable."}
	var env: Dictionary = j.data
	if str(env.get("format", "")) != FORMAT_MARKER:
		return {"ok": false, "error_code": "corrupt", "error_message": "Invalid save file format marker."}
	var sv_raw: Variant = env.get("schema_version", null)
	if typeof(sv_raw) != TYPE_INT and typeof(sv_raw) != TYPE_FLOAT:
		return {"ok": false, "error_code": "corrupt", "error_message": "Save file is missing schema_version."}
	var sv := int(sv_raw)
	if sv <= 0:
		return {"ok": false, "error_code": "corrupt", "error_message": "Save file has invalid schema_version."}
	if sv > SCHEMA_VERSION:
		return {"ok": false, "error_code": "future_schema", "error_message": "Save uses newer schema v%d (app supports v%d)." % [sv, SCHEMA_VERSION]}
	var payload_raw: Variant = env.get("payload_json", null)
	if typeof(payload_raw) != TYPE_STRING:
		return {"ok": false, "error_code": "corrupt", "error_message": "Save payload is missing or invalid."}
	var payload_str: String = str(payload_raw)
	var expected_sha := str(env.get("payload_sha256", "")).to_lower()
	var actual_sha := NdsCodecScript.sha256_bytes(payload_str.to_utf8_buffer())
	if expected_sha.length() != 64 or actual_sha != expected_sha:
		return {"ok": false, "error_code": "corrupt", "error_message": "Save integrity checksum mismatch."}
	var pj := JSON.new()
	if pj.parse(payload_str) != OK or typeof(pj.data) != TYPE_DICTIONARY:
		return {"ok": false, "error_code": "corrupt", "error_message": "Save payload JSON is corrupted."}
	return {"ok": true, "envelope": env, "payload": pj.data}


func _remove_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
