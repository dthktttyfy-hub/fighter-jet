class_name CheckReceipt
extends RefCounted
## Self-test checks for RUN CR and the receipt (#67): the receipt follows what really
## moved the balance, a flight is paid in once, and looking at it spends nothing.
## self_test.gd is the runner; see check_sides.gd.

const SAVE_PATH := "user://selftest/receipt.json"

var _t: Node
var _game: Game
var _hangar: Hangar
var _visit: HangarButton


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_hangar = runner._main.get_node("Hangar/Menu")
	_visit = runner._main.get_node("Hangar/Visit")


## The issue's example: 1000 CR, a flight that earns 500 and a plane for 1200.
func check_stop() -> void:
	# Removed here and not at the end: a browser is still storing the file then, and
	# reports an error when it is gone half way.
	DirAccess.remove_absolute(SAVE_PATH)
	await _t._reset_run()
	_game.career = Career.new(SAVE_PATH)
	_game.career.cr = 1000
	_game.career.owned = [Planes.NIGHTHAWK]
	_game.career.selected = Planes.NIGHTHAWK
	_game.career.best_level = 0
	_game.restart()
	# 100 CR of kills, then the boss of level 1 (250) and a level without a hit (150).
	_earn_100()
	await _t._fell_boss()
	await _t._ticks(int((Game.HANGAR_DELAY + Hangar.OPEN_LOCK) * 60.0) + 10)
	_t._expect(_game.is_hangar_open() and _game.career.cr == 1500, "500 CR was paid in (%d)" % _game.career.cr)
	_expect_rows([["Balance before", "1000 CR"], ["Banked from flight", "+500 CR"],
			["Nothing bought at this stop", ""], ["Available now", "1500 CR"]], "after the level")

	_t._expect(not _game.buy_plane(Planes.SPIRIT), "a plane that is still locked is not sold")
	_expect_rows([["Balance before", "1000 CR"], ["Banked from flight", "+500 CR"],
			["Nothing bought at this stop", ""], ["Available now", "1500 CR"]], "after a declined sale")
	_t._expect(_game.buy_plane(Planes.RAPTOR), "the Raptor is bought")
	_expect_rows([["Balance before", "1000 CR"], ["Banked from flight", "+500 CR"],
			["RAPTOR (yours to keep)", "-1200 CR"], ["Available now", "300 CR"]], "after the plane")

	var reloaded := Career.new(SAVE_PATH)
	_t._expect(reloaded.cr == 300 and reloaded.owns(Planes.RAPTOR), "the save holds 300 CR (%d)" % reloaded.cr)
	_game.take_off()
	await _t._ticks(2)
	await _t._lose_all_lives()
	_t._expect(_game.career.cr == 300, "a defeat without earnings pays nothing in again (%d)" % _game.career.cr)
	_expect_rows([["Balance before", "300 CR"], ["Banked from flight", "+0 CR"],
			["Nothing bought at this stop", ""], ["Available now", "300 CR"]], "after the defeat")

	_game.career = Career.new(SAVE_PATH)
	_game.restart()
	_expect_rows([["Balance before", "300 CR"], ["Banked from flight", "+0 CR"],
			["Nothing bought at this stop", ""], ["Available now", "300 CR"]], "after a reload")


## Earns 100 CR the way a flight does, by shooting ships down (two Divers at 35 and
## three Scouts at 10), so that the RUN lines add up for tools/run_total.py. A score
## set by hand has no kill line behind it.
func _earn_100() -> void:
	for i in 2:
		_game._kill_ship(_game.enemies.launch_diver(3.0))
	for i in 3:
		_game._kill_ship(_game.enemies.launch_scout(Vector2(3.0, 3.0)))
	_t._expect(_game.score == 100, "the kills are worth 100 CR (%d)" % _game.score)


