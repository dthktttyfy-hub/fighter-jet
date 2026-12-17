class_name CheckDiver
extends RefCounted
## Self-test checks for #37, the Vesper Diver: its phases, its lock, its dive, its
## place in the waves and what it leaves behind. self_test.gd is the runner; it
## builds this group and reaches its helpers through `_t` (see check_sides.gd).

## How far apart in seconds two phase changes may be from the documented time. One
## tick is 1/60 s, and the enter ends on the first tick past hover height.
const TIME_TOLERANCE := 0.04
## Seconds kept between the end of a dive and a row coming into the jet's area.
const ROW_MARGIN := 0.15

var _t: Node


func _init(runner: Node) -> void:
	_t = runner


# --- Data -------------------------------------------------------------------


## The Divers of level 1: where they are. Then, for every level: that they never
## overlap a row crossing and that the pool is enough. The overlap rule is fed a bad
## example too.
func check_data() -> void:
	var waves := Levels.waves(1)
	_t._expect(_divers(waves[0]).is_empty(), "wave 1 has no Diver, it stays the warm-up")
	var wave2 := _divers(waves[1])
	_t._expect(wave2.size() == 2 and float(wave2[0]["x"]) * float(wave2[1]["x"]) < 0.0,
			"wave 2 has two Divers, one from each side")
	var second_row_passes := 0.0
	for formation: Dictionary in waves[1]:
		if formation["kind"] == "row":
			second_row_passes = float(formation["delay"]) \
					+ (Playfield.TOP_Y - Game.PLAYER_START.y) / Scout.SPEED
	for diver in wave2:
		_t._expect(float(diver["delay"]) >= second_row_passes,
				"a wave 2 Diver comes after the second row passes the jet (%.2f >= %.2f)" % [
						float(diver["delay"]), second_row_passes])
	var wave3 := _divers(waves[2])
	_t._expect(wave3.size() >= 2, "wave 3 has at least two Divers")
	var last_carrier := 0.0
	for formation: Dictionary in waves[2]:
		if formation.get("carrier", false):
			last_carrier = float(formation["delay"])
	for diver in wave3:
		_t._expect(float(diver["delay"]) <= last_carrier,
				"no Diver comes after the last carrier V (%.1f <= %.1f)" % [float(diver["delay"]), last_carrier])

	var worst_gap := INF
	for level in range(1, Levels.count() + 1):
		var pace := Levels.pace(level)
		for number in Levels.waves(level).size():
			var wave: Array = Levels.waves(level)[number]
			for diver in _divers(wave):
				var gap := _gap_to_rows(wave, diver, pace)
				worst_gap = minf(worst_gap, gap)
				_t._expect(gap >= ROW_MARGIN,
						"level %d wave %d: the Diver at %.1f s never dives while a row crosses the jet's area (%.2f s to spare)" % [
								level, number + 1, float(diver["delay"]), gap])
			var alive := _most_alive(wave, pace)
			_t._expect(alive <= Enemies.DIVER_POOL_SIZE, "level %d wave %d never needs more Divers than the pool (%d of %d)" % [
					level, number + 1, alive, Enemies.DIVER_POOL_SIZE])
	print("DIVER least time between a dive and a row crossing: %.2f s" % worst_gap)

	# The rule can fail: a Diver that dives while the second row of wave 2 crosses.
	var bad := {"kind": "diver", "delay": 3.0, "x": 3.0}
	_t._expect(_gap_to_rows(waves[1], bad, 1.0) < ROW_MARGIN, "a dive during a row crossing is caught")
	var crowd: Array = []
	for i in Enemies.DIVER_POOL_SIZE + 1:
		crowd.append({"kind": "diver", "delay": 0.1 * i, "x": 0.0})
	_t._expect(_most_alive(crowd, 1.0) > Enemies.DIVER_POOL_SIZE, "a wave that needs more Divers than the pool is caught")
	# The model size and the drawn half width agree: half the diagonal, at any angle.
	_t._expect(0.5 * Vector2(Diver.MODEL_WIDTH, Diver.MODEL_LENGTH).length() <= Diver.DRAWN_HALF_WIDTH,
			"the drawn half width covers the model at any angle")
	_t._expect(_t._game.enemies.diver_pool_size() == Enemies.DIVER_POOL_SIZE, "the Diver pool is built at its fixed size")


