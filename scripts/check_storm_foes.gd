class_name CheckStormFoes
extends RefCounted
## Self-test checks for the Storm Run's two ships (#79): the Skimmer marks a lane and
## crosses it once, the Beacon marks the jet and fires a delayed burst at the mark.
## What is measured: how long each warning lasts, that a lane never moves and a mark
## never follows, that one step out of the way is always enough (also for the slowest
## loaner), that shooting a Beacon cancels what it had not fired, that nothing of the
## storm is left in the sky after a death, a retry, an exit or the end of a wave, that
## a ship nobody shoots leaves by itself, and that the two are met one at a time
## before they are met together. self_test.gd is the runner; see check_sides.gd.

const TICK := 1.0 / 60.0
## The warnings are at least this long, in seconds.
const LEAST_WARNING := 1.2

var _t: Node
var _game: Game
var _player: Player


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player


func _expect(passed: bool, label: String) -> void:
	_t._expect(passed, label)


# The Skimmer.

func check_skimmer() -> void:
	var warnings: Array[int] = []
	for stage: int in [1, 2]:
		await _begin(Loaners.DART, stage)
		var pace: float = StormRun.pace(stage)
		_expect(is_equal_approx(_game.enemies.pace, pace), "stage %d flies its ships at pace %.2f" % [stage, pace])
		for side: int in [-1, 1]:
			var lane := -4.0
			_player.place(Vector3(0.0, 4.0, 0.0))
			var skimmer := _game.enemies.launch_skimmer(Vector2(side * Skimmer.PARK_X, lane))
			_expect(skimmer != null and skimmer.phase == Skimmer.Phase.MARK and skimmer.heading == -side
					and is_equal_approx(skimmer.time_to_cross(), Skimmer.MARK_TIME) and is_equal_approx(skimmer.lane_y(), lane)
					and is_equal_approx(skimmer.pace, pace),
					"a Skimmer from side %d waits to cross the lane y %.1f towards %d" % [side, lane, -side])
			var lane_mesh := skimmer.get_node("Lane") as MeshInstance3D
			_expect(lane_mesh.visible and lane_mesh.mesh.get_aabb().size.x > Playfield.HALF_VIEW_X * 1.8,
					"its lane is drawn across the whole width")
			# The warning: the ship stays outside the side, on its lane.
			var waited := 0
			var steady := true
			while skimmer.phase == Skimmer.Phase.MARK and waited < 200:
				await _t._ticks(1)
				waited += 1
				if skimmer.phase == Skimmer.Phase.MARK:
					steady = steady and is_equal_approx(skimmer.position.x, side * Skimmer.PARK_X) \
							and is_equal_approx(skimmer.position.y, lane)
			_expect(steady and waited * TICK >= LEAST_WARNING and absf(waited * TICK - Skimmer.MARK_TIME) < 0.06,
					"the lane is up for %.2f s before it crosses (stage %d, side %d)" % [waited * TICK, stage, side])
			if side == -1:
				warnings.append(waited)
			# The crossing: one pass, straight, at the speed of the stage, then gone.
			var crossing := 0
			var step_least := INF
			var step_most := 0.0
			var straight := true
			var last_x := skimmer.position.x
			while skimmer.is_alive() and crossing < 400:
				await _t._ticks(1)
				crossing += 1
				if skimmer.is_alive():
					var step := (skimmer.position.x - last_x) * skimmer.heading
					step_least = minf(step_least, step)
					step_most = maxf(step_most, step)
					last_x = skimmer.position.x
					straight = straight and is_equal_approx(skimmer.position.y, lane)
			var wanted := 2.0 * Skimmer.PARK_X / (Skimmer.CROSS_SPEED * pace) / TICK
			_expect(straight and absf(step_least - Skimmer.CROSS_SPEED * pace * TICK) < 0.005
					and absf(step_most - Skimmer.CROSS_SPEED * pace * TICK) < 0.005 and absf(crossing - wanted) <= 3.0,
					"it crosses in %d ticks (%.0f wanted) at %.2f a tick, never leaving its lane (stage %d)"
					% [crossing, wanted, step_most, stage])
			_expect(not skimmer.is_alive() and skimmer.phase == Skimmer.Phase.IDLE and not lane_mesh.visible,
					"at the far side it is put away and its lane goes out")
			# And it does not come back.
			var again := false
			for tick in 120:
				await _t._ticks(1)
				again = again or skimmer.is_alive() or skimmer.phase != Skimmer.Phase.IDLE
			_expect(not again and _game.enemies.alive_count() == 0, "a Skimmer crosses once and is gone")
			_expect(_game.lives == Game.START_LIVES and _game.ships_skipped == 0,
					"a lane that the jet is not on costs nothing")
	_expect(warnings.size() == 2 and absi(warnings[0] - warnings[1]) <= 1,
			"the warning is as long in stage 2 as in stage 1 (%s ticks)" % [warnings])

	# A Skimmer that is shot while it crosses scores; a Skimmer nobody shoots still leaves.
	await _begin(Loaners.DART)
	_player.place(Vector3(0.0, -6.0, 0.0))
	var target := _game.enemies.launch_skimmer(Vector2(-Skimmer.PARK_X, 2.0))
	await _until(func() -> bool: return target.phase == Skimmer.Phase.CROSS, 200)
	await _until(func() -> bool: return target.position.x > -1.0, 100)
	var kills := _game.kills
	_game.guns.fire_shot(target.at() + Vector2(0.0, -0.3), false)
	await _t._ticks(2)
	_expect(not target.is_alive() and _game.kills == kills + 1 and _game.score >= Skimmer.POINTS,
			"a Skimmer shot while it crosses is worth %d" % Skimmer.POINTS)
	await _t._reset_run()


