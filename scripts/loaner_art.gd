class_name LoanerArt
extends RefCounted
## The two loaner jets of Storm Run (#81), drawn in code. The five planes of the shop
## are built in Blender (art/planes/); these are plain slabs seen from above, so they
## need no model file, and the cards before launch draw the very same outlines.
##
## The mesh is the kind every plane has (docs/art/PLANES.md): one mesh with three
## surfaces (paint, glazing, exhaust) that use the Nighthawk's three materials with
## vertex colour and no texture, in model space: nose +Z, top +Y, wings along X.

const GRAPHITE := preload("res://assets/models/nighthawk_graphite.tres")
const GLAZING := preload("res://assets/models/nighthawk_glazing.tres")
const EXHAUST := preload("res://assets/models/nighthawk_exhaust.tres")

## Which surface a part is on.
const PAINT := 0
const CANOPY := 1
const NOZZLE := 2

## How wide each loaner is, in units: tip to tip.
const WINGSPANS := {Loaners.DART: 1.2, Loaners.BASTION: 2.1}

const _SIDE_SHADE := 0.3
const _DARK := Color(0.16, 0.19, 0.24)
const _GLASS := Color(0.12, 0.3, 0.42)
const _GLOW := Color(1.0, 0.62, 0.2)

static var _meshes: Dictionary[String, ArrayMesh] = {}


## The mesh of a loaner: built the first time it is asked for, then kept.
static func mesh(id: String) -> ArrayMesh:
	if _meshes.has(id):
		return _meshes[id]
	var surfaces: Array[SurfaceTool] = []
	for i in 3:
		var builder := SurfaceTool.new()
		builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces.append(builder)
	for part in parts(id):
		_slab(surfaces[part["surface"]], part)
	var built := ArrayMesh.new()
	for i in 3:
		# Indexed, like the models the planes are imported as (CheckFlight reads the indices).
		surfaces[i].index()
		surfaces[i].commit(built)
	built.surface_set_material(PAINT, GRAPHITE)
	built.surface_set_material(CANOPY, GLAZING)
	built.surface_set_material(NOZZLE, EXHAUST)
	_meshes[id] = built
	return built


