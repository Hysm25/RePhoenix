class_name SdatReader
extends RefCounted
## Lightweight pure GDScript reader for Nintendo DS SDAT archives (Phase 3).
## Decodes INFO/FAT lookups, SSEQ byte slices, SBNK instruments (types 1/16/17),
## and SWAR/SWAV waveforms (PCM8, PCM16, IMA-ADPCM) with exact loop metadata.

const NdsCodecScript := preload("res://src/core/import/nds_codec.gd")

const NOTE_TYPE_PCM := 1
const NOTE_TYPE_PSG_SQUARE := 2
const NOTE_TYPE_PSG_NOISE := 3

const IMA_INDEX_TABLE: PackedInt32Array = [
	-1, -1, -1, -1, 2, 4, 6, 8,
	-1, -1, -1, -1, 2, 4, 6, 8,
]
const IMA_STEP_TABLE: PackedInt32Array = [
	7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45,
	50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230,
	253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963,
	1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327,
	3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442,
	11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794,
	32767,
]

var _data: PackedByteArray
var _info_off: int = 0
var _fat_off: int = 0
var _fat_count: int = 0
var _seq_tbl_off: int = 0
var _bnk_tbl_off: int = 0
var _war_tbl_off: int = 0
var _seq_count: int = 0
var _bnk_count: int = 0
var _war_count: int = 0
var _ok: bool = false
var _wave_cache: Dictionary = {} # "war_id:wave_id" -> wave dict
var _bank_cache: Dictionary = {} # bank_id -> bank dict


func load_bytes(data: PackedByteArray) -> bool:
	_ok = false
	_wave_cache.clear()
	_bank_cache.clear()
	if data.size() < 0x40:
		return false
	if data.slice(0, 4).get_string_from_ascii() != "SDAT":
		return false
	_data = data
	_info_off = NdsCodecScript.read_u32_le(data, 0x18)
	_fat_off = NdsCodecScript.read_u32_le(data, 0x20)
	if _info_off + 0x40 > data.size() or _fat_off + 12 > data.size():
		return false
	_fat_count = NdsCodecScript.read_u32_le(data, _fat_off + 8)

	var seq_rel := NdsCodecScript.read_u32_le(data, _info_off + 0x08)
	var bnk_rel := NdsCodecScript.read_u32_le(data, _info_off + 0x10)
	var war_rel := NdsCodecScript.read_u32_le(data, _info_off + 0x14)
	if seq_rel > 0:
		_seq_tbl_off = _info_off + seq_rel
		_seq_count = NdsCodecScript.read_u32_le(data, _seq_tbl_off)
	if bnk_rel > 0:
		_bnk_tbl_off = _info_off + bnk_rel
		_bnk_count = NdsCodecScript.read_u32_le(data, _bnk_tbl_off)
	if war_rel > 0:
		_war_tbl_off = _info_off + war_rel
		_war_count = NdsCodecScript.read_u32_le(data, _war_tbl_off)
	_ok = true
	return true


func load_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	return load_bytes(FileAccess.get_file_as_bytes(path))


func is_loaded() -> bool:
	return _ok


func get_sequence(seq_id: int) -> Dictionary:
	if not _ok or seq_id < 0 or seq_id >= _seq_count:
		return {}
	var ptr := NdsCodecScript.read_u32_le(_data, _seq_tbl_off + 4 + seq_id * 4)
	if ptr == 0:
		return {}
	var rec := _info_off + ptr
	if rec + 12 > _data.size():
		return {}
	var file_id := NdsCodecScript.read_u32_le(_data, rec)
	var bank_id := NdsCodecScript.read_u16_le(_data, rec + 4)
	var volume := _data[rec + 6]
	var sseq := _get_fat_slice(file_id)
	if sseq.size() < 0x1C or sseq.slice(0, 4).get_string_from_ascii() != "SSEQ":
		return {}
	var data_off := NdsCodecScript.read_u32_le(sseq, 0x18)
	if data_off >= sseq.size():
		return {}
	var bank := get_bank(bank_id)
	return {
		"seq_id": seq_id,
		"bank_id": bank_id,
		"volume": volume,
		"data": sseq.slice(data_off),
		"bank": bank,
	}


