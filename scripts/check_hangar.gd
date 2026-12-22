class_name CheckHangar
extends RefCounted
## Self-test checks for the shop: the documented prices, what gear and planes really
## do, what is refused, the hangar with every control, the save file and combat with
## missiles and shield. self_test.gd is the runner; it builds this group and reaches
## its helpers through `_t` (see check_sides.gd).
##
## The numbers are the documented ones (docs/LEVELS.md), written out on purpose.

const PRICES := {"engine": 400, "handling": 400, "cannon": 600, "rapid": 500, "rack": 750,
		"homing": 650, "shield": 450, "magnet": 300, "repair": 600}
## Price and the level that puts each plane on sale.
const PLANE_PRICES := {"nighthawk": [0, 0], "raptor": [1200, 1], "spirit": [3000, 2], "sr71": [7500, 3],
		"kestrel": [5000, 4]}
## What a jet does: speed, seconds between volleys, shots a volley, twin seconds and
## seconds from roll to roll.
const PLAIN := [9.0, 0.125, 2, 8.0, 3.0]
const PLANES := {
	"nighthawk": PLAIN,
	"raptor": [10.35, 0.14, 2, 8.0, 2.5],
	"spirit": [7.92, 0.125, 3, 11.0, 3.0],
	"sr71": [11.7, 0.1625, 2, 8.0, 1.8],
	# Bursts, so these are averages: 133 bolts in the 40 volleys after the first, which
	# take 13 bursts of 0.65 s and one gap of 0.10 s.
	"kestrel": [9.72, 0.2138, 3.325, 8.0, 3.0],
}
## The jet after every level of one piece of gear.
const UPGRADED := {
	"engine": [[9.9, 0.125, 2, 8.0, 3.0], [10.8, 0.125, 2, 8.0, 3.0]],
	"rapid": [[9.0, 0.11, 2, 8.0, 3.0], [9.0, 0.0968, 2, 8.0, 3.0]],
	"handling": [[9.45, 0.125, 2, 8.0, 2.2]],
}
const SAVE_PATH := "user://selftest/career.json"

var _t: Node
var _game: Game
var _player: Player
var _hangar: Hangar
var _button: HangarButton
var _volleys := 0


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_hangar = runner._main.get_node("Hangar/Menu")
	_button = runner._main.get_node("Hangar/Visit")


func _count_volley(_twin: bool) -> void:
	_volleys += 1


func check_data() -> void:
	var prices := {}
	for id in Catalog.ids():
		prices[id] = Catalog.price(id)
	_t._expect(prices == PRICES, "gear has the documented prices (%s)" % prices)
	_t._expect(Catalog.CLEAN_BONUS == 150, "a level without a hit pays 150 CR more")
	_t._expect(Planes.ids() == PLANE_PRICES.keys(), "there are five planes (%s)" % [Planes.ids()])
	for id: String in PLANE_PRICES:
		_t._expect([Catalog.price(id), Planes.TABLE[id]["opens_after"]] == PLANE_PRICES[id],
				"the %s has the documented price and lock" % id)


