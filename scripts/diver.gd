class_name Diver
extends Enemy
## The Vesper Diver (docs/MISSION.md, "Divers"): the one enemy that reacts to the
## jet. It owns its motion and its phases:
##
##   ENTER  comes in over the top edge and stops at HOVER_Y
##   AIM    hovers, shakes and shows a pulsing red ring (HOVER_TIME - LOCK_TIME)
##   LOCK   its nose turns to where the jet was at the moment of the lock and a
##          red lane shows the path it will take (LOCK_TIME)
##   DIVE   flies a straight line along that path and leaves under the bottom edge
##
## It never steers after the lock, so moving after the lock is always enough. The
## path is steepened when the straight line through the jet would leave through a
## side, so the whole ship stays inside the sides for the whole dive (#36). It is
## worth 35 points, drops no crystal, and breaks up on the jet like a Scout.

## The Diver locked on: the cue to move. SoundFx plays its warning on this.
signal locked

enum Phase { IDLE, ENTER, AIM, LOCK, DIVE }

const RADIUS := 0.45
const POINTS := 35
## The model is 0.80 wide and 1.23 long and turns to face its dive, so it can be
## drawn at any angle. Half its diagonal (0.733) is as wide as it ever gets, rounded up.
## Playfield.side_limit() turns a half width into an x limit.
const MODEL_WIDTH := 0.80
const MODEL_LENGTH := 1.23
const DRAWN_HALF_WIDTH := 0.74
const ENTER_SPEED := 7.0
const HOVER_Y := 7.0
## Seconds hovering before the dive: the aim and the lock together.
const HOVER_TIME := 1.5
## The last part of the hover, after the lock. The warning changes at its start.
const LOCK_TIME := 0.5
## Units a second along the dive at pace 1 (level 1). Only the dive gets faster in
## later levels: the warning before it stays as long as it is here.
const DIVE_SPEED := 14.0
const VISUAL := preload("res://assets/enemies/vesper_diver/vesper_diver_visual.tscn")
const WARNING_COLOUR := Color(1.0, 0.25, 0.2)
## The aim ring: its radius, how far it shrinks and grows as it pulses, and how
## fast (movement, not just colour).
const RING_RADIUS := 0.85
const RING_PULSE_MIN := 0.8
const RING_PULSE_MAX := 1.2
const RING_PULSE_HZ := 3.0
## While it aims, the ring at its largest is the widest thing drawn.
const AIM_HALF_WIDTH := RING_RADIUS * RING_PULSE_MAX
## How far the model shakes sideways while aiming, and how fast.
const SHAKE_AMOUNT := 0.05
const SHAKE_HZ := 18.0
const LANE_WIDTH := 0.12

var phase := Phase.IDLE
## Unit vector of the dive; set at the lock and never changed after it.
var dive_direction := Vector2.DOWN
## Where the jet was at the moment of the lock.
var locked_target := Vector2.ZERO

var _phase_time := 0.0
var _dive_speed := DIVE_SPEED
var _ship: Node3D
var _ring: MeshInstance3D
var _lane: MeshInstance3D


func _init() -> void:
	radius = RADIUS
	points = POINTS
	half_width = DRAWN_HALF_WIDTH
	_ship = VISUAL.instantiate()
	_ship.name = "Ship"
	add_child(_ship)
	_ring = _build_ring()
	add_child(_ring)
	_lane = _build_lane()
	add_child(_lane)
	visible = false


## Launches the diver above the top edge at `x`; it flies down to hover height.
## `pace` is the level's factor on its dive speed.
func launch_diver(x: float, pace := 1.0) -> void:
	launch(Vector2(x, Playfield.TOP_Y))
	_set_phase(Phase.ENTER)
	rotation = Vector3.ZERO
	_dive_speed = DIVE_SPEED * pace
	dive_direction = Vector2.DOWN


func remove() -> void:
	super.remove()
	phase = Phase.IDLE
	_ring.visible = false
	_lane.visible = false


