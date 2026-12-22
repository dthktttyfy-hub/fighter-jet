class_name TouchJoystick
extends Control
## A touch stick in the lower-left corner, for touch devices.
##
## It feeds the player the same movement vector as the keyboard and gamepad, so
## speed, bounds and banking stay in one place (see scripts/player.gd). One
## finger controls the stick; a second finger cannot take it over, and a
## cancelled touch, a lost window focus or (in a browser) a hidden page releases
## it.
##
## The stick waits at its home in the corner, but its middle goes where the thumb
## lands, anywhere in the grabbing zone: landing never moves the jet, only sliding
## does (#57). A thumb that slides past full travel pulls the middle along, so
## sliding back slows the jet at once. Speed grows gently over the first part of
## the travel, for fine steering, and reaches full speed at the edge.
## docs/WEB.md has the measurements.
##
## The stick's home keeps BASE_MARGIN clear of the view edges, so it stays out of
## phone notches and home bars:
## - In a browser the page (web/shell.html) already places the whole game view
##   inside the safe area, so the game adds nothing; adding the page's insets
##   here would count the notch twice.
## - In a native Android or iOS build the game adds the inset the system reports.
##
## Debug flags on the command line, for screenshots and browser testing:
##     --touch-ui     show the stick even on a device without a touch screen
##     --touch-zones  also draw the grabbing zone and the edge margins
##     --stick-probe  write what the stick reads above it, for a check on a real
##                    phone (docs/WEB.md); on the web page: ?stick-probe

## Clearance from the lower-left view corner, in viewport units, before any
## safe-area inset is added.
const BASE_MARGIN := Vector2(40.0, 40.0)
## Radius of the fixed base circle, in viewport units.
const BASE_RADIUS := 96.0
## Radius of the knob that follows the finger.
const KNOB_RADIUS := 32.0
## How far the knob can travel, for full speed; the knob edge then rests on the
## base edge. About 29 points on an iPhone 13 in Safari.
const TRAVEL_RADIUS := 64.0
## A touch this far from the stick's home still grabs the stick.
const ZONE_RADIUS := 210.0
## Travel below this fraction is ignored, so a resting thumb does not drift.
const DEADZONE := 0.12
## How much the speed curve bends: 0 is a straight line from the deadzone to the
## edge, 1 a square. Halfway along the travel the jet flies at 36% of full speed
## instead of 43%, so small corrections are finer; the edge is still full speed.
const CURVE := 0.5
## The Fine setting (#68): over the first half of the travel the jet flies at this
## share of the Standard speed; the second half makes it up, so the edge is the same.
const FINE_SHARE := 0.6

## The movement vector the touch produces, in Input.get_vector's convention:
## +x right, +y up the screen, length 0..1. Zero while no finger holds the stick.
var move_vector := Vector2.ZERO
## True for the Fine curve; main.gd keeps it equal to the player's setting.
var fine := false

var _active_index := -1
var _touch_position := Vector2.ZERO
## The middle of the stick while a finger holds it, in viewport units.
var _anchor := Vector2.ZERO
var _visuals_forced := false
var _show_zones := false
var _probe := false
var _insets_window := Vector2i.ZERO
var _insets_px := Vector2.ZERO
## Browser page listeners; kept here so the callbacks stay alive.
var _page_release_callback: JavaScriptObject


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_visuals_forced = args.has("--touch-ui")
	_show_zones = args.has("--touch-zones")
	_probe = args.has("--stick-probe")
	visible = _visuals_forced or DisplayServer.is_touchscreen_available()
	_listen_for_page_hidden()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		# A real touch means the device has a touch screen: reveal the stick.
		visible = true
		if touch.pressed and not touch.canceled:
			if _active_index == -1 and _in_zone(touch.position):
				_active_index = touch.index
				_anchor = _anchor_at(touch.position)
				_update(touch.position)
				get_viewport().set_input_as_handled()
		elif touch.index == _active_index:
			release()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		visible = true
		if drag.index == _active_index:
			_update(drag.position)
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# A backgrounded page or app must never leave the jet flying on its own.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED:
		release()


## In a browser the engine reports no focus loss to the game when the player
## switches tabs or apps, so the page tells us directly.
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


## Let go of the stick whatever the fingers are doing; the player gets no input.
func release() -> void:
	_active_index = -1
	move_vector = Vector2.ZERO
	queue_redraw()


## True while a finger holds the stick.
func is_active() -> bool:
	return _active_index != -1


## True while the finger with this touch index holds the stick.
func holds(index: int) -> bool:
	return _active_index != -1 and index == _active_index


## True when a new touch at `touch_position` (viewport units) would grab the
## stick: no finger holds it yet and the touch is inside its zone.
func would_grab(touch_position: Vector2) -> bool:
	return _active_index == -1 and _in_zone(touch_position)


## The stick's home: the centre of its base while no finger holds it, in viewport
## units; clear of the edges and safe areas. The grabbing zone is around it.
func base_centre() -> Vector2:
	var extra := _extra_margin()
	var view := get_viewport_rect().size
	return Vector2(
			BASE_MARGIN.x + extra.x + BASE_RADIUS,
			view.y - BASE_MARGIN.y - extra.y - BASE_RADIUS)


## The middle of the stick now: where the holding thumb landed (or was pulled
## along to), else the home.
func middle() -> Vector2:
	return _anchor if _active_index != -1 else base_centre()


## The movement vector for a finger `offset` from the middle of the stick, in
## viewport units, screen +y down.
static func direction_for_offset(offset: Vector2, fine_curve := false) -> Vector2:
	# The screen's +y points down; the game's +y points up the screen.
	var game_offset := Vector2(offset.x, -offset.y)
	var strength := strength_for(game_offset.length() / TRAVEL_RADIUS, fine_curve)
	if strength == 0.0:
		return Vector2.ZERO
	return game_offset.normalized() * strength


