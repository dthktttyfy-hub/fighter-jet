class_name OptionsScreen
extends Control
## The preflight screen (#68): a pad that shows what the touch stick would read,
## the choice between Standard and Fine, and Reset. It opens in the first seconds
## of a run (the flight waits and starts afresh) and from the hangar.
##
## It covers everything and takes every press while open. Keyboard and gamepad
## move with the `move_*` actions, press with fire or Enter, and leave with H or
## gamepad Y.

const STANDARD := "standard"
const FINE := "fine"
const RESET := "reset"
const BACK := "back"
const SYMBOLS := "symbols"
const MOTION := "motion"
const STORY := "story"

const PAD := Rect2(140.0, 180.0, 440.0, 420.0)
const COVER := Color(0.03, 0.05, 0.1, 0.98)
const ITEM := Color(0.1, 0.16, 0.27)
const ACCENT := Color(0.45, 0.88, 1.0)
const GOLD := Color(1.0, 0.85, 0.3)
const SOFT := Color(0.72, 0.82, 0.95)

@export var game_path := NodePath("../../Game")

var areas: Dictionary[String, Rect2] = {
	STANDARD: Rect2(32.0, 690.0, 321.0, 96.0),
	FINE: Rect2(367.0, 690.0, 321.0, 96.0),
	SYMBOLS: Rect2(32.0, 890.0, 321.0, 96.0),
	MOTION: Rect2(367.0, 890.0, 321.0, 96.0),
	STORY: Rect2(32.0, 1000.0, 656.0, 96.0),
	RESET: Rect2(32.0, 1130.0, 321.0, 96.0),
	BACK: Rect2(367.0, 1130.0, 321.0, 96.0),
}

var _game: Game
var _cursor := BACK
var _show_cursor := true
## The finger on the pad (-1 none, -2 the mouse), where it landed and where it is.
var _finger := -1
var _anchor := Vector2.ZERO
var _at := Vector2.ZERO
var _opened_in := -1
var _box := StyleBoxFlat.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game = get_node(game_path) as Game
	_game.options_opened.connect(_on_opened)
	_box.set_corner_radius_all(14)
	_show_cursor = not DisplayServer.is_touchscreen_available()
	visible = false


## What the pad reads: the movement vector the stick would give for this finger,
## or else what the keys or the gamepad hold.
func reading() -> Vector2:
	if _finger != -1:
		return TouchJoystick.direction_for_offset(_at - _anchor, _game.settings.fine)
	return Input.get_vector("move_left", "move_right", "move_down", "move_up")


## The reading in words: "RIGHT 36%", "UP LEFT 100%" or "STILL".
static func reading_text(vector: Vector2) -> String:
	if vector == Vector2.ZERO:
		return "STILL"
	var words := PackedStringArray()
	# A slant counts once it is more than a quarter of the way to the other axis.
	var limit := vector.length() * sin(PI / 8.0)
	if absf(vector.y) > limit:
		words.append("UP" if vector.y > 0.0 else "DOWN")
	if absf(vector.x) > limit:
		words.append("RIGHT" if vector.x > 0.0 else "LEFT")
	return "%s %d%%" % [" ".join(words), roundi(vector.length() * 100.0)]


func rows() -> Array[Array]:
	return [[STANDARD, FINE], [SYMBOLS, MOTION], [STORY], [RESET, BACK]]


func _process(_delta: float) -> void:
	visible = _game.options_open
	if not visible:
		return
	queue_redraw()
	if Engine.get_process_frames() == _opened_in:
		return
	var across := int(Input.is_action_just_pressed("move_right")) - int(Input.is_action_just_pressed("move_left"))
	var down := int(Input.is_action_just_pressed("move_down")) - int(Input.is_action_just_pressed("move_up"))
	if Input.is_action_just_pressed("hangar"):
		_press_item(BACK)
	elif across != 0 or down != 0:
		_move_cursor(across, down)
	elif Input.is_action_just_pressed("fire") or Input.is_action_just_pressed("restart"):
		_show_cursor = true
		_press_item(_cursor)


func _input(event: InputEvent) -> void:
	if not _game.options_open:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		# Every touch is used up, so nothing steers or fires behind the screen.
		get_viewport().set_input_as_handled()
		if touch.pressed and not touch.canceled:
			_press(touch.position, touch.index)
		elif touch.index == _finger:
			_finger = -1
	elif event is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
		if (event as InputEventScreenDrag).index == _finger:
			_drag((event as InputEventScreenDrag).position)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		var click := event as InputEventMouseButton
		if click.button_index != MOUSE_BUTTON_LEFT:
			return
		get_viewport().set_input_as_handled()
		if click.pressed:
			_press(click.position, -2)
		elif _finger == -2:
			_finger = -1
	elif event is InputEventMouseMotion and _finger == -2:
		_drag((event as InputEventMouseMotion).position)


