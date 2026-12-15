class_name MuteButton
extends Control
## The sound on/off button at the top right (#39) and its keyboard key, M.
##
## It only asks SoundFx to mute or unmute and draws the answer: a speaker with
## waves when sound is on, the same speaker crossed out when it is off. A press on
## it is used up here, so it never fires, steers or restarts, whatever the other
## fingers are doing (the nodes after the stick and fire button see touches
## first, so this node comes after them in the scene). It never takes keyboard
## focus, so Space keeps firing.

## The touch area in viewport units: 96 x 96, above the 88 x 88 the issue asks for.
## Clear of the score and lives (y 32 to 93), the hint, the wave text, the boss bar
## (y 182, x 150 to 570) and the chain readout (x 32 to 230).
const AREA := Rect2(592.0, 100.0, 96.0, 96.0)
const ICON_COLOUR := Color(1.0, 1.0, 1.0, 0.9)
const MUTED_COLOUR := Color(1.0, 0.55, 0.45, 0.95)

@export var sound_path := NodePath("../../SoundFx")

var _sound: SoundFx
var _finger := -1


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	_sound = get_node_or_null(sound_path) as SoundFx
	if _sound != null:
		_sound.mute_changed.connect(func(_muted: bool) -> void: queue_redraw())


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.physical_keycode == KEY_M:
			_toggle()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and not touch.canceled:
			if _finger == -1 and AREA.has_point(touch.position):
				_finger = touch.index
				_toggle()
				get_viewport().set_input_as_handled()
		elif touch.index == _finger:
			_finger = -1
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if (event as InputEventScreenDrag).index == _finger:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var click := event as InputEventMouseButton
		# A touch also arrives as an emulated mouse click; the touch already did it.
		if click.device != InputEvent.DEVICE_ID_EMULATION and click.button_index == MOUSE_BUTTON_LEFT \
				and click.pressed and AREA.has_point(click.position):
			_toggle()
			get_viewport().set_input_as_handled()


func is_muted() -> bool:
	return _sound != null and _sound.muted


func _toggle() -> void:
	if _sound != null:
		_sound.toggle_muted()


func _draw() -> void:
	var centre := AREA.get_center()
	var muted := is_muted()
	draw_circle(centre, 36.0, Color(0.02, 0.03, 0.08, 0.45))
	var colour := MUTED_COLOUR if muted else ICON_COLOUR
	# The speaker: a box and a cone.
	draw_colored_polygon(PackedVector2Array([
			centre + Vector2(-20, -8), centre + Vector2(-9, -8), centre + Vector2(4, -20),
			centre + Vector2(4, 20), centre + Vector2(-9, 8), centre + Vector2(-20, 8)]), colour)
	if muted:
		draw_line(centre + Vector2(12, -10), centre + Vector2(28, 10), colour, 5.0, true)
		draw_line(centre + Vector2(28, -10), centre + Vector2(12, 10), colour, 5.0, true)
	else:
		draw_arc(centre + Vector2(4, 0), 13.0, -0.9, 0.9, 12, colour, 4.0, true)
		draw_arc(centre + Vector2(4, 0), 23.0, -0.9, 0.9, 16, colour, 4.0, true)
