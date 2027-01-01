class_name CheckStormBosses
extends RefCounted
## Self-test checks for the Storm Run's two bosses (#80): the Breakwater, whose three
## walls each leave one open column and whose green lane follows the wall that reaches
## the jet next, and the Tempest, whose strike zones are marked by rails and which,
## below half health, alternates those strikes with a radial volley that has two marked
## openings. What is measured: every phase and how long it lasts, that the warning comes
## at least 1.2 s before the first pulse and shows where the danger will be, that a jet
## that keeps to the marks is never hit (at the lowest, the starting and a high height,
## with the slowest loaner), that a jet that stands still is hit, the half-health
## threshold (exactly half is not below half; the second half is entered once), that
## nothing is left in the air when a boss falls or the jet is shot down, that one kill is
## one step on, and that no boss of the Storm Run is written down as an encounter. The five campaign bosses
## are checked where they always were (check_variety.gd, check_boss_show.gd). The fights
## are watched tick by tick by _watch(). self_test.gd is the runner; see check_sides.gd.

const TICK := 1.0 / 60.0
## The most ticks one watched fight may take.
const LIMIT := 60 * 150
## How far outside a marked danger the jet's middle is kept: its own radius and a little.
const ROOM := 0.32
## The heights the lane is followed at: the lowest the jet can fly, where it starts, and
## a high one that is still clear of the boss's body.
const HEIGHTS: Array[float] = [-8.7, -6.0, 2.5]
## How far apart the checks allow two lengths of time to be, in ticks.
const SLACK := 2
## The shortest warning a player is owed: seconds between the mark appearing and the
## first pulse. Written out, not taken from Boss, so shortening the warning fails here.
const MIN_WARNING := 1.2

var _t: Node
var _game: Game
var _player: Player
var _hud: Hud
var _boss: Boss
var _practice: PracticeScreen
## Health to set when a phase begins, for _tweak(): Vector2i(cycle, phase) -> health.
var _health_at := {}


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_hud = runner._hud
	_boss = runner._game.boss
	_practice = runner._main.get_node("Overlay/Practice")


func _expect(passed: bool, label: String) -> void:
	_t._expect(passed, label)


# Getting to a fight.

## A Storm Run that is at the boss of `stage` at once, in `loaner`. `protect` makes the
## jet immune for the whole fight, for the checks that are about something else.
func _begin(loaner: String, stage: int, protect := false) -> void:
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
	_game.skip_to_wave(_game.mission.waves.size() + 1)
	await _t._ticks(1)
	if protect:
		_game._protection = 600.0


# Flying the jet.

## Moves the jet `to` for one tick, at `effort` of its top speed: the speed of a person
## who does not quite push the stick all the way.
func _move_to(to: float, effort := 0.8) -> void:
	var bounds := Playfield.PLAYER_BOUNDS
	_player.position.x = move_toward(_player.position.x, clampf(to, bounds.position.x, bounds.end.x),
			_player.top_speed * effort * TICK)


## Keeps the jet in the green lane: the open column of the wall that reaches it next.
func _follow_lane() -> void:
	var x := _boss.safe_x()
	if not is_nan(x):
		_move_to(x)


## Keeps the jet clear of what the Tempest marks: outside the rails of a strike, on one
## of the two marked lines of a radial volley.
func _follow_marks() -> void:
	if _boss.attack == "strike" and not _boss._zones.is_empty():
		_move_to(_clear_of_zones())
	elif _boss.attack == "radial" and _boss._gap_two >= 0:
		_move_to(_on_lane_line())


## The nearest place, sideways, that is outside every zone by ROOM.
func _clear_of_zones() -> float:
	var here := _player.position.x
	var bounds := Playfield.PLAYER_BOUNDS
	var zones: Array[Vector2] = _boss._zones
	var candidates: Array[float] = [here]
	for zone in zones:
		candidates.append(zone.x - ROOM)
		candidates.append(zone.y + ROOM)
	var best := here
	var nearest := INF
	for x: float in candidates:
		if x < bounds.position.x or x > bounds.end.x:
			continue
		var clear := true
		for zone in zones:
			if x > zone.x - ROOM and x < zone.y + ROOM:
				clear = false
		if clear and absf(x - here) < nearest:
			best = x
			nearest = absf(x - here)
	return best


## The nearer of the two marked lines of a radial volley, at the height of the jet.
func _on_lane_line() -> float:
	var here := _player.position.x
	var best := here
	var nearest := INF
	for slot: int in [_boss.gap_slot(), _boss._gap_two]:
		var x := _boss.lane_x(slot, _player.position.y)
		if absf(x) <= Playfield.PLAYER_BOUNDS.end.x and absf(x - here) < nearest:
			best = x
			nearest = absf(x - here)
	return best


func _tweak(cycle: int, phase: int) -> void:
	var key := Vector2i(cycle, phase)
	if _health_at.has(key):
		_boss.health = int(_health_at[key])


