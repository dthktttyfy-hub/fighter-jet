class_name Crystals
extends RefCounted
## The crystals a marked carrier drops: the pool, the drop, the slow fall and the
## pick-up circle. It does not decide what a pick-up does; Game starts the twin
## shots when collect() reports one.

const POOL_SIZE := 4
const SPEED := 3.0
const RADIUS := 0.45
const COLOUR := Color(0.35, 1.0, 0.95)

## Every pooled crystal, falling or not, in a fixed order.
var pool: Array[MeshInstance3D] = []


## Builds the pool as children of `parent`.
func build(parent: Node3D) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = RADIUS
	mesh.height = RADIUS * 2.6
	mesh.radial_segments = 4
	mesh.rings = 2
	mesh.material = FlatMaterial.make(COLOUR)
	for i in POOL_SIZE:
		var crystal := MeshInstance3D.new()
		crystal.name = "Crystal%d" % i
		crystal.mesh = mesh
		crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crystal.visible = false
		parent.add_child(crystal)
		pool.append(crystal)


## Starts a crystal falling from `at`. Returns false when all are falling.
func drop(at: Vector2) -> bool:
	for crystal in pool:
		if not crystal.visible:
			crystal.position = Vector3(at.x, at.y, 0.0)
			crystal.visible = true
			crystal.reset_physics_interpolation()
			return true
	return false


## Lets every falling crystal fall and turn for one tick; one that leaves under
## the bottom edge is gone.
func step(delta: float) -> void:
	for crystal in pool:
		if not crystal.visible:
			continue
		crystal.position.y -= SPEED * delta
		crystal.rotation.y += 3.0 * delta
		if crystal.position.y < Playfield.BOTTOM_Y:
			crystal.visible = false


## Picks up every crystal touching a jet at `at` with a hit circle of `radius`,
## and returns how many it took.
## The magnet: every falling crystal within `reach` of `at` flies towards it.
func attract(at: Vector2, reach: float, distance: float) -> void:
	for crystal in pool:
		var here := Vector2(crystal.position.x, crystal.position.y)
		if crystal.visible and here.distance_to(at) <= reach:
			here = here.move_toward(at, distance)
			crystal.position = Vector3(here.x, here.y, crystal.position.z)


func collect(at: Vector2, radius: float) -> int:
	var taken := 0
	for crystal in pool:
		if crystal.visible and Vector2(crystal.position.x, crystal.position.y).distance_to(at) \
				<= RADIUS + radius:
			crystal.visible = false
			taken += 1
	return taken


func active() -> Array[MeshInstance3D]:
	var falling: Array[MeshInstance3D] = []
	for crystal in pool:
		if crystal.visible:
			falling.append(crystal)
	return falling


func clear() -> void:
	for crystal in pool:
		crystal.visible = false
