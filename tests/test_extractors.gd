extends RefCounted
## Synthetic unit tests for BgExtractor, CharExtractor, ScriptExtractor, and SdatExtractor.
## Contains zero copyrighted ROM data.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const BgExtractorScript := preload("res://src/core/import/bg_extractor.gd")
const CharExtractorScript := preload("res://src/core/import/char_extractor.gd")
const ScriptExtractorScript := preload("res://src/core/import/script_extractor.gd")
const SdatExtractorScript := preload("res://src/core/import/sdat_extractor.gd")
const NametagExtractorScript := preload("res://src/core/import/nametag_extractor.gd")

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


func test_bg_extractor_synthetic_4bpp(_tree: SceneTree) -> void:
	var stage := "user://test_bg_ext_2b"
	ContentStoreScript.remove_tree_recursive(stage)

	# Build a synthetic 256x192 4bpp striped BG (6 strips, each 4096 bytes uncompressed)
	var pal := PackedByteArray()
	pal.resize(32)
	pal[2] = 0x1F; pal[3] = 0x00 # index 1 = red
	var raw_strip := PackedByteArray()
	raw_strip.resize(4096)
	raw_strip.fill(0x11) # all pixels = index 1
	var lz_strip := _lz10_encode_literals(raw_strip)

	var blob := PackedByteArray()
	blob.resize(60)
	_write_u32_le(blob, 0, 7)
	_write_u32_le(blob, 4, 60)
	_write_u32_le(blob, 8, 32)
	blob.append_array(pal)
	for s in range(6):
		var off := blob.size()
		_write_u32_le(blob, 4 + (s + 1) * 8, off)
		_write_u32_le(blob, 8 + (s + 1) * 8, lz_strip.size())
		blob.append_array(lz_strip)

	var files_map := {}
	var res := BgExtractorScript.extract_all(blob, stage, files_map, 0, blob.size())
	_assert_eq(res["ok"], true, "BG extract ok")
	_assert_eq(res["count"], 1, "BG extract count")
	_assert(files_map.has("assets/bg/bg_000.png"), "BG PNG hashed in manifest map")
	_assert(files_map.has("definitions/backgrounds.json"), "BG definitions hashed")

	var img := Image.load_from_file(ProjectSettings.globalize_path(stage.path_join("assets/bg/bg_000.png")))
	_assert_eq(img.get_width(), 256, "BG PNG width")
	_assert_eq(img.get_height(), 192, "BG PNG height")
	var px := img.get_pixel(0, 0)
	_assert(px.r > 0.99 and px.g < 0.01 and px.b < 0.01 and px.a > 0.99, "BG pixel decoded red")

	ContentStoreScript.remove_tree_recursive(stage)


func test_char_extractor_synthetic_pair(_tree: SceneTree) -> void:
	var stage := "user://test_char_ext_2b"
	ContentStoreScript.remove_tree_recursive(stage)

	# Build minimal 1-pair character/anim table at offset 0.
	# Graphics block: u32 (0x80000000 | 1) num_pals=1, 32B palette (index 1 = blue),
	# tile offset table [4], 1 RLE 8x8 tile (32 bytes = 16 identical words 0x1111).
	var gfx := PackedByteArray()
	gfx.resize(4 + 32)
	_write_u32_le(gfx, 0, 0x80000001)
	gfx[4 + 2] = 0x00; gfx[4 + 3] = 0x7C # RGB555 blue at index 1
	var tile_tbl := PackedByteArray()
	tile_tbl.resize(4)
	_write_u32_le(tile_tbl, 0, 4)
	gfx.append_array(tile_tbl)
	# RLE: repeat 0x1111 x 16 = 32 bytes
	gfx.append_array(PackedByteArray([16, 0x80, 0x11, 0x11]))

	# Anim block: 1 table, 1 frame (dur=10, palmod=0), 1 part (x=-4, y=-4, tile=0, flags=0 -> 8x8)
	var anim := PackedByteArray()
	anim.resize(24) # header(8) + desc(8) + frame_hdr(4) + part(4)
	_write_u16_le(anim, 0, 0) # null
	_write_u16_le(anim, 2, 1) # nframes
	_write_u32_le(anim, 4, 0) # tiledataoff
	_write_u16_le(anim, 8, 16) # foff
	anim[10] = 10 # dur
	anim[11] = 0 # palmod
	_write_u32_le(anim, 16, 1) # nparts
	anim[20] = 252 # -4 as int8
	anim[21] = 252 # -4 as int8
	anim[22] = 0 # tile 0
	anim[23] = 0 # flags -> 8x8, pal 0

	var file0 := PackedByteArray()
	file0.resize(4 + 16) # count=2 + 2*(off,sz)
	_write_u32_le(file0, 0, 2)
	var g_off := file0.size()
	file0.append_array(gfx)
	var a_off := file0.size()
	file0.append_array(anim)
	_write_u32_le(file0, 4, g_off)
	_write_u32_le(file0, 8, gfx.size())
	_write_u32_le(file0, 12, a_off)
	_write_u32_le(file0, 16, anim.size())

	var files_map := {}
	var res := CharExtractorScript.extract_all(file0, stage, files_map, 0)
	_assert_eq(res["ok"], true, "Char extract ok")
	_assert_eq(res["pairs"], 1, "Char pairs count")
	_assert_eq(res["tables"], 1, "Char tables count")
	_assert_eq(res["frames"], 1, "Char frames count")
	_assert_eq(res["unique_parts"], 1, "Deduplicated unique parts count")
	_assert(files_map.has("assets/chars/pair_000.png"), "Char atlas PNG hashed")
	_assert(files_map.has("definitions/animations.json"), "Animations JSON hashed")

	var img := Image.load_from_file(ProjectSettings.globalize_path(stage.path_join("assets/chars/pair_000.png")))
	var px := img.get_pixel(0, 0)
	_assert(px.b > 0.99 and px.r < 0.01 and px.a > 0.99, "Char atlas pixel decoded blue")

	ContentStoreScript.remove_tree_recursive(stage)


