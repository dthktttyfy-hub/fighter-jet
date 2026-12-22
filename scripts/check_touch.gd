class_name CheckTouch
extends RefCounted
## Self-test checks for the touch stick: layout, steering, precision (#57), release,
## a second finger and the reach of its zone, and the hint shown at the start.
## self_test.gd is the runner; see check_sides.gd.

## Touch layout and safe-area expectations, in viewport units. See the layout
## image in docs/art/touch-layout.png.
const TOUCH_EDGE_CLEARANCE := 24.0
const TOUCH_ZONE_MIN_RADIUS := 160.0
## Touch presses slide this far from where they land: beyond any sane travel
## radius, so the stick is at full deflection, and well inside its zone.
const TOUCH_TEST_REACH := 100.0
## Screen-space push directions; diagonals are normalised where used.
const TOUCH_SCREEN_DIRECTIONS := [
	Vector2(1.0, 0.0),
	Vector2(-1.0, 0.0),
	Vector2(0.0, -1.0),
	Vector2(0.0, 1.0),
	Vector2(1.0, -1.0),
	Vector2(-1.0, -1.0),
	Vector2(1.0, 1.0),
	Vector2(-1.0, 1.0),
]

var _t: Node
var _player: Player
var _joystick: TouchJoystick
var _hud: Hud


func _init(runner: Node) -> void:
	_t = runner
	_player = runner._player
	_joystick = runner._joystick
	_hud = runner._hud


func check_hint_at_start() -> void:
	_t._expect(_hud.is_hint_shown(), "the controls hint shows when the game starts")
	_t._expect(_hud.is_footer_shown() and _hud.footer_text() != "", "the build footer shows with the hint (%s)" % _hud.footer_text())
	_t._expect(_hud.score_text() == "RUN CR 0", "the score starts at 0 (%s)" % _hud.score_text())
	_t._expect(_hud.lives_text() == "LIVES 3", "the jet starts with 3 lives (%s)" % _hud.lives_text())


func check_layout() -> void:
	var view := _t.get_viewport().get_visible_rect().size
	_t._expect(view == Vector2(720.0, 1280.0),
			"the touch layout is checked at the design view 720x1280 (got %s)" % view)
	var centre := _joystick.base_centre()
	var left_clearance := centre.x - TouchJoystick.BASE_RADIUS
	_t._expect(left_clearance >= TOUCH_EDGE_CLEARANCE,
			"the stick base clears the left edge by %.0f units (needs %.0f)" % [
					left_clearance, TOUCH_EDGE_CLEARANCE])
	var bottom_clearance := view.y - centre.y - TouchJoystick.BASE_RADIUS
	_t._expect(bottom_clearance >= TOUCH_EDGE_CLEARANCE,
			"the stick base clears the bottom edge by %.0f units (needs %.0f)" % [
					bottom_clearance, TOUCH_EDGE_CLEARANCE])
	_t._expect(TouchJoystick.BASE_RADIUS >= 70.0 and TouchJoystick.BASE_RADIUS <= 120.0,
			"the stick base is thumb-sized (radius %.0f)" % TouchJoystick.BASE_RADIUS)
	_t._expect(TouchJoystick.KNOB_RADIUS + TouchJoystick.TRAVEL_RADIUS
			<= TouchJoystick.BASE_RADIUS + 2.0, "the knob stays on its base")
	_t._expect(TouchJoystick.ZONE_RADIUS >= TOUCH_ZONE_MIN_RADIUS,
			"the grabbing zone is generous (radius %.0f)" % TouchJoystick.ZONE_RADIUS)
	_t._expect(centre.x + TouchJoystick.ZONE_RADIUS <= view.x * 0.6,
			"the zone leaves the right half for future buttons")
	_t._expect(centre.distance_to(Vector2(0.0, view.y)) <= TouchJoystick.ZONE_RADIUS,
			"the lower-left corner is inside the grabbing zone")
	_t._expect(DisplayServer.is_touchscreen_available() or not _joystick.visible,
			"the stick is hidden on a device without touch")

	# Safe-area maths with made-up sizes: an inset hidden inside the letterbox
	# bars costs nothing, an inset reaching past them pushes the stick inwards.
	var no_bars := TouchJoystick.extra_margin(
			Vector2(720.0, 1280.0), view, Vector2(30.0, 40.0))
	_t._expect(no_bars.distance_to(Vector2(30.0, 40.0)) < CheckFlight.TOLERANCE,
			"an inset passes through when nothing is letterboxed (got %s)" % no_bars)
	var inside_bars := TouchJoystick.extra_margin(
			Vector2(390.0, 844.0), view, Vector2(0.0, 75.0))
	_t._expect(inside_bars == Vector2.ZERO,
			"an inset inside the bars costs nothing (got %s)" % inside_bars)
	var beyond_bars := TouchJoystick.extra_margin(
			Vector2(390.0, 844.0), view, Vector2(0.0, 100.0))
	_t._expect(absf(beyond_bars.x) < CheckFlight.TOLERANCE and absf(beyond_bars.y - 45.54) < 0.01,
			"an inset past the bars adds 45.5 view units (got %s)" % beyond_bars)
	_t._expect(TouchJoystick.extra_margin(Vector2.ZERO, view, Vector2(48.0, 48.0)) == Vector2.ZERO,
			"a zero window (headless) means no extra margin")


