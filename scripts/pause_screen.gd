class_name PauseScreen
extends Control
## Pause for a flight (#62): the icon under the sound button, Escape, P or gamepad
## Start, and by itself when the window or page loses focus. The whole tree stops,
## so ships, shots, timers and sounds stay exactly where they were. Only Resume goes
## on, after three beats with the field in view. Another interruption during the
## beats goes back to the pause and starts the beats again.
##
## Every held action is let go, both when the pause starts and when the flight goes
## on. Nothing is paid or saved here, and a pause does not survive a reload.
##
## This node runs while the tree is paused. It comes late in the scene, so it sees a
## press before the fire button and the stick do.

enum Mode { OFF, PAUSED, COUNTDOWN }

## Clear of the score, lives, sound button, boss bar and roll button.
const ICON_AREA := Rect2(592.0, 204.0, 96.0, 96.0)
const RESUME_AREA := Rect2(190.0, 700.0, 340.0, 112.0)
## Only in Boss practice.
const RETRY_AREA := Rect2(190.0, 836.0, 340.0, 96.0)
const EXIT_AREA := Rect2(190.0, 956.0, 340.0, 96.0)
const BEATS := 3
const BEAT_SECONDS := 0.7
const HELD_ACTIONS: Array[String] = ["move_left", "move_right", "move_up", "move_down", "fire", "roll"]

@export var game_path := NodePath("../../Game")

var mode := Mode.OFF

var _game: Game
var _left := 0.0
var _box := StyleBoxFlat.new()
var _page_callback: JavaScriptObject


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game = get_node(game_path) as Game
	_game.run_started.connect(close)
	_box.set_corner_radius_all(14)
	_box.bg_color = Color(0.1, 0.16, 0.27, 0.95)
	_box.border_color = Color(0.45, 0.88, 1.0)
	_box.set_border_width_all(3)
	_listen_for_page_hidden()


func _exit_tree() -> void:
	if mode != Mode.OFF:
		get_tree().paused = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED:
		# The picture tool runs in a window that may well not have the focus.
		if _game != null and not _taking_pictures():
			pause()


func _physics_process(delta: float) -> void:
	if mode != Mode.COUNTDOWN:
		return
	_left -= delta
	if _left <= 0.0:
		_resume()


func _process(_delta: float) -> void:
	# Read here, after the hangar button, so the same press cannot open the hangar.
	if mode == Mode.PAUSED and _game.practice and Input.is_action_just_pressed("hangar"):
		_game.exit_practice()
	queue_redraw()


## Stops the flight, or sends a countdown back to the start. False when there is no
## flight to stop.
func pause() -> bool:
	if mode == Mode.OFF:
		if _game.state != Game.State.PLAYING:
			return false
		get_tree().paused = true
		print("RUN pause")
	elif mode == Mode.COUNTDOWN:
		print("RUN pause")
	mode = Mode.PAUSED
	_release_held()
	return true


## The explicit Resume: the three beats start.
func start_countdown() -> void:
	if mode != Mode.PAUSED:
		return
	mode = Mode.COUNTDOWN
	_left = BEATS * BEAT_SECONDS
	print("RUN countdown")


## The number on screen during the beats: 3, 2, 1, or 0 outside them.
func beat() -> int:
	return ceili(_left / BEAT_SECONDS - 0.001) if mode == Mode.COUNTDOWN else 0


## Drops the pause without a countdown: a new run or practice fight starts.
func close() -> void:
	if mode != Mode.OFF:
		mode = Mode.OFF
		get_tree().paused = false


func _resume() -> void:
	_release_held()
	mode = Mode.OFF
	get_tree().paused = false
	print("RUN resume")


func _release_held() -> void:
	for group: String in ["touch_joystick", "fire_button", "roll_button"]:
		for node in get_tree().get_nodes_in_group(group):
			node.call("release")
	for action in HELD_ACTIONS:
		Input.action_release(action)


