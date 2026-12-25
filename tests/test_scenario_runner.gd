extends RefCounted
## Synthetic headless unit tests for CaseState, PresentationPort, and ScenarioRunner.
## Contains zero copyrighted ROM data.

const CaseStateScript := preload("res://src/runtime/case_state.gd")
const PresentationPortScript := preload("res://src/runtime/presentation_port.gd")
const ScenarioRunnerScript := preload("res://src/runtime/scenario_runner.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")
const CasePlayerScript := preload("res://src/ui/case_player.gd")


class RecordingPort extends PresentationPortScript:
	var events: Array[Dictionary] = []

	func show_background(bg_id: int, shift: int) -> void:
		events.append({"ev": "bg", "id": bg_id, "shift": shift})

	func show_person(person_id: int, placement: int, hflip: int, talk_anim: int, idle_anim: int) -> void:
		events.append({"ev": "person", "id": person_id, "placement": placement, "hflip": hflip, "talk": talk_anim, "idle": idle_anim})

	func set_speaker(speaker_id: int, side: int) -> void:
		events.append({"ev": "speaker", "id": speaker_id, "side": side})

	func set_textbox_visible(visible: bool) -> void:
		events.append({"ev": "textbox", "visible": visible})

	func set_text_state(text: String, revealed_chars: int, color: int, centered: bool, awaiting_advance: bool) -> void:
		events.append({"ev": "text", "text": text, "revealed": revealed_chars, "color": color, "centered": centered, "await": awaiting_advance})

	func play_music(music_id: int, fade_ticks: int) -> void:
		events.append({"ev": "music", "id": music_id, "fade": fade_ticks})

	func play_sfx(sfx_id: int, play: int) -> void:
		events.append({"ev": "sfx", "id": sfx_id, "play": play})

	func play_voice_blip(speaker_id: int) -> void:
		events.append({"ev": "blip", "speaker": speaker_id})

	func notify_evidence_added(evidence_id: int, is_profile: bool, animate: int) -> void:
		events.append({"ev": "ev_add", "id": evidence_id, "profile": is_profile, "anim": animate})

	func present_choices(targets: Array) -> void:
		events.append({"ev": "choices", "targets": targets})

	func unknown_command(op_name: String, _cmd: Dictionary) -> void:
		events.append({"ev": "unknown", "op": op_name})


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


func test_dialogue_timing_wait_and_advance(_tree: SceneTree) -> void:
	var state := CaseStateScript.new()
	var port := RecordingPort.new()
	var runner := ScenarioRunnerScript.new(state, port)

	var parsed := {
		"ok": true,
		"texts": {"t1": "Hi"},
		"sections": {
			0: [
				{"op": "music", "id": 23, "fade_ticks": 0},
				{"op": "bg", "id": 33, "shift": 0},
				{"op": "hidetextbox", "hidden": false},
				{"op": "name", "id": 2, "side": 0},
				{"op": "speed", "ticks_per_char": 2},
				{"op": "text", "text_id": "t1"},
				{"op": "wait", "ticks": 3},
				{"op": "paragraph"},
				{"op": "bg", "id": 34, "shift": 0},
			],
		},
	}

	_assert_eq(runner.load_parsed_script(parsed, 0, 0), true, "Load script")
	runner.step_tick()
	_assert_eq(state.music_id, 23, "Music state updated")
	_assert_eq(state.bg_id, 33, "BG state updated")
	_assert_eq(state.textbox_visible, true, "Textbox visible")
	_assert_eq(runner.get_mode(), ScenarioRunnerScript.RunMode.STREAMING_TEXT, "Enters STREAMING_TEXT")
	_assert_eq(state.revealed_chars, 0, "Starts at 0 revealed chars")

	# speed=2 -> tick 1: 0 chars, tick 2: 1 char ('H'), tick 3: 1 char, tick 4: 2 chars ('Hi') -> wait(3)
	runner.step_tick()
	_assert_eq(state.revealed_chars, 0, "Tick 1 still 0 chars")
	runner.step_tick()
	_assert_eq(state.revealed_chars, 1, "Tick 2 reveals 1st char")
	runner.step_tick()
	runner.step_tick()
	_assert_eq(state.revealed_chars, 2, "Tick 4 reveals 2nd char")
	_assert_eq(runner.get_mode(), ScenarioRunnerScript.RunMode.WAIT_TICKS, "Transitions to WAIT_TICKS after text")

	runner.step_tick()
	runner.step_tick()
	_assert_eq(runner.get_mode(), ScenarioRunnerScript.RunMode.WAIT_TICKS, "Still waiting on tick 2/3")
	runner.step_tick()
	_assert_eq(runner.get_mode(), ScenarioRunnerScript.RunMode.WAIT_ADVANCE, "Transitions to WAIT_ADVANCE after wait")

	_assert_eq(runner.advance_input(), true, "Advance consumes WAIT_ADVANCE")
	_assert_eq(state.bg_id, 34, "Advances to bg 34 after paragraph")
	_assert_eq(runner.get_mode(), ScenarioRunnerScript.RunMode.FINISHED, "Stops cleanly after stop_after_section")


