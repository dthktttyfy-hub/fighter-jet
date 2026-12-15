class_name CheckSides
extends RefCounted
## Self-test checks for #36: every enemy ship stays inside the sides of the picture.
##
## self_test.gd is the runner; it builds this group and calls its checks from _run().
## The group reaches the runner's helpers (_expect, _ticks, _reset_run and the game
## nodes) through `_t`, so a new topic needs one file and one line in _run().
##
## Three kinds of check:
##   data     every formation and the boss fit between the sides by design, and
##            the check itself can fail (it is fed one deliberately bad formation);
##   mission  a whole mission flown without a shot and without a hit looks at every
##            live ship on every tick and prints the furthest sideways point;
##   fairness a jet pushed against either edge cannot get past a row outside it.

## The jet's reach from the middle, as in the runner.
const JET_REACH := 4.6

var _t: Node


func _init(runner: Node) -> void:
	_t = runner


## Every formation fits, the boss fits, and the measure is able to fail.
func check_data() -> void:
	var worst := INF
	for wave: Array in Mission.WAVES:
		for formation: Dictionary in wave:
			var room := Mission.side_room(formation)
			worst = minf(worst, room)
			_t._expect(room >= 0.0, "every %s fits between the sides (room %.3f)" % [formation["kind"], room])
			if formation["kind"] == "row":
				var gap := int(formation["gap"])
				_t._expect(gap >= 1 and gap <= Mission.ROW_SLOTS - 2,
						"a row's gap is never an end slot, so no lane is free beside the row")
				_check_row_ends(formation)
	print("SIDES least room left by a formation: %.3f" % worst)

	# The check must be able to fail: the old V at x 2.5 puts a wing past the side,
	# and a row that is too wide or sways too far does the same.
	var bad_v := {"kind": "v", "delay": 0.0, "x": 2.5}
	_t._expect(Mission.side_room(bad_v) < 0.0, "a V at x 2.5 is caught as too wide (%.3f)" % Mission.side_room(bad_v))
	var bad_carrier := {"kind": "v", "delay": 0.0, "x": 4.5, "carrier": true}
	_t._expect(Mission.side_room(bad_carrier) < 0.0, "a carrier with its ring past the side is caught")

	var boss_reach := 0.0
	for entry: Dictionary in Boss.PATTERN:
		boss_reach = maxf(boss_reach, absf(float(entry["x"])))
	_t._expect(boss_reach <= Playfield.side_limit(Boss.SHIELD_RADIUS),
			"the boss and its shield stay inside the sides (centre %.2f, limit %.2f)" % [
					boss_reach, Playfield.side_limit(Boss.SHIELD_RADIUS)])
	_t._expect(Playfield.side_limit(Scout.DRAWN_HALF_WIDTH) > 4.9 and Playfield.side_limit(Scout.DRAWN_HALF_WIDTH) < 4.93,
			"a scout's centre limit is about 4.91 (%.3f)" % Playfield.side_limit(Scout.DRAWN_HALF_WIDTH))
	_t._expect(Playfield.side_limit(Scout.CARRIER_HALF_WIDTH) > 4.65 and Playfield.side_limit(Scout.CARRIER_HALF_WIDTH) < 4.68,
			"a carrier's centre limit is about 4.66 (%.3f)" % Playfield.side_limit(Scout.CARRIER_HALF_WIDTH))


## The end scouts of a row sway between 4.1 and 4.9, so a jet at the edge (4.6)
## is always touching one of them: the gap is the only way through.
func _check_row_ends(formation: Dictionary) -> void:
	var touch_distance: float = Scout.RADIUS + _t._player_radius_for_tests()
	var worst := 0.0
	for step in 48:
		var seconds := float(step) / 48.0 * Mission.ROW_SWAY_PERIOD
		for side in [-1.0, 1.0]:
			var end_x := float(side) * Mission.row_slot_x(Mission.ROW_SLOTS - 1) \
					+ Scout.sway_offset(float(formation["sway"]) * Mission.ROW_SWAY, Mission.ROW_SWAY_PERIOD, seconds)
			worst = maxf(worst, absf(float(side) * JET_REACH - end_x))
	_t._expect(worst <= touch_distance,
			"a jet at either edge always touches an end scout of the row (%.2f <= %.2f)" % [worst, touch_distance])


## A real row against a jet parked at each edge: it cannot slip past outside.
func check_edges() -> void:
	var formation: Dictionary = Mission.WAVES[1][0]
	for edge in [-JET_REACH, JET_REACH]:
		await _t._reset_run()
		_t._game.skip_to_wave(2)
		_t._game.set_spawning(true)
		_t._player.position.x = edge
		for tick in 190:
			_t._player.position.x = edge
			await _t._ticks(1)
		_t._expect(_t._game.lives < Game.START_LIVES,
				"a jet pushed against the %s edge is still hit by the row (lives %d)" % [
						"left" if edge < 0.0 else "right", _t._game.lives])
	await _t._reset_run()
	_t._expect(formation["kind"] == "row", "the edge check flew the first row of wave 2")


