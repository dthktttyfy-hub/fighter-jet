class_name CheckHangar
extends RefCounted
## Self-test checks for #46 and the planes of #47: what every upgrade and every plane
## really changes, the picks, what is refused, and the hangar with every control.
## self_test.gd is the runner; it builds this group and reaches its helpers through
## `_t` (see check_sides.gd).
##
## The numbers are the documented ones (docs/LEVELS.md), written out on purpose.

const STEPS := {"engine": 3, "rapid": 3, "guns": 2, "life": 3, "twin": 2, "roll": 2}
## What a jet does: speed, seconds between volleys, shots a volley, twin seconds and
## seconds from roll to roll.
const PLAIN := [9.0, 0.125, 2, 8.0, 3.0]
const PLANES := {
	"nighthawk": PLAIN,
	"raptor": [10.35, 0.14, 2, 8.0, 2.5],
	"spirit": [7.92, 0.125, 3, 11.0, 3.0],
}
const OPENS_AFTER := {"nighthawk": 0, "raptor": 1, "spirit": 3}
## The jet after every step of one upgrade.
const UPGRADED := {
	"engine": [[9.72, 0.125, 2, 8.0, 3.0], [10.44, 0.125, 2, 8.0, 3.0], [11.16, 0.125, 2, 8.0, 3.0]],
	"rapid": [[9.0, 0.1125, 2, 8.0, 3.0], [9.0, 0.10125, 2, 8.0, 3.0], [9.0, 0.091125, 2, 8.0, 3.0]],
	"guns": [[9.0, 0.125, 3, 8.0, 3.0], [9.0, 0.125, 5, 8.0, 3.0]],
	"twin": [[9.0, 0.125, 2, 11.0, 3.0], [9.0, 0.125, 2, 14.0, 3.0]],
	"roll": [[9.0, 0.125, 2, 8.0, 2.4], [9.0, 0.125, 2, 8.0, 1.8]],
}
## The width for text in an upgrade tile: the tile without its two margins.
const TILE_TEXT := 321.0 - 36.0

var _t: Node
var _game: Game
var _player: Player
var _hangar: Hangar
var _volleys := 0


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_hangar = runner._main.get_node("Hangar/Menu")


func _count_volley(_twin: bool) -> void:
	_volleys += 1


func check_data() -> void:
	var steps := {}
	for id in Upgrades.ids():
		steps[id] = Upgrades.steps(id)
	_t._expect(steps == STEPS, "the six upgrades have the documented steps (%s)" % steps)
	_t._expect(Planes.ids() == ["nighthawk", "raptor", "spirit"], "there are three planes")


func check_layout() -> void:
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	_t._expect(view.size == Vector2(720.0, 1280.0), "the hangar is checked at 720x1280 (got %s)" % view.size)
	var ids := _hangar.areas.keys()
	_t._expect(ids.size() == 10, "six upgrades, three planes and one button are on the screen (%d)" % ids.size())
	for i in ids.size():
		var area: Rect2 = _hangar.areas[ids[i]]
		_t._expect(view.encloses(area) and area.size.x >= 88.0 and area.size.y >= 88.0,
				"%s is on the screen and at least 88 high (%s)" % [ids[i], area])
		_t._expect(not area.intersects(MuteButton.AREA), "%s is clear of the sound button" % ids[i])
		for j in range(i + 1, ids.size()):
			_t._expect(not area.intersects(_hangar.areas[ids[j]]), "%s and %s do not overlap" % [ids[i], ids[j]])
	# Every text fits its box at the size it is drawn.
	for id in Upgrades.ids():
		var marks := Upgrades.steps(id) * 26.0
		_expect_fits(Upgrades.TABLE[id]["title"], 28, TILE_TEXT)
		_expect_fits(Upgrades.TABLE[id]["effect"], 24, TILE_TEXT - marks)
	for id in Planes.ids():
		_expect_fits(Planes.TABLE[id]["title"], 27, Hangar.PLANE_SIZE.x - 8.0)
		_expect_fits(Planes.TABLE[id]["feel"], 21, Hangar.PLANE_SIZE.x - 8.0)


func _expect_fits(text: String, size: int, room: float) -> void:
	var width := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	_t._expect(width <= room, "'%s' fits its box (%.0f of %.0f)" % [text, width, room])


# --- What a jet does, measured in flight ------------------------------------------


