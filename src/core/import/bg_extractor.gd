class_name BgExtractor
extends RefCounted
## Extracts striped backgrounds from AGYP file_00.bin using deterministic
## signature scanning (no hardcoded offset table), LZ10 decompression,
## PackedInt32Array RGB555->RGBA8 LUT untiling, and native PNG encoding.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const DEFAULT_SCAN_START := 0x1C1F574
const DEFAULT_SCAN_END := 0x2225888
const ARM9_BG_TABLE_OFFSET := 0xA95C4
const ARM9_BG_TABLE_COUNT := 110
const ARM9_EN_BG_TABLE_OFFSET := 0xA869C
const STRIP_COUNT := 6
const STRIP_HEIGHT := 32
const BG_HEIGHT := STRIP_COUNT * STRIP_HEIGHT # 192
const MAX_STRIP_BYTES := 64 * 1024 # 512px * 32px * 1 byte = 16 KB (+ safety headroom)


static func scan_striped_bgs(
	file0: PackedByteArray,
	scan_start: int = DEFAULT_SCAN_START,
	scan_end: int = DEFAULT_SCAN_END
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var limit := mini(file0.size(), scan_end)
	var pos := maxi(0, scan_start)
	# Ensure 4-byte alignment
	pos = (pos + 3) & ~3

	while pos + 60 <= limit:
		if NdsCodecScript.read_u32_le(file0, pos) == 7:
			var pal_off := NdsCodecScript.read_u32_le(file0, pos + 4)
			var pal_len := NdsCodecScript.read_u32_le(file0, pos + 8)
			if pal_off == 60 and (pal_len == 32 or pal_len == 512):
				var entries: Array[Vector2i] = [Vector2i(pal_off, pal_len)]
				var prev_end := pal_off + pal_len
				var ok := true
				for k in range(1, 7):
					var o := NdsCodecScript.read_u32_le(file0, pos + 4 + 8 * k)
					var l := NdsCodecScript.read_u32_le(file0, pos + 8 + 8 * k)
					if o < prev_end or l < 4 or pos + o + l > limit:
						ok = false
						break
					entries.append(Vector2i(o, l))
					prev_end = o + l
				if ok:
					var strip_out := -1
					for k in range(1, 7):
						var e := entries[k]
						if file0[pos + e.x] != 0x10:
							ok = false
							break
						var dec_sz := file0[pos + e.x + 1] | (file0[pos + e.x + 2] << 8) | (file0[pos + e.x + 3] << 16)
						if dec_sz <= 0 or dec_sz > MAX_STRIP_BYTES or (dec_sz % (STRIP_HEIGHT * 8)) != 0:
							ok = false
							break
						if strip_out < 0:
							strip_out = dec_sz
						elif dec_sz != strip_out:
							ok = false
							break
					if ok and strip_out > 0:
						var bpp := 8 if pal_len == 512 else 4
						var width_px := (strip_out / STRIP_HEIGHT) if bpp == 8 else ((strip_out * 2) / STRIP_HEIGHT)
						if width_px >= 8 and (width_px % 8) == 0:
							results.append({
								"offset": pos,
								"pal_bytes": pal_len,
								"bpp": bpp,
								"strip_out": strip_out,
								"width": width_px,
								"height": BG_HEIGHT,
								"entries": entries,
							})
							pos += (prev_end + 3) & ~3
							continue
		pos += 4
	return results


static func parse_striped_bg_entry(file0: PackedByteArray, pos: int, flags: int = 0) -> Dictionary:
	if pos < 0 or pos + 60 > file0.size():
		return {}
	if NdsCodecScript.read_u32_le(file0, pos) != 7:
		return {}
	var pal_off := NdsCodecScript.read_u32_le(file0, pos + 4)
	var pal_len := NdsCodecScript.read_u32_le(file0, pos + 8)
	if pal_off != 60 or (pal_len != 32 and pal_len != 512):
		return {}
	var entries: Array[Vector2i] = [Vector2i(pal_off, pal_len)]
	var prev_end := pal_off + pal_len
	for k in range(1, 7):
		var o := NdsCodecScript.read_u32_le(file0, pos + 4 + 8 * k)
		var l := NdsCodecScript.read_u32_le(file0, pos + 8 + 8 * k)
		if o < prev_end or l < 4 or pos + o + l > file0.size():
			return {}
		entries.append(Vector2i(o, l))
		prev_end = o + l
	var strip_out := -1
	for k in range(1, 7):
		var e := entries[k]
		if file0[pos + e.x] != 0x10:
			return {}
		var dec_sz := file0[pos + e.x + 1] | (file0[pos + e.x + 2] << 8) | (file0[pos + e.x + 3] << 16)
		if dec_sz <= 0 or dec_sz > MAX_STRIP_BYTES or (dec_sz % (STRIP_HEIGHT * 8)) != 0:
			return {}
		if strip_out < 0:
			strip_out = dec_sz
		elif dec_sz != strip_out:
			return {}
	if strip_out <= 0:
		return {}
	var bpp := 8 if pal_len == 512 else 4
	var is_vertical := (flags & 0x0F) == 4
	var strip_h := 64 if is_vertical else STRIP_HEIGHT
	var height_px := STRIP_COUNT * strip_h
	var width_px := (strip_out / strip_h) if bpp == 8 else ((strip_out * 2) / strip_h)
	if width_px < 8 or (width_px % 8) != 0:
		return {}
	return {
		"offset": pos,
		"pal_bytes": pal_len,
		"bpp": bpp,
		"strip_out": strip_out,
		"strip_height": strip_h,
		"flags": flags,
		"vertical": is_vertical,
		"width": width_px,
		"height": height_px,
		"entries": entries,
		"byte_end": prev_end,
	}


static func scan_arm9_bg_table(file0: PackedByteArray, arm9: PackedByteArray) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if arm9.size() < ARM9_BG_TABLE_OFFSET + ARM9_BG_TABLE_COUNT * 16:
		return results
	for bg_id in range(ARM9_BG_TABLE_COUNT):
		var off := ARM9_BG_TABLE_OFFSET + bg_id * 16
		var f0_off := NdsCodecScript.read_u32_le(arm9, off)
		var flags := NdsCodecScript.read_u32_le(arm9, off + 8)
		var lang_flag := NdsCodecScript.read_u32_le(arm9, off + 12)
		var primary := parse_striped_bg_entry(file0, f0_off, flags)
		if primary.is_empty():
			continue
		primary["id"] = bg_id
		primary["lang_flag"] = lang_flag
		if lang_flag != 0x8000 and ARM9_EN_BG_TABLE_OFFSET + (lang_flag + 1) * 8 <= arm9.size():
			var en_off := NdsCodecScript.read_u32_le(arm9, ARM9_EN_BG_TABLE_OFFSET + lang_flag * 8)
			var en_info := parse_striped_bg_entry(file0, en_off, flags)
			if not en_info.is_empty():
				primary["en_info"] = en_info
		results.append(primary)
	return results


static func extract_all(
	file0: PackedByteArray,
	stage_dir: String,
	files_map: Dictionary,
	scan_start: int = DEFAULT_SCAN_START,
	scan_end: int = DEFAULT_SCAN_END,
	is_cancelled: Callable = Callable(),
	progress_cb: Callable = Callable(),
	arm9: PackedByteArray = PackedByteArray()
) -> Dictionary:
	var use_arm9_table := not arm9.is_empty()
	var bg_list: Array[Dictionary] = scan_arm9_bg_table(file0, arm9) if use_arm9_table else scan_striped_bgs(file0, scan_start, scan_end)
	if bg_list.is_empty():
		bg_list = scan_striped_bgs(file0, scan_start, scan_end)
		use_arm9_table = false
	if bg_list.is_empty():
		return {"ok": false, "error": "No striped backgrounds found in file_00.bin.", "count": 0}

	var out_dir := stage_dir.path_join("assets/bg")
	var mk_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return {"ok": false, "error": "Could not create background output dir (error %d)." % mk_err, "count": 0}

	var defs_dir := stage_dir.path_join("definitions")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(defs_dir))

	var records: Array[Dictionary] = []
	var total := bg_list.size()
	for idx in range(total):
		if is_cancelled.is_valid() and bool(is_cancelled.call()):
			return {"ok": false, "cancelled": true, "error": "Cancelled.", "count": idx}

		var info: Dictionary = bg_list[idx]
		var bg_id := int(info.get("id", idx))
		var rgba := decode_striped_bg_rgba(file0, info)
		if rgba.is_empty():
			return {"ok": false, "error": "Failed to decode striped background #%d." % bg_id, "count": idx}

		var width := int(info["width"])
		var height := int(info["height"])
		var img := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, rgba)
		var png := img.save_png_to_buffer()
		if png.is_empty():
			return {"ok": false, "error": "Failed to encode PNG for background #%d." % bg_id, "count": idx}

		var rel_path := "assets/bg/bg_%03d.png" % bg_id
		var write_err := _write_and_hash(stage_dir, rel_path, png, files_map)
		if write_err != OK:
			return {"ok": false, "error": "Failed to write %s (error %d)." % [rel_path, write_err], "count": idx}

		var scroll := "vertical" if bool(info.get("vertical", false)) else ("horizontal" if width > 256 else "none")
		var rec := {
			"id": bg_id,
			"asset": rel_path,
			"width": width,
			"height": height,
			"bpp": int(info["bpp"]),
			"flags": int(info.get("flags", 0)),
			"scroll": scroll,
		}

		if info.has("en_info"):
			var en_info: Dictionary = info["en_info"]
			var en_rgba := decode_striped_bg_rgba(file0, en_info)
			if not en_rgba.is_empty():
				var en_img := Image.create_from_data(int(en_info["width"]), int(en_info["height"]), false, Image.FORMAT_RGBA8, en_rgba)
				var en_png := en_img.save_png_to_buffer()
				if not en_png.is_empty():
					var en_rel := "assets/bg/bg_%03d_en.png" % bg_id
					var en_err := _write_and_hash(stage_dir, en_rel, en_png, files_map)
					if en_err == OK:
						rec["asset_en"] = en_rel

		records.append(rec)
		if progress_cb.is_valid() and ((idx & 7) == 0 or idx + 1 == total):
			progress_cb.call(idx + 1, total)

	var meta_json := JSON.stringify({
		"count": records.size(),
		"table_source": "arm9_agyp" if use_arm9_table else "scan",
		"backgrounds": records,
	}, "\t").to_utf8_buffer()
	var meta_err := _write_and_hash(stage_dir, "definitions/backgrounds.json", meta_json, files_map)
	if meta_err != OK:
		return {"ok": false, "error": "Failed to write definitions/backgrounds.json (error %d)." % meta_err, "count": records.size()}

	return {"ok": true, "count": records.size(), "table_source": "arm9_agyp" if use_arm9_table else "scan"}


