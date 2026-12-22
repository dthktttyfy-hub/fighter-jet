class_name CheckRollback
extends RefCounted
## Self-test checks for putting v2.19 back after the Kestrel was bought (#72), and for
## the settings file's safe write (#68). v2.19 sets a career.json that names an unknown
## plane aside as damaged and rewrites it with only the fields it knows, so the Kestrel
## is owned in a file of its own and career.json keeps its first shape. Here that build's
## reading and rewriting are copied (`_old_build_reads`, `_old_build_rewrites`);
## tools/check_rollback.py runs the real v2.19 code on the same files.
## self_test.gd is the runner; see check_sides.gd.
##
## Every case has a folder of its own, and a file is removed only before its case and
## never after it: a browser is still storing it then, and reports an error when it is
## gone half way.

const DIR := "user://selftest/rollback"
const PRICE := 5000

var _t: Node
var _game: Game


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game


## The Kestrel is bought, equipped and saved: career.json is whole in its first shape,
## the Kestrel is in the other file, and both come back together.
func check_files() -> void:
	var path := _case("first") + "/career.json"
	var career := Career.new(path)
	career.cr = 6000
	career.owned.append(Planes.RAPTOR)
	career.selected = Planes.RAPTOR
	career.best_level = 4
	_t._expect(career.save() and not FileAccess.file_exists(_more(path)),
			"with only planes of the first shape no second file is written")
	_t._expect(FileAccess.get_file_as_string(path) == JSON.stringify({"version": 1, "cr": 6000,
			"owned": ["nighthawk", "raptor"], "selected": "raptor", "best_level": 4}),
			"and career.json is what v2.19 wrote")

	career.cr -= PRICE
	career.owned.append(Planes.KESTREL)
	career.selected = Planes.KESTREL
	_t._expect(career.save(), "the Kestrel is bought and equipped")
	var text := FileAccess.get_file_as_string(path)
	var shown: Dictionary = JSON.parse_string(text)
	_t._expect(_old_build_reads(text) and shown["cr"] == 1000 and shown["owned"] == ["nighthawk", "raptor"]
			and shown["selected"] == "raptor" and shown.size() == 5,
			"career.json still reads as v2.19's: the Raptor equipped, 1000 CR (%s)" % text)
	var more: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_more(path)))
	_t._expect(more["owned"] == ["kestrel"] and more["selected"] == "kestrel" and more["old_pick"] == "raptor",
			"the Kestrel and its equipping are in the second file (%s)" % more)

	var back := Career.new(path)
	_t._expect(back.cr == 1000 and back.owned == ["nighthawk", "raptor", "kestrel"] and back.selected == "kestrel"
			and back.best_level == 4 and back.notice == "", "both come back together")
	back.save()
	_t._expect(FileAccess.get_file_as_string(path) == text, "and saving again changes nothing")


## v2.19 plays and rewrites career.json with only what it knows: the second file keeps
## the Kestrel, and the CR is the one v2.19 saved, not taken for the plane twice.
func check_old_build_between() -> void:
	var path := _case("between") + "/career.json"
	var career := Career.new(path)
	career.cr = 9000
	career.owned.append_array([Planes.RAPTOR, Planes.SPIRIT])
	career.selected = Planes.SPIRIT
	career.best_level = 4
	career.save()
	career.cr -= PRICE
	career.owned.append(Planes.KESTREL)
	career.selected = Planes.KESTREL
	career.save()

	# v2.19 earns 700 CR and changes nothing else.
	_old_build_rewrites(path, 4700, Planes.SPIRIT)
	var upgraded := Career.new(path)
	_t._expect(upgraded.cr == 4700 and upgraded.owns(Planes.KESTREL) and upgraded.selected == Planes.KESTREL
			and upgraded.owned.count(Planes.KESTREL) == 1 and upgraded.notice == "",
			"after v2.19 the Kestrel is still owned and equipped, at its CR (%d)" % upgraded.cr)
	_t._expect(not FileAccess.file_exists(path + ".bad") and not FileAccess.file_exists(_more(path) + ".bad"),
			"and nothing was set aside")

	# v2.19 equips another plane, and spends: that is the last word.
	_old_build_rewrites(path, 1700, Planes.RAPTOR)
	var chosen := Career.new(path)
	_t._expect(chosen.cr == 1700 and chosen.selected == Planes.RAPTOR and chosen.owns(Planes.KESTREL),
			"a plane chosen in v2.19 stays chosen, and the Kestrel is still owned (%s)" % chosen.selected)
	chosen.selected = Planes.KESTREL
	chosen.save()
	var again := Career.new(path)
	_t._expect(again.selected == Planes.KESTREL and again.cr == 1700, "and it can be equipped again")
	var shown: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	_t._expect(shown["selected"] == "raptor", "while career.json shows the Raptor")


