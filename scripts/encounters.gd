class_name Encounters
extends RefCounted
## Which bosses the player has met (#65), for Boss practice. A small file of its own:
## the career save is not touched, so an older build reads it as before.
##
## A save from before this file counts every boss of a cleared level as met
## (career.best_level).

const VERSION := 1
const PATH := "user://encounters.json"

var met: Array[int] = []

## Empty keeps everything in memory only.
var _path := ""
## False after a file from a newer version: it must not be overwritten.
var _may_write := true


func _init(path := "") -> void:
	_path = path
	if _path != "":
		_load()


## The player's own file; the self-test and the picture tool keep it in memory.
static func for_this_run() -> Encounters:
	for argument in OS.get_cmdline_user_args():
		if argument == "--selftest" or argument.begins_with("--shot"):
			return Encounters.new()
	return Encounters.new(PATH)


func has(number: int, career: Career) -> bool:
	return number >= 1 and number <= Levels.count() and (number <= career.best_level or met.has(number))


## True when there is at least one boss to practise.
func any(career: Career) -> bool:
	return career.best_level > 0 or not met.is_empty()


## Notes that the boss of level `number` has appeared, and saves at once, so a
## defeat or a closed tab does not lose it.
func mark(number: int) -> void:
	if met.has(number) or number < 1 or number > Levels.count():
		return
	met.append(number)
	_save()


func _save() -> void:
	if _path == "" or not _may_write:
		return
	var file := FileAccess.open(_path + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	var ok := file.store_string(JSON.stringify({"version": VERSION, "met": met}))
	file.close()
	if ok:
		DirAccess.rename_absolute(_path + ".tmp", _path)


func _load() -> void:
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()  # parse() reports a bad file quietly
	if file.get_length() > 1024 or json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		return
	var data: Dictionary = json.data
	var version: Variant = data.get("version")
	if version is float and version > VERSION:
		_may_write = false
		return
	var list: Variant = data.get("met")
	if not list is Array:
		return
	for value: Variant in list:
		if value is float and value == floorf(value) and value >= 1 and value <= Levels.count() \
				and not met.has(int(value)):
			met.append(int(value))
