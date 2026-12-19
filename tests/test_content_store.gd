extends RefCounted
## Synthetic unit tests for NdsCodec, RomValidator, and ContentStore (Phase 2B Milestone 1).
## Contains zero copyrighted ROM data.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")
const RomValidatorScript := preload("res://src/core/import/rom_validator.gd")
const ContentStoreScript := preload("res://src/core/content/content_store.gd")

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


func test_crc16_modbus_known_vector(_tree: SceneTree) -> void:
	var data := "123456789".to_ascii_buffer()
	_assert_eq(NdsCodecScript.crc16_modbus(data), 0x4B37, "CRC16-MODBUS standard vector")


func test_lz10_decompress_valid_and_malformed(_tree: SceneTree) -> void:
	# Encode "ABABABABABAB" (12 bytes): 2 literals ('A','B') + back-ref (len=10, disp=2)
	var src := PackedByteArray([0x10, 12, 0, 0, 0x20, 65, 66, 0x70, 0x01])
	var out := NdsCodecScript.lz10_decompress(src)
	_assert_eq(out.get_string_from_ascii(), "ABABABABABAB", "LZ10 round-trip overlapping copy")

	# Wrong magic
	_assert(NdsCodecScript.lz10_decompress(PackedByteArray([0x11, 4, 0, 0, 0, 1, 2, 3, 4])).is_empty(), "Reject non-LZ10 header")
	# Exceeds max cap
	_assert(NdsCodecScript.lz10_decompress(src, 0, -1, 8).is_empty(), "Reject output exceeding cap")
	# Truncated stream
	_assert(NdsCodecScript.lz10_decompress(PackedByteArray([0x10, 12, 0, 0, 0x00, 65])).is_empty(), "Reject truncated LZ10")
	# Invalid negative back-reference displacement
	_assert(NdsCodecScript.lz10_decompress(PackedByteArray([0x10, 4, 0, 0, 0x80, 0x10, 0x05])).is_empty(), "Reject invalid back-reference")


func test_derle_16bit_valid_and_malformed(_tree: SceneTree) -> void:
	# Repeat 0x1234 x3, then literal 0x5678, 0x9ABC (total 10 bytes)
	var src := PackedByteArray([0x03, 0x80, 0x34, 0x12, 0x02, 0x00, 0x78, 0x56, 0xBC, 0x9A])
	var out := NdsCodecScript.derle_16bit(src, 0, 10)
	_assert_eq(out.size(), 10, "RLE decoded length")
	_assert_eq(NdsCodecScript.read_u16_le(out, 0), 0x1234, "RLE repeat word 0")
	_assert_eq(NdsCodecScript.read_u16_le(out, 4), 0x1234, "RLE repeat word 2")
	_assert_eq(NdsCodecScript.read_u16_le(out, 6), 0x5678, "RLE literal word 0")
	_assert_eq(NdsCodecScript.read_u16_le(out, 8), 0x9ABC, "RLE literal word 1")

	# Truncated input rejected
	_assert(NdsCodecScript.derle_16bit(src, 0, 20).is_empty(), "Reject truncated RLE")
	# Zero-run control word rejected
	_assert(NdsCodecScript.derle_16bit(PackedByteArray([0x00, 0x80, 0x00, 0x00]), 0, 4).is_empty(), "Reject zero-length RLE run")


func test_palette_lut_transparency_modes(_tree: SceneTree) -> void:
	var pal := PackedByteArray()
	pal.resize(64) # 32 colors (two 16-color sub-palettes)
	# Color 0 = red, color 1 = green, color 16 = blue
	pal[0] = 0x1F; pal[1] = 0x00
	pal[2] = 0xE0; pal[3] = 0x03
	pal[32] = 0x00; pal[33] = 0x7C
	var lut_bg := NdsCodecScript.build_rgb555_palette_lut(pal, true, 0)
	_assert_eq((lut_bg[0] >> 24) & 0xFF, 0, "8bpp index 0 transparent")
	_assert_eq((lut_bg[16] >> 24) & 0xFF, 255, "8bpp index 16 opaque")
	var lut_char := NdsCodecScript.build_rgb555_palette_lut(pal, true, 16)
	_assert_eq((lut_char[0] >> 24) & 0xFF, 0, "4bpp subpal 0 index 0 transparent")
	_assert_eq((lut_char[16] >> 24) & 0xFF, 0, "4bpp subpal 1 index 0 transparent")
	_assert_eq((lut_char[1] >> 24) & 0xFF, 255, "4bpp subpal 0 index 1 opaque")


