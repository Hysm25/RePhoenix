class_name ScriptParser
extends RefCounted
## Pure GDScript parser & normalizer for PWAA EU (En/Fr) decompressed script binaries.
## Separates deterministic logic commands from localized text tables (ARCHITECTURE.md §3–4).
## Uses the exact opcode argument counts and US/EU charset verified from AGYP script_00/01.bin.

const OPCODE_NAMES: PackedStringArray = [
	# 0x00..0x0F
	"section_setup", "newline", "paragraph", "textcolor", "pause", "music", "sound", "fullscreen_text",
	"finger_choice_2_args_jmp", "finger_choice_3_args_jmp", "pagebreak_section", "speed", "wait", "section_end", "name", "testimony_box",
	# 0x10..0x1F
	"flagctl", "evidence_window_plain", "screen_fade", "showevidence", "removeevidence", "halt", "scenario_end_save", "newevidence",
	"newevidence_noanim", "cmd19", "swoosh", "bg", "hidetextbox", "shift_background", "person", "hideperson",
	# 0x20..0x2F
	"cmd20", "evidence_window_lifebar", "fademusic", "pausemusic", "reset", "cmd25", "hide_court_record_button", "shake",
	"testemony_animation", "return_to_testimony", "cmd2A", "cmd2B", "jmp", "nextpage_button", "nextpage_nobutton", "animation",
	# 0x30..0x3F
	"cmd30", "personvanish", "cmd32", "setmovelocations", "fadetoblack", "jmp_conditional", "jmp_far", "cmd37",
	"cmd38", "littlesprite", "cmd3A", "cmd3B", "cmd3C", "cmd3D", "cmd3E", "cmd3F",
	# 0x40..0x4F
	"cmd40", "cmd41", "togglevoicesfx", "show_lifebar", "guilty", "cmd45", "bgtile", "cmd47",
	"cmd48", "wingame", "cmd4A", "cmd4B", "cmd4C", "cmd4D", "wait_noanim", "cmd4F",
	# 0x50..0x5F
	"cmd50", "cmd51", "cmd52", "cmd53", "lifebarset", "cmd55", "cmd56", "psychoblock",
	"cmd58", "cmd59", "cmd5A", "cmd5B", "cmd5C", "toggle_center_text", "cmd5E", "cmd5F",
	# 0x60..0x6F
	"psychelock_itemchallenge", "cmd61", "cmd62", "cmd63", "cmd64", "cmd65", "cmd66", "cmd67",
	"cmd68", "bganim", "switchscript", "cmd6B", "cmd6C", "cmd6D", "cmd6E", "cmd6F",
	# 0x70..0x7F
	"cmd70", "cmd71", "cmd72", "cmd73", "cmd74", "cmd75", "cmd76", "cmd77",
	"cmd78", "cmd79", "jmp_far_nolife", "cmd7B", "cmd7C", "cmd7D", "cmd7E", "cmd7F",
]

const OPCODE_ARG_COUNTS: PackedInt32Array = [
	# 0x00..0x0F (PWAA NDS counts; 0x06=2, 0x0F=2)
	0, 0, 0, 1, 0, 2, 2, 0, 2, 3, 1, 1, 1, 0, 1, 2,
	# 0x10..0x1F
	1, 0, 3, 1, 0, 0, 0, 1, 1, 2, 4, 1, 1, 1, 3, 0,
	# 0x20..0x2F
	1, 0, 2, 2, 0, 1, 1, 2, 1, 1, 3, 0, 1, 0, 0, 2,
	# 0x30..0x3F
	1, 2, 2, 5, 1, 2, 1, 2, 1, 1, 3, 2, 1, 1, 1, 0,
	# 0x40..0x4F
	0, 0, 1, 1, 1, 0, 1, 2, 2, 0, 1, 1, 0, 2, 1, 7,
	# 0x50..0x5F
	1, 2, 1, 0, 2, 2, 2, 1, 0, 1, 1, 2, 3, 1, 1, 3,
	# 0x60..0x6F
	4, 3, 0, 0, 1, 2, 3, 0, 0, 2, 1, 3, 1, 1, 1, 1,
	# 0x70..0x7F
	3, 3, 0, 0, 2, 4, 2, 2, 1, 0, 1, 2, 0, 0, 0, 0,
]