func get_bank(bank_id: int) -> Dictionary:
	if _bank_cache.has(bank_id):
		return _bank_cache[bank_id]
	if not _ok or bank_id < 0 or bank_id >= _bnk_count:
		return {}
	var ptr := NdsCodecScript.read_u32_le(_data, _bnk_tbl_off + 4 + bank_id * 4)
	if ptr == 0:
		return {}
	var rec := _info_off + ptr
	if rec + 12 > _data.size():
		return {}
	var file_id := NdsCodecScript.read_u32_le(_data, rec)
	var war_ids: Array[int] = []
	for s in range(4):
		var wid := NdsCodecScript.read_u16_le(_data, rec + 4 + s * 2)
		war_ids.append(-1 if wid == 0xFFFF else wid)
	var sbnk := _get_fat_slice(file_id)
	if sbnk.size() < 0x3C or sbnk.slice(0, 4).get_string_from_ascii() != "SBNK":
		return {}
	var n_inst := NdsCodecScript.read_u32_le(sbnk, 0x38)
	var instruments: Array = []
	instruments.resize(n_inst)
	for i in range(n_inst):
		if 0x3C + (i + 1) * 4 > sbnk.size():
			break
		var frec := NdsCodecScript.read_u32_le(sbnk, 0x3C + i * 4)
		var itype := frec & 0xFF
		var ioff := frec >> 8
		if itype == 0 or ioff >= sbnk.size():
			instruments[i] = null
		elif itype in [1, 2, 3, 4, 5]:
			instruments[i] = {"kind": "single", "note": _parse_note_def(sbnk, ioff, itype)}
		elif itype == 16 and ioff + 2 <= sbnk.size():
			var lower := sbnk[ioff]
			var upper := sbnk[ioff + 1]
			var defs: Array[Dictionary] = []
			var pos := ioff + 2
			var count := maxi(0, upper - lower + 1)
			for _k in range(count):
				if pos + 12 > sbnk.size():
					break
				var nt := NdsCodecScript.read_u16_le(sbnk, pos)
				defs.append(_parse_note_def(sbnk, pos + 2, nt))
				pos += 12
			instruments[i] = {"kind": "range", "lower": lower, "upper": upper, "defs": defs}
		elif itype == 17 and ioff + 8 <= sbnk.size():
			var max_notes: Array[int] = []
			for k in range(8):
				max_notes.append(sbnk[ioff + k])
			var defs: Array[Dictionary] = []
			var pos := ioff + 8
			for k in range(8):
				var mn := max_notes[k]
				if mn == 0:
					continue
				if pos + 12 > sbnk.size():
					break
				var nt := NdsCodecScript.read_u16_le(sbnk, pos)
				defs.append({"max_note": mn, "note": _parse_note_def(sbnk, pos + 2, nt)})
				pos += 12
				if mn >= 127:
					break
			instruments[i] = {"kind": "regional", "regions": defs}
		else:
			instruments[i] = null
	var bank := {"bank_id": bank_id, "war_ids": war_ids, "instruments": instruments}
	_bank_cache[bank_id] = bank
	return bank


static func resolve_note_def(bank: Dictionary, inst_id: int, midi_note: int) -> Dictionary:
	var insts: Array = bank.get("instruments", [])
	if inst_id < 0 or inst_id >= insts.size():
		return {}
	var inst: Variant = insts[inst_id]
	if typeof(inst) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = inst
	var kind := str(d.get("kind", ""))
	if kind == "single":
		return d.get("note", {})
	if kind == "range":
		var lower := int(d["lower"])
		var defs: Array = d["defs"]
		var idx := midi_note - lower
		if idx >= 0 and idx < defs.size():
			return defs[idx]
		return {}
	if kind == "regional":
		for reg: Dictionary in d["regions"]:
			if midi_note <= int(reg["max_note"]):
				return reg["note"]
		return {}
	return {}


