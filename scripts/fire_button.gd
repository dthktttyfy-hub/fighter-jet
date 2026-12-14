class_name FireButton
extends Control
## Touch firing: any finger the touch stick does not take fires while it is down.
##
## The drawn button in the lower-right corner only shows where the right thumb
## naturally rests; the whole screen outside the stick works, so a thumb that
## drifts off the button keeps firing. Steering and firing use separate fingers
## and work at the same time. A lifted or cancelled finger, a lost window focus
## or (in a browser) a hidden page stops the fire, the same way the stick lets go.
##
## The node must come after the touch stick in the scene. Input reaches later
## nodes first, so this button sees every new touch, including the ones the stick
## then takes; that lets a tap anywhere restart a finished run.

## A new finger touched the screen, wherever it landed.
signal touch_started

## Radius of the drawn button, in viewport units; the same size as the stick base.
const BUTTON_RADIUS := 96.0

var _fingers: Dictionary[int, bool] = {}
var _joystick: TouchJoystick
## Browser page listeners; kept here so the callbacks stay alive.
var _page_release_callback: JavaScriptObject


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	visible = args.has("--touch-ui") or DisplayServer.is_touchscreen_available()
	_listen_for_page_hidden()


func _input(event: InputEvent) -> void:
	if not event is InputEventScreenTouch:
		return
	var touch := event as InputEventScreenTouch
	visible = true
	if touch.pressed and not touch.canceled:
		touch_started.emit()
		if not _stick_takes(touch):
			_fingers[touch.index] = true
			queue_redraw()
	elif _fingers.erase(touch.index):
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED:
		release()


## True while at least one finger fires.
func is_held() -> bool:
	return not _fingers.is_empty()


## Stops all touch fire, and releases a fire key that the page may never report
## as lifted once it has lost focus.
func release() -> void:
	_fingers.clear()
	Input.action_release("fire")
	queue_redraw()


## Centre of the drawn button: the stick's centre mirrored to the right side.
func button_centre() -> Vector2:
	var stick := _stick()
	var view := get_viewport_rect().size
	if stick == null:
		return Vector2(view.x - 40.0 - BUTTON_RADIUS, view.y - 40.0 - BUTTON_RADIUS)
	var centre := stick.base_centre()
	return Vector2(view.x - centre.x, centre.y)


func _stick_takes(touch: InputEventScreenTouch) -> bool:
	var stick := _stick()
	if stick == null:
		return false
	# The stick may have seen this touch already or may see it next; either way
	# the finger it takes only steers.
	return stick.holds(touch.index) or stick.would_grab(touch.position)


func _stick() -> TouchJoystick:
	if _joystick == null or not is_instance_valid(_joystick):
		_joystick = get_tree().get_first_node_in_group("touch_joystick") as TouchJoystick
	return _joystick


## In a browser the engine reports no focus loss when the player switches tabs or
## apps, so the page tells us directly.
func _listen_for_page_hidden() -> void:
	if not OS.has_feature("web"):
		return
	var window := JavaScriptBridge.get_interface("window")
	var document := JavaScriptBridge.get_interface("document")
	if window == null or document == null:
		return
	_page_release_callback = JavaScriptBridge.create_callback(_on_page_hidden)
	window.addEventListener("blur", _page_release_callback)
	window.addEventListener("pagehide", _page_release_callback)
	document.addEventListener("visibilitychange", _page_release_callback)


func _on_page_hidden(_args: Array) -> void:
	release()


func _draw() -> void:
	var centre := button_centre()
	var held := is_held()
	draw_circle(centre, BUTTON_RADIUS, Color(1.0, 0.8, 0.2, 0.3 if held else 0.1))
	draw_arc(centre, BUTTON_RADIUS - 1.5, 0.0, TAU, 64,
			Color(1.0, 0.85, 0.35, 0.8 if held else 0.45), 3.0)
	var font := ThemeDB.fallback_font
	var size := 34
	var text_width := font.get_string_size("FIRE", HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	draw_string(font, centre + Vector2(-text_width * 0.5, size * 0.35), "FIRE",
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, Color(1.0, 1.0, 1.0, 0.75))