## The slabs a jet is made of, each a convex outline seen from above (x across, z along
## the nose) with a height range; the right side is mirrored to the left.
static func parts(id: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for half in _halves(id):
		var outline: PackedVector2Array = half["outline"]
		found.append(_part(outline, half))
		if half.get("mirror", true):
			var left := PackedVector2Array()
			for i in outline.size():
				var point := outline[outline.size() - 1 - i]
				left.append(Vector2(-point.x, point.y))
			found.append(_part(left, half))
	return found


## One outline of a jet as it looks from above, for the card's picture: points in
## model space (x across, z along the nose), and its colour.
static func outlines(id: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for part in parts(id):
		found.append({"points": part["outline"], "colour": part["colour"], "surface": part["surface"]})
	return found


static func _part(outline: PackedVector2Array, half: Dictionary) -> Dictionary:
	return {"outline": outline, "y0": half["y0"], "y1": half["y1"], "colour": half["colour"],
			"surface": half["surface"]}


static func _halves(id: String) -> Array[Dictionary]:
	if id == Loaners.BASTION:
		return _bastion()
	return _dart()


## The Dart: a slim arrowhead with swept wings, in ice blue with amber nozzles.
static func _dart() -> Array[Dictionary]:
	var skin := Color(0.62, 0.86, 0.95)
	var edge := Color(0.93, 0.97, 1.0)
	return [
		{"outline": PackedVector2Array([Vector2(0.0, 0.95), Vector2(0.10, 0.45), Vector2(0.16, 0.10),
				Vector2(0.17, -0.55), Vector2(0.11, -0.70), Vector2(-0.11, -0.70), Vector2(-0.17, -0.55),
				Vector2(-0.16, 0.10), Vector2(-0.10, 0.45)]),
				"y0": -0.05, "y1": 0.10, "colour": skin, "surface": PAINT, "mirror": false},
		# The swept wings; the outer corner trails behind the tail.
		{"outline": PackedVector2Array([Vector2(0.13, 0.30), Vector2(0.60, -0.62), Vector2(0.60, -0.72),
				Vector2(0.15, -0.42)]),
				"y0": -0.02, "y1": 0.04, "colour": edge, "surface": PAINT},
		# A dark spine along the back, so the narrow jet reads as pointing up.
		{"outline": PackedVector2Array([Vector2(0.0, 0.30), Vector2(0.05, 0.10), Vector2(0.05, -0.55),
				Vector2(-0.05, -0.55), Vector2(-0.05, 0.10)]),
				"y0": 0.09, "y1": 0.13, "colour": _DARK, "surface": PAINT, "mirror": false},
		{"outline": PackedVector2Array([Vector2(0.0, 0.78), Vector2(0.075, 0.55), Vector2(0.07, 0.30),
				Vector2(-0.07, 0.30), Vector2(-0.075, 0.55)]),
				"y0": 0.08, "y1": 0.20, "colour": _GLASS, "surface": CANOPY, "mirror": false},
		{"outline": PackedVector2Array([Vector2(0.03, -0.70), Vector2(0.17, -0.70), Vector2(0.17, -0.76),
				Vector2(0.03, -0.76)]),
				"y0": 0.02, "y1": 0.04, "colour": _GLOW, "surface": NOZZLE},
	]


## The Bastion: a broad, heavy gunship with straight wings and a gun pod on each, in
## sand and brown with amber nozzles.
static func _bastion() -> Array[Dictionary]:
	var skin := Color(0.86, 0.66, 0.34)
	var wing := Color(0.62, 0.42, 0.2)
	var pod := Color(0.34, 0.25, 0.16)
	return [
		{"outline": PackedVector2Array([Vector2(0.0, 0.85), Vector2(0.12, 0.55), Vector2(0.24, 0.15),
				Vector2(0.26, -0.55), Vector2(0.18, -0.78), Vector2(-0.18, -0.78), Vector2(-0.26, -0.55),
				Vector2(-0.24, 0.15), Vector2(-0.12, 0.55)]),
				"y0": -0.06, "y1": 0.14, "colour": skin, "surface": PAINT, "mirror": false},
		{"outline": PackedVector2Array([Vector2(0.20, 0.20), Vector2(1.05, -0.15), Vector2(1.05, -0.62),
				Vector2(0.22, -0.58)]),
				"y0": -0.04, "y1": 0.05, "colour": wing, "surface": PAINT},
		# The gun pods reach ahead of the wing, where the three bolts begin.
		{"outline": PackedVector2Array([Vector2(0.12, 0.62), Vector2(0.32, 0.62), Vector2(0.32, -0.10),
				Vector2(0.12, -0.10)]),
				"y0": -0.07, "y1": 0.10, "colour": pod, "surface": PAINT},
		{"outline": PackedVector2Array([Vector2(0.0, 0.62), Vector2(0.09, 0.38), Vector2(0.08, 0.10),
				Vector2(-0.08, 0.10), Vector2(-0.09, 0.38)]),
				"y0": 0.13, "y1": 0.26, "colour": _GLASS, "surface": CANOPY, "mirror": false},
		{"outline": PackedVector2Array([Vector2(0.05, -0.78), Vector2(0.20, -0.78), Vector2(0.20, -0.86),
				Vector2(0.05, -0.86)]),
				"y0": 0.02, "y1": 0.05, "colour": _GLOW, "surface": NOZZLE},
	]


## A prism standing on `outline`: the top, the bottom and a wall on each side, all with
## the normals set by hand, so the winding never matters (the materials show both sides).
static func _slab(builder: SurfaceTool, part: Dictionary) -> void:
	var outline: PackedVector2Array = part["outline"]
	var colour: Color = part["colour"]
	var y0: float = part["y0"]
	var y1: float = part["y1"]
	var middle := Vector2.ZERO
	for point in outline:
		middle += point
	middle /= outline.size()
	var shade := colour.darkened(_SIDE_SHADE)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		_triangle(builder, [Vector3(middle.x, y1, middle.y), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y)],
				Vector3.UP, colour)
		_triangle(builder, [Vector3(middle.x, y0, middle.y), Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y)],
				Vector3.DOWN, shade)
		var out := (b - a).orthogonal()
		if out.dot(a - middle) < 0.0:
			out = -out
		var wall := Vector3(out.x, 0.0, out.y).normalized()
		_triangle(builder, [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y)], wall, shade)
		_triangle(builder, [Vector3(a.x, y0, a.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)], wall, shade)


static func _triangle(builder: SurfaceTool, corners: Array, normal: Vector3, colour: Color) -> void:
	for corner: Vector3 in corners:
		builder.set_color(colour)
		builder.set_normal(normal)
		builder.add_vertex(corner)
