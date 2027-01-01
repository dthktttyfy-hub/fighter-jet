class_name Boss
extends Node3D
## The boss at the end of each level: an eye on a larger Vesper Scout, with a hull
## of its own for every fight after the first. All phases, timings, attacks, health
## and looks live in this file. Game only asks it to
## start, to advance, and whether a shot or the jet touched it.
##
## One cycle, repeated until the boss falls:
##
##   GUARD    shield up, small teal eye, drifting to its next side         guard_time
##   WARNING  the eye swells and flashes red, the boss shakes; a green lane
##            marks a safe opening, red rails mark where not to be         1.2 s
##   FAN      the attack                                        1.0 s (lunge 1.4 s)
##   EXPOSED  shield down, eye wide open (white, with a dark pupil):
##            shots now cost it health (the recovery window)            exposed_time
##
## The attacks, by kind (the "kind" of the level's boss):
##
##   eye       a fan of pulses with one slot left empty (the tutorial)
##   lancer    marks the jet's lane, then flies down it
##   fan       a wider fan with a two-slot opening
##   sentinel  a wall of pulses down one side, then the other; after each, its
##             plate on that side stays armoured while the core is open
##   crown     marked lanes and staggered fans in turn; from half health, lanes
##             followed by a fan every time
##
## The Storm Run (#80) has two more, and only the Storm Run uses them:
##
##   breakwater  three walls of pulses, each swept across the width one column after
##               the next and each with one open column; the walls alternate the side
##               they start from, and a green lane shows the open column of the wall
##               that reaches the jet next, moving on when that wall has passed
##   tempest     two strike zones marked by rails, each hit by three pulses abreast
##               three times; from below half health it alternates those strikes with
##               a radial volley that has two openings, each marked by a lane
##
## Its kind, health, pulse speed and the two times above come from the level
## (levels.gd, through configure()).
##
## Pulses are slow, bounded, reused circles. A pulse that touches the jet is
## spent; Game decides what that costs (it respects the immunity after a hit).
## The cycle is fixed, so the player can learn it. docs/MISSION.md has the rationale.
##
## Looks only (#71): the hull takes its shape while the boss flies in, and after the
## last hit the wreck goes dark from the point of impact outward. Both follow the
## phase time, and no rule, hit or payout waits for either. `reduced_motion` shows
## the finished shape at once and takes the wreck away at once.

signal phase_changed(phase: Phase)
## The boss lost health; `health` is what is left.
signal damaged(health: int)
signal defeated
## A shot was turned away by the shield.
signal shield_hit

enum Phase { OFF, ENTER, GUARD, WARNING, FAN, EXPOSED, DEFEATED }
## What a shot did.
enum Hit { NONE, SHIELD, DAMAGE, DEFEATED }

## Hit circle radius; the ship is drawn about 2.9 wide.
const RADIUS := 1.3
const START_Y := 12.5
const HOME_Y := 4.6
const ENTER_TIME := 1.6
const WARNING_TIME := 1.2
const FAN_TIME := 1.0
## How fast the boss slides to the next side, in units a second.
const SIDE_SPEED := 2.5

## The fan: FAN_SLOTS pulses ANGLE_STEP apart, centred straight down. The slot
## number in "gap" is left empty. "x" is the side the boss slides to before it
## fires. Each cycle takes the next entry, and the list repeats. Every opening
## lands inside the width the jet can reach (checked by the self-test).
const FAN_SLOTS := 9
const ANGLE_STEP := deg_to_rad(10.0)
const PATTERN: Array[Dictionary] = [
	{"gap": 3, "x": -2.0},
	{"gap": 5, "x": 2.0},
	{"gap": 4, "x": 0.0},
]
const PULSE_RADIUS := 0.35
const PULSE_POOL_SIZE := 20
## The fan boss: more, closer slots, two of them left empty.
const WIDE_SLOTS := 11
const WIDE_STEP := deg_to_rad(9.0)
## The lancer: how low it lunges, how long down and back, and how fast it lines up.
const LUNGE_Y := -7.0
const LUNGE_TIME := 1.4
const LUNGE_DOWN := 0.5
const LINE_UP_SPEED := 8.0
## The sentinel's wall: |x| of every column, on one side at a time.
const WALL: Array[float] = [1.0, 1.9, 2.8, 3.7, 4.6]
const WALL_AGAIN := 0.35
## Half the width of the sentinel's core: hits further out on the armoured side bounce.
const CORE_HALF_WIDTH := 0.55
## The crown's pairs of lanes, taken in turn, and the pause between its pulses.
const CROWN_LANES: Array[Vector2] = [Vector2(-3.0, 0.0), Vector2(0.0, 3.0), Vector2(-3.0, 3.0)]
const CROWN_LANE_STEP := 0.25
const CROWN_STAGGER := 0.6
const CROWN_FOLLOW_UP := 0.85
const RAIL_COLOUR := Color(1.0, 0.3, 0.25, 0.75)
const RAIL_COUNT := 4
const NAMES := {"eye": "WATCHER", "lancer": "LANCER", "fan": "FAN",
		"sentinel": "SENTINEL", "crown": "CROWN", "breakwater": "BREAKWATER", "tempest": "TEMPEST"}
const HULL_COLOURS := {"lancer": Color(1.0, 0.6, 0.2), "fan": Color(0.1, 0.16, 0.45),
		"sentinel": Color(0.7, 0.72, 0.8), "crown": Color(1.0, 0.82, 0.25)}
## The Storm Run's hulls (#80) are built the first time the Storm Run is opened.
const STORM_HULL_COLOURS := {"breakwater": Color(0.62, 0.45, 0.95), "tempest": Color(0.5, 0.78, 1.0)}

