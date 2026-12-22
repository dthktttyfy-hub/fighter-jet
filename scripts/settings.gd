class_name Settings
extends RefCounted
## The player's choices about how the game feels and reads, kept apart from the
## career in user://settings.json. Nothing here changes what a run pays or what an
## enemy does. A file that cannot be read gives the defaults.

signal changed

const VERSION := 1
const PATH := "user://settings.json"

## The touch stick's curve (#68): false is Standard, true is Fine.
var fine := false
## Pickup badges and hit marks white, larger and standing still (#69).
var bold_symbols := false

## Empty keeps everything in memory only.
var _path := ""


func _init(path := "") -> void:
	_path = path
	if _path != "":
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
	save()
	changed.emit()


func reset() -> void:
	var fresh := Settings.new()
	for setting in _names():
		set(setting, fresh.get(setting))
	save()
	changed.emit()


## Returns whether the choices are on disk.
func save() -> bool:
	if _path == "":
		return false
	var data := {"version": VERSION}
	for setting in _names():
		data[setting] = get(setting)
	DirAccess.make_dir_recursive_absolute(_path.get_base_dir())
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		return false
	return file.store_string(JSON.stringify(data))


func _names() -> Array[String]:
	return ["fine", "bold_symbols"]


## Each setting is taken on its own, and only as a true or false.
func _load() -> void:
	var file := FileAccess.open(_path, FileAccess.READ)
	var json := JSON.new()  # parse() reports a bad file quietly
	if file == null or file.get_length() > 4096 or json.parse(file.get_as_text()) != OK \
			or not json.data is Dictionary or json.data.get("version") != float(VERSION):
		return
	for setting in _names():
		if json.data.get(setting) is bool:
			set(setting, json.data[setting])