func _taking_pictures() -> bool:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shot"):
			return true
	return false


func _input(event: InputEvent) -> void:
	var at := Vector2.INF
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		at = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		at = event.position
	var key := event.is_action_pressed("pause")
	match mode:
		Mode.OFF:
			if _game.state == Game.State.PLAYING and (key or ICON_AREA.has_point(at)):
				pause()
				get_viewport().set_input_as_handled()
		Mode.PAUSED:
			if key or event.is_action_pressed("restart") or RESUME_AREA.has_point(at):
				start_countdown()
				get_viewport().set_input_as_handled()
			elif _game.practice and RETRY_AREA.has_point(at):
				get_viewport().set_input_as_handled()
				_game.retry_practice()
			elif _game.practice and EXIT_AREA.has_point(at):
				get_viewport().set_input_as_handled()
				_game.exit_practice()
		Mode.COUNTDOWN:
			if key or ICON_AREA.has_point(at):
				pause()
				get_viewport().set_input_as_handled()


## In a browser the engine does not reliably report that the player switched tabs or
## apps, so the page tells us directly.
func _listen_for_page_hidden() -> void:
	if not OS.has_feature("web"):
		return
	var window := JavaScriptBridge.get_interface("window")
	var document := JavaScriptBridge.get_interface("document")
	if window == null or document == null:
		return
	_page_callback = JavaScriptBridge.create_callback(_on_page_event)
	window.addEventListener("blur", _page_callback)
	window.addEventListener("pagehide", _page_callback)
	document.addEventListener("visibilitychange", _page_callback)


func _on_page_event(args: Array) -> void:
	# Coming back to the page is not an interruption.
	if args.size() > 0 and str(args[0].type) == "visibilitychange" \
			and not bool(JavaScriptBridge.eval("document.hidden", true)):
		return
	pause()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var ink := Color(0.02, 0.03, 0.08)
	if mode == Mode.OFF:
		if _game.state == Game.State.PLAYING:
			var centre := ICON_AREA.get_center()
			draw_circle(centre, 36.0, Color(ink, 0.45))
			draw_rect(Rect2(centre + Vector2(-15.0, -18.0), Vector2(10.0, 36.0)), Color(1, 1, 1, 0.9))
			draw_rect(Rect2(centre + Vector2(5.0, -18.0), Vector2(10.0, 36.0)), Color(1, 1, 1, 0.9))
		return
	if mode == Mode.COUNTDOWN:
		# No cover: the field has to be read before it moves again.
		draw_string_outline(font, Vector2(0.0, 640.0), str(beat()), HORIZONTAL_ALIGNMENT_CENTER, size.x,
				180, 20, ink)
		draw_string(font, Vector2(0.0, 640.0), str(beat()), HORIZONTAL_ALIGNMENT_CENTER, size.x, 180)
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.05, 0.35))
	draw_string_outline(font, Vector2(0.0, 660.0), "PAUSED", HORIZONTAL_ALIGNMENT_CENTER, size.x, 72, 12, ink)
	draw_string(font, Vector2(0.0, 660.0), "PAUSED", HORIZONTAL_ALIGNMENT_CENTER, size.x, 72)
	_button(RESUME_AREA, "RESUME", 46)
	if _game.practice:
		_button(RETRY_AREA, "RESTART AT BOSS 1" if _game.challenge else "RETRY", 30 if _game.challenge else 34)
		var leave := "EXIT STORM RUN" if _game.storm else "EXIT CHALLENGE" if _game.challenge else "EXIT PRACTICE"
		_button(EXIT_AREA, leave, 32 if _game.storm else 34)


func _button(area: Rect2, label: String, font_size: int) -> void:
	draw_style_box(_box, area)
	draw_string(ThemeDB.fallback_font, area.position + Vector2(0.0, area.size.y / 2.0 + font_size * 0.36), label,
			HORIZONTAL_ALIGNMENT_CENTER, area.size.x, font_size)