static var _charset_map: Dictionary = {}


static func parse_script_bin(raw: PackedByteArray, script_id: String = "script") -> Dictionary:
	_ensure_charset()
	if raw.size() < 8:
		return {"ok": false, "error": "Script binary too small.", "sections": {}, "texts": {}}

	var raw_count := _read_u32_le(raw, 0)
	if raw_count <= 0 or 4 + raw_count * 4 > raw.size():
		return {"ok": false, "error": "Invalid section count %d." % raw_count, "sections": {}, "texts": {}}

	var raw_offsets := PackedInt32Array()
	raw_offsets.resize(raw_count)
	for i in range(raw_count):
		raw_offsets[i] = _read_u32_le(raw, 4 + i * 4)

	var body_start := raw_offsets[0]
	if body_start < 4 + raw_count * 4 or body_start >= raw.size() or ((raw.size() - body_start) & 1) != 0:
		return {"ok": false, "error": "Invalid script body offset 0x%X." % body_start, "sections": {}, "texts": {}}

	var total_words := (raw.size() - body_start) >> 1
	var words := PackedInt32Array()
	words.resize(total_words)
	for i in range(total_words):
		var o := body_start + (i << 1)
		words[i] = raw[o] | (raw[o + 1] << 8)

	# Pass 1: find the earliest jumplut index referenced by cmd35/cmd36/cmd78/cmd7A.
	var first_special_idx := raw_count
	var wi := 0
	while wi < total_words:
		var tok := words[wi]
		if tok >= 0x80:
			wi += 1
			continue
		var arg_count := OPCODE_ARG_COUNTS[tok]
		if tok == 0x35 and wi + 2 < total_words:
			var flag_arg := words[wi + 1]
			var target_arg := words[wi + 2]
			if (flag_arg & 0x80) != 0 and target_arg > 0 and target_arg < raw_count:
				if target_arg < first_special_idx:
					first_special_idx = target_arg
		elif (tok == 0x36 or tok == 0x78 or tok == 0x7A) and wi + 1 < total_words:
			var target_idx := words[wi + 1]
			if target_idx > 0 and target_idx < raw_count and target_idx < first_special_idx:
				first_special_idx = target_idx
		wi += 1 + arg_count

	var num_sections := first_special_idx
	var section_word_starts := PackedInt32Array()
	section_word_starts.resize(num_sections)
	for i in range(num_sections):
		section_word_starts[i] = (raw_offsets[i] - body_start) >> 1

	var jumplut: Array[Dictionary] = []
	for i in range(first_special_idx, raw_count):
		var packed := raw_offsets[i]
		jumplut.append({
			"section": packed & 0xFFFF,
			"word_offset": ((packed >> 16) & 0xFFFF) >> 1,
		})

	# Pass 2: normalize each section into command dictionaries + separated text table.
	var sections: Dictionary = {}
	var texts: Dictionary = {}
	var text_counter := 0
	var total_commands := 0

	for sec_idx in range(num_sections):
		var s_start := section_word_starts[sec_idx]
		var s_end := section_word_starts[sec_idx + 1] if sec_idx + 1 < num_sections else total_words
		if s_start < 0 or s_end > total_words or s_start > s_end:
			return {"ok": false, "error": "Section %d bounds invalid (%d..%d)." % [sec_idx, s_start, s_end], "sections": {}, "texts": {}}

		var cmds: Array[Dictionary] = []
		var pos := s_start
		while pos < s_end:
			var tok := words[pos]
			if tok >= 0x80:
				var sb := ""
				while pos < s_end and words[pos] >= 0x80:
					sb += _decode_char(words[pos] - 128)
					pos += 1
				if not sb.is_empty():
					text_counter += 1
					var text_id := "%s.t%04d" % [script_id, text_counter]
					texts[text_id] = sb
					cmds.append({"op": "text", "text_id": text_id})
					total_commands += 1
				continue

			var op_name := OPCODE_NAMES[tok]
			var arg_count := OPCODE_ARG_COUNTS[tok]
			var args := PackedInt32Array()
			for a in range(arg_count):
				if pos + 1 + a < s_end:
					args.append(words[pos + 1 + a])
				else:
					args.append(0)
			pos += 1 + arg_count

			var cmd := _normalize_command(tok, op_name, args, num_sections, jumplut)
			if not cmd.is_empty():
				cmds.append(cmd)
				total_commands += 1

		sections[sec_idx] = cmds

	return {
		"ok": true,
		"script_id": script_id,
		"num_sections": num_sections,
		"num_jumplut": jumplut.size(),
		"total_commands": total_commands,
		"text_count": texts.size(),
		"jumplut": jumplut,
		"sections": sections,
		"texts": texts,
	}


