class_name ContentGateStub
extends RefCounted
## Phase 2A placeholder for the mandatory in-app content-readiness gate (D-08).
## Phase 2B replaces this with ContentStore validation and the real ROM importer.

const STATUS_NOT_IMPORTED := "not_imported"


func is_content_ready() -> bool:
	return false


func get_status_code() -> String:
	return STATUS_NOT_IMPORTED


func get_status_message() -> String:
	return "No imported game content yet. In-app ROM import will be implemented in Phase 2B."
