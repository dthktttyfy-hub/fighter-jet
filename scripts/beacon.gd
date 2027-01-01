class_name Beacon
extends Enemy
## The Beacon (#79, Storm Run only): an orange ring on a needle that stays near the top,
## marks where the jet is, and then fires a delayed burst at that mark.
##
##   ENTER  it comes in over the top edge and stops at HOVER_Y
##   MARK   a red reticle sits where the jet was when the mark began, with a dashed
##          line to it (MARK_TIME, at least 1.2 s). The mark never follows the jet.
##   BURST  BURST_SHOTS bolts, BURST_STEP apart, each flying along the marked line
##   WAIT   a short pause, then a new mark; after CYCLES bursts it climbs away
##
## Shooting it down puts it away at once, so the shots it had not yet fired are
## never fired. Bolts already in the air keep flying along their line. A Beacon that
## is not shot still leaves by itself, so it can never hold a wave up.

## One bolt leaves the ship at `from`, flying along the unit vector `direction`.
## Enemies owns the bolts.
signal fired(from: Vector2, direction: Vector2)

enum Phase { IDLE, ENTER, MARK, BURST, WAIT, LEAVE }

const RADIUS := 0.5
const DRAWN_HALF_WIDTH := 0.6
const POINTS := 30
const HOVER_Y := 8.0
## Units a second at pace 1; the warning is as long in every stage.
const ENTER_SPEED := 6.0
const LEAVE_SPEED := 7.0
const MARK_TIME := 1.2
const BURST_SHOTS := 3
const BURST_STEP := 0.22
const PAUSE := 0.6
const CYCLES := 2
const BOLT_SPEED := 7.5
## A bolt leaves this far below the ship.
const MUZZLE := 0.6
const HULL_COLOUR := Color(1.0, 0.5, 0.2)
const MARK_COLOUR := Color(1.0, 0.2, 0.2)

static var _hull_mesh: ArrayMesh
static var _reticle_mesh: ArrayMesh
static var _line_mesh: ArrayMesh

var phase := Phase.IDLE
var pace := 1.0
## Where the jet was when the current mark began, and the direction from the ship
## to it. Both stay as they are until the next mark.
var target := Vector2.ZERO
var aim := Vector2.DOWN
## Bursts fired so far.
var bursts := 0
## Bolts this Beacon has fired, over its whole flight.
var bolts_fired := 0

var _phase_time := 0.0
var _shots := 0
var _reticle: MeshInstance3D
var _line: MeshInstance3D


func _init() -> void:
	radius = RADIUS
	points = POINTS
	half_width = DRAWN_HALF_WIDTH
	if _hull_mesh == null:
		_build_meshes()
	add_child(Shapes.instance(_hull_mesh, "Ship"))
	_reticle = Shapes.instance(_reticle_mesh, "Reticle")
	_reticle.top_level = true
	_reticle.visible = false
	add_child(_reticle)
	_line = Shapes.instance(_line_mesh, "Line")
	_line.top_level = true
	_line.visible = false
	add_child(_line)
	visible = false


func launch_beacon(start: Vector2, speed_factor := 1.0) -> void:
	launch(start)
	pace = speed_factor
	bursts = 0
	bolts_fired = 0
	_set_phase(Phase.ENTER)


## Shot down, or gone: whatever it had not yet fired is not fired.
func remove() -> void:
	super.remove()
	_set_phase(Phase.IDLE)


## Seconds until the next bolt leaves, or -1 when none is to come.
func time_to_fire() -> float:
	match phase:
		Phase.ENTER:
			return maxf(position.y - HOVER_Y, 0.0) / (ENTER_SPEED * pace) + MARK_TIME
		Phase.MARK:
			return maxf(MARK_TIME - _phase_time, 0.0)
		Phase.BURST:
			return maxf(_shots * BURST_STEP - _phase_time, 0.0)
	return -1.0


## True while shots are still to come: the mark is up, or the burst is not over.
func is_threatening() -> bool:
	return phase == Phase.MARK or phase == Phase.BURST


func step(delta: float, jet_at: Vector2) -> void:
	from = at()
	_phase_time += delta
	match phase:
		Phase.ENTER:
			position.y -= ENTER_SPEED * pace * delta
			if position.y <= HOVER_Y:
				position.y = HOVER_Y
				_mark(jet_at)
		Phase.MARK:
			if _phase_time >= MARK_TIME:
				_set_phase(Phase.BURST)
				_shots = 0
		Phase.BURST:
			while _shots < BURST_SHOTS and _phase_time >= _shots * BURST_STEP:
				_shots += 1
				bolts_fired += 1
				fired.emit(Vector2(position.x, position.y) + aim * MUZZLE, aim)
			if _shots >= BURST_SHOTS:
				bursts += 1
				_set_phase(Phase.LEAVE if bursts >= CYCLES else Phase.WAIT)
		Phase.WAIT:
			if _phase_time >= PAUSE:
				_mark(jet_at)
		Phase.LEAVE:
			position.y += LEAVE_SPEED * delta
			if position.y > Playfield.TOP_Y + 1.0:
				remove()


## Locks on to `jet_at`, inside the field the jet can reach, and shows the mark.
func _mark(jet_at: Vector2) -> void:
	var bounds := Playfield.PLAYER_BOUNDS
	target = Vector2(clampf(jet_at.x, bounds.position.x, bounds.end.x),
			clampf(jet_at.y, bounds.position.y, bounds.end.y))
	aim = (target - at()).normalized()
	_set_phase(Phase.MARK)
	_reticle.position = Vector3(target.x, target.y, 0.3)
	_line.position = Vector3(position.x, position.y, 0.2)
	_line.rotation = Vector3(0.0, 0.0, atan2(aim.x, -aim.y))
	_reticle.reset_physics_interpolation()
	_line.reset_physics_interpolation()


func _set_phase(next: Phase) -> void:
	phase = next
	_phase_time = 0.0
	var marked := next == Phase.MARK or next == Phase.BURST
	_reticle.visible = marked
	_line.visible = marked


## A ring on a needle reads as a lighthouse; the mark is a ring with a cross and the
## line to it is dashed, so none of them depends on colour.
static func _build_meshes() -> void:
	_hull_mesh = Shapes.merge([
		Shapes.ring(0.3, 0.5),
		Shapes.box(Vector2(0.16, 1.0), Vector2(0.0, 0.0)),
		Shapes.prism(Vector2(0.44, 0.5), Vector2(0.0, -0.6), PI),
		Shapes.prism(Vector2(0.3, 0.35), Vector2(0.0, 0.7)),
	], FlatMaterial.make(HULL_COLOUR))
	_reticle_mesh = Shapes.merge([
		Shapes.ring(0.34, 0.44),
		Shapes.box(Vector2(0.9, 0.08)),
		Shapes.box(Vector2(0.08, 0.9)),
	], FlatMaterial.make(MARK_COLOUR))
	var dashes: Array = []
	var y := -1.0
	while y > -30.0:
		dashes.append(Shapes.box(Vector2(0.08, 0.45), Vector2(0.0, y)))
		y -= 0.9
	_line_mesh = Shapes.merge(dashes, FlatMaterial.make(MARK_COLOUR))
