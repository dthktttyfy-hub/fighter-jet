class_name RollButton
extends Control
## The barrel-roll button for touch screens (#47), above the fire button. Keyboard
## and gamepad use the `roll` action instead.
##
## It only remembers a press until Player asks for it (take_press()) and draws how
## long the next roll still takes. A press on it is used up here, so that finger
## never fires, steers or restarts; like the mute button it comes after the stick
## and the fire button in the scene, so it sees a touch first.

## Centre and radius in viewport units, 128 wide. Clear of the drawn fire button
## (centre 584, 1144, radius 96) and of the touch stick's area on the left.
const CENTRE := Vector2(616.0, 956.0)
const RADIUS := 64.0
const READY_COLOUR := Color(0.5, 0.9, 1.0, 0.85)
const WAIT_COLOUR := Color(0.5, 0.9, 1.0, 0.3)

@export var player_path := NodePath("../../Playfield/Player")

var _player: Player
var _finger := -1
var _pressed := false
## The readiness drawn last, so it is only drawn again when it changes.
var _shown := -1.0


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	_player = get_node(player_path) as Player
	visible = OS.get_cmdline_user_args().has("--touch-ui") \
			or DisplayServer.is_touchscreen_available()


func _process(_delta: float) -> void:
	var readiness := _player.roll_readiness()
	if readiness != _shown:
		_shown = readiness
		queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		visible = true
		if touch.pressed and not touch.canceled:
			# The newest finger wins, so one whose end the page never reported cannot
			# block the button.
			if has_button_at(touch.position):
				_finger = touch.index
				_pressed = true
				get_viewport().set_input_as_handled()
		elif touch.index == _finger:
			_finger = -1
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if (event as InputEventScreenDrag).index == _finger:
			get_viewport().set_input_as_handled()


## Forgets the finger and any press not yet used, as on an interruption.
func release() -> void:
	_finger = -1
	_pressed = false


## True once for every press since the last call.
func take_press() -> bool:
	var was_pressed := _pressed
	_pressed = false
	return was_pressed


static func has_button_at(at: Vector2) -> bool:
	return at.distance_to(CENTRE) <= RADIUS


func _draw() -> void:
	var ready_now := _shown >= 1.0
	draw_circle(CENTRE, RADIUS, Color(0.3, 0.7, 1.0, 0.18 if ready_now else 0.08))
	draw_arc(CENTRE, RADIUS - 2.0, 0.0, TAU, 48, WAIT_COLOUR, 3.0)
	# The ring fills up clockwise from the top until the next roll is ready.
	draw_arc(CENTRE, RADIUS - 2.0, -PI / 2.0, -PI / 2.0 + TAU * maxf(_shown, 0.0), 48, READY_COLOUR, 5.0)
	var font := ThemeDB.fallback_font
	var text_width := font.get_string_size("ROLL", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 28).x
	draw_string(font, CENTRE + Vector2(-text_width * 0.5, 10.0), "ROLL",
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 28, Color(1.0, 1.0, 1.0, 0.85 if ready_now else 0.4))
