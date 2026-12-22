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
## Its kind, health, pulse speed and the two times above come from the level
## (levels.gd, through configure()).
##
## Pulses are slow, bounded, reused circles. A pulse that touches the jet is
## spent; Game decides what that costs (it respects the immunity after a hit).
## The cycle is fixed, so the player can learn it. docs/MISSION.md has the rationale.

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
		"sentinel": "SENTINEL", "crown": "CROWN"}
const HULL_COLOURS := {"lancer": Color(1.0, 0.6, 0.2), "fan": Color(0.1, 0.16, 0.45),
		"sentinel": Color(0.7, 0.72, 0.8), "crown": Color(1.0, 0.82, 0.25)}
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
const SHIELD_COLOUR := Color(0.35, 0.85, 1.0, 0.28)
const PULSE_COLOUR := Color(1.0, 0.12, 0.2)
const LANE_COLOUR := Color(0.3, 1.0, 0.35, 0.32)

var phase := Phase.OFF
## Which fight this is; see NAMES.
var kind := "eye"
## Where the pulse that last touched the jet was (#69).
var hit_at := Vector2.ZERO
## The crown has passed half health.
var second_phase := false
## The numbers of this level's boss; see configure().
var max_health := 1
var pulse_speed := 1.0
var guard_time := 1.0
var exposed_time := 1.0
var health := 1
## Where the boss was at the start of this tick, for the swept shot test.
var position_from := Vector2.ZERO

var _phase_time := 0.0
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
	_volleys.clear()
	_fired = 0
	_zones.clear()
	_shows_lane = false
	_side = -1.0
	visible = false
	position = Vector3(0.0, START_Y, 0.0)
	position_from = Vector2(0.0, START_Y)
	_lane.visible = false
	for rail in _rails:
		rail.visible = false
	for hull in _hulls:
		_hulls[hull].visible = hull == kind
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
	return LUNGE_TIME if kind == "lancer" else FAN_TIME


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


## Advances the boss by one physics tick. `jet_at` is where the jet is now; only
## the lancer's mark looks at it, once, when the warning starts.
func update(delta: float, jet_at := Vector2.ZERO) -> void:
	position_from = Vector2(position.x, position.y)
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
	_side = -1.0 if _cycle % 2 == 0 else 1.0
	if kind == "sentinel":
		_target_x = 0.0
	if kind == "crown" and health * 2 <= max_health:
		second_phase = true
	_set_phase(Phase.GUARD)


func _slide(delta: float) -> void:
	var speed := LINE_UP_SPEED if kind == "lancer" and phase == Phase.WARNING else SIDE_SPEED
	position.x = move_toward(position.x, _target_x, speed * delta)


func _slot_angle(slot: int) -> float:
	if kind == "fan":
		return (slot - (WIDE_SLOTS - 1) / 2.0) * WIDE_STEP
	return (slot - (FAN_SLOTS - 1) / 2.0) * ANGLE_STEP


## The middle of the opening; the fan boss leaves two slots, so it lies between them.
func _gap_angle() -> float:
	if kind == "fan":
		return (_gap_slot + 0.5 - (WIDE_SLOTS - 1) / 2.0) * WIDE_STEP
	return _slot_angle(_gap_slot)


## Decides the whole attack when the warning starts, so what is marked is what comes.
func _plan_attack(jet_at: Vector2) -> void:
	var origin := Vector2(_target_x, HOME_Y)
	match kind:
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


func _set_phase(next: Phase) -> void:
	phase = next
	_phase_time = 0.0
	if next == Phase.DEFEATED:
		visible = false
		_lane.visible = false
		for rail in _rails:
			rail.visible = false
		clear_pulses()
	_update_look()
	phase_changed.emit(next)


## Eye, shield and lane show the phase by size and motion as well as colour.
func _update_look() -> void:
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
	_eye.scale = Vector3.ONE * eye_size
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


## A long thin strip from the boss down the opening of the fan.
func _place_lane() -> void:
	var angle := _gap_angle()
	var length := position.y - Playfield.BOTTOM_Y + 1.0
	_lane.global_position = Vector3(
			position.x + sin(angle) * length * 0.5, position.y - cos(angle) * length * 0.5, -0.1)
	_lane.global_rotation = Vector3(0.0, 0.0, angle)
	_lane.scale = Vector3(1.0, length, 1.0)


func _build() -> void:
	_ship = Node3D.new()
	_ship.name = "Ship"
	add_child(_ship)
	var visual := SCOUT_VISUAL.instantiate()
	visual.scale = Vector3.ONE * SHIP_SCALE
	_ship.add_child(visual)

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
## Everything stays inside the shield dome, which the side limits are built on.
func _build_hulls() -> void:
	var blades: Array = []
	for i in 5:
		var turn := (i - 2) * 0.75
		blades.append(Shapes.prism(Vector2(0.55, 1.1), Vector2(-sin(turn), cos(turn)) * 1.3, turn))
	var crown: Array = [Shapes.box(Vector2(2.8, 0.35), Vector2(0.0, 0.85))]
	for i in 5:
		crown.append(Shapes.prism(Vector2(0.45, 0.6), Vector2((i - 2) * 0.6, 1.3)))
	var parts := {
		"lancer": [Shapes.prism(Vector2(0.7, 1.5), Vector2(0.0, -1.05), PI),
				Shapes.box(Vector2(0.45, 1.3), Vector2(-1.3, 0.55), 0.45),
				Shapes.box(Vector2(0.45, 1.3), Vector2(1.3, 0.55), -0.45)],
		"fan": blades,
		"sentinel": [Shapes.box(Vector2(2.4, 0.3), Vector2(0.0, 1.25)),
				Shapes.box(Vector2(2.4, 0.3), Vector2(0.0, -1.25))],
		"crown": crown,
	}
	for hull: String in parts:
		var material := _flat(HULL_COLOURS[hull])
		var shown := Shapes.instance(Shapes.merge(parts[hull], material), "Hull_%s" % hull)
		shown.position.z = 0.4
		shown.visible = false
		_ship.add_child(shown)
		_hulls[hull] = shown
	var plate := Shapes.merge([Shapes.box(Vector2(0.45, 2.4))], _flat(HULL_COLOURS["sentinel"]))
	for x: float in [-1.5, 1.5]:
		var shown := Shapes.instance(plate, "Plate%d" % _plates.size())
		shown.position.x = x
		_hulls["sentinel"].add_child(shown)
		_plates.append(shown)


func _flat(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = colour
	return material