## The lanes that a Skimmer leaves: a jet that moves one step is clear, even the slowest.
func check_skimmer_escape() -> void:
	var radius: float = _t._player_radius_for_tests()
	var reach := Skimmer.RADIUS + radius
	var cases: Array[Array] = [
		[Loaners.BASTION, Playfield.PLAYER_BOUNDS.end.x],
		[Loaners.BASTION, Playfield.PLAYER_BOUNDS.position.x],
		[Loaners.BASTION, 0.0],
		[Loaners.DART, 0.0],
	]
	for row in cases:
		var id: String = row[0]
		var x: float = row[1]
		var side := 1 if x >= 0.0 else -1
		await _begin(id)
		var lane := -4.0
		_player.place(Vector3(x, lane, 0.0))
		await _t._ticks(2)
		var skimmer := _game.enemies.launch_skimmer(Vector2(side * Skimmer.PARK_X, lane))
		var closest := INF
		var waited := 0
		# The whole warning on the lane: a ship that waits outside the side touches nothing.
		while skimmer.phase == Skimmer.Phase.MARK and waited < 200:
			await _t._ticks(1)
			waited += 1
			closest = minf(closest, skimmer.at().distance_to(_jet()))
		_expect(_game.lives == Game.START_LIVES and closest > reach,
				"%s on the lane at x %.1f is not touched while the lane is marked (%.2f away)" % [id, x, closest])
		# Worst case: the jet reacts only when the crossing starts.
		Input.action_press("move_up")
		var crossing := 0
		while skimmer.is_alive() and crossing < 200:
			await _t._ticks(1)
			crossing += 1
			closest = minf(closest, skimmer.at().distance_to(_jet()))
		_t._release_all()
		_expect(_game.lives == Game.START_LIVES and closest > reach and _game._protection == 0.0,
				"%s that steps up when the Skimmer starts to cross is not hit (%.2f clear at x %.1f)" % [id, closest, x])

	# The same Skimmer does hit a jet that stays on its lane, and not before the warning.
	await _begin(Loaners.BASTION)
	var lane := -4.0
	_player.place(Vector3(0.0, lane, 0.0))
	await _t._ticks(2)
	var skimmer := _game.enemies.launch_skimmer(Vector2(-Skimmer.PARK_X, lane))
	var ticks := 0
	while _game.lives == Game.START_LIVES and ticks < 300:
		await _t._ticks(1)
		ticks += 1
	_expect(_game.lives == Game.START_LIVES - 1 and ticks * TICK > Skimmer.MARK_TIME + 0.3,
			"a jet that stays on the lane loses a life, %.2f s after the lane is marked" % [ticks * TICK])
	_expect(not skimmer.is_alive() and _game.storm and _game.state == Game.State.PLAYING,
			"the Skimmer breaks up on the jet and the Storm Run goes on")

	# The drawn lane tells the truth: a jet is hit when its middle is within the danger of the
	# middle line, and the drawn lane is at least as wide as that danger (#83), so every jet
	# outside the drawn lane is safe and every jet that is hit is inside it.
	_expect(is_equal_approx(reach, Skimmer.DANGER_HALF_HEIGHT) and Skimmer.LANE_HALF_HEIGHT >= reach,
			"the drawn lane (%.2f either side) covers the danger (%.2f either side: the hit circles add up to %.2f)"
			% [Skimmer.LANE_HALF_HEIGHT, Skimmer.DANGER_HALF_HEIGHT, reach])
	var drawn := Skimmer.LANE_HALF_HEIGHT
	for offset: float in [drawn + radius + 0.04, -(drawn + radius + 0.04), reach + 0.04, -(reach + 0.04), reach - 0.04,
			-(reach - 0.04), 0.5]:
		await _begin(Loaners.DART)
		_player.place(Vector3(0.0, lane + offset, 0.0))
		await _t._ticks(2)
		_game.enemies.launch_skimmer(Vector2(-Skimmer.PARK_X, lane))
		await _t._ticks(200)
		var hit := absf(offset) < reach
		_expect((_game.lives == Game.START_LIVES) == not hit,
				"a jet %.2f from the middle of the lane is %s" % [offset, "on it and hit" if hit else "clear of it"])
		_expect(not hit or absf(offset) <= drawn, "a jet that is hit (%.2f) is inside the drawn lane (%.2f)" % [offset, drawn])

	# Two lanes at a time leave a band between them that the jet fits in.
	for stage: int in range(1, StormRun.STAGES + 1):
		var pace: float = StormRun.pace(stage)
		var lanes: Array[Vector3] = []
		for formation: Dictionary in StormRun.DATA[stage - 1]["wave"]:
			if formation["kind"] == "skimmer":
				var start: float = formation["delay"]
				lanes.append(Vector3(formation["y"], start,
						start + Skimmer.MARK_TIME + 2.0 * Skimmer.PARK_X / (Skimmer.CROSS_SPEED * pace)))
		_expect(lanes.size() == StormRun.count_of(stage, "skimmer") and lanes.size() >= 4, "stage %d has its Skimmers" % stage)
		var paired := 0
		var worst := INF
		var between := INF
		for i in lanes.size():
			_expect(lanes[i].x - reach > Playfield.PLAYER_BOUNDS.position.y
					and lanes[i].x + reach < Playfield.PLAYER_BOUNDS.end.y,
					"the jet can go under and over the lane at y %.1f (stage %d)" % [lanes[i].x, stage])
			for j: int in range(i + 1, lanes.size()):
				if lanes[j].y < lanes[i].z and lanes[i].y < lanes[j].z:
					paired += 1
					worst = minf(worst, absf(lanes[i].x - lanes[j].x) - 2.0 * reach)
					between = minf(between, absf(lanes[i].x - lanes[j].x) - 2.0 * Skimmer.LANE_HALF_HEIGHT)
		_expect(worst > 2.0 * radius,
				"two lanes that are up together (%d in stage %d) leave a band of %.2f for the jet (%.2f wide)"
				% [paired, stage, worst, 2.0 * radius])
		_expect(between > 2.0 * radius,
				"the drawn lanes of a pair in stage %d leave %.2f between their edges for the jet (%.2f wide)"
				% [stage, between, 2.0 * radius])

	# Played: the stage-1 pair, the jet in the band between the lanes, never moving.
	await _begin(Loaners.BASTION)
	_player.place(Vector3(0.0, -5.0, 0.0))
	await _t._ticks(2)
	var first := _game.enemies.launch_skimmer(Vector2(Skimmer.PARK_X, -6.5))
	var second := _game.enemies.launch_skimmer(Vector2(-Skimmer.PARK_X, -3.5))
	var crossed := [false, false]
	for tick in 260:
		await _t._ticks(1)
		crossed[0] = crossed[0] or first.phase == Skimmer.Phase.CROSS
		crossed[1] = crossed[1] or second.phase == Skimmer.Phase.CROSS
	_expect(crossed == [true, true] and _game.lives == Game.START_LIVES and _game.enemies.alive_count() == 0,
			"both lanes of the pair are crossed and the jet between them is untouched")
	await _t._reset_run()


