class_name ScenarioRunner
extends RefCounted
## Deterministic DS-tick (~59.8261 Hz) script command executor (Phase 3).
## Headless-testable RefCounted object communicating exclusively via CaseState
## and PresentationPort (ARCHITECTURE.md §3).

const CaseStateScript := preload("res://src/runtime/case_state.gd")
const PresentationPortScript := preload("res://src/runtime/presentation_port.gd")

const DS_TICKS_PER_SECOND := 59.8261
const DEFAULT_SPEED_TICKS := 3
const MAX_INSTANT_STEPS_PER_TICK := 512

enum RunMode {
	IDLE,
	RUNNING,
	WAIT_TICKS,
	STREAMING_TEXT,
	WAIT_ADVANCE,
	WAIT_CHOICE,
	HALTED,
	FINISHED,
}

var state: CaseStateScript
var port: PresentationPortScript

var _sections: Dictionary = {}
var _texts: Dictionary = {}
var _mode: int = RunMode.IDLE
var _wait_ticks_left: int = 0
var _tick_accumulator: float = 0.0
var _char_tick_counter: int = 0
var _pending_choice_targets: Array[int] = []
var _pending_auto_clear: bool = false
var _last_advance_needed_clear: bool = false
var _stop_after_section: int = -1
var _unknown_ops_seen: Dictionary = {}
var _optional_fast_text: bool = false


func _init(case_state: CaseStateScript = null, presentation_port: PresentationPortScript = null) -> void:
	state = case_state if case_state != null else CaseStateScript.new()
	port = presentation_port if presentation_port != null else PresentationPortScript.new()


func load_parsed_script(parsed: Dictionary, start_section: int = 0, stop_after_section: int = -1) -> bool:
	if not bool(parsed.get("ok", false)):
		return false
	_sections = parsed.get("sections", {})
	_texts = parsed.get("texts", {})
	_stop_after_section = stop_after_section
	state.section_id = start_section
	state.pc = 0
	state.clear_textbox()
	_wait_ticks_left = 0
	_tick_accumulator = 0.0
	_char_tick_counter = 0
	_pending_choice_targets.clear()
	_pending_auto_clear = false
	_unknown_ops_seen.clear()
	_mode = RunMode.RUNNING if _sections.has(start_section) else RunMode.FINISHED
	return _mode == RunMode.RUNNING


func set_optional_fast_text(enabled: bool) -> void:
	_optional_fast_text = enabled


func get_mode() -> int:
	return _mode


func get_unknown_ops_seen() -> Array[String]:
	var out: Array[String] = []
	for k: Variant in _unknown_ops_seen.keys():
		out.append(str(k))
	out.sort()
	return out


func get_pending_choices() -> Array[int]:
	return _pending_choice_targets.duplicate()


func restore_from_saved_state(saved_state: CaseStateScript) -> bool:
	if saved_state == null or not _sections.has(saved_state.section_id):
		return false
	state = saved_state
	_wait_ticks_left = 0
	_char_tick_counter = 0
	_pending_choice_targets.clear()
	_pending_auto_clear = false
	_last_advance_needed_clear = false

	# Re-emit semantic visuals/audio so the UI matches the restored state immediately.
	port.show_background(state.bg_id, state.bg_shift)
	if state.character_visible and (state.character_talk_anim > 0 or state.character_idle_anim > 0):
		port.show_person(state.character_id, state.character_placement, state.character_hflip, state.character_talk_anim, state.character_idle_anim)
	else:
		port.hide_person()
	port.set_speaker(state.speaker_id, state.speaker_side)
	port.set_textbox_visible(state.textbox_visible)
	port.set_typing_sfx_mode(state.typing_sfx_mode)
	port.set_bg_blend(state.bg_blend_mode, state.bg_blend_layer, state.bg_blend_alpha)
	if state.bg_anim_kind != 0 or state.bg_anim_value != 0:
		port.set_bg_anim(state.bg_anim_kind, state.bg_anim_value)
	port.set_court_record_hidden(state.court_record_hidden)
	port.set_lifebar_visible(state.lifebar_visible)
	port.play_music(state.music_id, 0)
	if state.music_paused:
		port.pause_music(true)
	if not state.active_text.is_empty():
		var fully_revealed := state.revealed_chars >= state.active_text.length()
		port.set_text_state(state.active_text, state.revealed_chars, state.text_color, state.center_text, fully_revealed)
		_mode = RunMode.WAIT_ADVANCE if fully_revealed else RunMode.STREAMING_TEXT
	else:
		_mode = RunMode.RUNNING
	return true


