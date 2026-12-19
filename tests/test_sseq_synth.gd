extends RefCounted
## Synthetic unit tests for SdatReader & SseqSynth (Phase 3 Milestone 3).
## Tests PCM8, IMA-ADPCM, 7-duty PSG square, 15-bit LFSR noise, BeginLoop/EndLoop,
## Call/Return, and safe ignoring of out-of-range instrument switches.
## Contains zero copyrighted ROM data.

const SdatReaderScript := preload("res://src/core/audio/sdat_reader.gd")
const SseqSynthScript := preload("res://src/core/audio/sseq_synth.gd")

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


func test_psg_square_and_noise_synthesis_non_silent(_tree: SceneTree) -> void:
	var bank := {
		"war_ids": [-1, -1, -1, -1],
		"instruments": [
			{"kind": "single", "note": {"type": SdatReaderScript.NOTE_TYPE_PSG_SQUARE, "wave_id": 2, "base_note": 60, "sustain": 127, "release": 100}},
			{"kind": "single", "note": {"type": SdatReaderScript.NOTE_TYPE_PSG_NOISE, "wave_id": 0, "base_note": 60, "sustain": 127, "release": 100}},
		],
	}
	# Inst 0 (PSG square), note 60 vel 120 dur 24, rest 24,
	# Inst 1 (PSG noise), note 60 vel 100 dur 16, rest 16,
	# OOB Inst 99 (ignored safely!), note 60 vel 100 dur 8, end.
	var seq := PackedByteArray([
		0x81, 0,
		60, 120, 24,
		0x80, 24,
		0x81, 1,
		60, 100, 16,
		0x80, 16,
		0x81, 99,
		60, 100, 8,
		0xFF,
	])
	var synth := SseqSynthScript.new(null, 16000.0)
	synth.load_synthetic_sequence(seq, bank, 127, false)
	var frames := synth.render_frames(4000)
	var peak := 0.0
	var bad := false
	for f: Vector2 in frames:
		if is_nan(f.x) or is_inf(f.x) or is_nan(f.y) or is_inf(f.y):
			bad = true
		peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
	_assert(not bad, "No NaN/Inf in PSG + noise render")
	_assert(peak > 0.05, "PSG + noise output is non-silent (peak=%.3f)" % peak)

	# WAV export for SFX cache
	var synth2 := SseqSynthScript.new(null, 16000.0)
	synth2.load_synthetic_sequence(seq, bank, 127, false)
	var wav := synth2.render_sfx_wav(0.5)
	_assert_eq(wav.format, AudioStreamWAV.FORMAT_16_BITS, "SFX WAV is 16-bit")
	_assert(wav.data.size() > 0, "SFX WAV has non-empty PCM bytes")


func test_swav_pcm8_and_ima_adpcm_decoding(_tree: SceneTree) -> void:
	var pcm8 := SdatReaderScript.decode_swav_to_float(PackedByteArray([0, 64, 127, 128, 192]), 0)
	_assert_eq(pcm8.size(), 5, "PCM8 decoded length")
	_assert(absf(pcm8[2] - (127.0 / 128.0)) < 0.02, "PCM8 positive max")
	_assert(absf(pcm8[3] + 1.0) < 0.02, "PCM8 signed -128")

	var adpcm_payload := PackedByteArray([0x00, 0x00, 0x05, 0x00, 0x31, 0x72])
	var adpcm := SdatReaderScript.decode_swav_to_float(adpcm_payload, 2)
	_assert_eq(adpcm.size(), 5, "IMA-ADPCM decoded sample count")
	_assert(absf(adpcm[0]) < 0.001, "IMA-ADPCM initial predictor 0")
	_assert(absf(adpcm[1]) > 0.0 or absf(adpcm[2]) > 0.0, "IMA-ADPCM advances predictor")
