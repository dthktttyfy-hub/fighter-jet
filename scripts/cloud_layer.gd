class_name CloudLayer
extends MeshInstance3D
## A cloud sheet that drifts down the screen and repeats without a visible seam.
##
## The sheet is one pattern repeat taller than the view. It slides down by one
## repeat, then jumps back up by exactly that much, which looks identical.

## Extra width so the sheet's edges never show at the sides of the screen.
const SIDE_MARGIN := 1.0

## Downward speed in units per second.
@export var scroll_speed := 1.0
## Size of one square repeat of the cloud texture, in world units.
@export var tile_size := 16.0

var _scrolled := 0.0


func _ready() -> void:
	var sheet := QuadMesh.new()
	sheet.size = Playfield.VIEW_SIZE + Vector2(SIDE_MARGIN, tile_size)
	mesh = sheet
	var material := material_override as StandardMaterial3D
	material.uv1_scale = Vector3(sheet.size.x / tile_size, sheet.size.y / tile_size, 1.0)
	# Scrolling runs every drawn frame, so it needs no physics smoothing. Smoothing
	# would also smear the jump back to the top.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	advance(0.0)


func _process(delta: float) -> void:
	advance(delta)


## Moves the sheet down by [param delta] seconds of travel.
func advance(delta: float) -> void:
	_scrolled = fposmod(_scrolled + scroll_speed * delta, tile_size)
	position.y = tile_size * 0.5 - _scrolled