func test_choices_evidence_unknown_cmd_and_serialization(_tree: SceneTree) -> void:
	var state := CaseStateScript.new()
	var port := RecordingPort.new()
	var runner := ScenarioRunnerScript.new(state, port)

	var parsed := {
		"ok": true,
		"texts": {},
		"sections": {
			0: [
				{"op": "newevidence", "id": 7, "is_profile": 0, "animate": 1},
				{"op": "flagctl", "type": 1, "id": 4, "value": 1},
				{"op": "cmd30", "mode": 2},
				{"op": "cmd6B", "mode": 1, "layer": 0, "alpha": 31},
				{"op": "bganim", "kind": 98, "value": 626},
				{"op": "cmd74", "mode": 2, "param": 0},
				{"op": "cmd7F", "args": [1]},
				{"op": "finger_choice_2_args_jmp", "targets": [1, 2]},
			],
			1: [{"op": "halt"}],
			2: [{"op": "bg", "id": 10, "shift": 0}, {"op": "halt"}],
		},
	}

	runner.load_parsed_script(parsed, 0)
	runner.step_tick()
	_assert_eq(state.evidence_ids, [7], "Evidence acquired")
	_assert_eq(state.get_flag(1, 4), 1, "Flag set")
	_assert_eq(state.typing_sfx_mode, 2, "cmd30 updates typing_sfx_mode")
	_assert_eq(state.bg_blend_mode, 1, "cmd6B updates bg_blend_mode")
	_assert_eq(state.bg_blend_alpha, 31, "cmd6B updates bg_blend_alpha")
	_assert_eq(state.bg_anim_kind, 98, "bganim updates bg_anim_kind")
	_assert_eq(state.bg_anim_value, 626, "bganim updates bg_anim_value")
	_assert_eq(runner.get_unknown_ops_seen(), ["cmd7F"], "Unknown op recorded safely")
	_assert_eq(runner.get_mode(), ScenarioRunnerScript.RunMode.WAIT_CHOICE, "Enters WAIT_CHOICE")

	_assert_eq(runner.choose_option(1), true, "Selects choice index 1")
	_assert_eq(state.section_id, 2, "Jumps to target section 2")
	_assert_eq(state.bg_id, 10, "Executes target section command")
	_assert_eq(runner.get_mode(), ScenarioRunnerScript.RunMode.HALTED, "Halts at halt op")

	# Round-trip serialization check
	var saved := state.to_dict()
	var restored := CaseStateScript.new()
	_assert_eq(restored.from_dict(saved), true, "CaseState round-trips")
	_assert_eq(restored.evidence_ids, [7], "Restored evidence")
	_assert_eq(restored.get_flag(1, 4), 1, "Restored flag")
	_assert_eq(restored.bg_id, 10, "Restored bg")
	_assert_eq(restored.from_dict({"schema_version": 999}), false, "Rejects unknown state schema")


