class_name CheckSides
extends RefCounted
## Self-test checks for #36: every enemy ship stays inside the sides of the picture.
##
## self_test.gd is the runner; it builds this group and calls its checks from _run().
## The group reaches the runner's helpers (_expect, _ticks, _reset_run and the game
## nodes) through `_t`, so a new topic needs one file and one line in _run().
##
## Four kinds of check:
##   data     every formation and the boss fit between the sides by design, and
##            the check itself can fail (it is fed deliberately bad formations);
##   widths   the half width each ship claims is measured against what is really
##            drawn, ring and shield included, so the data check cannot be fooled;
##   levels   the waves of every level flown without a shot and without a hit, then
##            the boss: it looks at every live ship on every tick and prints the
##            furthest sideways point;
##   edges    a jet pushed against either edge cannot get past a row outside it.

## Where the jet is put when a wave starts, one after the other: the edges, between
## and the middle, so no way through depends on where the last wave ended.
const STARTS: Array[float] = [-4.6, 2.3, 4.6, 0.0, -2.3]

## The points of every mesh measured so far: mesh -> its corner points, each once.
static var _points_of := {}

var _t: Node
## The furthest the jet's centre gets from the middle.
var _jet_reach := Playfield.PLAYER_BOUNDS.end.x


func _init(runner: Node) -> void:
	_t = runner


## Every formation fits, the boss fits, and the measure is able to fail.
func check_data() -> void:
	var worst := INF
	for level in range(1, Levels.count() + 1):
		for wave: Array in Levels.waves(level):
			for formation: Dictionary in wave:
				var room := Mission.side_room(formation)
				worst = minf(worst, room)
				_t._expect(room >= 0.0, "level %d: every %s fits between the sides (room %.3f)" % [
						level, formation["kind"], room])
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
	# Inside the sides as a ship, but its aim ring pulses to 1.2 times its radius.
	var bad_diver := {"kind": "diver", "delay": 0.0, "x": 4.67}
	_t._expect(Mission.side_room(bad_diver) < 0.0,
			"a Diver whose pulsing ring passes the side is caught (%.3f)" % Mission.side_room(bad_diver))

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


## The half width of every ship, phase by phase, against the points really drawn. It
## must cover them, or a side check lets a ship out; and it must not be much wider.
func check_drawn_widths() -> void:
	await _t._reset_run()
	_t._game.lives = 1000
	_t._player.position = Vector3(-4.0, -8.0, 0.0)
	await _measure_ship("a scout", _t._game.enemies.launch_scout(Vector2(0.0, Playfield.TOP_Y)))
	await _measure_ship("a carrier", _t._game.enemies.launch_scout(Vector2(0.0, Playfield.TOP_Y), 0.0, true))
	await _measure_ship("a Diver", _t._game.enemies.launch_diver(0.0))
	await _t._reset_run()

	var boss: Boss = _t._game.boss
	boss.start()
	await _t._ticks(1)
	var drawn := furthest_drawn_x(boss.get_node("Ship"), boss.position.x)
	var shield := furthest_drawn_x(boss.get_node("Shield"), boss.position.x)
	print("SIDES drawn half width: the boss %.3f, its shield %.3f (limit uses %.3f)" % [drawn, shield, Boss.SHIELD_RADIUS])
	_t._expect(shield > 0.0 and maxf(drawn, shield) <= Boss.SHIELD_RADIUS + 0.001,
			"the boss and its shield are drawn no wider than SHIELD_RADIUS (%.3f, %.3f)" % [drawn, shield])
	await _t._reset_run()


## Watches one ship from its launch until it leaves.
func _measure_ship(what: String, ship: Enemy) -> void:
	var widest := {}  # the half width the ship claims -> the widest it was drawn meanwhile
	while ship.is_alive():
		await _t._ticks(1)
		if ship.is_alive():
			var lane := ship.get_node_or_null("LockLane") as Node3D
			var drawn := furthest_drawn_x(ship, ship.position.x, lane)
			widest[ship.half_width] = maxf(widest.get(ship.half_width, 0.0), drawn)
	for claimed: float in widest:
		print("SIDES drawn half width: %s %.3f, claims %.3f" % [what, widest[claimed], claimed])
		_t._expect(widest[claimed] <= claimed + 0.001,
				"%s is drawn no wider than it claims (%.3f <= %.3f)" % [what, widest[claimed], claimed])


