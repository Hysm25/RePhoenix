class_name CasePlayer
extends Node
## Connects headless ScenarioRunner + CaseState to PresentationHost (Unified Stage),
## AudioDirector, localized DS speaker nametags, and SaveService.
## Reads exclusively from ContentStore (never from the ROM).
## Scope (Phase 3): playable Case 1 opening section (sections 0–1, EN or FR).

const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const AudioDirectorScript := preload("res://src/core/audio/audio_director.gd")
const SaveServiceScript := preload("res://src/core/saves/save_service.gd")
const ScriptParserScript := preload("res://src/runtime/script_parser.gd")
const CaseStateScript := preload("res://src/runtime/case_state.gd")
const PresentationPortScript := preload("res://src/runtime/presentation_port.gd")
const ScenarioRunnerScript := preload("res://src/runtime/scenario_runner.gd")
const CharacterStageSpriteScript := preload("res://src/ui/character_stage_sprite.gd")

signal closed

const DS_TICKS_PER_SECOND := 59.8261
const TEXT_COLORS: Array[Color] = [
	Color(1.0, 1.0, 1.0), # 0 white
	Color(1.0, 0.42, 0.42), # 1 red
	Color(0.55, 0.78, 1.0), # 2 blue
	Color(0.52, 0.95, 0.58), # 3 green
]


class StagePort extends PresentationPortScript:
	var owner: CasePlayer

	func _init(p_owner: CasePlayer) -> void:
		owner = p_owner

	func show_background(bg_id: int, shift: int) -> void:
		owner._show_bg(bg_id, shift)

	func shift_background(direction: int, speed: int) -> void:
		owner._shift_background(direction, speed)

	func show_person(_person_id: int, _placement: int, hflip: int, talk_anim: int, idle_anim: int) -> void:
		owner._show_person(talk_anim, idle_anim, hflip != 0)

	func hide_person() -> void:
		owner._hide_person()

	func person_vanish(mode: int, speed: int) -> void:
		owner._person_vanish(mode, speed)

	func play_animation(anim_id: int, state: int) -> void:
		owner._play_overlay_animation(anim_id, state)

	func set_typing_sfx_mode(mode: int) -> void:
		owner._set_typing_sfx_mode(mode)

	func set_bg_anim(kind: int, value: int) -> void:
		owner._set_bg_anim(kind, value)

	func set_bg_blend(mode: int, layer: int, alpha: int) -> void:
		owner._set_bg_blend(mode, layer, alpha)

	func set_ui_transition(_mode: int, _param: int) -> void:
		pass

	func set_speaker(speaker_id: int, _side: int) -> void:
		owner._set_speaker(speaker_id)

	func set_textbox_visible(visible: bool) -> void:
		owner._set_textbox_visible(visible)

	func set_text_state(text: String, revealed_chars: int, color: int, centered: bool, awaiting_advance: bool) -> void:
		owner._set_text_state(text, revealed_chars, color, centered, awaiting_advance)

	func screen_fade(delay_ticks: int, mode: int, delta: int, target: int) -> void:
		owner._screen_fade(delay_ticks, mode, delta, target)

	func screen_shake(ticks: int, intensity: int) -> void:
		owner._screen_shake(ticks, intensity)

	func play_music(music_id: int, _fade_ticks: int) -> void:
		owner._play_music(music_id)

	func fade_music(music_id: int, ticks: int) -> void:
		owner._fade_music(music_id, ticks)

	func pause_music(paused: bool) -> void:
		if owner._audio != null:
			owner._audio.pause_music(paused)

	func play_sfx(sfx_id: int, play: int) -> void:
		if play != 0 and owner._audio != null:
			owner._audio.play_sfx(sfx_id)

	func present_choices(targets: Array) -> void:
		owner._show_choices(targets)

	func section_ended(_section_id: int, halted: bool) -> void:
		if halted or owner.runner.get_mode() == ScenarioRunnerScript.RunMode.FINISHED:
			owner._on_playback_finished()


var runner: ScenarioRunnerScript
var state: CaseStateScript

