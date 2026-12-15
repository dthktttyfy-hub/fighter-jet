class_name Scout
extends Enemy
## The Vesper Scout (docs/ENEMY_VESPER_SCOUT.md): flies straight down the screen,
## drifting sideways if its formation says so. Worth 10 points. A carrier wears a
## gold ring and diamond, and drops a crystal when it is shot down.

const RADIUS := 0.55
const POINTS := 10
## Units a second down the screen.
const SPEED := 7.0
const VISUAL := preload("res://assets/enemies/vesper_scout/vesper_scout_visual.tscn")
const CARRIER_COLOUR := Color(1.0, 0.85, 0.2)

## Sideways speed in units a second.
var drift := 0.0

var _mark: Node3D


func _init() -> void:
	radius = RADIUS
	points = POINTS
	# Movement and hits stay on this node; the ship is only its looks.
	var ship := VISUAL.instantiate()
	ship.name = "Ship"
	add_child(ship)
	_mark = _build_carrier_mark()
	add_child(_mark)
	visible = false


## Launches the scout at `start`. A `carrier` is marked and drops a crystal.
func launch_scout(start: Vector2, sideways: float, carrier: bool) -> void:
	launch(start)
	drift = sideways
	drops_crystal = carrier
	_mark.visible = carrier


func step(delta: float) -> void:
	from = at()
	position.y -= SPEED * delta
	position.x += drift * delta
	# A scout that gets past costs nothing; it just leaves, and a carrier that
	# gets away takes its crystal with it.
	if position.y < Playfield.BOTTOM_Y:
		visible = false


## A gold ring around the scout, with a gold diamond on its back. Shape, not just colour.
func _build_carrier_mark() -> Node3D:
	var mark := Node3D.new()
	mark.name = "Mark"
	mark.visible = false
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.72
	ring_mesh.outer_radius = 0.86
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
