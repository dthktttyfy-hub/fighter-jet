class_name CheckLoaners
extends RefCounted
## Self-test checks for the two Storm Run loaners, Dart and Bastion (#81): what their
## cards promise is what they fly, the speed and the roll, where the bolts go, that no
## loaner out-damages the Nighthawk by holding, tapping or twin shots, the temporary
## weapons, retry and return, and that neither is a plane of the shop or a save.
## self_test.gd is the runner; see check_sides.gd.

const TICK := 1.0 / 60.0
const DIRECTORY := "user://selftest/loaners/"

var _t: Node
var _game: Game
var _player: Player


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player


func _expect(passed: bool, label: String) -> void:
	_t._expect(passed, label)


# The data: two jets that are not planes.

func check_data() -> void:
	var ids: Array[String] = ["dart", "bastion"]
	_expect(Loaners.IDS == ids, "two loaners: Dart, then Bastion")
	for id in Loaners.IDS:
		_expect(Loaners.has(id) and not Planes.TABLE.has(id) and not Planes.ids().has(id)
				and not Planes.FIRST_SAVE_PLANES.has(id), "%s is a loaner, not a plane of the shop" % id)
		_expect(Planes.stats(id) == Loaners.TABLE[id] and int(Loaners.TABLE[id]["price"]) == 0,
				"%s is flown from its own free row" % id)
		_expect(not _game.buy_plane(id) and not _game.choose_plane(id), "%s cannot be bought or equipped" % id)
	_expect(Planes.ids().size() == 5 and Hangar.page_count() == 2 and Planes.stats(Planes.NIGHTHAWK) == Planes.TABLE[Planes.NIGHTHAWK],
			"the shop still sells its five planes on two pages")
	_expect(not Loaners.has(Planes.NIGHTHAWK) and not Loaners.has("") and Loaners.pattern(Planes.KESTREL).is_empty()
			and Loaners.facts("nobody").is_empty(), "a plane or a stranger is no loaner")

	# A save that lists a loaner is not taken in: it holds no such plane.
	_clean()
	DirAccess.make_dir_recursive_absolute(DIRECTORY)
	var file := FileAccess.open(DIRECTORY + "career.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": Career.VERSION, "cr": 50, "owned": ["nighthawk", "dart"],
			"selected": "dart", "best_level": 1}))
	file.close()
	var loaded := Career.new(DIRECTORY + "career.json")
	_expect(not loaded.owns("dart") and not loaded.owned.has("bastion") and loaded.selected == Planes.NIGHTHAWK,
			"a career file that names a loaner does not own or equip it")
	_clean()

	# The tradeoffs of the card are the numbers of the jet.
	var nighthawk := _game.loadout.without_gear(Planes.NIGHTHAWK)
	var dart := _game.loadout.without_gear(Loaners.DART)
	var bastion := _game.loadout.without_gear(Loaners.BASTION)
	_expect(dart.speed() > nighthawk.speed() and nighthawk.speed() > bastion.speed(),
			"Dart is faster than the Nighthawk and Bastion is slower (%.2f, %.2f, %.2f)" % [dart.speed(), nighthawk.speed(), bastion.speed()])
	_expect(dart.roll_wait() < nighthawk.roll_wait() and is_equal_approx(bastion.roll_wait(), nighthawk.roll_wait()),
			"Dart rolls again sooner, Bastion as the Nighthawk does")
	_expect(dart.gun_count() == 2 and bastion.gun_count() == 3 and nighthawk.gun_count() == 2,
			"a paired stream and a three-shot fan")
	_expect(dart.shot_radius() == nighthawk.shot_radius() and bastion.shot_radius() == nighthawk.shot_radius()
			and dart.boss_damage() == 1 and bastion.boss_damage() == 1 and not dart.is_burst() and not bastion.is_burst(),
			"a bolt is the Nighthawk's bolt: same size, one damage, no burst")
	for id in Loaners.IDS:
		var loadout := _game.loadout.without_gear(id)
		var facts := Loaners.facts(id)
		_expect(facts.size() == 4 and facts[0] == "Speed %d%%" % roundi(loadout.speed() / Player.SPEED * 100.0)
				and facts[1] == "Roll ready every %.1f s" % loadout.roll_wait()
				and facts[2].begins_with("%d shots" % loadout.gun_count())
				and facts[3] == "A volley every %.2f s" % loadout.fire_interval(),
				"the card of %s says what the jet does (%s)" % [id, facts])
	_expect(Loaners.facts(Loaners.DART)[2].ends_with("straight up") and Loaners.facts(Loaners.BASTION)[2].ends_with("fanned 8 degrees"),
			"and what the bolts do")
	# Both hit circles are the Nighthawk's: neither is easier to hit.
	await _t._reset_run()
	var radius: float = _t._player_radius_for_tests()
	for id in Loaners.IDS:
		await _begin(id)
		_expect(_t._player_radius_for_tests() == radius, "%s is as hard to hit as the Nighthawk" % id)
	await _t._reset_run()


