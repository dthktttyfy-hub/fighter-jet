class_name StormScreen
extends Control
## The choice before the Storm Run (#78, #81): the two loaner jets as cards, each with
## its own outline, what it gives up and the numbers, then the two bosses and the one
## rule of the gates. The rules are in Game; nothing here pays or saves.
##
## Touch or mouse press a card to fly that jet. Keyboard and gamepad move with
## `move_up`/`move_down` and press with fire or Enter; H, T or gamepad Y and X go back.

const BACK_AREA := Rect2(190.0, 1096.0, 340.0, 96.0)
## The boxes that name the two bosses. They are not buttons.
const BOSS_AREAS: Array[Rect2] = [Rect2(60.0, 930.0, 290.0, 140.0), Rect2(370.0, 930.0, 290.0, 140.0)]
## What each boss does, in two short lines, beside its name.
const BOSS_HINTS := {
	"breakwater": ["Sweeping walls of fire,", "one lane stays open."],
	"tempest": ["Paired strikes, then", "rings of fire with gaps."],
}
## Presses right after the screen appears do nothing, so the tap that opened it is not
## taken twice.
const PRESS_LOCK := 0.5
## Pixels for one unit of a jet's outline: the same picture for both, so the wider
## Bastion really looks wider.
const JET_SCALE := 80.0

@export var game_path := NodePath("../../Game")

var _game: Game
var _box := StyleBoxFlat.new()
var _cursor := 0
var _lock := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game = get_node(game_path) as Game
	_game.storm_menu_opened.connect(_on_menu_opened)
	_box.set_corner_radius_all(14)


## Where the card of the loaner at `index` of Loaners.IDS is. The first starts below the
## sound button.
static func card_area(index: int) -> Rect2:
	return Rect2(60.0, 210.0 + index * 306.0, 600.0, 290.0)


func _physics_process(delta: float) -> void:
	_lock = maxf(_lock - delta, 0.0)


func _process(_delta: float) -> void:
	queue_redraw()
	if _lock > 0.0 or _game.state != Game.State.STORM_MENU:
		return
	var move := int(Input.is_action_just_pressed("move_down")) - int(Input.is_action_just_pressed("move_up"))
	if move != 0:
		_cursor = clampi(_cursor + move, 0, Loaners.IDS.size())
	elif Input.is_action_just_pressed("hangar") or Input.is_action_just_pressed("storm"):
		_game.exit_practice()
	elif Input.is_action_just_pressed("fire") or Input.is_action_just_pressed("restart"):
		if _cursor == Loaners.IDS.size():
			_game.exit_practice()
		else:
			_game.start_storm(Loaners.IDS[_cursor])


func _input(event: InputEvent) -> void:
	if _game.state != Game.State.STORM_MENU:
		return
	var at := Vector2.INF
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		at = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		at = event.position
	if at == Vector2.INF:
		return
	get_viewport().set_input_as_handled()
	if _lock > 0.0:
		return
	if BACK_AREA.has_point(at):
		_game.exit_practice()
		return
	for index in Loaners.IDS.size():
		if card_area(index).has_point(at):
			_game.start_storm(Loaners.IDS[index])
			return


func _on_menu_opened() -> void:
	_cursor = 0
	_lock = PRESS_LOCK


func _draw() -> void:
	if _game.state != Game.State.STORM_MENU:
		return
	var soft := Color(0.72, 0.82, 0.95)
	var keys := not DisplayServer.is_touchscreen_available()
	# The bottom strip stays open for the version line.
	draw_rect(Rect2(0.0, 0.0, size.x, 1200.0), Color(0.03, 0.05, 0.1, 0.97))
	_text("STORM RUN", 110.0, 56, Color.WHITE)
	_text("Free. Three lives. Nothing is saved or earned.", 156.0, 24, soft)
	for index in Loaners.IDS.size():
		_card(Loaners.IDS[index], card_area(index), keys and _cursor == index)
	_text("Each wave has three GATES. Fly through two for a shield.", 850.0, 24, Color(0.45, 1.0, 0.6))
	_text("The shield does not stack. A missed gate costs nothing.", 884.0, 24, soft)
	for stage in StormRun.STAGES:
		_boss_box(stage, BOSS_AREAS[stage])
	_button(BACK_AREA, "BACK", keys and _cursor == Loaners.IDS.size())


## One loaner: its outline from above, its name and feel, what it trades, the numbers.
func _card(id: String, area: Rect2, chosen: bool) -> void:
	_panel(area, true, chosen)
	var centre := area.position + Vector2(100.0, 150.0)
	for part in LoanerArt.outlines(id):
		var points := PackedVector2Array()
		for point: Vector2 in part["points"]:
			points.append(centre + Vector2(point.x, -point.y) * JET_SCALE)
		draw_colored_polygon(points, part["colour"])
	var left := area.position.x + 210.0
	_left(Loaners.TABLE[id]["title"], Vector2(left, area.position.y + 56.0), 42, Color.WHITE)
	_left(Loaners.TABLE[id]["feel"], Vector2(left, area.position.y + 90.0), 24, Color(0.45, 0.88, 1.0))
	var row := 0
	for line in String(Loaners.TABLE[id]["tradeoff"]).split("\n"):
		_left(line, Vector2(left, area.position.y + 130.0 + row * 28.0), 22, Color.WHITE)
		row += 1
	row = 0
	for line in Loaners.facts(id):
		_left(line, Vector2(left, area.position.y + 206.0 + row * 26.0), 21, Color(0.72, 0.82, 0.95))
		row += 1


## A boss of the run: its outline, its name and what it does. It is no button.
func _boss_box(stage: int, area: Rect2) -> void:
	_panel(area, false, false)
	var kind: String = StormRun.boss(stage + 1)["kind"]
	BossArt.silhouette(self, kind, area.position + Vector2(56.0, 84.0), 0.7)
	_left("STAGE %d" % (stage + 1), area.position + Vector2(112.0, 34.0), 18, Color(0.5, 0.57, 0.68))
	_left(Boss.NAMES[kind], area.position + Vector2(112.0, 68.0), 30, Color.WHITE)
	var hint: Array = BOSS_HINTS[kind]
	for row in hint.size():
		_left(hint[row], area.position + Vector2(112.0, 98.0 + row * 24.0), 19, Color(0.72, 0.82, 0.95))


func _panel(area: Rect2, open: bool, chosen: bool) -> void:
	_box.bg_color = Color(0.1, 0.16, 0.27) if open else Color(0.07, 0.1, 0.16)
	_box.border_color = Color.WHITE if chosen else (Color(0.45, 0.88, 1.0) if open else Color.TRANSPARENT)
	_box.set_border_width_all(5 if chosen else (3 if open else 0))
	draw_style_box(_box, area)


func _button(area: Rect2, label: String, chosen: bool) -> void:
	_panel(area, true, chosen)
	draw_string(ThemeDB.fallback_font, area.position + Vector2(0.0, area.size.y / 2.0 + 14.0), label,
			HORIZONTAL_ALIGNMENT_CENTER, area.size.x, 40)


func _text(text: String, baseline: float, font_size: int, colour: Color) -> void:
	draw_string(ThemeDB.fallback_font, Vector2(0.0, baseline), text, HORIZONTAL_ALIGNMENT_CENTER, size.x,
			font_size, colour)


func _left(text: String, at: Vector2, font_size: int, colour: Color) -> void:
	draw_string(ThemeDB.fallback_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, colour)