func _divers(wave: Array) -> Array:
	return wave.filter(func(formation: Dictionary) -> bool: return formation["kind"] == "diver")


## Seconds from the spawn to the end of the dive that takes longest: the jet at
## any corner of its area, so the line may be steepened.
func _worst_dive_end(diver: Dictionary, pace: float) -> float:
	var enter := (Playfield.TOP_Y - Diver.HOVER_Y) / Diver.ENTER_SPEED
	var longest := Diver.straight_dive_time() / pace
	for corner in _corners():
		var direction := Diver.plan_dive(Vector2(float(diver["x"]), Diver.HOVER_Y), corner)
		longest = maxf(longest, (Diver.HOVER_Y - Playfield.BOTTOM_Y) / (-direction.y * Diver.DIVE_SPEED * pace))
	return float(diver["delay"]) + enter + Diver.HOVER_TIME + longest


func _dive_start(diver: Dictionary) -> float:
	return float(diver["delay"]) + (Playfield.TOP_Y - Diver.HOVER_Y) / Diver.ENTER_SPEED + Diver.HOVER_TIME


## The shortest time between this Diver's dive and any row being in the area where
## the jet can fly (negative when they overlap).
func _gap_to_rows(wave: Array, diver: Dictionary, pace: float) -> float:
	var top: float = Playfield.PLAYER_BOUNDS.end.y + Scout.RADIUS + _t._player_radius_for_tests()
	var bottom: float = Playfield.PLAYER_BOUNDS.position.y - Scout.RADIUS - _t._player_radius_for_tests()
	var start := _dive_start(diver)
	var end := _worst_dive_end(diver, pace)
	var gap := INF
	for formation: Dictionary in wave:
		if formation["kind"] != "row":
			continue
		var enters: float = float(formation["delay"]) + (Playfield.TOP_Y - top) / (Scout.SPEED * pace)
		var leaves: float = float(formation["delay"]) + (Playfield.TOP_Y - bottom) / (Scout.SPEED * pace)
		if start < leaves and end > enters:
			gap = minf(gap, -1.0)
		else:
			gap = minf(gap, enters - end if enters >= end else start - leaves)
	return gap


## The most Divers of a wave alive at one moment, from spawn to the end of the dive.
func _most_alive(wave: Array, pace: float) -> int:
	var most := 0
	for a in _divers(wave):
		var alive := 0
		for b in _divers(wave):
			if float(b["delay"]) <= float(a["delay"]) and _worst_dive_end(b, pace) > float(a["delay"]):
				alive += 1
		most = maxi(most, alive)
	return most


# --- Behaviour --------------------------------------------------------------


## A fresh run with a Diver launched at `x`, the jet at `jet`, and lives to spare
## unless `lives` is given. Returns the Diver.
func _start(x: float, jet: Vector2, lives := 1000, level := 1) -> Diver:
	await _t._reset_run()
	if level > 1:
		_t._game.skip_to_level(level)
	_t._game.lives = lives
	_t._player.position = Vector3(jet.x, jet.y, 0.0)
	var diver: Diver = _t._game.enemies.launch_diver(x)
	return diver


func _tick_until(done: Callable, limit := 600) -> int:
	var ticks := 0
	while not done.call() and ticks < limit:
		await _t._ticks(1)
		ticks += 1
	return ticks