func check_movement() -> void:
	var centre := _joystick.base_centre()
	# The first real touch reveals the stick.
	var right := centre + Vector2.RIGHT * TOUCH_TEST_REACH
	_t._touch_event(0, right, true)
	await _t._settle()
	_t._expect(_joystick.visible, "the first touch reveals the stick")
	_t._touch_event(0, right, false)
	await _t._settle()

	for screen_dir: Vector2 in TOUCH_SCREEN_DIRECTIONS:
		var aim := screen_dir.normalized()
		var at := centre + aim * TOUCH_TEST_REACH
		await _t._reset_player()
		await _t._stick_press(0, at)
		await _t._settle()
		await _t._ticks(10)
		var start: Vector2 = _t._player_position()
		await _t._ticks(10)
		var travelled: Vector2 = _t._player_position() - start
		if aim.x != 0.0 and aim.y != 0.0:
			_t._expect(absf(_player.velocity.length() - 9.0) < CheckFlight.TOLERANCE,
					"a diagonal touch keeps the speed at 9 (got %.3f)"
					% _player.velocity.length())
		_t._touch_event(0, at, false)
		# The screen's +y points down; the game's +y points up the screen.
		var world := Vector2(aim.x, -aim.y)
		var expected := world * 9.0 * 10.0 / Engine.physics_ticks_per_second
		_t._expect(travelled.distance_to(expected) < CheckFlight.TOLERANCE,
				"a touch push %s travels %s in 10 ticks (got %s)" % [
						screen_dir, expected, travelled])
		await _t._ticks(10)
		var stopped: Vector2 = _t._player_position()
		await _t._ticks(5)
		_t._expect(_t._player_position() == stopped, "a touch push %s stops after release" % screen_dir)

	# A gentle push moves slower, like a gamepad stick past its deadzone.
	var gentle := centre + Vector2.RIGHT * TouchJoystick.TRAVEL_RADIUS * 0.6
	await _t._reset_player()
	await _t._stick_press(0, gentle)
	await _t._settle()
	await _t._ticks(10)
	var before: Vector2 = _t._player_position()
	await _t._ticks(10)
	var moved: Vector2 = _t._player_position() - before
	_t._touch_event(0, gentle, false)
	var slowed := 9.0 * TouchJoystick.strength_for(0.6)
	_t._expect(absf(moved.x - slowed * 10.0 / Engine.physics_ticks_per_second) < CheckFlight.TOLERANCE,
			"a 60%% push moves at %.1f units/s (moved %.4f)" % [slowed, moved.x])
	_t._expect(absf(moved.y) < CheckFlight.TOLERANCE, "a 60%% push stays on its axis")
	await _t._ticks(10)

	# A thumb resting near the centre is ignored.
	var resting := centre + Vector2.RIGHT * TouchJoystick.TRAVEL_RADIUS * 0.1
	await _t._reset_player()
	await _t._stick_press(0, resting)
	await _t._settle()
	await _t._ticks(5)
	_t._expect(_joystick.move_vector == Vector2.ZERO, "a touch inside the deadzone steers nothing")
	_t._expect(_t._player_position() == Vector2.ZERO, "the jet stays put inside the deadzone")
	_t._touch_event(0, resting, false)
	await _t._settle()


