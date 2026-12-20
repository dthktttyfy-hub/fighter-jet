class_name Landscape
extends Node3D
## The ground far under the clouds (#64): one strip for each level, and a landmark
## that comes into view before the boss. One atlas for all of it, drawn by
## tools/make_landscapes.py, so nothing is loaded in the middle of a run. It is
## only picture: nothing here can be hit, and nothing in the game reads it.
##
## The strip changes only when a level starts.

const ATLAS := preload("res://assets/landscapes/atlas.png")
const NAMES: Array[String] = ["dawn coast", "wind farms", "river delta", "volcanic ridges", "night citadel"]
const CELLS := 10
const CELL_PIXELS := Vector2(360.0, 720.0)
## The world size of one cell: the width of the view and a little more.
const CELL_SIZE := Vector2(12.25, 22.5)
## Taller than the view, so it is covered at every scroll position.
const SHEET_HEIGHT := 24.5
const SCROLL_SPEED := 0.5
const DEPTH := -30.0
## The landmark appears with this wave, or with the boss if that comes first.
const LANDMARK_WAVE := 3
const LANDMARK_START_Y := 22.0
const LANDMARK_REST_Y := 3.0
const LANDMARK_SPEED := 2.0

@export var game_path := NodePath("../Game")

## Which strip is shown, 0 to 4.
var strip := 0

var _game: Game
var _ground: MeshInstance3D
var _mark: MeshInstance3D
var _scrolled := 0.0


func _ready() -> void:
	_game = get_node(game_path) as Game
	_ground = _sheet(Vector2(CELL_SIZE.x, SHEET_HEIGHT), DEPTH, false)
	_mark = _sheet(CELL_SIZE, DEPTH + 0.5, true)
	_game.level_started.connect(show_level)
	show_level(maxi(_game.level, 1))


func _process(delta: float) -> void:
	advance(delta)


## Changes to the strip of level `number` and takes the landmark away.
func show_level(number: int) -> void:
	strip = clampi(number - 1, 0, NAMES.size() - 1)
	_mark.visible = false
	_mark.position.y = LANDMARK_START_Y
	_set_cell(_mark, NAMES.size() + strip, 1.0)
	advance(0.0)


func landmark_shown() -> bool:
	return _mark.visible


## How far down its repeat the strip is, in world units.
func scrolled() -> float:
	return _scrolled


func advance(delta: float) -> void:
	_scrolled = fposmod(_scrolled + SCROLL_SPEED * delta, CELL_SIZE.y)
	_set_cell(_ground, strip, SHEET_HEIGHT / CELL_SIZE.y)
	var material := _ground.material_override as StandardMaterial3D
	material.uv1_offset.y = -_scrolled / CELL_SIZE.y
	if not _mark.visible and (_game.mission.wave >= LANDMARK_WAVE or _game.mission.phase == Mission.Phase.BOSS):
		_mark.visible = true
	if _mark.visible:
		_mark.position.y = move_toward(_mark.position.y, LANDMARK_REST_Y, LANDMARK_SPEED * delta)


func _sheet(size: Vector2, depth: float, clear: bool) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = ATLAS
	# Dimmed, so that nothing on the ground reads as a ship or a shot.
	material.albedo_color = Color(0.8, 0.8, 0.8, 0.7 if clear else 1.0)
	if clear:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var sheet := MeshInstance3D.new()
	sheet.mesh = quad
	sheet.material_override = material
	sheet.position.z = depth
	sheet.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(sheet)
	return sheet


## Points a sheet at one cell of the atlas, half a texel in from its sides so the
## neighbour never shows. `tall` is how many cell heights the sheet covers.
func _set_cell(sheet: MeshInstance3D, cell: int, tall: float) -> void:
	var material := sheet.material_override as StandardMaterial3D
	var inset := 0.5 / CELL_PIXELS.x
	material.uv1_scale = Vector3((1.0 - 2.0 * inset) / CELLS, tall, 1.0)
	material.uv1_offset.x = (cell + inset) / CELLS
