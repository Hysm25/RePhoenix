class_name App
extends Node
## Thin composition root for RePhoenix (Phase 2B: Content Store & ROM Import).
## Owns core service instances and enforces the startup content-readiness gate (D-08).

const SettingsServiceScript := preload("res://src/core/settings/settings_service.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const ContentImportServiceScript := preload("res://src/core/import/content_import_service.gd")
const PlatformServiceScript := preload("res://src/platform/platform_service.gd")
const PresentationHostScript := preload("res://src/ui/presentation_host.gd")
const ImportFlowPanelScript := preload("res://src/ui/import_flow_panel.gd")
const AudioDirectorScript := preload("res://src/core/audio/audio_director.gd")
const CasePlayerScript := preload("res://src/ui/case_player.gd")

@onready var services_node: Node = $Services
@onready var audio_host: Node = $AudioHost
@onready var presentation_host: PresentationHostScript = $PresentationHost
@onready var content_host: Node = $ContentHost

var settings: SettingsServiceScript
var content_store: ContentStoreScript
var content_importer: ContentImportServiceScript
var platform: PlatformServiceScript
var audio_director: AudioDirectorScript
var case_player: CasePlayerScript

var _import_panel: ImportFlowPanelScript
var _ready_panel: CenterContainer
var _ready_status_label: Label
var _ready_error_label: Label
var _profile_label: Label
var _settings_backdrop: ColorRect
var _settings_panel: PanelContainer
var _settings_initial_focus: Control
var _previous_focus: Control
var _settings_visible: bool = false
var _manage_content_open: bool = false
var _playing_case: bool = false


func _ready() -> void:
	settings = SettingsServiceScript.new()
	content_store = ContentStoreScript.new()
	content_store.cleanup_stale_staging()
	content_importer = ContentImportServiceScript.new(content_store)
	platform = PlatformServiceScript.new()
	audio_director = AudioDirectorScript.new()
	audio_host.add_child(audio_director)
	case_player = CasePlayerScript.new()
	case_player.closed.connect(_on_case_closed)
	content_host.add_child(case_player)

	settings.load_from_disk()
	settings.apply_audio_buses()
	_apply_display_settings()

	presentation_host.layout_updated.connect(_on_layout_updated)
	presentation_host.configure(
		bool(settings.get_value("display/integer_scaling", true)),
		platform.is_mobile_layout(),
		Callable(platform, "get_safe_area_rect")
	)
	presentation_host.set_pixel_smoothing(bool(settings.get_value("display/smoothing_filter", false)))

	_build_shell_ui()
	case_player.setup(content_store, audio_director, presentation_host.get_stage_slot(), presentation_host.get_dialogue_bar())
	_route_startup()
	_on_layout_updated(presentation_host.get_last_layout())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("rp_menu"):
		toggle_settings_overlay()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("rp_back"):
		if _settings_visible:
			set_settings_open(false)
			get_viewport().set_input_as_handled()
		elif _playing_case:
			_exit_case_to_menu()
			get_viewport().set_input_as_handled()
		elif _manage_content_open and content_store.is_content_ready():
			_manage_content_open = false
			_route_startup()
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if case_player != null:
			case_player.stop()
		if content_importer != null:
			content_importer.cancel_and_wait()
		platform.request_quit(get_tree())
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _settings_visible:
			set_settings_open(false)
		elif _playing_case:
			_exit_case_to_menu()
		elif content_importer != null and content_importer.is_running():
			content_importer.request_cancel()
		elif _manage_content_open and content_store.is_content_ready():
			_manage_content_open = false
			_route_startup()
		else:
			platform.request_quit(get_tree())


func _exit_tree() -> void:
	if case_player != null:
		case_player.stop()
	if audio_director != null:
		audio_director.stop_music()
	if content_importer != null:
		content_importer.cancel_and_wait()


func toggle_settings_overlay() -> void:
	set_settings_open(not _settings_visible)


func is_settings_open() -> bool:
	return _settings_visible


func set_settings_open(open: bool) -> void:
	if _settings_visible == open:
		return
	_settings_visible = open
	if _settings_backdrop != null:
		_settings_backdrop.visible = _settings_visible
	if _settings_panel != null:
		_settings_panel.visible = _settings_visible
	if _settings_visible:
		var vp := get_viewport()
		_previous_focus = vp.gui_get_focus_owner() if vp != null else null
		if _settings_initial_focus != null and _settings_initial_focus.is_inside_tree():
			_settings_initial_focus.grab_focus()
	elif _previous_focus != null and is_instance_valid(_previous_focus) and _previous_focus.is_inside_tree():
		_previous_focus.grab_focus()
		_previous_focus = null


func open_content_manager() -> void:
	_manage_content_open = true
	_route_startup()


func is_gameplay_gate_open() -> bool:
	return content_store != null and content_store.is_content_ready() and not _manage_content_open


func _apply_display_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want_fs := bool(settings.get_value("display/fullscreen", false))
	var target_mode := DisplayServer.WINDOW_MODE_FULLSCREEN if want_fs else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != target_mode:
		DisplayServer.window_set_mode(target_mode)


func start_case1_opening(locale: String = "en") -> Dictionary:
	if not is_gameplay_gate_open() or case_player == null:
		return {"ok": false, "error": "Content store is not ready."}
	var fast_text := bool(settings.get_value("accessibility/optional_fast_text", false))
	var res := case_player.start_case1_opening(locale, fast_text)
	if bool(res.get("ok", false)):
		_playing_case = true
		if _ready_error_label != null:
			_ready_error_label.visible = false
		_route_startup()
	elif _ready_error_label != null:
		_ready_error_label.text = str(res.get("error", "Failed to start Case 1 opening."))
		_ready_error_label.visible = true
	return res


func _exit_case_to_menu() -> void:
	if case_player != null:
		case_player.stop()
	_playing_case = false
	_route_startup()


func _on_case_closed() -> void:
	_playing_case = false
	_route_startup()


func _route_startup() -> void:
	var flow_layer := presentation_host.get_flow_layer()
	var ready := content_store.is_content_ready()
	var show_import := (not ready) or _manage_content_open
	flow_layer.visible = show_import
	if _ready_panel != null:
		_ready_panel.visible = ready and not _manage_content_open and not _playing_case
	if _profile_label != null:
		_profile_label.visible = not _playing_case
	if _ready_status_label != null and ready:
		var manifest := content_store.get_manifest()
		var stats: Dictionary = manifest.get("stats", {})
		var notice := content_store.get_recovery_notice()
		var notice_line := ("\n" + notice) if not notice.is_empty() else ""
		_ready_status_label.text = "Imported content ready (%s v%d).\nBGs: %d | Char pairs: %d | Scripts: %d | Seqs: %d%s\nPlay Case 1 opening (sections 0–1)." % [
			str(manifest.get("rom_game_code", "UNKNOWN")),
			int(manifest.get("rom_version", -1)),
			int(stats.get("backgrounds", 0)),
			int(stats.get("character_pairs", 0)),
			int(stats.get("scripts", 0)),
			int(stats.get("sequences", 0)),
			notice_line,
		]
	if show_import and _import_panel != null and _import_panel.get_primary_button() != null and _import_panel.get_primary_button().is_inside_tree() and not _settings_visible:
		_import_panel.get_primary_button().grab_focus()


func _build_shell_ui() -> void:
	# Mandatory import / repair UI inside FlowLayer.
	var flow_layer := presentation_host.get_flow_layer()
	_import_panel = ImportFlowPanelScript.new(content_store, content_importer)
	_import_panel.settings_requested.connect(toggle_settings_overlay)
	_import_panel.quit_requested.connect(_on_quit_pressed)
	_import_panel.content_status_changed.connect(_on_content_status_changed)
	flow_layer.add_child(_import_panel)

	# Minimal ready-state shell (no gameplay implemented in Phase 2B).
	_ready_panel = CenterContainer.new()
	_ready_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ready_panel.visible = false
	presentation_host.get_stage_slot().add_child(_ready_panel)

	var ready_card := PanelContainer.new()
	_ready_panel.add_child(ready_card)
	var rm := MarginContainer.new()
	rm.add_theme_constant_override("margin_left", 24)
	rm.add_theme_constant_override("margin_right", 24)
	rm.add_theme_constant_override("margin_top", 20)
	rm.add_theme_constant_override("margin_bottom", 20)
	ready_card.add_child(rm)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 12)
	rm.add_child(rv)

	var rtitle := Label.new()
	rtitle.text = "RePhoenix"
	rtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rtitle.add_theme_font_size_override("font_size", 28)
	rv.add_child(rtitle)

	_ready_status_label = Label.new()
	_ready_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ready_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ready_status_label.custom_minimum_size = Vector2(360, 0)
	rv.add_child(_ready_status_label)

	_ready_error_label = Label.new()
	_ready_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ready_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ready_error_label.modulate = Color(1.0, 0.45, 0.45)
	_ready_error_label.visible = false
	rv.add_child(_ready_error_label)

	var play_row := HBoxContainer.new()
	play_row.alignment = BoxContainer.ALIGNMENT_CENTER
	play_row.add_theme_constant_override("separation", 10)
	rv.add_child(play_row)

	var play_en_btn := Button.new()
	play_en_btn.text = "Play Case 1 (EN)"
	play_en_btn.pressed.connect(func() -> void: start_case1_opening("en"))
	play_row.add_child(play_en_btn)

	var play_fr_btn := Button.new()
	play_fr_btn.text = "Play Case 1 (FR)"
	play_fr_btn.pressed.connect(func() -> void: start_case1_opening("fr"))
	play_row.add_child(play_fr_btn)

	var rbtns := HBoxContainer.new()
	rbtns.alignment = BoxContainer.ALIGNMENT_CENTER
	rbtns.add_theme_constant_override("separation", 10)
	rv.add_child(rbtns)

	var manage_btn := Button.new()
	manage_btn.text = "Manage Content"
	manage_btn.pressed.connect(open_content_manager)
	rbtns.add_child(manage_btn)

	var rsettings_btn := Button.new()
	rsettings_btn.text = "Settings"
	rsettings_btn.pressed.connect(toggle_settings_overlay)
	rbtns.add_child(rsettings_btn)

	var rquit_btn := Button.new()
	rquit_btn.text = "Quit"
	rquit_btn.pressed.connect(_on_quit_pressed)
	rbtns.add_child(rquit_btn)

	# Compact profile status strip inside DialogueBar during foundation/import phases.
	_profile_label = Label.new()
	_profile_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_profile_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_profile_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	presentation_host.get_dialogue_bar().add_child(_profile_label)

	# Modal settings overlay inside OverlayLayer.
	var overlay := presentation_host.get_overlay_layer()
	_settings_backdrop = ColorRect.new()
	_settings_backdrop.visible = false
	_settings_backdrop.color = Color(0.0, 0.0, 0.0, 0.45)
	_settings_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(_settings_backdrop)

	_settings_panel = PanelContainer.new()
	_settings_panel.visible = false
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.custom_minimum_size = Vector2(320, 180)
	_settings_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_settings_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(_settings_panel)

	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 20)
	sm.add_theme_constant_override("margin_right", 20)
	sm.add_theme_constant_override("margin_top", 16)
	sm.add_theme_constant_override("margin_bottom", 16)
	_settings_panel.add_child(sm)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	sm.add_child(sv)

	var stitle := Label.new()
	stitle.text = "Settings"
	stitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sv.add_child(stitle)

	var int_scale_chk := CheckButton.new()
	int_scale_chk.text = "Integer Scaling"
	int_scale_chk.button_pressed = bool(settings.get_value("display/integer_scaling", true))
	int_scale_chk.toggled.connect(_on_integer_scaling_toggled)
	sv.add_child(int_scale_chk)
	_settings_initial_focus = int_scale_chk

	var smooth_chk := CheckButton.new()
	smooth_chk.text = "Smoothing Filter (off = pixel crisp)"
	smooth_chk.button_pressed = bool(settings.get_value("display/smoothing_filter", false))
	smooth_chk.toggled.connect(_on_smoothing_toggled)
	sv.add_child(smooth_chk)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(toggle_settings_overlay)
	sv.add_child(close_btn)


func _on_content_status_changed(ready: bool) -> void:
	if ready:
		_manage_content_open = false
	_route_startup()


func _on_integer_scaling_toggled(enabled: bool) -> void:
	settings.set_value("display/integer_scaling", enabled)
	settings.save_to_disk()
	presentation_host.configure(enabled, platform.is_mobile_layout(), Callable(platform, "get_safe_area_rect"))


func _on_smoothing_toggled(enabled: bool) -> void:
	settings.set_value("display/smoothing_filter", enabled)
	settings.save_to_disk()
	presentation_host.set_pixel_smoothing(enabled)


func _on_quit_pressed() -> void:
	platform.request_quit(get_tree())


func _on_layout_updated(layout: Dictionary) -> void:
	if _profile_label == null or layout.is_empty():
		return
	var stage_rect: Rect2 = layout["stage_rect"]
	_profile_label.text = "Profile: %s | Stage: %dx%d | Platform: %s | Engine: %s" % [
		str(layout["profile"]),
		int(stage_rect.size.x),
		int(stage_rect.size.y),
		platform.get_platform_name(),
		Engine.get_version_info().get("string", "unknown"),
	]