## The share of full speed for a finger `reach` of the travel from the middle:
## 0 inside the deadzone, 1 at the edge and beyond, a gentle curve between.
static func strength_for(reach: float, fine_curve := false) -> float:
	var strength := _standard_strength(reach)
	if not fine_curve:
		return strength
	var half := _standard_strength(0.5)
	if strength <= half:
		return strength * FINE_SHARE
	return lerpf(half * FINE_SHARE, 1.0, (strength - half) / (1.0 - half))


static func _standard_strength(reach: float) -> float:
	var past := clampf((minf(reach, 1.0) - DEADZONE) / (1.0 - DEADZONE), 0.0, 1.0)
	return past * (1.0 - CURVE + CURVE * past)


## The extra left and bottom margin, in viewport units, that keeps the stick
## clear of the platform's safe area: the part of `insets_px` reaching past the
## letterbox bars, divided by the view-to-window scale.
static func extra_margin(
		window_size: Vector2, viewport_size: Vector2, insets_px: Vector2) -> Vector2:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Vector2.ZERO
	var scale := minf(window_size.x / viewport_size.x, window_size.y / viewport_size.y)
	if scale <= 0.0:
		return Vector2.ZERO
	var bars := (window_size - viewport_size * scale) * 0.5
	return Vector2(
			maxf(0.0, insets_px.x - bars.x) / scale,
			maxf(0.0, insets_px.y - bars.y) / scale)


func _update(touch_position: Vector2) -> void:
	_touch_position = touch_position
	var offset := touch_position - _anchor
	if offset.length() > TRAVEL_RADIUS:
		# Past full travel the middle follows the thumb, so sliding back slows at once.
		_anchor = _anchor_at(touch_position - offset.normalized() * TRAVEL_RADIUS)
	move_vector = direction_for_offset(touch_position - _anchor, fine)
	queue_redraw()


## Where the middle may be for a thumb at `touch_position`: right there, unless it
## is so close to the left or bottom edge that the thumb could not slide a full
## travel towards it. Then the middle stays a travel away from that edge.
func _anchor_at(touch_position: Vector2) -> Vector2:
	var extra := _extra_margin()
	var view := get_viewport_rect().size
	return Vector2(
			maxf(touch_position.x, extra.x + TRAVEL_RADIUS),
			minf(touch_position.y, view.y - extra.y - TRAVEL_RADIUS))


func _in_zone(touch_position: Vector2) -> bool:
	return touch_position.distance_to(base_centre()) <= ZONE_RADIUS


func _knob_position() -> Vector2:
	if _active_index == -1:
		return base_centre()
	var offset := _touch_position - _anchor
	if offset.length() > TRAVEL_RADIUS:
		offset = offset.normalized() * TRAVEL_RADIUS
	return _anchor + offset


## The safe-area inset beyond the game view, in viewport units. Cached per window
## size; a rotation or an address-bar change gives a new size and re-reads it.
func _extra_margin() -> Vector2:
	var window_size := DisplayServer.window_get_size()
	if window_size != _insets_window:
		_insets_window = window_size
		_insets_px = _platform_insets_px()
	return extra_margin(Vector2(window_size), get_viewport_rect().size, _insets_px)


## The safe-area insets of the window, in window pixels. Only native phone builds
## need them; in a browser the page has already kept the view clear (see above),
## and desktops have no notch.
func _platform_insets_px() -> Vector2:
	if not (OS.has_feature("android") or OS.has_feature("ios")):
		return Vector2.ZERO
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return Vector2.ZERO
	var window := Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
	return Vector2(
			maxf(0.0, float(safe.position.x - window.position.x)),
			maxf(0.0, float(window.end.y - safe.end.y)))


func _draw() -> void:
	if _show_zones:
		_draw_zones(base_centre())
	var centre := middle()
	draw_circle(centre, BASE_RADIUS, Color(1.0, 1.0, 1.0, 0.08))
	draw_arc(centre, BASE_RADIUS - 1.5, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.3), 3.0)
	draw_circle(_knob_position(), KNOB_RADIUS, Color(1.0, 1.0, 1.0, 0.25))
	if _probe:
		_draw_probe(centre)


## Debug only (--stick-probe): how far the finger is from the middle of the stick, in
## view units, and the share of full speed that gives.
func _draw_probe(centre: Vector2) -> void:
	var offset := (_touch_position - centre) if _active_index != -1 else Vector2.ZERO
	var text := "%3.0f u  %3d%%" % [offset.length(), roundi(move_vector.length() * 100.0)]
	draw_string(ThemeDB.fallback_font, centre + Vector2(-BASE_RADIUS, -BASE_RADIUS - 16.0),
			text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 30, Color(1.0, 1.0, 0.6, 0.9))


## Debug only (--touch-zones): the grabbing zone and the edge clearance.
func _draw_zones(centre: Vector2) -> void:
	var view := get_viewport_rect().size
	var margin := BASE_MARGIN + _extra_margin()
	var edge := Color(0.55, 0.75, 1.0, 0.6)
	draw_arc(centre, ZONE_RADIUS, 0.0, TAU, 96, edge, 2.0)
	draw_line(Vector2(margin.x, 0.0), Vector2(margin.x, view.y), edge, 1.0)
	draw_line(Vector2(0.0, view.y - margin.y), Vector2(view.x, view.y - margin.y), edge, 1.0)
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(centre.x + 12.0, centre.y - ZONE_RADIUS - 12.0),
			"touch zone", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 26, edge)
	draw_string(font, Vector2(margin.x + 8.0, view.y - margin.y - 8.0),
			"edge and safe-area margin", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 26, edge)
