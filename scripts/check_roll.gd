class_name CheckRoll
extends RefCounted
## Self-test checks for #47, the barrel roll: how long it takes, how fast and which
## way it turns, what it protects from, when it is refused and the touch button.
## self_test.gd is the runner; it builds this group and reaches its helpers through
## `_t` (see check_sides.gd).
##
## The numbers are the documented ones (docs/LEVELS.md), written out on purpose.

const SECONDS := 0.5
const WAIT := 3.0
const BOOST := 1.5

var _t: Node
var _player: Player
var _game: Game
## Rolls the game announced since it was last set to 0.
var _rolled := 0


func _init(runner: Node) -> void:
	_t = runner
	_player = runner._player
	_game = runner._game


func _count_roll() -> void:
	_rolled += 1


## Presses the roll action the way a key does.
func _press_roll() -> void:
	Input.action_press("roll")
	await _t._ticks(2)
	Input.action_release("roll")


func check_controls() -> void:
	var keys := []
	var buttons := []
	for event in InputMap.action_get_events("roll"):
		if event is InputEventKey:
			keys.append(OS.get_keycode_string((event as InputEventKey).physical_keycode))
		elif event is InputEventJoypadButton:
			buttons.append((event as InputEventJoypadButton).button_index)
	keys.sort()
	buttons.sort()
	_t._expect(keys == ["E", "X"], "E and X roll (%s)" % [keys])
	_t._expect(buttons == [JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER],
			"gamepad B and the right shoulder button roll (%s)" % [buttons])


# --- The move -------------------------------------------------------------------


func check_turn() -> void:
	for steer in ["", "move_right", "move_left"]:
		await _check_one_turn(steer)

	# How long it lasts and when the next one is ready, counted in ticks of 1/60 s.
	await _t._reset_run()
	_t._expect(_player.roll_readiness() == 1.0 and _player.roll(0.0), "the first roll is ready at once")
	var lasted := 0
	while _player.is_rolling():
		await _t._ticks(1)
		lasted += 1
	var waited := lasted
	while not _player.roll(0.0) and waited < 400:
		await _t._ticks(1)
		waited += 1
	_t._expect(absf(lasted / 60.0 - SECONDS) < 0.035, "a roll takes 0.5 s (%.2f)" % (lasted / 60.0))
	_t._expect(absf(waited / 60.0 - WAIT) < 0.035,
			"the next roll is ready 3 s after the last one started (%.2f)" % (waited / 60.0))
	await _t._reset_run()


## Flies one roll while holding `steer` ("" flies straight).
func _check_one_turn(steer: String) -> void:
	await _t._reset_run()
	var side := -1.0 if steer == "move_left" else 1.0
	if steer != "":
		_player.position.x = -4.0 * side
		Input.action_press(steer)
		await _t._ticks(40)  # until the lean is steady
		_player.position.x = -4.0 * side
	var pivot: Node3D = _t._bank_pivot
	var speed_before := absf(_player.velocity.x)
	var fastest := 0.0
	var turned := 0.0
	var last := pivot.rotation.y
	_rolled = 0
	_game.jet_rolled.connect(_count_roll)
	_player.roll(0.0 if steer == "" else side)
	while true:
		await _t._ticks(1)
		turned += wrapf(pivot.rotation.y - last, -PI, PI)
		last = pivot.rotation.y
		if not _player.is_rolling():
			break
		fastest = maxf(fastest, absf(_player.velocity.x))
	_game.jet_rolled.disconnect(_count_roll)
	_t._release_all()
	var name := steer if steer != "" else "no direction"
	_t._expect(absf(turned - TAU * side) < 0.05,
			"a roll with %s is one full turn that way (%.2f of %.2f)" % [name, turned, TAU * side])
	_t._expect(_rolled == 1, "one roll is announced once (%d)" % _rolled)
	if steer == "":
		_t._expect(absf(wrapf(pivot.rotation.y, -PI, PI)) < 0.01, "it ends level")
		_t._expect(_player.position.is_equal_approx(Game.PLAYER_START), "a roll without steering stays in place")
	else:
		_t._expect(absf(speed_before - 9.0) < 0.01 and absf(fastest - 9.0 * BOOST) < 0.01,
				"the jet flies 9 before and 13.5 during the roll (%.2f, %.2f)" % [speed_before, fastest])


