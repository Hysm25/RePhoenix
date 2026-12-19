class_name PresentationProfile
extends RefCounted
## Pure layout calculator for the Unified Stage (D-03, D-04, D-05).
## Selects a 4:3, 16:10, or 16:9 profile inside safe-area insets and keeps the
## original DS scene aspect ratio (256x192, 4:3) fully visible with no cropping.

const BASE_STAGE_SIZE := Vector2i(256, 192)
const PROFILE_4_3 := "4:3"
const PROFILE_16_10 := "16:10"
const PROFILE_16_9 := "16:9"

const ASPECT_4_3_MAX := 1.46
const ASPECT_16_10_MAX := 1.69
const DESKTOP_DIALOGUE_FRACTION := 0.22
const MOBILE_DIALOGUE_FRACTION := 0.24


static func choose_profile(usable_size: Vector2) -> String:
	if usable_size.y <= 0.0:
		return PROFILE_16_9
	var aspect := usable_size.x / usable_size.y
	if aspect < ASPECT_4_3_MAX:
		return PROFILE_4_3
	if aspect < ASPECT_16_10_MAX:
		return PROFILE_16_10
	return PROFILE_16_9


static func compute_layout(
	viewport_size: Vector2,
	safe_area: Rect2 = Rect2(),
	integer_scaling: bool = true,
	is_mobile: bool = false
) -> Dictionary:
	var vp_size := Vector2(maxf(1.0, viewport_size.x), maxf(1.0, viewport_size.y))
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var usable := vp_rect
	if safe_area.size.x > 0.0 and safe_area.size.y > 0.0:
		var clipped := safe_area.intersection(vp_rect)
		if clipped.size.x > 0.0 and clipped.size.y > 0.0:
			usable = clipped

	var profile := choose_profile(usable.size)
	var dialogue_fraction := MOBILE_DIALOGUE_FRACTION if is_mobile else DESKTOP_DIALOGUE_FRACTION
	var dialogue_height := clampf(roundf(usable.size.y * dialogue_fraction), 0.0, maxf(0.0, usable.size.y - 1.0))
	var stage_area := Rect2(
		usable.position,
		Vector2(usable.size.x, usable.size.y - dialogue_height)
	)
	var dialogue_rect := Rect2(
		Vector2(usable.position.x, stage_area.end.y),
		Vector2(usable.size.x, dialogue_height)
	)
	var stage_rect := compute_stage_rect(stage_area, integer_scaling)

	return {
		"profile": profile,
		"usable_rect": usable,
		"stage_area": stage_area,
		"stage_rect": stage_rect,
		"dialogue_rect": dialogue_rect,
		"scale": stage_rect.size.x / float(BASE_STAGE_SIZE.x),
	}


static func compute_stage_rect(stage_area: Rect2, integer_scaling: bool = true) -> Rect2:
	var area_w := maxf(1.0, stage_area.size.x)
	var area_h := maxf(1.0, stage_area.size.y)
	var max_scale_x := area_w / float(BASE_STAGE_SIZE.x)
	var max_scale_y := area_h / float(BASE_STAGE_SIZE.y)
	var fit_scale := minf(max_scale_x, max_scale_y)
	var chosen_scale := fit_scale
	if integer_scaling and fit_scale >= 1.0:
		chosen_scale = floorf(fit_scale)
	var size := Vector2(
		clampf(floorf(float(BASE_STAGE_SIZE.x) * chosen_scale), 1.0, area_w),
		clampf(floorf(float(BASE_STAGE_SIZE.y) * chosen_scale), 1.0, area_h)
	)
	var pos := stage_area.position + (stage_area.size - size) * 0.5
	pos.x = clampf(floorf(pos.x), stage_area.position.x, maxf(stage_area.position.x, stage_area.end.x - size.x))
	pos.y = clampf(floorf(pos.y), stage_area.position.y, maxf(stage_area.position.y, stage_area.end.y - size.y))
	return Rect2(pos, size)
