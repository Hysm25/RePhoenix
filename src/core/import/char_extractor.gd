class_name CharExtractor
extends RefCounted
## Extracts character sprite/animation pairs from AGYP file_00.bin (0x2225888).
## Packs deduplicated unique RLE tile blocks into per-pair atlas PNGs paired with
## definitions/characters.json and definitions/animations.json part descriptors
## (instead of baking 9,340 full 256x192 frames).

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const DEFAULT_CHAR_TABLE_OFFSET := 0x2225888
const MAX_ATLAS_WIDTH := 512
const ATLAS_PAD := 1

const SIZE_LUT: Array = [
	[Vector2i(8, 8), Vector2i(16, 16), Vector2i(32, 32), Vector2i(64, 64)],
	[Vector2i(16, 8), Vector2i(32, 8), Vector2i(32, 16), Vector2i(64, 32)],
	[Vector2i(8, 16), Vector2i(8, 32), Vector2i(16, 32), Vector2i(32, 64)],
]


static func extract_all(
	file0: PackedByteArray,
	stage_dir: String,
	files_map: Dictionary,
	table_offset: int = DEFAULT_CHAR_TABLE_OFFSET,
	is_cancelled: Callable = Callable(),
	progress_cb: Callable = Callable()
) -> Dictionary:
	if table_offset < 0 or table_offset + 4 > file0.size():
		return {"ok": false, "error": "Character table offset out of bounds.", "pairs": 0}
	var entry_count := NdsCodecScript.read_u32_le(file0, table_offset)
	if entry_count <= 0 or (entry_count & 1) != 0 or table_offset + 4 + entry_count * 8 > file0.size():
		return {"ok": false, "error": "Invalid character table header (count=%d)." % entry_count, "pairs": 0}

	var pair_count := entry_count >> 1
	var out_dir := stage_dir.path_join("assets/chars")
	var defs_dir := stage_dir.path_join("definitions")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(defs_dir))

	var characters: Array[Dictionary] = []
	var anim_tables_out: Array[Dictionary] = []
	var total_unique_parts := 0
	var total_frames := 0
	var global_anim_id := 0

	for pair_idx in range(pair_count):
		if is_cancelled.is_valid() and bool(is_cancelled.call()):
			return {"ok": false, "cancelled": true, "error": "Cancelled.", "pairs": pair_idx}

		var g_off := NdsCodecScript.read_u32_le(file0, table_offset + 4 + (2 * pair_idx) * 8)
		var g_sz := NdsCodecScript.read_u32_le(file0, table_offset + 8 + (2 * pair_idx) * 8)
		var a_off := NdsCodecScript.read_u32_le(file0, table_offset + 4 + (2 * pair_idx + 1) * 8)
		var a_sz := NdsCodecScript.read_u32_le(file0, table_offset + 8 + (2 * pair_idx + 1) * 8)
		var g_start := table_offset + g_off
		var a_start := table_offset + a_off
		if g_start + g_sz > file0.size() or a_start + a_sz > file0.size() or g_sz < 8:
			return {"ok": false, "error": "Character pair %d out of bounds." % pair_idx, "pairs": pair_idx}

		var hdr := NdsCodecScript.read_u32_le(file0, g_start)
		var num_pals := hdr & 0x7FFFFFFF
		var is_rle := (hdr & 0x80000000) != 0
		if not is_rle:
			return {"ok": false, "error": "Character pair %d is non-RLE (unsupported)." % pair_idx, "pairs": pair_idx}
		var pal_bytes_len := num_pals * 32
		if 4 + pal_bytes_len + 4 > g_sz:
			return {"ok": false, "error": "Character pair %d palette exceeds graphics block." % pair_idx, "pairs": pair_idx}

		var pal_data := PackedByteArray()
		pal_data.resize(512)
		for k in range(mini(pal_bytes_len, 512)):
			pal_data[k] = file0[g_start + 4 + k]
		var lut := NdsCodecScript.build_rgb555_palette_lut(pal_data, true, 16)

		var gfx_base := g_start + 4 + pal_bytes_len
		var first_rel := NdsCodecScript.read_u32_le(file0, gfx_base)
		if first_rel < 4 or (first_rel % 4) != 0 or gfx_base + first_rel > g_start + g_sz:
			return {"ok": false, "error": "Character pair %d has invalid tile offset table." % pair_idx, "pairs": pair_idx}
		var n_tiles := first_rel >> 2
		var tile_offsets := PackedInt32Array()
		tile_offsets.resize(n_tiles)
		for t in range(n_tiles):
			tile_offsets[t] = gfx_base + NdsCodecScript.read_u32_le(file0, gfx_base + t * 4)

		var tables := _parse_anim_tables(file0, a_start, a_sz, n_tiles)
		# Collect unique (tile, w, h, palnum) blocks referenced by this pair.
		var unique_keys: Dictionary = {} # key_str -> index in part_specs
		var part_specs: Array[Dictionary] = []
		var g_end := g_start + g_sz

		for tbl: Dictionary in tables:
			for fr: Dictionary in tbl["frames"]:
				for p_dict: Dictionary in fr["parts"]:
					var tile_i := int(p_dict["tile"])
					var pw := int(p_dict["w"])
					var ph := int(p_dict["h"])
					var palnum := int(p_dict["palnum"])
					var key := "%d_%d_%d_%d" % [tile_i, pw, ph, palnum]
					if not unique_keys.has(key):
						unique_keys[key] = part_specs.size()
						part_specs.append({"key": key, "tile": tile_i, "w": pw, "h": ph, "palnum": palnum})

		# Shelf-pack unique parts into a compact atlas for this pair.
		var atlas_rects: Dictionary = {} # key -> Rect2i
		var atlas_w := 1
		var atlas_h := 1
		if not part_specs.is_empty():
			# Sort tallest-first for tight shelf packing.
			var sorted := part_specs.duplicate()
			sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				if int(a["h"]) != int(b["h"]):
					return int(a["h"]) > int(b["h"])
				return int(a["w"]) > int(b["w"])
			)
			var cx := 0
			var cy := 0
			var row_h := 0
			var max_x := 0
			for spec: Dictionary in sorted:
				var pw := int(spec["w"])
				var ph := int(spec["h"])
				if cx > 0 and cx + pw > MAX_ATLAS_WIDTH:
					cx = 0
					cy += row_h + ATLAS_PAD
					row_h = 0
				atlas_rects[str(spec["key"])] = Rect2i(cx, cy, pw, ph)
				cx += pw + ATLAS_PAD
				if cx - ATLAS_PAD > max_x:
					max_x = cx - ATLAS_PAD
				if ph > row_h:
					row_h = ph
			atlas_w = maxi(1, max_x)
			atlas_h = maxi(1, cy + row_h)

		var atlas_rgba := PackedByteArray()
		atlas_rgba.resize(atlas_w * atlas_h * 4)

		# Cache decoded RLE tile blocks by (tile, w, h) so palnum variants reuse decode.
		var raw_tile_cache: Dictionary = {}
		for spec: Dictionary in part_specs:
			var tile_i := int(spec["tile"])
			var pw := int(spec["w"])
			var ph := int(spec["h"])
			var palnum := int(spec["palnum"])
			var t_key := "%d_%d_%d" % [tile_i, pw, ph]
			var raw: PackedByteArray
			if raw_tile_cache.has(t_key):
				raw = raw_tile_cache[t_key]
			else:
				var expected := (pw >> 3) * (ph >> 3) * 32
				raw = NdsCodecScript.derle_16bit(file0, tile_offsets[tile_i], expected, g_end)
				if raw.size() != expected:
					return {"ok": false, "error": "RLE decode failed for pair %d tile %d (%dx%d)." % [pair_idx, tile_i, pw, ph], "pairs": pair_idx}
				raw_tile_cache[t_key] = raw

			var rect: Rect2i = atlas_rects[str(spec["key"])]
			_blit_4bpp_tiles_to_rgba(raw, pw >> 3, ph >> 3, palnum, lut, atlas_rgba, atlas_w, rect.position.x, rect.position.y)

		var atlas_rel := "assets/chars/pair_%03d.png" % pair_idx
		var img := Image.create_from_data(atlas_w, atlas_h, false, Image.FORMAT_RGBA8, atlas_rgba)
		var png := img.save_png_to_buffer()
		if png.is_empty():
			return {"ok": false, "error": "Failed to encode atlas PNG for pair %d." % pair_idx, "pairs": pair_idx}
		var write_err := _write_and_hash(stage_dir, atlas_rel, png, files_map)
		if write_err != OK:
			return {"ok": false, "error": "Failed to write %s (error %d)." % [atlas_rel, write_err], "pairs": pair_idx}

		var pair_anim_ids: Array[int] = []
		for ti in range(tables.size()):
			var tbl: Dictionary = tables[ti]
			global_anim_id += 1
			pair_anim_ids.append(global_anim_id)
			var out_frames: Array[Dictionary] = []
			for fr: Dictionary in tbl["frames"]:
				total_frames += 1
				var out_parts: Array[Dictionary] = []
				for p_dict: Dictionary in fr["parts"]:
					var key := "%d_%d_%d_%d" % [int(p_dict["tile"]), int(p_dict["w"]), int(p_dict["h"]), int(p_dict["palnum"])]
					var r: Rect2i = atlas_rects[key]
					out_parts.append({
						"x": int(p_dict["x"]),
						"y": int(p_dict["y"]),
						"ax": r.position.x,
						"ay": r.position.y,
						"w": r.size.x,
						"h": r.size.y,
						"pal": int(p_dict["palnum"]),
						"twin": int(p_dict["twin"]),
					})
				out_frames.append({
					"dur": int(fr["dur"]),
					"palmod": int(fr["palmod"]),
					"parts": out_parts,
				})
			anim_tables_out.append({
				"id": global_anim_id,
				"pair": pair_idx,
				"table": ti,
				"frames": out_frames,
			})

		total_unique_parts += part_specs.size()
		characters.append({
			"pair": pair_idx,
			"atlas": atlas_rel,
			"atlas_w": atlas_w,
			"atlas_h": atlas_h,
			"num_pals": num_pals,
			"unique_parts": part_specs.size(),
			"anim_ids": pair_anim_ids,
		})

		if progress_cb.is_valid() and ((pair_idx & 7) == 0 or pair_idx + 1 == pair_count):
			progress_cb.call(pair_idx + 1, pair_count)

	var chars_json := JSON.stringify({"count": characters.size(), "characters": characters}, "\t").to_utf8_buffer()
	var c_err := _write_and_hash(stage_dir, "definitions/characters.json", chars_json, files_map)
	if c_err != OK:
		return {"ok": false, "error": "Failed to write definitions/characters.json (error %d)." % c_err, "pairs": characters.size()}

	var anims_json := JSON.stringify({"count": anim_tables_out.size(), "animations": anim_tables_out}, "\t").to_utf8_buffer()
	var a_err := _write_and_hash(stage_dir, "definitions/animations.json", anims_json, files_map)
	if a_err != OK:
		return {"ok": false, "error": "Failed to write definitions/animations.json (error %d)." % a_err, "pairs": characters.size()}

	return {
		"ok": true,
		"pairs": characters.size(),
		"tables": anim_tables_out.size(),
		"frames": total_frames,
		"unique_parts": total_unique_parts,
	}