func update_seconds(delta_sec: float) -> void:
	if _mode in [RunMode.IDLE, RunMode.WAIT_ADVANCE, RunMode.WAIT_CHOICE, RunMode.HALTED, RunMode.FINISHED]:
		return
	_tick_accumulator += maxf(0.0, delta_sec) * DS_TICKS_PER_SECOND
	var steps := int(_tick_accumulator)
	if steps <= 0:
		_pump_commands()
		return
	_tick_accumulator -= float(steps)
	# Clamp bursts to avoid spiral-of-death after pauses/alt-tab.
	var clamped_steps := mini(steps, 12)
	for _i in range(clamped_steps):
		step_tick()
		if _mode in [RunMode.WAIT_ADVANCE, RunMode.WAIT_CHOICE, RunMode.HALTED, RunMode.FINISHED]:
			break


func step_tick() -> void:
	if _mode == RunMode.RUNNING:
		_pump_commands()
		return
	if _mode == RunMode.WAIT_TICKS:
		_wait_ticks_left -= 1
		if _wait_ticks_left <= 0:
			_mode = RunMode.RUNNING
			_pump_commands()
		return
	if _mode == RunMode.STREAMING_TEXT:
		var speed := 0 if _optional_fast_text else state.text_speed_ticks
		if speed <= 0:
			state.revealed_chars = state.active_text.length()
			_emit_text(false)
			_mode = RunMode.RUNNING
			_pump_commands()
			return
		_char_tick_counter += 1
		if _char_tick_counter >= speed:
			_char_tick_counter = 0
			state.revealed_chars = mini(state.revealed_chars + 1, state.active_text.length())
			if state.voice_sfx_enabled and state.revealed_chars <= state.active_text.length():
				var ch := state.active_text[state.revealed_chars - 1]
				if ch != " " and ch != "\n":
					port.play_voice_blip(state.speaker_id)
			_emit_text(false)
			if state.revealed_chars >= state.active_text.length():
				_mode = RunMode.RUNNING
				_pump_commands()


func advance_input() -> bool:
	if _mode == RunMode.STREAMING_TEXT:
		# Reveal current dialogue segment immediately on user tap/confirm.
		state.revealed_chars = state.active_text.length()
		_emit_text(false)
		_mode = RunMode.RUNNING
		_pump_commands()
		return true
	if _mode == RunMode.WAIT_ADVANCE:
		if _last_advance_needed_clear:
			state.clear_textbox()
			_emit_text(false)
		_last_advance_needed_clear = false
		_mode = RunMode.RUNNING
		_pump_commands()
		return true
	return false


func choose_option(index: int) -> bool:
	if _mode != RunMode.WAIT_CHOICE:
		return false
	if index < 0 or index >= _pending_choice_targets.size():
		return false
	var target := _pending_choice_targets[index]
	_pending_choice_targets.clear()
	_jump_to_section(target)
	_pump_commands()
	return true


func _pump_commands() -> void:
	var guard := 0
	while _mode == RunMode.RUNNING and guard < MAX_INSTANT_STEPS_PER_TICK:
		guard += 1
		var cmds_var: Variant = _sections.get(state.section_id, null)
		if typeof(cmds_var) != TYPE_ARRAY:
			_mode = RunMode.FINISHED
			port.section_ended(state.section_id, false)
			return
		var cmds: Array = cmds_var
		if state.pc >= cmds.size():
			var finished_sec := state.section_id
			if _stop_after_section >= 0 and finished_sec >= _stop_after_section:
				_mode = RunMode.FINISHED
				port.section_ended(finished_sec, false)
				return
			# Default progression: advance to next sequential section if available.
			if _sections.has(finished_sec + 1):
				state.section_id = finished_sec + 1
				state.pc = 0
				port.section_ended(finished_sec, false)
				continue
			_mode = RunMode.FINISHED
			port.section_ended(finished_sec, false)
			return

		var cmd: Dictionary = cmds[state.pc]
		state.pc += 1
		_execute_command(cmd)


