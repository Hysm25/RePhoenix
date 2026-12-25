extends RefCounted
## Synthetic unit tests for ScriptParser (Phase 3 Milestone 1).
## Contains zero copyrighted ROM data.

const ScriptParserScript := preload("res://src/runtime/script_parser.gd")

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


func test_parse_synthetic_script_and_text_separation(_tree: SceneTree) -> void:
	# 2 sections:
	# sec 0: bg(33, 0), speed(5), "Hi!", wait(15), nextpage_nobutton
	# sec 1: music(23, 0), name(2, left=0), textcolor(3), "OK", paragraph
	var sec0: Array[int] = [0x1B, 33, 0x0B, 5, 128 + 17, 128 + 44, 128 + 62, 0x0C, 15, 0x2E] # 'H'=17, 'i'=44, '!'=62
	var sec1: Array[int] = [0x05, 23, 0, 0x0E, (2 << 8) | 0, 0x03, 3, 128 + 24, 128 + 20, 0x02] # 'O'=24, 'K'=20
	var raw := _build_script_bin([sec0, sec1])

	var res := ScriptParserScript.parse_script_bin(raw, "synth_en")
	_assert_eq(res["ok"], true, "Synthetic script parsed ok")
	_assert_eq(res["num_sections"], 2, "Section count")
	_assert_eq(res["text_count"], 2, "Separated text count")

	var cmds0: Array = res["sections"][0]
	_assert_eq(cmds0[0]["op"], "bg", "First op is bg")
	_assert_eq(cmds0[0]["id"], 33, "BG id")
	_assert_eq(cmds0[2]["op"], "text", "Third op is text")
	var tid0 := str(cmds0[2]["text_id"])
	_assert_eq(res["texts"][tid0], "Hi!", "Decoded text string matches")
	_assert_eq(cmds0[3]["ticks"], 15, "Wait ticks")

	var cmds1: Array = res["sections"][1]
	_assert_eq(cmds1[0]["op"], "music", "Music op")
	_assert_eq(cmds1[0]["id"], 23, "Music id")
	_assert_eq(cmds1[1]["id"], 2, "Speaker id decoded from upper byte")
	_assert_eq(cmds1[2]["color"], 3, "Text color green")
	_assert_eq(res["texts"][str(cmds1[3]["text_id"])], "OK", "Second text decoded")


func test_parse_rejects_malformed_and_preserves_unknown_cmds(_tree: SceneTree) -> void:
	_assert_eq(ScriptParserScript.parse_script_bin(PackedByteArray([1, 2]))["ok"], false, "Reject tiny script")

	# Normalized cmd6B (3 args) + truly unknown cmd75 (4 args) preserved safely
	var sec0: Array[int] = [0x6B, 1, 2, 31, 0x75, 10, 20, 30, 40, 0x0D]
	var raw := _build_script_bin([sec0])
	var res := ScriptParserScript.parse_script_bin(raw, "unk")
	_assert_eq(res["ok"], true, "Script with unknown cmd parsed")
	var cmds: Array = res["sections"][0]
	_assert_eq(cmds.size(), 2, "section_end stripped, cmd6B and cmd75 kept")
	_assert_eq(cmds[0]["op"], "cmd6B", "cmd6B op preserved")
	_assert_eq(cmds[0]["mode"], 1, "cmd6B mode decoded")
	_assert_eq(cmds[0]["layer"], 2, "cmd6B layer decoded")
	_assert_eq(cmds[0]["alpha"], 31, "cmd6B alpha decoded")
	_assert_eq(cmds[1]["op"], "cmd75", "Unknown op preserved")
	_assert_eq(cmds[1]["args"], [10, 20, 30, 40], "Unknown op args preserved")


static func _build_script_bin(sections: Array) -> PackedByteArray:
	var header_size := 4 + sections.size() * 4
	var body := PackedByteArray()
	var offsets: Array[int] = []
	for words: Array in sections:
		offsets.append(header_size + body.size())
		for w: int in words:
			body.append(w & 0xFF)
			body.append((w >> 8) & 0xFF)
	var out := PackedByteArray()
	_append_u32_le(out, sections.size())
	for o: int in offsets:
		_append_u32_le(out, o)
	out.append_array(body)
	return out


static func _append_u32_le(buf: PackedByteArray, val: int) -> void:
	buf.append(val & 0xFF)
	buf.append((val >> 8) & 0xFF)
	buf.append((val >> 16) & 0xFF)
	buf.append((val >> 24) & 0xFF)
