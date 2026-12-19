class_name SseqSynth
extends RefCounted
## Pure GDScript Nintendo DS SSEQ synthesizer (Phase 3 prototype).
## Supports PCM8/PCM16/IMA-ADPCM with loop points, 7-duty PSG square wave (0..6),
## 15-bit LFSR PSG noise, up to 16 tracks, Call/Return, Jump, BeginLoop/EndLoop,
## ADSR envelope, volume/expression/pan, and safe handling of OOB instrument IDs.

const SdatReaderScript := preload("res://src/core/audio/sdat_reader.gd")

const DEFAULT_MIX_RATE := 32728.0
const PSG_DUTIES: PackedFloat32Array = [0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875]
const MAX_CALL_STACK := 8
const MAX_VOICES := 24
const TICKS_PER_QUARTER := 48.0

var mix_rate: float = DEFAULT_MIX_RATE
var _reader: SdatReaderScript
var _seq_bytes: PackedByteArray
var _bank: Dictionary = {}
var _seq_volume: float = 1.0
var _tempo: float = 120.0
var _tracks: Array[Dictionary] = []
var _voices: Array[Dictionary] = []
var _tick_accum: float = 0.0
var _active: bool = false
var _allow_jump_loop: bool = true


func _init(reader: SdatReaderScript = null, rate: float = DEFAULT_MIX_RATE) -> void:
	_reader = reader
	mix_rate = rate


func load_sequence(seq_id: int, allow_jump_loop: bool = true) -> bool:
	_active = false
	_tracks.clear()
	_voices.clear()
	if _reader == null or not _reader.is_loaded():
		return false
	var seq := _reader.get_sequence(seq_id)
	if seq.is_empty():
		return false
	_seq_bytes = seq["data"]
	_bank = seq["bank"]
	_seq_volume = float(seq["volume"]) / 127.0
	_tempo = 120.0
	_tick_accum = 0.0
	_allow_jump_loop = allow_jump_loop
	_tracks.append(_make_track(0, 0))
	_active = true
	return true


func load_synthetic_sequence(seq_bytes: PackedByteArray, bank: Dictionary, volume: int = 127, allow_jump_loop: bool = true) -> void:
	_seq_bytes = seq_bytes
	_bank = bank
	_seq_volume = float(volume) / 127.0
	_tempo = 120.0
	_tick_accum = 0.0
	_allow_jump_loop = allow_jump_loop
	_tracks.clear()
	_voices.clear()
	_tracks.append(_make_track(0, 0))
	_active = not seq_bytes.is_empty()


func is_active() -> bool:
	if not _active:
		return false
	for tr: Dictionary in _tracks:
		if not bool(tr["ended"]):
			return true
	return not _voices.is_empty()


