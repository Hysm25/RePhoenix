class_name PresentationHost
extends Control
## Unified Stage host (D-03, D-04, D-05).
## Positions StageSlot and DialogueBar using PresentationProfile while keeping
## original art aspect-preserving inside an ambient framing background.

const PresentationProfileScript := preload("res://src/ui/presentation_profile.gd")

signal layout_updated(layout: Dictionary)

@onready var _ambient_bg: ColorRect = $AmbientBackdrop
@onready var _stage_slot: Control = $StageSlot
@onready var _dialogue_bar: Control = $DialogueBar
@onready var _overlay_layer: Control = $OverlayLayer
@onready var _flow_layer: Control = $FlowLayer

var _integer_scaling: bool = true
var _is_mobile: bool = false
var _pixel_smoothing: bool = false
var _safe_area_provider: Callable = Callable()
var _last_layout: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ambient_bg != null:
		_ambient_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _stage_slot != null:
		_stage_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _dialogue_bar != null:
		_dialogue_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _overlay_layer != null:
		_overlay_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _flow_layer != null:
		_flow_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_refresh_layout)
	_refresh_layout()


func configure(integer_scaling: bool, is_mobile: bool, safe_area_provider: Callable = Callable()) -> void:
	_integer_scaling = integer_scaling
	_is_mobile = is_mobile
	_safe_area_provider = safe_area_provider
	_refresh_layout()


func get_last_layout() -> Dictionary:
	return _last_layout.duplicate(true)


func get_stage_slot() -> Control:
	return _stage_slot


func get_dialogue_bar() -> Control:
	return _dialogue_bar


func get_overlay_layer() -> Control:
	return _overlay_layer


func get_flow_layer() -> Control:
	return _flow_layer


func set_pixel_smoothing(enabled: bool) -> void:
	# D-05: nearest-neighbor by default; linear filtering only when opted in.
	_pixel_smoothing = enabled
	var filter := CanvasItem.TEXTURE_FILTER_LINEAR if enabled else CanvasItem.TEXTURE_FILTER_NEAREST
	if _stage_slot != null:
		_stage_slot.texture_filter = filter


func is_pixel_smoothing_enabled() -> bool:
	return _pixel_smoothing


func _refresh_layout() -> void:
	if _stage_slot == null or _dialogue_bar == null:
		return
	var vp_size := size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = get_viewport_rect().size
	var safe := Rect2(Vector2.ZERO, vp_size)
	if _safe_area_provider.is_valid():
		safe = _safe_area_provider.call(vp_size)
	_last_layout = PresentationProfileScript.compute_layout(vp_size, safe, _integer_scaling, _is_mobile)
	var stage_rect: Rect2 = _last_layout["stage_rect"]
	var dialogue_rect: Rect2 = _last_layout["dialogue_rect"]
	_stage_slot.position = stage_rect.position
	_stage_slot.size = stage_rect.size
	_dialogue_bar.position = dialogue_rect.position
	_dialogue_bar.size = dialogue_rect.size
	if _ambient_bg != null:
		_ambient_bg.position = Vector2.ZERO
		_ambient_bg.size = vp_size
	if _overlay_layer != null:
		_overlay_layer.position = _last_layout["usable_rect"].position
		_overlay_layer.size = _last_layout["usable_rect"].size
	if _flow_layer != null:
		_flow_layer.position = _last_layout["usable_rect"].position
		_flow_layer.size = _last_layout["usable_rect"].size
	layout_updated.emit(_last_layout.duplicate(true))