# Speed and roll, measured in flight.

func check_speed() -> void:
	await _t._reset_run()
	var nighthawk := await _travel()
	_expect(absf(nighthawk - Player.SPEED / 3.0) < Player.SPEED / 40.0,
			"the Nighthawk flies 9 units a second in the same test (%.2f in 20 ticks)" % nighthawk)
	for id in Loaners.IDS:
		await _begin(id)
		var row: float = Loaners.TABLE[id]["speed"]
		_expect(is_equal_approx(_player.top_speed, Player.SPEED * row), "%s is given %.2f of the Nighthawk's speed" % [id, row])
		var distance := await _travel()
		_expect(absf(distance - Player.SPEED * row / 3.0) < Player.SPEED * row / 40.0
				and absf(distance / nighthawk - row) < 0.04,
				"%s covers %.2f in 20 ticks, %.2f times the Nighthawk (%.2f)" % [id, distance, distance / nighthawk, row])
		# And it stays inside the playfield.
		Input.action_press("move_right")
		Input.action_press("move_up")
		await _t._ticks(240)
		var at: Vector2 = _t._player_position()
		_t._release_all()
		_expect(is_equal_approx(at.x, Playfield.PLAYER_BOUNDS.end.x) and is_equal_approx(at.y, Playfield.PLAYER_BOUNDS.end.y),
				"%s stops at the corner of the playfield (%s)" % [id, at])

	# The barrel roll is ready again after the plane's own wait.
	for id in [Planes.NIGHTHAWK, Loaners.DART, Loaners.BASTION]:
		if id == Planes.NIGHTHAWK:
			await _t._reset_run()
		else:
			await _begin(id)
		var wait: float = _game.loadout.roll_wait()
		_expect(_player.roll(0.0), "%s rolls at once" % id)
		var ticks := 0
		while not _player.roll(0.0) and ticks < 400:
			await _t._ticks(1)
			ticks += 1
		_expect(absf(ticks * TICK - wait) < 0.05, "%s rolls again after %.1f s (%.2f)" % [id, wait, ticks * TICK])
	await _t._reset_run()


# Where the bolts go.