## Enter, aim, lock and dive in order, at the documented times, and gone after the dive.
func check_phases() -> void:
	var diver: Diver = await _start(0.0, Vector2(0.0, -6.0))
	var started: float = _t._game.run_time
	var times := {}
	var last := diver.phase
	var ticks := 0
	while diver.is_alive() and ticks < 600:
		await _t._ticks(1)
		ticks += 1
		if diver.phase == Diver.Phase.DIVE:
			_t._player.position = Vector3(3.0, -6.0, 0.0)  # steps aside: this Diver gets past
		if diver.phase != last:
			times[diver.phase] = _t._game.run_time - started
			last = diver.phase
	var enter := (Playfield.TOP_Y - Diver.HOVER_Y) / Diver.ENTER_SPEED
	_t._expect(times.has(Diver.Phase.AIM) and times.has(Diver.Phase.LOCK) and times.has(Diver.Phase.DIVE),
			"the Diver goes through aim, lock and dive")
	_t._expect(absf(times.get(Diver.Phase.AIM, -9.0) - enter) < TIME_TOLERANCE,
			"the aim starts when the enter ends (%.2f s, expected %.2f)" % [times.get(Diver.Phase.AIM, -9.0), enter])
	_t._expect(absf(times.get(Diver.Phase.LOCK, -9.0) - (enter + Diver.HOVER_TIME - Diver.LOCK_TIME)) < TIME_TOLERANCE,
			"the lock comes %.1f s before the dive (%.2f s)" % [Diver.LOCK_TIME, times.get(Diver.Phase.LOCK, -9.0)])
	_t._expect(absf(times.get(Diver.Phase.DIVE, -9.0) - (enter + Diver.HOVER_TIME)) < TIME_TOLERANCE,
			"the dive starts after hovering %.1f s in all (%.2f s)" % [Diver.HOVER_TIME, times.get(Diver.Phase.DIVE, -9.0)])
	_t._expect(not diver.is_alive() and diver.phase == Diver.Phase.IDLE, "a Diver that gets past leaves and costs nothing")
	_t._expect(_t._game.lives == 1000 and _t._game.score == 0, "a Diver that gets past costs and scores nothing")
	print("DIVER phases: aim %.2f lock %.2f dive %.2f s" % [
			times.get(Diver.Phase.AIM, -1.0), times.get(Diver.Phase.LOCK, -1.0), times.get(Diver.Phase.DIVE, -1.0)])
	await _t._reset_run()


## The lock takes the jet's place at that moment; after it the path never changes;
## a jet that moves away is missed and one that stays is hit.
func check_lock_and_dive() -> void:
	for stays in [false, true]:
		var diver: Diver = await _start(0.0, Vector2(-2.0, -5.0), Game.START_LIVES)
		# Wait for the end of the aim, moving the jet once on the way: the lock must
		# take the place it has at the lock, not where it was at the start.
		await _tick_until(func() -> bool: return diver.phase == Diver.Phase.AIM)
		_t._player.position = Vector3(2.5, -3.0, 0.0)
		await _tick_until(func() -> bool: return diver.phase == Diver.Phase.LOCK, 200)
		_t._expect(diver.locked_target.distance_to(Vector2(2.5, -3.0)) < 0.01,
				"the lock uses the jet's place at the lock (%s)" % diver.locked_target)
		var direction := diver.dive_direction
		var nose := Vector2(sin(diver.rotation.z), -cos(diver.rotation.z))
		_t._expect(nose.distance_to(direction) < 0.001, "the nose points along the locked path")
		if not stays:
			_t._player.position = Vector3(-3.5, -3.0, 0.0)
		var steady := true
		var ticks := 0
		while diver.is_alive() and ticks < 400:
			await _t._ticks(1)
			ticks += 1
			steady = steady and (diver.phase == Diver.Phase.IDLE or diver.dive_direction == direction)
		_t._expect(steady, "the path never changes after the lock")
		if stays:
			_t._expect(_t._game.lives == Game.START_LIVES - 1, "a jet that stays is hit once (lives %d)" % _t._game.lives)
			_t._expect(not diver.is_alive(), "the Diver breaks up on the jet")
		else:
			_t._expect(_t._game.lives == Game.START_LIVES, "a jet that moves away after the lock is not hit")
		_t._expect(_t._game.score == 0 and _t._game.kills == 0, "a Diver that hits or misses scores nothing")
	await _t._reset_run()


