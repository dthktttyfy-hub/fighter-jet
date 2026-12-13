extends SceneTree

const VISUAL := "res://scenes/player/nighthawk_visual.tscn"


func _initialize() -> void:
	call_deferred("check_visual")


func check_visual() -> void:
	var packed := load(VISUAL) as PackedScene
	if packed == null:
		fail("Missing imported visual")
		return
	var visual := packed.instantiate() as Node3D
	root.add_child(visual)
	var meshes := visual.find_children("*", "MeshInstance3D", true, false)
	if meshes.size() != 1 or not visual.find_children("*", "CollisionObject3D", true, false).is_empty():
		fail("Visual needs one mesh and zero collision objects")
		return
	var instance := meshes[0] as MeshInstance3D
	var mesh := instance.mesh
	if mesh == null or mesh.get_surface_count() != 2:
		fail("Expected the painted skin and glazing surfaces")
		return
	var triangles := 0
	var bounds := AABB()
	var points := PackedVector3Array()
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		if material == null or not material.vertex_color_use_as_albedo or material.albedo_texture != null:
			fail("Expected texture-free vertex paint")
			return
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += int((vertices.size() if indices.is_empty() else indices.size()) / 3.0)
		for vertex in vertices:
			var point := instance.global_transform * vertex
			points.append(point)
			bounds = bounds.expand(point)
	if triangles <= 0 or triangles > 3000 or absf(bounds.size.x - 1.6) > 0.003:
		fail("Player art exceeds its geometry budget or has the wrong wingspan")
		return
	# The foremost point is the narrow centered nose. The dorsal fins face the camera.
	for point in points:
		if point.y > bounds.end.y - 0.02 and absf(point.x) > 0.035:
			fail("Visual is facing away from screen-up")
			return
		if point.z > bounds.end.z - 0.025 and point.y > -0.25:
			fail("Expected the highest features at the rear")
			return
	if bounds.end.y < 1.15 or bounds.end.z < 0.29:
		fail("Expected nose at +Y and dorsal fins at +Z")
		return
	print("PASS | %d triangles | 2 surfaces | %.3f wingspan | nose +Y, top +Z" % [triangles, bounds.size.x])
	quit(0)


func fail(message: String) -> void:
	push_error(message)
	quit(1)