var _store: ContentStoreScript
var _audio: AudioDirectorScript
var _saves: SaveServiceScript
var _stage_slot: Control
var _dialogue_bar: Control
var _stage_root: Control
var _bg_rect: TextureRect
var _char_sprite: CharacterStageSpriteScript
var _overlay_sprite: CharacterStageSpriteScript
var _fade_rect: ColorRect
var _dialogue_root: PanelContainer
var _speaker_tag: TextureRect
var _speaker_label: Label
var _text_label: Label
var _prompt_label: Label
var _choices_box: HBoxContainer
var _save_btn: Button
var _load_btn: Button
var _close_btn: Button

var _bg_cache: Dictionary = {} # "locale:bg_id" -> Texture2D
var _bg_meta: Dictionary = {} # bg_id -> metadata dict
var _bg_active_atlas: AtlasTexture
var _bg_scroll_pos: Vector2 = Vector2.ZERO
var _bg_scroll_vel: Vector2 = Vector2.ZERO
var _bg_tex_size: Vector2 = Vector2(256, 192)
var _atlas_cache: Dictionary = {} # pair_id -> Texture2D
var _anim_by_id: Dictionary = {} # anim_id -> {pair, frames}
var _char_by_pair: Dictionary = {} # pair_id -> atlas rel path
var _nametag_meta: Dictionary = {}
var _nametag_sheets: Dictionary = {} # locale -> Texture2D
var _defs_loaded: bool = false
var _active: bool = false
var _locale: String = "en"
var _notice_timer: float = 0.0

var _shake_ticks: int = 0
var _shake_intensity: int = 0
var _bg_base_pos: Vector2 = Vector2.ZERO
var _bg_shift_offset: Vector2 = Vector2.ZERO
var _bg_shift_vel: Vector2 = Vector2.ZERO
var _fade_alpha: float = 0.0
var _fade_target: float = 0.0
var _fade_speed: float = 4.0
var _talking_anim: int = 0
var _idle_anim: int = 0
var _char_hflip: bool = false
var _last_showing_talk: bool = false


func setup(
	store: ContentStoreScript,
	audio: AudioDirectorScript,
	stage_slot: Control,
	dialogue_bar: Control,
	save_service: SaveServiceScript = null
) -> void:
	_store = store
	_audio = audio
	_saves = save_service if save_service != null else SaveServiceScript.new()
	_stage_slot = stage_slot
	_dialogue_bar = dialogue_bar
	_build_views()


func start_case1_opening(locale: String = "en", optional_fast_text: bool = false) -> Dictionary:
	if _store == null or not _store.is_content_ready():
		return {"ok": false, "error": "Content store is not ready."}

	_locale = locale
	_ensure_definitions_loaded()
	if _audio != null:
		var sdat_path := _store.get_asset_path("assets/audio/sdat.bin")
		if not sdat_path.is_empty():
			_audio.load_sdat(sdat_path)

	var script_file := "scripts/raw/script_00.bin" if locale == "fr" else "scripts/raw/script_01.bin"
	var script_path := _store.get_asset_path(script_file)
	if script_path.is_empty() or not FileAccess.file_exists(script_path):
		return {"ok": false, "error": "Missing script asset: %s" % script_file}

	var parsed := ScriptParserScript.parse_script_bin(FileAccess.get_file_as_bytes(script_path), "case1_%s" % locale)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": str(parsed.get("error", "Failed to parse script."))}

	state = CaseStateScript.new()
	state.locale = locale
	runner = ScenarioRunnerScript.new(state, StagePort.new(self))
	runner.set_optional_fast_text(optional_fast_text)
	runner.load_parsed_script(parsed, 0, 1) # Sections 0–1 (opening + Defendant Lobby intro)

	_stage_root.visible = true
	_dialogue_root.visible = true
	_bg_rect.texture = null
	_bg_active_atlas = null
	_bg_scroll_pos = Vector2.ZERO
	_bg_scroll_vel = Vector2.ZERO
	_bg_shift_offset = Vector2.ZERO
	_bg_shift_vel = Vector2.ZERO
	_char_sprite.clear_sprite()
	_overlay_sprite.clear_sprite()
	_speaker_tag.visible = false
	_speaker_label.text = ""
	_fade_alpha = 0.0
	_fade_target = 0.0
	_fade_rect.color = Color(0, 0, 0, 0)
	_active = true
	_refresh_save_buttons()
	return {"ok": true, "sections": int(parsed.get("num_sections", 0)), "texts": int(parsed.get("text_count", 0))}