## Plans: straight through the jet when it fits, steeper when the line would leave
## through a side, never past the limit, always downwards.
func check_plan() -> void:
	var limit := Playfield.side_limit(Diver.DRAWN_HALF_WIDTH)
	var through := Diver.plan_dive(Vector2(0.0, 7.0), Vector2(1.0, -3.0))
	_t._expect(through.distance_to((Vector2(1.0, -3.0) - Vector2(0.0, 7.0)).normalized()) < 0.0001,
			"a dive that fits goes straight through the locked point")
	var worst := 0.0
	for x in [-limit, -3.0, 0.0, 3.0, limit]:
		for corner in _corners():
			var from := Vector2(float(x), Diver.HOVER_Y)
			var direction := Diver.plan_dive(from, corner)
			var end_x := from.x + direction.x * (from.y - Playfield.BOTTOM_Y) / -direction.y
			worst = maxf(worst, absf(end_x))
			_t._expect(direction.y < 0.0 and absf(direction.length() - 1.0) < 0.0001, "a dive points down with unit length")
	_t._expect(worst <= limit + 0.0001, "no planned dive leaves the bottom outside the sides (%.3f <= %.3f)" % [worst, limit])
	var steep := Diver.plan_dive(Vector2(limit, Diver.HOVER_Y), Vector2(-Playfield.PLAYER_BOUNDS.end.x, 5.0))
	_t._expect(steep.y < -0.8, "a dive that would leave through a side is made steeper (%s)" % steep)


## The corners of the area where the jet can be.
func _corners() -> Array[Vector2]:
	var bounds := Playfield.PLAYER_BOUNDS
	return [bounds.position, bounds.end, Vector2(bounds.position.x, bounds.end.y),
			Vector2(bounds.end.x, bounds.position.y)]


## The jet in every corner of its area, the Diver at its furthest x: everything drawn,
## pulsing ring and shaking ship included, stays inside the sides until it leaves.
func check_sides() -> void:
	var limit := Playfield.side_limit(Diver.AIM_HALF_WIDTH)
	var furthest := 0.0
	var seen := 0
	for x in [-limit, limit]:
		for corner in _corners():
			var diver: Diver = await _start(float(x), corner)
			var ticks := 0
			while diver.is_alive() and ticks < 600:
				await _t._ticks(1)
				ticks += 1
				if diver.phase == Diver.Phase.LOCK:
					# Locked on the corner; the jet steps aside so the whole dive can be watched.
					_t._player.position = Vector3(0.0, -6.0, 0.0)
				if diver.is_alive():
					seen += 1
					var lane := diver.get_node("LockLane") as Node3D
					furthest = maxf(furthest, CheckSides.furthest_drawn_x(diver, 0.0, lane))
	print("DIVER furthest drawn point over %d tick-looks: %.3f of %.3f" % [seen, furthest, Playfield.HALF_VIEW_X])
	_t._expect(seen > 1000, "every tick of every dive was looked at (%d)" % seen)
	_t._expect(furthest <= Playfield.HALF_VIEW_X - Playfield.SIDE_MARGIN + 0.0001,
			"a Diver stays inside the sides in every dive (%.3f)" % furthest)
	await _t._reset_run()