func _execute_command(cmd: Dictionary) -> void:
	var op := str(cmd.get("op", ""))
	match op:
		"text":
			var tid := str(cmd.get("text_id", ""))
			var seg := str(_texts.get(tid, ""))
			if _pending_auto_clear:
				state.clear_textbox()
				_pending_auto_clear = false
			state.active_text += seg
			if state.text_speed_ticks <= 0 or _optional_fast_text:
				state.revealed_chars = state.active_text.length()
				_emit_text(false)
			else:
				_char_tick_counter = 0
				_emit_text(false)
				_mode = RunMode.STREAMING_TEXT
		"newline":
			state.active_text += "\n"
			state.revealed_chars = mini(state.revealed_chars + 1, state.active_text.length())
			_emit_text(false)
		"paragraph", "nextpage_button":
			_emit_text(true)
			_last_advance_needed_clear = true
			_mode = RunMode.WAIT_ADVANCE
		"pause":
			_emit_text(true)
			_last_advance_needed_clear = false
			_mode = RunMode.WAIT_ADVANCE
		"nextpage_nobutton":
			_pending_auto_clear = true
		"speed":
			var ticks := int(cmd.get("ticks_per_char", DEFAULT_SPEED_TICKS))
			state.text_speed_ticks = DEFAULT_SPEED_TICKS if ticks == 255 else maxi(0, ticks)
		"wait", "wait_noanim":
			var t := int(cmd.get("ticks", 0))
			if t > 0:
				_wait_ticks_left = t
				_mode = RunMode.WAIT_TICKS
		"textcolor":
			state.text_color = int(cmd.get("color", 0))
			_emit_text(false)
		"toggle_center_text":
			state.center_text = bool(cmd.get("centered", false))
			_emit_text(false)
		"togglevoicesfx":
			state.voice_sfx_enabled = bool(cmd.get("enabled", true))
		"hidetextbox":
			state.textbox_visible = not bool(cmd.get("hidden", false))
			port.set_textbox_visible(state.textbox_visible)
		"name":
			state.speaker_id = int(cmd.get("id", 0))
			state.speaker_side = int(cmd.get("side", 0))
			port.set_speaker(state.speaker_id, state.speaker_side)
		"bg":
			state.bg_id = int(cmd.get("id", 4095))
			state.bg_shift = int(cmd.get("shift", 0))
			port.show_background(state.bg_id, state.bg_shift)
		"shift_background":
			port.shift_background(int(cmd.get("direction", 0)), int(cmd.get("speed", 0)))
		"person":
			state.character_id = int(cmd.get("id", 0))
			state.character_placement = int(cmd.get("placement", 0))
			state.character_hflip = int(cmd.get("hflip", 0))
			state.character_talk_anim = int(cmd.get("talk_anim", 0))
			state.character_idle_anim = int(cmd.get("idle_anim", 0))
			state.character_visible = true
			port.show_person(state.character_id, state.character_placement, state.character_hflip, state.character_talk_anim, state.character_idle_anim)
		"hideperson":
			state.character_visible = false
			port.hide_person()
		"personvanish":
			var p_args: Array = cmd.get("args", [])
			var v_mode := int(p_args[0]) if p_args.size() > 0 else 4
			var v_speed := int(p_args[1]) if p_args.size() > 1 else 1
			if v_mode == 3:
				state.character_visible = true
			elif v_mode == 4:
				state.character_visible = false
			port.person_vanish(v_mode, v_speed)
		"animation":
			port.play_animation(int(cmd.get("id", 0)), int(cmd.get("state", 0)))
		"cmd30":
			state.typing_sfx_mode = int(cmd.get("mode", 0))
			port.set_typing_sfx_mode(state.typing_sfx_mode)
		"bganim":
			var ba_args: Array = cmd.get("args", [])
			state.bg_anim_kind = int(cmd.get("kind", ba_args[0] if ba_args.size() > 0 else 0))
			state.bg_anim_value = int(cmd.get("value", ba_args[1] if ba_args.size() > 1 else 0))
			port.set_bg_anim(state.bg_anim_kind, state.bg_anim_value)
		"cmd6B":
			var b_args: Array = cmd.get("args", [])
			state.bg_blend_mode = int(cmd.get("mode", b_args[0] if b_args.size() > 0 else 0))
			state.bg_blend_layer = int(cmd.get("layer", b_args[1] if b_args.size() > 1 else 0))
			state.bg_blend_alpha = int(cmd.get("alpha", b_args[2] if b_args.size() > 2 else 0))
			port.set_bg_blend(state.bg_blend_mode, state.bg_blend_layer, state.bg_blend_alpha)
		"cmd74":
			var u_args: Array = cmd.get("args", [])
			var u_mode := int(cmd.get("mode", u_args[0] if u_args.size() > 0 else 0))
			var u_param := int(cmd.get("param", u_args[1] if u_args.size() > 1 else 0))
			port.set_ui_transition(u_mode, u_param)
		"screen_fade":
			port.screen_fade(int(cmd.get("delay", 0)), int(cmd.get("mode", 0)), int(cmd.get("delta", 0)), int(cmd.get("target", 31)))
		"shake":
			port.screen_shake(int(cmd.get("ticks", 0)), int(cmd.get("intensity", 0)))
		"music":
			state.music_id = int(cmd.get("id", 255))
			state.music_paused = false
			port.play_music(state.music_id, int(cmd.get("fade_ticks", 0)))
		"fademusic":
			port.fade_music(int(cmd.get("id", 255)), int(cmd.get("ticks", 0)))
		"pausemusic":
			state.music_paused = bool(cmd.get("paused", false))
			port.pause_music(state.music_paused)
		"sound":
			port.play_sfx(int(cmd.get("id", 0)), int(cmd.get("play", 1)))
		"flagctl":
			state.set_flag(int(cmd.get("type", 0)), int(cmd.get("id", 0)), int(cmd.get("value", 0)))
		"newevidence":
			var eid := int(cmd.get("id", 0))
			var is_prof := int(cmd.get("is_profile", 0)) != 0
			state.add_evidence(eid, is_prof)
			port.notify_evidence_added(eid, is_prof, int(cmd.get("animate", 0)))
		"showevidence":
			port.show_evidence_popup(int(cmd.get("id", 0)), int(cmd.get("side", 0)))
		"removeevidence":
			port.remove_evidence_popup()
		"hide_court_record_button":
			state.court_record_hidden = bool(cmd.get("hidden", false))
			port.set_court_record_hidden(state.court_record_hidden)
		"show_lifebar":
			state.lifebar_visible = bool(cmd.get("visible", false))
			port.set_lifebar_visible(state.lifebar_visible)
		"testimony_box":
			state.testimony_press_section = int(cmd.get("press_section", -1))
		"return_to_testimony":
			if state.testimony_return_section >= 0:
				_jump_to_section(state.testimony_return_section)
		"jmp", "pagebreak_section":
			_jump_to_section(int(cmd.get("section", 0)))
		"jmp_far":
			var sec := int(cmd.get("section", -1))
			if sec >= 0:
				_jump_to_section(sec)
		"finger_choice_2_args_jmp", "finger_choice_3_args_jmp":
			_pending_choice_targets.clear()
			for t: Variant in cmd.get("targets", []):
				_pending_choice_targets.append(int(t))
			_mode = RunMode.WAIT_CHOICE
			port.present_choices(_pending_choice_targets.duplicate())
		"scenario_end_save":
			port.save_checkpoint_requested()
		"halt":
			_mode = RunMode.HALTED
			port.section_ended(state.section_id, true)
		_:
			# Safe no-op for deferred visual/unknown opcodes (cmdXX, swoosh, bganim, etc.)
			_unknown_ops_seen[op] = true
			port.unknown_command(op, cmd)


func _jump_to_section(target_section: int) -> void:
	if _sections.has(target_section):
		state.section_id = target_section
		state.pc = 0
		_mode = RunMode.RUNNING
	else:
		_mode = RunMode.FINISHED
		port.section_ended(state.section_id, false)


func _emit_text(awaiting_advance: bool) -> void:
	port.set_text_state(state.active_text, state.revealed_chars, state.text_color, state.center_text, awaiting_advance)