func check_shots() -> void:
	var expected := {
		Loaners.DART: {"x": [-0.13, 0.13], "drift": [0.0, 0.0]},
		Loaners.BASTION: {"x": [-0.22, 0.0, 0.22],
				"drift": [-Guns.SHOT_SPEED * tan(deg_to_rad(8.0)), 0.0, Guns.SHOT_SPEED * tan(deg_to_rad(8.0))]},
	}
	var widths := {}
	for id in Loaners.IDS:
		await _begin(id)
		_player.place(Vector3(0.0, -6.0, 0.0))
		await _t._ticks(2)
		var first := await _first_volley()
		var want: Dictionary = expected[id]
		var xs: Array = want["x"]
		var drifts: Array = want["drift"]
		_expect(first.size() == xs.size(), "%s fires %d bolts in a volley (%d)" % [id, xs.size(), first.size()])
		if first.size() != xs.size():
			Input.action_release("fire")
			continue
		var started: Array[Vector2] = []
		var ends: Array[float] = []
		for i in first.size():
			var shot: Shot = first[i]
			started.append(shot.at())
			ends.append(shot.drift)
		started.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		ends.sort()
		for i in xs.size():
			_expect(absf(started[i].x - float(xs[i])) < 0.1 and absf(ends[i] - float(drifts[i])) < 0.01,
					"%s bolt %d leaves at x %.2f leaning %.2f (%.2f, %.2f)" % [id, i, float(xs[i]), float(drifts[i]), started[i].x, ends[i]])
		# Twenty-five ticks on, the bolts have flown 10 units: where are they?
		var before: Array[Shot] = []
		for shot: Shot in first:
			before.append(shot)
		var positions: Array[Vector2] = []
		for shot in before:
			positions.append(shot.at())
		await _t._ticks(25)
		var low := INF
		var high := -INF
		var straight := true
		for i in before.size():
			var shot := before[i]
			if not shot.visible:
				straight = false
				continue
			var moved := shot.at() - positions[i]
			low = minf(low, shot.position.x)
			high = maxf(high, shot.position.x)
			# The sideways path is the drift times the time, and a bolt climbs 24 a second.
			straight = straight and absf(moved.y - Guns.SHOT_SPEED * 25.0 * TICK) < 0.7 \
					and absf(moved.x - shot.drift * 25.0 * TICK) < 0.05
		widths[id] = high - low
		_expect(straight, "%s bolts fly where they lean: up 24 a second, aside at their drift" % id)
		Input.action_release("fire")

	_expect(widths[Loaners.DART] < 0.6, "Dart's stream is still narrow 10 units out (%.2f across)" % widths[Loaners.DART])
	_expect(widths[Loaners.BASTION] > 2.5 and widths[Loaners.BASTION] > 5.0 * widths[Loaners.DART],
			"Bastion's fan is wide 10 units out (%.2f across)" % widths[Loaners.BASTION])

	# The fan is bounded by its lean: it never covers more than the field twice over its reach.
	await _begin(Loaners.BASTION)
	_player.place(Vector3(0.0, Playfield.PLAYER_BOUNDS.position.y, 0.0))
	Input.action_press("fire")
	var reach := 0.0
	for tick in 120:
		await _t._ticks(1)
		for shot in _game.guns.active_shots():
			reach = maxf(reach, absf(shot.position.x))
	Input.action_release("fire")
	_expect(reach > 1.5 and reach < Playfield.HALF_VIEW_X, "Bastion's outer bolts fan out but stay in the view (%.2f)" % reach)
	await _t._reset_run()


# Damage, held and tapped, against the Nighthawk.

func check_damage() -> void:
	var held := _bolts(_volleys(Planes.NIGHTHAWK, 30.0, false, func(_tick: int) -> bool: return true))
	for id in Loaners.IDS:
		var volleys := _volleys(id, 30.0, false, func(_tick: int) -> bool: return true)
		var bolts := _bolts(volleys)
		_expect(absf(float(bolts) / held - 1.0) <= 0.06,
				"30 s of held fire: %s lands within 6%% of the Nighthawk's damage (%d and %d bolts)" % [id, bolts, held])
		var size: int = volleys[0][1]
		_expect(size == _game.loadout.without_gear(id).gun_count(), "%s fires %d bolts at a time (%d)" % [id, _game.loadout.without_gear(id).gun_count(), size])
		# Tapping at any rhythm never beats holding.
		for every: int in [2, 5, 7, 13, 30]:
			var tapped := _bolts(_volleys(id, 30.0, false, func(tick: int) -> bool: return tick % every == 0))
			_expect(tapped <= bolts, "%s: a tap every %d ticks fires no more than holding (%d, %d)" % [id, every, tapped, bolts])
		# Mashing the button from rest is not faster than holding it either.
		var mashed := _bolts(_volleys(id, 30.0, false, func(tick: int) -> bool: return tick % 2 == 0 or tick % 3 == 0))
		_expect(mashed <= bolts, "%s: mashing fires no more than holding (%d, %d)" % [id, mashed, bolts])
		# Twin shots add two bolts a volley, as they do to the Nighthawk.
		var twin := _bolts(_volleys(id, 30.0, true, func(_tick: int) -> bool: return true))
		var twin_nighthawk := _bolts(_volleys(Planes.NIGHTHAWK, 30.0, true, func(_tick: int) -> bool: return true))
		_expect(twin > bolts and float(twin) <= twin_nighthawk * 1.06,
				"%s with twin shots does not out-damage the Nighthawk with them (%d, %d)" % [id, twin, twin_nighthawk])

	# The shot pool has room to spare with twin shots from the bottom of the field.
	for id in Loaners.IDS:
		await _begin(id)
		_player.place(Vector3(0.0, Playfield.PLAYER_BOUNDS.position.y, 0.0))
		_game.guns.set_twin_time(30.0)
		var most := 0
		Input.action_press("fire")
		for tick in 300:
			await _t._ticks(1)
			most = maxi(most, _game.guns.active_shots().size())
		Input.action_release("fire")
		_expect(most > 0 and most < Guns.POOL_SIZE - 6, "%s: the shot pool has room to spare (most in the air %d)" % [id, most])
	await _t._reset_run()