## The Breakwater: WALL_COLUMNS columns WALL_SPACING apart, centred on x 0, and three
## walls a cycle, WALL_VOLLEY_GAP apart. Each wall has one open column (WALL_GAPS, a
## row of three for each cycle); two walls in a row are never more than four columns
## apart, so even the slowest jet has time to move across. A wall is swept: its columns
## leave WALL_STEP after each other, from the left on one wall and from the right on
## the next. Pulses appear WALL_ORIGIN_Y, above the highest the jet can fly, so one
## can never appear on the jet. A wall has left the screen before the one after the
## next starts, so the pool of pulses is never short. The last wall has fallen clear of
## the hull when the boss opens, so nothing hides the eye then (the same for a strike).
const WALL_COLUMNS := 10
const WALL_SPACING := 1.0
const WALL_ORIGIN_Y := 6.3
const WALL_STEP := 0.04
const WALL_VOLLEY_GAP := 1.6
const WALL_TIME := 4.2
const WALL_GAPS: Array[Array] = [[3, 7, 4], [6, 2, 5], [2, 6, 4]]
## The lane moves on once a wall has fallen this far below the jet, wherever the jet
## flies: the pulse's radius and the jet's, with a little over, so a jet that crosses to
## the next opening never touches the wall it has just passed.
const WALL_CLEARANCE := 0.6
## Where the jet starts, and where the boss takes it to be until it is told otherwise.
const JET_HOME := Vector2(0.0, -6.0)
## The Tempest's strike zones: a pair of centres for each strike, taken in turn. Every
## zone is three pulses abreast, STRIKE_SPREAD apart, three times, STRIKE_STEP apart;
## the rails mark STRIKE_HALF either side of a centre.
const STRIKE_PAIRS: Array[Vector2] = [Vector2(-3.2, 1.6), Vector2(-1.6, 3.2), Vector2(-2.4, 2.4)]
const STRIKE_SPREAD := 0.6
const STRIKE_STEP := 0.5
const STRIKE_TIME := 1.7
const STRIKE_HALF := 0.95
## The Tempest's radial volley: RADIAL_SLOTS pulses RADIAL_STEP apart from the middle,
## and two slots left empty, which are inside the width the jet can reach.
const RADIAL_SLOTS := 17
const RADIAL_STEP := deg_to_rad(10.0)
const RADIAL_GAPS: Array[Array] = [[7, 9], [6, 10], [7, 10]]
## Pulses leave under Playfield.BOTTOM_Y, or through a side at this x.
const LEAVE_SIDE := 9.0
## Radius of the shield dome: the widest the boss is drawn. At its furthest x the
## dome must still be inside the sides (checked by the self-test).
const SHIELD_RADIUS := 1.9

const SCOUT_VISUAL := preload("res://assets/enemies/vesper_scout/vesper_scout_visual.tscn")
## The boss is the Scout scaled up; its own eye is replaced by the overlay below,
## because the eye is what tells the player what to do.
const SHIP_SCALE := 2.4
const SHAKE := 0.07

const EYE_CLOSED := Color(0.3, 1.0, 0.95)
const EYE_WARNING := Color(1.0, 0.15, 0.1)
const EYE_OPEN := Color(1.0, 0.95, 0.55)
## The part of the entrance during which the hull unfolds, as shares of ENTER_TIME.
const UNFOLD_FROM := 0.55
const UNFOLD_TO := 1.0
## The wreck: how long it stays, how long the dark takes to reach its far side, how
## long one part takes to go out and what is left of its colour.
const DOWN_TIME := 1.2
const SPREAD_TIME := 0.6
const FADE_TIME := 0.35
const DARK := 0.18
const NODE_LIGHT := Color(0.75, 1.0, 1.0)
const SHIELD_COLOUR := Color(0.35, 0.85, 1.0, 0.28)
const PULSE_COLOUR := Color(1.0, 0.12, 0.2)
const LANE_COLOUR := Color(0.3, 1.0, 0.35, 0.32)

var phase := Phase.OFF
## Which fight this is; see NAMES.
var kind := "eye"
## Where the pulse that last touched the jet was (#69).
var hit_at := Vector2.ZERO
## The crown, or the Tempest, has passed half health.
var second_phase := false
## How many times the Tempest went over to its second half in this fight. 1 at most.
var phase_two_entries := 0
## What the planned attack is, for the Storm Run bosses: "wall", "strike" or "radial".
var attack := ""
## Pulses a volley could not fire because all were in the air. 0 in a good fight.
var pulses_skipped := 0
## The numbers of this level's boss; see configure().
var max_health := 1
var pulse_speed := 1.0
var guard_time := 1.0
var exposed_time := 1.0
var health := 1
## Where the boss was at the start of this tick, for the swept shot test.
var position_from := Vector2.ZERO
## Set from the player's setting; see the note above.
var reduced_motion := false

var _phase_time := 0.0
## Where the last hit landed, from the middle of the boss.
var _impact := Vector2.ZERO
## Hull pieces that move while the boss flies in: {"node", "from", "to",
## "from_turn", "to_turn"}.
var _moving: Array[Dictionary] = []
## The crown's lights, lit one by one.
var _lights: Array[MeshInstance3D] = []
## Every part that goes dark in the wreck: {"node", "material", "colour"}.
var _parts: Array[Dictionary] = []
var _cycle := 0
var _gap_slot := 0
var _target_x := 0.0
var _hit_flash := 0.0
var _shield_flash := 0.0
## The planned attack: {"after": seconds into FAN, "pulses": [[from, direction]]}.
var _volleys: Array[Dictionary] = []
var _fired := 0
## Columns the attack uses, as Vector2(left, right); the rails mark their edges.
var _zones: Array[Vector2] = []
var _shows_lane := false
## The second opening of a radial volley (a slot, or -1), marked by `_lane_two`.
var _gap_two := -1
## Cycles begun since the Tempest went over to its second half; 0 is the first.
var _second_index := 0
## How high the jet flew on the last tick; the Breakwater's lane follows it.
var _jet_y := JET_HOME.y
## The walls of the Breakwater: the time its last column leaves, and the x of its open column.
var _wall_end := PackedFloat32Array()
var _wall_gap := PackedFloat32Array()
## The sentinel's armoured side, -1 or 1.
var _side := -1.0
var _lunge_x := 0.0

