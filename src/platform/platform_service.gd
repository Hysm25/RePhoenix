class_name PlatformService
extends RefCounted
## Thin facade over platform-specific OS/DisplayServer queries.
## Keeps platform branches out of game runtime and core logic.


func get_platform_name() -> String:
	return OS.get_name()


func is_android() -> bool:
	return OS.get_name() == "Android"


func is_mobile_layout() -> bool:
	return is_android() or OS.has_feature("mobile")


func get_user_data_dir() -> String:
	return OS.get_user_data_dir()


func get_safe_area_rect(viewport_size: Vector2) -> Rect2:
	var vp_rect := Rect2(Vector2.ZERO, viewport_size)
	var safe := DisplayServer.get_display_safe_area()
	var win_size := Vector2(DisplayServer.window_get_size())
	if safe.size.x <= 0 or safe.size.y <= 0 or win_size.x <= 0.0 or win_size.y <= 0.0:
		return vp_rect
	# Convert display-space safe area to window-local coordinates (handles desktop
	# multi-monitor / windowed mode while being a no-op when window origin is 0,0).
	var win_pos := Vector2(DisplayServer.window_get_position())
	var local_safe := Rect2(Vector2(safe.position) - win_pos, Vector2(safe.size))
	var clipped := local_safe.intersection(Rect2(Vector2.ZERO, win_size))
	if clipped.size.x <= 0.0 or clipped.size.y <= 0.0:
		return vp_rect
	var scale_x := viewport_size.x / win_size.x
	var scale_y := viewport_size.y / win_size.y
	return Rect2(
		Vector2(clipped.position.x * scale_x, clipped.position.y * scale_y),
		Vector2(clipped.size.x * scale_x, clipped.size.y * scale_y)
	)


func can_pick_rom_file() -> bool:
	# Actual SAF/content:// Android verification happens in Phase 2D-Android.
	return is_android() or DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)


func request_quit(tree: SceneTree) -> void:
	if tree != null:
		tree.quit()
