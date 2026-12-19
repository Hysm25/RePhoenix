class_name SettingsService
extends RefCounted
## Versioned user settings stored in a ConfigFile (default: user://settings.cfg).
## Keeps safe defaults aligned with D-05 (nearest-neighbor default, smoothing/CRT off),
## D-10 (optional QoL), and D-11 (English default, future locales ready).

const DEFAULT_PATH := "user://settings.cfg"
const SCHEMA_VERSION := 1
const SUPPORTED_LOCALES: PackedStringArray = ["en", "fr", "ar"]

const DEFAULTS := {
	"meta/schema_version": SCHEMA_VERSION,
	"general/locale": "en",
	"display/fullscreen": false,
	"display/integer_scaling": true,
	"display/smoothing_filter": false,
	"display/crt_filter": false,
	"audio/master_volume": 1.0,
	"audio/music_volume": 0.85,
	"audio/sfx_volume": 0.9,
	"audio/voice_volume": 1.0,
	"accessibility/optional_fast_text": false,
}

var _path: String
var _values: Dictionary = {}


func _init(settings_path: String = DEFAULT_PATH) -> void:
	_path = settings_path
	reset_to_defaults()


func reset_to_defaults() -> void:
	_values = DEFAULTS.duplicate(true)


func get_path() -> String:
	return _path


func get_value(key: String, fallback: Variant = null) -> Variant:
	if _values.has(key):
		return _values[key]
	if fallback != null:
		return fallback
	return DEFAULTS.get(key, null)


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		push_warning("SettingsService: ignoring unknown key '%s'" % key)
		return
	_values[key] = _sanitize(key, value)


func get_all() -> Dictionary:
	return _values.duplicate(true)


func load_from_disk() -> Error:
	reset_to_defaults()
	if not FileAccess.file_exists(_path):
		return ERR_FILE_NOT_FOUND
	var cfg := ConfigFile.new()
	var err := cfg.load(_path)
	if err != OK:
		return err
	if not cfg.has_section_key("meta", "schema_version"):
		return ERR_FILE_CORRUPT
	var raw_version: Variant = cfg.get_value("meta", "schema_version")
	if typeof(raw_version) != TYPE_INT or int(raw_version) <= 0:
		return ERR_FILE_CORRUPT
	if int(raw_version) > SCHEMA_VERSION:
		# Do not overwrite/misinterpret settings from a newer schema version.
		return ERR_FILE_UNRECOGNIZED
	for full_key: String in DEFAULTS.keys():
		if full_key == "meta/schema_version":
			continue
		var parts := full_key.split("/")
		if cfg.has_section_key(parts[0], parts[1]):
			_values[full_key] = _sanitize(full_key, cfg.get_value(parts[0], parts[1]))
	_values["meta/schema_version"] = SCHEMA_VERSION
	return OK


func save_to_disk() -> Error:
	var base_dir := _path.get_base_dir()
	var abs_dir := ProjectSettings.globalize_path(base_dir)
	var mk_err := DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return mk_err

	var cfg := ConfigFile.new()
	for full_key: String in DEFAULTS.keys():
		var parts := full_key.split("/")
		var val: Variant = SCHEMA_VERSION if full_key == "meta/schema_version" else _values.get(full_key, DEFAULTS[full_key])
		cfg.set_value(parts[0], parts[1], val)

	var tmp_path := _path + ".tmp"
	var err := cfg.save(tmp_path)
	if err != OK:
		return err

	# Read-back verify the staged file before replacing the live settings file.
	var verify := ConfigFile.new()
	var verify_err := verify.load(tmp_path)
	if verify_err != OK or int(verify.get_value("meta", "schema_version", 0)) != SCHEMA_VERSION:
		_remove_if_exists(tmp_path)
		return verify_err if verify_err != OK else ERR_FILE_CORRUPT

	var dir := DirAccess.open(base_dir)
	if dir == null:
		_remove_if_exists(tmp_path)
		return ERR_CANT_OPEN

	var file_name := _path.get_file()
	var tmp_name := tmp_path.get_file()
	var rename_err := dir.rename(tmp_name, file_name)
	if rename_err == OK:
		return OK

	# Fallback for filesystems where rename refuses to overwrite an existing target.
	var bak_name := file_name + ".bak"
	if dir.file_exists(bak_name):
		dir.remove(bak_name)
	var moved_old := false
	if dir.file_exists(file_name):
		if dir.rename(file_name, bak_name) != OK:
			dir.remove(tmp_name)
			return rename_err
		moved_old = true

	var second_err := dir.rename(tmp_name, file_name)
	if second_err == OK:
		if moved_old:
			dir.remove(bak_name)
		return OK

	# Restore previous live file if replacement failed.
	dir.remove(tmp_name)
	if moved_old:
		dir.rename(bak_name, file_name)
	return second_err


func apply_audio_buses() -> void:
	_apply_bus_volume("Master", float(get_value("audio/master_volume", DEFAULTS["audio/master_volume"])))
	_apply_bus_volume("Music", float(get_value("audio/music_volume", DEFAULTS["audio/music_volume"])))
	_apply_bus_volume("SFX", float(get_value("audio/sfx_volume", DEFAULTS["audio/sfx_volume"])))
	_apply_bus_volume("Voice", float(get_value("audio/voice_volume", DEFAULTS["audio/voice_volume"])))


func _remove_if_exists(path: String) -> void:
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_path)


func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var clamped := clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, clamped <= 0.0001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clamped, 0.0001)))


func _sanitize(key: String, value: Variant) -> Variant:
	match key:
		"general/locale":
			if typeof(value) != TYPE_STRING:
				return DEFAULTS[key]
			var tag := str(value).to_lower()
			return tag if SUPPORTED_LOCALES.has(tag) else "en"
		"audio/master_volume", "audio/music_volume", "audio/sfx_volume", "audio/voice_volume":
			if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
				return DEFAULTS[key]
			var f := float(value)
			if is_nan(f) or is_inf(f):
				return DEFAULTS[key]
			return clampf(f, 0.0, 1.0)
		"display/fullscreen", "display/integer_scaling", "display/smoothing_filter", "display/crt_filter", "accessibility/optional_fast_text":
			if typeof(value) != TYPE_BOOL:
				return DEFAULTS[key]
			return value
		"meta/schema_version":
			return SCHEMA_VERSION
		_:
			return DEFAULTS.get(key, value)
