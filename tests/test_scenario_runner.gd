extends RefCounted
## Synthetic headless unit tests for CaseState, PresentationPort, and ScenarioRunner.
## Contains zero copyrighted ROM data.

const CaseStateScript := preload("res://src/runtime/case_state.gd")
const PresentationPortScript := preload("res://src/runtime/presentation_port.gd")
const ScenarioRunnerScript := preload("res://src/runtime/scenario_runner.gd")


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
				{"op": "cmd6B", "args": [1, 0, 31]},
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
	_assert_eq(runner.get_unknown_ops_seen(), ["cmd6B"], "Unknown op recorded safely")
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