func check_rows() -> void:
	await _t._open_hangar(1)
	_game.career.cr = 2000
	_t._expect(_game.buy_gear(Catalog.ENGINE) and _game.buy_gear(Catalog.ENGINE), "two engine levels are bought")
	var rows := _game.receipt.lines(_game.career.cr)
	_t._expect(rows.size() == 4 and rows[2][0] == "ENGINE (this run) x2" and rows[2][1] == "-800 CR",
			"gear is marked as this run's, one line for both (%s)" % [rows])

	await _t._reset_run()
	_game.career.cr = Career.MAX_CR - 100
	_game.restart()
	_earn_100()
	await _t._fell_boss()
	rows = _game.receipt.lines(_game.career.cr)
	_t._expect(_game.career.cr == Career.MAX_CR and rows[1][1] == "+100 CR"
			and rows[2][0] == "Over the limit, not added" and rows[2][1] == "400 CR",
			"what the limit kept out is shown (%s)" % [rows])

	var font := ThemeDB.fallback_font
	for id: String in Catalog.ids() + Planes.ids():
		var receipt := Receipt.new()
		receipt.spend(id, 7500)
		receipt.spend(id, 7500)
		var line: Array = receipt.lines(0)[2]
		var width := font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 21).x \
				+ font.get_string_size(line[1], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 21).x
		_t._expect(width + 16.0 <= HangarButton.RECEIPT_AREA.size.x - 48.0, "%s fits a line (%.0f)" % [line[0], width])


## The receipt opens and closes by touch and by keys, and takes no other press.
func check_screen() -> void:
	await _t._open_hangar(1)
	await _t._ticks(int(Hangar.OPEN_LOCK * 60.0) + 10)
	_game.career.cr = 5000
	await _press_at(Hangar.RECEIPT_BUTTON.get_center())
	_t._expect(_hangar.receipt_open and _hangar.rows() == [[Hangar.RECEIPT], [Hangar.TAKE_OFF]],
			"a tap opens the receipt")
	await _press_at(_hangar.areas[Catalog.CANNON].get_center())
	_t._expect(not _hangar.receipt_open and _hangar.focus == Catalog.ENGINE and _game.career.cr == 5000,
			"the next tap only closes it (%s)" % _hangar.focus)

	_hangar._show_cursor = true
	_hangar._cursor = Catalog.ENGINE
	_hangar._move_cursor(0, -1)
	_t._expect(_hangar.selected() == Hangar.TAB_GEAR, "up from the gear is the tab, as before (%s)" % _hangar.selected())
	_hangar._move_cursor(-1, 0)
	_t._expect(_hangar.selected() == Hangar.RECEIPT, "left of the tabs is the receipt (%s)" % _hangar.selected())
	await _key("fire")
	_t._expect(_hangar.receipt_open, "fire opens it")
	await _key("fire")
	_t._expect(not _hangar.receipt_open and _game.career.cr == 5000, "and closes it, buying nothing")

	_t._expect(_visit.receipt_area() == Rect2(), "in the hangar the end panel's button is away")
	await _t._reset_run()
	await _t._lose_all_lives()
	_t._expect(_visit.receipt_area() == Rect2(), "no button the instant the run ends")
	await _t._ticks(int(Game.RESTART_LOCKOUT * 60.0) + 5)
	var button := _visit.receipt_area()
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	_t._expect(button == HangarButton.RECEIPT_END_AREA and view.encloses(button) and button.size.y >= 88.0
			and not button.intersects(HangarButton.END_AREA) and not button.intersects(HangarButton.PRACTICE_END_AREA)
			and not button.intersects(MuteButton.AREA), "the end panel has a receipt button of its own")
	var ring := Vector2.ONE * TouchJoystick.BASE_RADIUS
	var stick := Rect2(_t._joystick.base_centre() - ring, ring * 2.0)
	ring = Vector2.ONE * FireButton.BUTTON_RADIUS
	var fire := Rect2(_t._fire_button.button_centre() - ring, ring * 2.0)
	_t._expect(not button.intersects(stick) and not button.intersects(fire),
			"and it stands between the stick and FIRE %s %s" % [stick, fire])
	await _press_at(button.get_center())
	_t._expect(_visit.receipt_open and _game.is_over(), "it opens the receipt and restarts nothing")
	await _press_at(Vector2(360.0, 1000.0))
	_t._expect(not _visit.receipt_open and _game.is_over(), "a tap closes it, still without a restart")
	_game.restart()


func _press_at(at: Vector2) -> void:
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)
	await _t._settle()


func _key(action: String) -> void:
	Input.action_press(action)
	await _t._settle()
	Input.action_release(action)
	await _t._settle()


func _expect_rows(wanted: Array, when: String) -> void:
	var found: Array = []
	for row in _game.receipt.lines(_game.career.cr):
		found.append([row[0], row[1]])
	_t._expect(found == wanted, "the receipt %s: %s (got %s)" % [when, wanted, found])