func get_wave(war_id: int, wave_id: int) -> Dictionary:
	if war_id < 0 or war_id >= _war_count or wave_id < 0:
		return {}
	var key := "%d:%d" % [war_id, wave_id]
	if _wave_cache.has(key):
		return _wave_cache[key]
	var ptr := NdsCodecScript.read_u32_le(_data, _war_tbl_off + 4 + war_id * 4)
	if ptr == 0:
		return {}
	var rec := _info_off + ptr
	if rec + 4 > _data.size():
		return {}
	var file_id := NdsCodecScript.read_u32_le(_data, rec)
	var swar := _get_fat_slice(file_id)
	if swar.size() < 0x3C or swar.slice(0, 4).get_string_from_ascii() != "SWAR":
		return {}
	var n_waves := NdsCodecScript.read_u32_le(swar, 0x38)
	if wave_id >= n_waves or 0x3C + (wave_id + 1) * 4 > swar.size():
		return {}
	var w_off := NdsCodecScript.read_u32_le(swar, 0x3C + wave_id * 4)
	if w_off + 12 > swar.size():
		return {}
	var w_end := swar.size()
	if wave_id + 1 < n_waves:
		var next_off := NdsCodecScript.read_u32_le(swar, 0x3C + (wave_id + 1) * 4)
		if next_off > w_off and next_off <= swar.size():
			w_end = next_off
	var w_type := swar[w_off]
	var is_looped := swar[w_off + 1] != 0
	var sample_rate := float(NdsCodecScript.read_u16_le(swar, w_off + 2))
	var loop_off_words := NdsCodecScript.read_u16_le(swar, w_off + 6)
	var payload := swar.slice(w_off + 12, w_end)
	var decoded := decode_swav_to_float(payload, w_type)
	var loop_start_samples := 0
	if is_looped:
		if w_type == 0:
			loop_start_samples = loop_off_words * 4
		elif w_type == 1:
			loop_start_samples = loop_off_words * 2
		elif w_type == 2:
			loop_start_samples = maxi(0, (loop_off_words - 1) * 8)
	var wave := {
		"samples": decoded,
		"sample_rate": sample_rate if sample_rate > 0.0 else 16384.0,
		"looped": is_looped and loop_start_samples < decoded.size(),
		"loop_start": mini(loop_start_samples, maxi(0, decoded.size() - 1)),
	}
	_wave_cache[key] = wave
	return wave


static func decode_swav_to_float(payload: PackedByteArray, wave_type: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if wave_type == 0: # Signed PCM8
		out.resize(payload.size())
		for i in range(payload.size()):
			var b := payload[i]
			var s := b - 256 if b >= 128 else b
			out[i] = float(s) / 128.0
		return out
	if wave_type == 1: # Signed PCM16 LE
		var n := payload.size() >> 1
		out.resize(n)
		for i in range(n):
			var v := payload[i * 2] | (payload[i * 2 + 1] << 8)
			if v >= 32768:
				v -= 65536
			out[i] = float(v) / 32768.0
		return out
	if wave_type == 2 and payload.size() >= 4: # IMA-ADPCM
		var init_val := payload[0] | (payload[1] << 8)
		if init_val >= 32768:
			init_val -= 65536
		var step_idx := clampi(payload[2], 0, 88)
		var sample_count := (payload.size() - 4) * 2 + 1
		out.resize(sample_count)
		out[0] = float(init_val) / 32768.0
		var predictor := init_val
		var oi := 1
		for bi in range(4, payload.size()):
			var byte := payload[bi]
			for shift: int in [0, 4]:
				var nibble: int = (byte >> shift) & 0x0F
				var step := IMA_STEP_TABLE[step_idx]
				var diff := step >> 3
				if (nibble & 1) != 0:
					diff += step >> 2
				if (nibble & 2) != 0:
					diff += step >> 1
				if (nibble & 4) != 0:
					diff += step
				if (nibble & 8) != 0:
					predictor -= diff
				else:
					predictor += diff
				predictor = clampi(predictor, -32768, 32767)
				step_idx = clampi(step_idx + IMA_INDEX_TABLE[nibble], 0, 88)
				out[oi] = float(predictor) / 32768.0
				oi += 1
		return out
	return out


func _parse_note_def(sbnk: PackedByteArray, off: int, note_type: int) -> Dictionary:
	if off + 10 > sbnk.size():
		return {}
	return {
		"type": note_type,
		"wave_id": NdsCodecScript.read_u16_le(sbnk, off),
		"war_slot": NdsCodecScript.read_u16_le(sbnk, off + 2),
		"base_note": sbnk[off + 4],
		"attack": sbnk[off + 5],
		"decay": sbnk[off + 6],
		"sustain": sbnk[off + 7],
		"release": sbnk[off + 8],
		"pan": sbnk[off + 9],
	}


func _get_fat_slice(file_id: int) -> PackedByteArray:
	if file_id < 0 or file_id >= _fat_count:
		return PackedByteArray()
	var rec := _fat_off + 12 + file_id * 16
	if rec + 8 > _data.size():
		return PackedByteArray()
	var start := NdsCodecScript.read_u32_le(_data, rec)
	var size := NdsCodecScript.read_u32_le(_data, rec + 4)
	if start + size > _data.size():
		return PackedByteArray()
	return _data.slice(start, start + size)