## Flies the whole mission without a shot, steering through every gap and away
## from every V, and looks at every live ship on every tick.
func check_whole_mission() -> void:
	await _t._reset_run()
	_t._game.set_spawning(true)
	var stage_time := [0.0]
	var wave_number := [0]
	var on_stage := func(text: String) -> void:
		if text.begins_with("WAVE ") and not text.ends_with("CLEAR"):
			stage_time[0] = _t._game.run_time
			wave_number[0] = int(text.substr(5))
	_t._game.stage_changed.connect(on_stage)

	var furthest := 0.0
	var furthest_name := ""
	var ships_seen := 0
	var ticks := 0
	while _t._game.mission.phase != Mission.Phase.BOSS and ticks < 6000:
		_t._player.position.x = move_toward(_t._player.position.x,
				_dodge_target(wave_number[0], _t._game.run_time - stage_time[0]), Player.SPEED / 60.0)
		await _t._ticks(1)
		ticks += 1
		for ship in _t._game.enemies.alive():
			ships_seen += 1
			var edge: float = absf(ship.position.x) + ship.half_width
			if edge > furthest:
				furthest = edge
				furthest_name = "%s at y %.1f" % [ship.name, ship.position.y]
	var lives_after_waves: int = _t._game.lives
	var shots: int = _t._game.guns.shots_fired
	var kills: int = _t._game.kills

	# The boss goes through its three side positions with its shield up and down.
	_t._game.lives = 1000
	var exposed := 0
	var last_phase: int = _t._game.boss.phase
	var boss_ticks := 0
	while exposed < Boss.PATTERN.size() and boss_ticks < 2400:
		_t._player.position.x = move_toward(_t._player.position.x, 0.0, Player.SPEED / 60.0)
		await _t._ticks(1)
		boss_ticks += 1
		var boss: Boss = _t._game.boss
		if boss.phase == Boss.Phase.EXPOSED and last_phase != Boss.Phase.EXPOSED:
			exposed += 1
		last_phase = boss.phase
		if boss.is_active():
			var edge := absf(boss.position.x) + Boss.SHIELD_RADIUS
			if edge > furthest:
				furthest = edge
				furthest_name = "the boss shield"
	_t._game.stage_changed.disconnect(on_stage)

	var limit := Playfield.HALF_VIEW_X - Playfield.SIDE_MARGIN
	print("SIDES furthest drawn point reached in a whole mission: %.3f of %.3f (%s, %d ship-ticks)" % [
			furthest, Playfield.HALF_VIEW_X, furthest_name, ships_seen])
	_t._expect(shots == 0 and kills == 0, "the bot shot nothing and killed nothing (%d shots, %d kills)" % [shots, kills])
	_t._expect(lives_after_waves == Game.START_LIVES, "the bot flew all three waves without a hit (lives %d)" % lives_after_waves)
	_t._expect(ships_seen > 1000, "every live ship was looked at on every tick (%d ship-ticks)" % ships_seen)
	_t._expect(exposed == Boss.PATTERN.size(), "the boss went through all its side positions (%d)" % exposed)
	_t._expect(furthest <= limit, "no ship was ever drawn past the sides: %.3f <= %.3f" % [furthest, limit])
	await _t._reset_run()


## Where the bot wants the jet `seconds` into wave `number`: in the gap of a row
## that is about to cross its height, away from a V, otherwise where it is.
func _dodge_target(number: int, seconds: float) -> float:
	var here: float = _t._player.position.x
	if number < 1:
		return here
	var crossing: float = (Playfield.TOP_Y - _t._player.position.y) / Scout.SPEED
	for formation: Dictionary in Mission.WAVES[number - 1]:
		var age := seconds - float(formation["delay"])
		if formation["kind"] == "row":
			if age >= crossing - 1.2 and age <= crossing + 0.5:
				return Mission.row_gap_x(formation, maxf(age, crossing))
		elif formation["kind"] == "v" and age >= crossing - 0.9 and age <= crossing + 1.0:
			var point := float(formation["x"])
			return 4.0 if absf(point) < 1.0 else -signf(point) * 3.0
	return _away_from_dives(here)


## Steps out of the way of a Diver that has locked on: sideways of its path, with
## room to spare, at the jet's height.
func _away_from_dives(here: float) -> float:
	for ship: Enemy in _t._game.enemies.alive():
		if not ship is Diver:
			continue
		var diver := ship as Diver
		if diver.phase != Diver.Phase.LOCK and diver.phase != Diver.Phase.DIVE:
			continue
		var line_x: float = diver.position.x + diver.dive_direction.x \
				* (diver.position.y - _t._player.position.y) / -diver.dive_direction.y
		if absf(line_x - here) < 1.6:
			return clampf(line_x + (1.8 if line_x <= here else -1.8), -JET_REACH, JET_REACH)
	return here