static func _normalize_command(
	tok: int,
	op_name: String,
	args: PackedInt32Array,
	num_sections: int,
	jumplut: Array[Dictionary]
) -> Dictionary:
	match tok:
		0x00, 0x0D: # section_setup, section_end (structural markers)
			return {}
		0x03: # textcolor
			return {"op": op_name, "color": args[0]}
		0x05: # music
			return {"op": op_name, "id": args[0], "fade_ticks": args[1]}
		0x06: # sound
			return {"op": op_name, "id": args[0], "play": args[1]}
		0x08: # finger_choice_2_args_jmp
			return {"op": op_name, "targets": [maxi(0, args[0] - 128), maxi(0, args[1] - 128)]}
		0x09: # finger_choice_3_args_jmp
			return {"op": op_name, "targets": [maxi(0, args[0] - 128), maxi(0, args[1] - 128), maxi(0, args[2] - 128)]}
		0x0A, 0x2C: # pagebreak_section, jmp
			return {"op": op_name, "section": maxi(0, args[0] - 128)}
		0x0B: # speed
			return {"op": op_name, "ticks_per_char": args[0]}
		0x0C, 0x4E: # wait, wait_noanim
			return {"op": op_name, "ticks": args[0]}
		0x0E: # name
			return {"op": op_name, "id": args[0] >> 8, "side": args[0] & 0x0F}
		0x0F: # testimony_box
			var press_sec := args[0] - 128 if args[0] >= 128 else args[0]
			return {"op": op_name, "press_section": press_sec, "hide_textbox": args[1]}
		0x10: # flagctl
			return {"op": op_name, "type": (args[0] & 0x7F00) >> 8, "id": args[0] & 0xFF, "value": args[0] >> 15}
		0x12: # screen_fade
			return {"op": op_name, "delay": args[0] & 0xFF, "mode": args[0] >> 8, "delta": args[1], "target": args[2]}
		0x13: # showevidence
			return {"op": op_name, "id": args[0] & 0xFF, "side": args[0] >> 8}
		0x17: # newevidence
			return {"op": op_name, "id": args[0] & 0x3FFF, "animate": (args[0] >> 14) & 1, "is_profile": (args[0] >> 15) & 1}
		0x1B: # bg
			return {"op": op_name, "id": args[0] & 0x7FFF, "shift": args[0] >> 15}
		0x1C: # hidetextbox
			return {"op": op_name, "hidden": args[0] != 0}
		0x1D: # shift_background
			return {"op": op_name, "direction": args[0] >> 8, "speed": args[0] & 0xFF}
		0x1E: # person
			return {
				"op": op_name,
				"id": args[0] & 0x1FFF,
				"hflip": (args[0] >> 13) & 1,
				"placement": args[0] >> 14,
				"talk_anim": args[1],
				"idle_anim": args[2],
			}
		0x22: # fademusic
			return {"op": op_name, "id": args[0], "ticks": args[1]}
		0x23: # pausemusic
			return {"op": op_name, "arg": args[0], "paused": args[1] != 0}
		0x26: # hide_court_record_button
			return {"op": op_name, "hidden": args[0] != 0}
		0x27: # shake
			return {"op": op_name, "ticks": args[0], "intensity": args[1]}
		0x29: # return_to_testimony
			return {"op": op_name, "arg": args[0]}
		0x2F: # animation
			return {"op": op_name, "id": args[0], "state": args[1]}
		0x30: # cmd30 (typing/voice SFX mode: e.g. 2 = typewriter/date stamp)
			return {"op": op_name, "mode": args[0]}
		0x36, 0x78, 0x7A: # jmp_far / cmd78 / jmp_far_nolife
			var sp_idx := args[0] - num_sections
			if sp_idx >= 0 and sp_idx < jumplut.size():
				var entry: Dictionary = jumplut[sp_idx]
				return {"op": op_name, "section": int(entry["section"]), "word_offset": int(entry["word_offset"])}
			return {"op": op_name, "section": -1, "raw_index": args[0]}
		0x42: # togglevoicesfx
			return {"op": op_name, "enabled": args[0] == 0}
		0x43: # show_lifebar
			return {"op": op_name, "visible": args[0] != 0}
		0x5D: # toggle_center_text
			return {"op": op_name, "centered": args[0] != 0}
		0x69: # bganim (background animation / control flag)
			return {"op": op_name, "kind": args[0], "value": args[1]}
		0x6B: # cmd6B (background blend/fade state preceding bganim)
			return {"op": op_name, "mode": args[0], "layer": args[1], "alpha": args[2]}
		0x74: # cmd74 (UI/sub-screen transition mode)
			return {"op": op_name, "mode": args[0], "param": args[1]}
		_:
			var plain_args: Array[int] = []
			for a in args:
				plain_args.append(a)
			return {"op": op_name, "args": plain_args}