func test_case_player_loads_and_steps_synthetic_store(tree: SceneTree) -> void:
	var root := "user://test_case_player_3"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(live.path_join("scripts/raw")))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(live.path_join("definitions")))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(live.path_join("assets/bg")))

	# Synthetic 2-section EN script (matches CasePlayer's 0..1 opening slice)
	var sc := _build_minimal_script_bin([
		[0x1B, 0, 0x1C, 0, 0x0E, (2 << 8) | 0, 0x0B, 1, 128 + 17, 128 + 44, 0x02], # bg 0, show, name 2, "Hi", paragraph
		[0x0C, 2, 0x15], # wait 2, halt
	])
	var f_sc := FileAccess.open(live.path_join("scripts/raw/script_01.bin"), FileAccess.WRITE)
	f_sc.store_buffer(sc)
	f_sc.close()

	var img := Image.create(256, 192, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.4, 0.8, 1.0))
	var bg_png := img.save_png_to_buffer()
	var f_bg := FileAccess.open(live.path_join("assets/bg/bg_000.png"), FileAccess.WRITE)
	f_bg.store_buffer(bg_png)
	f_bg.close()

	ContentStoreScript.write_manifest(live, {
		"schema_version": ContentStoreScript.SCHEMA_VERSION,
		"importer_version": ContentStoreScript.IMPORTER_VERSION,
		"rom_game_code": "SYNT",
		"rom_version": 0,
		"rom_sha256": "c".repeat(64),
		"files": {
			"scripts/raw/script_01.bin": NdsCodecScript.sha256_bytes(sc),
			"assets/bg/bg_000.png": NdsCodecScript.sha256_bytes(bg_png),
		},
	})

	var store := ContentStoreScript.new(live, staging)
	var stage_slot := Control.new()
	var dialogue_bar := Control.new()
	var player := CasePlayerScript.new()
	tree.root.add_child(stage_slot)
	tree.root.add_child(dialogue_bar)
	tree.root.add_child(player)

	player.setup(store, null, stage_slot, dialogue_bar)
	var start_res := player.start_case1_opening("en", true) # optional_fast_text=true
	_assert_eq(start_res["ok"], true, "CasePlayer starts synthetic opening")
	_assert_eq(player.is_active(), true, "CasePlayer is active")
	player.runner.step_tick()
	_assert_eq(player.state.bg_id, 0, "CasePlayer executes bg 0")
	_assert_eq(player._bg_rect.texture != null, true, "CasePlayer loads BG texture from ContentStore")
	_assert_eq(player._text_label.text, "Hi", "CasePlayer renders dialogue text")
	_assert_eq(player.runner.get_mode(), ScenarioRunnerScript.RunMode.WAIT_ADVANCE, "Waits for advance")

	# Emulated mouse click from touch must be ignored (no double-advance).
	var emulated_click := InputEventMouseButton.new()
	emulated_click.button_index = MOUSE_BUTTON_LEFT
	emulated_click.pressed = true
	emulated_click.device = InputEvent.DEVICE_ID_EMULATION
	player._on_tap_advance(emulated_click)
	_assert_eq(player.runner.get_mode(), ScenarioRunnerScript.RunMode.WAIT_ADVANCE, "Emulated mouse click ignored")

	# Primary touch press advances cleanly.
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.pressed = true
	player._on_tap_advance(touch)
	player.runner.step_tick()
	player.runner.step_tick()
	player.runner.step_tick()
	_assert_eq(player.runner.get_mode(), ScenarioRunnerScript.RunMode.HALTED, "Touch advances to section 1 halt")

	player.stop()
	_assert_eq(player.is_active(), false, "CasePlayer stops cleanly")
	tree.root.remove_child(player)
	tree.root.remove_child(dialogue_bar)
	tree.root.remove_child(stage_slot)
	player.free()
	dialogue_bar.free()
	stage_slot.free()
	ContentStoreScript.remove_tree_recursive(root)


