class_name CheckMission
extends RefCounted
## Self-test checks for the mission: the waves as data, and flown up to the boss.
## Scouts come only from scripts/mission.gd: they stay within the pool, enter only where
## the jet can reach, and creating them allocates no nodes.
## self_test.gd is the runner; see check_sides.gd.

## Seconds of twin shot the wave 3 crystal must leave for the first 3 s eye opening.
const MIN_TWIN_AT_FIRST_OPENING := 2.0

var _t: Node
var _player: Player
var _game: Game
var _hud: Hud


func _init(runner: Node) -> void:
	_t = runner
	_player = runner._player
	_game = runner._game
	_hud = runner._hud


func check_data(level: int) -> void:
	var waves := Levels.waves(level)
	_t._expect(waves.size() == 3, "level %d has three waves" % level)
	# The top and bottom edges, the scout radius and the pulse exit each have one
	# owner now (Playfield, Scout, Boss), so there is nothing left to keep equal.
	var point := Vector2.ZERO
	if not Mission.layout(waves[0][0]).is_empty():
		point = Mission.layout(waves[0][0])[0]["at"]
	_t._expect(point.y == Playfield.TOP_Y, "scouts appear exactly at the top edge of the field")
	if level == 1:
		var kinds: Array = []
		for wave: Array in waves:
			kinds.append(wave.map(func(formation: Dictionary) -> String: return formation["kind"]))
		_t._expect(kinds[0] == ["v", "v", "v"], "wave 1 is Vs of scouts")
		_t._expect(kinds[1] == ["row", "row", "diver", "diver"], "wave 2 is sweeping rows, then two Divers")
		_t._expect(kinds[2] == ["v", "row", "diver", "diver", "v", "row", "v"],
				"wave 3 alternates Vs and rows, with two Divers in the first quiet")

	var lifetime := (Playfield.TOP_Y - Playfield.BOTTOM_Y + 2.2) / (Scout.SPEED * Levels.pace(level))
	for number in waves.size():
		var wave: Array = waves[number]
		var last_delay := -1.0
		var most := 0
		for i in wave.size():
			var formation: Dictionary = wave[i]
			_t._expect(float(formation["delay"]) > last_delay,
					"level %d wave %d formation %d comes after the one before" % [level, number + 1, i + 1])
			last_delay = float(formation["delay"])
			var scouts := Mission.layout(formation)
			if formation["kind"] == "v":
				_t._expect(scouts.size() == Mission.V_OFFSETS.size(), "a V is %d scouts" % scouts.size())
				var lowest := true
				for scout in scouts:
					lowest = lowest and scouts[0]["at"].y <= scout["at"].y
				_t._expect(lowest, "the point of a V leads")
			elif formation["kind"] == "row":
				_t._expect(scouts.size() == Mission.ROW_SLOTS - 1, "a row is every slot but one")
				_check_row_geometry(formation, scouts, Levels.pace(level))
			else:
				_t._expect(scouts.is_empty(), "a Diver formation brings no scouts")
			var carriers := 0
			for scout in scouts:
				if scout["carrier"]:
					carriers += 1
					_t._expect(scout == scouts[0] and formation["kind"] == "v",
							"a carrier is the point scout of a V")
			_t._expect(carriers <= 1, "a formation has at most one carrier")
			# How many scouts can be alive at once: this formation plus any that
			# is still crossing the sky when it appears.
			var alive := scouts.size()
			for j in i:
				if float(formation["delay"]) - float(wave[j]["delay"]) < lifetime:
					alive += Mission.layout(wave[j]).size()
			most = maxi(most, alive)
		_t._expect(most <= Enemies.SCOUT_POOL_SIZE,
				"level %d wave %d never needs more than the pool (%d of %d)" % [level, number + 1, most, Enemies.SCOUT_POOL_SIZE])
	for number in [0, 2]:
		var carriers: int = waves[number].filter(
				func(formation: Dictionary) -> bool: return formation.get("carrier", false)).size()
		_t._expect(carriers == 1, "level %d wave %d has one crystal carrier (%d)" % [level, number + 1, carriers])
	_t._expect(Mission.row_gap_clear_width() >= 4.0 * _t._player_radius_for_tests(),
			"a row's gap is much wider than the jet (%.2f)" % Mission.row_gap_clear_width())


