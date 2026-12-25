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
var _voice_count: int = 0
var _v_type := PackedInt32Array()
var _v_samples: Array[PackedFloat32Array] = []
var _v_len := PackedInt32Array()
var _v_looped := PackedByteArray()
var _v_loop_start := PackedInt32Array()
var _v_phase := PackedFloat64Array()
var _v_inc := PackedFloat64Array()
var _v_duty := PackedFloat32Array()
var _v_lfsr := PackedInt32Array()
var _v_lfsr_out := PackedFloat32Array()
var _v_age := PackedInt32Array()
var _v_dur := PackedInt32Array()
var _v_rel_len := PackedInt32Array()
var _v_sustain := PackedFloat32Array()
var _v_gain_l := PackedFloat32Array()
var _v_gain_r := PackedFloat32Array()
var _tick_accum: float = 0.0
var _active: bool = false
var _allow_jump_loop: bool = true


func _init(reader: SdatReaderScript = null, rate: float = DEFAULT_MIX_RATE) -> void:
	_reader = reader
	mix_rate = rate
	_v_type.resize(MAX_VOICES)
	_v_samples.resize(MAX_VOICES)
	_v_len.resize(MAX_VOICES)
	_v_looped.resize(MAX_VOICES)
	_v_loop_start.resize(MAX_VOICES)
	_v_phase.resize(MAX_VOICES)
	_v_inc.resize(MAX_VOICES)
	_v_duty.resize(MAX_VOICES)
	_v_lfsr.resize(MAX_VOICES)
	_v_lfsr_out.resize(MAX_VOICES)
	_v_age.resize(MAX_VOICES)
	_v_dur.resize(MAX_VOICES)
	_v_rel_len.resize(MAX_VOICES)
	_v_sustain.resize(MAX_VOICES)
	_v_gain_l.resize(MAX_VOICES)
	_v_gain_r.resize(MAX_VOICES)


func load_sequence(seq_id: int, allow_jump_loop: bool = true) -> bool:
	_active = false
	_tracks.clear()
	_voice_count = 0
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
	_voice_count = 0
	_tracks.append(_make_track(0, 0))
	_active = not seq_bytes.is_empty()


func is_active() -> bool:
	if not _active:
		return false
	for tr: Dictionary in _tracks:
		if not bool(tr["ended"]):
			return true
	return _voice_count > 0