# Watching a fight.

## One fight, tick by tick, until `cycles` cycles are over (the next begins with its
## guard). `steer` flies the jet before every tick and `tweak` is called with
## (cycle, phase) as a phase begins. Returns a row for each cycle: when each phase began
## (in ticks from the start), what the warning said, every pulse as Vector3(x, y, ticks
## since the warning began) when it first showed, and what the lane and rails showed.
func _watch(cycles: int, steer := Callable(), tweak := Callable()) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var row := {}
	var count := _boss._pulses.size()
	var seen: Array[bool] = []
	var lowest: Array[float] = []
	for i in count:
		seen.append(false)
		lowest.append(0.0)
	var origin := Engine.get_physics_frames()
	var phase := Boss.Phase.OFF
	var warned := 0
	var ticks := 0
	while _game.state == Game.State.PLAYING and _boss.is_active() and ticks < LIMIT:
		if steer.is_valid():
			steer.call()
		await _t._ticks(1)
		ticks += 1
		var frame := Engine.get_physics_frames() - origin
		if _boss.phase != phase:
			phase = _boss.phase
			if phase == Boss.Phase.GUARD:
				if not row.is_empty():
					row["end"] = frame
					rows.append(row)
				if _boss._cycle >= cycles:
					row = {}
					break
				row = {"cycle": _boss._cycle, "frames": {}, "lives": _game.lives, "fresh": [], "stray": 0,
						"safe": [], "safe_gone": false, "lane_ticks": 0, "lane_off": 0, "lanes": 0,
						"rails_most": 0, "rails": [], "lane_angles": [], "peak": 0, "near": -1}
			if not row.is_empty():
				var began: Dictionary = row["frames"]
				began[phase] = frame
				if phase == Boss.Phase.WARNING:
					warned = frame
					row["attack"] = _boss.attack
					row["warning"] = _boss.warning_text()
					row["live"] = _boss.active_pulses().size()
					row["zones"] = _boss._zones.duplicate()
					row["gaps"] = [_boss._gap_slot, _boss._gap_two]
					row["entries"] = _boss.phase_two_entries
					row["second"] = _boss.second_phase
				elif phase == Boss.Phase.EXPOSED:
					row["near"] = _pulses_near_hull()
				if tweak.is_valid():
					tweak.call(int(row["cycle"]), int(phase))
		for i in count:
			var pulse: Node3D = _boss._pulses[i]
			var y := pulse.position.y
			if pulse.visible and (not seen[i] or y > lowest[i] + 0.001) and not row.is_empty():
				var fresh: Array = row["fresh"]
				fresh.append(Vector3(pulse.position.x, y, frame - warned))
				if phase != Boss.Phase.FAN:
					row["stray"] = int(row["stray"]) + 1
			seen[i] = pulse.visible
			lowest[i] = y
		if not row.is_empty():
			row["peak"] = maxi(int(row["peak"]), _boss.active_pulses().size())
			if phase == Boss.Phase.WARNING or phase == Boss.Phase.FAN or phase == Boss.Phase.EXPOSED:
				_note_marks(row, phase)
	if not row.is_empty() and not row.has("end"):
		row["end"] = -1
		rows.append(row)
	return rows


## How many flying pulses are about the boss's body.
func _pulses_near_hull() -> int:
	var near := 0
	var body := Vector2(_boss.position.x, _boss.position.y)
	for pulse in _boss.active_pulses():
		if Vector2(pulse.position.x, pulse.position.y).distance_to(body) < Boss.RADIUS + Boss.PULSE_RADIUS + 0.2:
			near += 1
	return near


## What the lane and the rails show on this tick.
func _note_marks(row: Dictionary, phase: Boss.Phase) -> void:
	var lane: MeshInstance3D = _boss._lane
	var other: MeshInstance3D = _boss._lane_two
	var safe := _boss.safe_x()
	if _boss.kind == "breakwater":
		var wanted: Array = row["safe"]
		if not is_nan(safe) and (wanted.is_empty() or absf(float(wanted[-1]) - safe) > 0.001):
			wanted.append(safe)
		if is_nan(safe) and phase == Boss.Phase.EXPOSED:
			row["safe_gone"] = true
		# The green lane that is drawn is where the jet is told to go.
		if lane.visible and (is_nan(safe) or absf(lane.global_position.x - safe) > 0.001):
			row["lane_off"] = int(row["lane_off"]) + 1
	if lane.visible:
		row["lane_ticks"] = int(row["lane_ticks"]) + 1
	var shown := int(lane.visible) + (int(other.visible) if other != null else 0)
	row["lanes"] = maxi(int(row["lanes"]), shown)
	if shown == 2:
		row["lane_angles"] = [lane.global_rotation.z, other.global_rotation.z]
	var marked: Array[float] = []
	for rail in _boss._rails:
		if rail.visible:
			marked.append(rail.global_position.x)
	marked.sort()
	row["rails_most"] = maxi(int(row["rails_most"]), marked.size())
	if not marked.is_empty():
		row["rails"] = marked


