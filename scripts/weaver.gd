class_name Weaver
extends Enemy
## The Weaver (docs/MISSION.md, "Weavers"): a bow-tie hull that crosses lanes on
## one smooth arc. The whole arc is drawn as a line of diamonds from the moment it
## appears, and it never reacts to the jet.
##
## It falls at a Scout's speed, so a V that holds Weavers keeps its shape.

const RADIUS := 0.5
const DRAWN_HALF_WIDTH := 0.65
## The crossing starts and ends at these heights.
const ARC_TOP := 9.0
const ARC_BOTTOM := -6.0
## A Weaver that starts near the middle crosses to this x.
const MIDDLE_CROSS := 3.2
const HULL_COLOUR := Color(0.6, 1.0, 0.35)

static var _hull_mesh: ArrayMesh
static var _paths := {}

var start_x := 0.0
var end_x := 0.0

var _speed := Scout.SPEED
var _lane: MeshInstance3D


func _init() -> void:
	radius = RADIUS
	points = Scout.POINTS
	half_width = DRAWN_HALF_WIDTH
	if _hull_mesh == null:
		_hull_mesh = Shapes.merge([
			Shapes.prism(Vector2(0.9, 0.6), Vector2(-0.32, 0.0), -PI / 2.0),
			Shapes.prism(Vector2(0.9, 0.6), Vector2(0.32, 0.0), PI / 2.0),
			Shapes.ring(0.12, 0.24),
		], FlatMaterial.make(HULL_COLOUR))
	add_child(Shapes.instance(_hull_mesh, "Ship"))
	# The path stays put while the ship moves along it.
	_lane = Shapes.instance(null, "LockLane")
	_lane.top_level = true
	_lane.visible = false
	add_child(_lane)
	visible = false


func launch_weaver(start: Vector2, speed_factor := 1.0) -> void:
	launch(start)
	start_x = start.x
	end_x = arc_end(start.x)
	_speed = Scout.SPEED * speed_factor
	_lane.mesh = _path_mesh(start_x, end_x)
	_lane.position = Vector3(0.0, 0.0, -0.2)
	_lane.visible = true
	_lane.reset_physics_interpolation()


func remove() -> void:
	super.remove()
	_lane.visible = false


static func arc_end(x: float) -> float:
	if absf(x) > 1.0:
		return -x
	return MIDDLE_CROSS if x >= 0.0 else -MIDDLE_CROSS


## The x of an arc from `first` to `last` at height `y`.
static func path_x(first: float, last: float, y: float) -> float:
	return lerpf(first, last, smoothstep(0.0, 1.0, (ARC_TOP - y) / (ARC_TOP - ARC_BOTTOM)))


## Where the ship will be `seconds` from now.
func ahead(seconds: float) -> Vector2:
	var y := position.y - _speed * seconds
	return Vector2(path_x(start_x, end_x, y), y)


func step(delta: float, _jet_at: Vector2) -> void:
	from = at()
	position.y -= _speed * delta
	position.x = path_x(start_x, end_x, position.y)
	if position.y < Playfield.BOTTOM_Y:
		remove()


## One mesh per arc, built the first time it is flown and kept.
static func _path_mesh(first: float, last: float) -> ArrayMesh:
	var key := Vector2(first, last)
	if not _paths.has(key):
		var parts: Array = []
		var y := ARC_TOP
		while y >= ARC_BOTTOM:
			parts.append(Shapes.box(Vector2(0.12, 0.12), Vector2(path_x(first, last, y), y), PI / 4.0))
			y -= 0.9
		_paths[key] = Shapes.merge(parts, FlatMaterial.make(HULL_COLOUR.darkened(0.35)))
	return _paths[key]