## #57: a thumb that lands off the middle does not jolt the jet, small slides give
## small speeds, and sliding back after a push past the edge slows at once.
func check_precision() -> void:
	var home := _joystick.base_centre()
	var travel := TouchJoystick.TRAVEL_RADIUS

	# The speed curve: nothing in the deadzone, gentle at first, full at the edge.
	_t._expect(TouchJoystick.strength_for(TouchJoystick.DEADZONE) == 0.0, "the deadzone gives no speed")
	_t._expect(TouchJoystick.strength_for(1.0) == 1.0 and TouchJoystick.strength_for(1.5) == 1.0,
			"the edge of the travel and beyond give full speed")
	var half := TouchJoystick.strength_for(0.5)
	_t._expect(half > 0.25 and half < 0.5, "halfway gives less than half speed (%.3f)" % half)
	var rising := true
	for step in range(1, 21):
		rising = rising and TouchJoystick.strength_for(step / 20.0) >= TouchJoystick.strength_for((step - 1) / 20.0)
	_t._expect(rising, "the speed never drops as the thumb slides out")

	# Landing anywhere in the zone, even far off the middle, moves nothing; the base
	# goes where the thumb is.
	for landing: Vector2 in [Vector2(100.0, 0.0), Vector2(-60.0, -120.0), Vector2(140.0, -140.0)]:
		await _t._reset_player()
		_t._touch_event(0, home + landing, true)
		await _t._settle()
		await _t._ticks(10)
		_t._expect(_joystick.is_active() and _joystick.move_vector == Vector2.ZERO,
				"a thumb landing %s from home holds the stick and steers nothing" % landing)
		_t._expect(_t._player_position() == Vector2.ZERO, "the jet stays put after a landing %s from home" % landing)
		_t._expect(_joystick.middle().distance_to(home + landing) < 0.01, "the stick's middle goes where the thumb landed")
		# A small slide from there steers a little, along the slide only.
		_t._drag_event(0, home + landing + Vector2(travel * 0.3, 0.0))
		await _t._settle()
		var small := _joystick.move_vector
		_t._expect(absf(small.x - TouchJoystick.strength_for(0.3)) < CheckFlight.TOLERANCE and absf(small.y) < CheckFlight.TOLERANCE,
				"a slide of 30%% of the travel from a landing %s gives %.3f to the right (got %s)" % [
						landing, TouchJoystick.strength_for(0.3), small])
		_t._touch_event(0, home + landing + Vector2(travel * 0.3, 0.0), false)
		await _t._settle()
		_t._expect(_joystick.middle().distance_to(home) < 0.01, "after a release the stick waits at home again")

	# Past the edge the middle follows the thumb, so the way back slows the jet at once.
	await _t._reset_player()
	_t._touch_event(0, home, true)
	await _t._settle()
	_t._drag_event(0, home + Vector2(travel * 2.0, 0.0))
	await _t._settle()
	_t._expect(is_equal_approx(_joystick.move_vector.x, 1.0), "a slide past the edge flies at full speed")
	var turn := home + Vector2(travel * 2.0, 0.0)
	_t._drag_event(0, turn + Vector2(-travel * 0.25, 0.0))
	await _t._settle()
	var slower := _joystick.move_vector.x
	_t._expect(absf(slower - TouchJoystick.strength_for(0.75)) < CheckFlight.TOLERANCE,
			"a quarter of the travel back slows the jet at once (%.3f)" % slower)
	_t._drag_event(0, turn + Vector2(-travel, 0.0))
	await _t._settle()
	_t._expect(_joystick.move_vector == Vector2.ZERO, "one travel back stops the jet")
	_t._drag_event(0, turn + Vector2(-travel * 2.5, 0.0))
	await _t._settle()
	_t._expect(is_equal_approx(_joystick.move_vector.x, -1.0), "two travels back and more fly full speed the other way")
	_t._touch_event(0, turn + Vector2(-travel * 2.5, 0.0), false)
	await _t._settle()
	_t._expect(_joystick.move_vector == Vector2.ZERO, "lifting the thumb stops the steering at once")
	await _t._ticks(10)