func test_rom_validator_synthetic_cases(_tree: SceneTree) -> void:
	var rom_path := "user://test_synth_2b.nds"
	var rom := _build_synthetic_rom("TEST", "08", 0)
	_write_bytes(rom_path, rom)

	var profile := {
		"game_code": "TEST",
		"maker_code": "08",
		"version": 0,
		"size": rom.size(),
		"fat_files": 2,
		"sha256": NdsCodecScript.sha256_bytes(rom),
	}
	var ok_res := RomValidatorScript.validate_rom(rom_path, true, profile)
	_assert_eq(ok_res["ok"], true, "Synthetic valid ROM passes")
	_assert_eq(ok_res["fat_entries"].size(), 2, "FAT entries parsed")

	# Unsupported game code
	var bad_code := profile.duplicate()
	bad_code["game_code"] = "OTHR"
	var res_code := RomValidatorScript.validate_rom(rom_path, false, bad_code)
	_assert_eq(res_code["error_code"], RomValidatorScript.ERR_UNSUPPORTED, "Reject unsupported game code")

	# Wrong revision
	var bad_rev := profile.duplicate()
	bad_rev["version"] = 1
	var res_rev := RomValidatorScript.validate_rom(rom_path, false, bad_rev)
	_assert_eq(res_rev["error_code"], RomValidatorScript.ERR_WRONG_REVISION, "Reject wrong revision")

	# SHA mismatch
	var bad_sha := profile.duplicate()
	bad_sha["sha256"] = "0".repeat(64)
	var res_sha := RomValidatorScript.validate_rom(rom_path, true, bad_sha)
	_assert_eq(res_sha["error_code"], RomValidatorScript.ERR_WRONG_REVISION, "Reject SHA mismatch")

	# Bad CRC
	var corrupt := rom.duplicate()
	corrupt[0xC0] ^= 0xFF
	_write_bytes(rom_path, corrupt)
	var res_crc := RomValidatorScript.validate_rom(rom_path, false, profile)
	_assert_eq(res_crc["error_code"], RomValidatorScript.ERR_CORRUPT, "Reject bad logo/header CRC")

	# Missing & truncated files
	ContentStoreScript.remove_tree_recursive(rom_path)
	var res_miss := RomValidatorScript.validate_rom(rom_path, false, profile)
	_assert_eq(res_miss["error_code"], RomValidatorScript.ERR_MISSING, "Reject missing file")
	_write_bytes(rom_path, PackedByteArray([1, 2, 3, 4]))
	var res_trunc := RomValidatorScript.validate_rom(rom_path, false, profile)
	_assert_eq(res_trunc["error_code"], RomValidatorScript.ERR_TRUNCATED, "Reject truncated file")
	ContentStoreScript.remove_tree_recursive(rom_path)