func check_layout() -> void:
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	_t._expect(view.size == Vector2(720.0, 1280.0), "the hangar is checked at 720x1280 (got %s)" % view.size)
	var shared := [Hangar.TAB_GEAR, Hangar.TAB_PLANES, Hangar.ACTION, Hangar.TAKE_OFF, Hangar.NEXT, Hangar.RECEIPT, Hangar.OPTIONS]
	var pages: Array[Array] = [Catalog.ids()]
	for first in range(0, Planes.ids().size(), Hangar.PAGE_SIZE):
		var planes: Array = Planes.ids().slice(first, first + Hangar.PAGE_SIZE)
		if Hangar.page_count() > 1:
			planes.append_array([Hangar.PAGE_BACK, Hangar.PAGE_ON])
			for id: String in planes:
				_t._expect(not _hangar.areas[id].intersects(Hangar.COMPARE_AREA), "%s is clear of the comparison" % id)
		pages.append(planes)
	for page: Array in pages:
		var ids: Array = shared + page
		for i in ids.size():
			var area: Rect2 = _hangar.areas[ids[i]]
			_t._expect(view.encloses(area) and area.size.x >= 88.0 and area.size.y >= 88.0,
					"%s is on the screen and at least 88 high (%s)" % [ids[i], area])
			_t._expect(not area.intersects(MuteButton.AREA), "%s is clear of the sound button" % ids[i])
			for j in range(i + 1, ids.size()):
				_t._expect(not area.intersects(_hangar.areas[ids[j]]), "%s and %s do not overlap" % [ids[i], ids[j]])
	for button: Rect2 in [HangarButton.OPENING_AREA, HangarButton.END_AREA]:
		_t._expect(view.encloses(button) and not button.intersects(MuteButton.AREA),
				"the hangar button is on the screen, clear of the sound button")
	for id in Catalog.ids():
		var most := " 0/2" if id in ["engine", "rapid"] else ""
		_expect_fits(Catalog.GEAR[id]["title"] + most, 24, Hangar.TILE.x - 100.0)
		_expect_fits(Catalog.GEAR[id]["effect"], 20, Hangar.TILE.x - 24.0)
	for id in Planes.ids():
		_expect_fits(Planes.TABLE[id]["title"], 30, Hangar.PLANE_SIZE.x - 8.0)
		_expect_fits(Planes.TABLE[id]["feel"], 22, Hangar.PLANE_SIZE.x - 8.0)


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
	_t._expect(seen[2] == float(wanted[2]), "%s: %.3f shots a volley (%.3f)" % [what, wanted[2], seen[2]])
	_t._expect(absf(seen[3] - wanted[3]) < 0.06, "%s: twin shots last %.1f s (%.2f)" % [what, wanted[3], seen[3]])
	_t._expect(absf(seen[4] - wanted[4]) < 0.04, "%s: the roll is ready after %.1f s (%.2f)" % [what, wanted[4], seen[4]])


func check_gear_and_planes() -> void:
	for id: String in UPGRADED:
		await _t._reset_run()
		for step in UPGRADED[id].size():
			_game.loadout.upgrade(id)
			await _expect_jet("%s level %d" % [id, step + 1], UPGRADED[id][step])

	var radius: float = _t._player_radius_for_tests()
	var flight := CheckFlight.new(_t)
	var nodes: int = _t.get_tree().get_node_count()
	var meshes := {}
	for id: String in PLANES:
		await _t._reset_run()
		_game.loadout.plane = id
		await _expect_jet("the %s" % id, PLANES[id])
		flight.check_model(id)
		flight.check_exhaust_glow()
		meshes[flight.airframe().mesh] = true
		_t._expect(_t._player_radius_for_tests() == radius, "the %s has the same hit circle" % id)
	_t._expect(meshes.size() == 5, "every plane has its own model")
	_t._expect(_t.get_tree().get_node_count() == nodes, "changing planes adds no node")


# --- Buying and owning ------------------------------------------------------------


