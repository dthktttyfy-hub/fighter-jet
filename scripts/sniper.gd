class_name Sniper
extends Enemy
## The Sniper (docs/MISSION.md, "Snipers"): a needle-and-crossbar hull that stops
## high up, marks the lane under itself, then fires one bolt down it and leaves.
##
##   ENTER  comes in over the top edge and stops at HOVER_Y
##   MARK   a dashed lane with a diamond at its foot (MARK_TIME)
##   LEAVE  the bolt is on its way; the ship climbs out
##
## The lane never moves once it is shown, so stepping out of it is always enough.

## The bolt leaves the ship from `from`. Enemies owns the bolts.
signal fired(from: Vector2)

enum Phase { IDLE, ENTER, MARK, LEAVE }

const RADIUS := 0.45
const DRAWN_HALF_WIDTH := 0.6
const HOVER_Y := 7.6
## Units a second at pace 1; the warning is as long in every level.
const ENTER_SPEED := 7.0
const LEAVE_SPEED := 7.0
const MARK_TIME := 1.1
const BOLT_SPEED := 14.0
## The bolt leaves this far below the ship.
const MUZZLE := 0.7
const HULL_COLOUR := Color(0.95, 0.55, 1.0)
const LANE_COLOUR := Color(1.0, 0.45, 0.85)

static var _hull_mesh: ArrayMesh
static var _lane_mesh: ArrayMesh

var phase := Phase.IDLE
## This level's factor on the speeds, set at launch.
var pace := 1.0

var _phase_time := 0.0
var _lane: MeshInstance3D


func _init() -> void:
	radius = RADIUS
	points = Scout.POINTS
	half_width = DRAWN_HALF_WIDTH
	if _hull_mesh == null:
		_build_meshes()
	add_child(Shapes.instance(_hull_mesh, "Ship"))
	_lane = Shapes.instance(_lane_mesh, "LockLane")
	_lane.position.z = 0.3
	_lane.visible = false
	add_child(_lane)
	visible = false


func launch_sniper(start: Vector2, speed_factor := 1.0) -> void:
	launch(start)
	pace = speed_factor
	_set_phase(Phase.ENTER)


func remove() -> void:
	super.remove()
	_set_phase(Phase.IDLE)


## Seconds until the bolt leaves, or -1 when this ship will not fire any more.
func time_to_fire() -> float:
	if phase == Phase.ENTER:
		return maxf(position.y - HOVER_Y, 0.0) / (ENTER_SPEED * pace) + MARK_TIME
	if phase == Phase.MARK:
		return maxf(MARK_TIME - _phase_time, 0.0)
	return -1.0


func step(delta: float, _jet_at: Vector2) -> void:
	from = at()
	_phase_time += delta
	match phase:
		Phase.ENTER:
			position.y -= ENTER_SPEED * pace * delta
			if position.y <= HOVER_Y:
				position.y = HOVER_Y
				_set_phase(Phase.MARK)
		Phase.MARK:
			if _phase_time >= MARK_TIME:
				_set_phase(Phase.LEAVE)
				fired.emit(at())
		Phase.LEAVE:
			position.y += LEAVE_SPEED * delta
			if position.y > Playfield.TOP_Y + 1.0:
				remove()


func _set_phase(next: Phase) -> void:
	phase = next
	_phase_time = 0.0
	_lane.visible = next == Phase.MARK


## The hull reads as an "H" with a long nose; the lane is dashed with a diamond
## near its foot, so neither needs colour to be told apart.
static func _build_meshes() -> void:
	_hull_mesh = Shapes.merge([
		Shapes.box(Vector2(0.18, 1.1), Vector2(0.0, 0.0)),
		Shapes.prism(Vector2(0.34, 0.5), Vector2(0.0, -0.75), PI),
		Shapes.box(Vector2(0.18, 0.8), Vector2(-0.5, 0.1)),
		Shapes.box(Vector2(0.18, 0.8), Vector2(0.5, 0.1)),
		Shapes.box(Vector2(1.0, 0.16), Vector2(0.0, 0.1)),
	], FlatMaterial.make(HULL_COLOUR))
	var parts: Array = []
	var y := -1.0
	while y > Playfield.BOTTOM_Y - HOVER_Y:
		parts.append(Shapes.box(Vector2(0.09, 0.55), Vector2(0.0, y)))
		y -= 1.0
	parts.append(Shapes.ring(0.3, 0.42, Vector2(0.0, -13.0), 4))
	_lane_mesh = Shapes.merge(parts, FlatMaterial.make(LANE_COLOUR))