# Temporary weapons: twin shots and the lance, with the loaner's own guns.

func check_weapons() -> void:
	for id in Loaners.IDS:
		await _begin(id)
		var guns := _game.guns
		var pattern := Loaners.pattern(id)
		var muzzles: Array = pattern["muzzles"]
		_player.place(Vector3(0.0, -6.0, 0.0))
		await _t._ticks(2)

		# A crystal: twin shots for 8 seconds, beside the loaner's guns.
		_game.crystals.drop(_t._player_position())
		await _t._ticks(3)
		_expect(guns.twin_active() and guns.twin_time_left() > Guns.TWIN_TIME - 0.2 and guns.twin_time_left() <= Guns.TWIN_TIME,
				"%s: a crystal gives twin shots for %.0f s (%.2f)" % [id, Guns.TWIN_TIME, guns.twin_time_left()])
		var volley := await _first_volley()
		var twin_shots := 0
		var own_shots := 0
		for shot: Shot in volley:
			if absf(absf(shot.position.x) - 0.85) < 0.1 and shot.drift == 0.0:
				twin_shots += 1
			else:
				own_shots += 1
		_expect(twin_shots == 2 and own_shots == muzzles.size(),
				"%s: the twin pair flies beside its %d bolts (%d and %d)" % [id, muzzles.size(), twin_shots, own_shots])
		Input.action_release("fire")
		await _t._ticks(120)
		_game.crystals.drop(_t._player_position())
		await _t._ticks(3)
		_expect(guns.twin_time_left() > Guns.TWIN_TIME - 0.2 and guns.twin_time_left() <= Guns.TWIN_TIME,
				"%s: a second crystal starts the time over, it does not stack (%.2f)" % [id, guns.twin_time_left()])
		await _t._ticks(int(Guns.TWIN_TIME * 60.0) + 10)
		_expect(not guns.twin_active(), "%s: twin shots run out" % id)

		# The lance: 6 seconds of long bolts that fly through ships, beside the guns.
		_game.crystals.drop_weapon(_t._player_position(), Crystals.LANCE)
		await _t._ticks(3)
		_expect(guns.lance_active() and guns.lance_time_left() > Guns.LANCE_TIME - 0.2,
				"%s: a lance crystal starts the lance (%.2f)" % [id, guns.lance_time_left()])
		Input.action_press("fire")
		await _t._ticks(20)
		var lances := guns.lances.filter(func(bolt: Shot) -> bool: return bolt.visible)
		_expect(not lances.is_empty() and not guns.active_shots().is_empty(),
				"%s: the lance fires beside the loaner's own bolts" % id)
		Input.action_release("fire")
		_game.crystals.drop_weapon(_t._player_position(), Crystals.LANCE)
		await _t._ticks(3)
		_expect(guns.lance_time_left() <= Guns.LANCE_TIME, "%s: a second lance does not stack (%.2f)" % [id, guns.lance_time_left()])
		await _t._ticks(int(Guns.LANCE_TIME * 60.0) + 10)
		_expect(not guns.lance_active(), "%s: the lance runs out" % id)
	await _t._reset_run()


