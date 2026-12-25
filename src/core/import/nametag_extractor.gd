class_name NametagExtractor
extends RefCounted
## Extracts localized EN and FR speaker nametag graphics from AGYP file_00.bin.
## Zero hardcoded copyrighted text: renders authentic 48x13 pixel nametag sprites
## directly from the user's ROM into compact atlas PNGs + definitions/nametags.json.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const DEFAULT_PAL_OFFSET := 0x01A807B4
const DEFAULT_EN_ORIGIN := 0x01A87440
const DEFAULT_FR_ORIGIN := 0x01A8CC40
const DEFAULT_TAG_COUNT := 53

const TAG_WIDTH := 48
const TAG_HEIGHT := 13
const BAND_STRIDE := 0x800
const TAG_STRIDE := 0xC0
const TAGS_PER_BAND := 5
const ATLAS_COLS := 5


static func extract_all(
	file0: PackedByteArray,
	stage_dir: String,
	files_map: Dictionary,
	pal_offset: int = DEFAULT_PAL_OFFSET,
	en_origin: int = DEFAULT_EN_ORIGIN,
	fr_origin: int = DEFAULT_FR_ORIGIN,
	tag_count: int = DEFAULT_TAG_COUNT
) -> Dictionary:
	if pal_offset < 0 or pal_offset + 32 > file0.size():
		return {"ok": false, "error": "Nametag palette offset out of bounds.", "count": 0}
	if tag_count <= 0:
		return {"ok": false, "error": "Invalid nametag count.", "count": 0}

	var pal_bytes := file0.slice(pal_offset, pal_offset + 32)
	var lut := NdsCodecScript.build_rgb555_palette_lut(pal_bytes, true, 16)

	var out_dir := stage_dir.path_join("assets/ui")
	var defs_dir := stage_dir.path_join("definitions")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(defs_dir))

	var sheets := {}
	for entry: Array in [["en", en_origin], ["fr", fr_origin]]:
		var lang: String = str(entry[0])
		var origin: int = int(entry[1])
		var max_needed := _max_byte_needed(origin, tag_count)
		if origin < 0 or max_needed > file0.size():
			return {"ok": false, "error": "Nametag %s region out of bounds (need 0x%X)." % [lang, max_needed], "count": 0}

		var atlas_rows := (tag_count + ATLAS_COLS - 1) / ATLAS_COLS
		var atlas_w := ATLAS_COLS * TAG_WIDTH
		var atlas_h := atlas_rows * TAG_HEIGHT
		var atlas_rgba := PackedByteArray()
		atlas_rgba.resize(atlas_w * atlas_h * 4)

		for sid in range(1, tag_count + 1):
			var idx := sid - 1
			var dst_x := (idx % ATLAS_COLS) * TAG_WIDTH
			var dst_y := (idx / ATLAS_COLS) * TAG_HEIGHT
			_blit_nametag(file0, origin, sid, lut, atlas_rgba, atlas_w, dst_x, dst_y)

		var img := Image.create_from_data(atlas_w, atlas_h, false, Image.FORMAT_RGBA8, atlas_rgba)
		var png := img.save_png_to_buffer()
		if png.is_empty():
			return {"ok": false, "error": "Failed to encode %s nametag atlas PNG." % lang, "count": 0}

		var rel_path := "assets/ui/nametags_%s.png" % lang
		var w_err := _write_and_hash(stage_dir, rel_path, png, files_map)
		if w_err != OK:
			return {"ok": false, "error": "Failed to write %s (error %d)." % [rel_path, w_err], "count": 0}
		sheets[lang] = rel_path

	var meta := {
		"tag_width": TAG_WIDTH,
		"tag_height": TAG_HEIGHT,
		"atlas_cols": ATLAS_COLS,
		"tag_count": tag_count,
		"id_offset": 1,
		"sheets": sheets,
	}
	var m_err := _write_and_hash(stage_dir, "definitions/nametags.json", JSON.stringify(meta, "\t").to_utf8_buffer(), files_map)
	if m_err != OK:
		return {"ok": false, "error": "Failed to write definitions/nametags.json (error %d)." % m_err, "count": 0}

	return {"ok": true, "count": tag_count, "sheets": sheets}


static func _max_byte_needed(origin: int, tag_count: int) -> int:
	var last_b := (tag_count - 1) / TAGS_PER_BAND
	return origin + 0x400 + (last_b + 1) * BAND_STRIDE + TAG_STRIDE


static func _blit_nametag(
	file0: PackedByteArray,
	origin: int,
	sid: int,
	lut: PackedInt32Array,
	atlas_rgba: PackedByteArray,
	atlas_w: int,
	dst_x: int,
	dst_y: int
) -> void:
	var b := (sid - 1) / TAGS_PER_BAND
	var k := (sid - 1) % TAGS_PER_BAND
	# k == 4 wraps its top border across the band boundary; reuse k == 0's identical border tiles.
	var top_off := origin + TAG_STRIDE + b * BAND_STRIDE + (0 if k == 4 else k * TAG_STRIDE)
	var body_off := origin + 0x400 + b * BAND_STRIDE + (k + 1) * TAG_STRIDE
	if k == 4:
		body_off = origin + 0x400 + (b + 1) * BAND_STRIDE

	var top_order: PackedInt32Array = [1, 2, 3, 4, 5, 0]
	for y in range(5):
		var row_off := ((dst_y + y) * atlas_w + dst_x) << 2
		for ct in range(6):
			var t_off := top_off + top_order[ct] * 32 + y * 4
			for j in range(0, 8, 2):
				var byte := file0[t_off + (j >> 1)]
				var i0 := byte & 0x0F
				var i1 := byte >> 4
				var px := row_off + ((ct * 8 + j) << 2)
				if i0 != 0:
					atlas_rgba.encode_s32(px, lut[i0])
				if i1 != 0:
					atlas_rgba.encode_s32(px + 4, lut[i1])

	for y in range(3):
		var row_off := ((dst_y + 5 + y) * atlas_w + dst_x) << 2
		for ct in range(6):
			var t_off := body_off + ct * 32 + (5 + y) * 4
			for j in range(0, 8, 2):
				var byte := file0[t_off + (j >> 1)]
				var i0 := byte & 0x0F
				var i1 := byte >> 4
				var px := row_off + ((ct * 8 + j) << 2)
				if i0 != 0:
					atlas_rgba.encode_s32(px, lut[i0])
				if i1 != 0:
					atlas_rgba.encode_s32(px + 4, lut[i1])

	for y in range(5):
		var row_off := ((dst_y + 8 + y) * atlas_w + dst_x) << 2
		for ct in range(6):
			var t_off := body_off + 0x20 + ct * 32 + y * 4
			for j in range(0, 8, 2):
				var byte := file0[t_off + (j >> 1)]
				var i0 := byte & 0x0F
				var i1 := byte >> 4
				var px := row_off + ((ct * 8 + j) << 2)
				if i0 != 0:
					atlas_rgba.encode_s32(px, lut[i0])
				if i1 != 0:
					atlas_rgba.encode_s32(px + 4, lut[i1])


static func _write_and_hash(stage_dir: String, rel_path: String, data: PackedByteArray, files_map: Dictionary) -> Error:
	var full_path := stage_dir.path_join(rel_path)
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(data)
	f.close()
	files_map[rel_path] = NdsCodecScript.sha256_bytes(data)
	return OK