func test_content_store_staging_integrity_and_rollback(_tree: SceneTree) -> void:
	var root := "user://test_store_2b"
	var live := root.path_join("live")
	var staging_root := root.path_join("staging")
	ContentStoreScript.remove_tree_recursive(root)

	var store := ContentStoreScript.new(live, staging_root)
	_assert_eq(store.is_content_ready(), false, "Empty store not ready")
	_assert_eq(store.get_status_code(), ContentStoreScript.STATUS_NOT_IMPORTED, "Initial status not_imported")

	# Path traversal rejected
	_assert_eq(store.get_asset_path("../secret"), "", "Reject parent traversal")
	_assert_eq(store.get_asset_path("/abs/path"), "", "Reject absolute path")
	_assert_eq(store.get_asset_path("a\\b"), "", "Reject backslash path")
	_assert(not store.get_asset_path("assets/bg/bg_000.png").is_empty(), "Accept safe relative path")

	# Stage valid v1 store & promote atomically
	var job1 := staging_root.path_join("job1")
	_stage_synthetic_store(job1, "hello-v1", ContentStoreScript.SCHEMA_VERSION)
	var prom1 := store.promote_staging(job1, true)
	_assert_eq(prom1["ok"], true, "Promote valid staging store")
	_assert_eq(store.is_content_ready(), true, "Store ready after promote")
	_assert_eq(FileAccess.get_file_as_string(store.get_asset_path("data/sample.txt")), "hello-v1", "Promoted file readable")

	# Re-launching store skips re-import
	var store_relaunch := ContentStoreScript.new(live, staging_root)
	_assert_eq(store_relaunch.is_content_ready(), true, "Relaunched store stays ready")

	# Failed promotion with corrupt staging leaves previous live install untouched!
	var bad_job := staging_root.path_join("job_bad")
	_stage_synthetic_store(bad_job, "corrupt-v2", ContentStoreScript.SCHEMA_VERSION)
	_write_bytes(bad_job.path_join("data/sample.txt"), "TAMPERED".to_utf8_buffer())
	var prom_bad := store.promote_staging(bad_job, true)
	_assert_eq(prom_bad["ok"], false, "Reject corrupt staging promote")
	_assert_eq(store.is_content_ready(), true, "Live store stays ready after rejected promote")
	_assert_eq(FileAccess.get_file_as_string(store.get_asset_path("data/sample.txt")), "hello-v1", "Live content preserved")

	# Cleanup stale staging
	_assert_eq(store.cleanup_stale_staging(), 1, "Cleanup removes leftover staging job")

	# Deep integrity check detects bit-rot / tampering on live store
	_write_bytes(store.get_asset_path("data/sample.txt"), "BITROT".to_utf8_buffer())
	var deep := store.verify_integrity(true)
	_assert_eq(deep["ok"], false, "Deep hash check detects tampered file")
	_assert_eq(store.get_status_code(), ContentStoreScript.STATUS_CORRUPT, "Status becomes corrupt")

	# Repair via clean staging promote restores ready state
	var job_repair := staging_root.path_join("job_repair")
	_stage_synthetic_store(job_repair, "repaired-v1", ContentStoreScript.SCHEMA_VERSION)
	_assert_eq(store.promote_staging(job_repair, true)["ok"], true, "Repair promotes cleanly")
	_assert_eq(store.verify_integrity(true)["ok"], true, "Repaired store passes deep check")

	# Incompatible manifest schema rejected
	var job_future := staging_root.path_join("job_future")
	_stage_synthetic_store(job_future, "future", ContentStoreScript.SCHEMA_VERSION + 2)
	var prom_future := store.promote_staging(job_future, true)
	_assert_eq(prom_future["status"], ContentStoreScript.STATUS_INCOMPATIBLE, "Reject incompatible manifest schema")

	ContentStoreScript.remove_tree_recursive(root)


static func _stage_synthetic_store(stage_dir: String, content: String, schema_ver: int) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(stage_dir.path_join("data")))
	var payload := content.to_utf8_buffer()
	_write_bytes(stage_dir.path_join("data/sample.txt"), payload)
	ContentStoreScript.write_manifest(stage_dir, {
		"schema_version": schema_ver,
		"importer_version": ContentStoreScript.IMPORTER_VERSION,
		"rom_game_code": "TEST",
		"rom_version": 0,
		"rom_sha256": "a".repeat(64),
		"files": {
			"data/sample.txt": NdsCodecScript.sha256_bytes(payload),
		},
	})


static func _build_synthetic_rom(game_code: String, maker_code: String, version: int) -> PackedByteArray:
	var rom := PackedByteArray()
	rom.resize(0x400)
	var title := "SYNTH ROM".to_ascii_buffer()
	for i in range(title.size()):
		rom[i] = title[i]
	var gc := game_code.to_ascii_buffer()
	for i in range(4):
		rom[0x0C + i] = gc[i]
	var mc := maker_code.to_ascii_buffer()
	for i in range(2):
		rom[0x10 + i] = mc[i]
	rom[0x1E] = version
	# FNT at 0x200 (16 bytes), FAT at 0x220 (2 entries = 16 bytes)
	_write_u32_le(rom, 0x40, 0x200)
	_write_u32_le(rom, 0x44, 16)
	_write_u32_le(rom, 0x48, 0x220)
	_write_u32_le(rom, 0x4C, 16)
	# File 0: 0x300..0x340, File 1: 0x340..0x380
	_write_u32_le(rom, 0x220, 0x300)
	_write_u32_le(rom, 0x224, 0x340)
	_write_u32_le(rom, 0x228, 0x340)
	_write_u32_le(rom, 0x22C, 0x380)
	var logo_crc := NdsCodecScript.crc16_modbus(rom, 0xC0, 0x9C)
	rom[0x15C] = logo_crc & 0xFF
	rom[0x15D] = (logo_crc >> 8) & 0xFF
	var hdr_crc := NdsCodecScript.crc16_modbus(rom, 0, 0x15E)
	rom[0x15E] = hdr_crc & 0xFF
	rom[0x15F] = (hdr_crc >> 8) & 0xFF
	return rom


static func _write_u32_le(buf: PackedByteArray, off: int, val: int) -> void:
	buf[off] = val & 0xFF
	buf[off + 1] = (val >> 8) & 0xFF
	buf[off + 2] = (val >> 16) & 0xFF
	buf[off + 3] = (val >> 24) & 0xFF


static func _write_bytes(path: String, data: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
