class_name ScriptExtractor
extends RefCounted
## Extracts and LZ10-decompresses all script binaries from AGYP file_01.bin.
## Validates section count parity across every French (even) / English (odd) pair
## and writes verified raw binaries + definitions/scripts.json index.
## (Opcode/text normalization into ScenarioRunner format belongs to Phase 3.)

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")
const MAX_SCRIPT_BYTES := 2 * 1024 * 1024


static func extract_all(
	file1: PackedByteArray,
	stage_dir: String,
	files_map: Dictionary,
	is_cancelled: Callable = Callable(),
	progress_cb: Callable = Callable()
) -> Dictionary:
	if file1.size() < 4:
		return {"ok": false, "error": "file_01.bin is too small.", "count": 0}
	var count := NdsCodecScript.read_u32_le(file1, 0)
	if count <= 0 or (count & 1) != 0 or 4 + count * 8 > file1.size():
		return {"ok": false, "error": "Invalid script archive header (count=%d)." % count, "count": 0}

	var out_dir := stage_dir.path_join("scripts/raw")
	var defs_dir := stage_dir.path_join("definitions")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(defs_dir))

	var scripts_meta: Array[Dictionary] = []
	var mismatches := 0

	for idx in range(count):
		if is_cancelled.is_valid() and bool(is_cancelled.call()):
			return {"ok": false, "cancelled": true, "error": "Cancelled.", "count": idx}

		var off := NdsCodecScript.read_u32_le(file1, 4 + idx * 8)
		var sz := NdsCodecScript.read_u32_le(file1, 8 + idx * 8)
		if off < 4 + count * 8 or sz <= 0 or off + sz > file1.size():
			return {"ok": false, "error": "Script %d out of bounds (off=0x%X, sz=%d)." % [idx, off, sz], "count": idx}

		var dec := NdsCodecScript.lz10_decompress(file1, off, sz, MAX_SCRIPT_BYTES)
		if dec.size() < 4:
			return {"ok": false, "error": "Failed to LZ10-decompress script %d." % idx, "count": idx}

		var sections := NdsCodecScript.read_u32_le(dec, 0)
		if sections <= 0 or 4 + sections * 4 > dec.size():
			return {"ok": false, "error": "Script %d has invalid section count (%d)." % [idx, sections], "count": idx}

		var rel_path := "scripts/raw/script_%02d.bin" % idx
		var w_err := _write_and_hash(stage_dir, rel_path, dec, files_map)
		if w_err != OK:
			return {"ok": false, "error": "Failed to write %s (error %d)." % [rel_path, w_err], "count": idx}

		scripts_meta.append({
			"id": idx,
			"lang": "fr" if (idx & 1) == 0 else "en",
			"pair": idx >> 1,
			"sections": sections,
			"size": dec.size(),
			"asset": rel_path,
		})
		if progress_cb.is_valid() and ((idx & 7) == 0 or idx + 1 == count):
			progress_cb.call(idx + 1, count)

	for i in range(0, count, 2):
		if int(scripts_meta[i]["sections"]) != int(scripts_meta[i + 1]["sections"]):
			mismatches += 1
	if mismatches > 0:
		return {"ok": false, "error": "Detected %d French/English script section mismatches." % mismatches, "count": count}

	var index_json := JSON.stringify({
		"count": count,
		"pairs": count >> 1,
		"section_mismatches": mismatches,
		"scripts": scripts_meta,
	}, "\t").to_utf8_buffer()
	var m_err := _write_and_hash(stage_dir, "definitions/scripts.json", index_json, files_map)
	if m_err != OK:
		return {"ok": false, "error": "Failed to write definitions/scripts.json (error %d)." % m_err, "count": count}

	return {"ok": true, "count": count, "pairs": count >> 1, "section_mismatches": mismatches}


static func _write_and_hash(stage_dir: String, rel_path: String, data: PackedByteArray, files_map: Dictionary) -> Error:
	var full_path := stage_dir.path_join(rel_path)
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(data)
	f.close()
	files_map[rel_path] = NdsCodecScript.sha256_bytes(data)
	return OK
