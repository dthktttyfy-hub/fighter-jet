class_name Settings
extends RefCounted
## The player's choices about how the game feels and reads, kept apart from the
## career in user://settings.json. Nothing here changes what a run pays or what an
## enemy does. A file that cannot be read gives the defaults. It is written beside the
## old file and swapped in, as the career is, so a stop half way keeps the choices.

signal changed

const VERSION := 1
const PATH := "user://settings.json"

## The touch stick's curve (#68): false is Standard, true is Fine.
var fine := false
## Pickup badges and hit marks white, larger and standing still (#69).
var bold_symbols := false
## Bosses show their finished shape at once (#71). Until the player chooses, this
## follows the system's "reduce motion" preference where a browser tells it.
var reduced_motion := false
## The story captions between levels (#73).
var story := true
var _chose_motion := false

## Empty keeps everything in memory only.
var _path := ""


func _init(path := "") -> void:
	_path = path
	if _path != "":
		reduced_motion = _system_reduced_motion()
		_load()


## The player's own settings. The self-test and the picture tool get the defaults
## in memory, so they can never touch a real file.
static func for_this_run() -> Settings:
	for argument in OS.get_cmdline_user_args():
		if argument == "--selftest" or argument.begins_with("--shot"):
			return Settings.new()
	return Settings.new(PATH)


## Changes one setting, saves and tells whoever reads it.
func choose(setting: String, value: bool) -> void:
	set(setting, value)
	_chose_motion = _chose_motion or setting == "reduced_motion"
	save()
	changed.emit()


func reset() -> void:
	var fresh := Settings.new()
	for setting in _names():
		set(setting, fresh.get(setting))
	_chose_motion = false
	if _path != "":
		reduced_motion = _system_reduced_motion()
	save()
	changed.emit()


## Returns whether the choices are on disk.
func save() -> bool:
	if _path == "":
		return false
	var data := {"version": VERSION}
	for setting in _names():
		if setting != "reduced_motion" or _chose_motion:
			data[setting] = get(setting)
	DirAccess.make_dir_recursive_absolute(_path.get_base_dir())
	var file := FileAccess.open(_path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(JSON.stringify(data))
	file.close()
	return ok and DirAccess.rename_absolute(_path + ".tmp", _path) == OK


func _names() -> Array[String]:
	return ["fine", "bold_symbols", "reduced_motion", "story"]


static func _system_reduced_motion() -> bool:
	return OS.has_feature("web") and bool(JavaScriptBridge.eval(
			"window.matchMedia('(prefers-reduced-motion: reduce)').matches", true))


## Each setting is taken on its own, and only as a true or false.
func _load() -> void:
	# A swap that stopped between the two steps leaves only the new file.
	var from := _path if FileAccess.file_exists(_path) else _path + ".tmp"
	var file := FileAccess.open(from, FileAccess.READ)
	var json := JSON.new()  # parse() reports a bad file quietly
	if file == null or file.get_length() > 4096 or json.parse(file.get_as_text()) != OK \
			or not json.data is Dictionary or json.data.get("version") != float(VERSION):
		return
	for setting in _names():
		if json.data.get(setting) is bool:
			set(setting, json.data[setting])
			_chose_motion = _chose_motion or setting == "reduced_motion"
