class_name ImportFlowPanel
extends CenterContainer
## Clean, touch- and keyboard/gamepad-friendly ROM import & repair UI (Phase 2B).
## Keeps gameplay locked behind ContentStore readiness (D-08) and handles desktop
## and Android file selection through DisplayServer.file_dialog_show.

const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const ContentImportServiceScript := preload("res://src/core/import/content_import_service.gd")

signal settings_requested
signal quit_requested
signal content_status_changed(ready: bool)

var _store: ContentStoreScript
var _importer: ContentImportServiceScript

var _status_label: Label
var _stage_label: Label
var _error_label: Label
var _progress_bar: ProgressBar
var _select_btn: Button
var _verify_btn: Button
var _cancel_btn: Button
var _settings_btn: Button
var _quit_btn: Button
var _was_running: bool = false


func _init(store: ContentStoreScript = null, importer: ContentImportServiceScript = null) -> void:
	_store = store
	_importer = importer


func setup(store: ContentStoreScript, importer: ContentImportServiceScript) -> void:
	_store = store
	_importer = importer
	_refresh_view()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_refresh_view()


func _process(_delta: float) -> void:
	if _importer == null:
		return
	_importer.poll_thread_cleanup()
	var running := _importer.is_running()
	if running or _was_running:
		_refresh_view()
	if _was_running and not running:
		var snap := _importer.get_snapshot()
		if int(snap["state"]) == ContentImportServiceScript.State.SUCCEEDED:
			content_status_changed.emit(true)
	_was_running = running


func get_primary_button() -> Button:
	return _select_btn


func _build_ui() -> void:
	var card := PanelContainer.new()
	add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	card.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.custom_minimum_size = Vector2(400, 0)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "RePhoenix"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	vbox.add_child(title)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	_progress_bar.visible = false
	_progress_bar.custom_minimum_size = Vector2(0, 22)
	vbox.add_child(_progress_bar)

	_stage_label = Label.new()
	_stage_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stage_label.visible = false
	vbox.add_child(_stage_label)

	_error_label = Label.new()
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.modulate = Color(1.0, 0.45, 0.45)
	_error_label.visible = false
	vbox.add_child(_error_label)

	var primary_row := HBoxContainer.new()
	primary_row.alignment = BoxContainer.ALIGNMENT_CENTER
	primary_row.add_theme_constant_override("separation", 10)
	vbox.add_child(primary_row)

	_select_btn = Button.new()
	_select_btn.text = "Select .nds ROM"
	_select_btn.custom_minimum_size = Vector2(160, 42)
	_select_btn.pressed.connect(_on_select_rom_pressed)
	primary_row.add_child(_select_btn)

	_verify_btn = Button.new()
	_verify_btn.text = "Verify Integrity"
	_verify_btn.custom_minimum_size = Vector2(140, 42)
	_verify_btn.pressed.connect(_on_verify_pressed)
	primary_row.add_child(_verify_btn)

	_cancel_btn = Button.new()
	_cancel_btn.text = "Cancel"
	_cancel_btn.custom_minimum_size = Vector2(120, 42)
	_cancel_btn.visible = false
	_cancel_btn.pressed.connect(_on_cancel_pressed)
	primary_row.add_child(_cancel_btn)

	var secondary_row := HBoxContainer.new()
	secondary_row.alignment = BoxContainer.ALIGNMENT_CENTER
	secondary_row.add_theme_constant_override("separation", 12)
	vbox.add_child(secondary_row)

	_settings_btn = Button.new()
	_settings_btn.text = "Settings"
	_settings_btn.custom_minimum_size = Vector2(110, 36)
	_settings_btn.pressed.connect(func() -> void: settings_requested.emit())
	secondary_row.add_child(_settings_btn)

	_quit_btn = Button.new()
	_quit_btn.text = "Quit"
	_quit_btn.custom_minimum_size = Vector2(110, 36)
	_quit_btn.pressed.connect(func() -> void: quit_requested.emit())
	secondary_row.add_child(_quit_btn)


func _refresh_view() -> void:
	if _status_label == null or _store == null:
		return
	var running := _importer != null and _importer.is_running()
	var snap: Dictionary = _importer.get_snapshot() if _importer != null else {}
	var state := int(snap.get("state", ContentImportServiceScript.State.IDLE))

	_status_label.text = _store.get_status_message()
	_progress_bar.visible = running or state == ContentImportServiceScript.State.SUCCEEDED
	_progress_bar.value = float(snap.get("progress", 0.0)) * 100.0
	_stage_label.visible = running or state == ContentImportServiceScript.State.SUCCEEDED or state == ContentImportServiceScript.State.CANCELLED
	_stage_label.text = str(snap.get("stage_label", ""))

	var err_msg := str(snap.get("error_message", ""))
	var has_error := (state == ContentImportServiceScript.State.FAILED or state == ContentImportServiceScript.State.CANCELLED) and not err_msg.is_empty()
	_error_label.visible = has_error
	_error_label.text = err_msg

	_select_btn.disabled = running
	_select_btn.text = "Re-import / Repair" if _store.is_content_ready() or _store.get_status_code() == ContentStoreScript.STATUS_CORRUPT else "Select .nds ROM"
	_verify_btn.visible = _store.is_content_ready() or _store.get_status_code() == ContentStoreScript.STATUS_CORRUPT
	_verify_btn.disabled = running
	_cancel_btn.visible = running


func _on_select_rom_pressed() -> void:
	if _importer == null or _importer.is_running():
		return
	var filters := PackedStringArray(["*.nds ; Nintendo DS ROM"])
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE) or OS.get_name() == "Android":
		DisplayServer.file_dialog_show(
			"Select Phoenix Wright: Ace Attorney (EU En/Fr) ROM",
			"",
			"",
			false,
			DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
			filters,
			_on_rom_file_selected
		)
	else:
		_error_label.visible = true
		_error_label.text = "Native file dialog is unavailable in this environment."


func _on_rom_file_selected(status: bool, selected_paths: PackedStringArray, _selected_filter_index: int) -> void:
	if not status or selected_paths.is_empty():
		return
	var path := selected_paths[0]
	# On Android SAF, temporary copied paths inside app cache may be cleaned up;
	# never delete user-owned desktop ROM paths!
	_importer.start_import(path, false, true)
	_refresh_view()


func _on_verify_pressed() -> void:
	if _store == null:
		return
	var report := _store.verify_integrity(true)
	content_status_changed.emit(bool(report.get("ok", false)))
	_refresh_view()


func _on_cancel_pressed() -> void:
	if _importer != null:
		_importer.request_cancel()
		_refresh_view()