# The Beacon.

func check_beacon() -> void:
	var radius: float = _t._player_radius_for_tests()
	await _begin(Loaners.BASTION)
	_player.place(Vector3(-1.0, -6.0, 0.0))
	await _t._ticks(2)
	var beacon := _game.enemies.launch_beacon(Vector2(2.0, Playfield.TOP_Y + 0.8))
	_expect(beacon != null and beacon.phase == Beacon.Phase.ENTER and not beacon.is_threatening()
			and beacon.time_to_fire() > Beacon.MARK_TIME, "a Beacon comes in from above and marks nothing yet")
	var reticle := beacon.get_node("Reticle") as MeshInstance3D
	var line := beacon.get_node("Line") as MeshInstance3D
	_expect(not reticle.visible and not line.visible, "no mark is shown until it is in place")
	var marks: Array[Dictionary] = []
	var fires: Array[int] = []
	var tick := 0
	var last_phase := beacon.phase
	var closest := INF
	var moving := 0.0
	var locked := true
	var straight := true
	var shown := true
	var hovered := true
	while beacon.is_alive() and tick < 700:
		await _t._ticks(1)
		tick += 1
		var jet := _jet()
		if beacon.phase == Beacon.Phase.MARK and last_phase != Beacon.Phase.MARK:
			marks.append({"tick": tick, "target": beacon.target, "aim": beacon.aim, "jet": jet,
					"left": beacon.time_to_fire()})
			# Step sideways off the marked spot, the same way each time: the bolts of the
			# first burst are still flying down the first line when the second mark goes up.
			moving = 1.0
			Input.action_press("move_right")
		last_phase = beacon.phase
		if moving != 0.0 and absf(jet.x - (marks.back()["target"] as Vector2).x) >= 0.9:
			_t._release_all()
			moving = 0.0
		if beacon.phase == Beacon.Phase.MARK or beacon.phase == Beacon.Phase.BURST:
			var mark: Dictionary = marks.back()
			locked = locked and beacon.target == mark["target"] and beacon.aim == mark["aim"]
			shown = shown and reticle.visible and line.visible
			hovered = hovered and is_equal_approx(beacon.position.y, Beacon.HOVER_Y)
		for bolt: Array in _game.enemies.aimed_bolts():
			closest = minf(closest, (bolt[0] as Vector2).distance_to(jet))
		if beacon.bolts_fired > fires.size():
			fires.append(tick)
			var muzzle := beacon.at() + beacon.aim * Beacon.MUZZLE
			for bolt: Array in _game.enemies.aimed_bolts():
				if (bolt[0] as Vector2).distance_to(muzzle) < 0.4:
					var velocity: Vector2 = bolt[1]
					var marked: Vector2 = (marks.back() as Dictionary)["target"]
					straight = straight and velocity.normalized().is_equal_approx(beacon.aim) \
							and absf(velocity.length() - Beacon.BOLT_SPEED * beacon.pace) < 0.01 \
							and absf((marked - (bolt[0] as Vector2)).cross(velocity.normalized())) < 0.05
	_t._release_all()
	_expect(marks.size() == Beacon.CYCLES and fires.size() == Beacon.CYCLES * Beacon.BURST_SHOTS
			and beacon.bursts == Beacon.CYCLES, "a Beacon marks %d times and fires %d bolts" % [Beacon.CYCLES, fires.size()])
	if marks.size() == Beacon.CYCLES and fires.size() == Beacon.CYCLES * Beacon.BURST_SHOTS:
		for cycle in Beacon.CYCLES:
			var mark: Dictionary = marks[cycle]
			var first := fires[cycle * Beacon.BURST_SHOTS]
			var waited: int = first - int(mark["tick"])
			_expect(float(mark["left"]) >= LEAST_WARNING and waited * TICK >= LEAST_WARNING - 0.05
					and absf(waited * TICK - Beacon.MARK_TIME) < 0.06,
					"the mark of cycle %d is up %.2f s before the first bolt" % [cycle + 1, waited * TICK])
			var gaps_fit := true
			for shot in range(1, Beacon.BURST_SHOTS):
				var gap := fires[cycle * Beacon.BURST_SHOTS + shot] - fires[cycle * Beacon.BURST_SHOTS + shot - 1]
				gaps_fit = gaps_fit and absf(gap * TICK - Beacon.BURST_STEP) < 0.04
			_expect(gaps_fit, "the bolts of burst %d leave %.2f s apart" % [cycle + 1, Beacon.BURST_STEP])
			_expect((mark["target"] as Vector2).distance_to(mark["jet"]) < 0.3,
					"mark %d is where the jet was (%s, %s)" % [cycle + 1, mark["target"], mark["jet"]])
		_expect((marks[0]["target"] as Vector2).distance_to(marks[1]["target"]) > 0.5,
				"the second mark is a new one, on the jet where it is then, not on the first spot")
	_expect(locked and shown, "a mark does not follow the jet while it is up, and the reticle and its line stay on")
	_expect(hovered and straight, "every bolt flies the marked line at its speed and passes through the mark")
	_expect(closest > radius + Enemies.AIMED_BOLT_RADIUS and _game.lives == Game.START_LIVES,
			"a jet that steps 0.9 aside after each mark is never hit (%.2f clear)" % closest)
	_expect(tick < 400 and not beacon.is_alive() and _game.enemies.alive_count() == 0 and _game.enemies.aimed_skipped == 0,
			"a Beacon nobody shoots leaves by itself after %.1f s" % [tick * TICK])
	_expect(not reticle.visible and not line.visible, "and takes its mark with it")

	# The control: a jet that stays on the mark is hit, but only after the whole warning and the flight.
	await _begin(Loaners.BASTION)
	_player.place(Vector3(-1.0, -6.0, 0.0))
	await _t._ticks(2)
	beacon = _game.enemies.launch_beacon(Vector2(2.0, Playfield.TOP_Y + 0.8))
	var mark_tick := -1
	var fire_tick := -1
	var hit_tick := -1
	tick = 0
	while _game.lives == Game.START_LIVES and tick < 500:
		await _t._ticks(1)
		tick += 1
		if mark_tick < 0 and beacon.phase == Beacon.Phase.MARK:
			mark_tick = tick
		if fire_tick < 0 and beacon.bolts_fired > 0:
			fire_tick = tick
	hit_tick = tick
	_expect(_game.lives == Game.START_LIVES - 1 and mark_tick > 0 and (hit_tick - mark_tick) * TICK > LEAST_WARNING + 1.0,
			"a jet that stays is hit %.2f s after the mark went up" % [(hit_tick - mark_tick) * TICK])
	_expect(fire_tick > mark_tick and (hit_tick - fire_tick) * TICK > 1.0,
			"and the bolt is on its way for %.2f s, time enough to leave the line" % [(hit_tick - fire_tick) * TICK])
	await _t._reset_run()


