class_name RomValidator
extends RefCounted
## Read-only Nintendo DS ROM identifier & validator for RePhoenix (Phase 2B).
## Never modifies the source ROM. Validates header CRCs, NitroFS FAT bounds,
## supported baseline profile (EU En/Fr AGYP v0), and full SHA-256 identity.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const ERR_NONE := ""
const ERR_MISSING := "missing_file"
const ERR_IO := "io_error"
const ERR_TRUNCATED := "truncated_file"
const ERR_CORRUPT := "corrupt_file"
const ERR_UNSUPPORTED := "unsupported_rom"
const ERR_WRONG_REVISION := "wrong_revision"

const SUPPORTED_GAME_CODE := "AGYP"
const SUPPORTED_VERSION := 0
const SUPPORTED_MAKER := "08"
const EXPECTED_ROM_SIZE := 67108864
const EXPECTED_SHA256 := "dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182"
const EXPECTED_FAT_FILES := 15
const MIN_HEADER_BYTES := 0x200
const LOGO_START := 0xC0
const LOGO_LENGTH := 0x9C
const HEADER_CRC_LENGTH := 0x15E


static func validate_rom(
	rom_path: String,
	verify_sha256: bool = true,
	allowed_profile: Dictionary = {}
) -> Dictionary:
	var result := {
		"ok": false,
		"error_code": ERR_NONE,
		"error_message": "",
		"path": rom_path,
		"size": 0,
		"title": "",
		"game_code": "",
		"maker_code": "",
		"version": -1,
		"logo_crc_stored": 0,
		"logo_crc_calc": 0,
		"header_crc_stored": 0,
		"header_crc_calc": 0,
		"fnt_offset": 0,
		"fnt_size": 0,
		"fat_offset": 0,
		"fat_size": 0,
		"fat_entries": [],
		"sha256": "",
	}

	if rom_path.is_empty() or not FileAccess.file_exists(rom_path):
		return _fail(result, ERR_MISSING, "Selected ROM file was not found.")

	var f := FileAccess.open(rom_path, FileAccess.READ)
	if f == null:
		return _fail(result, ERR_IO, "Could not open ROM file for reading (error %d)." % FileAccess.get_open_error())

	var file_size := int(f.get_length())
	result["size"] = file_size
	if file_size < MIN_HEADER_BYTES:
		f.close()
		return _fail(result, ERR_TRUNCATED, "File is too small to be a valid Nintendo DS ROM (%d bytes)." % file_size)

	var hdr := f.get_buffer(MIN_HEADER_BYTES)
	f.close()
	if hdr.size() < MIN_HEADER_BYTES:
		return _fail(result, ERR_TRUNCATED, "Could not read the 512-byte NDS ROM header.")

	var title := hdr.slice(0x00, 0x0C).get_string_from_ascii().strip_edges()
	var game_code := hdr.slice(0x0C, 0x10).get_string_from_ascii()
	var maker_code := hdr.slice(0x10, 0x12).get_string_from_ascii()
	var version := hdr[0x1E]
	var fnt_off := NdsCodecScript.read_u32_le(hdr, 0x40)
	var fnt_sz := NdsCodecScript.read_u32_le(hdr, 0x44)
	var fat_off := NdsCodecScript.read_u32_le(hdr, 0x48)
	var fat_sz := NdsCodecScript.read_u32_le(hdr, 0x4C)
	var logo_crc_stored := NdsCodecScript.read_u16_le(hdr, 0x15C)
	var header_crc_stored := NdsCodecScript.read_u16_le(hdr, 0x15E)
	var logo_crc_calc := NdsCodecScript.crc16_modbus(hdr, LOGO_START, LOGO_LENGTH)
	var header_crc_calc := NdsCodecScript.crc16_modbus(hdr, 0, HEADER_CRC_LENGTH)

	result["title"] = title
	result["game_code"] = game_code
	result["maker_code"] = maker_code
	result["version"] = version
	result["logo_crc_stored"] = logo_crc_stored
	result["logo_crc_calc"] = logo_crc_calc
	result["header_crc_stored"] = header_crc_stored
	result["header_crc_calc"] = header_crc_calc
	result["fnt_offset"] = fnt_off
	result["fnt_size"] = fnt_sz
	result["fat_offset"] = fat_off
	result["fat_size"] = fat_sz

	if logo_crc_stored != logo_crc_calc or header_crc_stored != header_crc_calc:
		return _fail(
			result,
			ERR_CORRUPT,
			"NDS ROM header checksum mismatch (logo 0x%04X/0x%04X, header 0x%04X/0x%04X)." % [
				logo_crc_stored, logo_crc_calc, header_crc_stored, header_crc_calc
			]
		)

	var expected_code := str(allowed_profile.get("game_code", SUPPORTED_GAME_CODE))
	var expected_ver := int(allowed_profile.get("version", SUPPORTED_VERSION))
	var expected_maker := str(allowed_profile.get("maker_code", SUPPORTED_MAKER))
	var expected_size := int(allowed_profile.get("size", EXPECTED_ROM_SIZE))
	var expected_fat_count := int(allowed_profile.get("fat_files", EXPECTED_FAT_FILES))
	var expected_sha := str(allowed_profile.get("sha256", EXPECTED_SHA256))

	if game_code != expected_code or (not expected_maker.is_empty() and maker_code != expected_maker):
		return _fail(
			result,
			ERR_UNSUPPORTED,
			"Unsupported ROM '%s' (%s). RePhoenix currently supports EU En/Fr (%s)." % [
				title, game_code, expected_code
			]
		)

	if version != expected_ver:
		return _fail(
			result,
			ERR_WRONG_REVISION,
			"Unsupported ROM revision v%d for %s (expected v%d)." % [version, game_code, expected_ver]
		)

	if expected_size > 0 and file_size != expected_size:
		return _fail(
			result,
			ERR_TRUNCATED if file_size < expected_size else ERR_CORRUPT,
			"Unexpected ROM size %d bytes (expected %d bytes)." % [file_size, expected_size]
		)

	if fat_sz <= 0 or (fat_sz % 8) != 0 or fat_off + fat_sz > file_size:
		return _fail(result, ERR_CORRUPT, "Invalid NitroFS FAT bounds in ROM header.")
	if fnt_sz <= 0 or fnt_off + fnt_sz > file_size:
		return _fail(result, ERR_CORRUPT, "Invalid NitroFS FNT bounds in ROM header.")

	var fat_count := fat_sz >> 3
	if expected_fat_count > 0 and fat_count != expected_fat_count:
		return _fail(result, ERR_CORRUPT, "Unexpected NitroFS file count %d (expected %d)." % [fat_count, expected_fat_count])

	var f2 := FileAccess.open(rom_path, FileAccess.READ)
	if f2 == null:
		return _fail(result, ERR_IO, "Could not re-open ROM file to read FAT table.")
	f2.seek(fat_off)
	var fat_buf := f2.get_buffer(fat_sz)
	f2.close()
	if fat_buf.size() < fat_sz:
		return _fail(result, ERR_TRUNCATED, "Truncated NitroFS FAT table.")

	var entries: Array[Dictionary] = []
	for i in range(fat_count):
		var s := NdsCodecScript.read_u32_le(fat_buf, i * 8)
		var e := NdsCodecScript.read_u32_le(fat_buf, i * 8 + 4)
		if e < s or e > file_size:
			return _fail(result, ERR_CORRUPT, "NitroFS FAT entry %d out of bounds (0x%X..0x%X)." % [i, s, e])
		entries.append({"index": i, "start": s, "end": e, "size": e - s})
	result["fat_entries"] = entries

	if verify_sha256:
		var sha := NdsCodecScript.sha256_file(rom_path)
		if sha.is_empty():
			return _fail(result, ERR_IO, "Failed to compute SHA-256 checksum of ROM.")
		result["sha256"] = sha
		if not expected_sha.is_empty() and sha != expected_sha:
			return _fail(
				result,
				ERR_WRONG_REVISION,
				"ROM checksum does not match the verified AGYP v0 baseline."
			)

	result["ok"] = true
	return result


