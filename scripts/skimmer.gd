class_name Skimmer
extends Enemy
## The Skimmer (#79, Storm Run only): a flat teal dart that marks a lane across the
## whole width, waits, and then crosses that lane once, fast, and is gone.
##
##   MARK   a dashed amber lane with chevrons in the direction of travel; the ship
##          waits just outside the side it will come from (MARK_TIME, at least 1.2 s)
##   CROSS  it flies along the lane once at CROSS_SPEED and is put away at the far side
##
## The lane never moves and the ship never turns, so one step up or down is always
## enough. It is worth points only when shot while it crosses; a Skimmer that is not
## shot still leaves by itself, so it can never hold a wave up.

enum Phase { IDLE, MARK, CROSS }

const RADIUS := 0.5
const DRAWN_HALF_WIDTH := 0.95
const POINTS := 15
## Where it waits and where it is put away: outside both sides, far enough that its
## hit circle cannot reach the jet at the edge of the field (4.6 + 0.22 + 0.5).
const PARK_X := Playfield.HALF_VIEW_X + 0.9
## The warning, the same in every stage: the time between the lane and the crossing.
const MARK_TIME := 1.4
const CROSS_SPEED := 12.0
## How far from the middle line of its lane a jet's middle is when it is hit: the Skimmer's
## hit circle and the jet's (0.22).
const DANGER_HALF_HEIGHT := 0.72
## The lane is drawn this far above and below its middle line, a little wider than the
## danger, so a jet outside the drawn lane is never hit (#83; it was 0.62, narrower).
const LANE_HALF_HEIGHT := 0.8
const HULL_COLOUR := Color(0.2, 0.9, 0.85)
const LANE_COLOUR := Color(1.0, 0.72, 0.1)

static var _hull_mesh: ArrayMesh
## One lane per direction, the chevrons pointing the way the ship goes.
static var _lane_meshes := {}

var phase := Phase.IDLE
## 1 flies to the right, -1 to the left.
var heading := 1
## This stage's factor on the speed of the crossing, set at launch.
var pace := 1.0

var _phase_time := 0.0
var _lane: MeshInstance3D


func _init() -> void:
	radius = RADIUS
	points = POINTS
	half_width = DRAWN_HALF_WIDTH
	if _hull_mesh == null:
		_build_meshes()
	add_child(Shapes.instance(_hull_mesh, "Ship"))
	_lane = Shapes.instance(null, "Lane")
	_lane.top_level = true
	_lane.visible = false
	add_child(_lane)
	visible = false


## Launches a Skimmer waiting at `start` (just outside a side): it crosses to the other.
func launch_skimmer(start: Vector2, speed_factor := 1.0) -> void:
	launch(start)
	pace = speed_factor
	heading = -1 if start.x > 0.0 else 1
	_lane.mesh = _lane_meshes[heading]
	_lane.position = Vector3(0.0, start.y, -0.2)
	_lane.visible = true
	_lane.reset_physics_interpolation()
	_set_phase(Phase.MARK)


func remove() -> void:
	super.remove()
	phase = Phase.IDLE
	_lane.visible = false


## Seconds until it starts to cross, or -1 when it is crossing or not flying.
func time_to_cross() -> float:
	return maxf(MARK_TIME - _phase_time, 0.0) if phase == Phase.MARK else -1.0


## The y of the lane's middle line.
func lane_y() -> float:
	return position.y


func step(delta: float, _jet_at: Vector2) -> void:
	from = at()
	_phase_time += delta
	match phase:
		Phase.MARK:
			if _phase_time >= MARK_TIME:
				_set_phase(Phase.CROSS)
		Phase.CROSS:
			position.x += heading * CROSS_SPEED * pace * delta
			if position.x * heading >= PARK_X:
				remove()


func _set_phase(next: Phase) -> void:
	phase = next
	_phase_time = 0.0


## The hull is a flat dart with a fin above and below, and the lane is dashed with
## chevrons: a shape and a line, so neither depends on colour.
static func _build_meshes() -> void:
	_hull_mesh = Shapes.merge([
		Shapes.box(Vector2(1.0, 0.3), Vector2.ZERO),
		Shapes.prism(Vector2(0.55, 0.62), Vector2(-0.72, 0.0), PI / 2.0),
		Shapes.prism(Vector2(0.55, 0.62), Vector2(0.72, 0.0), -PI / 2.0),
		Shapes.prism(Vector2(0.4, 0.42), Vector2(0.0, 0.3)),
		Shapes.prism(Vector2(0.4, 0.42), Vector2(0.0, -0.3), PI),
		Shapes.ring(0.06, 0.13),
	], FlatMaterial.make(HULL_COLOUR))
	for heading_of: int in [-1, 1]:
		var parts: Array = []
		var x := -Playfield.HALF_VIEW_X + 0.4
		while x < Playfield.HALF_VIEW_X:
			parts.append(Shapes.box(Vector2(0.55, 0.09), Vector2(x, LANE_HALF_HEIGHT)))
			parts.append(Shapes.box(Vector2(0.55, 0.09), Vector2(x, -LANE_HALF_HEIGHT)))
			x += 1.0
		x = -Playfield.HALF_VIEW_X + 0.9
		while x < Playfield.HALF_VIEW_X:
			parts.append(Shapes.prism(Vector2(0.5, 0.5), Vector2(x, 0.0), -heading_of * PI / 2.0))
			x += 1.8
		_lane_meshes[heading_of] = Shapes.merge(parts, FlatMaterial.make(LANE_COLOUR))