## Shooting a Beacon puts it away, and what it had not yet fired is never fired.
func check_beacon_kill() -> void:
	# While the mark is up.
	await _begin(Loaners.DART)
	_game._protection = 600.0
	var beacon := _game.enemies.launch_beacon(Vector2(0.0, Playfield.TOP_Y + 0.8))
	await _until(func() -> bool: return beacon.phase == Beacon.Phase.MARK, 300)
	await _t._ticks(20)
	var threatening := beacon.is_threatening() and beacon.time_to_fire() > 0.5
	var kills := _game.kills
	await _shoot(beacon)
	_expect(threatening and not beacon.is_alive() and _game.kills == kills + 1 and not beacon.is_threatening()
			and beacon.time_to_fire() == -1.0 and beacon.bolts_fired == 0,
			"a Beacon shot while its mark is up is gone with nothing fired")
	await _t._ticks(240)
	_expect(beacon.bolts_fired == 0 and _game.enemies.aimed_bolts().is_empty() and _game.enemies.alive_count() == 0,
			"and no bolt appears after it")
	_expect(not (beacon.get_node("Reticle") as MeshInstance3D).visible and not (beacon.get_node("Line") as MeshInstance3D).visible,
			"its mark goes out with it")

	# In the middle of a burst: the bolt in the air flies on, the rest are not fired.
	await _begin(Loaners.DART)
	_game._protection = 600.0
	beacon = _game.enemies.launch_beacon(Vector2(-3.0, Playfield.TOP_Y + 0.8))
	await _until(func() -> bool: return beacon.bolts_fired == 1, 400)
	var flying := _game.enemies.aimed_bolts()
	var before: Vector2 = (flying[0][0] as Vector2) if flying.size() == 1 else Vector2.ZERO
	var velocity: Vector2 = (flying[0][1] as Vector2) if flying.size() == 1 else Vector2.ZERO
	await _shoot(beacon)
	var after := _game.enemies.aimed_bolts()
	_expect(flying.size() == 1 and not beacon.is_alive() and beacon.bolts_fired == 1 and after.size() == 1
			and ((after[0][0] as Vector2) - before).dot(velocity) > 0.0
			and ((after[0][1] as Vector2) - velocity).length() < 0.001,
			"a bolt that is already in the air flies on along its line when its Beacon is shot")
	await _until(func() -> bool: return _game.enemies.aimed_bolts().is_empty(), 400)
	await _t._ticks(60)
	_expect(beacon.bolts_fired == 1 and _game.enemies.aimed_bolts().is_empty(),
			"and the other two bolts of the burst are never fired")

	# In the pause between two marks: no second mark.
	await _begin(Loaners.DART)
	_game._protection = 600.0
	beacon = _game.enemies.launch_beacon(Vector2(3.0, Playfield.TOP_Y + 0.8))
	await _until(func() -> bool: return beacon.phase == Beacon.Phase.WAIT, 400)
	await _shoot(beacon)
	await _t._ticks(200)
	_expect(not beacon.is_alive() and beacon.bursts == 1 and beacon.bolts_fired == Beacon.BURST_SHOTS
			and beacon.phase == Beacon.Phase.IDLE and _game.enemies.aimed_bolts().is_empty(),
			"a Beacon shot between its two bursts never marks again")

	# An EMP clears the bolts in the air, and leaves the Beacon to its next ones.
	await _begin(Loaners.DART)
	_game._protection = 600.0
	_player.place(Vector3(2.0, -6.0, 0.0))
	beacon = _game.enemies.launch_beacon(Vector2(2.0, Playfield.TOP_Y + 0.8))
	await _until(func() -> bool: return beacon.bolts_fired == 2, 400)
	var in_air := _game.enemies.aimed_bolts().size()
	_game.crystals.drop_weapon(_jet(), Crystals.EMP)
	await _t._ticks(2)
	_expect(in_air == 2 and _game.enemies.aimed_bolts().is_empty() and beacon.is_alive(),
			"an EMP takes the Beacon bolts out of the air and leaves the Beacon")
	await _t._reset_run()