## Starts level 2 with the loadout as it is and measures the jet, in the order of PLAIN.
func _measure() -> Array:
	_game.skip_to_level(2)
	_player.position = Vector3(-4.6, -8.7, 0.0)
	Input.action_press("move_right")
	await _t._ticks(10)
	var speed := _player.velocity.x
	_t._release_all()

	# 41 volleys are 40 pauses.
	_game.volley_fired.connect(_count_volley)
	_volleys = 0
	Input.action_press("fire")
	while _volleys < 1:
		await _t._ticks(1)
	var shots := _game.guns.shots_fired
	var ticks := 0
	while _volleys < 41:
		await _t._ticks(1)
		ticks += 1
	Input.action_release("fire")
	_game.volley_fired.disconnect(_count_volley)
	var each := (_game.guns.shots_fired - shots) / 40.0

	_game.crystals.drop(_t._player_position())
	await _t._ticks(2)
	var twin := 0
	while _game.guns.twin_active():
		await _t._ticks(1)
		twin += 1
	_player.roll(0.0)
	var wait := 0
	while _player.roll_readiness() < 1.0:
		await _t._ticks(1)
		wait += 1
	return [speed, ticks / 60.0 / 40.0, each, twin / 60.0, wait / 60.0]


func _expect_jet(what: String, wanted: Array) -> void:
	var seen := await _measure()
	_t._expect(absf(seen[0] - wanted[0]) < 0.02, "%s: flies %.2f units a second (%.2f)" % [what, wanted[0], seen[0]])
	_t._expect(absf(seen[1] - wanted[1]) < 0.001, "%s: a volley every %.4f s (%.4f)" % [what, wanted[1], seen[1]])
	_t._expect(seen[2] == float(wanted[2]), "%s: %d shots a volley (%.2f)" % [what, wanted[2], seen[2]])
	_t._expect(absf(seen[3] - wanted[3]) < 0.06, "%s: twin shots last %.1f s (%.2f)" % [what, wanted[3], seen[3]])
	_t._expect(absf(seen[4] - wanted[4]) < 0.04, "%s: the roll is ready after %.1f s (%.2f)" % [what, wanted[4], seen[4]])


func check_upgrades_work() -> void:
	for id: String in UPGRADED:
		await _t._reset_run()
		for step in UPGRADED[id].size():
			_game.loadout.upgrade(id)
			await _expect_jet("%s step %d" % [id, step + 1], UPGRADED[id][step])

	# Extra life: at once, in the hangar.
	await _t._open_hangar(1)
	var lives := _game.lives
	_t._expect(_game.choose_upgrade("life") and _game.lives == lives + 1, "extra life gives one life at once")
	await _t._settle()
	_t._expect(_t._hud.lives_text().contains(str(lives + 1)), "and the HUD shows it (%s)" % _t._hud.lives_text())
	await _check_most_shots()


## The most shots that can fly at once: every upgrade, every plane, twin shots, from
## the bottom of the field. The pool must never run dry.
func _check_most_shots() -> void:
	var most := 0
	_game.volley_fired.connect(_count_volley)
	for plane in Planes.ids():
		await _t._reset_run()
		_complete_jet()
		_game.loadout.plane = plane
		_game.skip_to_level(2)
		_player.position.y = Playfield.PLAYER_BOUNDS.position.y
		_game.guns.start_twin()
		_volleys = 0
		Input.action_press("fire")
		for tick in 180:
			await _t._ticks(1)
			most = maxi(most, _game.guns.active_shots().size())
		Input.action_release("fire")
		_t._expect(_volleys > 15 and _game.guns.shots_fired == _volleys * 7,
				"a complete %s fires 5 shots and 2 twin shots every time (%d in %d)" % [plane, _game.guns.shots_fired, _volleys])
	_game.volley_fired.disconnect(_count_volley)
	print("HANGAR most shots in the air: %d of %d" % [most, Guns.POOL_SIZE])
	_t._expect(most <= Guns.POOL_SIZE, "the most shots in the air fit the pool (%d of %d)" % [most, Guns.POOL_SIZE])
	await _t._reset_run()


## Every upgrade to its last step, leaving `left_out` one step short.
func _complete_jet(left_out := "") -> void:
	for id in Upgrades.ids():
		while _game.loadout.step(id) < Upgrades.steps(id) - int(id == left_out):
			_game.loadout.upgrade(id)


# --- Picks ------------------------------------------------------------------------