## How long each phase of a row lasted: guard, warning, attack, opening.
func _lengths(row: Dictionary) -> Array[int]:
	var began: Dictionary = row["frames"]
	var marks: Array[int] = [int(began.get(Boss.Phase.GUARD, -1)), int(began.get(Boss.Phase.WARNING, -1)),
			int(began.get(Boss.Phase.FAN, -1)), int(began.get(Boss.Phase.EXPOSED, -1)), int(row.get("end", -1))]
	var lengths: Array[int] = []
	for i in 4:
		lengths.append(marks[i + 1] - marks[i])
	return lengths


func _close(got: Array[int], wanted: Array[int]) -> bool:
	for i in wanted.size():
		if absi(got[i] - wanted[i]) > SLACK:
			return false
	return true


func _ticks_of(seconds: float) -> int:
	return roundi(seconds / TICK)


## The pulses of a row as Vector3(x, y, ticks since the warning began).
func _fresh(row: Dictionary) -> Array[Vector3]:
	var found: Array[Vector3] = []
	for pulse: Vector3 in row["fresh"]:
		found.append(pulse)
	return found


# The checks.

## What the two bosses are, and that the campaign's five are still the campaign's.
func check_setup() -> void:
	var kinds: Array[String] = []
	for level in range(1, Levels.count() + 1):
		kinds.append(Levels.boss(level)["kind"])
	_expect(Levels.count() == 5 and kinds == ["eye", "lancer", "fan", "sentinel", "crown"],
			"the campaign still has its five bosses %s" % [kinds])
	_expect(StormRun.STAGES == 2 and StormRun.boss(1)["kind"] == "breakwater" and StormRun.boss(2)["kind"] == "tempest",
			"the Storm Run ends its first stage with the Breakwater and its second with the Tempest")
	_expect(Boss.NAMES["breakwater"] == "BREAKWATER" and Boss.NAMES["tempest"] == "TEMPEST" and Boss.NAMES.size() == 7
			and not kinds.has("breakwater") and not kinds.has("tempest"),
			"they have names of their own and the campaign does not meet them")
	_expect(int(StormRun.boss(2)["health"]) % 2 == 0 and Boss.STORM_HULL_COLOURS["breakwater"] != Boss.STORM_HULL_COLOURS["tempest"],
			"the Tempest's half health is a whole number, and the two hulls are not alike")

	# What the attacks ask of a jet: a wall's pulses appear above everything it can reach.
	var bounds := Playfield.PLAYER_BOUNDS
	var radius: float = _t._player_radius_for_tests()
	_expect(Boss.WALL_ORIGIN_Y - Boss.PULSE_RADIUS > bounds.end.y + radius,
			"a wall appears above the highest the jet can fly, so nothing starts on it")
	var columns_reachable := absf(Boss.wall_column_x(0)) <= bounds.end.x and absf(Boss.wall_column_x(Boss.WALL_COLUMNS - 1)) <= bounds.end.x
	var shifts: Array[int] = []
	for gaps: Array in Boss.WALL_GAPS:
		for i in gaps.size() - 1:
			shifts.append(absi(int(gaps[i + 1]) - int(gaps[i])))
	var slowest: float = float(Loaners.TABLE[Loaners.BASTION]["speed"]) * Player.SPEED
	var least_time := Boss.WALL_VOLLEY_GAP - (Boss.WALL_COLUMNS - 1) * Boss.WALL_STEP
	_expect(columns_reachable and shifts.min() >= 2 and shifts.max() <= 4
			and shifts.max() * Boss.WALL_SPACING / slowest < least_time,
			"the open column moves 2 to 4 columns each wall, which the slowest jet crosses in %.2f s of the %.2f s it has (%s)"
			% [shifts.max() * Boss.WALL_SPACING / slowest, least_time, shifts])
	var zones_fit := true
	for pair in Boss.STRIKE_PAIRS:
		var between := (pair.y - Boss.STRIKE_HALF) - (pair.x + Boss.STRIKE_HALF)
		zones_fit = zones_fit and between >= 2.0 and pair.x - Boss.STRIKE_HALF >= bounds.position.x - 0.6 \
				and pair.y + Boss.STRIKE_HALF <= bounds.end.x + 0.6
	_expect(zones_fit, "each pair of strike zones leaves a stretch between them that is wider than the jet")
	var lines_fit := true
	var middle := (Boss.RADIAL_SLOTS - 1) / 2.0
	for gaps: Array in Boss.RADIAL_GAPS:
		for slot: int in gaps:
			var line := (Boss.HOME_Y - Game.PLAYER_START.y) * tan((slot - middle) * Boss.RADIAL_STEP)
			lines_fit = lines_fit and absf(line) <= bounds.end.x and slot != int(middle)
	_expect(lines_fit, "both openings of every radial volley lie inside the width the jet can reach")
	_expect(Boss.RADIAL_SLOTS - 2 <= Boss.PULSE_POOL_SIZE and 18 <= Boss.PULSE_POOL_SIZE,
			"a volley and a strike both fit the pool of %d pulses" % Boss.PULSE_POOL_SIZE)