func check_buying() -> void:
	await _t._reset_run()
	_game.career.cr = 100000
	_t._expect(not _game.buy_gear("engine") and not _game.buy_plane("raptor") and _game.career.cr == 100000,
			"nothing is sold in flight")

	await _t._open_hangar(1)
	var earned := _game.score
	_t._expect(_game.career.cr == earned and _game.career.best_level == 1,
			"clearing a level banks what was earned, once (%d, earned %d)" % [_game.career.cr, earned])
	_game.career.cr = 10
	_t._expect(_game.why_not("engine") == "short" and not _game.buy_gear("engine") and _game.career.cr == 10,
			"too little CR buys nothing and costs nothing")
	_game.career.cr = 100000
	_t._expect(_game.why_not("homing") == "needs" and not _game.buy_gear("homing"), "homing needs the missile rack")
	_t._expect(_game.why_not("spirit") == "locked" and not _game.buy_plane("spirit")
			and not _game.buy_plane("sr71"), "planes stay locked until their level is cleared")
	_t._expect(not _game.choose_plane("raptor"), "a plane that is not owned cannot be equipped")
	_t._expect(not _game.buy_plane("engine") and not _game.buy_gear("raptor") and not _game.buy_gear("nothing"),
			"an unknown or wrong id buys nothing")
	_t._expect(_game.career.cr == 100000, "refused purchases cost nothing")

	_t._expect(_game.buy_gear("rack") and _game.buy_gear("homing") and _game.career.cr == 100000 - 1400,
			"the rack and then homing are bought at their price")
	_t._expect(not _game.buy_gear("rack") and _game.career.cr == 100000 - 1400, "a fitted item is not sold twice")
	var lives := _game.lives
	_t._expect(_game.buy_gear("repair") and _game.buy_gear("repair") and _game.lives == lives + 2
			and not _game.buy_gear("repair") and _game.lives == Catalog.MAX_LIVES,
			"repair adds a life up to %d (%d)" % [Catalog.MAX_LIVES, _game.lives])

	var cr := _game.career.cr
	_t._expect(_game.buy_plane("raptor") and _game.loadout.plane == "nighthawk" and _game.career.cr == cr - 1200,
			"buying a plane does not equip it")
	_t._expect(not _game.buy_plane("raptor") and _game.career.cr == cr - 1200, "an owned plane is not sold again")
	_game.buy_gear("engine")
	_t._expect(_game.choose_plane("raptor") and _game.choose_plane("nighthawk") and _game.choose_plane("raptor"),
			"owned planes are switched freely")
	_game.take_off()
	_t._expect(is_equal_approx(_player.top_speed, 9.0 * 1.15 * 1.1) and _game.career.cr == cr - 1200 - 400,
			"switching keeps the gear and stacks nothing (speed %.2f)" % _player.top_speed)
	_game.restart()
	_t._expect(_game.loadout.plane == "raptor" and _game.loadout.step("rack") == 0 and _game.lives == Game.START_LIVES,
			"a new run keeps the plane and drops the gear")

	# Losing: what the run earned is paid in once.
	await _t._reset_run()
	_game.lives = 1
	_game._kill_ship(_game.enemies.launch_scout(Vector2(3.0, 3.0)))
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(5)
	_t._expect(_game.state == Game.State.GAME_OVER and _game.career.cr == _game.score and _game.score > 0,
			"a lost run is banked (%d, earned %d)" % [_game.career.cr, _game.score])
	await _t._ticks(60)
	_t._expect(_game.career.cr == _game.score, "and not twice")
	await _t._reset_run()


# --- The save file ----------------------------------------------------------------


func check_save() -> void:
	_remove_save()
	var career := Career.new(SAVE_PATH)
	_t._expect(career.cr == 0 and career.owned == ["nighthawk"] and career.notice == "",
			"with no file a career starts empty")
	career.cr = 1234
	career.owned.append("sr71")
	career.selected = "sr71"
	career.best_level = 4
	_t._expect(career.save(), "the career is saved")
	career.cr = 50
	career.save()
	var back := Career.new(SAVE_PATH)
	_t._expect(back.cr == 50 and back.selected == "sr71" and back.owns("sr71") and back.best_level == 4,
			"and comes back after a restart")

	var good := {"version": 1, "cr": 5, "owned": ["nighthawk"], "selected": "nighthawk", "best_level": 0}
	var bad := ["not json", "[1]", "{}"]
	for change: Array in [["cr", -1], ["cr", 1.5], ["cr", "9"], ["best_level", 9], ["owned", ["ufo"]],
			["owned", "nighthawk"], ["selected", "raptor"], ["version", 0]]:
		var data := good.duplicate()
		data[change[0]] = change[1]
		bad.append(JSON.stringify(data))
	for text: String in bad:
		_write(text)
		var damaged := Career.new(SAVE_PATH)
		_t._expect(damaged.cr == 0 and damaged.owned == ["nighthawk"] and damaged.notice != ""
				and FileAccess.file_exists(SAVE_PATH + ".bad"), "a damaged save is set aside: %s" % text)

	var newer := good.duplicate()
	newer["version"] = 2
	_write(JSON.stringify(newer))
	var old_game := Career.new(SAVE_PATH)
	old_game.cr = 9
	_t._expect(not old_game.save() and old_game.notice != ""
			and FileAccess.get_file_as_string(SAVE_PATH) == JSON.stringify(newer),
			"a save from a newer version is left alone")

	# A place that cannot be written: the session goes on with a notice.
	_write("a file")
	var blocked := Career.new()
	blocked._path = SAVE_PATH + "/inside.json"
	blocked.cr = 7
	_t._expect(not blocked.save() and blocked.notice != "" and blocked.cr == 7,
			"when it cannot be written the session keeps the numbers and says so")
	_remove_save()