# Nothing of the storm is left behind.

func check_cleanup() -> void:
	# A death with a Beacon firing and a Skimmer crossing.
	await _begin(Loaners.DART)
	_game.lives = 1
	_player.place(Vector3(0.0, -6.0, 0.0))
	await _t._ticks(2)
	var beacon := _game.enemies.launch_beacon(Vector2(0.0, Playfield.TOP_Y + 0.8))
	await _until(func() -> bool: return beacon.bolts_fired >= 1, 400)
	var skimmer := _game.enemies.launch_skimmer(Vector2(Skimmer.PARK_X, 3.0))
	var live_foes := 0
	var ticks := 0
	while _game.state == Game.State.PLAYING and ticks < 500:
		live_foes = _game.enemies.alive_count() + _game.enemies.aimed_bolts().size()
		await _t._ticks(1)
		ticks += 1
	_expect(_game.state == Game.State.PRACTICE_OVER and _game.lives == 0 and live_foes >= 3,
			"a Beacon bolt ends the run with %d foes still flying" % live_foes)
	_expect(_sky_is_clear() and _game.boss.active_pulses().is_empty(),
			"and the sky is cleared with it: no ship, bolt, lane or mark stays behind the results")
	await _t._ticks(240)
	_expect(_sky_is_clear() and _game.lives == 0 and _game.state == Game.State.PRACTICE_OVER
			and not skimmer.is_alive() and not beacon.is_alive(),
			"nothing comes back while the results are shown")
	_expect(_game.retry_practice() and _sky_is_clear() and _game.lives == Game.START_LIVES and _game.storm_stage == 1,
			"a retry starts in a clear sky")

	# A death with a gate in the air: a gate is never left behind the results either.
	await _t._ticks(3)
	_game.lives = 1
	_game._protection = 0.0
	_game.gates.launch(3.0, Playfield.TOP_Y + 0.5)
	_game.enemies.launch_scout(_t._player_position() + Vector2(0.0, 0.5))
	var gates_up := 0
	ticks = 0
	while _game.state == Game.State.PLAYING and ticks < 200:
		gates_up = _game.gates.flying().size()
		await _t._ticks(1)
		ticks += 1
	_expect(_game.state == Game.State.PRACTICE_OVER and gates_up > 0 and _sky_is_clear(),
			"a death with %d gate in the air takes the gate with it" % gates_up)
	_expect(_game.retry_practice() and _sky_is_clear() and _game.lives == Game.START_LIVES, "and the retry after it is clear too")

	# A retry and an exit in the middle of a wave.
	await _t._ticks(3)
	_game.enemies.launch_beacon(Vector2(-2.0, Playfield.TOP_Y + 0.8))
	_game.enemies.launch_skimmer(Vector2(-Skimmer.PARK_X, -2.0))
	await _t._ticks(100)
	_expect(_game.enemies.alive_count() == 2, "both ships are flying when the run is left")
	_expect(_game.retry_practice() and _sky_is_clear(), "a retry of a Storm Run in the middle of a wave clears the sky")
	_game.enemies.launch_beacon(Vector2(-2.0, Playfield.TOP_Y + 0.8))
	_game.enemies.launch_skimmer(Vector2(-Skimmer.PARK_X, -2.0))
	await _t._ticks(100)
	_expect(_game.exit_practice() and _sky_is_clear() and not _game.storm and not _game.practice,
			"leaving it clears the sky of the campaign run that follows")

	# The end of a wave: the boss is called into a clear sky.
	await _begin(Loaners.DART)
	_game._protection = 600.0
	beacon = _game.enemies.launch_beacon(Vector2(2.0, Playfield.TOP_Y + 0.8))
	_game.enemies.launch_skimmer(Vector2(Skimmer.PARK_X, -2.0))
	await _until(func() -> bool: return beacon.bolts_fired >= 1, 400)
	_game.skip_to_wave(_game.mission.waves.size() + 1)
	await _t._ticks(2)
	_expect(_game.boss.is_active() and _sky_is_clear(), "the boss of a skipped wave comes into a clear sky")
	await _begin(Loaners.DART)
	_game._protection = 600.0
	beacon = _game.enemies.launch_beacon(Vector2(-2.0, Playfield.TOP_Y + 0.8))
	await _until(func() -> bool: return beacon.bolts_fired >= 1, 400)
	beacon.remove()
	_expect(not _game.enemies.aimed_bolts().is_empty(), "a bolt is still in the air when the last ship of a wave is gone")
	_game._on_boss_called()
	_expect(_game.boss.is_active() and _sky_is_clear(), "and it does not follow the jet into the boss")
	await _t._reset_run()