## What each boss shows: its own hull, a whole entrance, its warning, its opening, and
## its health. The shield holds until the opening.
func check_cues() -> void:
	var hulls: Array[String] = ["lancer", "fan", "sentinel", "crown", "breakwater", "tempest"]
	for stage: int in [1, 2]:
		await _begin(Loaners.BASTION, stage, true)
		var kind := "breakwater" if stage == 1 else "tempest"
		var named := _boss.title()
		_expect(_boss.kind == kind and named == kind.to_upper() and _boss.phase == Boss.Phase.ENTER
				and _boss.max_health == int(StormRun.boss(stage)["health"]) and _boss.health == _boss.max_health,
				"stage %d meets %s with its health full (%d)" % [stage, named, _boss.health])
		var own_hull_only := true
		for hull in hulls:
			own_hull_only = own_hull_only and (_boss.get_node("Ship/Hull_%s" % hull) as Node3D).visible == (hull == kind)
		_expect(own_hull_only, "%s wears its own hull and no other" % named)
		var widest := 0.0
		while _boss.phase == Boss.Phase.ENTER:
			widest = maxf(widest, CheckSides.furthest_drawn_x(_boss.get_node("Ship"), _boss.position.x))
			await _t._ticks(1)
		_expect(widest <= Boss.SHIELD_RADIUS, "%s stays inside its shield while it unfolds (%.2f)" % [named, widest])
		await _t._settle()
		_expect(_hud.is_boss_bar_shown() and is_equal_approx(_hud._boss_fill.size.x, Hud.BOSS_BAR_SIZE.x)
				and _hud.is_half_mark_shown() == (kind == "tempest"),
				"%s has a full health bar, with a mark at half only for the Tempest" % named)
		for phase: Boss.Phase in [Boss.Phase.GUARD, Boss.Phase.WARNING, Boss.Phase.FAN]:
			await _t._until_phase(phase)
			_expect(_boss.take_hit(1, _boss.position.x) == Boss.Hit.SHIELD and _boss.health == _boss.max_health,
					"%s is shielded in %s" % [named, Boss.Phase.keys()[phase]])
			if phase == Boss.Phase.WARNING:
				await _t._settle()
				var wanted := "WARNING: WALL" if stage == 1 else "WARNING: STRIKE"
				_expect(_hud.alert_text() == _boss.warning_text() and _hud.alert_text() == wanted,
						"%s warns (%s)" % [named, _hud.alert_text()])
				_expect(_boss.active_pulses().is_empty(), "and nothing has been fired at the warning")
		await _t._until_phase(Boss.Phase.EXPOSED)
		await _t._settle()
		_expect(_hud.alert_text() == _boss.open_text() and not _boss._shield.visible and _boss._pupil.visible,
				"%s calls its opening: the shield is down and the eye is open" % named)
		_expect(_boss.take_hit(1, _boss.position.x) == Boss.Hit.DAMAGE and _boss.health == _boss.max_health - 1,
				"%s takes damage in the opening" % named)
		await _t._settle()
		_expect(is_equal_approx(_hud._boss_fill.size.x, Hud.BOSS_BAR_SIZE.x * _boss.health_fraction())
				and _boss.health_fraction() < 1.0,
				"and the bar is %d of %d" % [_boss.health, _boss.max_health])