# --- What it protects from --------------------------------------------------------


## Nothing touches a rolling jet; it can be hit again the moment the roll is over.
func check_safety() -> void:
	for threat in ["scout", "diver", "pulse", "boss"]:
		await _t._reset_run()
		_game.lives = 1000
		_game.chain.kill(10)
		if threat == "boss" or threat == "pulse":
			_game.skip_to_wave(4)
			await _t._ticks(110)  # the boss has flown in
		_player.roll(0.0)
		var ship := _put_on_jet(threat, null)
		for tick in 20:
			await _t._ticks(1)
			_put_on_jet(threat, ship)
		_t._expect(_player.is_rolling() and _game.lives == 1000 and _game.chain.chain == 1,
				"a %s on a rolling jet costs no life and no chain (lives %d)" % [threat, _game.lives])
		_t._expect(_player.visible, "a rolling jet does not blink")
		if ship != null:
			_t._expect(ship.is_alive(), "the jet rolls through the %s without breaking it" % threat)
		while _player.is_rolling():
			await _t._ticks(1)
		_put_on_jet(threat, ship)
		await _t._ticks(2)
		_t._expect(_game.lives == 999, "right after the roll the %s hits again (lives %d)" % [threat, _game.lives])

	await _t._reset_run()
	_player.roll(0.0)
	_game.crystals.drop(_t._player_position())
	Input.action_press("fire")
	await _t._ticks(25)
	Input.action_release("fire")
	_t._expect(_player.is_rolling() and _game.guns.twin_active(), "a crystal is collected during a roll")
	_t._expect(_game.guns.shots_fired >= 12, "the guns keep firing during a roll (%d shots)" % _game.guns.shots_fired)
	await _t._reset_run()


## Puts a threat on the jet, or keeps `ship` there; returns the ship when it is one.
func _put_on_jet(threat: String, ship: Enemy) -> Enemy:
	match threat:
		"scout":
			if ship == null:
				ship = _game.enemies.launch_scout(_t._player_position())
			ship.position = _player.position
		"diver":
			if ship == null:
				ship = _game.enemies.launch_diver(0.0)
			ship.position = _player.position
		"pulse":
			_game.boss._pulses[0].position = _player.position
			_game.boss._pulses[0].visible = true
		"boss":
			_player.position = Vector3(_game.boss.position.x, _game.boss.position.y, 0.0)
	return ship


# --- When it is refused -----------------------------------------------------------


func check_refused() -> void:
	_game.jet_rolled.connect(_count_roll)
	await _t._reset_run()
	_rolled = 0
	await _press_roll()
	await _t._ticks(60)
	await _press_roll()
	_t._expect(_rolled == 1 and not _player.is_rolling(), "a second press within the wait does nothing (%d)" % _rolled)
	_t._expect(_player.roll_readiness() > 0.3 and _player.roll_readiness() < 0.4,
			"the button shows how much of the wait is over (%.2f)" % _player.roll_readiness())

	# On the game-over panel, with the key and with the button; and no press is kept.
	await _t._reset_run()
	await _t._lose_all_lives()
	_rolled = 0
	await _press_roll()
	await _t._ticks(60)
	_t._touch_event(6, RollButton.CENTRE, true)
	_t._touch_event(6, RollButton.CENTRE, false)
	await _t._settle()
	_t._expect(_rolled == 0 and _game.state == Game.State.GAME_OVER, "no roll and no restart on the game-over panel")
	_game.restart()
	await _t._ticks(5)
	_t._expect(_rolled == 0 and not _player.is_rolling(), "a press from before the restart is forgotten")

	await _t._open_hangar(1)
	_rolled = 0
	await _press_roll()
	_t._expect(_rolled == 0, "no roll in the hangar")
	_game.jet_rolled.disconnect(_count_roll)
	await _t._reset_run()