func check_picks() -> void:
	# Two picks after a clean level; a third is refused, and so is taking off early.
	await _t._open_hangar(1)
	_t._expect(_game.picks_left == 2, "a level without a hit gives two upgrades (%d)" % _game.picks_left)
	_t._expect(not _game.take_off() and _game.level == 1, "no take-off while an upgrade is still to be picked")
	_t._expect(_game.choose_upgrade("engine") and _game.choose_upgrade("engine"), "the same upgrade can be picked twice")
	_t._expect(not _game.choose_upgrade("rapid") and _game.loadout.step("rapid") == 0, "a third pick is refused")
	_t._expect(_game.take_off() and _game.level == 2 and is_equal_approx(_player.top_speed, 10.44),
			"then it takes off with both engine steps (%.2f)" % _player.top_speed)
	_t._expect(not _game.choose_upgrade("rapid") and not _game.choose_plane("raptor") and not _game.take_off(),
			"nothing can be chosen in flight")

	# One pick after a level with hits, two again after the next clean one.
	await _t._open_hangar(1, 2)
	_t._expect(_game.picks_left == 1, "a level with hits gives one upgrade (%d)" % _game.picks_left)
	_game.choose_upgrade("life")
	_game.take_off()
	await _t._open_hangar(0)
	_t._expect(_game.level == 2 and _game.picks_left == 2, "the next clean level gives two again (%d)" % _game.picks_left)

	# A full upgrade is refused; a complete jet has nothing left to pick and flies on.
	for step in 3:
		_game.loadout.upgrade("rapid")
	_t._expect(not _game.can_upgrade("rapid") and not _game.choose_upgrade("rapid") and _game.picks_left == 2,
			"a full upgrade is refused and costs no pick")
	_complete_jet("twin")
	_t._expect(_game.choose_upgrade("twin") and _game.picks_left == 0, "the last upgrade there is ends the picking")
	_t._expect(_game.take_off(), "a complete jet takes off")
	await _t._open_hangar(0)
	_t._expect(_game.picks_left == 0 and _game.level == 3, "with everything upgraded the next hangar asks for nothing")

	_game.restart()
	_t._expect(_game.loadout.plane == "nighthawk" and is_equal_approx(_player.top_speed, 9.0)
			and is_equal_approx(_game.guns.fire_interval, 0.125) and _game.guns.muzzles.size() == 2
			and is_equal_approx(_game.guns.twin_time, 8.0) and is_equal_approx(_player.roll_wait, 3.0),
			"a new run starts with a plain Nighthawk")
	await _t._reset_run()


# --- Planes -----------------------------------------------------------------------


func check_planes() -> void:
	for level in range(1, 5):
		await _t._open_hangar(level)
		for id in ["spirit", "raptor", "nighthawk"]:
			var flown := _game.loadout.plane
			var opens: int = OPENS_AFTER[id]
			_t._expect(_game.choose_plane(id) == (level >= opens and id != flown),
					"after level %d the %s is %s" % [level, id, "open" if level >= opens else "locked"])

	var radius: float = _t._player_radius_for_tests()
	var nodes: int = _t.get_tree().get_node_count()
	var meshes := {}
	for id: String in PLANES:
		await _t._reset_run()
		_game.loadout.plane = id
		await _expect_jet("the %s" % id, PLANES[id])
		_t._check_model(id)
		_t._check_exhaust_glow()
		meshes[_t._airframe().mesh] = true
		_t._expect(_t._player_radius_for_tests() == radius, "the %s has the same hit circle" % id)
	_t._expect(meshes.size() == 3, "every plane has its own model")
	_t._expect(_t.get_tree().get_node_count() == nodes, "changing planes adds no node")

	# Upgrades stay when the plane changes.
	await _t._open_hangar(3)
	_game.choose_upgrade("engine")
	_game.choose_plane("spirit")
	_game.choose_upgrade("guns")
	_game.take_off()
	_t._expect(is_equal_approx(_player.top_speed, 7.92 * 1.08) and _game.guns.muzzles.size() == 5,
			"the Spirit keeps the upgrades (speed %.2f, %d guns)" % [_player.top_speed, _game.guns.muzzles.size()])
	# It has the most guns now: another step would do nothing, but it would for the others.
	await _t._open_hangar(0)
	_t._expect(not _game.choose_upgrade("guns") and _game.picks_left == 2, "the Spirit cannot waste a pick on guns it has")
	_game.choose_plane("nighthawk")
	_t._expect(_game.choose_upgrade("guns") and _game.picks_left == 1, "the Nighthawk can pick that step")
	await _t._reset_run()


# --- The screen -------------------------------------------------------------------


func check_controls() -> void:
	await _check_early_presses()
	await _check_keyboard()
	await _check_touch()
	await _check_mouse()
	await _t._reset_run()


