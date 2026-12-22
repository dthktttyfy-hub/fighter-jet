class_name ChallengeTimes
extends RefCounted
## The fastest full five-boss challenge with each plane (#75), in simulation ticks of
## combat. A small file of its own, like Encounters: the career save is not touched.

const VERSION := 1
const PATH := "user://challenge.json"
## A day of fighting; anything longer is not a time.
const MAX_TICKS := 5_184_000

var best: Dictionary[String, int] = {}

## Empty keeps everything in memory only.
var _path := ""
## False after a file from a newer version: it must not be overwritten.
var _may_write := true


func _init(path := "") -> void:
	_path = path
	if _path != "":
		_load()


## The player's own file; the self-test and the picture tool keep it in memory.
static func for_this_run() -> ChallengeTimes:
	for argument in OS.get_cmdline_user_args():
		if argument == "--selftest" or argument.begins_with("--shot"):
			return ChallengeTimes.new()
	return ChallengeTimes.new(PATH)


## The best time with `plane` in ticks, or 0 when there is none.
func ticks(plane: String) -> int:
	return best.get(plane, 0)


## Keeps the time of a complete challenge if it is the first one or faster, and saves
## at once. Returns whether it was kept.
func record(plane: String, taken: int) -> bool:
	if not Planes.TABLE.has(plane) or taken <= 0 or taken > MAX_TICKS \
			or (best.has(plane) and taken >= best[plane]):
		return false
	best[plane] = taken
	_save()
	return true


## A tick count as minutes, seconds and tenths. The rate is the project's: the
## checks run the engine faster, each tick still standing for the same moment.
static func clock(taken: int) -> String:
	var rate: int = ProjectSettings.get_setting("physics/common/physics_ticks_per_second")
	var tenths := roundi(taken * 10.0 / rate)
	return "%d:%02d.%d" % [floori(tenths / 600.0), floori(tenths / 10.0) % 60, tenths % 10]


func _save() -> void:
	if _path == "" or not _may_write:
		return
	var file := FileAccess.open(_path + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	var ok := file.store_string(JSON.stringify({"version": VERSION, "best": best}))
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
	var times: Variant = data.get("best")
	if not times is Dictionary:
		return
	for plane: Variant in times:
		var value: Variant = times[plane]
		if plane is String and Planes.TABLE.has(plane) and value is float and value == floorf(value) \
				and value >= 1 and value <= MAX_TICKS:
			best[plane] = int(value)