func render_frames(num_frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(num_frames)
	if not _active:
		return out

	var ticks_per_sample := (_tempo / 60.0) * TICKS_PER_QUARTER / mix_rate
	for i in range(num_frames):
		_tick_accum += ticks_per_sample
		while _tick_accum >= 1.0:
			_tick_accum -= 1.0
			_step_tracks()
			ticks_per_sample = (_tempo / 60.0) * TICKS_PER_QUARTER / mix_rate

		var acc_l := 0.0
		var acc_r := 0.0
		var vi := _voices.size() - 1
		while vi >= 0:
			var v: Dictionary = _voices[vi]
			var sample := _step_voice(v)
			acc_l += sample * float(v["gain_l"])
			acc_r += sample * float(v["gain_r"])
			if bool(v["dead"]):
				_voices.remove_at(vi)
			vi -= 1

		var master := _seq_volume * 0.35
		out[i] = Vector2(clampf(acc_l * master, -1.0, 1.0), clampf(acc_r * master, -1.0, 1.0))
	return out


func render_sfx_wav(max_seconds: float = 2.5) -> AudioStreamWAV:
	var max_frames := int(max_seconds * mix_rate)
	var chunk := 1024
	var pcm := PackedByteArray()
	var frames_done := 0
	while frames_done < max_frames and is_active():
		var n := mini(chunk, max_frames - frames_done)
		var buf := render_frames(n)
		var base := pcm.size()
		pcm.resize(base + n * 4)
		for i in range(n):
			var l := clampi(int(buf[i].x * 32767.0), -32768, 32767)
			var r := clampi(int(buf[i].y * 32767.0), -32768, 32767)
			pcm.encode_s16(base + i * 4, l)
			pcm.encode_s16(base + i * 4 + 2, r)
		frames_done += n
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = int(mix_rate)
	wav.stereo = true
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm
	return wav


func _make_track(track_id: int, offset: int) -> Dictionary:
	return {
		"id": track_id,
		"pos": offset,
		"wait": 0,
		"ended": false,
		"inst": 0,
		"vol": 127,
		"expr": 127,
		"pan": 64,
		"mono": false,
		"call_stack": [],
		"loop_stack": [],
		"ops_guard": 0,
	}


func _step_tracks() -> void:
	for ti in range(_tracks.size()):
		var tr: Dictionary = _tracks[ti]
		if bool(tr["ended"]):
			continue
		if int(tr["wait"]) > 0:
			tr["wait"] = int(tr["wait"]) - 1
			if int(tr["wait"]) > 0:
				continue
		var guard := 0
		while not bool(tr["ended"]) and int(tr["wait"]) <= 0 and guard < 128:
			guard += 1
			_exec_track_event(tr)


func _exec_track_event(tr: Dictionary) -> void:
	var pos := int(tr["pos"])
	var sz := _seq_bytes.size()
	if pos < 0 or pos >= sz:
		tr["ended"] = true
		return
	var op := _seq_bytes[pos]
	pos += 1

	if op < 0x80: # Note event: note, velocity, varlen duration
		if pos >= sz:
			tr["ended"] = true
			return
		var vel := _seq_bytes[pos]
		pos += 1
		var dur_res := _read_varlen(pos)
		var dur := int(dur_res.x)
		pos = int(dur_res.y)
		tr["pos"] = pos
		_trigger_note(tr, op, vel, maxi(1, dur))
		return

	match op:
		0x80: # Rest
			var r := _read_varlen(pos)
			tr["wait"] = int(r.x)
			tr["pos"] = int(r.y)
		0x81: # InstrumentSwitch (bank program)
			var r := _read_varlen(pos)
			tr["inst"] = int(r.x)
			tr["pos"] = int(r.y)
		0x93: # OpenTrack (track_num, u24 offset)
			if pos + 4 <= sz:
				var tr_num := _seq_bytes[pos]
				var target := _seq_bytes[pos + 1] | (_seq_bytes[pos + 2] << 8) | (_seq_bytes[pos + 3] << 16)
				tr["pos"] = pos + 4
				if target >= 0 and target < sz and _tracks.size() < 16:
					_tracks.append(_make_track(tr_num, target))
			else:
				tr["ended"] = true
		0x94: # Jump (u24 offset)
			if pos + 3 <= sz:
				var target := _seq_bytes[pos] | (_seq_bytes[pos + 1] << 8) | (_seq_bytes[pos + 2] << 16)
				if _allow_jump_loop and target >= 0 and target < sz:
					tr["pos"] = target
					tr["wait"] = maxi(int(tr["wait"]), 0)
					# Guard against zero-duration infinite jump loops
					if target <= pos - 1:
						tr["ops_guard"] = int(tr["ops_guard"]) + 1
						if int(tr["ops_guard"]) > 64:
							tr["ended"] = true
				else:
					tr["ended"] = true
			else:
				tr["ended"] = true
		0x95: # Call (u24 offset)
			if pos + 3 <= sz:
				var target := _seq_bytes[pos] | (_seq_bytes[pos + 1] << 8) | (_seq_bytes[pos + 2] << 16)
				var stack: Array = tr["call_stack"]
				if stack.size() < MAX_CALL_STACK and target >= 0 and target < sz:
					stack.append(pos + 3)
					tr["pos"] = target
				else:
					tr["pos"] = pos + 3
			else:
				tr["ended"] = true
		0xC0: # Pan
			tr["pan"] = _seq_bytes[pos] if pos < sz else 64
			tr["pos"] = pos + 1
		0xC1: # TrackVolume
			tr["vol"] = _seq_bytes[pos] if pos < sz else 127
			tr["pos"] = pos + 1
		0xC7: # MonoPoly
			tr["mono"] = (_seq_bytes[pos] != 0) if pos < sz else false
			tr["pos"] = pos + 1
		0xD4: # BeginLoop (count)
			if pos < sz:
				var lstack: Array = tr["loop_stack"]
				lstack.append({"start": pos + 1, "remaining": _seq_bytes[pos]})
				tr["pos"] = pos + 1
			else:
				tr["ended"] = true
		0xD5: # Expression
			tr["expr"] = _seq_bytes[pos] if pos < sz else 127
			tr["pos"] = pos + 1
		0xE1: # Tempo (u16 LE)
			if pos + 2 <= sz:
				var bpm := _seq_bytes[pos] | (_seq_bytes[pos + 1] << 8)
				if bpm > 0:
					_tempo = float(bpm)
				tr["pos"] = pos + 2
			else:
				tr["ended"] = true
		0xFC: # EndLoop
			var lstack: Array = tr["loop_stack"]
			if not lstack.is_empty():
				var top: Dictionary = lstack[-1]
				var rem := int(top["remaining"])
				if rem == 0 or rem > 1:
					if rem > 1:
						top["remaining"] = rem - 1
					tr["pos"] = int(top["start"])
				else:
					lstack.pop_back()
					tr["pos"] = pos
			else:
				tr["pos"] = pos
		0xFD: # Return
			var stack: Array = tr["call_stack"]
			if not stack.is_empty():
				tr["pos"] = int(stack.pop_back())
			else:
				tr["ended"] = true
		0xFE: # DefineTracks (u16 mask)
			tr["pos"] = pos + 2
		0xFF: # EndTrack
			tr["ended"] = true
		_:
			# Consume known parameter lengths for ignored/cosmetic opcodes cleanly.
			var skip := _opcode_param_bytes(op)
			if skip < 0:
				tr["ended"] = true
			else:
				tr["pos"] = pos + skip


func _trigger_note(tr: Dictionary, midi_note: int, velocity: int, duration_ticks: int) -> void:
	tr["ops_guard"] = 0
	var nd := SdatReaderScript.resolve_note_def(_bank, int(tr["inst"]), midi_note)
	if nd.is_empty():
		return
	var ntype := int(nd.get("type", 0))
	if ntype not in [SdatReaderScript.NOTE_TYPE_PCM, SdatReaderScript.NOTE_TYPE_PSG_SQUARE, SdatReaderScript.NOTE_TYPE_PSG_NOISE]:
		return

	var base_note := float(nd.get("base_note", 60))
	var pitch_ratio := pow(2.0, (float(midi_note) - base_note) / 12.0)
	var freq_hz := 440.0 * pow(2.0, (float(midi_note) - 69.0) / 12.0)

	var wave_samples := PackedFloat32Array()
	var phase_inc := freq_hz / mix_rate
	var looped := false
	var loop_start := 0
	var duty := 0.5

	if ntype == SdatReaderScript.NOTE_TYPE_PCM:
		if _reader == null:
			return
		var war_ids: Array = _bank.get("war_ids", [])
		var slot := int(nd.get("war_slot", 0))
		if slot < 0 or slot >= war_ids.size():
			return
		var war_id := int(war_ids[slot])
		var wave := _reader.get_wave(war_id, int(nd.get("wave_id", 0)))
		if wave.is_empty():
			return
		wave_samples = wave["samples"]
		if wave_samples.is_empty():
			return
		phase_inc = (float(wave["sample_rate"]) * pitch_ratio) / mix_rate
		looped = bool(wave["looped"])
		loop_start = int(wave["loop_start"])
	elif ntype == SdatReaderScript.NOTE_TYPE_PSG_SQUARE:
		var wid := clampi(int(nd.get("wave_id", 3)), 0, PSG_DUTIES.size() - 1)
		duty = PSG_DUTIES[wid]
	else: # PSG_NOISE (15-bit LFSR)
		phase_inc = clampf(freq_hz * 8.0 / mix_rate, 0.01, 1.0)

	var samples_per_tick := mix_rate / ((_tempo / 60.0) * TICKS_PER_QUARTER)
	var dur_samples := maxi(64, int(float(duration_ticks) * samples_per_tick))

	var amp := (float(velocity) / 127.0) * (float(tr["vol"]) / 127.0) * (float(tr["expr"]) / 127.0)
	var pan_norm := float(tr["pan"]) / 127.0
	var gain_l := amp * cos(pan_norm * PI * 0.5)
	var gain_r := amp * sin(pan_norm * PI * 0.5)

	if _voices.size() >= MAX_VOICES:
		_voices.remove_at(0)

	_voices.append({
		"type": ntype,
		"samples": wave_samples,
		"looped": looped,
		"loop_start": loop_start,
		"phase": 0.0,
		"inc": phase_inc,
		"duty": duty,
		"lfsr": 0x7FFF,
		"lfsr_out": 1.0,
		"age": 0,
		"dur": dur_samples,
		"release_samples": maxi(128, int((127.0 - float(nd.get("release", 100))) * 40.0 + 160.0)),
		"sustain_level": maxf(0.15, float(nd.get("sustain", 127)) / 127.0),
		"gain_l": gain_l,
		"gain_r": gain_r,
		"dead": false,
	})


func _step_voice(v: Dictionary) -> float:
	var ntype := int(v["type"])
	var raw := 0.0
	if ntype == SdatReaderScript.NOTE_TYPE_PCM:
		var samples: PackedFloat32Array = v["samples"]
		var sz := samples.size()
		var ph := float(v["phase"])
		var i0 := int(ph)
		if i0 >= sz:
			v["dead"] = true
			return 0.0
		var i1 := i0 + 1
		if i1 >= sz:
			i1 = int(v["loop_start"]) if bool(v["looped"]) else i0
		var frac := ph - float(i0)
		raw = samples[i0] + (samples[i1] - samples[i0]) * frac
		ph += float(v["inc"])
		if ph >= float(sz):
			if bool(v["looped"]):
				var ls := float(v["loop_start"])
				var span := maxf(1.0, float(sz) - ls)
				ph = ls + fmod(ph - ls, span)
			else:
				v["dead"] = true
		v["phase"] = ph
	elif ntype == SdatReaderScript.NOTE_TYPE_PSG_SQUARE:
		var ph := float(v["phase"]) + float(v["inc"])
		if ph >= 1.0:
			ph -= floorf(ph)
		v["phase"] = ph
		raw = 0.5 if ph < float(v["duty"]) else -0.5
	else: # PSG_NOISE
		var ph := float(v["phase"]) + float(v["inc"])
		if ph >= 1.0:
			ph -= floorf(ph)
			var lfsr := int(v["lfsr"])
			var carry := lfsr & 1
			lfsr >>= 1
			if carry != 0:
				lfsr ^= 0x6000
			v["lfsr"] = lfsr
			v["lfsr_out"] = 0.4 if carry != 0 else -0.4
		v["phase"] = ph
		raw = float(v["lfsr_out"])

	var age := int(v["age"]) + 1
	v["age"] = age
	var dur := int(v["dur"])
	var env := 1.0
	if age < 32:
		env = float(age) / 32.0
	elif age > dur:
		var rel_age := age - dur
		var rel_len := int(v["release_samples"])
		if rel_age >= rel_len:
			v["dead"] = true
			return 0.0
		env = (1.0 - float(rel_age) / float(rel_len)) * float(v["sustain_level"])
	return raw * env


func _read_varlen(pos: int) -> Vector2i:
	var val := 0
	var sz := _seq_bytes.size()
	for _i in range(4):
		if pos >= sz:
			return Vector2i(val, pos)
		var b := _seq_bytes[pos]
		pos += 1
		val = (val << 7) | (b & 0x7F)
		if (b & 0x80) == 0:
			break
	return Vector2i(val, pos)


static func _opcode_param_bytes(op: int) -> int:
	if op >= 0xC0 and op <= 0xDF:
		return 1
	if op >= 0xE0 and op <= 0xE4:
		return 2
	return -1