func render_frames(num_frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(num_frames)
	if not _active:
		return out

	var t_pcm := SdatReaderScript.NOTE_TYPE_PCM
	var t_sq := SdatReaderScript.NOTE_TYPE_PSG_SQUARE
	var master := _seq_volume * 0.35
	var ticks_per_sample := (_tempo / 60.0) * TICKS_PER_QUARTER / mix_rate

	for i in range(num_frames):
		_tick_accum += ticks_per_sample
		while _tick_accum >= 1.0:
			_tick_accum -= 1.0
			_step_tracks()
			ticks_per_sample = (_tempo / 60.0) * TICKS_PER_QUARTER / mix_rate

		var acc_l := 0.0
		var acc_r := 0.0
		var vi := _voice_count - 1
		while vi >= 0:
			var ntype := _v_type[vi]
			var raw := 0.0
			var dead := false
			if ntype == t_pcm:
				var samples: PackedFloat32Array = _v_samples[vi]
				var sz := _v_len[vi]
				var ph := _v_phase[vi]
				var i0 := int(ph)
				if i0 >= sz:
					dead = true
				else:
					var i1 := i0 + 1
					var is_looped := _v_looped[vi] != 0
					if i1 >= sz:
						i1 = _v_loop_start[vi] if is_looped else i0
					var frac := ph - float(i0)
					raw = samples[i0] + (samples[i1] - samples[i0]) * frac
					ph += _v_inc[vi]
					if ph >= float(sz):
						if is_looped:
							var ls := float(_v_loop_start[vi])
							var span := maxf(1.0, float(sz) - ls)
							ph = ls + fmod(ph - ls, span)
						else:
							dead = true
					_v_phase[vi] = ph
			elif ntype == t_sq:
				var ph := _v_phase[vi] + _v_inc[vi]
				if ph >= 1.0:
					ph -= floorf(ph)
				_v_phase[vi] = ph
				raw = 0.5 if ph < _v_duty[vi] else -0.5
			else: # PSG_NOISE (15-bit LFSR)
				var ph := _v_phase[vi] + _v_inc[vi]
				if ph >= 1.0:
					ph -= floorf(ph)
					var lfsr := _v_lfsr[vi]
					var carry := lfsr & 1
					lfsr >>= 1
					if carry != 0:
						lfsr ^= 0x6000
					_v_lfsr[vi] = lfsr
					_v_lfsr_out[vi] = 0.4 if carry != 0 else -0.4
				_v_phase[vi] = ph
				raw = _v_lfsr_out[vi]

			if not dead:
				var age := _v_age[vi] + 1
				_v_age[vi] = age
				var dur := _v_dur[vi]
				var env := 1.0
				if age < 32:
					env = float(age) * 0.03125
				elif age > dur:
					var rel_age := age - dur
					var rel_len := _v_rel_len[vi]
					if rel_age >= rel_len:
						dead = true
					else:
						env = (1.0 - float(rel_age) / float(rel_len)) * _v_sustain[vi]
				if not dead:
					var s := raw * env
					acc_l += s * _v_gain_l[vi]
					acc_r += s * _v_gain_r[vi]

			if dead:
				var last := _voice_count - 1
				if vi != last:
					_copy_voice(last, vi)
				_voice_count = last
			vi -= 1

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

	var vi: int
	if _voice_count >= MAX_VOICES:
		# Steal oldest voice (lowest slot shifted out, or highest age).
		vi = 0
		var max_age := _v_age[0]
		for k in range(1, _voice_count):
			if _v_age[k] > max_age:
				max_age = _v_age[k]
				vi = k
	else:
		vi = _voice_count
		_voice_count += 1

	_v_type[vi] = ntype
	_v_samples[vi] = wave_samples
	_v_len[vi] = wave_samples.size()
	_v_looped[vi] = 1 if looped else 0
	_v_loop_start[vi] = loop_start
	_v_phase[vi] = 0.0
	_v_inc[vi] = phase_inc
	_v_duty[vi] = duty
	_v_lfsr[vi] = 0x7FFF
	_v_lfsr_out[vi] = 1.0
	_v_age[vi] = 0
	_v_dur[vi] = dur_samples
	_v_rel_len[vi] = maxi(128, int((127.0 - float(nd.get("release", 100))) * 40.0 + 160.0))
	_v_sustain[vi] = maxf(0.15, float(nd.get("sustain", 127)) / 127.0)
	_v_gain_l[vi] = gain_l
	_v_gain_r[vi] = gain_r


func _copy_voice(src: int, dst: int) -> void:
	_v_type[dst] = _v_type[src]
	_v_samples[dst] = _v_samples[src]
	_v_len[dst] = _v_len[src]
	_v_looped[dst] = _v_looped[src]
	_v_loop_start[dst] = _v_loop_start[src]
	_v_phase[dst] = _v_phase[src]
	_v_inc[dst] = _v_inc[src]
	_v_duty[dst] = _v_duty[src]
	_v_lfsr[dst] = _v_lfsr[src]
	_v_lfsr_out[dst] = _v_lfsr_out[src]
	_v_age[dst] = _v_age[src]
	_v_dur[dst] = _v_dur[src]
	_v_rel_len[dst] = _v_rel_len[src]
	_v_sustain[dst] = _v_sustain[src]
	_v_gain_l[dst] = _v_gain_l[src]
	_v_gain_r[dst] = _v_gain_r[src]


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
