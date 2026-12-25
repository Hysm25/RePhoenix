extends RefCounted
## End-to-end synthetic integration tests for ContentImportService & ContentStore (Phase 2B).
## Uses a compact synthetic .nds ROM containing 1 BG, 1 char/anim pair, 2 scripts, and 1 SDAT.
## Contains zero copyrighted ROM data.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")
const ContentImportServiceScript := preload("res://src/core/import/content_import_service.gd")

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


func test_full_import_relaunch_corrupt_and_repair(_tree: SceneTree) -> void:
	var root := "user://test_pipeline_2b"
	var live := root.path_join("live")
	var staging := root.path_join("staging")
	var rom_path := root.path_join("synth_full.nds")
	ContentStoreScript.remove_tree_recursive(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root))

	var built := _build_full_synthetic_rom()
	var rom_bytes: PackedByteArray = built["bytes"]
	_write_bytes(rom_path, rom_bytes)
	var rom_sha_before := NdsCodecScript.sha256_file(rom_path)

	var opts := {
		"verify_sha256": true,
		"allowed_profile": {
			"game_code": "SYNT",
			"maker_code": "08",
			"version": 0,
			"size": rom_bytes.size(),
			"fat_files": 3,
			"sha256": rom_sha_before,
		},
		"bg_scan_start": 0,
		"bg_scan_end": int(built["bg_end"]),
		"char_table_offset": int(built["char_offset"]),
		"skip_nametags": true,
	}

	var store := ContentStoreScript.new(live, staging)
	var importer := ContentImportServiceScript.new(store)
	_assert_eq(store.is_content_ready(), false, "Gate closed before import")

	# 1. Invalid ROM rejected before touching store
	var bad_rom := root.path_join("bad.nds")
	_write_bytes(bad_rom, PackedByteArray([0, 1, 2, 3, 4]))
	importer.start_import(bad_rom, false, false, opts)
	var bad_snap := importer.get_snapshot()
	_assert_eq(bad_snap["state"], ContentImportServiceScript.State.FAILED, "Invalid ROM fails")
	_assert_eq(store.is_content_ready(), false, "Store stays closed on invalid ROM")

	# 2. Full async worker-thread import succeeds
	_assert_eq(importer.start_import(rom_path, false, true, opts), true, "Async import started")
	var snap := importer.wait_for_completion()
	_assert_eq(snap["state"], ContentImportServiceScript.State.SUCCEEDED, "Async import succeeded (err=%s)" % str(snap["error_message"]))
	_assert_eq(store.is_content_ready(), true, "Store ready after import")
	var stats: Dictionary = snap["summary"]["stats"]
	_assert_eq(int(stats["backgrounds"]), 1, "1 BG imported")
	_assert_eq(int(stats["character_pairs"]), 1, "1 char pair imported")
	_assert_eq(int(stats["scripts"]), 2, "2 scripts imported")
	_assert_eq(int(stats["script_pairs"]), 1, "1 script pair imported")

	# Original ROM untouched!
	_assert_eq(NdsCodecScript.sha256_file(rom_path), rom_sha_before, "Original ROM unmodified")

	# 3. Relaunch skips re-import
	var store2 := ContentStoreScript.new(live, staging)
	_assert_eq(store2.is_content_ready(), true, "Relaunched store is immediately ready")
	_assert_eq(store2.verify_integrity(true)["ok"], true, "Relaunched deep integrity passes")

	# 4. Pre-cancelled import leaves existing valid install untouched & cleans staging
	importer.request_cancel()
	# Note: start_import resets cancel flag; test direct temp-file cleanup + corrupt preservation
	var temp_copy := root.path_join("temp_copy.nds")
	_write_bytes(temp_copy, PackedByteArray([9, 8, 7]))
	importer.start_import(temp_copy, true, false, opts)
	_assert_eq(FileAccess.file_exists(temp_copy), false, "Temp source copy cleaned up after failed import")
	_assert_eq(store.is_content_ready(), true, "Existing live install preserved after failed re-import")

	# 5. Corrupt live asset detected & repaired cleanly
	var bg_path := store.get_asset_path("assets/bg/bg_000.png")
	_write_bytes(bg_path, "CORRUPTED".to_utf8_buffer())
	var check := store.verify_integrity(true)
	_assert_eq(check["ok"], false, "Corruption detected")
	_assert_eq(store.get_status_code(), ContentStoreScript.STATUS_CORRUPT, "Status transitions to corrupt")

	importer.start_import(rom_path, false, false, opts)
	_assert_eq(importer.get_snapshot()["state"], ContentImportServiceScript.State.SUCCEEDED, "Repair re-import succeeds")
	_assert_eq(store.verify_integrity(true)["ok"], true, "Repaired store passes deep verification")
	_assert_eq(store.cleanup_stale_staging(), 0, "No leftover staging dirs after completed imports")

	ContentStoreScript.remove_tree_recursive(root)