## What the build that put the Kestrel in career.json itself (#72 before this) wrote:
## the Kestrel moves to the second file on the first save.
func check_earlier_shape() -> void:
	var path := _case("earlier") + "/career.json"
	_write(path, JSON.stringify({"version": 1, "cr": 800, "owned": ["nighthawk", "kestrel"],
			"selected": "kestrel", "best_level": 5}))
	var career := Career.new(path)
	_t._expect(career.owns(Planes.KESTREL) and career.selected == Planes.KESTREL and career.cr == 800
			and career.notice == "", "a Kestrel in career.json is still read")
	career.cr = 900
	career.save()
	var text := FileAccess.get_file_as_string(path)
	_t._expect(_old_build_reads(text) and not text.contains("kestrel"),
			"and is moved out of it on the next save (%s)" % text)
	var back := Career.new(path)
	_t._expect(back.owns(Planes.KESTREL) and back.selected == Planes.KESTREL and back.cr == 900,
			"with the plane and its equipping kept")


## A second file that cannot be used costs the later planes and nothing else, and what
## it held stays in a file set aside; one from a newer version is left alone.
func check_damaged() -> void:
	var good := {"version": 1, "owned": ["kestrel"], "selected": "kestrel", "old_pick": "nighthawk"}
	var bad := ["not json", "[1]", "{}"]
	for change: Array in [["owned", ["ufo"]], ["owned", "kestrel"], ["selected", "raptor"], ["old_pick", "kestrel"],
			["old_pick", 1], ["version", 0], ["version", 1.5]]:
		var data := good.duplicate()
		data[change[0]] = change[1]
		bad.append(JSON.stringify(data))
	var number := 0
	for text: String in bad:
		number += 1
		var path := _case("damaged%d" % number) + "/career.json"
		_write(path, JSON.stringify({"version": 1, "cr": 321, "owned": ["nighthawk"], "selected": "nighthawk",
				"best_level": 4}))
		_write(_more(path), text)
		var career := Career.new(path)
		_t._expect(career.cr == 321 and career.best_level == 4 and not career.owns(Planes.KESTREL)
				and career.notice != "" and FileAccess.file_exists(_more(path) + ".bad")
				and FileAccess.get_file_as_string(_more(path) + ".bad") == text,
				"a damaged second file is set aside, and career.json stays: %s" % text)
		_t._expect(career.save() and FileAccess.get_file_as_string(path).contains("321"),
				"and the career saves on")

	var path := _case("newer") + "/career.json"
	var newer := good.duplicate()
	newer["version"] = 2
	_write(path, JSON.stringify({"version": 1, "cr": 5, "owned": ["nighthawk"], "selected": "nighthawk",
			"best_level": 0}))
	_write(_more(path), JSON.stringify(newer))
	var career := Career.new(path)
	career.cr = 9
	_t._expect(not career.save() and career.notice != "" and FileAccess.get_file_as_string(_more(path)) == JSON.stringify(newer)
			and FileAccess.get_file_as_string(path).contains("\"cr\":5"),
			"a second file from a newer version is left alone, and so is career.json")


## A stop half way through a save, and a place that cannot take it.
func check_interrupted() -> void:
	# The swap stopped after the second file was written: only the new file is there.
	var path := _case("swap") + "/career.json"
	_write(_more(path) + ".tmp", JSON.stringify({"version": 1, "owned": ["kestrel"], "selected": "kestrel",
			"old_pick": "nighthawk"}))
	_write(path, JSON.stringify({"version": 1, "cr": 77, "owned": ["nighthawk"], "selected": "nighthawk",
			"best_level": 4}))
	var career := Career.new(path)
	_t._expect(career.owns(Planes.KESTREL) and career.selected == Planes.KESTREL and career.cr == 77,
			"the second file is found where the swap stopped")

	# The Kestrel is bought, but its file cannot be written: the CR is not taken.
	path = _case("blocked") + "/career.json"
	_write(path, JSON.stringify({"version": 1, "cr": 6000, "owned": ["nighthawk"], "selected": "nighthawk",
			"best_level": 4}))
	DirAccess.make_dir_recursive_absolute(_more(path) + ".tmp")
	var buying := Career.new(path)
	buying.cr -= PRICE
	buying.owned.append(Planes.KESTREL)
	_t._expect(not buying.save() and buying.notice != "" and buying.cr == 1000 and buying.owns(Planes.KESTREL),
			"when the plane cannot be written the session goes on and says so")
	_t._expect(FileAccess.get_file_as_string(path).contains("\"cr\":6000"),
			"and career.json still has the 6000 CR, so no CR is lost for a plane that was not kept")


