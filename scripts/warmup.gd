class_name Warmup
extends Node3D
## A browser builds a shader the first time something that needs it is drawn, and the
## game stops until it has (#32). This draws one small square of every kind of material
## in the scene for a few pictures at the start, under a plain cover, so that happens
## while the game is still loading instead of when the first enemies arrive.
##
## A material with a new mix of settings is picked up by itself as long as it is in the
## scene (hidden is fine) when the game starts; check_warmup.gd fails when one is not.
## A new kind of LIT material costs seconds of loading on a slow machine, so enemy
## hulls use the same settings as the jet's (assets/enemies/materials).

## Pictures the squares stay up.
const FRAMES := 3
const COVER_COLOUR := Color(0.38, 0.58, 0.82)

## The kinds drawn at the last start, for the self-test.
static var drawn_kinds := {}

var _frames_left := FRAMES


## Puts up the squares and the cover for everything under `root`.
func start(root: Node) -> void:
	drawn_kinds = {}
	var quad := QuadMesh.new()
	quad.size = Vector2(0.2, 0.2)
	for material: Material in materials_under(root):
		var kind := kind_of(material)
		if drawn_kinds.has(kind):
			continue
		drawn_kinds[kind] = true
		var square := Shapes.instance(quad, "Square%d" % drawn_kinds.size())
		square.material_override = material
		square.position.z = 1.0
		add_child(square)
	var layer := CanvasLayer.new()
	layer.layer = 10
	var cover := ColorRect.new()
	cover.color = COVER_COLOUR
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(cover)
	add_child(layer)


func _process(_delta: float) -> void:
	_frames_left -= 1
	if _frames_left < 0:
		queue_free()


## Every material used by a mesh under `root`, shown or hidden.
static func materials_under(root: Node) -> Array[Material]:
	var found: Array[Material] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children(true))
		var shown := node as MeshInstance3D
		if shown == null or shown.mesh == null:
			continue
		if shown.material_override != null:
			found.append(shown.material_override)
			continue
		for surface in shown.mesh.get_surface_count():
			var material := shown.get_active_material(surface)
			if material != null:
				found.append(material)
	return found


## The settings that decide which shader a material needs; its colours and texture
## pictures do not.
static func kind_of(material: Material) -> String:
	var base := material as BaseMaterial3D
	if base == null:
		return material.get_class()
	return "shading %d transparency %d cull %d blend %d billboard %d emission %d vertex %d texture %d" % [
			base.shading_mode, base.transparency, base.cull_mode, base.blend_mode, base.billboard_mode,
			int(base.emission_enabled), int(base.vertex_color_use_as_albedo), int(base.albedo_texture != null)]
