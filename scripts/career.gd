class_name Career
extends RefCounted
## What the player keeps between runs and reloads: the CR balance, the planes owned,
## the one equipped and the highest level ever cleared. Saved as one small versioned
## JSON file in user://; everything read from it is checked.
##
## When the file cannot be read or written the game goes on with what is in memory
## and `notice` says so.
##
## Two files, so that a build without the newest plane can still be put back (#72).
## v2.19 reads career.json, sets the whole file aside when it names a plane it does not
## know, and rewrites it with only the fields it knows. So career.json keeps its first
## shape: the CR, the planes that build knows, one of them as the equipped plane, and
## the best level. The planes added later are owned in career_more.json beside it, which
## that build never opens. After a rollback and a second upgrade the plane is still
## owned, and the CR, which is kept in career.json alone, was neither taken twice nor lost.

const VERSION := 1
const PATH := "user://career.json"
const MAX_CR := 1000000000

var cr := 0
var owned: Array[String] = [Planes.NIGHTHAWK]
var selected := Planes.NIGHTHAWK
var best_level := 0
## A short line for the player when saving is not working; empty when all is well.
var notice := ""

## Empty keeps everything in memory only.
var _path := ""
## False after a file from a newer version: it must not be overwritten.
var _may_write := true
## The first-shape plane that career.json shows as equipped while a later plane is: the
## last one that was equipped, or the Nighthawk.
var _old_pick := Planes.NIGHTHAWK


func _init(path := "") -> void:
	_path = path
	if _path != "":
		_load()


## The player's own career. The self-test and the picture tool get an empty one in
## memory, so they can never touch a real save.
static func for_this_run() -> Career:
	for argument in OS.get_cmdline_user_args():
		if argument == "--selftest" or argument.begins_with("--shot"):
			return Career.new()
	var career := Career.new(PATH)
	if not OS.is_userfs_persistent():
		career.notice = "This browser cannot keep progress after you close it."
	return career


func owns(id: String) -> bool:
	return owned.has(id)


## Writes new files beside the old ones and then swaps them, so a crash half way leaves
## the old save whole. The later planes go first: a stop between the two files leaves a
## plane that was not paid for yet, never CR taken for a plane that is not there. When
## the planes cannot be written, career.json is left as it was. Returns whether it is
## on disk.
func save() -> bool:
	if _path == "" or not _may_write:
		return false
	if Planes.FIRST_SAVE_PLANES.has(selected):
		_old_pick = selected
	var first: Array[String] = []
	var later: Array[String] = []
	for id in owned:
		(first if Planes.FIRST_SAVE_PLANES.has(id) else later).append(id)
	if not first.has(_old_pick):
		_old_pick = Planes.NIGHTHAWK
	var ok := true
	if not later.is_empty():
		ok = _write(_more_path(), {"version": VERSION, "owned": later,
				"selected": "" if Planes.FIRST_SAVE_PLANES.has(selected) else selected, "old_pick": _old_pick})
	ok = ok and _write(_path, {"version": VERSION, "cr": cr, "owned": first, "selected": _old_pick,
			"best_level": best_level})
	notice = "" if ok else "Progress can't be saved. It is kept until you close the game."
	return ok


## Where the later planes are kept, beside the career file.
func _more_path() -> String:
	return _path.get_basename() + "_more.json"


static func _write(path: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	var ok := file != null
	if ok:
		ok = file.store_string(JSON.stringify(data))
		file.close()
	return ok and DirAccess.rename_absolute(path + ".tmp", path) == OK


func _load() -> void:
	if not FileAccess.file_exists(_path):
		# A swap that stopped between the two steps leaves only the new file.
		if FileAccess.file_exists(_path + ".tmp") and _read(_path + ".tmp"):
			_load_more()
			save()
		else:
			_load_more()
		return
	if _read(_path):
		_load_more()
		return
	if not _may_write:
		notice = "This save is from a newer version. New progress is not saved."
		return
	DirAccess.rename_absolute(_path, _path + ".bad")
	notice = "Saved progress was damaged. Starting fresh."
	_load_more()


## The later planes. A file that cannot be used is set aside like a damaged career file,
## and what is in career.json stays.
func _load_more() -> void:
	var path := _more_path()
	if not FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".tmp") and _read_more(path + ".tmp"):
			save()
		return
	if _read_more(path):
		return
	if not _may_write:
		notice = "This save is from a newer version. New progress is not saved."
		return
	DirAccess.rename_absolute(path, path + ".bad")
	notice = "Some saved planes were damaged."


## Takes the file's numbers only when all of them are sound.
func _read(path: String) -> bool:
	var data := _parse(path)
	if data.is_empty():
		return false
	if _whole(data.get("version"), 1, 1000000) > VERSION:
		_may_write = false
		return false
	var new_cr := _whole(data.get("cr"), 0, MAX_CR)
	var new_best := _whole(data.get("best_level"), 0, Levels.count())
	var new_selected: Variant = data.get("selected")
	var list: Variant = data.get("owned")
	if _whole(data.get("version"), 1, VERSION) != VERSION or new_cr < 0 or new_best < 0 \
			or not list is Array or not new_selected is String:
		return false
	var new_owned: Array[String] = [Planes.NIGHTHAWK]
	for id: Variant in list:
		if not id is String or not Planes.TABLE.has(id):
			return false
		if not new_owned.has(id):
			new_owned.append(id)
	if not new_owned.has(new_selected):
		return false
	cr = new_cr
	owned = new_owned
	selected = new_selected
	_old_pick = new_selected if Planes.FIRST_SAVE_PLANES.has(new_selected) else Planes.NIGHTHAWK
	best_level = new_best
	return true


## Adds the later planes, and makes the equipped one the later plane when career.json
## still shows what was written beside it: a build that rewrote the career file with
## another choice since has the last word.
func _read_more(path: String) -> bool:
	var data := _parse(path)
	if data.is_empty():
		return false
	if _whole(data.get("version"), 1, 1000000) > VERSION:
		_may_write = false
		return false
	var list: Variant = data.get("owned")
	var pick: Variant = data.get("selected")
	var old_pick: Variant = data.get("old_pick")
	if _whole(data.get("version"), 1, VERSION) != VERSION or not list is Array or not pick is String \
			or not old_pick is String or not Planes.FIRST_SAVE_PLANES.has(old_pick):
		return false
	var later: Array[String] = []
	for id: Variant in list:
		if not id is String or not Planes.TABLE.has(id):
			return false
		if not later.has(id):
			later.append(id)
	if pick != "" and not later.has(pick):
		return false
	for id in later:
		if not owned.has(id):
			owned.append(id)
	if pick != "" and selected == old_pick:
		selected = pick
	return true


## The dictionary in a JSON file, or an empty one when it cannot be used.
func _parse(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_may_write = false
		return {}
	var json := JSON.new()  # parse() reports a bad file quietly
	if file.get_length() > 4096 or json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		return {}
	return json.data


## The value as a whole number from `low` to `high`, or -1.
static func _whole(value: Variant, low: int, high: int) -> int:
	if not (value is float or value is int) or value != floorf(value) or value < low or value > high:
		return -1
	return int(value)