## The real purchase: bought and equipped in the hangar, saved, and read again.
func check_purchase() -> void:
	var path := _case("hangar") + "/career.json"
	await _t._reset_run()
	_game.career = Career.new(path)
	_game.career.cr = 6000
	_game.career.best_level = 4
	_game.restart()
	await _t._ticks(1)
	_t._expect(_game.visit_hangar(), "the hangar is visited")
	_t._expect(_game.buy_plane(Planes.KESTREL) and _game.choose_plane(Planes.KESTREL),
			"the Kestrel is bought and equipped")
	var text := FileAccess.get_file_as_string(path)
	_t._expect(_old_build_reads(text) and JSON.parse_string(text)["cr"] == 1000,
			"career.json reads as v2.19's, with the 1000 CR left (%s)" % text)
	_old_build_rewrites(path, 1500, Planes.NIGHTHAWK)
	_game.career = Career.new(path)
	_t._expect(_game.career.owns(Planes.KESTREL) and _game.career.cr == 1500, "after v2.19 it is still owned")
	_game.restart()
	await _t._ticks(1)
	_t._expect(_game.visit_hangar() and not _game.buy_plane(Planes.KESTREL) and _game.career.cr == 1500,
			"it is not sold again, and no CR is taken (%d)" % _game.career.cr)
	_game.career = Career.new()
	_game.restart()


## The settings file: a stop before the swap leaves the choices, one after it too.
func check_settings() -> void:
	var path := _case("settings") + "/settings.json"
	var first := Settings.new(path)
	first.choose("fine", true)
	_t._expect(first.save() and not FileAccess.file_exists(path + ".tmp") and Settings.new(path).fine,
			"settings are saved through a second file that is gone after the swap")
	var kept := FileAccess.get_file_as_string(path)

	# A stop while the new file is being written: the old file is whole.
	_write(path + ".tmp", "{\"version\":1,\"fi")
	_t._expect(Settings.new(path).fine, "a half-written new file is ignored")
	first.choose("bold_symbols", true)
	var both := Settings.new(path)
	_t._expect(both.fine and both.bold_symbols and not FileAccess.file_exists(path + ".tmp"),
			"and the next save replaces it")

	# A place that cannot take the new file leaves the old one as it was.
	var blocked := _case("settings_blocked") + "/settings.json"
	var choice := Settings.new(blocked)
	choice.choose("fine", true)
	var before := FileAccess.get_file_as_string(blocked)
	DirAccess.make_dir_recursive_absolute(blocked + ".tmp")
	_t._expect(not choice.save() and FileAccess.get_file_as_string(blocked) == before and Settings.new(blocked).fine,
			"when the new file cannot be written the old choices are not touched (%s)" % before)

	# The swap stopped between its two steps: only the new file is there.
	var swap := _case("settings_swap") + "/settings.json"
	_write(swap + ".tmp", kept)
	_t._expect(Settings.new(swap).fine, "settings are found where the swap stopped")


## Whether v2.19 takes this career.json: the rules of its Career._read.
func _old_build_reads(text: String) -> bool:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or data.get("version") != 1.0 or data.get("cr") is not float or data["cr"] < 0 \
			or data["cr"] != floorf(data["cr"]) or data.get("best_level") is not float or data["best_level"] < 0 \
			or data["best_level"] > Levels.count() or data.get("owned") is not Array or data.get("selected") is not String:
		return false
	for id: Variant in data["owned"]:
		if not id is String or not Planes.FIRST_SAVE_PLANES.has(id):
			return false
	return data["selected"] == Planes.NIGHTHAWK or data["owned"].has(data["selected"])


## What v2.19 writes after a flight: the same fields, with the CR and the plane it has.
func _old_build_rewrites(path: String, cr: int, plane: String) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var owned: Array = data["owned"]
	if not owned.has(plane):
		owned.append(plane)
	_write(path, JSON.stringify({"version": 1, "cr": cr, "owned": owned, "selected": plane,
			"best_level": data["best_level"]}))


## A folder of its own for one case, with nothing from an earlier run in it.
func _case(name: String) -> String:
	var folder := "%s/%s" % [DIR, name]
	DirAccess.make_dir_recursive_absolute(folder)
	for file in ["career.json", "career.json.tmp", "career.json.bad", "career_more.json", "career_more.json.tmp",
			"career_more.json.bad", "settings.json", "settings.json.tmp"]:
		if FileAccess.file_exists("%s/%s" % [folder, file]):
			DirAccess.remove_absolute("%s/%s" % [folder, file])
	# A folder left where a file belongs by an earlier run of the blocked cases.
	for file in ["career_more.json.tmp", "settings.json.tmp"]:
		if DirAccess.dir_exists_absolute("%s/%s" % [folder, file]):
			DirAccess.remove_absolute("%s/%s" % [folder, file])
	return folder


func _more(path: String) -> String:
	return path.get_base_dir() + "/career_more.json"


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
