extends RefCounted
## Synthetic unit tests for SaveService (D-13: 6 manual + autosave + hidden backup).

const SaveServiceScript := preload("res://src/core/saves/save_service.gd")
const CaseStateScript := preload("res://src/runtime/case_state.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")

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


func test_save_load_backup_rotation_and_recovery(_tree: SceneTree) -> void:
	var dir := "user://test_saves_3"
	ContentStoreScript.remove_tree_recursive(dir)
	var saves := SaveServiceScript.new(dir)

	_assert_eq(saves.is_valid_slot(-1), false, "Reject negative slot")
	_assert_eq(saves.is_valid_slot(0), true, "Autosave slot valid")
	_assert_eq(saves.is_valid_slot(6), true, "Manual slot 6 valid")
	_assert_eq(saves.is_valid_slot(7), false, "Reject slot 7")
	_assert_eq(saves.list_slots().size(), 7, "Lists autosave + 6 manual slots")

	var st1 := CaseStateScript.new()
	st1.section_id = 1
	st1.pc = 12
	st1.bg_id = 2
	st1.active_text = "First line"
	st1.revealed_chars = 5
	st1.add_evidence(3)

	var sr1 := saves.save_slot(1, st1.to_dict(), "Opening v1")
	_assert_eq(sr1["ok"], true, "Save slot 1 v1")
	_assert(not FileAccess.file_exists(saves.get_slot_path(1) + ".tmp"), "No leftover .tmp")

	# Overwrite slot 1 -> rotates v1 into hidden .bak
	var st2 := CaseStateScript.new()
	st2.section_id = 1
	st2.pc = 42
	st2.bg_id = 33
	st2.active_text = "Second line"
	_assert_eq(saves.save_slot(1, st2.to_dict(), "Opening v2")["ok"], true, "Save slot 1 v2")
	_assert(FileAccess.file_exists(saves.get_backup_path(1)), "Hidden backup created on overwrite")

	var loaded := saves.load_slot(1)
	_assert_eq(loaded["ok"], true, "Load slot 1 ok")
	_assert_eq(loaded["recovered_from_backup"], false, "Loaded from live file")
	var restored := CaseStateScript.new()
	_assert_eq(restored.from_dict(loaded["payload"]), true, "Restore CaseState v2")
	_assert_eq(restored.pc, 42, "Restored pc matches v2")

	# Corrupt live save -> automatically recovers previous good backup (v1) and preserves corrupt file
	var f := FileAccess.open(saves.get_slot_path(1), FileAccess.WRITE)
	f.store_string("{{{corrupt")
	f.close()

	var rec := saves.load_slot(1, true)
	_assert_eq(rec["ok"], true, "Recovered from backup after corruption")
	_assert_eq(rec["recovered_from_backup"], true, "Flagged recovered_from_backup")
	_assert(FileAccess.file_exists(saves.get_slot_path(1) + ".corrupt"), "Corrupt file preserved")
	var rec_state := CaseStateScript.new()
	rec_state.from_dict(rec["payload"])
	_assert_eq(rec_state.pc, 12, "Recovered v1 pc intact")
	_assert_eq(rec_state.evidence_ids, [3], "Recovered v1 evidence intact")

	# Future schema refused untouched
	var f2 := FileAccess.open(saves.get_slot_path(2), FileAccess.WRITE)
	f2.store_string(JSON.stringify({
		"format": SaveServiceScript.FORMAT_MARKER,
		"schema_version": SaveServiceScript.SCHEMA_VERSION + 3,
		"payload_sha256": "0".repeat(64),
		"payload": {},
	}))
	f2.close()
	_assert_eq(saves.load_slot(2)["error_code"], "future_schema", "Refuses newer future save schema")

	# Autosave slot works cleanly
	_assert_eq(saves.save_slot(SaveServiceScript.AUTOSAVE_SLOT, st2.to_dict(), "Auto")["ok"], true, "Save autosave slot")
	_assert_eq(saves.has_slot(SaveServiceScript.AUTOSAVE_SLOT), true, "Autosave exists")

	ContentStoreScript.remove_tree_recursive(dir)