## A shot in each phase: the Diver goes, scores 35 once and leaves no warning.
func check_shots() -> void:
	for phase in [Diver.Phase.ENTER, Diver.Phase.AIM, Diver.Phase.LOCK, Diver.Phase.DIVE]:
		var diver: Diver = await _start(0.0, Vector2(0.0, -6.0))
		await _tick_until(func() -> bool: return diver.phase == phase)
		if phase == Diver.Phase.DIVE or phase == Diver.Phase.ENTER:
			await _t._ticks(5)
		var name: String = Diver.Phase.keys()[phase].to_lower()
		# Two shots on the same ship in the same tick: it still scores once.
		_t._game.guns.fire_shot(diver.at(), false)
		_t._game.guns.fire_shot(diver.at(), false)
		await _t._ticks(2)
		_t._expect(not diver.is_alive(), "a shot during the %s destroys the Diver" % name)
		_t._expect(_t._game.score == Diver.POINTS and _t._game.kills == 1,
				"a shot during the %s scores %d once (score %d, kills %d)" % [name, Diver.POINTS, _t._game.score, _t._game.kills])
		_t._expect(diver.phase == Diver.Phase.IDLE and not diver.get_node("AimRing").visible
				and not diver.get_node("LockLane").visible, "a shot during the %s leaves no warning behind" % name)
		_t._expect(_t._game.crystals.active().is_empty(), "a Diver drops no crystal")
		_t._expect(_t._game.lives == 1000, "a shot Diver costs no life")
	await _t._reset_run()


## Ships fly on behind the game-over panel, but a lock there is no cue for anybody.
func check_lock_after_game_over() -> void:
	var locks := [0]
	var count := func() -> void: locks[0] += 1
	_t._game.diver_locked.connect(count)
	for ends in [false, true]:
		locks[0] = 0
		var diver: Diver = await _start(0.0, Vector2(3.0, -6.0), 1)
		if ends:
			_t._game.enemies.launch_scout(_t._player_position())
		await _tick_until(func() -> bool: return diver.phase == Diver.Phase.LOCK)
		await _t._ticks(1)
		_t._expect((_t._game.state == Game.State.GAME_OVER) == ends and locks[0] == (0 if ends else 1),
				"a lock is announced only during a run (%s: %d)" % ["game over" if ends else "playing", locks[0]])
	_t._game.diver_locked.disconnect(count)
	await _t._reset_run()


## The pool is exactly four and a fifth launch is refused, not created.
func check_pool() -> void:
	await _t._reset_run()
	var nodes_before: int = _t.get_tree().get_node_count()
	for i in Enemies.DIVER_POOL_SIZE:
		_t._expect(_t._game.enemies.launch_diver(float(i) - 1.5) != null, "Diver %d launches" % (i + 1))
	_t._expect(_t._game.enemies.launch_diver(0.0) == null, "a fifth Diver is refused, not created")
	_t._expect(_t.get_tree().get_node_count() == nodes_before, "launching Divers creates no node")
	await _t._reset_run()


## Restart, wave skip, game over and victory in each phase leave nothing behind.
func check_cleanup() -> void:
	for phase in [Diver.Phase.ENTER, Diver.Phase.AIM, Diver.Phase.LOCK, Diver.Phase.DIVE]:
		var name: String = Diver.Phase.keys()[phase].to_lower()
		for how in ["restart", "wave skip", "game over", "victory"]:
			var level := Levels.count() if how == "victory" else 1
			var diver: Diver = await _start(0.0, Vector2(0.0, -6.0), Game.START_LIVES, level)
			await _tick_until(func() -> bool: return diver.phase == phase)
			if phase == Diver.Phase.DIVE:
				await _t._ticks(5)
			match how:
				"restart":
					_t._game.restart()
				"wave skip":
					_t._game.skip_to_wave(1)
				"game over":
					_t._game.lives = 1
					_t._game.enemies.launch_scout(Vector2(_t._player.position.x, _t._player.position.y + 0.3))
					await _t._ticks(2)
					_t._expect(_t._game.state == Game.State.GAME_OVER, "the jet is lost during the %s" % name)
					_t._game.restart()
				"victory":
					_t._game.call("_win", Vector2.ZERO)
					_t._expect(_t._game.state == Game.State.VICTORY, "the run is won during the %s" % name)
					_t._game.restart()
			await _t._ticks(2)
			_t._expect(_t._game.enemies.alive_count() == 0 and diver.phase == Diver.Phase.IDLE and not diver.get_node("AimRing").visible
					and not diver.get_node("LockLane").visible,
					"%s during the %s leaves no Diver and no warning" % [how, name])
	await _t._reset_run()