## Each wave ends by itself, and the ships come one at a time before they come together.
func check_flow() -> void:
	for stage: int in [1, 2]:
		await _begin(Loaners.DART, stage)
		_game._protection = 600.0
		_game.set_spawning(true)
		var launched := {"skimmer": 0, "beacon": 0}
		var first := {"skimmer": -1, "beacon": -1}
		var last := {"skimmer": -1, "beacon": -1}
		var was_alive := {}
		var together := 0
		var threatened := 0
		var peak := 0
		var ticks := 0
		while not _game.boss.is_active() and ticks < 2400:
			await _t._ticks(1)
			ticks += 1
			var skimmers := 0
			var beacons := 0
			var threatening := false
			for ship in _game.enemies.ships:
				var alive := ship.is_alive()
				var id: int = ship.get_instance_id()
				var kind := ""
				if ship is Skimmer:
					kind = "skimmer"
					skimmers += int(alive)
				elif ship is Beacon:
					kind = "beacon"
					threatening = threatening or (alive and (ship as Beacon).is_threatening())
					beacons += int(alive)
				if kind != "" and alive:
					if not bool(was_alive.get(id, false)):
						launched[kind] = int(launched[kind]) + 1
						if first[kind] < 0:
							first[kind] = ticks
					last[kind] = ticks
				was_alive[id] = alive
			if skimmers > 0 and beacons > 0:
				together += 1
			if skimmers > 0 and threatening:
				threatened += 1
			peak = maxi(peak, skimmers + beacons)
		var label := "stage %d" % stage
		_expect(_game.boss.is_active() and _game.mission.phase == Mission.Phase.BOSS and ticks < 2400,
				"%s: the wave ends and calls its boss by itself after %.1f s with nobody shot" % [label, ticks * TICK])
		_expect(launched["skimmer"] == StormRun.count_of(stage, "skimmer") and launched["beacon"] == StormRun.count_of(stage, "beacon"),
				"%s: every Skimmer and Beacon of the wave flew (%s)" % [label, launched])
		_expect(_game.ships_skipped == 0 and _game.enemies.aimed_skipped == 0 and _game.kills == 0 and peak <= 4,
				"%s: no ship or bolt was skipped for want of a free one (at most %d at a time)" % [label, peak])
		_expect(_sky_is_clear(), "%s: the boss comes into a clear sky" % label)
		if stage == 1:
			_expect(together == 0 and last["skimmer"] < first["beacon"],
					"stage 1 brings the Skimmers first, each alone, and the Beacon after the last of them (%d, %d)"
					% [last["skimmer"], first["beacon"]])
		else:
			_expect(together > 0 and threatened > 0,
					"stage 2 brings both at once: %d ticks together, %d with a Skimmer in the Beacon's mark" % [together, threatened])
		_game.set_spawning(false)
	await _t._reset_run()


