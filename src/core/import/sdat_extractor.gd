class_name SdatExtractor
extends RefCounted
## Validates and extracts the Nintendo DS SDAT audio archive (AGYP file_02.bin).
## Keeps the compact ~5 MiB archive ready for RePhoenix's SseqSynth engine
## (PCM + 7-duty PSG square + 15-bit LFSR noise) and writes definitions/audio.json.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const EXPECTED_BOM := 0xFEFF
const HEADER_MIN_SIZE := 0x40


static func validate_sdat(file2: PackedByteArray) -> Dictionary:
	if file2.size() < HEADER_MIN_SIZE:
		return {"ok": false, "error": "SDAT archive is too small."}
	var magic := file2.slice(0, 4).get_string_from_ascii()
	if magic != "SDAT":
		return {"ok": false, "error": "Invalid SDAT magic '%s'." % magic}
	var bom := NdsCodecScript.read_u16_le(file2, 4)
	if bom != EXPECTED_BOM:
		return {"ok": false, "error": "Invalid SDAT byte-order mark 0x%04X." % bom}
	var declared_size := NdsCodecScript.read_u32_le(file2, 8)
	if declared_size <= HEADER_MIN_SIZE or declared_size > file2.size():
		return {"ok": false, "error": "SDAT declared size %d exceeds file size %d." % [declared_size, file2.size()]}

	var symb_off := NdsCodecScript.read_u32_le(file2, 0x10)
	var symb_sz := NdsCodecScript.read_u32_le(file2, 0x14)
	var info_off := NdsCodecScript.read_u32_le(file2, 0x18)
	var info_sz := NdsCodecScript.read_u32_le(file2, 0x1C)
	var fat_off := NdsCodecScript.read_u32_le(file2, 0x20)
	var fat_sz := NdsCodecScript.read_u32_le(file2, 0x24)
	var file_off := NdsCodecScript.read_u32_le(file2, 0x28)
	var file_sz := NdsCodecScript.read_u32_le(file2, 0x2C)

	if not _block_ok(file2, info_off, info_sz, "INFO"):
		return {"ok": false, "error": "Invalid SDAT INFO block."}
	if not _block_ok(file2, fat_off, fat_sz, "FAT "):
		return {"ok": false, "error": "Invalid SDAT FAT block."}
	if not _block_ok(file2, file_off, file_sz, "FILE"):
		return {"ok": false, "error": "Invalid SDAT FILE block."}
	if symb_sz > 0 and not _block_ok(file2, symb_off, symb_sz, "SYMB"):
		return {"ok": false, "error": "Invalid SDAT SYMB block."}

	if info_sz < 0x40:
		return {"ok": false, "error": "SDAT INFO block truncated."}
	var seq_stats := _count_info_table(file2, info_off, info_sz, 0x08)
	var bank_stats := _count_info_table(file2, info_off, info_sz, 0x10)
	var war_stats := _count_info_table(file2, info_off, info_sz, 0x14)
	var strm_stats := _count_info_table(file2, info_off, info_sz, 0x24)
	if not seq_stats["ok"] or not bank_stats["ok"] or not war_stats["ok"] or not strm_stats["ok"]:
		return {"ok": false, "error": "Corrupt SDAT INFO record table."}

	# Validate FAT file records stay inside SDAT bounds.
	if fat_sz < 12:
		return {"ok": false, "error": "SDAT FAT block truncated."}
	var n_records := NdsCodecScript.read_u32_le(file2, fat_off + 8)
	if 12 + n_records * 16 > fat_sz:
		return {"ok": false, "error": "SDAT FAT record count exceeds block size."}
	for i in range(n_records):
		var rec_off := fat_off + 12 + i * 16
		var r_start := NdsCodecScript.read_u32_le(file2, rec_off)
		var r_sz := NdsCodecScript.read_u32_le(file2, rec_off + 4)
		if r_start + r_sz > declared_size:
			return {"ok": false, "error": "SDAT FAT record %d out of bounds." % i}

	return {
		"ok": true,
		"size": declared_size,
		"sequences": int(seq_stats["non_empty"]),
		"sequence_slots": int(seq_stats["slots"]),
		"banks": int(bank_stats["non_empty"]),
		"wave_archives": int(war_stats["non_empty"]),
		"streams": int(strm_stats["non_empty"]),
		"fat_records": n_records,
	}


static func extract(file2: PackedByteArray, stage_dir: String, files_map: Dictionary) -> Dictionary:
	var check := validate_sdat(file2)
	if not bool(check.get("ok", false)):
		return check

	var audio_dir := stage_dir.path_join("assets/audio")
	var defs_dir := stage_dir.path_join("definitions")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(audio_dir))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(defs_dir))

	var sdat_rel := "assets/audio/sdat.bin"
	var w_err := _write_and_hash(stage_dir, sdat_rel, file2, files_map)
	if w_err != OK:
		return {"ok": false, "error": "Failed to write %s (error %d)." % [sdat_rel, w_err]}

	var audio_meta := {
		"engine": "sseq_synth",
		"archive": sdat_rel,
		"size": int(check["size"]),
		"sequences": int(check["sequences"]),
		"sequence_slots": int(check["sequence_slots"]),
		"banks": int(check["banks"]),
		"wave_archives": int(check["wave_archives"]),
		"streams": int(check["streams"]),
		"fat_records": int(check["fat_records"]),
		"notes": "Requires PCM + 7-duty PSG square + 15-bit LFSR noise; handle Jump & BeginLoop/EndLoop and OOB instrument switches safely.",
	}
	var m_err := _write_and_hash(stage_dir, "definitions/audio.json", JSON.stringify(audio_meta, "\t").to_utf8_buffer(), files_map)
	if m_err != OK:
		return {"ok": false, "error": "Failed to write definitions/audio.json (error %d)." % m_err}
	return check


static func _block_ok(data: PackedByteArray, offset: int, size: int, expected_magic: String) -> bool:
	if offset < HEADER_MIN_SIZE or size < 8 or offset + size > data.size():
		return false
	return data.slice(offset, offset + 4).get_string_from_ascii() == expected_magic


static func _count_info_table(data: PackedByteArray, info_off: int, info_sz: int, rel_ptr_off: int) -> Dictionary:
	var table_rel := NdsCodecScript.read_u32_le(data, info_off + rel_ptr_off)
	if table_rel == 0:
		return {"ok": true, "slots": 0, "non_empty": 0}
	if table_rel + 4 > info_sz:
		return {"ok": false, "slots": 0, "non_empty": 0}
	var cnt := NdsCodecScript.read_u32_le(data, info_off + table_rel)
	if table_rel + 4 + cnt * 4 > info_sz:
		return {"ok": false, "slots": 0, "non_empty": 0}
	var non_empty := 0
	for i in range(cnt):
		if NdsCodecScript.read_u32_le(data, info_off + table_rel + 4 + i * 4) != 0:
			non_empty += 1
	return {"ok": true, "slots": cnt, "non_empty": non_empty}


static func _write_and_hash(stage_dir: String, rel_path: String, data: PackedByteArray, files_map: Dictionary) -> Error:
	var full_path := stage_dir.path_join(rel_path)
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(data)
	f.close()
	files_map[rel_path] = NdsCodecScript.sha256_bytes(data)
	return OK