var _rails: Array[MeshInstance3D] = []
var _hulls := {}
var _plates: Array[MeshInstance3D] = []
var _ship: Node3D
var _eye: MeshInstance3D
var _eye_material: StandardMaterial3D
var _pupil: MeshInstance3D
var _shield: MeshInstance3D
var _shield_material: StandardMaterial3D
var _lane: MeshInstance3D
var _lane_two: MeshInstance3D
var _pulses: Array[Node3D] = []
var _pulse_dir: PackedVector2Array = []


func _ready() -> void:
	_build()
	reset()


## Takes the numbers of a level's boss (the "boss" entry in levels.gd). Call it
## before reset() or start(), which fill the health up.
func configure(numbers: Dictionary) -> void:
	kind = numbers.get("kind", "eye")
	max_health = int(numbers["health"])
	pulse_speed = float(numbers["pulse_speed"])
	guard_time = float(numbers["guard_time"])
	exposed_time = float(numbers["exposed_time"])


## Puts the boss away and gets it ready for the next fight.
func reset() -> void:
	phase = Phase.OFF
	health = max_health
	_phase_time = 0.0
	_cycle = 0
	_hit_flash = 0.0
	_shield_flash = 0.0
	second_phase = false
	phase_two_entries = 0
	attack = ""
	_gap_two = -1
	_second_index = 0
	_jet_y = JET_HOME.y
	_wall_end.clear()
	_wall_gap.clear()
	_volleys.clear()
	_fired = 0
	_zones.clear()
	_shows_lane = false
	_side = -1.0
	visible = false
	position = Vector3(0.0, START_Y, 0.0)
	position_from = Vector2(0.0, START_Y)
	_lane.visible = false
	if _lane_two != null:
		_lane_two.visible = false
	for rail in _rails:
		rail.visible = false
	for hull in _hulls:
		_hulls[hull].visible = hull == kind
	for part in _parts:
		part["material"].albedo_color = part["colour"]
	_impact = Vector2.ZERO
	_pose(1.0)
	clear_pulses()


## The boss flies in. Called once per level.
func start() -> void:
	reset()
	visible = true
	reset_physics_interpolation()
	_set_phase(Phase.ENTER)


func is_active() -> bool:
	return phase != Phase.OFF and phase != Phase.DEFEATED


## True while the eye is open and shots cost health.
func is_vulnerable() -> bool:
	return phase == Phase.EXPOSED


func health_fraction() -> float:
	return float(health) / float(max_health)


func active_pulses() -> Array[Node3D]:
	var flying: Array[Node3D] = []
	for pulse in _pulses:
		if pulse.visible:
			flying.append(pulse)
	return flying


## Takes every flying pulse out of the air. Volleys still to come are not touched.
func clear_pulses() -> void:
	for pulse in _pulses:
		pulse.visible = false


func title() -> String:
	return NAMES[kind]


func warning_text() -> String:
	match kind:
		"lancer":
			return "WARNING: LUNGE"
		"sentinel":
			return "WARNING: %s" % ("LEFT" if _side < 0.0 else "RIGHT")
		"crown":
			return "WARNING: BOTH" if second_phase else "WARNING: CROWN"
		"breakwater":
			return "WARNING: WALL"
		"tempest":
			return "WARNING: RADIAL" if attack == "radial" else "WARNING: STRIKE"
		_:
			return "WARNING!"


func open_text() -> String:
	match kind:
		"eye":
			return "EYE OPEN: FIRE!"
		"sentinel":
			return "CORE OPEN: FIRE!"
		_:
			return "OPEN: FIRE!"


## How long the FAN (attack) phase lasts.
func attack_time() -> float:
	match kind:
		"lancer":
			return LUNGE_TIME
		"breakwater":
			return WALL_TIME
		"tempest":
			return STRIKE_TIME if attack == "strike" else FAN_TIME
	return FAN_TIME


## Where the dangers will be `seconds` from now, as Vector3(x, y, radius): flying
## pulses, pulses still to be fired and the lunging lancer. For the pilot and checks.
func forecast(seconds: float) -> Array[Vector3]:
	var found: Array[Vector3] = []
	for i in _pulses.size():
		var pulse := _pulses[i]
		if pulse.visible:
			var at := Vector2(pulse.position.x, pulse.position.y) + _pulse_dir[i] * pulse_speed * seconds
			found.append(Vector3(at.x, at.y, PULSE_RADIUS))
	if phase != Phase.WARNING and phase != Phase.FAN:
		return found
	var until := WARNING_TIME - _phase_time if phase == Phase.WARNING else -_phase_time
	for i in range(_fired, _volleys.size()):
		var since: float = seconds - until - float(_volleys[i]["after"])
		if since < 0.0:
			continue
		for pulse: Array in _volleys[i]["pulses"]:
			var at: Vector2 = pulse[0] + pulse[1] * pulse_speed * since
			found.append(Vector3(at.x, at.y, PULSE_RADIUS))
	var into := seconds - until
	if kind == "lancer" and into >= 0.0 and into <= LUNGE_TIME:
		found.append(Vector3(_lunge_x, _lunge_y(into), RADIUS))
	return found


func pulse_pool_size() -> int:
	return _pulses.size()


func phase_time() -> float:
	return _phase_time


## x of the opening of the current fan at height `y`; valid from the warning
## until the pulses have passed.
func gap_x_at(y: float) -> float:
	return position.x + (position.y - y) * tan(_gap_angle())


## x at height `y` of the straight line a pulse in `slot` flies along.
func lane_x(slot: int, y: float) -> float:
	return position.x + (position.y - y) * tan(_slot_angle(slot))