## How long the dive takes from hover height to leaving under the bottom edge, for a straight drop.
static func straight_dive_time() -> float:
	return (HOVER_Y - Playfield.BOTTOM_Y) / DIVE_SPEED


## The path of a dive: from `from` towards `target`, steepened if the straight line
## would leave under the bottom edge outside the sides. Always a unit vector pointing down.
static func plan_dive(from: Vector2, target: Vector2) -> Vector2:
	var direction := (target - from).normalized()
	if direction.y > -0.05:
		# A target level with or above the hover: dive straight down.
		return Vector2.DOWN
	var limit := Playfield.side_limit(DRAWN_HALF_WIDTH)
	var drop := from.y - Playfield.BOTTOM_Y
	var end_x := from.x + direction.x * (drop / -direction.y)
	if absf(end_x) > limit:
		direction = (Vector2(signf(end_x) * limit, Playfield.BOTTOM_Y) - from).normalized()
	return direction


func step(delta: float, jet_at: Vector2) -> void:
	from = at()
	_phase_time += delta
	match phase:
		Phase.ENTER:
			position.y -= ENTER_SPEED * delta
			if position.y <= HOVER_Y:
				position.y = HOVER_Y
				_set_phase(Phase.AIM)
		Phase.AIM:
			_animate_warning()
			if _phase_time >= HOVER_TIME - LOCK_TIME:
				_lock(jet_at)
		Phase.LOCK:
			if _phase_time >= LOCK_TIME:
				_set_phase(Phase.DIVE)
		Phase.DIVE:
			position.x += dive_direction.x * _dive_speed * delta
			position.y += dive_direction.y * _dive_speed * delta
			if position.y < Playfield.BOTTOM_Y:
				remove()


func _lock(jet_at: Vector2) -> void:
	locked_target = jet_at
	dive_direction = plan_dive(at(), jet_at)
	rotation.z = atan2(dive_direction.x, -dive_direction.y)
	_set_phase(Phase.LOCK)
	locked.emit()
	# The lane is long enough to leave the view; the ship turns, so it is along local -Y.
	var length := (at().y - Playfield.BOTTOM_Y) / -dive_direction.y
	_lane.scale.y = length
	_lane.position.y = -length / 2.0 - RADIUS


func _set_phase(next: Phase) -> void:
	phase = next
	_phase_time = 0.0
	_ring.visible = next == Phase.AIM
	half_width = AIM_HALF_WIDTH if next == Phase.AIM else DRAWN_HALF_WIDTH
	_lane.visible = next == Phase.LOCK
	_ship.position.x = 0.0
	if next == Phase.AIM:
		_ring.scale = Vector3.ONE


## The aim warning moves: the ring pulses in size and the ship shakes.
func _animate_warning() -> void:
	var pulse := 0.5 + 0.5 * sin(TAU * RING_PULSE_HZ * _phase_time)
	_ring.scale = Vector3.ONE * lerpf(RING_PULSE_MIN, RING_PULSE_MAX, pulse)
	_ship.position.x = SHAKE_AMOUNT * sin(TAU * SHAKE_HZ * _phase_time)


## A red ring around the diver: round, so it reads as "aiming" even without the colour.
func _build_ring() -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	ring.name = "AimRing"
	var mesh := TorusMesh.new()
	mesh.inner_radius = RING_RADIUS - 0.08
	mesh.outer_radius = RING_RADIUS
	mesh.rings = 24
	mesh.ring_segments = 4
	mesh.material = FlatMaterial.make(WARNING_COLOUR)
	ring.mesh = mesh
	ring.rotation.x = PI / 2.0
	ring.position.z = 0.3
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	return ring


## A thin red lane along the locked path: a line, so it reads as "it will go there".
func _build_lane() -> MeshInstance3D:
	var lane := MeshInstance3D.new()
	lane.name = "LockLane"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(LANE_WIDTH, 1.0, 0.02)
	mesh.material = FlatMaterial.make(WARNING_COLOUR)
	lane.mesh = mesh
	lane.position.z = 0.3
	lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lane.visible = false
	return lane
