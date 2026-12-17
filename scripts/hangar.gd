class_name Hangar
extends Control
## The screen between two levels (#46): pick upgrades, change the plane, take off.
##
## It only shows what Game allows and sends the choices to Game; every rule (how many
## picks, what is full, which plane is open) is in Game, Loadout and Planes. The real
## jet is parked above the menu, so a new plane is seen at once.
##
## A tap or click on an item takes it. Keyboard and gamepad move a cursor with the
## `move_*` actions and take an item with `fire` or `restart` (Enter). While the menu
## is open it uses up every new touch, so nothing steers, fires or rolls behind it;
## like the buttons it comes after them in the scene and sees a touch first.

const TAKE_OFF := "take_off"

## The menu in viewport units: everything under MENU_TOP is covered, the jet is above.
## Every item is at least 100 high, above the 88 a thumb needs (#46).
const MARGIN := 32.0
const GAP := 14.0
const MENU_TOP := 408.0
const TILE := Vector2(321.0, 104.0)
const TILES_TOP := 556.0
const PLANE_SIZE := Vector2(209.0, 112.0)
const PLANES_TOP := 926.0
const TAKE_OFF_AREA := Rect2(MARGIN, 1058.0, 656.0, 104.0)

const COVER := Color(0.03, 0.05, 0.1, 0.94)
const ITEM := Color(0.1, 0.16, 0.27)
const ITEM_DIM := Color(0.07, 0.1, 0.16)
const ACCENT := Color(0.45, 0.88, 1.0)
const GOLD := Color(1.0, 0.85, 0.3)
const TEXT := Color(1.0, 1.0, 1.0)
const TEXT_SOFT := Color(0.72, 0.82, 0.95)
const TEXT_DIM := Color(0.5, 0.57, 0.68)

@export var game_path := NodePath("../../Game")

## Where every item is on the screen, by the id of its upgrade or plane or TAKE_OFF.
var areas: Dictionary[String, Rect2] = {}

var _game: Game
## The items in rows from top to bottom, for the cursor.
var _rows: Array[Array] = []
var _row := 0
var _column := 0
## The cursor hides while the menu is used with touch or mouse.
var _show_cursor := true
## The frame the menu opened in. A press of that frame was still meant for the fight.
var _opened_in := -1
var _box := StyleBoxFlat.new()


func _ready() -> void:
	_game = get_node(game_path) as Game
	_game.hangar_opened.connect(_on_hangar_opened)
	_game.loadout_changed.connect(_on_loadout_changed)
	_game.level_started.connect(func(_number: int) -> void: visible = false)
	_show_cursor = not DisplayServer.is_touchscreen_available()
	_box.set_corner_radius_all(14)
	_lay_out()
	visible = false


func _process(_delta: float) -> void:
	if not visible or Engine.get_process_frames() == _opened_in:
		return
	var across := int(Input.is_action_just_pressed("move_right")) - int(Input.is_action_just_pressed("move_left"))
	var down := int(Input.is_action_just_pressed("move_down")) - int(Input.is_action_just_pressed("move_up"))
	if across != 0 or down != 0:
		_move_cursor(across, down)
	elif Input.is_action_just_pressed("fire") or Input.is_action_just_pressed("restart"):
		_show_cursor = true
		_take(selected())


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		# A finger that was down before the menu opened still has to be let go by
		# the stick or the fire button, so only new presses are used up here.
		if touch.pressed and not touch.canceled:
			_press(touch.position)
	elif event is InputEventMouseButton:
		var click := event as InputEventMouseButton
		# A touch also arrives as an emulated click; the touch already did it.
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT \
				and click.device != InputEvent.DEVICE_ID_EMULATION:
			_press(click.position)


## The item under the cursor.
func selected() -> String:
	return _rows[_row][_column]


func _press(at: Vector2) -> void:
	get_viewport().set_input_as_handled()
	_show_cursor = false
	for id in areas:
		if areas[id].has_point(at):
			_take(id)
			break
	queue_redraw()


func _take(id: String) -> void:
	if id == TAKE_OFF:
		_game.take_off()
	elif Planes.TABLE.has(id):
		_game.choose_plane(id)
	else:
		_game.choose_upgrade(id)
	queue_redraw()


func _move_cursor(across: int, down: int) -> void:
	if _show_cursor:
		var columns := _rows[_row].size()
		_column = clampi(_column + across, 0, columns - 1)
		if down != 0 and _row + down >= 0 and _row + down < _rows.size():
			# Rows differ in length: land on the item nearest to where the cursor was.
			var x := areas[selected()].get_center().x
			_row += down
			_column = 0
			for i in _rows[_row].size():
				if absf(areas[_rows[_row][i]].get_center().x - x) < absf(areas[selected()].get_center().x - x):
					_column = i
	# The first press after a touch only brings the cursor back.
	_show_cursor = true
	queue_redraw()


func _on_hangar_opened() -> void:
	_row = 0
	_column = 0
	visible = true
	_opened_in = Engine.get_process_frames()
	_rest_cursor()


func _on_loadout_changed(_what: String) -> void:
	_rest_cursor()