func gap_slot() -> int:
	return _gap_slot


## x of the open column of the Breakwater wall that reaches the jet next, or NAN when
## no wall is left. Only the Breakwater has one.
func safe_x() -> float:
	return _wall_gap_x() if kind == "breakwater" else NAN


## x of column `column` of a Breakwater wall.
static func wall_column_x(column: int) -> float:
	return (column - (WALL_COLUMNS - 1) / 2.0) * WALL_SPACING


## Advances the boss by one physics tick. `jet_at` is where the jet is now: the lancer's
## mark looks at it once, when the warning starts, and the Breakwater's lane looks at its
## height on every tick.
func update(delta: float, jet_at := JET_HOME) -> void:
	position_from = Vector2(position.x, position.y)
	_jet_y = jet_at.y
	if phase == Phase.OFF or phase == Phase.DEFEATED:
		return
	_phase_time += delta
	match phase:
		Phase.ENTER:
			var t := clampf(_phase_time / ENTER_TIME, 0.0, 1.0)
			position.y = lerpf(START_Y, HOME_Y, t * t * (3.0 - 2.0 * t))
			if _phase_time >= ENTER_TIME:
				_begin_cycle()
		Phase.GUARD:
			_slide(delta)
			if _phase_time >= guard_time:
				_plan_attack(jet_at)
				_set_phase(Phase.WARNING)
		Phase.WARNING:
			_slide(delta)
			if _phase_time >= WARNING_TIME:
				_set_phase(Phase.FAN)
				_fire_due()
		Phase.FAN:
			if kind == "lancer":
				position.y = _lunge_y(_phase_time)
			_fire_due()
			if _phase_time >= attack_time():
				position.y = HOME_Y
				_set_phase(Phase.EXPOSED)
		Phase.EXPOSED:
			if _phase_time >= exposed_time:
				_cycle += 1
				_begin_cycle()
	_move_pulses(delta)
	_hit_flash = maxf(_hit_flash - delta, 0.0)
	_shield_flash = maxf(_shield_flash - delta, 0.0)
	_update_look()


## A shot reached the boss at `at_x`. Outside the damage window the shield takes
## it, and so does the sentinel's armoured side.
func take_hit(damage := 1, at_x := NAN) -> Hit:
	if not is_active() or phase == Phase.ENTER:
		return Hit.SHIELD if is_active() else Hit.NONE
	var armoured := kind == "sentinel" and (at_x - position.x) * _side > CORE_HALF_WIDTH
	if phase != Phase.EXPOSED or armoured:
		_shield_flash = 0.12
		shield_hit.emit()
		return Hit.SHIELD
	health = maxi(health - damage, 0)
	_hit_flash = 0.08
	damaged.emit(health)
	if health <= 0:
		# Shots come from below.
		var side := 0.0 if is_nan(at_x) else clampf(at_x - position.x, -RADIUS, RADIUS)
		_impact = Vector2(side, -RADIUS * 0.7)
		_set_phase(Phase.DEFEATED)
		defeated.emit()
		return Hit.DEFEATED
	return Hit.DAMAGE


## True when the jet, a circle of `radius` at `at`, touches the boss's body.
func body_touches(at: Vector2, radius: float) -> bool:
	return is_active() and Vector2(position.x, position.y).distance_to(at) <= RADIUS + radius


## True when the jet touches a pulse; that pulse is spent.
func pulse_touches(at: Vector2, radius: float) -> bool:
	var reach := PULSE_RADIUS + radius
	for pulse in _pulses:
		if pulse.visible and Vector2(pulse.position.x, pulse.position.y).distance_to(at) <= reach:
			pulse.visible = false
			hit_at = Vector2(pulse.position.x, pulse.position.y)
			return true
	return false


func _begin_cycle() -> void:
	var entry: Dictionary = PATTERN[_cycle % PATTERN.size()]
	_gap_slot = int(entry["gap"])
	_target_x = float(entry["x"])
	_volleys.clear()
	_fired = 0
	_zones.clear()
	_shows_lane = false
	_gap_two = -1
	_wall_end.clear()
	_wall_gap.clear()
	_side = -1.0 if _cycle % 2 == 0 else 1.0
	if kind == "sentinel" or kind == "breakwater" or kind == "tempest":
		_target_x = 0.0
	if kind == "crown" and health * 2 <= max_health:
		second_phase = true
	if kind == "tempest":
		# Below half health, once: from then on every second cycle is a radial volley.
		if second_phase:
			_second_index += 1
		elif health * 2 < max_health:
			second_phase = true
			phase_two_entries += 1
			_second_index = 0
	_set_phase(Phase.GUARD)


func _slide(delta: float) -> void:
	var speed := LINE_UP_SPEED if kind == "lancer" and phase == Phase.WARNING else SIDE_SPEED
	position.x = move_toward(position.x, _target_x, speed * delta)


func _slot_angle(slot: int) -> float:
	if kind == "fan":
		return (slot - (WIDE_SLOTS - 1) / 2.0) * WIDE_STEP
	if kind == "tempest":
		return (slot - (RADIAL_SLOTS - 1) / 2.0) * RADIAL_STEP
	return (slot - (FAN_SLOTS - 1) / 2.0) * ANGLE_STEP


## The middle of the opening; the fan boss leaves two slots, so it lies between them.
func _gap_angle() -> float:
	if kind == "fan":
		return (_gap_slot + 0.5 - (WIDE_SLOTS - 1) / 2.0) * WIDE_STEP
	return _slot_angle(_gap_slot)