## The Breakwater, four cycles as it is, with a jet that follows the green lane.
func check_breakwater() -> void:
	await _begin(Loaners.BASTION, 1)
	# A boss with hardly any health left still fights the same: there is no second half.
	_health_at = {Vector2i(0, Boss.Phase.EXPOSED): 5}
	var rows := await _watch(4, _follow_lane, _tweak)
	_health_at = {}
	_expect(rows.size() == 4 and _game.lives == Game.START_LIVES and _boss.pulses_skipped == 0,
			"four cycles of the Breakwater are flown in the lane without a hit (%d rows, lives %d)" % [rows.size(), _game.lives])
	_expect(not _boss.second_phase and _boss.phase_two_entries == 0 and _boss.health == 5,
			"it has no second half, however little health it has")
	for row in rows:
		var c: int = row["cycle"]
		var fresh := _fresh(row)
		var label := "Breakwater cycle %d" % c
		_expect(row["attack"] == "wall" and row["warning"] == "WARNING: WALL" and int(row["live"]) == 0,
				"%s: a wall is marked as a wall, in a clear sky" % label)
		_expect(_close(_lengths(row), [_ticks_of(_boss.guard_time), _ticks_of(Boss.WARNING_TIME),
				_ticks_of(Boss.WALL_TIME), _ticks_of(_boss.exposed_time)]),
				"%s: guard, warning, wall and opening last %s ticks" % [label, _lengths(row)])
		_expect(fresh.size() == 3 * (Boss.WALL_COLUMNS - 1) and int(row["stray"]) == 0 and not fresh.is_empty()
				and fresh[0].z >= _ticks_of(MIN_WARNING) - SLACK,
				"%s: 27 pulses, none before the warning is over (first after %d ticks), none outside the attack"
				% [label, fresh[0].z if not fresh.is_empty() else -1])
		var walls: Array[Array] = [[], [], []]
		for pulse in fresh:
			var wall := clampi(floori((pulse.z / 60.0 - Boss.WARNING_TIME) / Boss.WALL_VOLLEY_GAP + 0.05), 0, 2)
			walls[wall].append(pulse)
		var gaps: Array = Boss.WALL_GAPS[c % Boss.WALL_GAPS.size()]
		var wanted_lane: Array[float] = []
		for wall in 3:
			var column_of: Array[int] = []
			var on_column := true
			var moved := 0.0
			var late := 0.0
			for pulse: Vector3 in walls[wall]:
				column_of.append(roundi(pulse.x + (Boss.WALL_COLUMNS - 1) / 2.0))
				on_column = on_column and absf(pulse.x + (Boss.WALL_COLUMNS - 1) / 2.0 - column_of[-1]) < 0.001
			# Which way the sweep went: later pulses are further along it.
			var mean_x := 0.0
			var mean_t := 0.0
			for pulse: Vector3 in walls[wall]:
				mean_x += pulse.x / maxf(walls[wall].size(), 1)
				mean_t += pulse.z / maxf(walls[wall].size(), 1)
			for pulse: Vector3 in walls[wall]:
				moved += (pulse.x - mean_x) * (pulse.z - mean_t)
				late += absf(pulse.z - mean_t)
			var from_left := (wall + c) % 2 == 0
			var every := true
			for column in Boss.WALL_COLUMNS:
				every = every and (column_of.has(column) == (column != int(gaps[wall])))
			_expect(walls[wall].size() == Boss.WALL_COLUMNS - 1 and on_column and every,
					"%s, wall %d: a pulse in every column but the open one (column %d)" % [label, wall + 1, int(gaps[wall])])
			_expect(late > 0.0 and (moved > 0.0) == from_left and walls[wall].size() > 1,
					"%s, wall %d is swept from the %s" % [label, wall + 1, "left" if from_left else "right"])
			wanted_lane.append(Boss.wall_column_x(int(gaps[wall])))
		var lane_sequence: Array[float] = []
		for x: float in row["safe"]:
			lane_sequence.append(x)
		var lane_right := lane_sequence.size() == wanted_lane.size()
		if lane_right:
			for i in wanted_lane.size():
				lane_right = lane_right and absf(lane_sequence[i] - wanted_lane[i]) < 0.001
		_expect(lane_right and int(row["lane_off"]) == 0 and int(row["lane_ticks"]) > 60 and bool(row["safe_gone"]),
				"%s: the lane shows the open columns in turn %s, is drawn where it says, and goes out when the last wall has passed"
				% [label, lane_sequence])
		_expect(int(row["near"]) == 0 and int(row["rails_most"]) == 0 and int(row["lanes"]) == 1 and int(row["peak"]) <= Boss.PULSE_POOL_SIZE,
				"%s: nothing is at the boss when it opens (%d near), no rails, %d pulses at most" % [label, int(row["near"]), int(row["peak"])])


## The lane is followed at every height the jet flies at. The lane moves on when a wall
## has passed the jet, wherever it is, not when it has passed one fixed height.
func check_lane_heights() -> void:
	for y in HEIGHTS:
		await _begin(Loaners.BASTION, 1)
		_player.place(Vector3(0.0, y, 0.0))
		var rows := await _watch(2, _follow_lane)
		_expect(rows.size() == 2 and _game.lives == Game.START_LIVES and _boss.pulses_skipped == 0,
				"a jet at height %.1f that follows the lane is never hit in two cycles (lives %d, %d cycles)"
				% [y, _game.lives, rows.size()])