static func _parse_anim_tables(file0: PackedByteArray, a_start: int, a_size: int, n_tiles: int) -> Array[Dictionary]:
	var tables: Array[Dictionary] = []
	var off := 0
	while off + 8 <= a_size:
		var null_val := NdsCodecScript.read_u16_le(file0, a_start + off)
		var nf := NdsCodecScript.read_u16_le(file0, a_start + off + 2)
		if null_val == 0 and nf >= 1 and nf <= 512 and off + 8 + 8 * nf <= a_size:
			var ok := true
			var frames: Array[Dictionary] = []
			for fi in range(nf):
				var desc := a_start + off + 8 + 8 * fi
				var foff := NdsCodecScript.read_u16_le(file0, desc)
				var dur := file0[desc + 2]
				var palmod := file0[desc + 3]
				var fsrc := off + foff
				if foff < 8 + 8 * nf or fsrc + 4 > a_size:
					ok = false
					break
				var nparts := NdsCodecScript.read_u32_le(file0, a_start + fsrc)
				if nparts > 128 or fsrc + 4 + 4 * nparts > a_size:
					ok = false
					break
				var parts: Array[Dictionary] = []
				for pi in range(nparts):
					var p_off := a_start + fsrc + 4 + 4 * pi
					var rx := file0[p_off]
					var sx := rx - 256 if rx >= 128 else rx
					var ry := file0[p_off + 1]
					var sy := ry - 256 if ry >= 128 else ry
					var tile_i := file0[p_off + 2]
					if tile_i >= n_tiles:
						ok = false
						break
					var flags := file0[p_off + 3]
					var palnum := (flags >> 1) & 3
					var twin := (flags >> 3) & 1
					var shape := (flags >> 4) & 3
					var size_idx := (flags >> 6) & 3
					var dims := Vector2i(8, 8)
					if shape < 3:
						dims = SIZE_LUT[shape][size_idx]
					parts.append({
						"x": sx,
						"y": sy,
						"tile": tile_i,
						"palnum": palnum,
						"twin": twin,
						"w": dims.x,
						"h": dims.y,
					})
				if not ok:
					break
				frames.append({"dur": dur, "palmod": palmod, "parts": parts})
			if ok:
				tables.append({"off": off, "frames": frames})
		off += 2
	return tables


