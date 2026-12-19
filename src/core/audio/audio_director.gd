class_name AudioDirector
extends Node
## Manages Music (worker-Thread SseqSynth -> AudioStreamGenerator) and SFX
## (cached AudioStreamWAV rendered via SseqSynth) on the Music/SFX buses.

const SdatReaderScript := preload("res://src/core/audio/sdat_reader.gd")
const SseqSynthScript := preload("res://src/core/audio/sseq_synth.gd")

const STREAM_MIX_RATE := 32728.0
const CHUNK_FRAMES := 1024
const SFX_POOL_SIZE := 4

var _reader: SdatReaderScript
var _bgm_player: AudioStreamPlayer
var _bgm_playback: AudioStreamGeneratorPlayback
var _bgm_synth: SseqSynthScript
var _bgm_thread: Thread
var _bgm_mutex := Mutex.new()
var _bgm_running: bool = false
var _bgm_current_id: int = 255

var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cache: Dictionary = {} # seq_id -> AudioStreamWAV
var _sfx_next_idx: int = 0


func _ready() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = &"Music"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = STREAM_MIX_RATE
	gen.buffer_length = 0.25
	_bgm_player.stream = gen
	add_child(_bgm_player)

	for _i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_sfx_players.append(p)


func _exit_tree() -> void:
	stop_music()


func load_sdat(path: String) -> bool:
	stop_music()
	_sfx_cache.clear()
	_reader = SdatReaderScript.new()
	return _reader.load_file(path)


func play_music(seq_id: int) -> void:
	if seq_id == 255:
		stop_music()
		return
	if _bgm_current_id == seq_id and _bgm_running:
		return
	stop_music()
	if _reader == null or not _reader.is_loaded():
		return
	if DisplayServer.get_name() == "headless":
		_bgm_current_id = seq_id
		return
	_bgm_synth = SseqSynthScript.new(_reader, STREAM_MIX_RATE)
	if not _bgm_synth.load_sequence(seq_id, true):
		return
	_bgm_current_id = seq_id
	_bgm_player.play()
	_bgm_playback = _bgm_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _bgm_playback == null:
		return
	_bgm_mutex.lock()
	_bgm_running = true
	_bgm_mutex.unlock()
	_bgm_thread = Thread.new()
	_bgm_thread.start(_bgm_thread_loop)


func stop_music() -> void:
	_bgm_mutex.lock()
	_bgm_running = false
	_bgm_mutex.unlock()
	if _bgm_thread != null and _bgm_thread.is_started():
		_bgm_thread.wait_to_finish()
		_bgm_thread = null
	if _bgm_player != null:
		_bgm_player.stop()
	_bgm_playback = null
	_bgm_current_id = 255


func pause_music(paused: bool) -> void:
	if _bgm_player != null:
		_bgm_player.stream_paused = paused


func play_sfx(seq_id: int) -> void:
	if _reader == null or not _reader.is_loaded() or DisplayServer.get_name() == "headless":
		return
	var wav: AudioStreamWAV = _sfx_cache.get(seq_id, null)
	if wav == null:
		var synth := SseqSynthScript.new(_reader, STREAM_MIX_RATE)
		if not synth.load_sequence(seq_id, false):
			return
		wav = synth.render_sfx_wav(2.0)
		_sfx_cache[seq_id] = wav
	var p := _sfx_players[_sfx_next_idx]
	_sfx_next_idx = (_sfx_next_idx + 1) % _sfx_players.size()
	p.stream = wav
	p.play()


func _bgm_thread_loop() -> void:
	while true:
		_bgm_mutex.lock()
		var keep_going := _bgm_running
		_bgm_mutex.unlock()
		if not keep_going or _bgm_playback == null:
			break
		var avail := _bgm_playback.get_frames_available()
		if avail >= CHUNK_FRAMES:
			var frames := _bgm_synth.render_frames(CHUNK_FRAMES)
			_bgm_playback.push_buffer(frames)
		else:
			OS.delay_msec(8)