## Decides the whole attack when the warning starts, so what is marked is what comes.
func _plan_attack(jet_at: Vector2) -> void:
	var origin := Vector2(_target_x, HOME_Y)
	attack = ""
	match kind:
		"breakwater":
			_plan_wall()
		"tempest":
			if second_phase and _second_index % 2 == 0:
				_plan_radial(RADIAL_GAPS[(_second_index / 2) % RADIAL_GAPS.size()])
			else:
				var turn := _second_index / 2 if second_phase else _cycle
				_plan_strike(STRIKE_PAIRS[turn % STRIKE_PAIRS.size()])
		"lancer":
			var limit := Playfield.side_limit(SHIELD_RADIUS)
			_lunge_x = clampf(jet_at.x, -limit, limit)
			_target_x = _lunge_x
			_zones.append(Vector2(_lunge_x - RADIUS, _lunge_x + RADIUS))
		"fan":
			_spread(0.0, origin, WIDE_SLOTS, [_gap_slot, _gap_slot + 1])
		"sentinel":
			var columns: Array = []
			for x in WALL:
				columns.append([Vector2(_side * x, HOME_Y), Vector2(0.0, -1.0)])
			for after: float in [0.0, WALL_AGAIN]:
				_volleys.append({"after": after, "pulses": columns})
			var inner := _side * (WALL[0] - PULSE_RADIUS)
			var outer := _side * (WALL[-1] + PULSE_RADIUS)
			_zones.append(Vector2(minf(inner, outer), maxf(inner, outer)))
		"crown":
			if second_phase or _cycle % 2 == 0:
				var turn := _cycle if second_phase else _cycle / 2
				var lanes := CROWN_LANES[turn % CROWN_LANES.size()]
				for shot in 3:
					_volleys.append({"after": shot * CROWN_LANE_STEP, "pulses": [
							[Vector2(lanes.x, HOME_Y), Vector2(0.0, -1.0)], [Vector2(lanes.y, HOME_Y), Vector2(0.0, -1.0)]]})
				for x: float in [lanes.x, lanes.y]:
					_zones.append(Vector2(x - PULSE_RADIUS, x + PULSE_RADIUS))
				if second_phase:
					_spread(CROWN_FOLLOW_UP, origin, FAN_SLOTS, [_gap_slot])
			else:
				_spread(0.0, origin, FAN_SLOTS, [_gap_slot])
				_spread(CROWN_STAGGER, origin, FAN_SLOTS, [_gap_slot + 1])
		_:
			_spread(0.0, origin, FAN_SLOTS, [_gap_slot])


## The Breakwater: three walls, each swept from one side, each with one open column.
func _plan_wall() -> void:
	attack = "wall"
	var gaps: Array = WALL_GAPS[_cycle % WALL_GAPS.size()]
	for wall in gaps.size():
		var start := wall * WALL_VOLLEY_GAP
		# The first wall starts from the left in one cycle and from the right in the next.
		var from_left := (wall + _cycle) % 2 == 0
		for step in WALL_COLUMNS:
			var column := step if from_left else WALL_COLUMNS - 1 - step
			if column == int(gaps[wall]):
				continue
			_volleys.append({"after": start + step * WALL_STEP, "pulses": [
					[Vector2(wall_column_x(column), WALL_ORIGIN_Y), Vector2(0.0, -1.0)]]})
		_wall_end.append(start + (WALL_COLUMNS - 1) * WALL_STEP)
		_wall_gap.append(wall_column_x(int(gaps[wall])))
	_shows_lane = true


## The Tempest's strike: two zones, each hit by three rows of three pulses.
func _plan_strike(pair: Vector2) -> void:
	attack = "strike"
	for centre: float in [pair.x, pair.y]:
		_zones.append(Vector2(centre - STRIKE_HALF, centre + STRIKE_HALF))
	for row in 3:
		var pulses: Array = []
		for centre: float in [pair.x, pair.y]:
			for across: float in [-STRIKE_SPREAD, 0.0, STRIKE_SPREAD]:
				pulses.append([Vector2(centre + across, WALL_ORIGIN_Y), Vector2(0.0, -1.0)])
		_volleys.append({"after": row * STRIKE_STEP, "pulses": pulses})


## The Tempest's radial volley: a fan all round below it, with two openings.
func _plan_radial(gaps: Array) -> void:
	attack = "radial"
	_gap_slot = int(gaps[0])
	_gap_two = int(gaps[1])
	_spread(0.0, Vector2(_target_x, HOME_Y), RADIAL_SLOTS, gaps)


## x of the open column of the Breakwater wall that reaches the jet next. A wall is
## past once its last column has fallen WALL_CLEARANCE below the jet, so the lane moves
## on sooner for a jet that flies high and later for one that flies low.
func _wall_gap_x() -> float:
	var now := _phase_time
	match phase:
		Phase.WARNING:
			now -= WARNING_TIME
		Phase.EXPOSED:
			now += attack_time()
		Phase.FAN:
			pass
		_:
			now = -WARNING_TIME
	var travel := maxf(WALL_ORIGIN_Y - (_jet_y - WALL_CLEARANCE), 0.0) / pulse_speed
	for wall in _wall_gap.size():
		if now < _wall_end[wall] + travel:
			return _wall_gap[wall]
	return NAN


## Adds a fan of `slots` pulses from `origin`, leaving `gaps` empty.
func _spread(after: float, origin: Vector2, slots: int, gaps: Array) -> void:
	var pulses: Array = []
	for slot in slots:
		if slot not in gaps:
			var angle := _slot_angle(slot)
			pulses.append([origin, Vector2(sin(angle), -cos(angle))])
	_volleys.append({"after": after, "pulses": pulses})
	_shows_lane = true


func _fire_due() -> void:
	while _fired < _volleys.size() and float(_volleys[_fired]["after"]) <= _phase_time:
		for pulse: Array in _volleys[_fired]["pulses"]:
			_fire_pulse(pulse[0], pulse[1])
		_fired += 1


func _fire_pulse(from: Vector2, direction: Vector2) -> void:
	for i in _pulses.size():
		var pulse := _pulses[i]
		if pulse.visible:
			continue
		pulse.position = Vector3(from.x, from.y, 0.1)
		pulse.visible = true
		pulse.reset_physics_interpolation()
		_pulse_dir[i] = direction
		return
	pulses_skipped += 1


