class_name Scout
extends Enemy
## The Vesper Scout (docs/ENEMY_VESPER_SCOUT.md): flies straight down the screen,
## swaying from side to side if its formation says so (a row sways as one piece:
## every scout of it has the same age, so they all sway together). Worth 10
## points. A carrier wears a gold ring and diamond, and drops a crystal when it is
## shot down.

const RADIUS := 0.55
const POINTS := 10
## Units a second down the screen at pace 1 (level 1).
const SPEED := 7.0
## Seconds one full sway takes, from side to side and back.
const SWAY_PERIOD := 2.4
const VISUAL := preload("res://assets/enemies/vesper_scout/vesper_scout_visual.tscn")
const CARRIER_COLOUR := Color(1.0, 0.85, 0.2)
## Half the drawn width of the ship (the model is 1.22 wide), and of a carrier,
## whose gold ring is wider. Playfield.side_limit() turns these into x limits.
const DRAWN_HALF_WIDTH := 0.61
const CARRIER_RING_OUTER := 0.86
const CARRIER_HALF_WIDTH := CARRIER_RING_OUTER

## How far the ship sways each way. Zero flies straight down; a negative number
## starts the sway to the left.
var sway := 0.0
## The temporary weapon this marked scout drops ("" for none).
var weapon := ""

var _mark: Node3D
var _centre_x := 0.0
var _age := 0.0
var _speed := SPEED
var _weapon_mark: MeshInstance3D
static var _weapon_marks := {}


func _init() -> void:
	radius = RADIUS
	points = POINTS
	# Movement and hits stay on this node; the ship is only its looks.
	var ship := VISUAL.instantiate()
	ship.name = "Ship"
	add_child(ship)
	_mark = _build_carrier_mark()
	add_child(_mark)
	_weapon_mark = Shapes.instance(null, "WeaponMark")
	_weapon_mark.position.z = 0.6
	_weapon_mark.visible = false
	add_child(_weapon_mark)
	visible = false


## Launches the scout at `start`. A `carrier` is marked and drops a crystal.
## `amplitude` is its sway (see above), `pace` the level's factor on its speed.
func launch_scout(start: Vector2, amplitude: float, carrier: bool, pace := 1.0,
		carries := "") -> void:
	launch(start)
	sway = amplitude
	_centre_x = start.x
	_age = 0.0
	_speed = SPEED * pace
	drops_crystal = carrier
	weapon = carries
	half_width = drawn_half_width(carrier or carries != "")
	_mark.visible = carrier
	_weapon_mark.visible = carries != ""
	if carries != "":
		_weapon_mark.mesh = _weapon_mesh(carries)


## Half the width drawn for a scout, with the carrier ring when it has one.
static func drawn_half_width(carrier: bool) -> float:
	return CARRIER_HALF_WIDTH if carrier else DRAWN_HALF_WIDTH


## How far to the side of its centre line a sway puts a scout `age` seconds after
## it appeared. The one formula: the ship and the checks both use it.
static func sway_offset(amplitude: float, age: float) -> float:
	return amplitude * sin(TAU * age / SWAY_PERIOD)


func step(delta: float, _jet_at: Vector2) -> void:
	from = at()
	position.y -= _speed * delta
	_age += delta
	position.x = _centre_x + sway_offset(sway, _age)
	# A scout that gets past costs nothing; it just leaves, and a carrier that
	# gets away takes its crystal with it.
	if position.y < Playfield.BOTTOM_Y:
		visible = false


## A diamond frame around the scout with the weapon's icon on its back: the four
## corners tell it apart from the round crystal carrier.
static func _weapon_mesh(kind: String) -> ArrayMesh:
	if not _weapon_marks.has(kind):
		var parts := Crystals.icon_parts(kind, 0.6)
		parts.append(Shapes.ring(0.74, CARRIER_RING_OUTER, Vector2.ZERO, 4))
		_weapon_marks[kind] = Shapes.merge(parts, FlatMaterial.make(Crystals.WEAPON_COLOURS[kind]))
	return _weapon_marks[kind]


## A gold ring around the scout, with a gold diamond on its back. Shape, not just colour.
func _build_carrier_mark() -> Node3D:
	var mark := Node3D.new()
	mark.name = "Mark"
	mark.visible = false
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.72
	ring_mesh.outer_radius = CARRIER_RING_OUTER
	ring_mesh.rings = 20
	ring_mesh.ring_segments = 6
	ring_mesh.material = FlatMaterial.make(CARRIER_COLOUR)
	ring.mesh = ring_mesh
	ring.rotation.x = PI / 2.0
	ring.position.z = 0.3
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.add_child(ring)
	var gem := MeshInstance3D.new()
	var gem_mesh := SphereMesh.new()
	gem_mesh.radius = 0.22
	gem_mesh.height = 0.6
	gem_mesh.radial_segments = 4
	gem_mesh.rings = 2
	gem_mesh.material = FlatMaterial.make(CARRIER_COLOUR)
	gem.mesh = gem_mesh
	gem.position.z = 0.6
	gem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.add_child(gem)
	return mark
