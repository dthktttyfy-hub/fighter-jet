class_name CheckCompare
extends RefCounted
## Self-test checks for the plane pages and the comparison (#66): the numbers shown are
## the ones the jet flies with, before and after gear, and looking buys nothing.
## self_test.gd is the runner; see check_sides.gd.

var _t: Node
var _game: Game
var _player: Player
var _hangar: Hangar


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_hangar = runner._main.get_node("Hangar/Menu")


func check_numbers() -> void:
	await _t._reset_run()
	var rows := PlaneCompare.rows(_game.loadout, Planes.BLACKBIRD)
	_expect_cells(rows, "now", ["9.0", "0.125 s", "2", "3.0 s"], "the Nighthawk's numbers")
	# 9 x 1.3, 0.125 x 1.3 and 3 - 1.2 from planes.gd's table in docs/HANGAR.md.
	_t._expect(rows[0]["other"] == "11.7" and rows[2]["other"] == "2" and rows[3]["other"] == "1.8 s",
			"the Blackbird's numbers (%s)" % [rows])
	_t._expect([rows[0]["better"], rows[1]["better"], rows[2]["better"], rows[3]["better"]] == [1, -1, 0, 1],
			"faster and quicker to roll is better, slower fire worse (%s)" % [rows])
	_t._expect(rows[0]["now_bonus"] == "" and rows[0]["other_bonus"] == "", "no gear, no bonus")

	_game.loadout.upgrade(Catalog.ENGINE)
	_game.loadout.upgrade(Catalog.RAPID)
	rows = PlaneCompare.rows(_game.loadout, Planes.BLACKBIRD)
	_t._expect(rows[0]["now"] == "9.0" and rows[0]["now_bonus"] == "+0.9" and rows[0]["other_bonus"] == "+1.2",
			"gear is shown beside what the plane does by itself (%s)" % [rows[0]])
	_t._expect(rows[1]["now_bonus"] == "-0.015", "and so is a shorter wait between volleys (%s)" % [rows[1]])
	_t._expect(_game.loadout.plane == Planes.NIGHTHAWK and _game.loadout.step(Catalog.ENGINE) == 1,
			"comparing changes nothing")

	# What the hangar promised is what the jet flies with.
	var promised := PlaneCompare.numbers(_game.loadout.with_plane(Planes.BLACKBIRD))
	_game.loadout.plane = Planes.BLACKBIRD
	_game.skip_to_level(2)
	_t._expect(is_equal_approx(_player.top_speed, promised[0]) and is_equal_approx(_game.guns.fire_interval, promised[1])
			and _game.guns.muzzles.size() == int(promised[2]) and is_equal_approx(_player.roll_wait, promised[3]),
			"the compared numbers are the flown ones (%s)" % [promised])


func check_preview() -> void:
	await _t._reset_run()
	_game.career.cr = 500
	_t._expect(_game.visit_hangar(), "the hangar can be visited at the start")
	await _t._ticks(int(Hangar.PRESS_LOCK * 60.0) + 10)
	var before := _saved()
	var own := _player._airframe.mesh
	_hangar._press(_hangar.areas[Planes.BLACKBIRD].get_center())
	await _t._settle()
	var shown := _player._airframe.mesh
	var angle := _player._bank_pivot.rotation.y
	await _t._ticks(20)
	await _t._settle()
	_t._expect(shown == _player._meshes[Planes.BLACKBIRD] and shown != own, "a locked plane under the cursor is shown")
	_t._expect(not is_equal_approx(_player._bank_pivot.rotation.y, angle), "and it turns")
	_t._expect(_game.loadout.plane == Planes.NIGHTHAWK and _saved() == before,
			"looking at it buys and equips nothing")
	_hangar._press(Hangar.TAKE_OFF_AREA.get_center())
	await _t._ticks(2)
	_t._expect(_game.state == Game.State.PLAYING and _player._airframe.mesh == own
			and _player._bank_pivot.rotation.y == 0.0 and _saved() == before,
			"leaving puts the equipped plane back, level, with the save as it was")


## What the save file would hold.
func _saved() -> Array:
	return [_game.career.cr, _game.career.owned.duplicate(), _game.career.selected, _game.career.best_level]


func _expect_cells(rows: Array[Dictionary], column: String, wanted: Array, what: String) -> void:
	var found := rows.map(func(row: Dictionary) -> String: return row[column])
	_t._expect(found == wanted, "%s (%s)" % [what, found])