## The Tempest over eight cycles: three strikes, and below half health a radial volley in
## every other cycle. Exactly half health is not below half.
func check_tempest() -> void:
	await _begin(Loaners.BASTION, 2)
	# At exactly half the strikes go on for the cycle after; one less and the cycle after
	# that is a radial volley. Healing later does not take it back to its first half.
	_health_at = {Vector2i(0, Boss.Phase.EXPOSED): 33, Vector2i(1, Boss.Phase.EXPOSED): 32,
			Vector2i(3, Boss.Phase.EXPOSED): 66}
	var rows := await _watch(8, _follow_marks, _tweak)
	_health_at = {}
	var order: Array[String] = []
	for row in rows:
		order.append(String(row.get("attack", "")))
	_expect(rows.size() == 8 and _game.lives == Game.START_LIVES and _boss.pulses_skipped == 0,
			"eight cycles of the Tempest are flown on the marks without a hit (%d rows, lives %d)" % [rows.size(), _game.lives])
	_expect(order == _expected_order(),
			"the Tempest strikes, goes over at below half health, and then alternates: %s" % [order])
	_expect(_boss.phase_two_entries == 1 and _boss.second_phase and _boss.health == 66,
			"it went over to its second half once, and healing does not take it back (entries %d)" % _boss.phase_two_entries)
	var entries: Array[int] = []
	for row in rows:
		entries.append(int(row["entries"]))
	_expect(entries == [0, 0, 1, 1, 1, 1, 1, 1],
			"exactly half health keeps it in its first half for the cycle after, and one less does not (%s)" % [entries])
	var strike_turns: Array[int] = [0, 1, -1, 0, -1, 1, -1, 2]
	var radial_turns: Array[int] = [-1, -1, 0, -1, 1, -1, 2, -1]
	for i in rows.size():
		var row: Dictionary = rows[i]
		var label := "Tempest cycle %d (%s)" % [i, row["attack"]]
		var fresh := _fresh(row)
		var strike: bool = row["attack"] == "strike"
		_expect(row["warning"] == ("WARNING: STRIKE" if strike else "WARNING: RADIAL") and int(row["live"]) == 0
				and int(row["stray"]) == 0 and int(row["near"]) == 0,
				"%s: named by its warning, in a clear sky, fired only in the attack, clear of the boss when it opens" % label)
		_expect(_close(_lengths(row), [_ticks_of(_boss.guard_time), _ticks_of(Boss.WARNING_TIME),
				_ticks_of(Boss.STRIKE_TIME if strike else Boss.FAN_TIME), _ticks_of(_boss.exposed_time)]),
				"%s: guard, warning, attack and opening last %s ticks" % [label, _lengths(row)])
		_expect(not fresh.is_empty() and fresh[0].z >= _ticks_of(MIN_WARNING) - SLACK,
				"%s: the first pulse is fired %d ticks after the warning began" % [label, fresh[0].z if not fresh.is_empty() else -1])
		if strike:
			_check_strike(row, fresh, Boss.STRIKE_PAIRS[strike_turns[i]], label)
		else:
			_check_radial(row, fresh, Boss.RADIAL_GAPS[radial_turns[i]], label)


func _expected_order() -> Array[String]:
	var order: Array[String] = ["strike", "strike", "radial", "strike", "radial", "strike", "radial", "strike"]
	return order


## A strike: two zones marked by four rails, three rows of three pulses abreast in each.
func _check_strike(row: Dictionary, fresh: Array[Vector3], pair: Vector2, label: String) -> void:
	var zones: Array[Vector2] = []
	var edges: Array[float] = []
	for centre: float in [pair.x, pair.y]:
		zones.append(Vector2(centre - Boss.STRIKE_HALF, centre + Boss.STRIKE_HALF))
		edges.append(centre - Boss.STRIKE_HALF)
		edges.append(centre + Boss.STRIKE_HALF)
	var marked: Array[float] = []
	for x: float in row["rails"]:
		marked.append(x)
	var rails_right := marked.size() == 4 and int(row["rails_most"]) == 4
	if rails_right:
		for i in 4:
			rails_right = rails_right and absf(marked[i] - edges[i]) < 0.001
	var zones_right: bool = row["zones"] == zones
	_expect(rails_right and zones_right and int(row["lanes"]) == 0,
			"%s: four rails mark the two zones %s, and no lane is drawn" % [label, [pair]])
	var rows_of: Array[Array] = [[], [], []]
	for pulse in fresh:
		rows_of[clampi(roundi((pulse.z / 60.0 - Boss.WARNING_TIME) / Boss.STRIKE_STEP), 0, 2)].append(pulse)
	var inside := true
	for pulse in fresh:
		var in_a_zone := false
		for zone in zones:
			in_a_zone = in_a_zone or (pulse.x >= zone.x and pulse.x <= zone.y)
		inside = inside and in_a_zone
	_expect(fresh.size() == 18 and rows_of[0].size() == 6 and rows_of[1].size() == 6 and rows_of[2].size() == 6 and inside,
			"%s: three rows of six pulses, every one inside a marked zone" % label)