# Retry and return.

func check_retry() -> void:
	for id in Loaners.IDS:
		await _begin(id)
		var pattern := Loaners.pattern(id)
		var drifts: Array[float] = []
		drifts.assign(pattern["drifts"])
		_game.guns.start_twin()
		_game.guns.start_lance()
		Input.action_press("fire")
		await _t._ticks(30)
		Input.action_release("fire")
		_expect(_game.guns.shots_fired > 0 and _game.guns.twin_active() and _game.guns.lance_active(), "%s: a run with weapons in use" % id)
		await _t._ticks(5)
		_expect(_game.retry_practice(), "%s: retry is offered" % id)
		await _t._ticks(3)
		_expect(_game.loadout.plane == id and _game.guns.pattern_drifts == drifts and _game.guns.muzzles == pattern["muzzles"]
				and not _game.guns.twin_active() and not _game.guns.lance_active() and _game.guns.shots_fired == 0
				and _game.guns.active_shots().is_empty() and _game.loadout.step(Catalog.SHIELD) == 0
				and is_equal_approx(_player.top_speed, Player.SPEED * float(Loaners.TABLE[id]["speed"])),
				"%s: after a retry the same jet is flown with no weapon and no bolt left" % id)
		# The same jet after a lost run too.
		var guard := 0
		while _game.state == Game.State.PLAYING and guard < 40:
			_game._protection = 0.0
			_game.enemies.launch_scout(_t._player_position() + Vector2(0.0, 0.5))
			await _t._ticks(4)
			guard += 1
		_expect(_game.state == Game.State.PRACTICE_OVER, "%s: three hits end the run" % id)
		await _t._ticks(int(StormScreen.PRESS_LOCK * 60.0) + 6)
		await _t._tap_action("restart")
		_expect(_game.state == Game.State.PLAYING and _game.storm and _game.loadout.plane == id and _game.lives == Game.START_LIVES
				and _game.guns.pattern_drifts == drifts, "%s: retry after a defeat flies the same loaner" % id)
		# And the other loaner is a choice of the menu, not of a retry.
		_game.exit_practice()
		await _t._ticks(3)
		_expect(not _game.storm and _game.guns.pattern_drifts.is_empty() and _game.loadout.plane == _game.career.selected
				and _game.guns.muzzles == Guns.MUZZLE_STEPS[0], "%s: the campaign guns are back after exit" % id)
	await _t._reset_run()


## Every plane of the shop, owned and equipped in turn: the Storm Run takes none of them.
func check_return() -> void:
	await _t._reset_run()
	_game.career.cr = 123
	for id in Planes.ids():
		if not _game.career.owned.has(id):
			_game.career.owned.append(id)
	var owned := _game.career.owned.duplicate()
	for id in Planes.ids():
		_game.career.selected = id
		_game.restart()
		await _t._ticks(10)
		var speed := _player.top_speed
		var rolls := _player.roll_wait
		var muzzles := _game.guns.muzzles
		_expect(_game.loadout.plane == id, "%s is the equipped plane" % id)
		await _open_menu()
		_game.start_storm(Loaners.IDS[Planes.ids().find(id) % 2])
		await _t._ticks(10)
		_expect(_game.loadout.plane != id and Loaners.has(_game.loadout.plane) and _game.career.selected == id
				and _game.career.owned == owned and _game.career.cr == 123,
				"%s: the Storm Run flies a loaner and leaves the career alone" % id)
		_game.exit_practice()
		await _t._ticks(10)
		_expect(_game.loadout.plane == id and _game.career.selected == id and _game.career.owned == owned and _game.career.cr == 123
				and is_equal_approx(_player.top_speed, speed) and is_equal_approx(_player.roll_wait, rolls)
				and _game.guns.muzzles == muzzles and _game.guns.pattern_drifts.is_empty(),
				"%s: back in the campaign it is flown as it was (speed %.2f, guns %d)" % [id, _player.top_speed, _game.guns.muzzles.size()])
	await _t._reset_run()