func quick_save(slot: int = 1) -> Dictionary:
	if not _active or state == null or _saves == null:
		return {"ok": false, "error_message": "No active scenario."}
	var label := "Case 1 [%s] sec %d" % [_locale.to_upper(), state.section_id]
	var res := _saves.save_slot(slot, state.to_dict(), label)
	if bool(res.get("ok", false)):
		_flash_notice("Saved slot %d" % slot)
	else:
		_flash_notice(str(res.get("error_message", "Save failed")))
	_refresh_save_buttons()
	return res


func quick_load(slot: int = 1) -> Dictionary:
	if _saves == null or runner == null:
		return {"ok": false, "error_message": "Save service unavailable."}
	var res := _saves.load_slot(slot, true)
	if not bool(res.get("ok", false)):
		_flash_notice(str(res.get("error_message", "Load failed")))
		return res
	var restored := CaseStateScript.new()
	if not restored.from_dict(res["payload"]):
		_flash_notice("Incompatible save data")
		return {"ok": false, "error_message": "Incompatible save data."}
	if not runner.restore_from_saved_state(restored):
		_flash_notice("Could not restore section %d" % restored.section_id)
		return {"ok": false, "error_message": "Could not restore section."}
	state = restored
	_locale = restored.locale
	var msg := "Loaded slot %d (recovered backup)" % slot if bool(res.get("recovered_from_backup", false)) else "Loaded slot %d" % slot
	_flash_notice(msg)
	return {"ok": true, "recovered_from_backup": bool(res.get("recovered_from_backup", false))}


func stop() -> void:
	_active = false
	if _audio != null:
		_audio.stop_music()
	if _stage_root != null:
		_stage_root.visible = false
	if _dialogue_root != null:
		_dialogue_root.visible = false
	if _choices_box != null:
		_clear_choices()


func is_active() -> bool:
	return _active


func advance() -> void:
	if _active and runner != null:
		runner.advance_input()


func _process(delta: float) -> void:
	if not _active or runner == null:
		return
	runner.update_seconds(delta)
	_update_talking_sprite()
	_update_effects(delta)
	if _notice_timer > 0.0:
		_notice_timer -= delta
		if _notice_timer <= 0.0 and runner.get_mode() != ScenarioRunnerScript.RunMode.WAIT_ADVANCE:
			_prompt_label.text = ""


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event.is_action_pressed("rp_advance"):
		advance()
		get_viewport().set_input_as_handled()


func _build_views() -> void:
	if _stage_slot == null or _dialogue_bar == null:
		return

	_stage_root = Control.new()
	_stage_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_root.visible = false
	_stage_root.clip_contents = true
	_stage_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_stage_root.gui_input.connect(_on_tap_advance)
	_stage_slot.add_child(_stage_root)

	_bg_rect = TextureRect.new()
	_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_bg_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_root.add_child(_bg_rect)

	_overlay_sprite = CharacterStageSpriteScript.new()
	_overlay_sprite.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_root.add_child(_overlay_sprite)

	_char_sprite = CharacterStageSpriteScript.new()
	_char_sprite.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_root.add_child(_char_sprite)

	_fade_rect = ColorRect.new()
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0, 0, 0, 0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_root.add_child(_fade_rect)

	_dialogue_root = PanelContainer.new()
	_dialogue_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialogue_root.visible = false
	_dialogue_root.gui_input.connect(_on_tap_advance)
	_dialogue_bar.add_child(_dialogue_root)

	var dm := MarginContainer.new()
	dm.add_theme_constant_override("margin_left", 16)
	dm.add_theme_constant_override("margin_right", 16)
	dm.add_theme_constant_override("margin_top", 8)
	dm.add_theme_constant_override("margin_bottom", 8)
	dm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialogue_root.add_child(dm)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dm.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(top_row)

	_speaker_tag = TextureRect.new()
	_speaker_tag.visible = false
	_speaker_tag.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_speaker_tag.custom_minimum_size = Vector2(96, 26)
	_speaker_tag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_speaker_tag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_speaker_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(_speaker_tag)

	_speaker_label = Label.new()
	_speaker_label.text = ""
	_speaker_label.add_theme_font_size_override("font_size", 15)
	_speaker_label.modulate = Color(0.85, 0.9, 1.0)
	_speaker_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speaker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(_speaker_label)

	_save_btn = Button.new()
	_save_btn.text = "Save"
	_save_btn.custom_minimum_size = Vector2(68, 40)
	_save_btn.focus_mode = Control.FOCUS_NONE
	_save_btn.pressed.connect(func() -> void: quick_save(1))
	top_row.add_child(_save_btn)

	_load_btn = Button.new()
	_load_btn.text = "Load"
	_load_btn.custom_minimum_size = Vector2(68, 40)
	_load_btn.focus_mode = Control.FOCUS_NONE
	_load_btn.pressed.connect(func() -> void: quick_load(1))
	top_row.add_child(_load_btn)

	_close_btn = Button.new()
	_close_btn.text = "Exit"
	_close_btn.custom_minimum_size = Vector2(68, 40)
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.pressed.connect(func() -> void:
		stop()
		closed.emit()
	)
	top_row.add_child(_close_btn)

	_text_label = Label.new()
	_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_label.add_theme_font_size_override("font_size", 20)
	_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_text_label)

	var bottom_row := HBoxContainer.new()
	bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(bottom_row)

	_choices_box = HBoxContainer.new()
	_choices_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_choices_box.add_theme_constant_override("separation", 8)
	_choices_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(_choices_box)

	_prompt_label = Label.new()
	_prompt_label.text = ""
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_prompt_label.add_theme_font_size_override("font_size", 15)
	_prompt_label.modulate = Color(0.95, 0.85, 0.45)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(_prompt_label)


