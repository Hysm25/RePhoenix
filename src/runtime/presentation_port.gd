class_name PresentationPort
extends RefCounted
## Semantic effects interface between headless ScenarioRunner and UI/Audio hosts.
## Override methods in a UI adapter or record calls in a headless test double.


func show_background(_bg_id: int, _shift: int) -> void:
	pass


func shift_background(_direction: int, _speed: int) -> void:
	pass


func show_person(_person_id: int, _placement: int, _hflip: int, _talk_anim: int, _idle_anim: int) -> void:
	pass


func hide_person() -> void:
	pass


func person_vanish(_mode: int, _speed: int) -> void:
	pass


func play_animation(_anim_id: int, _state: int) -> void:
	pass


func set_speaker(_speaker_id: int, _side: int) -> void:
	pass


func set_textbox_visible(_visible: bool) -> void:
	pass


func set_text_state(_text: String, _revealed_chars: int, _color: int, _centered: bool, _awaiting_advance: bool) -> void:
	pass


func screen_fade(_delay_ticks: int, _mode: int, _delta: int, _target: int) -> void:
	pass


func screen_shake(_ticks: int, _intensity: int) -> void:
	pass


func play_music(_music_id: int, _fade_ticks: int) -> void:
	pass


func fade_music(_music_id: int, _ticks: int) -> void:
	pass


func pause_music(_paused: bool) -> void:
	pass


func play_sfx(_sfx_id: int, _play: int) -> void:
	pass


func play_voice_blip(_speaker_id: int) -> void:
	pass


func set_typing_sfx_mode(_mode: int) -> void:
	pass


func set_bg_anim(_kind: int, _value: int) -> void:
	pass


func set_bg_blend(_mode: int, _layer: int, _alpha: int) -> void:
	pass


func set_ui_transition(_mode: int, _param: int) -> void:
	pass


func show_evidence_popup(_evidence_id: int, _side: int) -> void:
	pass


func remove_evidence_popup() -> void:
	pass


func notify_evidence_added(_evidence_id: int, _is_profile: bool, _animate: int) -> void:
	pass


func set_court_record_hidden(_hidden: bool) -> void:
	pass


func set_lifebar_visible(_visible: bool) -> void:
	pass


func present_choices(_targets: Array) -> void:
	pass


func section_ended(_section_id: int, _halted: bool) -> void:
	pass


func save_checkpoint_requested() -> void:
	pass


func unknown_command(_op_name: String, _cmd: Dictionary) -> void:
	pass