# The jets as they look.

func check_models() -> void:
	await _t._reset_run()
	var flight := CheckFlight.new(_t)
	var nodes: int = _t.get_tree().get_node_count()
	var meshes := {}
	for id in [Planes.NIGHTHAWK, Loaners.DART, Loaners.BASTION]:
		_player.show_plane(id)
		if id != Planes.NIGHTHAWK:
			flight.check_model(id)
			flight.check_exhaust_glow()
		meshes[flight.airframe().mesh] = true
	_expect(meshes.size() == 3, "each loaner has a model of its own")
	for id in Planes.ids():
		_player.show_plane(id)
		_expect(not meshes.has(flight.airframe().mesh) or id == Planes.NIGHTHAWK, "%s does not look like a loaner" % id)
	_expect(_t.get_tree().get_node_count() == nodes, "showing the loaners adds no node")
	var dart := LoanerArt.WINGSPANS[Loaners.DART] as float
	var bastion := LoanerArt.WINGSPANS[Loaners.BASTION] as float
	_expect(dart < 1.55 and bastion > 1.9, "Dart is narrow and Bastion wide beside every plane (%.1f, %.1f)" % [dart, bastion])
	# The cards draw the same outlines that the jets are built from.
	for id in Loaners.IDS:
		var outlines := LoanerArt.outlines(id)
		_expect(not outlines.is_empty(), "%s has an outline for its card" % id)
	_player.show_plane(_game.loadout.plane)
	await _t._reset_run()


# Helpers.

## A fresh run, the menu, and the Storm Run with `loaner`, spawning off.
func _begin(loaner: String) -> void:
	await _t._reset_run()
	await _open_menu()
	_game.start_storm(loaner)
	await _t._ticks(3)


func _open_menu() -> void:
	await _t._ticks(3)
	_game.open_storm_menu()
	await _t._ticks(int(StormScreen.PRESS_LOCK * 60.0) + 6)


## How far the jet flies left in 20 ticks at full stick, from the middle.
func _travel() -> float:
	await _t._reset_player()
	var start: Vector2 = _t._player_position()
	Input.action_press("move_left")
	await _t._ticks(20)
	Input.action_release("move_left")
	var at: Vector2 = _t._player_position()
	await _t._ticks(5)
	return start.x - at.x


## Holds fire until the first volley leaves, and returns its bolts.
func _first_volley() -> Array:
	Input.action_press("fire")
	var fired := _game.guns.shots_fired
	for tick in 60:
		await _t._ticks(1)
		if _game.guns.shots_fired > fired:
			break
	var volley: Array = []
	for shot in _game.guns.active_shots():
		volley.append(shot)
	return volley


## The volleys of plane `id` over `seconds`, as [tick, bolts], with fire held where
## `held` says so.
func _volleys(id: String, seconds: float, twin: bool, held: Callable) -> Array:
	var holder := Node3D.new()
	_t.add_child(holder)
	var guns := Guns.new()
	guns.build(holder)
	var loadout := _game.loadout.without_gear(id)
	guns.configure(loadout.fire_interval(), loadout.gun_step(), loadout.twin_time(), loadout.is_burst(),
			loadout.active_module(), loadout.pattern())
	if twin:
		guns.set_twin_time(seconds + 1.0)
	var found := []
	var fired := 0
	for tick in int(seconds * 60.0):
		guns.update(TICK, Vector2.ZERO, held.call(tick))
		if guns.shots_fired > fired:
			found.append([tick, guns.shots_fired - fired])
			fired = guns.shots_fired
		guns.clear()
	holder.free()
	return found


func _bolts(volleys: Array) -> int:
	return volleys.reduce(func(total: int, volley: Array) -> int: return total + volley[1], 0)


func _clean() -> void:
	var directory := DirAccess.open(DIRECTORY)
	if directory == null:
		return
	for name in directory.get_files():
		DirAccess.remove_absolute(DIRECTORY + name)