func _write(text: String) -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir())
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _remove_save() -> void:
	for ending: String in ["", ".tmp", ".bad"]:
		if FileAccess.file_exists(SAVE_PATH + ending):
			DirAccess.remove_absolute(SAVE_PATH + ending)


# --- Missiles, shield, magnet and cannon ------------------------------------------


func check_combat() -> void:
	await _t._reset_run()
	_player.position = Vector3(0.0, -6.0, 0.0)
	Input.action_press("fire")
	await _t._ticks(60)
	_t._expect(_game.missiles.launched == 0, "no rack, no missiles")
	_game.loadout.upgrade("rack")
	var most := 0
	for tick in 600:
		await _t._ticks(1)
		most = maxi(most, _game.missiles.pool.filter(func(m: Node3D) -> bool: return m.visible).size())
	Input.action_release("fire")
	_t._expect(_game.missiles.launched >= 5 and _game.missiles.launched <= 9 and most <= Missiles.POOL_SIZE,
			"held fire launches on the cooldown, from a small pool (%d launched, %d at once)" % [
					_game.missiles.launched, most])

	# A straight missile misses a ship to the side; a homing one gets it.
	for homing in [false, true]:
		await _t._reset_run()
		_game.loadout.upgrade("rack")
		if homing:
			_game.loadout.upgrade("homing")
		_player.position = Vector3(0.0, -6.0, 0.0)
		var ship := _game.enemies.launch_scout(Vector2(3.5, 5.0))
		var kills := _game.kills
		_game.missiles.update(Missiles.ARM_TIME, _t._player_position(), true, true)
		await _t._ticks(100)
		_t._expect((_game.kills == kills + 1) == homing,
				"a %s missile %s a ship to the side" % ["homing" if homing else "straight", "finds" if homing else "misses"])
		ship.remove()

	# The target goes while the missile is on its way.
	await _t._reset_run()
	_game.loadout.upgrade("rack")
	_game.loadout.upgrade("homing")
	_player.position = Vector3(0.0, -6.0, 0.0)
	var first := _game.enemies.launch_scout(Vector2(1.0, 6.0))
	_game.missiles.update(Missiles.ARM_TIME, _t._player_position(), true, true)
	await _t._ticks(10)
	first.remove()
	await _t._ticks(200)
	_t._expect(_game.missiles.pool.all(func(m: Node3D) -> bool: return not m.visible),
			"a missile that lost its target flies out and goes back to the pool")

	# The shield takes one hit: no life, no chain lost, then it is gone.
	await _t._reset_run()
	_game.loadout.upgrade("shield")
	_game._kill_ship(_game.enemies.launch_scout(Vector2(3.0, 3.0)))
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(3)
	_t._expect(_game.lives == 3 and _game.chain.chain == 1 and _game.loadout.step("shield") == 0
			and _game.is_protected(), "the shield blocks one hit and keeps the chain")
	_game._protection = 0.0
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(3)
	_t._expect(_game.lives == 2, "the next hit costs a life")

	await _t._reset_run()
	_player.position = Vector3(0.0, -6.0, 0.0)
	_game.crystals.drop(Vector2(2.5, -5.0))
	await _t._ticks(60)
	_t._expect(not _game.guns.twin_active(), "without the magnet a crystal to the side falls past")
	_game.loadout.upgrade("magnet")
	_game.crystals.drop(Vector2(2.5, -5.0))
	await _t._ticks(60)
	_t._expect(_game.guns.twin_active(), "the magnet pulls it in")

	await _t._start_boss(1000, 1)
	await _t._until_phase(Boss.Phase.EXPOSED)
	_game.loadout.upgrade("cannon")
	var boss := _game.boss
	var health := boss.health
	_game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false)
	await _t._ticks(2)
	_t._expect(boss.health == health - Catalog.CANNON_BOSS_DAMAGE, "a heavy cannon bolt hits the boss twice as hard")
	await _t._reset_run()


# --- The screen -------------------------------------------------------------------


func check_controls() -> void:
	await _check_early_presses()
	await _check_keyboard()
	await _check_touch()
	await _check_mouse()
	await _check_visit()
	await _t._reset_run()


