class_name StormScreen
extends Control
## The choice before the Storm Run (#78, #81): the two loaner jets as cards, each with
## its own outline, what it gives up and the numbers, then the two bosses and the one
## rule of the gates. The rules are in Game; nothing here pays or saves.
##
## Touch or mouse press a card to fly that jet. Keyboard and gamepad move with
## `move_up`/`move_down` and press with fire or Enter; H, T or gamepad Y and X go back.

const BACK_AREA := Rect2(190.0, 1096.0, 340.0, 96.0)
## The boxes that name the two bosses. They are not buttons. Wide enough for the longest
## name and line beside the outline (#83).
const BOSS_AREAS: Array[Rect2] = [Rect2(25.0, 930.0, 330.0, 140.0), Rect2(365.0, 930.0, 330.0, 140.0)]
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
## Where a jet's outline is centred in its card.
const JET_AT := Vector2(100.0, 150.0)
## How far inside its box a line of text has to stay. A card's border is 3 px wide, 5 px
## when the cursor is on it.
const TEXT_MARGIN := 8.0
## The part of the screen the menu covers; the bottom strip stays open for the version line.
const VIEW := Rect2(0.0, 0.0, 720.0, 1200.0)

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
	var keys := not DisplayServer.is_touchscreen_available()
	draw_rect(VIEW, Color(0.03, 0.05, 0.1, 0.97))
	for index in Loaners.IDS.size():
		var area := card_area(index)
		_panel(area, true, keys and _cursor == index)
		for part in jet_shapes(Loaners.IDS[index]):
			draw_colored_polygon(part["points"], part["colour"])
	for stage in StormRun.STAGES:
		_panel(BOSS_AREAS[stage], false, false)
		var kind: String = StormRun.boss(stage + 1)["kind"]
		BossArt.silhouette(self, kind, BOSS_AREAS[stage].position + Vector2(56.0, 84.0), 0.7)
	_panel(BACK_AREA, true, keys and _cursor == Loaners.IDS.size())
	for line in lines():
		var at: Vector2 = line["at"]
		var box: Rect2 = line["box"]
		if line["centred"]:
			draw_string(ThemeDB.fallback_font, at, line["text"], HORIZONTAL_ALIGNMENT_CENTER, box.size.x,
					line["size"], line["colour"])
		else:
			draw_string(ThemeDB.fallback_font, at, line["text"], HORIZONTAL_ALIGNMENT_LEFT, -1.0,
					line["size"], line["colour"])


## Every line of text on the screen, as {"text", "at" (the left end of its baseline, or the
## baseline at the left of `box` when "centred"), "size", "colour", "centred" and "box":
## the box it has to stay inside}. Drawing and the checks read the same list, so a check can
## measure what is really drawn (#83).
static func lines() -> Array[Dictionary]:
	var soft := Color(0.72, 0.82, 0.95)
	var found: Array[Dictionary] = []
	found.append(_centred("STORM RUN", VIEW, 110.0, 56, Color.WHITE))
	found.append(_centred("Free. Three lives. Nothing is saved or earned.", VIEW, 156.0, 24, soft))
	for index in Loaners.IDS.size():
		var id: String = Loaners.IDS[index]
		var area := card_area(index)
		var left := area.position.x + 210.0
		var top := area.position.y
		found.append(_left(Loaners.TABLE[id]["title"], area, Vector2(left, top + 56.0), 42, Color.WHITE))
		found.append(_left(Loaners.TABLE[id]["feel"], area, Vector2(left, top + 90.0), 24, Color(0.45, 0.88, 1.0)))
		var row := 0
		for line in String(Loaners.TABLE[id]["tradeoff"]).split("\n"):
			found.append(_left(line, area, Vector2(left, top + 126.0 + row * 26.0), 22, Color.WHITE))
			row += 1
		row = 0
		for line in Loaners.facts(id):
			found.append(_left(line, area, Vector2(left, top + 188.0 + row * 26.0), 21, soft))
			row += 1
	found.append(_centred("Each wave has three GATES. Fly through two for a shield.", VIEW, 850.0, 24, Color(0.45, 1.0, 0.6)))
	found.append(_centred("The shield does not stack. A missed gate costs nothing.", VIEW, 884.0, 24, soft))
	for stage in StormRun.STAGES:
		var area := BOSS_AREAS[stage]
		var kind: String = StormRun.boss(stage + 1)["kind"]
		found.append(_left("STAGE %d" % (stage + 1), area, area.position + Vector2(112.0, 34.0), 18, Color(0.5, 0.57, 0.68)))
		found.append(_left(Boss.NAMES[kind], area, area.position + Vector2(112.0, 68.0), 30, Color.WHITE))
		var hint: Array = BOSS_HINTS[kind]
		for row in hint.size():
			found.append(_left(hint[row], area, area.position + Vector2(112.0, 98.0 + row * 24.0), 19, soft))
	found.append(_centred("BACK", BACK_AREA, BACK_AREA.position.y + BACK_AREA.size.y / 2.0 + 14.0, 40, Color.WHITE))
	return found


## The rectangle a line covers, as the font measures it: from the highest point it can
## reach over the baseline to the lowest under it.
static func text_rect(line: Dictionary) -> Rect2:
	var font := ThemeDB.fallback_font
	var font_size: int = line["size"]
	var width := font.get_string_size(line["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var box: Rect2 = line["box"]
	var at: Vector2 = line["at"]
	var left := box.position.x + (box.size.x - width) / 2.0 if line["centred"] else at.x
	var ascent := font.get_ascent(font_size)
	return Rect2(left, at.y - ascent, width, ascent + font.get_descent(font_size))


## The parts of a loaner's outline on its card, as {"points", "colour"}, in screen pixels.
static func jet_shapes(id: String) -> Array[Dictionary]:
	var index := Loaners.IDS.find(id)
	var centre := card_area(index).position + JET_AT
	var shapes: Array[Dictionary] = []
	for part in LoanerArt.outlines(id):
		var points := PackedVector2Array()
		for point: Vector2 in part["points"]:
			points.append(centre + Vector2(point.x, -point.y) * JET_SCALE)
		shapes.append({"points": points, "colour": part["colour"]})
	return shapes


static func _centred(text: String, box: Rect2, baseline: float, font_size: int, colour: Color) -> Dictionary:
	return {"text": text, "at": Vector2(box.position.x, baseline), "size": font_size, "colour": colour,
			"centred": true, "box": box}


static func _left(text: String, box: Rect2, at: Vector2, font_size: int, colour: Color) -> Dictionary:
	return {"text": text, "at": at, "size": font_size, "colour": colour, "centred": false, "box": box}


func _panel(area: Rect2, open: bool, chosen: bool) -> void:
	_box.bg_color = Color(0.1, 0.16, 0.27) if open else Color(0.07, 0.1, 0.16)
	_box.border_color = Color.WHITE if chosen else (Color(0.45, 0.88, 1.0) if open else Color.TRANSPARENT)
	_box.set_border_width_all(5 if chosen else (3 if open else 0))
	draw_style_box(_box, area)