## The lancer's height `into` seconds after it lunges: down fast, back slower.
func _lunge_y(into: float) -> float:
	if into < LUNGE_DOWN:
		return lerpf(HOME_Y, LUNGE_Y, into / LUNGE_DOWN)
	return lerpf(LUNGE_Y, HOME_Y, clampf((into - LUNGE_DOWN) / (LUNGE_TIME - LUNGE_DOWN), 0.0, 1.0))


func _move_pulses(delta: float) -> void:
	for i in _pulses.size():
		var pulse := _pulses[i]
		if not pulse.visible:
			continue
		pulse.position.x += _pulse_dir[i].x * pulse_speed * delta
		pulse.position.y += _pulse_dir[i].y * pulse_speed * delta
		if pulse.position.y < Playfield.BOTTOM_Y or absf(pulse.position.x) > LEAVE_SIDE:
			pulse.visible = false


## Lets the wreck go dark, one tick further. Nothing waits for it.
func wind_down(delta: float) -> void:
	if phase != Phase.DEFEATED or not visible:
		return
	_phase_time += delta
	_update_look()


func _set_phase(next: Phase) -> void:
	phase = next
	_phase_time = 0.0
	if next == Phase.DEFEATED:
		visible = not reduced_motion
		_lane.visible = false
		for rail in _rails:
			rail.visible = false
		clear_pulses()
	_update_look()
	phase_changed.emit(next)


## Eye, shield and lane show the phase by size and motion as well as colour.
func _update_look() -> void:
	if phase == Phase.DEFEATED:
		_update_wreck()
		return
	var unfolded := 1.0
	var lid := 1.0
	if phase == Phase.ENTER and not reduced_motion:
		var share := _phase_time / ENTER_TIME
		unfolded = smoothstep(UNFOLD_FROM, UNFOLD_TO, share)
		# The Watcher has no plates to move: it blinks instead, open, shut, open.
		if kind == "eye" and (share < 0.65 or (share >= 0.78 and share < 0.88)):
			lid = 0.12
	_pose(unfolded)
	var flash_on := fmod(_phase_time * 8.0, 1.0) < 0.5
	var shake := 0.0
	var eye_colour := EYE_CLOSED
	var eye_size := 0.16
	var shield_on := true
	var pupil_on := false
	match phase:
		Phase.WARNING:
			# Swells from small to large while it flashes, and the whole ship shakes.
			var t := clampf(_phase_time / WARNING_TIME, 0.0, 1.0)
			eye_size = lerpf(0.2, 0.45, t)
			eye_colour = EYE_WARNING if flash_on else Color.WHITE
			shake = SHAKE
		Phase.FAN:
			eye_size = 0.4
			eye_colour = EYE_WARNING
		Phase.EXPOSED:
			# Wide open with a dark pupil; it blinks fast in the last second.
			eye_size = 0.62
			eye_colour = EYE_OPEN
			if _phase_time > exposed_time - 0.8 and flash_on:
				eye_colour = Color.WHITE
			shield_on = false
			pupil_on = true
	if _hit_flash > 0.0:
		eye_colour = Color.WHITE
	_eye.scale = Vector3(eye_size, eye_size * lid, eye_size)
	_eye_material.albedo_color = eye_colour
	_pupil.visible = pupil_on
	if pupil_on:
		# A dark slit sitting on the front of the eye whatever size the eye has.
		var front := _eye.position.z + eye_size
		_pupil.scale = Vector3(eye_size * 0.3, eye_size * 0.6, 0.12)
		_pupil.position = Vector3(0.0, _eye.position.y, front)
	_shield.visible = shield_on
	_shield_material.albedo_color.a = 0.6 if _shield_flash > 0.0 else SHIELD_COLOUR.a
	_ship.position.x = sin(_phase_time * 70.0) * shake
	var attacking := phase == Phase.WARNING or phase == Phase.FAN
	for i in _rails.size():
		var rail := _rails[i]
		rail.visible = attacking and i / 2 < _zones.size()
		if rail.visible:
			var zone := _zones[i / 2]
			rail.global_position = Vector3(zone.x if i % 2 == 0 else zone.y,
					(HOME_Y + Playfield.BOTTOM_Y) / 2.0, -0.15)
	for i in _plates.size():
		var armoured := (i == 0) == (_side < 0.0)
		_plates[i].scale.y = 0.3 if phase == Phase.EXPOSED and not armoured else 1.0
	_lane.visible = _shows_lane and phase in [Phase.WARNING, Phase.FAN, Phase.EXPOSED] \
			and (phase != Phase.WARNING or flash_on or _phase_time > WARNING_TIME * 0.5)
	if _lane.visible:
		_place_lane()
	if _lane_two != null:
		_lane_two.visible = _lane.visible and _gap_two >= 0
		if _lane_two.visible:
			_place_strip(_lane_two, _slot_angle(_gap_two))


## Puts the moving pieces `unfolded` of the way to their places and lights as many
## of the crown's nodes.
func _pose(unfolded: float) -> void:
	for piece in _moving:
		var node: Node3D = piece["node"]
		var from: Vector2 = piece["from"]
		var at := from.lerp(piece["to"], unfolded)
		node.position = Vector3(at.x, at.y, node.position.z)
		node.rotation.z = lerpf(piece["from_turn"], piece["to_turn"], unfolded)
	for i in _lights.size():
		_lights[i].visible = unfolded >= float(i + 1) / _lights.size()


