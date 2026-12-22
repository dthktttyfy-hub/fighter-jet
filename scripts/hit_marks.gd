class_name HitMarks
extends Control
## The mark a hit leaves at the jet for a moment (#69): an arrow on the side it
## came from with the symbol of what struck, and a broken shield when the shield
## took it. It only draws what Game.struck reports.
##
## The symbols differ by shape, so they read without colour. With bold symbols on
## they are white, larger, and stand still until they go instead of fading.

const TIME := 0.8
const BOLD_TIME := 1.2
## How far from the middle of the jet the arrow and the symbol sit, in pixels.
const ARROW_AT := 70.0
const ARROW_LONG := 22.0
const SYMBOL_AT := 152.0
const SYMBOL_RADIUS := 18.0
## The broken shield sits above the jet, past the symbol of a hit from ahead.
const SHIELD_AT := 240.0
const SHIELD_RADIUS := 30.0
## With bold symbols everything but the distances grows, and the dark edge gets wider.
const BOLD_GROW := 1.35
const EDGE := 4.0
const BOLD_EDGE := 6.0

const SHIP := "ship"
const SHOT := "shot"
const PULSE := "pulse"
const BOSS := "boss"

const DARK := Color(0.02, 0.03, 0.08)
const WARM := Color(1.0, 0.45, 0.35)

var source := ""
var absorbed := false
## From the jet towards what struck it, on the screen (+y is down).
var side := Vector2.UP

var _game: Game
var _player: Player
var _left := 0.0


func _init(game: Game) -> void:
	_game = game
	name = "HitMarks"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_game.struck.connect(show_hit)
	_game.run_started.connect(clear)
	_game.level_started.connect(func(_number: int) -> void: clear())
	_game.hangar_opened.connect(clear)


func _ready() -> void:
	_player = _game.get_node(_game.player_path) as Player


func show_hit(from: Vector2, what: String, shielded: bool) -> void:
	var offset := from - Vector2(_player.position.x, _player.position.y)
	# Something right on top of the jet counts as coming from ahead.
	side = Vector2(offset.x, -offset.y).normalized() if offset.length() > 0.01 else Vector2.UP
	source = what
	absorbed = shielded
	_left = BOLD_TIME if _game.settings.bold_symbols else TIME
	queue_redraw()


func step(delta: float) -> void:
	if _left <= 0.0:
		return
	_left = maxf(_left - delta, 0.0)
	queue_redraw()


func clear() -> void:
	_left = 0.0
	queue_redraw()


func is_showing() -> bool:
	return _left > 0.0


## How solid the mark is now: 1 when new, and all the time with bold symbols.
func strength() -> float:
	if _left <= 0.0:
		return 0.0
	return 1.0 if _game.settings.bold_symbols else minf(_left / (TIME * 0.5), 1.0)


func _draw() -> void:
	if _left <= 0.0:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var bold := _game.settings.bold_symbols
	var grow := BOLD_GROW if bold else 1.0
	var colour := Color.WHITE if bold else WARM
	var alpha := strength()
	var jet := camera.unproject_position(_player.position)
	var tip := jet + side * (ARROW_AT + ARROW_LONG)
	var across := side.orthogonal() * 26.0 * grow
	_shape(PackedVector2Array([tip, jet + side * ARROW_AT + across, jet + side * (ARROW_AT + 10.0),
			jet + side * ARROW_AT - across]), colour, alpha, bold)
	_symbol(_inside(jet + side * SYMBOL_AT), SYMBOL_RADIUS * grow, colour, alpha, bold)
	if absorbed:
		_broken_shield(_inside(jet + Vector2(0.0, -SHIELD_AT)), SHIELD_RADIUS * grow, alpha, bold)


## Keeps a symbol on the screen when the jet is at an edge.
func _inside(at: Vector2) -> Vector2:
	return at.clamp(Vector2(48.0, 48.0), size - Vector2(48.0, 48.0))


## A ship is a triangle pointing at the jet, a shot a dot, a pulse a ring with a
## dot, the boss a square.
func _symbol(at: Vector2, radius: float, colour: Color, alpha: float, bold: bool) -> void:
	match source:
		SHIP:
			var nose := -side * radius * 1.2
			var wing := side.orthogonal() * radius
			_shape(PackedVector2Array([at + nose, at + side * radius + wing, at + side * radius - wing]),
					colour, alpha, bold)
		SHOT:
			_disc(at, radius * 0.8, colour, alpha, bold)
		PULSE:
			draw_circle(at, radius + 5.0, Color(DARK, alpha))
			draw_arc(at, radius, 0.0, TAU, 32, Color(colour, alpha), 6.0)
			draw_circle(at, radius * 0.3, Color(colour, alpha))
		_:
			_shape(PackedVector2Array([at + Vector2(-radius, -radius), at + Vector2(radius, -radius),
					at + Vector2(radius, radius), at + Vector2(-radius, radius)]), colour, alpha, bold)


## Two halves of a shield with a jagged gap between them.
func _broken_shield(at: Vector2, radius: float, alpha: float, bold: bool) -> void:
	var gap := Vector2(radius * 0.22, 0.0)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for point: Vector2 in [Vector2(-0.05, -0.8), Vector2(-0.9, -0.9), Vector2(-0.8, 0.2), Vector2(-0.05, 1.0),
			Vector2(-0.3, 0.3), Vector2(0.15, -0.05), Vector2(-0.3, -0.35)]:
		left.append(at + point * radius - gap)
	for point: Vector2 in [Vector2(0.05, -0.8), Vector2(0.9, -0.9), Vector2(0.8, 0.2), Vector2(0.05, 1.0),
			Vector2(-0.2, 0.3), Vector2(0.25, -0.05), Vector2(-0.2, -0.35)]:
		right.append(at + point * radius + gap)
	_shape(left, Color.WHITE, alpha, bold)
	_shape(right, Color.WHITE, alpha, bold)


func _disc(at: Vector2, radius: float, colour: Color, alpha: float, bold: bool) -> void:
	draw_circle(at, radius + (BOLD_EDGE if bold else EDGE), Color(DARK, alpha))
	draw_circle(at, radius, Color(colour, alpha))


## A filled shape with a dark edge, thicker with bold symbols.
func _shape(points: PackedVector2Array, colour: Color, alpha: float, bold: bool) -> void:
	var closed := points.duplicate()
	closed.append(points[0])
	draw_polyline(closed, Color(DARK, alpha), 2.0 * (BOLD_EDGE if bold else EDGE))
	draw_colored_polygon(points, Color(colour, alpha))