static func _blit_4bpp_tiles_to_rgba(
	raw: PackedByteArray,
	tw: int,
	th: int,
	palnum: int,
	lut: PackedInt32Array,
	atlas_rgba: PackedByteArray,
	atlas_w: int,
	dst_x: int,
	dst_y: int
) -> void:
	var pal_base := palnum << 4
	var p := 0
	for ty in range(th):
		for tx in range(tw):
			var base_x := dst_x + (tx << 3)
			var base_y := dst_y + (ty << 3)
			for row in range(8):
				var dst_row := ((base_y + row) * atlas_w + base_x) << 2
				for j in range(0, 8, 2):
					var b := raw[p]
					p += 1
					var i0 := b & 0x0F
					var i1 := b >> 4
					var off := dst_row + (j << 2)
					if i0 != 0:
						atlas_rgba.encode_s32(off, lut[pal_base + i0])
					if i1 != 0:
						atlas_rgba.encode_s32(off + 4, lut[pal_base + i1])


static func _write_and_hash(stage_dir: String, rel_path: String, data: PackedByteArray, files_map: Dictionary) -> Error:
	var full_path := stage_dir.path_join(rel_path)
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(data)
	f.close()
	files_map[rel_path] = NdsCodecScript.sha256_bytes(data)
	return OK