## The dark runs outward from the last hit: each part goes out when it gets there.
func _update_wreck() -> void:
	_shield.visible = false
	_pupil.visible = false
	_ship.position.x = 0.0
	for part in _parts:
		var node: MeshInstance3D = part["node"]
		var at := _ship.global_transform.affine_inverse() * node.global_transform * node.mesh.get_aabb().get_center()
		var reached := clampf(Vector2(at.x, at.y).distance_to(_impact) / (RADIUS * 2.0), 0.0, 1.0) * SPREAD_TIME
		var out := clampf((_phase_time - reached) / FADE_TIME, 0.0, 1.0)
		var colour: Color = part["colour"]
		part["material"].albedo_color = colour.lerp(Color(colour.r * DARK, colour.g * DARK, colour.b * DARK, colour.a), out)
	if _phase_time >= DOWN_TIME:
		visible = false


## A long thin strip from the boss down the opening of the fan.
func _place_lane() -> void:
	if kind == "breakwater":
		# A wall's open column is straight down, as wide as the opening.
		var x := _wall_gap_x()
		_lane.visible = not is_nan(x)
		if _lane.visible:
			var length := WALL_ORIGIN_Y - Playfield.BOTTOM_Y
			_lane.global_position = Vector3(x, (WALL_ORIGIN_Y + Playfield.BOTTOM_Y) / 2.0, -0.1)
			_lane.global_rotation = Vector3.ZERO
			_lane.scale = Vector3(2.0 * (WALL_SPACING - PULSE_RADIUS) / _lane_width(), length, 1.0)
		return
	_place_strip(_lane, _gap_angle())


## Puts `strip` from the boss down along the line `angle` from straight down.
func _place_strip(strip: MeshInstance3D, angle: float) -> void:
	var length := position.y - Playfield.BOTTOM_Y + 1.0
	strip.global_position = Vector3(
			position.x + sin(angle) * length * 0.5, position.y - cos(angle) * length * 0.5, -0.1)
	strip.global_rotation = Vector3(0.0, 0.0, angle)
	strip.scale = Vector3(1.0, length, 1.0)


func _lane_width() -> float:
	return (_lane.mesh as BoxMesh).size.x


func _build() -> void:
	_ship = Node3D.new()
	_ship.name = "Ship"
	add_child(_ship)
	var visual := SCOUT_VISUAL.instantiate()
	visual.scale = Vector3.ONE * SHIP_SCALE
	_ship.add_child(visual)
	# Its own copies, so the wreck can go dark without darkening the Scouts.
	for node in visual.find_children("*", "MeshInstance3D", true, false):
		var shown := node as MeshInstance3D
		for surface in shown.mesh.get_surface_count():
			var own := shown.get_active_material(surface).duplicate() as BaseMaterial3D
			shown.set_surface_override_material(surface, own)
			_parts.append({"node": shown, "material": own, "colour": own.albedo_color})

	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 1.0
	eye_mesh.height = 2.0
	eye_mesh.radial_segments = 20
	eye_mesh.rings = 10
	_eye_material = _flat(EYE_CLOSED)
	_eye = MeshInstance3D.new()
	_eye.name = "Eye"
	_eye.mesh = eye_mesh
	_eye.material_override = _eye_material
	_eye.position = Vector3(0.0, -0.1, 0.7)
	_eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ship.add_child(_eye)
	_parts.append({"node": _eye, "material": _eye_material, "colour": EYE_OPEN})

	_pupil = MeshInstance3D.new()
	_pupil.name = "Pupil"
	_pupil.mesh = eye_mesh
	_pupil.material_override = _flat(Color(0.12, 0.02, 0.2))
	# Sized and placed in _update_look, in front of the open eye.
	_pupil.position = Vector3(0.0, -0.1, 1.5)
	_pupil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ship.add_child(_pupil)

	var dome := SphereMesh.new()
	dome.radius = SHIELD_RADIUS
	dome.height = SHIELD_RADIUS * 2.0
	dome.radial_segments = 6
	dome.rings = 3
	_shield_material = _flat(SHIELD_COLOUR)
	_shield_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shield = MeshInstance3D.new()
	_shield.name = "Shield"
	_shield.mesh = dome
	_shield.material_override = _shield_material
	_shield.scale = Vector3(1.0, 0.85, 0.2)
	_shield.position = Vector3(0.0, 0.0, 0.5)
	_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shield)

	var lane_mesh := BoxMesh.new()
	lane_mesh.size = Vector3(0.5, 1.0, 0.02)
	var lane_material := _flat(LANE_COLOUR)
	lane_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lane = MeshInstance3D.new()
	_lane.name = "Lane"
	_lane.mesh = lane_mesh
	_lane.material_override = lane_material
	_lane.top_level = true
	_lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lane)

	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.08, HOME_Y - Playfield.BOTTOM_Y, 0.02)
	var rail_material := _flat(RAIL_COLOUR)
	rail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rail_mesh.material = rail_material
	for i in RAIL_COUNT:
		var rail := Shapes.instance(rail_mesh, "Rail%d" % i)
		rail.top_level = true
		rail.visible = false
		add_child(rail)
		_rails.append(rail)
	_build_hulls()

	var pulse_mesh := SphereMesh.new()
	pulse_mesh.radius = PULSE_RADIUS
	pulse_mesh.height = PULSE_RADIUS * 2.0
	pulse_mesh.radial_segments = 12
	pulse_mesh.rings = 6
	var core_mesh := SphereMesh.new()
	core_mesh.radius = PULSE_RADIUS * 0.45
	core_mesh.height = PULSE_RADIUS * 0.9
	core_mesh.radial_segments = 8
	core_mesh.rings = 4
	var pulse_material := _flat(PULSE_COLOUR)
	var core_material := _flat(Color.WHITE)
	for i in PULSE_POOL_SIZE:
		var pulse := Node3D.new()
		pulse.name = "Pulse%d" % i
		pulse.top_level = true
		var body := MeshInstance3D.new()
		body.mesh = pulse_mesh
		body.material_override = pulse_material
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pulse.add_child(body)
		var core := MeshInstance3D.new()
		core.mesh = core_mesh
		core.material_override = core_material
		# Inside the pulse but high enough for its top to show as a bright centre.
		core.position.z = 0.25
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pulse.add_child(core)
		pulse.visible = false
		add_child(pulse)
		_pulses.append(pulse)
	_pulse_dir.resize(PULSE_POOL_SIZE)