func test_script_extractor_synthetic_pair(_tree: SceneTree) -> void:
	var stage := "user://test_script_ext_2b"
	ContentStoreScript.remove_tree_recursive(stage)

	# Build minimal 2-script (FR + EN) archive with matching section count = 2.
	var sc := PackedByteArray()
	sc.resize(16)
	_write_u32_le(sc, 0, 2)
	_write_u32_le(sc, 4, 12)
	_write_u32_le(sc, 8, 14)
	var lz_sc := _lz10_encode_literals(sc)

	var file1 := PackedByteArray()
	file1.resize(4 + 16)
	_write_u32_le(file1, 0, 2)
	var o0 := file1.size()
	file1.append_array(lz_sc)
	var o1 := file1.size()
	file1.append_array(lz_sc)
	_write_u32_le(file1, 4, o0)
	_write_u32_le(file1, 8, lz_sc.size())
	_write_u32_le(file1, 12, o1)
	_write_u32_le(file1, 16, lz_sc.size())

	var files_map := {}
	var res := ScriptExtractorScript.extract_all(file1, stage, files_map)
	_assert_eq(res["ok"], true, "Script extract ok")
	_assert_eq(res["count"], 2, "Script count")
	_assert_eq(res["pairs"], 1, "Script pair count")
	_assert_eq(res["section_mismatches"], 0, "No section mismatches")
	_assert(files_map.has("scripts/raw/script_00.bin"), "FR script hashed")
	_assert(files_map.has("scripts/raw/script_01.bin"), "EN script hashed")

	# Mismatch rejected
	var sc_bad := sc.duplicate()
	_write_u32_le(sc_bad, 0, 1)
	var lz_bad := _lz10_encode_literals(sc_bad)
	var file1_bad := PackedByteArray()
	file1_bad.resize(4 + 16)
	_write_u32_le(file1_bad, 0, 2)
	var b0 := file1_bad.size(); file1_bad.append_array(lz_sc)
	var b1 := file1_bad.size(); file1_bad.append_array(lz_bad)
	_write_u32_le(file1_bad, 4, b0); _write_u32_le(file1_bad, 8, lz_sc.size())
	_write_u32_le(file1_bad, 12, b1); _write_u32_le(file1_bad, 16, lz_bad.size())
	var bad_res := ScriptExtractorScript.extract_all(file1_bad, stage, {})
	_assert_eq(bad_res["ok"], false, "Reject mismatched FR/EN section count")

	ContentStoreScript.remove_tree_recursive(stage)


