class_name BgExtractor
extends RefCounted
## Extracts striped backgrounds from AGYP file_00.bin using deterministic
## signature scanning (no hardcoded offset table), LZ10 decompression,
## PackedInt32Array RGB555->RGBA8 LUT untiling, and native PNG encoding.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const DEFAULT_SCAN_START := 0x1C1F574
const DEFAULT_SCAN_END := 0x2225888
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


static func extract_all(
	file0: PackedByteArray,
	stage_dir: String,
	files_map: Dictionary,
	scan_start: int = DEFAULT_SCAN_START,
	scan_end: int = DEFAULT_SCAN_END,
	is_cancelled: Callable = Callable(),
	progress_cb: Callable = Callable()
) -> Dictionary:
	var bg_list := scan_striped_bgs(file0, scan_start, scan_end)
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
		var rgba := decode_striped_bg_rgba(file0, info)
		if rgba.is_empty():
			return {"ok": false, "error": "Failed to decode striped background #%d." % idx, "count": idx}

		var width := int(info["width"])
		var height := int(info["height"])
		var img := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, rgba)
		var png := img.save_png_to_buffer()
		if png.is_empty():
			return {"ok": false, "error": "Failed to encode PNG for background #%d." % idx, "count": idx}

		var rel_path := "assets/bg/bg_%03d.png" % idx
		var write_err := _write_and_hash(stage_dir, rel_path, png, files_map)
		if write_err != OK:
			return {"ok": false, "error": "Failed to write %s (error %d)." % [rel_path, write_err], "count": idx}

		records.append({
			"id": idx,
			"asset": rel_path,
			"width": width,
			"height": height,
			"bpp": int(info["bpp"]),
		})
		if progress_cb.is_valid() and ((idx & 7) == 0 or idx + 1 == total):
			progress_cb.call(idx + 1, total)

	var meta_json := JSON.stringify({"count": records.size(), "backgrounds": records}, "\t").to_utf8_buffer()
	var meta_err := _write_and_hash(stage_dir, "definitions/backgrounds.json", meta_json, files_map)
	if meta_err != OK:
		return {"ok": false, "error": "Failed to write definitions/backgrounds.json (error %d)." % meta_err, "count": records.size()}

	return {"ok": true, "count": records.size()}


static func decode_striped_bg_rgba(file0: PackedByteArray, info: Dictionary) -> PackedByteArray:
	var base := int(info["offset"])
	var entries: Array = info["entries"]
	var pal_entry: Vector2i = entries[0]
	var pal_bytes := file0.slice(base + pal_entry.x, base + pal_entry.x + pal_entry.y)
	var bpp := int(info["bpp"])
	var width := int(info["width"])
	var height := int(info["height"])
	var strip_out := int(info["strip_out"])
	var lut := NdsCodecScript.build_rgb555_palette_lut(pal_bytes, true, 0)

	var rgba := PackedByteArray()
	rgba.resize(width * height * 4)
	var tiles_x := width >> 3

	for s in range(STRIP_COUNT):
		var se: Vector2i = entries[s + 1]
		var strip := NdsCodecScript.lz10_decompress(file0, base + se.x, se.y, MAX_STRIP_BYTES)
		if strip.size() != strip_out:
			return PackedByteArray()
		var strip_y_base := s * STRIP_HEIGHT
		var p := 0
		if bpp == 8:
			for ty in range(4):
				for tx in range(tiles_x):
					var base_x := tx << 3
					var base_y := strip_y_base + (ty << 3)
					for row in range(8):
						var dst_row := ((base_y + row) * width + base_x) << 2
						for col in range(8):
							rgba.encode_s32(dst_row + (col << 2), lut[strip[p]])
							p += 1
		else:
			for ty in range(4):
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