## Flies a real second wave with the jet parked in the gap of the first row, then
## once beside the gap, to show the opening is passable and the check can fail.
func check_row_gap_passable() -> void:
	var formation: Dictionary = Levels.waves(1)[1][0]
	for offset in [0.0, Mission.ROW_SPACING]:
		await _t._reset_run()
		_game.skip_to_wave(2)
		_game.set_spawning(true)
		var most := 0
		for tick in 190:
			_player.position.x = Mission.row_gap_x(formation, (tick + 1) / 60.0) + offset
			await _t._ticks(1)
			most = maxi(most, _game.enemies.alive().size())
		if offset == 0.0:
			_t._expect(_game.lives == Game.START_LIVES and _game.kills == 0,
					"flying the gap of a row touches no scout (lives %d)" % _game.lives)
			_t._expect(most == Mission.ROW_SLOTS - 1, "the whole row flew by (%d scouts)" % most)
		else:
			_t._expect(_game.lives < Game.START_LIVES, "parked on a scout column the row does hit")
	await _t._reset_run()


## Plays a whole mission up to the boss, shooting the lowest scout, and checks
## the order, the breathers and that nothing piles up.
func check_flow() -> void:
	await _t._reset_run()
	_game.lives = 1000
	var nodes := _game.get_child_count()
	var boss_nodes := _game.boss.get_child_count()
	var connections: int = _t._connection_count()
	var stages: Array[String] = []
	var stage_times: Array[float] = []
	var called := [0]
	var on_stage := func(text: String) -> void:
		stages.append(text)
		stage_times.append(_game.run_time)
	var on_boss := func() -> void: called[0] += 1
	_game.stage_changed.connect(on_stage)
	_game.mission.boss_called.connect(on_boss)

	_game.set_spawning(true)
	Input.action_press("fire")
	var most := 0
	var breather_clear := true
	var banner_seen := false
	var ticks := 0
	while _game.mission.phase != Mission.Phase.BOSS and ticks < 6000:
		await _t._ticks(1)
		ticks += 1
		var drones := _game.enemies.alive()
		most = maxi(most, drones.size())
		if _game.mission.phase == Mission.Phase.BREATHER and not drones.is_empty():
			breather_clear = false
		if _hud.banner_text() == "WAVE 2":
			banner_seen = true
		var target: Node3D = null
		for drone in drones:
			if drone.position.y > -4.0 and (target == null or drone.position.y < target.position.y):
				target = drone
		if target != null:
			_player.position.x = clampf(target.position.x, CheckFlight.LOW.x, CheckFlight.HIGH.x)
	Input.action_release("fire")
	_game.stage_changed.disconnect(on_stage)
	_game.mission.boss_called.disconnect(on_boss)

	_t._expect(stages == ["WAVE 1", "WAVE 1 CLEAR", "WAVE 2", "WAVE 2 CLEAR", "WAVE 3",
			"WAVE 3 CLEAR", "BOSS"], "the stages come in order: %s" % [stages])
	_t._expect(called[0] == 1, "the boss is called exactly once (%d)" % called[0])
	_t._expect(_game.boss.is_active() and _hud.stage_text() == "BOSS", "the boss is on its way after wave 3")
	_t._expect(breather_clear, "nothing flies during a breather")
	_t._expect(banner_seen, "the HUD announces the wave")
	_t._expect(most >= Mission.ROW_SLOTS - 1 and most <= _game.enemies.scout_pool_size(),
			"scouts stay within the pool (most at once %d of %d)" % [most, _game.enemies.scout_pool_size()])
	_t._expect(_game.ships_skipped == 0, "no ship was refused for lack of room")
	_t._expect(_game.kills >= 20, "the bot could shoot scouts down (%d)" % _game.kills)
	_t._expect(_game.get_child_count() == nodes and _game.boss.get_child_count() == boss_nodes,
			"a whole mission creates no new nodes")
	_t._expect(_t._connection_count() == connections, "a whole mission adds no signal connections")
	if stages.size() == 7:
		_t._expect(absf(stage_times[2] - stage_times[1] - Mission.BREATHER_TIME) < 0.05,
				"the breather between waves lasts %.1f s" % Mission.BREATHER_TIME)
		_t._expect(absf(stage_times[6] - stage_times[5] - Mission.BOSS_BREATHER_TIME) < 0.05,
				"the breather before the boss lasts %.1f s" % Mission.BOSS_BREATHER_TIME)
		print("MISSION times (s into the run): %s" % [stage_times])
	await _t._reset_run()