## Presses before the menu opens, and a button held from the fight, pick nothing.
func _check_early_presses() -> void:
	# In a slow browser the smoke could be gone before the second press: fewer steps a
	# picture keep all of them inside it.
	var usual_steps := Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 4
	await _t._reset_run()
	await _t._fell_boss()
	_t._expect(_game.state == Game.State.HANGAR and not _hangar.visible, "the menu waits until the smoke is gone")
	await _t._tap_action("fire")
	await _tap("guns")
	_t._expect(_steps_taken() == 0, "a press before the menu opens picks nothing")
	Input.action_press("fire")
	await _t._ticks(int(Game.HANGAR_DELAY * 60.0) + 30)
	await _t._settle()
	_t._expect(_hangar.visible and _game.is_hangar_open() and _steps_taken() == 0, "a held fire button picks nothing")
	Input.action_release("fire")
	await _t._settle()

	# The closest call: fire goes down in the very tick that opens the menu.
	await _t._reset_run()
	await _t._fell_boss()
	while _game._over_time + 1.0 / 60.0 < Game.HANGAR_DELAY:
		await _t._ticks(1)
	_t._expect(not _hangar.visible, "the menu is still closed one tick before")
	Input.action_press("fire")
	await _t._settle()
	_t._expect(_hangar.visible and _steps_taken() == 0, "fire pressed as the menu opens picks nothing (%d)" % _steps_taken())
	Input.action_release("fire")
	await _t._settle()
	Engine.max_physics_steps_per_frame = usual_steps


func _check_keyboard() -> void:
	await _t._open_hangar(1)
	_t._expect(_hangar.selected() == "engine", "the cursor starts on the first upgrade (%s)" % _hangar.selected())
	# The keys only move a cursor that shows; after a touch the first one brings it back.
	_hangar._show_cursor = true
	await _key("move_down")
	await _key("move_right")
	_t._expect(_hangar.selected() == "life", "the cursor moves down and right (%s)" % _hangar.selected())
	await _key("fire")
	_t._expect(_game.loadout.step("life") == 1 and _game.picks_left == 1, "fire takes the item under the cursor")
	await _key("move_left")
	await _key("move_down")
	await _key("restart")
	_t._expect(_game.loadout.step("twin") == 1 and _game.picks_left == 0, "Enter takes it as well")
	_t._expect(_hangar.selected() == Hangar.TAKE_OFF, "with no pick left the cursor waits on TAKE OFF")
	await _key("move_up")
	_t._expect(_hangar.selected() == "raptor", "one row up is the plane in the middle (%s)" % _hangar.selected())
	await _key("fire")
	_t._expect(_game.loadout.plane == "raptor", "the plane is taken with the keyboard")
	await _key("move_down")
	await _key("fire")
	_t._expect(_game.state == Game.State.PLAYING and _game.level == 2 and not _hangar.visible,
			"and TAKE OFF starts level 2")


func _check_touch() -> void:
	await _t._open_hangar(1)
	await _tap("spirit")
	_t._expect(_game.loadout.plane == "nighthawk", "a tap on a locked plane does nothing")
	await _tap("guns")
	await _tap(Hangar.TAKE_OFF)
	_t._expect(_game.loadout.step("guns") == 1 and _game.state == Game.State.HANGAR,
			"a tap takes an upgrade, and TAKE OFF waits for the second one")
	await _tap("guns")
	_t._expect(not _t._fire_button.is_held() and not _t._joystick.is_active(), "taps on the menu neither fire nor steer")
	await _tap(Hangar.TAKE_OFF)
	await _t._ticks(2)
	_t._expect(_game.state == Game.State.PLAYING and _game.guns.muzzles.size() == 5, "a tap on TAKE OFF flies with both upgrades")
	_t._expect(_game.guns.shots_fired == 0 and not _player.is_rolling(), "that tap fires and rolls nothing")


func _check_mouse() -> void:
	await _t._open_hangar(1)
	for id: String in ["rapid", "rapid", Hangar.TAKE_OFF]:
		for pressed in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = _t._to_window(_hangar.areas[id].get_center())
			click.pressed = pressed
			Input.parse_input_event(click)
		await _t._settle()
	_t._expect(_game.state == Game.State.PLAYING and _game.loadout.step("rapid") == 2, "the mouse does the whole hangar")
	_t._expect(_player.position.distance_to(Game.PLAYER_START) < 0.01 and _t._bank_pivot.scale.is_equal_approx(Vector3.ONE),
			"the jet is back home at its own size")


func _steps_taken() -> int:
	var total := 0
	for id in Upgrades.ids():
		total += _game.loadout.step(id)
	return total


func _tap(id: String) -> void:
	var at: Vector2 = _hangar.areas[id].get_center()
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)
	await _t._settle()


## One key press, long enough for the menu to see it.
func _key(action: String) -> void:
	Input.action_press(action)
	await _t._settle()
	Input.action_release(action)
	await _t._settle()