## Presses before the menu opens, and a button held from the fight, buy nothing.
func _check_early_presses() -> void:
	# In a slow browser the smoke could be gone before the second press: fewer steps a
	# picture keep all of them inside it.
	var usual_steps := Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 4
	await _t._reset_run()
	_game.career.cr = 5000
	await _t._fell_boss()
	_t._expect(_game.state == Game.State.HANGAR and not _hangar.visible, "the menu waits until the smoke is gone")
	await _t._tap_action("fire")
	await _tap(Hangar.ACTION)
	Input.action_press("fire")
	await _t._ticks(int(Game.HANGAR_DELAY * 60.0) + 30)
	await _t._settle()
	_t._expect(_hangar.visible and _game.is_hangar_open() and _gear_held() == 0, "a held fire button buys nothing")
	Input.action_release("fire")
	await _t._settle()

	# The closest call: fire goes down in the very tick that opens the menu.
	await _t._reset_run()
	_game.career.cr = 5000
	await _t._fell_boss()
	while _game._over_time + 1.0 / 60.0 < Game.HANGAR_DELAY:
		await _t._ticks(1)
	Input.action_press("fire")
	await _t._settle()
	await _tap(Hangar.ACTION)
	_t._expect(_hangar.visible and _gear_held() == 0, "presses as the menu opens buy nothing")
	Input.action_release("fire")
	await _t._settle()

	# Taps still meant for the fight, after the short lock: FIRE lies on CONTINUE and the
	# stick on the buy button. They wait a little longer, then work.
	await _t._ticks(int(Hangar.PRESS_LOCK * 60.0) + 5)
	var fire_at: Vector2 = _t._fire_button.button_centre()
	_t._expect(_hangar.areas[Hangar.TAKE_OFF].has_point(fire_at)
			and _hangar.areas[Hangar.ACTION].has_point(_t._joystick.base_centre()),
			"the bottom buttons lie under FIRE and the stick (%s)" % fire_at)
	_touch(fire_at)
	await _t._settle()
	_touch(_t._joystick.base_centre())
	await _t._settle()
	_t._expect(_game.is_hangar_open() and _hangar.visible and _gear_held() == 0,
			"a tap on FIRE or the stick just after the menu opens neither skips it nor buys")
	await _t._ticks(int(Hangar.OPEN_LOCK * 60.0))
	_touch(fire_at)
	await _t._settle()  # a touch reaches the game in the next picture, not the next tick
	_t._expect(_game.state == Game.State.PLAYING and _game.level == 2, "a second later CONTINUE flies on")
	Engine.max_physics_steps_per_frame = usual_steps


func _check_keyboard() -> void:
	# One step a picture: in a slow browser one picture can outlast the short lock after
	# a sale, and then "right away" would not be right away.
	var usual_steps := Engine.max_physics_steps_per_frame
	await _t._open_hangar(1)
	Engine.max_physics_steps_per_frame = 1
	_game.career.cr = 5000
	_hangar._show_cursor = true
	_t._expect(_hangar.selected() == "engine", "the cursor starts on the first item (%s)" % _hangar.selected())
	await _key("fire")
	_t._expect(_hangar.selected() == Hangar.ACTION and _gear_held() == 0, "fire on a tile only moves to the button")
	await _key("fire")
	_t._expect(_game.loadout.step("engine") == 1 and _game.career.cr == 4600, "fire on the button buys")
	await _key("fire")
	_t._expect(_game.loadout.step("engine") == 1, "a second press right away buys nothing more")
	Engine.max_physics_steps_per_frame = usual_steps
	await _t._ticks(30)
	await _key("restart")
	_t._expect(_game.loadout.step("engine") == 2, "Enter buys as well")
	await _key("move_right")
	_t._expect(_hangar.selected() == Hangar.TAKE_OFF, "right of the button is CONTINUE (%s)" % _hangar.selected())
	await _t._ticks(30)  # the menu takes nothing just after a sale
	await _key("fire")
	_t._expect(_game.state == Game.State.PLAYING and _game.level == 2 and not _hangar.visible, "and it starts level 2")