static func _build_full_synthetic_rom() -> Dictionary:
	# FAT[0]: 1 striped 4bpp BG (256x192) followed by 1 RLE char/anim pair
	var pal := PackedByteArray()
	pal.resize(32)
	pal[2] = 0x1F; pal[3] = 0x00
	var strip_raw := PackedByteArray()
	strip_raw.resize(4096)
	strip_raw.fill(0x11)
	var strip_lz := _lz10_encode_literals(strip_raw)

	var bg_blob := PackedByteArray()
	bg_blob.resize(60)
	_write_u32_le(bg_blob, 0, 7)
	_write_u32_le(bg_blob, 4, 60)
	_write_u32_le(bg_blob, 8, 32)
	bg_blob.append_array(pal)
	for s in range(6):
		var o := bg_blob.size()
		_write_u32_le(bg_blob, 4 + (s + 1) * 8, o)
		_write_u32_le(bg_blob, 8 + (s + 1) * 8, strip_lz.size())
		bg_blob.append_array(strip_lz)
	while (bg_blob.size() & 3) != 0:
		bg_blob.append(0)
	var bg_end := bg_blob.size()

	var gfx := PackedByteArray()
	gfx.resize(36)
	_write_u32_le(gfx, 0, 0x80000001)
	gfx[6] = 0x00; gfx[7] = 0x7C
	var tbl := PackedByteArray(); tbl.resize(4); _write_u32_le(tbl, 0, 4)
	gfx.append_array(tbl)
	gfx.append_array(PackedByteArray([16, 0x80, 0x11, 0x11]))

	var anim := PackedByteArray(); anim.resize(24)
	_write_u16_le(anim, 2, 1)
	_write_u16_le(anim, 8, 16)
	anim[10] = 8
	_write_u32_le(anim, 16, 1)
	var char_tbl := PackedByteArray(); char_tbl.resize(20)
	_write_u32_le(char_tbl, 0, 2)
	var g_rel := char_tbl.size(); char_tbl.append_array(gfx)
	var a_rel := char_tbl.size(); char_tbl.append_array(anim)
	_write_u32_le(char_tbl, 4, g_rel); _write_u32_le(char_tbl, 8, gfx.size())
	_write_u32_le(char_tbl, 12, a_rel); _write_u32_le(char_tbl, 16, anim.size())

	var file0 := bg_blob.duplicate()
	var char_offset := file0.size()
	file0.append_array(char_tbl)

	# FAT[1]: 2 matching scripts (FR + EN)
	var sc := PackedByteArray(); sc.resize(16)
	_write_u32_le(sc, 0, 2); _write_u32_le(sc, 4, 12); _write_u32_le(sc, 8, 14)
	var lz_sc := _lz10_encode_literals(sc)
	var file1 := PackedByteArray(); file1.resize(20)
	_write_u32_le(file1, 0, 2)
	var s0 := file1.size(); file1.append_array(lz_sc)
	var s1 := file1.size(); file1.append_array(lz_sc)
	_write_u32_le(file1, 4, s0); _write_u32_le(file1, 8, lz_sc.size())
	_write_u32_le(file1, 12, s1); _write_u32_le(file1, 16, lz_sc.size())

	# FAT[2]: minimal valid SDAT
	var info_off := 0x40; var info_sz := 0x44
	var fat_off := info_off + info_sz; var fat_sz := 0x0C
	var fblk_off := fat_off + fat_sz; var fblk_sz := 0x10
	var file2 := PackedByteArray(); file2.resize(fblk_off + fblk_sz)
	_write_ascii(file2, 0, "SDAT")
	_write_u16_le(file2, 4, 0xFEFF); _write_u16_le(file2, 6, 0x0100)
	_write_u32_le(file2, 8, file2.size())
	_write_u32_le(file2, 0x18, info_off); _write_u32_le(file2, 0x1C, info_sz)
	_write_u32_le(file2, 0x20, fat_off); _write_u32_le(file2, 0x24, fat_sz)
	_write_u32_le(file2, 0x28, fblk_off); _write_u32_le(file2, 0x2C, fblk_sz)
	_write_ascii(file2, info_off, "INFO"); _write_u32_le(file2, info_off + 4, info_sz)
	_write_ascii(file2, fat_off, "FAT "); _write_u32_le(file2, fat_off + 4, fat_sz)
	_write_ascii(file2, fblk_off, "FILE"); _write_u32_le(file2, fblk_off + 4, fblk_sz)

	# Assemble NDS container (header 0x200 + FNT 0x200 + FAT 0x220 + files at 0x300)
	var rom := PackedByteArray()
	rom.resize(0x300)
	_write_ascii(rom, 0x00, "SYNTH PW")
	_write_ascii(rom, 0x0C, "SYNT")
	_write_ascii(rom, 0x10, "08")
	rom[0x1E] = 0
	_write_u32_le(rom, 0x40, 0x200); _write_u32_le(rom, 0x44, 16)
	_write_u32_le(rom, 0x48, 0x220); _write_u32_le(rom, 0x4C, 24)

	var o_f0 := rom.size(); rom.append_array(file0); var e_f0 := rom.size()
	var o_f1 := rom.size(); rom.append_array(file1); var e_f1 := rom.size()
	var o_f2 := rom.size(); rom.append_array(file2); var e_f2 := rom.size()
	_write_u32_le(rom, 0x220, o_f0); _write_u32_le(rom, 0x224, e_f0)
	_write_u32_le(rom, 0x228, o_f1); _write_u32_le(rom, 0x22C, e_f1)
	_write_u32_le(rom, 0x230, o_f2); _write_u32_le(rom, 0x234, e_f2)

	var logo_crc := NdsCodecScript.crc16_modbus(rom, 0xC0, 0x9C)
	_write_u16_le(rom, 0x15C, logo_crc)
	var hdr_crc := NdsCodecScript.crc16_modbus(rom, 0, 0x15E)
	_write_u16_le(rom, 0x15E, hdr_crc)

	return {"bytes": rom, "bg_end": bg_end, "char_offset": char_offset}


static func _lz10_encode_literals(raw: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([0x10, raw.size() & 0xFF, (raw.size() >> 8) & 0xFF, (raw.size() >> 16) & 0xFF])
	var i := 0
	while i < raw.size():
		out.append(0x00)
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


static func _write_bytes(path: String, data: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
