class_name NdsCodec
extends RefCounted
## Pure GDScript binary codecs and checksum helpers for NDS ROM parsing (Phase 2B).
## All routines bounds-check inputs and enforce optional output size caps so
## malformed or hostile ROMs cannot trigger unbounded allocations.

const DEFAULT_MAX_DECOMPRESSED_BYTES := 16 * 1024 * 1024
const RGB555_MASK := 0x7FFF


static func crc16_modbus(data: PackedByteArray, start: int = 0, length: int = -1) -> int:
	var end := data.size() if length < 0 else mini(data.size(), start + length)
	if start < 0 or start >= end:
		return 0xFFFF
	var crc := 0xFFFF
	for i in range(start, end):
		crc ^= data[i]
		for _bit in range(8):
			if (crc & 1) != 0:
				crc = (crc >> 1) ^ 0xA001
			else:
				crc >>= 1
	return crc & 0xFFFF


static func lz10_decompress(
	src: PackedByteArray,
	start: int = 0,
	length: int = -1,
	max_output_bytes: int = DEFAULT_MAX_DECOMPRESSED_BYTES
) -> PackedByteArray:
	var end := src.size() if length < 0 else mini(src.size(), start + length)
	if start < 0 or start + 4 > end or src[start] != 0x10:
		return PackedByteArray()
	var out_size := src[start + 1] | (src[start + 2] << 8) | (src[start + 3] << 16)
	if out_size <= 0 or out_size > max_output_bytes:
		return PackedByteArray()

	var out := PackedByteArray()
	out.resize(out_size)
	var i := start + 4
	var o := 0
	while o < out_size:
		if i >= end:
			return PackedByteArray()
		var flags := src[i]
		i += 1
		for bit in range(8):
			if o >= out_size:
				break
			if (flags & (0x80 >> bit)) != 0:
				if i + 1 >= end:
					return PackedByteArray()
				var b1 := src[i]
				var b2 := src[i + 1]
				i += 2
				var ln := (b1 >> 4) + 3
				var disp := (((b1 & 0x0F) << 8) | b2) + 1
				var copy_pos := o - disp
				if copy_pos < 0:
					return PackedByteArray()
				var limit := mini(ln, out_size - o)
				for c in range(limit):
					out[o] = out[copy_pos + c]
					o += 1
			else:
				if i >= end:
					return PackedByteArray()
				out[o] = src[i]
				i += 1
				o += 1
	return out


static func derle_16bit(src: PackedByteArray, start: int, expected_bytes: int, end_limit: int = -1) -> PackedByteArray:
	var end := src.size() if end_limit < 0 else mini(src.size(), end_limit)
	if start < 0 or expected_bytes <= 0 or (expected_bytes & 1) != 0 or start >= end:
		return PackedByteArray()
	var out := PackedByteArray()
	out.resize(expected_bytes)
	var i := start
	var o := 0
	while o < expected_bytes:
		if i + 1 >= end:
			return PackedByteArray()
		var ctrl := src[i] | (src[i + 1] << 8)
		i += 2
		var count := ctrl & 0x7FFF
		if count == 0:
			return PackedByteArray()
		var byte_count := count * 2
		if (ctrl & 0x8000) != 0:
			if i + 1 >= end:
				return PackedByteArray()
			var lo := src[i]
			var hi := src[i + 1]
			i += 2
			var limit := mini(o + byte_count, expected_bytes)
			while o < limit:
				out[o] = lo
				out[o + 1] = hi
				o += 2
		else:
			if i + byte_count > end:
				return PackedByteArray()
			var copy_len := mini(byte_count, expected_bytes - o)
			for k in range(copy_len):
				out[o + k] = src[i + k]
			i += byte_count
			o += copy_len
	return out


static func build_rgb555_palette_lut(
	pal_bytes: PackedByteArray,
	transparent_index_zero: bool = true,
	subpalette_size: int = 0
) -> PackedInt32Array:
	var count := pal_bytes.size() >> 1
	var lut := PackedInt32Array()
	lut.resize(maxi(count, 256))
	for i in range(count):
		var c := (pal_bytes[i * 2] | (pal_bytes[i * 2 + 1] << 8)) & RGB555_MASK
		var r := int(((c & 31) * 255) / 31)
		var g := int((((c >> 5) & 31) * 255) / 31)
		var b := int((((c >> 10) & 31) * 255) / 31)
		var is_transparent := false
		if transparent_index_zero:
			is_transparent = ((i % subpalette_size) == 0) if subpalette_size > 0 else (i == 0)
		var a := 0 if is_transparent else 255
		lut[i] = r | (g << 8) | (b << 16) | (a << 24)
	return lut


static func read_u16_le(data: PackedByteArray, offset: int) -> int:
	return data[offset] | (data[offset + 1] << 8)


static func read_u32_le(data: PackedByteArray, offset: int) -> int:
	return data[offset] | (data[offset + 1] << 8) | (data[offset + 2] << 16) | (data[offset + 3] << 24)


static func sha256_file(path: String) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	const CHUNK := 1024 * 1024
	while not f.eof_reached():
		var buf := f.get_buffer(CHUNK)
		if buf.is_empty():
			break
		ctx.update(buf)
	f.close()
	return ctx.finish().hex_encode()


static func sha256_bytes(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	ctx.update(data)
	return ctx.finish().hex_encode()