## The wave 3 crystal exists to help against the boss, so its twin shots must still
## be running when the eye first opens. A bot plays the whole mission with the jet
## kept at its normal height, picks up every crystal and shoots every scout.
func check_crystal_reaches_boss() -> void:
	await _t._reset_run()
	_game.lives = 1000
	_game.set_spawning(true)
	Input.action_press("fire")
	var ticks := 0
	while _game.boss.phase != Boss.Phase.EXPOSED and ticks < 6000:
		await _t._ticks(1)
		ticks += 1
		var target_x := NAN
		var lowest := 99.0
		for drone in _game.enemies.alive():
			if drone.position.y > -4.0 and drone.position.y < lowest:
				lowest = drone.position.y
				target_x = drone.position.x
		for crystal in _game.crystals.active():
			target_x = crystal.position.x
		if not is_nan(target_x):
			_player.position.x = clampf(target_x, CheckFlight.LOW.x, CheckFlight.HIGH.x)
	Input.action_release("fire")
	var left := _game.guns.twin_time_left()
	_t._expect(_game.boss.phase == Boss.Phase.EXPOSED, "the bot reaches the first open eye")
	_t._expect(left >= MIN_TWIN_AT_FIRST_OPENING,
			"twin shots still have %.2f s (at least %.1f s) when the eye first opens" % [left, MIN_TWIN_AT_FIRST_OPENING])
	print("TWIN left when the eye first opens: %.2f s of %.1f s" % [left, Guns.TWIN_TIME])
	await _t._reset_run()


## A restart in the middle of a breather leaves no timer behind.
func check_restart_during_breather() -> void:
	await _t._reset_run()
	_game.lives = 1000
	_game.skip_to_wave(1)
	_game.set_spawning(true)
	var ticks := 0
	while _game.mission.phase != Mission.Phase.BREATHER and ticks < 3000:
		await _t._ticks(1)
		ticks += 1
	_t._expect(_game.mission.phase == Mission.Phase.BREATHER, "wave 1 ends in a breather by itself")
	await _t._ticks(30)
	_game.restart()
	_t._expect(_game.mission.phase == Mission.Phase.OPENING and _game.mission.wave == 0,
			"restarting in a breather goes back to the opening")
	await _t._ticks(int((Mission.OPENING_DELAY - 0.3) * 60.0))
	_t._expect(_game.mission.wave == 0 and _game.enemies.alive().is_empty(),
			"no wave comes early after a restart in a breather")
	await _t._ticks(30)
	_t._expect(_game.mission.wave == 1, "wave 1 comes after the opening delay")
	await _t._reset_run()


func _check_row_geometry(formation: Dictionary, scouts: Array[Dictionary], pace: float) -> void:
	var reachable := CheckFlight.HIGH.x
	for y in [-8.0, -6.0, -4.0, 0.0, 4.0]:
		var seconds: float = (Playfield.TOP_Y - y) / (Scout.SPEED * pace)
		var gap_x := Mission.row_gap_x(formation, seconds)
		_t._expect(absf(gap_x) <= reachable, "a row's gap is reachable at y %.0f (x %.2f)" % [y, gap_x])
		var left := 1000.0
		var right := -1000.0
		for scout in scouts:
			var x: float = scout["at"].x + Scout.sway_offset(scout["sway"], seconds)
			left = minf(left, x)
			right = maxf(right, x)
		# The end scouts' edges reach past what the jet can reach, so there is no
		# lane beside the row (CheckSides also flies a jet against each edge).
		_t._expect(left - Scout.RADIUS < -reachable and right + Scout.RADIUS > reachable,
				"a row covers the whole reachable width at y %.0f" % y)