## Two silhouettes, and a lane and a mark that do not depend on colour.
func check_look() -> void:
	await _begin(Loaners.DART)
	var hulls := {}
	var skimmer_box := AABB()
	var beacon_box := AABB()
	for ship in _game.enemies.ships:
		var hull := ship.get_node("Ship") as MeshInstance3D
		if hull == null:
			continue  # the scouts and divers are models, not one mesh
		hulls[hull.mesh] = true
		if ship is Skimmer:
			skimmer_box = hull.mesh.get_aabb()
		elif ship is Beacon:
			beacon_box = hull.mesh.get_aabb()
	_expect(hulls.size() == 4, "the Skimmer and the Beacon have hulls of their own beside the Sniper and the Weaver (%d meshes)" % hulls.size())
	_expect(skimmer_box.size.x > skimmer_box.size.y * 1.3 and beacon_box.size.y > beacon_box.size.x * 1.3,
			"the Skimmer is wide and low, the Beacon tall and narrow (%s, %s)" % [skimmer_box.size, beacon_box.size])
	var left := _game.enemies.launch_skimmer(Vector2(-Skimmer.PARK_X, 0.0))
	var left_mesh := (left.get_node("Lane") as MeshInstance3D).mesh
	var right := _game.enemies.launch_skimmer(Vector2(Skimmer.PARK_X, 3.0))
	var right_mesh := (right.get_node("Lane") as MeshInstance3D).mesh
	_expect(left_mesh != right_mesh and left.heading == 1 and right.heading == -1,
			"a lane points the way its Skimmer goes: its chevrons differ by direction")
	var beacon := _game.enemies.launch_beacon(Vector2(0.0, Playfield.TOP_Y + 0.8))
	await _until(func() -> bool: return beacon.phase == Beacon.Phase.MARK, 300)
	var reticle := (beacon.get_node("Reticle") as MeshInstance3D).mesh
	_expect(reticle != left_mesh and reticle != right_mesh and reticle.get_aabb().size.x < 1.5 and reticle.get_aabb().size.y < 1.5,
			"the mark of a Beacon is a small ring with a cross, not a lane")
	await _t._reset_run()


