class_name Crystals
extends RefCounted
## The crystals a marked carrier drops: the pool, the drop, the slow fall and the
## pick-up circle. It does not decide what a pick-up does; Game starts the twin
## shots when collect() reports one.
##
## The temporary weapons a marked enemy drops fall the same way, from a pool of
## their own, each with its own icon.

const POOL_SIZE := 4
const SPEED := 3.0
const RADIUS := 0.45
const COLOUR := Color(0.35, 1.0, 0.95)
const LANCE := "lance"
const EMP := "emp"
const WEAPON_POOL_SIZE := 4
const WEAPON_COLOURS := {"lance": Color(1.0, 0.55, 0.15), "emp": Color(0.55, 0.65, 1.0)}
## Every pickup sits in an outlined badge of its own shape, so they are told apart
## without colour (#69): the crystal in a diamond, the lance in a triangle, the EMP
## in a hexagon. The badge is looks only: RADIUS alone decides a pick-up.
const BADGE_CORNERS := {"crystal": 4, "lance": 3, "emp": 6}
const BADGE_SIZES := {"crystal": 0.85, "lance": 1.25, "emp": 0.82}
const BADGE_LINE := Color(0.95, 0.97, 1.0)
const BADGE_EDGE := Color(0.02, 0.03, 0.08)

## Every pooled crystal, falling or not, in a fixed order.
var pool: Array[MeshInstance3D] = []
## The same for temporary weapons.
var weapons: Array[MeshInstance3D] = []

var _weapon_kinds: Array[String] = []
var _icons := {}
## The badge meshes by kind, thin and bold.
var _badges := {}
var _bold := false


## Builds the pool as children of `parent`.
func build(parent: Node3D) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = RADIUS
	mesh.height = RADIUS * 2.6
	mesh.radial_segments = 4
	mesh.rings = 2
	mesh.material = FlatMaterial.make(COLOUR)
	for kind: String in BADGE_CORNERS:
		_badges[kind] = [badge_mesh(kind, false), badge_mesh(kind, true)]
	for i in POOL_SIZE:
		var crystal := MeshInstance3D.new()
		crystal.name = "Crystal%d" % i
		crystal.mesh = mesh
		crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crystal.visible = false
		crystal.add_child(Shapes.instance(_badges["crystal"][0], "Badge"))
		parent.add_child(crystal)
		pool.append(crystal)
	for kind in [LANCE, EMP]:
		_icons[kind] = Shapes.merge(icon_parts(kind, 0.85), FlatMaterial.make(WEAPON_COLOURS[kind]))
	for i in WEAPON_POOL_SIZE:
		var weapon := Shapes.instance(_icons[LANCE], "Weapon%d" % i)
		weapon.visible = false
		weapon.add_child(Shapes.instance(_badges[LANCE][0], "Badge"))
		parent.add_child(weapon)
		weapons.append(weapon)
		_weapon_kinds.append(LANCE)


## A light outline between two dark ones, so it shows against sky and ground.
static func badge_mesh(kind: String, bold: bool) -> ArrayMesh:
	var outer: float = BADGE_SIZES[kind]
	var corners: int = BADGE_CORNERS[kind]
	var line := 0.2 if bold else 0.1
	var edge := 0.12 if bold else 0.07
	# TorusMesh puts its first corner at the top once stood up, as the triangle needs.
	var light := Shapes.ring(outer - line, outer, Vector2.ZERO, corners)
	var mesh := Shapes.merge([light], FlatMaterial.make(BADGE_LINE))
	var dark := SurfaceTool.new()
	for part: Array in [Shapes.ring(outer, outer + edge, Vector2.ZERO, corners),
			Shapes.ring(outer - line - edge, outer - line, Vector2.ZERO, corners)]:
		dark.append_from(part[0], 0, part[1])
	dark.commit(mesh)
	mesh.surface_set_material(1, FlatMaterial.make(BADGE_EDGE))
	return mesh


## Bold badges are thicker, and the crystals under them stand still.
func set_bold(bold: bool) -> void:
	_bold = bold
	for crystal in pool:
		(crystal.get_node("Badge") as MeshInstance3D).mesh = _badges["crystal"][int(bold)]
		if bold:
			crystal.rotation.y = 0.0
			(crystal.get_node("Badge") as MeshInstance3D).rotation.y = 0.0
	for i in weapons.size():
		(weapons[i].get_node("Badge") as MeshInstance3D).mesh = _badges[_weapon_kinds[i]][int(bold)]


## The lance is an arrow; the EMP is two rings round a dot.
static func icon_parts(kind: String, size: float) -> Array:
	if kind == LANCE:
		return [Shapes.prism(Vector2(0.6, 0.55) * size, Vector2(0.0, 0.32) * size),
			Shapes.box(Vector2(0.18, 0.75) * size, Vector2(0.0, -0.28) * size)]
	return [Shapes.ring(0.36 * size, 0.46 * size), Shapes.ring(0.18 * size, 0.26 * size),
		Shapes.ring(0.01, 0.09 * size)]


func drop_weapon(at: Vector2, kind: String) -> bool:
	for i in weapons.size():
		if not weapons[i].visible:
			_weapon_kinds[i] = kind
			weapons[i].mesh = _icons[kind]
			(weapons[i].get_node("Badge") as MeshInstance3D).mesh = _badges[kind][int(_bold)]
			weapons[i].position = Vector3(at.x, at.y, 0.0)
			weapons[i].visible = true
			weapons[i].reset_physics_interpolation()
			return true
	return false


## The kinds of every weapon touching the jet; each is taken.
func collect_weapons(at: Vector2, radius: float) -> Array[String]:
	var taken: Array[String] = []
	for i in weapons.size():
		var weapon := weapons[i]
		if weapon.visible and Vector2(weapon.position.x, weapon.position.y).distance_to(at) \
				<= RADIUS + radius:
			weapon.visible = false
			taken.append(_weapon_kinds[i])
	return taken


func active_weapons() -> Array[MeshInstance3D]:
	var falling: Array[MeshInstance3D] = []
	for weapon in weapons:
		if weapon.visible:
			falling.append(weapon)
	return falling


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
		if not _bold:
			crystal.rotation.y += 3.0 * delta
			# The badge does not spin with it.
			(crystal.get_node("Badge") as MeshInstance3D).rotation.y = -crystal.rotation.y
		if crystal.position.y < Playfield.BOTTOM_Y:
			crystal.visible = false
	for weapon in weapons:
		if weapon.visible:
			weapon.position.y -= SPEED * delta
			if weapon.position.y < Playfield.BOTTOM_Y:
				weapon.visible = false


## Picks up every crystal touching a jet at `at` with a hit circle of `radius`,
## and returns how many it took.
## The magnet: every falling crystal or weapon within `reach` of `at` flies towards it.
func attract(at: Vector2, reach: float, distance: float) -> void:
	for crystal in pool + weapons:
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
	for crystal in pool + weapons:
		crystal.visible = false
