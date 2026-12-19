class_name App
extends Node
## Thin composition root for RePhoenix (Phase 2A foundation).
## Owns core service instances and enforces the startup content-readiness gate.

const SettingsServiceScript := preload("res://src/core/settings/settings_service.gd")
const ContentGateStubScript := preload("res://src/core/content/content_gate_stub.gd")
const PlatformServiceScript := preload("res://src/platform/platform_service.gd")
const PresentationHostScript := preload("res://src/ui/presentation_host.gd")

@onready var services_node: Node = $Services
@onready var audio_host: Node = $AudioHost
@onready var presentation_host: PresentationHostScript = $PresentationHost
@onready var content_host: Node = $ContentHost

var settings: SettingsServiceScript
var content_gate: ContentGateStubScript
var platform: PlatformServiceScript

var _gate_status_label: Label
var _profile_label: Label
var _settings_backdrop: ColorRect
var _settings_panel: PanelContainer
var _settings_initial_focus: Control
var _previous_focus: Control
var _settings_visible: bool = false


func _ready() -> void:
	settings = SettingsServiceScript.new()
	content_gate = ContentGateStubScript.new()
	platform = PlatformServiceScript.new()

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

	_build_placeholder_ui()
	_route_startup()
	_on_layout_updated(presentation_host.get_last_layout())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("rp_menu"):
		toggle_settings_overlay()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("rp_back") and _settings_visible:
		toggle_settings_overlay()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _settings_visible:
			toggle_settings_overlay()
		else:
			platform.request_quit(get_tree())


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


func _apply_display_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want_fs := bool(settings.get_value("display/fullscreen", false))
	var target_mode := DisplayServer.WINDOW_MODE_FULLSCREEN if want_fs else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != target_mode:
		DisplayServer.window_set_mode(target_mode)


func _route_startup() -> void:
	var flow_layer := presentation_host.get_flow_layer()
	if content_gate.is_content_ready():
		flow_layer.visible = false
	else:
		flow_layer.visible = true
		if _gate_status_label != null:
			_gate_status_label.text = content_gate.get_status_message()


func _build_placeholder_ui() -> void:
	# Minimal Phase 2A shell UI inside FlowLayer and OverlayLayer (no game content).
	var flow_layer := presentation_host.get_flow_layer()
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	flow_layer.add_child(center)

	var card := PanelContainer.new()
	center.add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	card.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "RePhoenix"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	vbox.add_child(title)

	_gate_status_label = Label.new()
	_gate_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gate_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gate_status_label.custom_minimum_size = Vector2(360, 0)
	vbox.add_child(_gate_status_label)

	_profile_label = Label.new()
	_profile_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_profile_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	vbox.add_child(buttons)

	var settings_btn := Button.new()
	settings_btn.text = "Settings"
	settings_btn.pressed.connect(toggle_settings_overlay)
	buttons.add_child(settings_btn)

	var quit_btn := Button.new()
	quit_btn.text = "Quit"
	quit_btn.pressed.connect(_on_quit_pressed)
	buttons.add_child(quit_btn)

	# Minimal settings overlay placeholder (demonstrates modal overlay routing,
	# keyboard/gamepad focus management, and persistent settings).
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
	stitle.text = "Settings (Phase 2A)"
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