func _on_tap_advance(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and event.index == 0:
		advance()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Ignore mouse events emulated from touch so a single tap never double-advances.
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		advance()
		get_viewport().set_input_as_handled()


func _ensure_definitions_loaded() -> void:
	if _defs_loaded or _store == null:
		return
	_defs_loaded = true
	var bg_meta_path := _store.get_asset_path("definitions/backgrounds.json")
	if not bg_meta_path.is_empty() and FileAccess.file_exists(bg_meta_path):
		var bj := JSON.new()
		if bj.parse(FileAccess.get_file_as_string(bg_meta_path)) == OK and typeof(bj.data) == TYPE_DICTIONARY:
			for entry: Dictionary in bj.data.get("backgrounds", []):
				_bg_meta[int(entry["id"])] = entry

	var c_path := _store.get_asset_path("definitions/characters.json")
	if not c_path.is_empty() and FileAccess.file_exists(c_path):
		var cj := JSON.new()
		if cj.parse(FileAccess.get_file_as_string(c_path)) == OK and typeof(cj.data) == TYPE_DICTIONARY:
			for entry: Dictionary in cj.data.get("characters", []):
				_char_by_pair[int(entry["pair"])] = str(entry["atlas"])

	var a_path := _store.get_asset_path("definitions/animations.json")
	if not a_path.is_empty() and FileAccess.file_exists(a_path):
		var aj := JSON.new()
		if aj.parse(FileAccess.get_file_as_string(a_path)) == OK and typeof(aj.data) == TYPE_DICTIONARY:
			for anim: Dictionary in aj.data.get("animations", []):
				_anim_by_id[int(anim["id"])] = {
					"pair": int(anim["pair"]),
					"frames": anim.get("frames", []),
				}

	var nt_path := _store.get_asset_path("definitions/nametags.json")
	if not nt_path.is_empty() and FileAccess.file_exists(nt_path):
		var nj := JSON.new()
		if nj.parse(FileAccess.get_file_as_string(nt_path)) == OK and typeof(nj.data) == TYPE_DICTIONARY:
			_nametag_meta = nj.data
			var sheets: Dictionary = _nametag_meta.get("sheets", {})
			for lang_key: Variant in sheets.keys():
				var rel := str(sheets[lang_key])
				var p := _store.get_asset_path(rel)
				if not p.is_empty() and FileAccess.file_exists(p):
					var img := Image.load_from_file(ProjectSettings.globalize_path(p))
					if img != null and not img.is_empty():
						_nametag_sheets[str(lang_key)] = ImageTexture.create_from_image(img)


func _show_bg(bg_id: int, shift: int = 0) -> void:
	_bg_shift_offset = Vector2.ZERO
	_bg_shift_vel = Vector2.ZERO
	_bg_scroll_vel = Vector2.ZERO
	_bg_scroll_pos = Vector2.ZERO
	_bg_active_atlas = null
	if bg_id == 4095:
		_bg_rect.texture = null
		return
	var cache_key := "%s:%d" % [_locale, bg_id]
	var tex: Texture2D = _bg_cache.get(cache_key, null)
	if tex == null:
		var rel := ""
		if _bg_meta.has(bg_id):
			var meta: Dictionary = _bg_meta[bg_id]
			if _locale == "en" and meta.has("asset_en"):
				rel = str(meta["asset_en"])
			else:
				rel = str(meta.get("asset", "assets/bg/bg_%03d.png" % bg_id))
		else:
			var en_rel := "assets/bg/bg_%03d_en.png" % bg_id
			var en_path := _store.get_asset_path(en_rel)
			rel = en_rel if (_locale == "en" and not en_path.is_empty() and FileAccess.file_exists(en_path)) else ("assets/bg/bg_%03d.png" % bg_id)
		var path := _store.get_asset_path(rel)
		if not path.is_empty() and FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
				_bg_cache[cache_key] = tex
	if tex == null:
		_bg_rect.texture = null
		return
	_bg_tex_size = Vector2(tex.get_width(), tex.get_height())
	if _bg_tex_size.x > 256.0 or _bg_tex_size.y > 192.0:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		var start_x := maxf(0.0, _bg_tex_size.x - 256.0) if (shift != 0 and _bg_tex_size.x > 256.0) else 0.0
		var start_y := maxf(0.0, _bg_tex_size.y - 192.0) if (shift != 0 and _bg_tex_size.y > 192.0) else 0.0
		_bg_scroll_pos = Vector2(start_x, start_y)
		atlas.region = Rect2(_bg_scroll_pos, Vector2(256.0, 192.0))
		_bg_active_atlas = atlas
		_bg_rect.texture = atlas
	else:
		_bg_rect.texture = tex


func _shift_background(direction: int, speed: int) -> void:
	if _bg_active_atlas != null:
		var ds_speed := maxf(1.0, float(speed)) * DS_TICKS_PER_SECOND * 0.5
		match direction:
			0: # left
				_bg_scroll_vel = Vector2(-ds_speed, 0.0)
			1: # right
				_bg_scroll_vel = Vector2(ds_speed, 0.0)
			2: # up
				_bg_scroll_vel = Vector2(0.0, -ds_speed)
			3: # down
				_bg_scroll_vel = Vector2(0.0, ds_speed)
			_:
				_bg_scroll_vel = Vector2.ZERO
		return
	var mag := maxf(1.0, float(speed)) * DS_TICKS_PER_SECOND * (_stage_root.size.y / 192.0) * 0.25
	match direction:
		0:
			_bg_shift_vel = Vector2(-mag, 0.0)
		1:
			_bg_shift_vel = Vector2(mag, 0.0)
		2:
			_bg_shift_vel = Vector2(0.0, -mag)
		3:
			_bg_shift_vel = Vector2(0.0, mag)
		_:
			_bg_shift_vel = Vector2.ZERO


func _show_person(talk_anim: int, idle_anim: int, hflip: bool) -> void:
	_talking_anim = talk_anim
	_idle_anim = idle_anim
	_char_hflip = hflip
	if talk_anim == 0 and idle_anim == 0:
		_hide_person()
		return
	_last_showing_talk = false
	_char_sprite.modulate.a = 1.0
	_apply_anim_id(_char_sprite, idle_anim if idle_anim > 0 else talk_anim, hflip)


func _hide_person() -> void:
	_talking_anim = 0
	_idle_anim = 0
	_char_sprite.clear_sprite()


func _person_vanish(mode: int, speed: int) -> void:
	if mode == 3:
		_char_sprite.start_vanish(true, speed)
	elif mode == 4:
		_char_sprite.start_vanish(false, speed)


func _play_overlay_animation(_anim_id: int, state_flag: int) -> void:
	# cmd 0x2F animation IDs belong to a separate overlay effect table, NOT
	# CharExtractor's character sprite table (e.g. char anim 60/61 is Mia/Maya).
	# Clear overlay on state_flag==0; keep ignored until overlay extractor exists.
	if state_flag == 0:
		_overlay_sprite.clear_sprite()


func _set_typing_sfx_mode(_mode: int) -> void:
	# Tracked on CaseState for future distinct typewriter/male/female blips.
	pass


func _set_bg_anim(kind: int, value: int) -> void:
	# cmd 0x69 bganim values (e.g. 98, 625/626/627) are NOT character animation
	# table IDs; never feed them to _apply_anim_id(_overlay_sprite).
	if kind == 0 and value == 0x1000:
		_overlay_sprite.clear_sprite()


func _set_bg_blend(mode: int, _layer: int, alpha: int) -> void:
	# Apply blend tint/alpha hint cleanly when cmd6B precedes bganim.
	var norm_alpha := clampf(float(alpha) / 31.0, 0.0, 1.0)
	if mode == 0 and alpha == 0:
		_fade_target = 0.0
	elif mode == 1 or mode == 4:
		_fade_alpha = norm_alpha * 0.35
		_fade_target = 0.0
		_fade_rect.color = Color(1, 1, 1, _fade_alpha) if mode == 4 else Color(0, 0, 0, _fade_alpha)


func _update_talking_sprite() -> void:
	if _talking_anim <= 0 or _talking_anim == _idle_anim:
		return
	var is_talking := runner.get_mode() == ScenarioRunnerScript.RunMode.STREAMING_TEXT
	if is_talking != _last_showing_talk:
		_last_showing_talk = is_talking
		_apply_anim_id(_char_sprite, _talking_anim if is_talking else _idle_anim, _char_hflip)


func _apply_anim_id(target: CharacterStageSpriteScript, anim_id: int, hflip: bool) -> void:
	if anim_id <= 0 or not _anim_by_id.has(anim_id):
		target.clear_sprite()
		return
	var info: Dictionary = _anim_by_id[anim_id]
	var tex := _load_atlas(int(info["pair"]))
	if tex != null:
		target.set_animation(tex, info["frames"], hflip)


func _load_atlas(pair_id: int) -> Texture2D:
	if _atlas_cache.has(pair_id):
		return _atlas_cache[pair_id]
	if not _char_by_pair.has(pair_id):
		return null
	var rel := str(_char_by_pair[pair_id])
	var path := _store.get_asset_path(rel)
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_atlas_cache[pair_id] = tex
	return tex


func _set_speaker(speaker_id: int) -> void:
	if speaker_id <= 0:
		_speaker_tag.visible = false
		_speaker_label.text = ""
		return
	var sheet: Texture2D = _nametag_sheets.get(_locale, _nametag_sheets.get("en", null))
	var tag_count := int(_nametag_meta.get("tag_count", 0))
	if sheet != null and speaker_id <= tag_count:
		var tw := int(_nametag_meta.get("tag_width", 48))
		var th := int(_nametag_meta.get("tag_height", 13))
		var cols := maxi(1, int(_nametag_meta.get("atlas_cols", 5)))
		var idx := speaker_id - int(_nametag_meta.get("id_offset", 1))
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.region = Rect2((idx % cols) * tw, (idx / cols) * th, tw, th)
		_speaker_tag.texture = atlas
		_speaker_tag.visible = true
		_speaker_label.text = ""
	else:
		_speaker_tag.visible = false
		_speaker_label.text = "Speaker #%d" % speaker_id


func _set_textbox_visible(visible: bool) -> void:
	_text_label.visible = visible
	_speaker_tag.visible = visible and _speaker_tag.texture != null and state != null and state.speaker_id > 0
	_speaker_label.visible = visible
	_prompt_label.visible = visible


func _set_text_state(text: String, revealed_chars: int, color: int, centered: bool, awaiting_advance: bool) -> void:
	_text_label.text = text.substr(0, revealed_chars)
	_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	var c_idx := clampi(color, 0, TEXT_COLORS.size() - 1)
	_text_label.add_theme_color_override("font_color", TEXT_COLORS[c_idx])
	if _notice_timer <= 0.0:
		_prompt_label.text = "▼" if awaiting_advance else ""


func _screen_fade(delay_ticks: int, mode: int, delta: int, target: int) -> void:
	# Verified from AGYP script_01.bin:
	#   mode 1 = fade IN from black (alpha target -> 0)
	#   mode 2 = fade OUT to black  (alpha 0 -> target)
	#   mode 3 = fade IN from white (flash: alpha target -> 0)
	#   mode 4 = fade OUT to white  (alpha 0 -> target)
	var is_white := mode == 3 or mode == 4
	var rgb := Color(1, 1, 1) if is_white else Color(0, 0, 0)
	var target_norm := clampf(float(target) / 31.0, 0.0, 1.0)
	if mode == 2 or mode == 4:
		_fade_alpha = 0.0
		_fade_target = target_norm
	else:
		_fade_alpha = target_norm
		_fade_target = 0.0
	_fade_rect.color = Color(rgb.r, rgb.g, rgb.b, _fade_alpha)
	var step_per_tick := float(maxi(1, delta)) / 31.0
	_fade_speed = step_per_tick * (DS_TICKS_PER_SECOND / maxf(1.0, float(delay_ticks)))


func _screen_shake(ticks: int, intensity: int) -> void:
	_shake_ticks = maxi(_shake_ticks, ticks)
	_shake_intensity = maxi(2, intensity * 2 + 2)


func _update_effects(delta: float) -> void:
	if absf(_fade_alpha - _fade_target) > 0.005:
		_fade_alpha = move_toward(_fade_alpha, _fade_target, _fade_speed * delta)
		var c := _fade_rect.color
		_fade_rect.color = Color(c.r, c.g, c.b, _fade_alpha)
	elif _fade_alpha != _fade_target:
		_fade_alpha = _fade_target
		var c := _fade_rect.color
		_fade_rect.color = Color(c.r, c.g, c.b, _fade_alpha)
	if _bg_active_atlas != null and _bg_scroll_vel != Vector2.ZERO:
		_bg_scroll_pos += _bg_scroll_vel * delta
		_bg_scroll_pos.x = clampf(_bg_scroll_pos.x, 0.0, maxf(0.0, _bg_tex_size.x - 256.0))
		_bg_scroll_pos.y = clampf(_bg_scroll_pos.y, 0.0, maxf(0.0, _bg_tex_size.y - 192.0))
		_bg_active_atlas.region = Rect2(_bg_scroll_pos, Vector2(256.0, 192.0))
	if _bg_shift_vel != Vector2.ZERO:
		var max_shift := _stage_root.size.y * 0.12
		_bg_shift_offset += _bg_shift_vel * delta
		_bg_shift_offset.x = clampf(_bg_shift_offset.x, -max_shift, max_shift)
		_bg_shift_offset.y = clampf(_bg_shift_offset.y, -max_shift, max_shift)
	var shake_off := Vector2.ZERO
	if _shake_ticks > 0:
		_shake_ticks -= 1
		var decay := clampf(float(_shake_ticks) / 15.0, 0.25, 1.0)
		var amp := float(_shake_intensity) * decay
		shake_off = Vector2(randf_range(-amp, amp), randf_range(-amp, amp))
	_bg_rect.position = _bg_base_pos + _bg_shift_offset + shake_off
	_char_sprite.position = shake_off
	_overlay_sprite.position = shake_off


func _play_music(music_id: int) -> void:
	if _audio != null:
		_audio.play_music(music_id)


func _fade_music(music_id: int, ticks: int) -> void:
	if _audio != null:
		_audio.fade_music(ticks, music_id == 0 or music_id == 255)


func _show_choices(targets: Array) -> void:
	_clear_choices()
	for i in range(targets.size()):
		var btn := Button.new()
		btn.text = "Option %d" % (i + 1)
		btn.custom_minimum_size = Vector2(110, 42)
		btn.pressed.connect(func() -> void:
			_clear_choices()
			runner.choose_option(i)
		)
		_choices_box.add_child(btn)


func _clear_choices() -> void:
	for child: Node in _choices_box.get_children():
		child.queue_free()


func _refresh_save_buttons() -> void:
	if _load_btn != null and _saves != null:
		_load_btn.disabled = not _saves.has_slot(1)


func _flash_notice(msg: String) -> void:
	if _prompt_label != null:
		_prompt_label.text = msg
		_notice_timer = 2.0


func _on_playback_finished() -> void:
	_prompt_label.text = "End of Phase 3 opening demo — press Exit"