func _check_touch() -> void:
	await _t._open_hangar(1)
	_game.career.cr = 5000
	await _tap("cannon")
	_t._expect(_gear_held() == 0 and _hangar.action_text() == "BUY  600 CR",
			"a tap on a tile only chooses (%s)" % _hangar.action_text())
	await _tap(Hangar.ACTION)
	_t._expect(_game.loadout.step("cannon") == 1 and _game.career.cr == 4400, "a tap on the button buys")
	await _t._ticks(30)
	await _tap(Hangar.TAB_PLANES)
	await _tap("raptor")
	await _tap(Hangar.ACTION)
	_t._expect(_game.career.owns("raptor") and _hangar.action_text() == "EQUIP", "a plane is bought first")
	await _t._ticks(30)
	await _tap(Hangar.ACTION)
	_t._expect(_game.loadout.plane == "raptor" and _game.career.selected == "raptor", "and then equipped")
	await _t._ticks(30)
	await _tap("sr71")
	_t._expect(_hangar.action_text() == "LOCKED: CLEAR LEVEL 3", "a locked plane says why (%s)" % _hangar.action_text())
	_t._expect(not _t._fire_button.is_held() and not _t._joystick.is_active(), "taps on the menu neither fire nor steer")
	await _tap(Hangar.TAKE_OFF)
	await _t._ticks(2)
	_t._expect(_game.state == Game.State.PLAYING and _game.level == 2, "a tap on CONTINUE flies on")
	_t._expect(_game.guns.shots_fired == 0 and not _player.is_rolling(), "that tap fires and rolls nothing")


func _check_mouse() -> void:
	await _t._open_hangar(1)
	_game.career.cr = 5000
	for id: String in ["magnet", Hangar.ACTION, Hangar.TAKE_OFF]:
		await _t._ticks(30)
		for pressed in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = _t._to_window(_hangar.areas[id].get_center())
			click.pressed = pressed
			Input.parse_input_event(click)
		await _t._settle()
	_t._expect(_game.state == Game.State.PLAYING and _game.loadout.step("magnet") == 1, "the mouse does the whole hangar")
	_t._expect(_player.position.distance_to(Game.PLAYER_START) < 0.01 and _t._bank_pivot.scale.is_equal_approx(Vector3.ONE),
			"the jet is back home at its own size")


## Before a run and after it: planes only, and flying starts a fresh run.
func _check_visit() -> void:
	await _t._reset_run()
	_game.career.cr = 9000
	_game.career.best_level = 3
	await _t._settle()
	_t._expect(_game.state == Game.State.PLAYING and _button.area() == HangarButton.OPENING_AREA,
			"a run starts at once, with a way into the hangar")
	_touch(HangarButton.OPENING_AREA.get_center())
	await _t._ticks(30)
	await _t._settle()
	_t._expect(_game.is_visiting() and _hangar.visible and _hangar.tab == Hangar.TAB_PLANES, "the button opens the planes")
	_t._expect(not _game.buy_gear("engine") and not _t._joystick.is_active() and not _t._fire_button.is_held(),
			"no gear is sold before a run, and the tap steers nothing")
	await _tap("sr71")
	await _tap(Hangar.ACTION)
	await _t._ticks(30)
	await _tap(Hangar.ACTION)
	await _t._ticks(30)
	await _tap(Hangar.TAKE_OFF)
	await _t._ticks(2)
	_t._expect(_game.state == Game.State.PLAYING and _game.level == 1 and _game.loadout.plane == "sr71"
			and _game.career.cr == 1500 and is_equal_approx(_player.top_speed, 11.7),
			"flying starts a run in the new plane (%s, %d CR)" % [_game.loadout.plane, _game.career.cr])
	await _t._ticks(int(Game.OPENING_VISIT * 60.0) + 5)
	_t._expect(not _game.can_visit_hangar() and not _game.visit_hangar(), "later in the run there is no visit")
	_game.lives = 1
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(3)
	_t._expect(_game.is_over() and not _game.can_visit_hangar(), "not the instant a run ends either")
	await _t._ticks(int(Game.RESTART_LOCKOUT * 60.0) + 5)
	_touch(HangarButton.END_AREA.get_center())
	await _t._settle()  # a touch reaches the game in the next picture, not the next tick
	_t._expect(_game.is_visiting(), "after the run the button opens it too")


func _gear_held() -> int:
	var total := 0
	for id in Catalog.ids():
		total += _game.loadout.step(id)
	return total


func _touch(at: Vector2) -> void:
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)


func _tap(id: String) -> void:
	_touch(_hangar.areas[id].get_center())
	await _t._settle()


## One key press, long enough for the menu to see it.
func _key(action: String) -> void:
	Input.action_press(action)
	await _t._settle()
	Input.action_release(action)
	await _t._settle()
