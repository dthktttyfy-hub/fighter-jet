class_name Shapes
extends RefCounted
## Small builders for flat shapes made of several parts. The parts are merged into
## one mesh, so a new ship, lane or icon costs one node however it looks.


## One mesh out of [Mesh, Transform3D] parts, all with the same material.
static func merge(parts: Array, material: Material) -> ArrayMesh:
	var surface := SurfaceTool.new()
	for part in parts:
		surface.append_from(part[0], 0, part[1])
	var mesh := surface.commit()
	mesh.surface_set_material(0, material)
	return mesh


## A flat box of `size` at `at`, turned `turn` radians in the screen plane.
static func box(size: Vector2, at := Vector2.ZERO, turn := 0.0) -> Array:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, size.y, 0.05)
	return [mesh, _placed(at, turn)]


## A triangle of `size` with its point up before it is turned.
static func prism(size: Vector2, at := Vector2.ZERO, turn := 0.0) -> Array:
	var mesh := PrismMesh.new()
	mesh.size = Vector3(size.x, size.y, 0.05)
	return [mesh, _placed(at, turn)]


## A ring facing the camera. Four `corners` make it a diamond.
static func ring(inner: float, outer: float, at := Vector2.ZERO, corners := 24) -> Array:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = corners
	mesh.ring_segments = 4
	return [mesh, Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(at.x, at.y, 0.0))]


static func instance(mesh: Mesh, name: String) -> MeshInstance3D:
	var shown := MeshInstance3D.new()
	shown.name = name
	shown.mesh = mesh
	shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return shown


static func _placed(at: Vector2, turn: float) -> Transform3D:
	return Transform3D(Basis(Vector3.BACK, turn), Vector3(at.x, at.y, 0.0))
