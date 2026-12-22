class_name CheckOptions
extends RefCounted
## Self-test checks for the preflight screen and the Fine stick (#68): what a
## thumb's travel gives in both settings, that keys and gamepad are not changed,
## that the choice is kept, and that the screen spends nothing and steers nothing.
## self_test.gd is the runner; see check_sides.gd.

const SAVE_PATH := "user://selftest/settings.json"
## The share of full speed, in percent, at a quarter, a half and all of the travel
## (docs/PLAYING.md).
const STANDARD_PERCENT := {0.25: 8, 0.5: 31, 1.0: 100}
const FINE_PERCENT := {0.25: 5, 0.5: 19, 1.0: 100}

var _t: Node
var _game: Game
var _player: Player
var _stick: TouchJoystick
var _screen: OptionsScreen
var _hangar: Hangar
var _visit: HangarButton


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_stick = runner._joystick
	_screen = runner._main.get_node("Hangar/Options")
	_hangar = runner._main.get_node("Hangar/Menu")
	_visit = runner._main.get_node("Hangar/Visit")


func check_curve() -> void:
	await _t._reset_run()
	for fine: bool in [false, true]:
		var named := "Fine" if fine else "Standard"
		var wanted: Dictionary = FINE_PERCENT if fine else STANDARD_PERCENT
		_game.settings.choose("fine", fine)
		_t._expect(_stick.fine == fine, "the stick follows the %s setting" % named)
		for axis: Vector2 in [Vector2.RIGHT, Vector2.UP]:
			# A real thumb: it lands on the home, slides out and then all the way back.
			var home := _stick.base_centre()
			await _thumb(home, true)
			_t._expect(_stick.move_vector == Vector2.ZERO, "%s: landing does not move the jet" % named)
			for reach: float in [0.1, 0.25, 0.5, 1.0]:
				await _slide(home + axis * reach * TouchJoystick.TRAVEL_RADIUS)
				var percent := roundi(_stick.move_vector.length() * 100.0)
				_t._expect(percent == int(wanted.get(reach, 0)),
						"%s: %d%% of the travel gives %d%% of the speed (%d%%)"
						% [named, roundi(reach * 100.0), wanted.get(reach, 0), percent])
			# Past full travel the middle follows, so the way back is the same length.
			await _slide(home + axis * 2.0 * TouchJoystick.TRAVEL_RADIUS)
			for reach: float in [0.5, 0.0, -0.5]:
				await _slide(home + axis * (1.0 + reach) * TouchJoystick.TRAVEL_RADIUS)
				var percent := roundi(_stick.move_vector.length() * 100.0)
				var want := int(wanted.get(absf(reach), 0))
				var way := _stick.move_vector.dot(Vector2(axis.x, -axis.y))
				_t._expect(percent == want and (reach == 0.0 or signf(way) == signf(reach)),
						"%s: sliding back to %+d%% gives %d%% (%d%%, %.2f)" % [named, roundi(reach * 100.0), want, percent, way])
			await _thumb(home, false)
			_t._expect(_stick.move_vector == Vector2.ZERO and not _stick.is_active(), "letting go stops")
	var last := 0.0
	var rising := true
	for step in 101:
		var strength := TouchJoystick.strength_for(step / 100.0, true)
		rising = rising and strength >= last and strength <= TouchJoystick.strength_for(step / 100.0) + 0.0001
		last = strength
	_t._expect(rising, "Fine never goes down with more travel and never goes past Standard")

	# Keys and the gamepad still give full speed with Fine on.
	await _t._reset_run()
	_game.settings.choose("fine", true)
	Input.action_press("move_right")
	await _t._ticks(20)
	_t._expect(is_equal_approx(_player.velocity.x, _player.top_speed), "keys are not changed (%.2f)" % _player.velocity.x)
	Input.action_release("move_right")
	_game.settings.reset()


func check_saved() -> void:
	DirAccess.remove_absolute(SAVE_PATH)
	var first := Settings.new(SAVE_PATH)
	_t._expect(not first.fine, "the first setting is Standard")
	first.choose("fine", true)
	_t._expect(Settings.new(SAVE_PATH).fine, "Fine is kept")
	first.reset()
	_t._expect(not Settings.new(SAVE_PATH).fine, "Reset is kept")
	for bad: String in ["", "nonsense", "[]", "{\"fine\":true}", "{\"version\":2,\"fine\":true}",
			"{\"version\":1,\"fine\":\"yes\"}", "{\"version\":1,\"fine\":1}"]:
		var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		file.store_string(bad)
		file.close()
		_t._expect(not Settings.new(SAVE_PATH).fine, "'%s' gives Standard" % bad)
	DirAccess.remove_absolute(SAVE_PATH)