func check_release_and_cancel() -> void:
	var centre := _joystick.base_centre()
	var up := centre + Vector2.UP * TOUCH_TEST_REACH

	# The system may cancel a touch (a call, a gesture): it must let go at once.
	await _t._reset_player()
	await _t._stick_press(0, up)
	await _t._settle()
	await _t._ticks(6)
	_t._expect(_joystick.move_vector.y > 0.9, "a touch up steers up")
	_t._touch_event(0, up, false, true)
	await _t._settle()
	_t._expect(_joystick.move_vector == Vector2.ZERO, "a cancelled touch releases the stick")
	await _t._ticks(10)
	var stopped: Vector2 = _t._player_position()
	await _t._ticks(5)
	_t._expect(_t._player_position() == stopped, "the jet stops after a cancelled touch")

	# Losing the window focus stops the jet even with the finger still down.
	await _t._reset_player()
	await _t._stick_press(0, up)
	await _t._settle()
	await _t._ticks(6)
	_joystick.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _t._settle()
	_t._expect(_joystick.move_vector == Vector2.ZERO, "focus loss releases the stick")
	_t._drag_event(0, up)
	await _t._settle()
	_t._expect(_joystick.move_vector == Vector2.ZERO, "a drag from a focus-lost finger is ignored")
	await _t._ticks(10)
	stopped = _t._player_position()
	await _t._ticks(5)
	_t._expect(_t._player_position() == stopped, "the jet stays stopped after focus loss")
	_t._touch_event(0, up, false)
	await _t._settle()


func check_second_finger() -> void:
	var centre := _joystick.base_centre()
	var right := centre + Vector2.RIGHT * TOUCH_TEST_REACH
	var up := centre + Vector2.UP * TOUCH_TEST_REACH
	await _t._reset_player()
	await _t._stick_press(0, right)
	await _t._settle()
	await _t._ticks(4)
	var held := _joystick.move_vector
	_t._expect(held.x > 0.9 and absf(held.y) < CheckFlight.TOLERANCE, "one finger steers while held")

	# A second finger on the stick must not take over or change the vector.
	_t._touch_event(1, up, true)
	await _t._settle()
	_t._expect(_joystick.move_vector.is_equal_approx(held),
			"a second finger pressing does not change the vector")
	_t._drag_event(1, centre + Vector2.LEFT * TOUCH_TEST_REACH)
	await _t._settle()
	_t._expect(_joystick.move_vector.is_equal_approx(held),
			"a second finger dragging does not steer")

	# The second finger started while the stick was held, so lifting the first
	# releases the stick; the second stays inert until it is lifted and touched again.
	_t._touch_event(0, right, false)
	await _t._settle()
	_t._expect(_joystick.move_vector == Vector2.ZERO,
			"lifting the first finger releases the stick even with a second finger down")
	_t._drag_event(1, up)
	await _t._settle()
	_t._expect(_joystick.move_vector == Vector2.ZERO,
			"the held-over second finger cannot steer the free stick")
	_t._touch_event(1, up, false)
	await _t._settle()

	# A fresh touch works normally after all of that.
	await _t._stick_press(2, up)
	await _t._settle()
	_t._expect(_joystick.move_vector.y > 0.9, "a fresh touch steers again")
	_t._touch_event(2, up, false)
	await _t._settle()


func check_zone_reach() -> void:
	var centre := _joystick.base_centre()
	var view := _t.get_viewport().get_visible_rect().size
	var far := Vector2(view.x * 0.5, 80.0)
	await _t._reset_player()
	_t._touch_event(2, far, true)
	await _t._settle()
	_t._expect(not _joystick.is_active(), "a touch outside the zone is not grabbed")
	_t._drag_event(2, centre)
	await _t._settle()
	_t._expect(not _joystick.is_active(), "a drag into the zone does not grab")
	await _t._ticks(5)
	_t._expect(_t._player_position() == Vector2.ZERO, "the jet ignores touches outside the zone")
	_t._touch_event(2, centre, false)
	await _t._settle()

	# The natural thumb corner still reaches the stick.
	var corner := Vector2(4.0, view.y - 4.0)
	_t._touch_event(3, corner, true)
	await _t._settle()
	_t._expect(_joystick.is_active(), "a touch in the lower-left corner grabs the stick")
	_t._expect(absf(_joystick.move_vector.length() - 1.0) < CheckFlight.TOLERANCE,
			"the corner gives full deflection (length %.3f)" % _joystick.move_vector.length())
	_t._touch_event(3, corner, false)
	await _t._settle()