static func decode_striped_bg_rgba(file0: PackedByteArray, info: Dictionary) -> PackedByteArray:
	var base := int(info["offset"])
	var entries: Array = info["entries"]
	var pal_entry: Vector2i = entries[0]
	var pal_bytes := file0.slice(base + pal_entry.x, base + pal_entry.x + pal_entry.y)
	var bpp := int(info["bpp"])
	var width := int(info["width"])
	var height := int(info["height"])
	var strip_out := int(info["strip_out"])
	var strip_h := int(info.get("strip_height", STRIP_HEIGHT))
	var tiles_y := strip_h >> 3
	var lut := NdsCodecScript.build_rgb555_palette_lut(pal_bytes, true, 0)

	var rgba := PackedByteArray()
	rgba.resize(width * height * 4)
	var tiles_x := width >> 3

	for s in range(STRIP_COUNT):
		var se: Vector2i = entries[s + 1]
		var strip := NdsCodecScript.lz10_decompress(file0, base + se.x, se.y, MAX_STRIP_BYTES)
		if strip.size() != strip_out:
			return PackedByteArray()
		var strip_y_base := s * strip_h
		var p := 0
		if bpp == 8:
			for ty in range(tiles_y):
				for tx in range(tiles_x):
					var base_x := tx << 3
					var base_y := strip_y_base + (ty << 3)
					for row in range(8):
						var dst_row := ((base_y + row) * width + base_x) << 2
						for col in range(8):
							rgba.encode_s32(dst_row + (col << 2), lut[strip[p]])
							p += 1
		else:
			for ty in range(tiles_y):
				for tx in range(tiles_x):
					var base_x := tx << 3
					var base_y := strip_y_base + (ty << 3)
					for row in range(8):
						var dst_row := ((base_y + row) * width + base_x) << 2
						for j in range(0, 8, 2):
							var b := strip[p]
							p += 1
							var off := dst_row + (j << 2)
							rgba.encode_s32(off, lut[b & 0x0F])
							rgba.encode_s32(off + 4, lut[b >> 4])
	return rgba


static func _write_and_hash(stage_dir: String, rel_path: String, data: PackedByteArray, files_map: Dictionary) -> Error:
	var full_path := stage_dir.path_join(rel_path)
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(data)
	f.close()
	files_map[rel_path] = NdsCodecScript.sha256_bytes(data)
	return OK