func check_screen() -> void:
	await _t._reset_run()
	_check_layout()
	_t._expect(_visit.options_area() == HangarButton.OPTIONS_OPENING_AREA, "a run starts with CONTROLS offered")
	await _press_at(HangarButton.OPTIONS_OPENING_AREA.get_center())
	_t._expect(_game.options_open and _game.state == Game.State.OPTIONS and _screen.visible,
			"a tap opens the preflight screen and the flight waits")
	_t._expect(not _stick.is_active() and not _t._fire_button.is_held(), "the tap steers and fires nothing")
	var run_time := _game.run_time

	# The pad reads a thumb like the stick does, and the jet stays where it is.
	var from := OptionsScreen.PAD.get_center()
	await _thumb(from, true)
	await _slide(from + Vector2(TouchJoystick.TRAVEL_RADIUS * 0.5, 0.0))
	_t._expect(OptionsScreen.reading_text(_screen.reading()) == "RIGHT 31%",
			"the pad shows direction and speed (%s)" % OptionsScreen.reading_text(_screen.reading()))
	await _slide(from + Vector2(-TouchJoystick.TRAVEL_RADIUS * 3.0, -TouchJoystick.TRAVEL_RADIUS * 3.0))
	_t._expect(OptionsScreen.reading_text(_screen.reading()) == "UP LEFT 100%",
			"and a slant (%s)" % OptionsScreen.reading_text(_screen.reading()))
	await _thumb(from, false)
	_t._expect(OptionsScreen.reading_text(_screen.reading()) == "STILL" and not _stick.is_active(),
			"letting go reads still")

	await _press_at(_screen.areas[OptionsScreen.FINE].get_center())
	_t._expect(_game.settings.fine and _stick.fine, "FINE is chosen")
	await _press_at(_screen.areas[OptionsScreen.RESET].get_center())
	_t._expect(not _game.settings.fine and not _stick.fine, "RESET goes back to Standard")
	await _press_at(_screen.areas[OptionsScreen.FINE].get_center())
	await _press_at(_screen.areas[OptionsScreen.BACK].get_center())
	_t._expect(not _game.options_open and _game.state == Game.State.PLAYING and _game.run_time < run_time + 0.2
			and _game.level == 1 and _game.score == 0 and _stick.fine, "BACK starts the run afresh, still on Fine")

	# From the hangar: nothing is bought or started behind it, by touch or by keys.
	await _t._open_hangar(1)
	await _t._ticks(int(Hangar.OPEN_LOCK * 60.0) + 10)
	_game.career.cr = 5000
	await _press_at(Hangar.OPTIONS_BUTTON.get_center())
	_t._expect(_game.options_open and _game.state == Game.State.HANGAR, "the hangar opens it too")
	# The top edges of the hangar's buy and fly buttons, above the screen's own two.
	for id: String in [Hangar.ACTION, Hangar.TAKE_OFF]:
		var under: Rect2 = _hangar.areas[id]
		await _press_at(Vector2(under.get_center().x, under.position.y + 3.0))
	_t._expect(_game.options_open and _game.career.cr == 5000, "nothing under the screen is pressed")
	await _key("fire")
	_t._expect(_game.state == Game.State.HANGAR and _game.career.cr == 5000 and not _game.options_open,
			"fire on BACK leaves it; nothing was bought or started (%d)" % _game.career.cr)
	_hangar._show_cursor = true
	_hangar._cursor = Hangar.TAB_PLANES
	_hangar._move_cursor(1, 0)
	_t._expect(_hangar.selected() == Hangar.OPTIONS, "right of the tabs is CONTROLS (%s)" % _hangar.selected())
	await _key("fire")
	_t._expect(_game.options_open, "fire opens it")
	await _key("move_up")
	await _key("move_up")
	await _key("move_up")
	await _key("move_right")
	await _key("fire")
	_t._expect(_game.settings.fine and _hangar.selected() == Hangar.OPTIONS,
			"the keys choose FINE and leave the hangar's cursor alone (%s)" % _hangar.selected())
	await _key("hangar")
	_t._expect(not _game.options_open and _game.state == Game.State.HANGAR, "H goes back")
	await _press_at(Hangar.OPTIONS_BUTTON.get_center())
	# One picture between the taps, as a finger gives. Settling in between takes a slow
	# browser longer in game time than the guard lasts.
	var back: Vector2 = _screen.areas[OptionsScreen.BACK].get_center()
	_t._touch_event(8, back, true)
	_t._touch_event(8, back, false)
	await _t.get_tree().process_frame
	await _press_at(back)
	_t._expect(not _game.options_open and _game.state == Game.State.HANGAR, "a double tap on BACK does not fly")
	_game.settings.reset()

	await _t._reset_run()
	await _t._ticks(int(Game.OPENING_VISIT * 60.0) + 5)
	_t._expect(_visit.options_area() == Rect2() and not _game.open_options(), "not later in a flight")


func _check_layout() -> void:
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	var all: Array = _screen.areas.values()
	all.append(OptionsScreen.PAD)
	for i in all.size():
		var area: Rect2 = all[i]
		_t._expect(view.encloses(area) and area.size.y >= 88.0 and not area.intersects(MuteButton.AREA),
				"%s is on the screen, large and clear of the sound button" % area)
		for j in range(i + 1, all.size()):
			_t._expect(not area.intersects(all[j]), "%s and %s do not overlap" % [area, all[j]])
	var button := HangarButton.OPTIONS_OPENING_AREA
	_t._expect(view.encloses(button) and not button.intersects(HangarButton.OPENING_AREA)
			and not button.intersects(HangarButton.PRACTICE_OPENING_AREA), "CONTROLS has its own place")


func _press_at(at: Vector2) -> void:
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)
	await _t._settle()


func _thumb(at: Vector2, down: bool) -> void:
	_t._touch_event(9, at, down)
	await _t._settle()


func _slide(at: Vector2) -> void:
	var drag := InputEventScreenDrag.new()
	drag.index = 9
	drag.position = _t._to_window(at)
	Input.parse_input_event(drag)
	await _t._settle()


func _key(action: String) -> void:
	Input.action_press(action)
	await _t._settle()
	Input.action_release(action)
	await _t._settle()
