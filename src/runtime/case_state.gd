class_name CaseState
extends RefCounted
## Explicit, serializable runtime state for a RePhoenix case session (Phase 3).
## Holds zero Node references so game logic runs headless and serializes cleanly for saves.

const SCHEMA_VERSION := 1

var case_id: String = "case_01"
var locale: String = "en"
var section_id: int = 0
var pc: int = 0

var bg_id: int = 4095 # 4095 = blank/sentinel
var bg_shift: int = 0
var speaker_id: int = 0
var speaker_side: int = 0
var character_id: int = -1
var character_talk_anim: int = 0
var character_idle_anim: int = 0
var character_hflip: int = 0
var character_placement: int = 0
var character_visible: bool = false

var textbox_visible: bool = false
var center_text: bool = false
var text_color: int = 0 # 0=white, 1=red, 2=blue, 3=green
var text_speed_ticks: int = 3 # DS ticks per character (default fallback when speed=255)
var voice_sfx_enabled: bool = true
var typing_sfx_mode: int = 0
var bg_anim_kind: int = 0
var bg_anim_value: int = 0
var bg_blend_mode: int = 0
var bg_blend_layer: int = 0
var bg_blend_alpha: int = 0

var music_id: int = 255 # 255 = stop/none
var music_paused: bool = false
var court_record_hidden: bool = false
var lifebar_visible: bool = false
var life: int = 5
var testimony_return_section: int = -1
var testimony_press_section: int = -1

var evidence_ids: Array[int] = []
var profile_ids: Array[int] = []
var flags: Dictionary = {} # key "type:id" -> int value

var active_text: String = ""
var revealed_chars: int = 0


func set_flag(flag_type: int, flag_id: int, value: int) -> void:
	flags["%d:%d" % [flag_type, flag_id]] = value


func get_flag(flag_type: int, flag_id: int, default_value: int = 0) -> int:
	var key := "%d:%d" % [flag_type, flag_id]
	return int(flags.get(key, default_value))


func add_evidence(item_id: int, is_profile: bool = false) -> void:
	var target := profile_ids if is_profile else evidence_ids
	if not target.has(item_id):
		target.append(item_id)


func clear_textbox() -> void:
	active_text = ""
	revealed_chars = 0


func to_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"case_id": case_id,
		"locale": locale,
		"section_id": section_id,
		"pc": pc,
		"bg_id": bg_id,
		"bg_shift": bg_shift,
		"speaker_id": speaker_id,
		"speaker_side": speaker_side,
		"character_id": character_id,
		"character_talk_anim": character_talk_anim,
		"character_idle_anim": character_idle_anim,
		"character_hflip": character_hflip,
		"character_placement": character_placement,
		"character_visible": character_visible,
		"textbox_visible": textbox_visible,
		"center_text": center_text,
		"text_color": text_color,
		"text_speed_ticks": text_speed_ticks,
		"voice_sfx_enabled": voice_sfx_enabled,
		"typing_sfx_mode": typing_sfx_mode,
		"bg_anim_kind": bg_anim_kind,
		"bg_anim_value": bg_anim_value,
		"bg_blend_mode": bg_blend_mode,
		"bg_blend_layer": bg_blend_layer,
		"bg_blend_alpha": bg_blend_alpha,
		"music_id": music_id,
		"music_paused": music_paused,
		"court_record_hidden": court_record_hidden,
		"lifebar_visible": lifebar_visible,
		"life": life,
		"testimony_return_section": testimony_return_section,
		"testimony_press_section": testimony_press_section,
		"evidence_ids": evidence_ids.duplicate(),
		"profile_ids": profile_ids.duplicate(),
		"flags": flags.duplicate(true),
		"active_text": active_text,
		"revealed_chars": revealed_chars,
	}


func from_dict(data: Dictionary) -> bool:
	if int(data.get("schema_version", 0)) != SCHEMA_VERSION:
		return false
	case_id = str(data.get("case_id", case_id))
	locale = str(data.get("locale", locale))
	section_id = int(data.get("section_id", 0))
	pc = int(data.get("pc", 0))
	bg_id = int(data.get("bg_id", 4095))
	bg_shift = int(data.get("bg_shift", 0))
	speaker_id = int(data.get("speaker_id", 0))
	speaker_side = int(data.get("speaker_side", 0))
	character_id = int(data.get("character_id", -1))
	character_talk_anim = int(data.get("character_talk_anim", 0))
	character_idle_anim = int(data.get("character_idle_anim", 0))
	character_hflip = int(data.get("character_hflip", 0))
	character_placement = int(data.get("character_placement", 0))
	character_visible = bool(data.get("character_visible", false))
	textbox_visible = bool(data.get("textbox_visible", false))
	center_text = bool(data.get("center_text", false))
	text_color = int(data.get("text_color", 0))
	text_speed_ticks = int(data.get("text_speed_ticks", 3))
	voice_sfx_enabled = bool(data.get("voice_sfx_enabled", true))
	typing_sfx_mode = int(data.get("typing_sfx_mode", 0))
	bg_anim_kind = int(data.get("bg_anim_kind", 0))
	bg_anim_value = int(data.get("bg_anim_value", 0))
	bg_blend_mode = int(data.get("bg_blend_mode", 0))
	bg_blend_layer = int(data.get("bg_blend_layer", 0))
	bg_blend_alpha = int(data.get("bg_blend_alpha", 0))
	music_id = int(data.get("music_id", 255))
	music_paused = bool(data.get("music_paused", false))
	court_record_hidden = bool(data.get("court_record_hidden", false))
	lifebar_visible = bool(data.get("lifebar_visible", false))
	life = int(data.get("life", 5))
	testimony_return_section = int(data.get("testimony_return_section", -1))
	testimony_press_section = int(data.get("testimony_press_section", -1))
	evidence_ids.clear()
	for v: Variant in data.get("evidence_ids", []):
		evidence_ids.append(int(v))
	profile_ids.clear()
	for v: Variant in data.get("profile_ids", []):
		profile_ids.append(int(v))
	var f_raw: Variant = data.get("flags", {})
	flags = (f_raw as Dictionary).duplicate(true) if typeof(f_raw) == TYPE_DICTIONARY else {}
	active_text = str(data.get("active_text", ""))
	revealed_chars = int(data.get("revealed_chars", 0))
	return true
