class_name Boss
extends Node3D
## The alien eye: the mission's mini-boss, a larger Vesper Scout. All of its
## phases, timings, health and looks live in this file. Game only asks it to
## start, to advance, and whether a shot or the jet touched it.
##
## One cycle, repeated until the boss falls:
##
##   GUARD    shield up, small teal eye, drifting to its next side         guard_time
##   WARNING  the eye swells and flashes red, the boss shakes; a green
##            lane marks the opening in the coming fan                    1.2 s
##   FAN      pulses leave in a fan with one slot left empty               1.0 s
##   EXPOSED  shield down, eye wide open (white, with a dark pupil):
##            shots now cost it health                                     exposed_time
##
## Its health, its pulse speed and the two times above come from the level
## (levels.gd, through configure()); everything else is the same in every level.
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
const PULSE_POOL_SIZE := 12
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
	visible = false
	position = Vector3(0.0, START_Y, 0.0)
	position_from = Vector2(0.0, START_Y)
	_lane.visible = false
	for pulse in _pulses:
		pulse.visible = false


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


func pulse_pool_size() -> int:
	return _pulses.size()


func phase_time() -> float:
	return _phase_time


## x of the opening of the current fan at height `y`; valid from the warning
## until the pulses have passed.
func gap_x_at(y: float) -> float:
	return lane_x(_gap_slot, y)


## x at height `y` of the straight line a pulse in `slot` flies along.
func lane_x(slot: int, y: float) -> float:
	var angle := (slot - (FAN_SLOTS - 1) / 2.0) * ANGLE_STEP
	return position.x + (position.y - y) * tan(angle)


func gap_slot() -> int:
	return _gap_slot


## Advances the boss by one physics tick.
func update(delta: float) -> void:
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
				_set_phase(Phase.WARNING)
		Phase.WARNING:
			_slide(delta)
			if _phase_time >= WARNING_TIME:
				_fire_fan()
				_set_phase(Phase.FAN)
		Phase.FAN:
			if _phase_time >= FAN_TIME:
				_set_phase(Phase.EXPOSED)
		Phase.EXPOSED:
			if _phase_time >= exposed_time:
				_cycle += 1
				_begin_cycle()
	_move_pulses(delta)
	_hit_flash = maxf(_hit_flash - delta, 0.0)
	_shield_flash = maxf(_shield_flash - delta, 0.0)
	_update_look()


## A shot reached the boss. Outside the damage window the shield takes it.
func take_hit(damage := 1) -> Hit:
	if not is_active() or phase == Phase.ENTER:
		return Hit.SHIELD if is_active() else Hit.NONE
	if phase != Phase.EXPOSED:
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
			return true
	return false


func _begin_cycle() -> void:
	var entry: Dictionary = PATTERN[_cycle % PATTERN.size()]
	_gap_slot = int(entry["gap"])
	_target_x = float(entry["x"])
	_set_phase(Phase.GUARD)


func _slide(delta: float) -> void:
	position.x = move_toward(position.x, _target_x, SIDE_SPEED * delta)


func _fire_fan() -> void:
	for slot in FAN_SLOTS:
		if slot == _gap_slot:
			continue
		var angle := (slot - (FAN_SLOTS - 1) / 2.0) * ANGLE_STEP
		for i in _pulses.size():
			var pulse := _pulses[i]
			if pulse.visible:
				continue
			pulse.position = Vector3(position.x, position.y, 0.1)
			pulse.visible = true
			pulse.reset_physics_interpolation()
			_pulse_dir[i] = Vector2(sin(angle), -cos(angle))
			break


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
		for pulse in _pulses:
			pulse.visible = false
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
	_lane.visible = phase in [Phase.WARNING, Phase.FAN, Phase.EXPOSED] \
			and (phase != Phase.WARNING or flash_on or _phase_time > WARNING_TIME * 0.5)
	if _lane.visible:
		_place_lane()


## A long thin strip from the boss down the opening of the fan.
func _place_lane() -> void:
	var angle := (_gap_slot - (FAN_SLOTS - 1) / 2.0) * ANGLE_STEP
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


func _flat(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = colour
	return material