## One hull per later fight, so each can be told apart by its outline alone.
## Everything stays inside the shield dome, which the side limits are built on,
## in every pose.
func _build_hulls() -> void:
	for hull: String in HULL_COLOURS:
		_add_hull(hull)

	_piece("lancer", Shapes.prism(Vector2(0.7, 1.5)), Vector2(0.0, -1.05), PI)
	# The Lancer's fins lie along its body and swing out.
	for x: float in [-1.0, 1.0]:
		var fin := _piece("lancer", Shapes.box(Vector2(0.45, 1.3)), Vector2(x * 1.3, 0.55), -x * 0.45)
		_moves(fin, Vector2(x * 0.7, 0.25), 0.0)
	# The Fan's ports open from a closed stack.
	for i in 5:
		var turn := (i - 2) * 0.75
		var closed := (i - 2) * 0.12
		var blade := _piece("fan", Shapes.prism(Vector2(0.55, 1.1)), Vector2(-sin(turn), cos(turn)) * 1.3, turn)
		_moves(blade, Vector2(-sin(closed), cos(closed)) * 1.3, closed)
	# The Sentinel's armour closes in from tilted to square.
	for y: float in [1.25, -1.25]:
		var bar := _piece("sentinel", Shapes.box(Vector2(2.4, 0.3)), Vector2(0.0, y))
		_moves(bar, Vector2(0.0, y * 0.45), 0.0)
	for x: float in [-1.0, 1.0]:
		var plate := _piece("sentinel", Shapes.box(Vector2(0.45, 2.4)), Vector2(x * 1.5, 0.0))
		plate.name = "Plate%d" % _plates.size()
		_moves(plate, Vector2(x * 0.7, 0.0), x * 0.7)
		_plates.append(plate)
	# The Crown's nodes light one after another.
	_piece("crown", Shapes.box(Vector2(2.8, 0.35)), Vector2(0.0, 0.85))
	for i in 5:
		var at := Vector2((i - 2) * 0.6, 1.3)
		_piece("crown", Shapes.prism(Vector2(0.45, 0.6)), at)
		var light := _piece("crown", Shapes.box(Vector2(0.2, 0.2)), at + Vector2(0.0, -0.1), PI / 4.0, NODE_LIGHT)
		light.position.z = 0.1
		_lights.append(light)


func _add_hull(hull: String) -> void:
	var shown := Node3D.new()
	shown.name = "Hull_%s" % hull
	shown.position.z = 0.4
	shown.visible = false
	_ship.add_child(shown)
	_hulls[hull] = shown


## Builds the Storm Run's two hulls and the second lane, once. Every piece stays clear
## of the eye and inside the shield dome, like the hulls above.
func build_storm_hulls() -> void:
	if _hulls.has("breakwater"):
		return
	for hull: String in STORM_HULL_COLOURS:
		_add_hull(hull)
	# The Breakwater, a sea wall: a long bar along the bottom, a row of square teeth
	# along the top and a post at each side. The teeth rise and the posts close in.
	_piece("breakwater", Shapes.box(Vector2(3.2, 0.3)), Vector2(0.0, -1.25))
	for i in 5:
		var tooth := _piece("breakwater", Shapes.box(Vector2(0.45, 0.55)), Vector2((i - 2) * 0.7, 1.25))
		_moves(tooth, Vector2((i - 2) * 0.7, 0.3), 0.0)
	for x: float in [-1.0, 1.0]:
		var post := _piece("breakwater", Shapes.box(Vector2(0.35, 2.2)), Vector2(x * 1.55, 0.0))
		_moves(post, Vector2(x * 0.95, 0.0), 0.0)
	# The Tempest: four blades, each pointing out along a diagonal, and a bar above.
	# The blades swing out from the middle.
	for blade_at: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		var out := blade_at.normalized()
		var turn := atan2(-out.x, out.y)
		var blade := _piece("tempest", Shapes.prism(Vector2(0.55, 0.9)), out * 1.25, turn)
		_moves(blade, out * 0.85, turn)
	_piece("tempest", Shapes.box(Vector2(1.0, 0.2)), Vector2(0.0, 1.35))
	_lane_two = Shapes.instance(_lane.mesh, "LaneTwo")
	_lane_two.material_override = _lane.material_override
	_lane_two.top_level = true
	_lane_two.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lane_two.visible = false
	add_child(_lane_two)
	for hull in _hulls:
		_hulls[hull].visible = hull == kind
	_pose(1.0)


func _hull_colour(hull: String) -> Color:
	return HULL_COLOURS[hull] if HULL_COLOURS.has(hull) else STORM_HULL_COLOURS[hull]


## One part of a hull, with a material of its own so that it can go dark alone.
func _piece(hull: String, part: Array, at: Vector2, turn := 0.0, colour := Color.TRANSPARENT) -> MeshInstance3D:
	if colour == Color.TRANSPARENT:
		colour = _hull_colour(hull)
	var material := _flat(colour)
	var shown := Shapes.instance(Shapes.merge([part], material), "Part")
	shown.position = Vector3(at.x, at.y, 0.0)
	shown.rotation.z = turn
	_hulls[hull].add_child(shown, true)
	_parts.append({"node": shown, "material": material, "colour": colour})
	return shown


## Makes a piece start at `from` and travel to where it was built.
func _moves(node: Node3D, from: Vector2, from_turn: float) -> void:
	_moving.append({"node": node, "from": from, "from_turn": from_turn,
			"to": Vector2(node.position.x, node.position.y), "to_turn": node.rotation.z})


func _flat(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = colour
	return material