static func read_fat_file(rom_path: String, fat_entry: Dictionary) -> PackedByteArray:
	var start := int(fat_entry.get("start", 0))
	var size := int(fat_entry.get("size", 0))
	if start < 0 or size <= 0:
		return PackedByteArray()
	var f := FileAccess.open(rom_path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	var file_len := int(f.get_length())
	if start + size > file_len:
		f.close()
		return PackedByteArray()
	f.seek(start)
	var buf := f.get_buffer(size)
	f.close()
	return buf if buf.size() == size else PackedByteArray()


static func read_arm9_bytes(rom_path: String) -> PackedByteArray:
	var f := FileAccess.open(rom_path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	var file_len := int(f.get_length())
	if file_len < 0x30:
		f.close()
		return PackedByteArray()
	f.seek(0x20)
	var hdr := f.get_buffer(16)
	var arm9_off := NdsCodecScript.read_u32_le(hdr, 0)
	var arm9_size := NdsCodecScript.read_u32_le(hdr, 12)
	if arm9_off < 0 or arm9_size <= 0 or arm9_off + arm9_size > file_len:
		f.close()
		return PackedByteArray()
	f.seek(arm9_off)
	var buf := f.get_buffer(arm9_size)
	f.close()
	return buf if buf.size() == arm9_size else PackedByteArray()


static func _fail(result: Dictionary, code: String, msg: String) -> Dictionary:
	result["ok"] = false
	result["error_code"] = code
	result["error_message"] = msg
	return result
