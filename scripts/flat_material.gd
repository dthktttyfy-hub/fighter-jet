class_name FlatMaterial
extends RefCounted
## The one way the game makes a plain, unlit colour: shots, crystals, bursts and
## the carrier mark all use it, so they look the same on every renderer.


static func make(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = colour
	return material
