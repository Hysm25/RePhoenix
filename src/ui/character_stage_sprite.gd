class_name CharacterStageSprite
extends Control
## Renders a multi-part DS character frame directly from its deduplicated atlas PNG
## and definitions/animations.json entry using nearest-neighbor integer positioning.

const DS_TICKS_PER_SECOND := 59.8261

var _atlas_tex: Texture2D
var _frames: Array = []
var _frame_idx: int = 0
var _tick_accum: float = 0.0
var _frame_ticks_left: int = 0
var _hflip: bool = false
var _vanish_active: bool = false
var _vanish_target_alpha: float = 1.0
var _vanish_speed_per_sec: float = 4.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_animation(atlas_tex: Texture2D, frames: Array, hflip: bool = false) -> void:
	_atlas_tex = atlas_tex
	_frames = frames
	_frame_idx = 0
	_tick_accum = 0.0
	_hflip = hflip
	_frame_ticks_left = int(frames[0].get("dur", 10)) if not frames.is_empty() else 0
	queue_redraw()


func start_vanish(fade_in: bool, speed: int = 1) -> void:
	_vanish_active = true
	_vanish_target_alpha = 1.0 if fade_in else 0.0
	var ticks := 16.0 / maxf(1.0, float(speed))
	_vanish_speed_per_sec = DS_TICKS_PER_SECOND / maxf(4.0, ticks)
	if fade_in and modulate.a <= 0.01:
		modulate.a = 0.0


func clear_sprite() -> void:
	_atlas_tex = null
	_frames = []
	_frame_idx = 0
	_frame_ticks_left = 0
	_vanish_active = false
	modulate.a = 1.0
	queue_redraw()


func _process(delta: float) -> void:
	if _vanish_active:
		modulate.a = move_toward(modulate.a, _vanish_target_alpha, _vanish_speed_per_sec * delta)
		if absf(modulate.a - _vanish_target_alpha) <= 0.01:
			modulate.a = _vanish_target_alpha
			_vanish_active = false
			if _vanish_target_alpha <= 0.01:
				clear_sprite()
				return
	if _atlas_tex == null or _frames.size() <= 1:
		return
	var cur_dur := int(_frames[_frame_idx].get("dur", 10))
	if cur_dur == 255:
		return # Hold sentinel
	_tick_accum += delta * DS_TICKS_PER_SECOND
	var steps := int(_tick_accum)
	if steps <= 0:
		return
	_tick_accum -= float(steps)
	_frame_ticks_left -= steps
	if _frame_ticks_left <= 0:
		_frame_idx = (_frame_idx + 1) % _frames.size()
		_frame_ticks_left = maxi(1, int(_frames[_frame_idx].get("dur", 10)))
		queue_redraw()


func _draw() -> void:
	if _atlas_tex == null or _frames.is_empty():
		return
	var frame: Dictionary = _frames[_frame_idx]
	var parts: Array = frame.get("parts", [])
	# Scale from 256x192 DS coordinates into current Control size.
	var sx := size.x / 256.0
	var sy := size.y / 192.0
	var cx := 128.0
	var cy := 96.0
	for p_var: Variant in parts:
		var p: Dictionary = p_var
		var px := float(p.get("x", 0))
		var py := float(p.get("y", 0))
		var pw := float(p.get("w", 8))
		var ph := float(p.get("h", 8))
		var src_rect := Rect2(float(p.get("ax", 0)), float(p.get("ay", 0)), pw, ph)
		var dst_x := (cx + px) * sx
		var dst_y := (cy + py) * sy
		var dst_w := pw * sx
		var dst_h := ph * sy
		if _hflip:
			dst_x = (cx - px - pw) * sx
			src_rect.size.x = -pw
		draw_texture_rect_region(_atlas_tex, Rect2(dst_x, dst_y, dst_w, dst_h), src_rect)