static func _decode_char(code: int) -> String:
	if _charset_map.has(code):
		return str(_charset_map[code])
	return "{%05d}" % code


static func _read_u32_le(data: PackedByteArray, off: int) -> int:
	return data[off] | (data[off + 1] << 8) | (data[off + 2] << 16) | (data[off + 3] << 24)


static func _ensure_charset() -> void:
	if not _charset_map.is_empty():
		return
	# Shared charset (token - 128)
	var shared_ascii := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!?"
	for i in range(shared_ascii.length()):
		_charset_map[i] = shared_ascii[i]
	var shared_160: Array[String] = [
		"", ".", "☞", "｢", "｣", "(", ")", "『", "』", "‟", "”", "▼", "▲", ":", "、", ",",
		"+", "/", "*", "'", "-", "･", "｡", "%", "‥", "~", "«", "»", "&", "☆", "♪", " ",
	]
	for i in range(shared_160.size()):
		if not shared_160[i].is_empty():
			_charset_map[0xE0 + i] = shared_160[i] # 0x160 - 0x80 = 0xE0

	# US/EU extended Latin & punctuation (0xC0..0x15F minus 0x80)
	var eu_c0: Array[String] = [
		"É", "À", "È", "Ù", "Â", "Ê", "Î", "Ô", "Û", "Ë", "Ï", "Ü", "Ç", "Œ", "é", "à",
		"è", "ù", "â", "ê", "î", "ô", "û", "ë", "ï", "ü", "ç", "œ", "°", "€", ";", "á",
		"ä", "å", "æ", "﹚", "ö", "ø", "ß", "ÿ", "Ä", "Å", "Æ", "﹙", "Ö", "Ø", "ì", "ò",
		"Ì", "Ò", "í", "ñ", "ó", "ú", "Á", "Í", "Ñ", "Ó", "Ú", "¿", "¡", "", "", "",
	]
	for i in range(eu_c0.size()):
		if not eu_c0[i].is_empty():
			_charset_map[0x40 + i] = eu_c0[i]

	var eu_110: Array[String] = ["➀", "➁", "※", "⚫", "☉", "♢", "…", "!", ".", "?", ",", "´", "ᵃ"]
	for i in range(eu_110.size()):
		_charset_map[0x90 + i] = eu_110[i]

	var eu_150: Array[String] = ["-", "\"", "[", "]", "$", "#", ">", "<", "=", "˽", " "]
	for i in range(eu_150.size()):
		_charset_map[0xD0 + i] = eu_150[i]

	# Verified PWAA EU (AGYP) inline punctuation glyphs beyond 0x1FF.
	_charset_map[384] = "-"
	_charset_map[385] = "\""
	_charset_map[386] = "'"