## A radial volley: every slot but two, and a lane drawn down each of the two.
func _check_radial(row: Dictionary, fresh: Array[Vector3], gaps: Array, label: String) -> void:
	var slots: Array[int] = []
	var aimed := true
	var middle := (Boss.RADIAL_SLOTS - 1) / 2.0
	for pulse in fresh:
		# A pulse is seen one tick after it leaves, a tenth of a unit from the middle of the boss.
		var degrees := rad_to_deg(atan2(pulse.x - _boss.position.x, -(pulse.y - Boss.HOME_Y)))
		var slot := roundi(degrees / rad_to_deg(Boss.RADIAL_STEP) + middle)
		slots.append(slot)
		aimed = aimed and absf(degrees - (slot - middle) * rad_to_deg(Boss.RADIAL_STEP)) < 1.0 \
				and absf(pulse.z - fresh[0].z) <= 1.0
	slots.sort()
	var wanted: Array[int] = []
	for slot in Boss.RADIAL_SLOTS:
		if slot not in gaps:
			wanted.append(slot)
	_expect(fresh.size() == wanted.size() and slots == wanted and aimed,
			"%s: %d pulses, all at once, in every slot but %s" % [label, fresh.size(), gaps])
	var angles: Array[float] = []
	for angle: float in row["lane_angles"]:
		angles.append(angle)
	var lanes_right := angles.size() == 2 and int(row["lanes"]) == 2
	if lanes_right:
		for i in 2:
			lanes_right = lanes_right and absf(angles[i] - (int(gaps[i]) - middle) * Boss.RADIAL_STEP) < 0.001
	_expect(lanes_right and int(row["rails_most"]) == 0,
			"%s: a lane is drawn down each opening, and no rails" % label)


## The same fight, flown by the pilot of the checks, which looks only at what the screen
## shows. Returns what happened.
func _fight(loaner: String, stage: int, start: Vector2, health: int, cycles: int) -> Dictionary:
	await _begin(loaner, stage)
	if health > 0:
		_boss.health = health
	_player.place(Vector3(start.x, start.y, 0.0))
	var pilot := AutoPilot.new(_game, _player)
	var rows := await _watch(cycles, func() -> void: pilot.fly())
	return {"rows": rows, "lives": _game.lives, "skipped": _boss.pulses_skipped, "second": _boss.second_phase}


## A jet that looks at what is in the sky and flies round it gets through, with the
## slowest loaner and from the corners.
func check_dodge() -> void:
	var cases: Array[Array] = [
		[Loaners.BASTION, 1, Vector2(-4.6, -7.5), 0, 3],
		[Loaners.BASTION, 2, Vector2(4.6, -4.0), 0, 3],
		[Loaners.BASTION, 2, Vector2(-4.6, -7.5), 32, 4],
		[Loaners.DART, 1, Vector2(4.6, -4.0), 0, 2],
		[Loaners.DART, 2, Vector2(0.0, -6.0), 32, 4],
	]
	for row: Array in cases:
		var fight := await _fight(row[0], row[1], row[2], row[3], row[4])
		var at: Vector2 = row[2]
		var rows: Array = fight["rows"]
		_expect(rows.size() == int(row[4]) and fight["lives"] == Game.START_LIVES and fight["skipped"] == 0
				and (int(row[3]) == 0 or fight["second"]),
				"a %s jet from (%.1f, %.1f) flies %d cycles of stage %d %s without a hit (lives %d)"
				% [row[0], at.x, at.y, row[4], row[1], "in its second half" if int(row[3]) > 0 else "", fight["lives"]])


## A jet that never moves is hit, and the same fight is the same every time.
func check_threat() -> void:
	var cases: Array[Array] = [
		["the Breakwater", 1, -2.0, 0, 2],
		["a Tempest strike", 2, 1.6, 0, 1],
		["a Tempest radial volley", 2, 0.0, 32, 1],
	]
	for row: Array in cases:
		var traces: Array[String] = []
		var lives := 0
		for run in 2:
			await _begin(Loaners.BASTION, row[1])
			if int(row[3]) > 0:
				_boss.health = int(row[3])
			_player.place(Vector3(float(row[2]), -6.0, 0.0))
			var rows := await _watch(int(row[4]))
			traces.append(str(rows))
			lives = _game.lives
		_expect(lives < Game.START_LIVES and traces[0] == traces[1],
				"%s hits a jet that stays at x %.1f (lives %d) and does the same both times" % [row[0], row[2], lives])


