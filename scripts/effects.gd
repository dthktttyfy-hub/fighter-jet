class_name Effects
extends RefCounted
## The fading bursts where a ship breaks up, the boss is hit or the jet is lost.
## Pure looks: it knows nothing about the rules and reports nothing.

const BURST_TIME := 0.3
const POOL_SIZE := 12
const COLOUR := Color(1.0, 0.55, 0.1)

var _bursts: Array[MeshInstance3D] = []
var _age: PackedFloat32Array = []
var _size: PackedFloat32Array = []


## Builds the pool as children of `parent`.
func build(parent: Node3D) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 16
	mesh.rings = 8
	for i in POOL_SIZE:
		var burst := MeshInstance3D.new()
		burst.name = "Burst%d" % i
		burst.mesh = mesh
		# Each burst fades on its own, so each has its own material.
		var material := FlatMaterial.make(COLOUR)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		burst.material_override = material
		burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		burst.visible = false
		parent.add_child(burst)
		_bursts.append(burst)
	_age.resize(POOL_SIZE)
	_size.resize(POOL_SIZE)


## Starts a burst of `size` (1.0 is a ship) at `at`; it fades by itself.
func start(at: Vector2, size: float) -> void:
	for i in _bursts.size():
		var burst := _bursts[i]
		if burst.visible:
			continue
		burst.position = Vector3(at.x, at.y, 0.5)
		burst.scale = Vector3.ONE * 0.4 * size
		burst.visible = true
		burst.reset_physics_interpolation()
		_age[i] = 0.0
		_size[i] = size
		return


func update(delta: float) -> void:
	for i in _bursts.size():
		var burst := _bursts[i]
		if not burst.visible:
			continue
		_age[i] += delta
		var progress := _age[i] / BURST_TIME
		if progress >= 1.0:
			burst.visible = false
			continue
		burst.scale = Vector3.ONE * lerpf(0.4, 1.6, progress) * _size[i]
		var material := burst.material_override as StandardMaterial3D
		material.albedo_color.a = 1.0 - progress * progress


func active_count() -> int:
	var count := 0
	for burst in _bursts:
		if burst.visible:
			count += 1
	return count


func clear() -> void:
	for burst in _bursts:
		burst.visible = false
