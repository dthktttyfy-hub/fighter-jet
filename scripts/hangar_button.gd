class_name HangarButton
extends Control
## The way into the hangar outside the stop between levels: a button at the very
## start of a run and on the end panels (keyboard H, gamepad Y). The run starts at
## once as before; nobody has to touch it. It also carries the note about saving,
## and on the end panels the receipt (#67).

## The four buttons of the opening screen are 88 px high, 94 px apart, so the last ends at y 930
## and the jet below them, at its start, is clear of every one (#83).
const OPENING_AREA := Rect2(190.0, 560.0, 340.0, 88.0)
const END_AREA := Rect2(190.0, 916.0, 340.0, 96.0)
## Boss practice, under the hangar button (#65).
const PRACTICE_OPENING_AREA := Rect2(190.0, 654.0, 340.0, 88.0)
const PRACTICE_END_AREA := Rect2(190.0, 1028.0, 340.0, 96.0)
## The preflight screen, at the start of a run only; the hangar has its own way in.
const OPTIONS_OPENING_AREA := Rect2(190.0, 748.0, 340.0, 88.0)
## The Storm Run (#78), at the start of a run only, under the others; key T, gamepad X.
const STORM_OPENING_AREA := Rect2(190.0, 842.0, 340.0, 88.0)
## Narrower than the others: it stands between the stick and FIRE on a phone.
const RECEIPT_END_AREA := Rect2(240.0, 1140.0, 240.0, 88.0)
const RECEIPT_AREA := Rect2(60.0, 300.0, 600.0, 640.0)

@export var game_path := NodePath("../../Game")

## True while the receipt covers the end panel.
var receipt_open := false

var _game: Game
var _box := StyleBoxFlat.new()


func _ready() -> void:
	_game = get_node(game_path) as Game
	_box.set_corner_radius_all(14)
	_box.bg_color = Color(0.1, 0.16, 0.27, 0.92)
	_box.border_color = Color(0.45, 0.88, 1.0)
	_box.set_border_width_all(3)


## Where the button is now; empty when there is none.
func area() -> Rect2:
	if not _game.can_visit_hangar():
		return Rect2()
	return END_AREA if _game.is_over() else OPENING_AREA


## Where the practice button is now; empty until a boss has been met.
func practice_area() -> Rect2:
	if not _game.can_practice():
		return Rect2()
	return PRACTICE_END_AREA if _game.is_over() else PRACTICE_OPENING_AREA


## Where the options button is now; empty when there is none.
func options_area() -> Rect2:
	if _game.is_over() or not _game.can_visit_hangar():
		return Rect2()
	return OPTIONS_OPENING_AREA


## Where the Storm Run button is now; empty when there is none.
func storm_area() -> Rect2:
	if not _game.can_open_storm():
		return Rect2()
	return STORM_OPENING_AREA


## Where the receipt button is now; only after a run, when a tap is taken on purpose.
func receipt_area() -> Rect2:
	return RECEIPT_END_AREA if _game.is_over() and _game.can_visit_hangar() else Rect2()


func _process(_delta: float) -> void:
	if not _game.is_over():
		receipt_open = false
	# On the preflight screen the same key means back.
	if Input.is_action_just_pressed("hangar") and not _game.options_open:
		_game.visit_hangar()
	if Input.is_action_just_pressed("storm") and not _game.options_open:
		_game.open_storm_menu()
	queue_redraw()


func _input(event: InputEvent) -> void:
	var at := Vector2.INF
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		at = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		at = event.position
	if at == Vector2.INF:
		return
	# Used up here, so the same press cannot also steer, fire or restart.
	if receipt_open or receipt_area().has_point(at):
		receipt_open = not receipt_open
		get_viewport().set_input_as_handled()
	elif area().has_point(at) and _game.visit_hangar():
		get_viewport().set_input_as_handled()
	elif practice_area().has_point(at) and _game.open_practice_menu():
		get_viewport().set_input_as_handled()
	elif options_area().has_point(at) and _game.open_options():
		get_viewport().set_input_as_handled()
	elif storm_area().has_point(at) and _game.open_storm_menu():
		get_viewport().set_input_as_handled()


func _draw() -> void:
	var button := area()
	if button.has_area():
		draw_style_box(_box, button)
		var label := "HANGAR" if _game.is_over() else "CHANGE PLANE"
		draw_string(ThemeDB.fallback_font, button.position + Vector2(0.0, button.size.y / 2.0 + 12.0), label,
				HORIZONTAL_ALIGNMENT_CENTER, button.size.x, 34, Color.WHITE)
	var practise := practice_area()
	if practise.has_area():
		draw_style_box(_box, practise)
		draw_string(ThemeDB.fallback_font, practise.position + Vector2(0.0, practise.size.y / 2.0 + 12.0), "PRACTICE",
				HORIZONTAL_ALIGNMENT_CENTER, practise.size.x, 34, Color.WHITE)
	var options := options_area()
	if options.has_area():
		draw_style_box(_box, options)
		draw_string(ThemeDB.fallback_font, options.position + Vector2(0.0, options.size.y / 2.0 + 12.0), "CONTROLS",
				HORIZONTAL_ALIGNMENT_CENTER, options.size.x, 34, Color.WHITE)
	var storm := storm_area()
	if storm.has_area():
		draw_style_box(_box, storm)
		draw_string(ThemeDB.fallback_font, storm.position + Vector2(0.0, storm.size.y / 2.0 + 12.0), "STORM RUN",
				HORIZONTAL_ALIGNMENT_CENTER, storm.size.x, 34, Color.WHITE)
	var receipt := receipt_area()
	if receipt.has_area():
		draw_style_box(_box, receipt)
		draw_string(ThemeDB.fallback_font, receipt.position + Vector2(0.0, 54.0), "RECEIPT",
				HORIZONTAL_ALIGNMENT_CENTER, receipt.size.x, 28, Color.WHITE)
	if receipt_open:
		_game.receipt.draw(self, RECEIPT_AREA, _game.career.cr, _game.career.notice)
	if _game.career.notice != "" and (button.has_area() or _game.is_hangar_open()):
		draw_string(ThemeDB.fallback_font, Vector2(0.0, 28.0), _game.career.notice,
				HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, Color(1.0, 0.85, 0.3))