# --- The touch button ---------------------------------------------------------------


func check_button() -> void:
	await _t._reset_run()
	_game.lives = 1000
	var fire: FireButton = _t._fire_button
	var stick: TouchJoystick = _t._joystick
	_check_button_place(fire, stick)

	# A tap rolls once and neither fires nor steers. Rolls are counted: in a slow browser
	# a whole roll can fit between two pictures, so "is it rolling now" comes too late.
	_rolled = 0
	_game.jet_rolled.connect(_count_roll)
	var fired := _game.guns.shots_fired
	_t._touch_event(1, RollButton.CENTRE, true)
	await _t._settle()
	await _t._ticks(2)
	_t._expect(_rolled == 1, "a tap on the button rolls (%d)" % _rolled)
	_t._expect(not fire.is_held() and not stick.is_active() and _game.guns.shots_fired == fired,
			"the rolling finger neither fires nor steers")
	_t._drag_event(1, fire.button_centre())
	await _t._settle()
	_t._expect(not fire.is_held(), "a finger that slides from ROLL to FIRE does not fire")
	await _t._ticks(200)
	_t._expect(_rolled == 1, "a finger that stays down rolls only once (%d)" % _rolled)
	_t._touch_event(1, fire.button_centre(), false)
	await _t._settle()

	# One thumb steers, one fires, and a tap on ROLL stops neither.
	_player.position.x = 3.0
	_t._touch_event(1, stick.base_centre() + Vector2(-60.0, 0.0), true)
	_t._touch_event(2, fire.button_centre(), true)
	await _t._settle()
	fired = _game.guns.shots_fired
	_t._touch_event(3, RollButton.CENTRE, true)
	await _t._settle()
	await _t._ticks(8)
	_t._expect(_rolled == 2 and _player._roll_side == -1.0, "with the stick to the left the roll goes left")
	_t._expect(stick.is_active() and fire.is_held() and _game.guns.shots_fired > fired,
			"steering and firing go on during the roll")
	for finger in [3, 2, 1]:
		_t._touch_event(finger, RollButton.CENTRE, false)
	await _t._settle()

	await _t._reset_run()
	_rolled = 0
	var beside := RollButton.CENTRE - Vector2(RollButton.RADIUS + 6.0, 0.0)
	_t._touch_event(4, beside, true)
	_t._touch_event(4, beside, false)
	await _t._settle()
	_t._expect(_rolled == 0, "a tap beside the button does not roll (%d)" % _rolled)
	_game.jet_rolled.disconnect(_count_roll)
	await _t._reset_run()


func _check_button_place(fire: FireButton, stick: TouchJoystick) -> void:
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	var reach := Vector2.ONE * RollButton.RADIUS
	var box := Rect2(RollButton.CENTRE - reach, reach * 2.0)
	_t._expect(view.encloses(box) and box.size.x >= 88.0, "the ROLL button is on the screen and %d wide" % box.size.x)
	_t._expect(RollButton.CENTRE.distance_to(fire.button_centre()) > RollButton.RADIUS + FireButton.BUTTON_RADIUS,
			"the ROLL button does not touch the FIRE button")
	_t._expect(RollButton.CENTRE.distance_to(stick.base_centre()) > RollButton.RADIUS + TouchJoystick.ZONE_RADIUS,
			"the ROLL button is clear of the stick's area")
	_t._expect(not box.intersects(MuteButton.AREA), "the ROLL button is clear of the sound button")
	for name in ["Score", "Lives", "Level", "Stage", "Twin", "Banner", "Alert", "BossBar"]:
		var label: Control = _t._hud.find_child(name, true, false)
		_t._expect(label != null and not box.intersects(label.get_global_rect()),
				"the ROLL button is clear of %s" % name)