## How far from `centre_x` the furthest visible point under `node` is drawn, measured
## on the meshes themselves. `skip` leaves one part out (a lane is a path, not a ship).
static func furthest_drawn_x(node: Node3D, centre_x := 0.0, skip: Node3D = null) -> float:
	var furthest := 0.0
	var parts := node.find_children("*", "MeshInstance3D", true, false)
	parts.append(node)
	for part: Node in parts:
		var shown := part as MeshInstance3D
		if shown == null or shown == skip or (skip != null and skip.is_ancestor_of(shown)) or not shown.is_visible_in_tree():
			continue
		for point: Vector3 in _mesh_points(shown.mesh):
			furthest = maxf(furthest, absf((shown.global_transform * point).x - centre_x))
	return furthest


static func _mesh_points(mesh: Mesh) -> Array:
	if not _points_of.has(mesh):
		var once := {}
		for point in mesh.get_faces():
			once[point] = true
		_points_of[mesh] = once.keys()
	return _points_of[mesh]


## The end scouts of a row sway between 4.1 and 4.9, so a jet at the edge (4.6)
## is always touching one of them: the gap is the only way through.
func _check_row_ends(formation: Dictionary) -> void:
	var touch_distance: float = Scout.RADIUS + _t._player_radius_for_tests()
	var worst := 0.0
	for step in 48:
		var seconds := float(step) / 48.0 * Scout.SWAY_PERIOD
		for side in [-1.0, 1.0]:
			var end_x := float(side) * Mission.row_slot_x(Mission.ROW_SLOTS - 1) \
					+ Scout.sway_offset(float(formation["sway"]) * Mission.ROW_SWAY, seconds)
			worst = maxf(worst, absf(float(side) * _jet_reach - end_x))
	_t._expect(worst <= touch_distance,
			"a jet at either edge always touches an end scout of the row (%.2f <= %.2f)" % [worst, touch_distance])


## A real row against a jet parked at each edge: it cannot slip past outside.
func check_edges() -> void:
	var formation: Dictionary = Levels.waves(1)[1][0]
	for edge in [-_jet_reach, _jet_reach]:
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


## Flies the waves of every level without a shot and without a roll, and looks at
## every live ship on every tick. The jet starts every wave from another place.
func check_levels_unarmed() -> void:
	var furthest := 0.0
	var furthest_name := ""
	var ships_seen := 0
	for level in range(1, Levels.count() + 1):
		await _t._reset_run()
		_t._game.skip_to_level(level)
		_t._game.set_spawning(true)
		var pilot := AutoPilot.new(_t._game, _t._player)
		var hits := PackedStringArray()
		var lives := Game.START_LIVES
		var wave := 0
		var ticks := 0
		while _t._game.mission.phase != Mission.Phase.BOSS and not _t._game.is_over() and ticks < 6000:
			if _t._game.mission.wave != wave:
				wave = _t._game.mission.wave
				_t._player.position.x = STARTS[(level + wave) % STARTS.size()]
			pilot.fly()
			await _t._ticks(1)
			ticks += 1
			if _t._game.lives < lives:
				lives = _t._game.lives
				hits.append("wave %d at %.1f s" % [_t._game.mission.wave, _t._game.mission._wave_time])
			for ship in _t._game.enemies.alive():
				ships_seen += 1
				var edge: float = absf(ship.position.x) + ship.half_width
				if edge > furthest:
					furthest = edge
					furthest_name = "%s at y %.1f" % [ship.name, ship.position.y]
		print("LEVEL %d flown unarmed in %.0f s, hits: %s" % [level, ticks / 60.0, hits])
		_t._expect(_t._game.guns.shots_fired == 0 and _t._game.kills == 0 and _t._game.ships_skipped == 0,
				"level %d: the pilot shot nothing and every ship came" % level)
		_t._expect(hits.is_empty() and _t._game.mission.phase == Mission.Phase.BOSS,
				"level %d: there is a way through every wave without a shot or a roll (hits: %s)" % [level, hits])
	_t._expect(ships_seen > 5000, "every live ship was looked at on every tick (%d ship-ticks)" % ships_seen)

	# The boss goes through its three side positions with its shield up and down; they
	# are the same in every level.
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
	var limit := Playfield.HALF_VIEW_X - Playfield.SIDE_MARGIN
	print("SIDES furthest drawn point reached in every level: %.3f of %.3f (%s, %d ship-ticks)" % [
			furthest, Playfield.HALF_VIEW_X, furthest_name, ships_seen])
	_t._expect(exposed == Boss.PATTERN.size(), "the boss went through all its side positions (%d)" % exposed)
	_t._expect(furthest <= limit, "no ship was ever drawn past the sides: %.3f <= %.3f" % [furthest, limit])
	await _t._reset_run()