## The end of a fight: a defeat takes everything out of the sky at once, one kill moves
## the run on once, and the last boss ends the run.
func check_defeat() -> void:
	var defeats := [0]
	var cleared: Array[int] = []
	var on_defeat := func() -> void: defeats[0] += 1
	var on_cleared := func(stage: int) -> void: cleared.append(stage)
	await _begin(Loaners.DART, 1, true)
	_boss.defeated.connect(on_defeat)
	_game.storm_stage_cleared.connect(on_cleared)
	await _t._until_phase(Boss.Phase.EXPOSED)
	await _t._ticks(2)
	var in_air := _boss.active_pulses().size()
	_boss.health = 1
	var at := Vector2(_boss.position.x, _boss.position.y)
	# Two shots in the same tick: still one kill.
	_game._hit_boss(1, at)
	_game._hit_boss(1, at)
	_expect(in_air > 0 and _boss.active_pulses().is_empty() and _boss.phase == Boss.Phase.DEFEATED
			and defeats[0] == 1 and cleared == [1] and _game.state == Game.State.PLAYING and _game._break_left > 0.0,
			"the Breakwater falls with %d pulses in the air: they are gone at once, and the stage is cleared once" % in_air)
	_boss.take_hit(1, at.x)
	await _t._ticks(int((StormRun.STAGE_BREAK + 0.2) * 60.0))
	_expect(defeats[0] == 1 and cleared == [1] and _game.storm_stage == 2 and _game.state == Game.State.PLAYING
			and _boss.kind == "tempest" and _boss.max_health == int(StormRun.boss(2)["health"]),
			"after the calm the second stage begins, with the Tempest (%s)" % [_boss.kind])
	_game.skip_to_wave(_game.mission.waves.size() + 1)
	await _t._ticks(1)
	_expect(_boss.phase == Boss.Phase.ENTER and _boss.health == _boss.max_health and _boss.phase_two_entries == 0
			and not _boss.second_phase and _boss.attack == "" and _boss.active_pulses().is_empty(),
			"the Tempest starts with all its health and in its first half, whatever the Breakwater was")
	# The Tempest falls in a radial volley's opening, with the volley still in the air.
	_boss.health = _boss.max_health / 2 - 1
	_game._protection = 600.0
	await _t._until_phase(Boss.Phase.EXPOSED)
	await _t._ticks(2)
	in_air = _boss.active_pulses().size()
	_expect(_boss.attack == "radial" and in_air > 0, "the Tempest's first cycle below half health is a radial volley (%d in the air)" % in_air)
	_boss.health = 1
	at = Vector2(_boss.position.x, _boss.position.y)
	_game._hit_boss(1, at)
	_game._hit_boss(1, at)
	await _t._ticks(2)
	_expect(_boss.active_pulses().is_empty() and _boss.phase == Boss.Phase.DEFEATED and defeats[0] == 2 and cleared == [1]
			and _game.state == Game.State.PRACTICE_OVER and _practice.storm_headline() == "STORM CLEARED",
			"the Tempest falls: the sky is clear, the run is won, and there is no third stage")
	await _t._ticks(int((StormRun.STAGE_BREAK + 0.5) * 60.0))
	_expect(defeats[0] == 2 and cleared == [1] and _game.state == Game.State.PRACTICE_OVER and not _boss.is_active(),
			"and nothing calls a boss again")
	_boss.defeated.disconnect(on_defeat)
	_game.storm_stage_cleared.disconnect(on_cleared)


## The last life is lost in the middle of a fight: the pulses that were in the air go with
## the jet, and nothing of the boss's comes back behind the results.
func check_lost() -> void:
	for stage: int in [1, 2]:
		var kind := "breakwater" if stage == 1 else "tempest"
		await _begin(Loaners.BASTION, stage, true)
		var waited := 0
		while _boss.active_pulses().is_empty() and waited < LIMIT:
			await _t._ticks(1)
			waited += 1
		_game.lives = 1
		_game._protection = 0.0
		_game.enemies.launch_scout(_t._player_position() + Vector2(0.0, 0.5))
		var in_air := 0
		var ticks := 0
		while _game.state == Game.State.PLAYING and ticks < 600:
			in_air = _boss.active_pulses().size()
			await _t._ticks(1)
			ticks += 1
		_expect(_game.state == Game.State.PRACTICE_OVER and _game.lives == 0 and _boss.kind == kind and in_air > 0,
				"stage %d: the last life is lost to the %s with %d pulses in the air" % [stage, kind, in_air])
		_expect(_boss.active_pulses().is_empty(), "stage %d: and none of them stays behind the results" % stage)
		await _t._ticks(240)
		_expect(_game.state == Game.State.PRACTICE_OVER and _boss.active_pulses().is_empty(),
				"stage %d: nothing is fired while the results are shown" % stage)


## A Storm Run writes nothing down, and the campaign is as it was afterwards.
func check_records() -> void:
	await _begin(Loaners.BASTION, 1, true)
	await _t._until_phase(Boss.Phase.EXPOSED)
	_expect(_game.encounters.met.is_empty() and _game.career.cr == 0 and _game.challenge_times.best.is_empty(),
			"calling the Breakwater does not count as meeting a boss, and pays nothing")
	await _t._start_boss(1000, 2)
	_expect(_game.encounters.met == [2] and _boss.kind == "lancer",
			"a campaign boss is still met and written down")
	await _t._reset_run()
	var campaign := Levels.boss(1)
	var shown := false
	for rail in _boss._rails:
		shown = shown or rail.visible
	_expect(_boss.kind == campaign["kind"] and _boss.max_health == int(campaign["health"]) and _boss.phase == Boss.Phase.OFF
			and _boss.phase_two_entries == 0 and not _boss.second_phase and _boss.active_pulses().is_empty()
			and not shown and not _boss._lane.visible and not _boss._lane_two.visible
			and (_boss.get_node("Ship/Hull_tempest") as Node3D).visible == false
			and (_boss.get_node("Ship/Hull_breakwater") as Node3D).visible == false,
			"a restart after the Storm Run gives the campaign its own first boss back, and leaves nothing of the storm's")