func test_case_player_save_restore_and_personvanish(tree: SceneTree) -> void:
	var root := "user://test_case_player_save_3"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	var save_dir := root.path_join("saves")
	ContentStoreScript.remove_tree_recursive(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(live.path_join("scripts/raw")))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(live.path_join("assets/bg")))

	var sc := _build_minimal_script_bin([
		[0x1B, 0, 0x31, 3, 2, 0x1C, 0, 0x0B, 1, 128 + 17, 128 + 44, 0x02], # bg 0, personvanish(3,2), show, "Hi", paragraph
		[0x31, 4, 1, 0x15], # personvanish(4,1), halt
	])
	var f_sc := FileAccess.open(live.path_join("scripts/raw/script_01.bin"), FileAccess.WRITE)
	f_sc.store_buffer(sc)
	f_sc.close()
	var img := Image.create(256, 192, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.3, 0.3, 0.7, 1.0))
	var bg_png := img.save_png_to_buffer()
	var f_bg := FileAccess.open(live.path_join("assets/bg/bg_000.png"), FileAccess.WRITE)
	f_bg.store_buffer(bg_png)
	f_bg.close()
	ContentStoreScript.write_manifest(live, {
		"schema_version": ContentStoreScript.SCHEMA_VERSION,
		"importer_version": ContentStoreScript.IMPORTER_VERSION,
		"rom_game_code": "SYNT",
		"rom_version": 0,
		"rom_sha256": "d".repeat(64),
		"files": {
			"scripts/raw/script_01.bin": NdsCodecScript.sha256_bytes(sc),
			"assets/bg/bg_000.png": NdsCodecScript.sha256_bytes(bg_png),
		},
	})

	var SaveServiceScript := preload("res://src/core/saves/save_service.gd")
	var store := ContentStoreScript.new(live, staging)
	var saves := SaveServiceScript.new(save_dir)
	var stage_slot := Control.new()
	var dialogue_bar := Control.new()
	var player := CasePlayerScript.new()
	tree.root.add_child(stage_slot)
	tree.root.add_child(dialogue_bar)
	tree.root.add_child(player)
	player.setup(store, null, stage_slot, dialogue_bar, saves)
	player.start_case1_opening("en", true)
	player.runner.step_tick()
	_assert_eq(player.state.character_visible, true, "personvanish(3) marks character visible")
	_assert_eq(player.quick_save(1)["ok"], true, "Quick save mid-dialogue ok")

	player.advance()
	player.runner.step_tick()
	_assert_eq(player.state.character_visible, false, "personvanish(4) hides character")
	_assert_eq(player.runner.get_mode(), ScenarioRunnerScript.RunMode.HALTED, "Reached halt")

	var lres := player.quick_load(1)
	_assert_eq(lres["ok"], true, "Quick load restores saved state")
	_assert_eq(player.state.section_id, 0, "Restored back to section 0")
	_assert_eq(player.state.character_visible, true, "Restored character_visible=true")
	_assert_eq(player._text_label.text, "Hi", "Restored dialogue text")

	# Verify corrected screen_fade modes (AGYP script_01.bin: 1=in black, 2=out black, 3=in white, 4=out white)
	player._screen_fade(1, 1, 1, 31)
	_assert_eq(player._fade_alpha, 1.0, "fade mode 1 starts black")
	_assert_eq(player._fade_target, 0.0, "fade mode 1 fades IN to transparent")
	player._screen_fade(1, 2, 1, 31)
	_assert_eq(player._fade_alpha, 0.0, "fade mode 2 starts transparent")
	_assert_eq(player._fade_target, 1.0, "fade mode 2 fades OUT to black")
	player._screen_fade(1, 3, 8, 31)
	_assert_eq(player._fade_alpha, 1.0, "fade mode 3 starts white")
	_assert_eq(player._fade_target, 0.0, "fade mode 3 flashes white and fades IN")
	_assert(player._fade_rect.color.r > 0.9, "fade mode 3 is white")

	player.stop()
	tree.root.remove_child(player)
	tree.root.remove_child(dialogue_bar)
	tree.root.remove_child(stage_slot)
	player.free()
	dialogue_bar.free()
	stage_slot.free()
	ContentStoreScript.remove_tree_recursive(root)


static func _build_minimal_script_bin(sections: Array) -> PackedByteArray:
	var header_size := 4 + sections.size() * 4
	var body := PackedByteArray()
	var offsets: Array[int] = []
	for words: Array in sections:
		offsets.append(header_size + body.size())
		for w: int in words:
			body.append(w & 0xFF)
			body.append((w >> 8) & 0xFF)
	var out := PackedByteArray()
	for v: int in [sections.size()]:
		out.append(v & 0xFF); out.append((v >> 8) & 0xFF); out.append((v >> 16) & 0xFF); out.append((v >> 24) & 0xFF)
	for o: int in offsets:
		out.append(o & 0xFF); out.append((o >> 8) & 0xFF); out.append((o >> 16) & 0xFF); out.append((o >> 24) & 0xFF)
	out.append_array(body)
	return out