func _press(at: Vector2, finger: int) -> void:
	_show_cursor = false
	for id in areas:
		if areas[id].has_point(at):
			_cursor = id
			_press_item(id)
			return
	if PAD.has_point(at) and _finger == -1:
		_finger = finger
		_anchor = at
		_at = at


## The same as the stick: past full travel the middle follows the finger.
func _drag(at: Vector2) -> void:
	_at = at
	var offset := _at - _anchor
	if offset.length() > TouchJoystick.TRAVEL_RADIUS:
		_anchor = _at - offset.normalized() * TouchJoystick.TRAVEL_RADIUS


func _press_item(id: String) -> void:
	match id:
		STANDARD:
			_game.settings.choose("fine", false)
		FINE:
			_game.settings.choose("fine", true)
		SYMBOLS:
			_game.settings.choose("bold_symbols", not _game.settings.bold_symbols)
		MOTION:
			_game.settings.choose("reduced_motion", not _game.settings.reduced_motion)
		STORY:
			_game.settings.choose("story", not _game.settings.story)
		RESET:
			_game.settings.reset()
		BACK:
			_finger = -1
			_game.close_options()
			visible = false
	queue_redraw()


func _move_cursor(across: int, down: int) -> void:
	if _show_cursor:
		var all := rows()
		var row := 0
		var column := 0
		for i in all.size():
			if all[i].has(_cursor):
				row = i
				column = all[i].find(_cursor)
		if down != 0:
			row = clampi(row + down, 0, all.size() - 1)
		_cursor = all[row][clampi(column + across, 0, all[row].size() - 1)]
	_show_cursor = true


func _on_opened() -> void:
	_finger = -1
	_cursor = BACK
	_opened_in = Engine.get_process_frames()
	visible = true


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COVER)
	_text("CONTROLS", Vector2(0.0, 90.0), size.x, 44, Color.WHITE)
	_text("Slide a thumb in the box to try the touch stick", Vector2(0.0, 136.0), size.x, 22, SOFT)
	draw_rect(PAD, Color(0.07, 0.11, 0.19))
	draw_rect(PAD, ACCENT, false, 3.0)
	var vector := reading()
	var centre := PAD.get_center()
	draw_arc(centre, 160.0, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.15), 2.0)
	if vector != Vector2.ZERO:
		# +y is up in the game and down on the screen.
		var tip := centre + Vector2(vector.x, -vector.y) * 160.0
		draw_line(centre, tip, GOLD, 8.0)
		draw_circle(tip, 16.0, GOLD)
	draw_circle(centre, 8.0, Color.WHITE)
	if _finger != -1:
		draw_arc(_anchor, TouchJoystick.TRAVEL_RADIUS, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.35), 3.0)
		draw_circle(_at, TouchJoystick.KNOB_RADIUS, Color(1.0, 1.0, 1.0, 0.25))
	_text(reading_text(vector), Vector2(0.0, 646.0), size.x, 36, GOLD)
	_draw_choice(STANDARD, "STANDARD", not _game.settings.fine)
	_draw_choice(FINE, "FINE", _game.settings.fine)
	_text("Fine moves the jet more gently over the first half of the stick.", Vector2(0.0, 822.0), size.x, 20, SOFT)
	_text("Full speed is the same. Keyboard and gamepad are not changed.", Vector2(0.0, 850.0), size.x, 20, SOFT)
	_draw_choice(SYMBOLS, "BOLD SYMBOLS: %s" % ("ON" if _game.settings.bold_symbols else "OFF"),
			_game.settings.bold_symbols, 26)
	_draw_choice(MOTION, "BOSS MOTION: %s" % ("LESS" if _game.settings.reduced_motion else "FULL"),
			_game.settings.reduced_motion, 26)
	_draw_choice(STORY, "STORY CAPTIONS: %s" % ("ON" if _game.settings.story else "OFF"), _game.settings.story, 26)
	_draw_choice(RESET, "RESET", false)
	_draw_choice(BACK, "BACK", false)


func _draw_choice(id: String, label: String, chosen: bool, font_size := 30) -> void:
	var at_cursor := _show_cursor and _cursor == id
	_box.bg_color = ITEM
	_box.border_color = Color.WHITE if at_cursor else (GOLD if chosen else ACCENT)
	_box.set_border_width_all(5 if at_cursor or chosen else 2)
	draw_style_box(_box, areas[id])
	_text(label, areas[id].position + Vector2(0.0, 60.0), areas[id].size.x, font_size, GOLD if chosen else Color.WHITE)


func _text(text: String, at: Vector2, width: float, font_size: int, colour: Color) -> void:
	draw_string(ThemeDB.fallback_font, at, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, colour)