func test_sdat_extractor_synthetic_and_invalid(_tree: SceneTree) -> void:
	var stage := "user://test_sdat_ext_2b"
	ContentStoreScript.remove_tree_recursive(stage)

	# Build minimal valid SDAT (INFO + FAT + FILE)
	var info_off := 0x40
	var info_sz := 0x44
	var fat_off := info_off + info_sz
	var fat_sz := 0x0C
	var file_off := fat_off + fat_sz
	var file_sz := 0x10
	var total := file_off + file_sz

	var sdat := PackedByteArray()
	sdat.resize(total)
	_write_ascii(sdat, 0, "SDAT")
	_write_u16_le(sdat, 4, 0xFEFF)
	_write_u16_le(sdat, 6, 0x0100)
	_write_u32_le(sdat, 8, total)
	_write_u32_le(sdat, 0x18, info_off)
	_write_u32_le(sdat, 0x1C, info_sz)
	_write_u32_le(sdat, 0x20, fat_off)
	_write_u32_le(sdat, 0x24, fat_sz)
	_write_u32_le(sdat, 0x28, file_off)
	_write_u32_le(sdat, 0x2C, file_sz)
	_write_ascii(sdat, info_off, "INFO")
	_write_u32_le(sdat, info_off + 4, info_sz)
	_write_ascii(sdat, fat_off, "FAT ")
	_write_u32_le(sdat, fat_off + 4, fat_sz)
	_write_u32_le(sdat, fat_off + 8, 0)
	_write_ascii(sdat, file_off, "FILE")
	_write_u32_le(sdat, file_off + 4, file_sz)

	var files_map := {}
	var res := SdatExtractorScript.extract(sdat, stage, files_map)
	_assert_eq(res["ok"], true, "Synthetic SDAT extract ok")
	_assert(files_map.has("assets/audio/sdat.bin"), "SDAT binary hashed")
	_assert(files_map.has("definitions/audio.json"), "audio.json hashed")

	# Corrupt magic rejected
	var bad := sdat.duplicate()
	bad[0] = 0x58
	_assert_eq(SdatExtractorScript.validate_sdat(bad)["ok"], false, "Reject bad SDAT magic")
	ContentStoreScript.remove_tree_recursive(stage)


func test_nametag_extractor_synthetic_sheets(_tree: SceneTree) -> void:
	var stage := "user://test_nametag_ext_3"
	ContentStoreScript.remove_tree_recursive(stage)

	var blob := PackedByteArray()
	blob.resize(0x2800)
	# Palette at 0: color 1 = bright green (0x03E0)
	blob[2] = 0xE0; blob[3] = 0x03
	# Fill EN origin=0x40 and FR origin=0x1040 body tiles with index 1
	for origin: int in [0x40, 0x1040]:
		var body_start := origin + 0x400 + 0xC0
		for i in range(body_start, mini(blob.size(), body_start + 0x100)):
			blob[i] = 0x11

	var files_map := {}
	var res := NametagExtractorScript.extract_all(blob, stage, files_map, 0, 0x40, 0x1040, 2)
	_assert_eq(res["ok"], true, "Nametag extract ok")
	_assert_eq(res["count"], 2, "Nametag count")
	_assert(files_map.has("assets/ui/nametags_en.png"), "EN atlas hashed")
	_assert(files_map.has("assets/ui/nametags_fr.png"), "FR atlas hashed")
	_assert(files_map.has("definitions/nametags.json"), "nametags.json hashed")

	var img := Image.load_from_file(ProjectSettings.globalize_path(stage.path_join("assets/ui/nametags_en.png")))
	_assert_eq(img.get_width(), NametagExtractorScript.ATLAS_COLS * NametagExtractorScript.TAG_WIDTH, "EN atlas width")
	_assert_eq(img.get_height(), NametagExtractorScript.TAG_HEIGHT, "EN atlas height")
	var px := img.get_pixel(0, 6)
	_assert(px.g > 0.99 and px.a > 0.99, "Nametag pixel decoded green")

	# Out-of-bounds rejected safely
	var bad_res := NametagExtractorScript.extract_all(PackedByteArray([1, 2, 3]), stage, {}, 0, 0x40, 0x1040, 2)
	_assert_eq(bad_res["ok"], false, "Reject truncated nametag input")
	ContentStoreScript.remove_tree_recursive(stage)


static func _lz10_encode_literals(raw: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.append(0x10)
	out.append(raw.size() & 0xFF)
	out.append((raw.size() >> 8) & 0xFF)
	out.append((raw.size() >> 16) & 0xFF)
	var i := 0
	while i < raw.size():
		out.append(0x00) # 8 literal bytes
		var chunk_end := mini(i + 8, raw.size())
		for k in range(i, chunk_end):
			out.append(raw[k])
		i = chunk_end
	return out


static func _write_ascii(buf: PackedByteArray, off: int, s: String) -> void:
	var b := s.to_ascii_buffer()
	for i in range(b.size()):
		buf[off + i] = b[i]


static func _write_u16_le(buf: PackedByteArray, off: int, val: int) -> void:
	buf[off] = val & 0xFF
	buf[off + 1] = (val >> 8) & 0xFF


static func _write_u32_le(buf: PackedByteArray, off: int, val: int) -> void:
	buf[off] = val & 0xFF
	buf[off + 1] = (val >> 8) & 0xFF
	buf[off + 2] = (val >> 16) & 0xFF
	buf[off + 3] = (val >> 24) & 0xFF
