extends RefCounted
## Unit and smoke tests for Phase 2A Foundation.

const SettingsServiceScript := preload("res://src/core/settings/settings_service.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const PresentationProfileScript := preload("res://src/ui/presentation_profile.gd")
const PlatformServiceScript := preload("res://src/platform/platform_service.gd")
const AppScene := preload("res://scenes/app/App.tscn")

const REQUIRED_INPUT_ACTIONS: PackedStringArray = [
	"rp_advance",
	"rp_back",
	"rp_court_record",
	"rp_present",
	"rp_press",
	"rp_prev",
	"rp_next",
	"rp_up",
	"rp_down",
	"rp_menu",
]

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


func test_audio_buses_configured(_tree: SceneTree) -> void:
	for bus_name: String in ["Master", "Music", "SFX", "Voice"]:
		_assert(AudioServer.get_bus_index(bus_name) >= 0, "Missing audio bus: %s" % bus_name)


func test_input_map_actions_configured(_tree: SceneTree) -> void:
	for action: String in REQUIRED_INPUT_ACTIONS:
		_assert(InputMap.has_action(action), "Missing InputMap action: %s" % action)
		if InputMap.has_action(action):
			var events := InputMap.action_get_events(action)
			_assert(events.size() >= 2, "Action %s should bind at least keyboard + gamepad/alt" % action)


func test_project_pixel_defaults(_tree: SceneTree) -> void:
	_assert_eq(str(ProjectSettings.get_setting("application/config/name")), "RePhoenix", "Project name")
	# Verify nearest-neighbor texture filter setting via Display/Rendering
	_assert_eq(int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter")), 0, "Default texture filter must be Nearest")


func test_settings_defaults_and_round_trip(_tree: SceneTree) -> void:
	var test_path := "user://test_settings_2a.cfg"
	_remove_file(test_path)
	_remove_file(test_path + ".tmp")
	_remove_file(test_path + ".bak")

	var s := SettingsServiceScript.new(test_path)
	_assert_eq(s.load_from_disk(), ERR_FILE_NOT_FOUND, "Missing file returns ERR_FILE_NOT_FOUND")
	_assert_eq(s.get_value("general/locale"), "en", "Default locale")
	_assert_eq(s.get_value("display/integer_scaling"), true, "Default integer scaling")
	_assert_eq(s.get_value("display/smoothing_filter"), false, "Smoothing off by default (D-05)")
	_assert_eq(s.get_value("display/crt_filter"), false, "CRT off by default (D-05)")
	_assert_eq(s.get_value("accessibility/optional_fast_text"), false, "Optional fast text off by default (D-10)")

	s.set_value("general/locale", "fr")
	s.set_value("audio/music_volume", 1.7) # Should clamp to 1.0
	s.set_value("audio/sfx_volume", -0.5) # Should clamp to 0.0
	s.set_value("display/smoothing_filter", true)
	_assert_eq(s.save_to_disk(), OK, "Save settings")
	_assert(not FileAccess.file_exists(test_path + ".tmp"), "No leftover .tmp file after save")
	_assert(not FileAccess.file_exists(test_path + ".bak"), "No leftover .bak file after save")

	var s2 := SettingsServiceScript.new(test_path)
	_assert_eq(s2.load_from_disk(), OK, "Reload settings")
	_assert_eq(s2.get_value("general/locale"), "fr", "Reloaded locale")
	_assert_eq(s2.get_value("audio/music_volume"), 1.0, "Clamped max volume")
	_assert_eq(s2.get_value("audio/sfx_volume"), 0.0, "Clamped min volume")
	_assert_eq(s2.get_value("display/smoothing_filter"), true, "Reloaded smoothing flag")

	# Strict sanitization rejects wrong types instead of silent coercion.
	s2.set_value("general/locale", "zz")
	_assert_eq(s2.get_value("general/locale"), "en", "Invalid locale falls back to en")
	s2.set_value("audio/music_volume", "not-a-number")
	_assert_eq(s2.get_value("audio/music_volume"), SettingsServiceScript.DEFAULTS["audio/music_volume"], "Non-numeric volume falls back to default")
	s2.set_value("display/smoothing_filter", "false")
	_assert_eq(s2.get_value("display/smoothing_filter"), SettingsServiceScript.DEFAULTS["display/smoothing_filter"], "Non-bool flag falls back to default")

	# Save in nested directory ensures parent dir creation works.
	var nested_path := "user://test_nested_2a/settings.cfg"
	_remove_file(nested_path)
	var sn := SettingsServiceScript.new(nested_path)
	_assert_eq(sn.save_to_disk(), OK, "Save settings in nested dir")
	_assert(FileAccess.file_exists(nested_path), "Nested settings file exists")
	_remove_file(nested_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_nested_2a"))

	# Corrupt / missing schema_version rejected cleanly.
	var missing_ver := ConfigFile.new()
	missing_ver.set_value("general", "locale", "fr")
	_assert_eq(missing_ver.save(test_path), OK, "Write missing-version fixture")
	var s_bad := SettingsServiceScript.new(test_path)
	_assert_eq(s_bad.load_from_disk(), ERR_FILE_CORRUPT, "Reject missing schema_version")

	# Refuse newer future schema without crashing.
	var future_cfg := ConfigFile.new()
	future_cfg.set_value("meta", "schema_version", SettingsServiceScript.SCHEMA_VERSION + 5)
	future_cfg.set_value("general", "locale", "ar")
	_assert_eq(future_cfg.save(test_path), OK, "Write future schema fixture")
	var s3 := SettingsServiceScript.new(test_path)
	_assert_eq(s3.load_from_disk(), ERR_FILE_UNRECOGNIZED, "Refuse future settings schema")

	# Overwrite garbage file test.
	var f := FileAccess.open(test_path, FileAccess.WRITE)
	f.store_string("<<< not valid ini >>>\n[[[")
	f.close()
	var s_garbage := SettingsServiceScript.new(test_path)
	_assert(s_garbage.load_from_disk() != OK, "Reject corrupt settings file")

	_remove_file(test_path)


func test_settings_apply_audio_buses(_tree: SceneTree) -> void:
	var music_idx := AudioServer.get_bus_index("Music")
	var orig_db := AudioServer.get_bus_volume_db(music_idx)
	var orig_mute := AudioServer.is_bus_mute(music_idx)

	var s := SettingsServiceScript.new("user://test_audio_unused.cfg")
	s.set_value("audio/music_volume", 0.0)
	s.apply_audio_buses()
	_assert_eq(AudioServer.is_bus_mute(music_idx), true, "Zero volume mutes bus")

	s.set_value("audio/music_volume", 0.5)
	s.apply_audio_buses()
	_assert_eq(AudioServer.is_bus_mute(music_idx), false, "Non-zero volume unmutes bus")
	_assert(absf(AudioServer.get_bus_volume_db(music_idx) - linear_to_db(0.5)) < 0.05, "Bus dB matches linear volume")

	AudioServer.set_bus_volume_db(music_idx, orig_db)
	AudioServer.set_bus_mute(music_idx, orig_mute)


func test_presentation_profiles_and_scaling(_tree: SceneTree) -> void:
	# 16:9 desktop with integer scaling
	var l169 := PresentationProfileScript.compute_layout(Vector2(1280, 720), Rect2(), true, false)
	_assert_eq(l169["profile"], PresentationProfileScript.PROFILE_16_9, "1280x720 profile")
	var sr169: Rect2 = l169["stage_rect"]
	_assert(int(sr169.size.x) % 256 == 0 and int(sr169.size.y) % 192 == 0, "Integer scaling preserves DS multiples")
	_assert(l169["stage_area"].encloses(sr169), "Stage strictly enclosed in stage_area (no tolerance)")
	_assert(l169["usable_rect"].encloses(l169["dialogue_rect"]), "Dialogue bar enclosed in usable_rect")

	# 1080p desktop
	var l1080 := PresentationProfileScript.compute_layout(Vector2(1920, 1080), Rect2(), true, false)
	_assert_eq(l1080["profile"], PresentationProfileScript.PROFILE_16_9, "1920x1080 profile")
	_assert(l1080["stage_area"].encloses(l1080["stage_rect"]), "1080p stage strictly enclosed")

	# 16:10 laptop
	var l1610 := PresentationProfileScript.compute_layout(Vector2(1280, 800), Rect2(), true, false)
	_assert_eq(l1610["profile"], PresentationProfileScript.PROFILE_16_10, "1280x800 profile")

	# 4:3 tablet/window with non-integer scaling
	var l43 := PresentationProfileScript.compute_layout(Vector2(1024, 768), Rect2(), false, false)
	_assert_eq(l43["profile"], PresentationProfileScript.PROFILE_4_3, "1024x768 profile")
	var sr43: Rect2 = l43["stage_rect"]
	var aspect := sr43.size.x / sr43.size.y
	_assert(absf(aspect - (4.0 / 3.0)) < 0.02, "Aspect ratio preserved at 4:3 (got %.3f)" % aspect)

	# Mobile safe-area notch insets keep stage and dialogue inside safe area
	var safe := Rect2(Vector2(48, 24), Vector2(2304, 1032))
	var lm := PresentationProfileScript.compute_layout(Vector2(2400, 1080), safe, true, true)
	_assert(safe.encloses(lm["stage_rect"]), "Stage respects safe area")
	_assert(safe.encloses(lm["dialogue_rect"]), "Dialogue bar respects safe area")

	# Degenerate and tiny viewports never produce invalid or overflowing rects.
	var lzero := PresentationProfileScript.compute_layout(Vector2.ZERO, Rect2(), true, false)
	_assert(lzero["stage_rect"].size.x > 0.0 and lzero["stage_rect"].size.y > 0.0, "Zero viewport handled safely")
	var ltiny := PresentationProfileScript.compute_layout(Vector2(120, 90), Rect2(), true, false)
	_assert(ltiny["stage_area"].encloses(ltiny["stage_rect"]), "Tiny viewport stage stays inside stage_area")
	var lbad_safe := PresentationProfileScript.compute_layout(Vector2(1280, 720), Rect2(Vector2(5000, 5000), Vector2(100, 100)), true, false)
	_assert_eq(lbad_safe["usable_rect"], Rect2(Vector2.ZERO, Vector2(1280, 720)), "Out-of-bounds safe area falls back to viewport")


func test_content_gate_and_platform_facade(_tree: SceneTree) -> void:
	var gate := ContentStoreScript.new("user://nonexistent_store_test_2b", "user://nonexistent_staging_test_2b")
	_assert_eq(gate.is_content_ready(), false, "Empty ContentStore keeps gameplay gate closed")
	_assert_eq(gate.get_status_code(), ContentStoreScript.STATUS_NOT_IMPORTED, "Initial status code")

	var plat := PlatformServiceScript.new()
	_assert(not plat.get_platform_name().is_empty(), "Platform name non-empty")
	_assert(not plat.get_user_data_dir().is_empty(), "User data dir non-empty")
	var sa := plat.get_safe_area_rect(Vector2(1280, 720))
	_assert(sa.size.x > 0.0 and sa.size.y > 0.0, "Safe area rect valid")
	_assert_eq(plat.can_pick_rom_file(), plat.is_android() or DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE), "can_pick_rom_file matches platform feature")


func test_app_scene_boots_and_gates_gameplay(tree: SceneTree) -> void:
	var app := AppScene.instantiate()
	tree.root.add_child(app)
	# Ensure _ready runs properly
	_assert(app.settings != null, "App initializes SettingsService")
	_assert(app.content_store != null, "App initializes ContentStore")
	_assert(app.content_importer != null, "App initializes ContentImportService")
	_assert(app.platform != null, "App initializes PlatformService")
	_assert_eq(app.presentation_host.get_flow_layer().visible, true, "FlowLayer visible while content not imported")
	_assert_eq(app.is_gameplay_gate_open(), false, "Gameplay gate closed when not imported")
	_assert_eq(app.presentation_host.get_stage_slot().texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "StageSlot defaults to nearest-neighbor")
	_assert_eq(app.presentation_host.is_pixel_smoothing_enabled(), false, "Smoothing flag defaults false")

	# Emitted layout dictionary must be isolated from internal state.
	var captured := {}
	app.presentation_host.layout_updated.connect(func(d: Dictionary) -> void:
		captured["profile"] = d["profile"]
		d["profile"] = "MUTATED"
	)
	app.presentation_host.configure(true, false, Callable(app.platform, "get_safe_area_rect"))
	_assert(app.presentation_host.get_last_layout()["profile"] != "MUTATED", "layout_updated emits a defensive copy")

	# Smoothing toggle updates texture filter.
	app.presentation_host.set_pixel_smoothing(true)
	_assert_eq(app.presentation_host.get_stage_slot().texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR, "Smoothing enables linear filter")
	app.presentation_host.set_pixel_smoothing(false)
	_assert_eq(app.presentation_host.get_stage_slot().texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "Disabling smoothing restores nearest filter")

	# Public overlay toggle API (no private member access).
	_assert_eq(app.is_settings_open(), false, "Settings overlay starts closed")
	app.set_settings_open(true)
	_assert_eq(app.is_settings_open(), true, "Settings overlay opens")
	app.toggle_settings_overlay()
	_assert_eq(app.is_settings_open(), false, "Settings overlay closes")

	tree.root.remove_child(app)
	app.free()


func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