## With no picks left the only thing to do is fly, so the cursor goes there.
func _rest_cursor() -> void:
	if _game.picks_left == 0:
		_row = _rows.size() - 1
		_column = 0
	queue_redraw()


func _lay_out() -> void:
	var upgrades := Upgrades.ids()
	for i in upgrades.size():
		var at := Vector2(MARGIN + (i % 2) * (TILE.x + GAP), TILES_TOP + (i / 2) * (TILE.y + GAP))
		areas[upgrades[i]] = Rect2(at, TILE)
		if i % 2 == 0:
			_rows.append([])
		_rows[-1].append(upgrades[i])
	var planes: Array = Planes.ids()
	for i in planes.size():
		areas[planes[i]] = Rect2(Vector2(MARGIN + i * (PLANE_SIZE.x + GAP), PLANES_TOP), PLANE_SIZE)
	_rows.append(planes)
	areas[TAKE_OFF] = TAKE_OFF_AREA
	_rows.append([TAKE_OFF])


func _draw() -> void:
	var width := size.x
	draw_rect(Rect2(0.0, MENU_TOP, width, size.y - MENU_TOP), COVER)
	draw_rect(Rect2(0.0, MENU_TOP, width, 3.0), ACCENT)
	var picks := _game.picks_left
	_text("LEVEL %d CLEAR" % _game.level, Vector2(0.0, 462.0), width, 48, TEXT)
	_text("Next: level %d, %s" % [_game.level + 1, Levels.title(_game.level + 1)],
			Vector2(0.0, 500.0), width, 28, TEXT_SOFT)
	_text("Pick %d upgrade%s" % [picks, "" if picks == 1 else "s"] if picks > 0 else "Ready to fly",
			Vector2(0.0, 541.0), width, 30, GOLD)
	for id in Upgrades.ids():
		_draw_upgrade(id)
	for id in Planes.ids():
		_draw_plane(id)
	_draw_take_off()
	if _show_cursor:
		_text("Arrows or stick: choose    Fire or Enter: take", Vector2(0.0, 1206.0), width, 24, TEXT_SOFT)


func _draw_upgrade(id: String) -> void:
	var area := areas[id]
	var steps := Upgrades.steps(id)
	var has := _game.loadout.step(id)
	var open := _game.can_upgrade(id)
	_draw_box(id, ITEM if open else ITEM_DIM, Color.TRANSPARENT)
	_text(Upgrades.TABLE[id]["title"], area.position + Vector2(18.0, 40.0), -1.0, 28, TEXT if open else TEXT_DIM)
	_text("full" if _game.loadout.is_full(id) else Upgrades.TABLE[id]["effect"], area.position + Vector2(18.0, 76.0), -1.0, 24,
			TEXT_SOFT if open else TEXT_DIM)
	# One mark for every step; the ones the jet has are filled.
	for i in steps:
		var mark := Rect2(area.end.x - 18.0 - (steps - i) * 26.0 + 6.0, area.end.y - 40.0, 20.0, 12.0)
		draw_rect(mark, ACCENT if i < has else Color(1.0, 1.0, 1.0, 0.16))


func _draw_plane(id: String) -> void:
	var area := areas[id]
	var row: Dictionary = Planes.TABLE[id]
	var open := Planes.is_open(id, _game.levels_cleared())
	var flown := _game.loadout.plane == id
	_draw_box(id, ITEM if open else ITEM_DIM, GOLD if flown else Color.TRANSPARENT)
	_text(row["title"], area.position + Vector2(0.0, 42.0), area.size.x, 27, TEXT if open else TEXT_DIM)
	_text(row["feel"] if open else "after level %d" % row["opens_after"],
			area.position + Vector2(0.0, 74.0), area.size.x, 21, TEXT_SOFT if open else TEXT_DIM)
	if flown:
		_text("FLYING", area.position + Vector2(0.0, 101.0), area.size.x, 20, GOLD)
	elif open:
		_text("tap to fly" if not _show_cursor else "choose", area.position + Vector2(0.0, 101.0),
				area.size.x, 20, ACCENT)


func _draw_take_off() -> void:
	var can := _game.picks_left == 0
	_draw_box(TAKE_OFF, Color(0.95, 0.62, 0.12) if can else ITEM_DIM, Color.TRANSPARENT)
	_text("TAKE OFF" if can else "PICK %d MORE" % _game.picks_left,
			Vector2(TAKE_OFF_AREA.position.x, TAKE_OFF_AREA.position.y + 68.0),
			TAKE_OFF_AREA.size.x, 46, Color(0.05, 0.05, 0.1) if can else TEXT_DIM)


## An item's background, with the cursor or else `ring` around it.
func _draw_box(id: String, colour: Color, ring: Color) -> void:
	var chosen := _show_cursor and selected() == id
	_box.bg_color = colour
	_box.border_color = TEXT if chosen else ring
	_box.set_border_width_all(5 if chosen else (3 if ring.a > 0.0 else 0))
	draw_style_box(_box, areas[id])


## Text with its baseline at `at`; centred when a width is given.
func _text(text: String, at: Vector2, width: float, font_size: int, colour: Color) -> void:
	var alignment := HORIZONTAL_ALIGNMENT_CENTER if width > 0.0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(ThemeDB.fallback_font, at, text, alignment, width, font_size, colour)