# Helpers.

## A fresh Storm Run on `loaner` at `stage`, spawning off, the jet at home, nothing in the sky.
func _begin(loaner: String, stage := 1) -> void:
	await _t._reset_run()
	await _t._ticks(3)
	_game.open_storm_menu()
	await _t._ticks(int(StormScreen.PRESS_LOCK * 60.0) + 6)
	_game.start_storm(loaner)
	await _t._ticks(3)
	if stage > 1:
		_game.skip_to_level(stage)
		_game.storm_stage = stage
		await _t._ticks(3)
	_game.set_spawning(false)
	_player.place(Vector3(0.0, -6.0, 0.0))
	await _t._ticks(2)


func _jet() -> Vector2:
	return _t._player_position()


## Ticks until `condition` holds, or `limit`; returns how many went by.
func _until(condition: Callable, limit: int) -> int:
	var ticks := 0
	while not condition.call() and ticks < limit:
		await _t._ticks(1)
		ticks += 1
	return ticks


## One bolt of the jet's, through the ship, and the ticks for it to land.
func _shoot(ship: Enemy) -> void:
	_game.guns.fire_shot(ship.at() + Vector2(0.0, -0.3), false)
	await _t._ticks(2)


## True when no ship, bolt, lane, mark or gate of the storm is in the sky.
func _sky_is_clear() -> bool:
	if not _game.enemies.alive().is_empty() or not _game.enemies.aimed_bolts().is_empty() \
			or not _game.enemies.bolts().is_empty() or not _game.gates.flying().is_empty():
		return false
	for ship in _game.enemies.ships:
		var skimmer := ship as Skimmer
		if skimmer != null and (skimmer.get_node("Lane") as MeshInstance3D).visible:
			return false
		var beacon := ship as Beacon
		if beacon != null and ((beacon.get_node("Reticle") as MeshInstance3D).visible
				or (beacon.get_node("Line") as MeshInstance3D).visible):
			return false
	return true
