class_name Hangar
extends Control
## The shop: between two levels for gear and planes, and before a run for planes.
## It shows the CR earned and held, what everything does and costs, and why it
## cannot be bought. Every rule is in Game, Catalog and Planes.
##
## RECEIPT and CONTROLS, beside the tabs for keyboard and gamepad, show what moved
## the balance and open the preflight screen.
##
## MODULE, after the gear, opens the two weapon modules with a picture of where the
## bolts would go (#74). One is chosen there and bought with the button at the bottom.
##
## Planes come in pages of four. The one under the cursor turns above the menu and is
## compared with the equipped one (scripts/plane_compare.gd).
##
## A tap on a tile only chooses it; the button at the bottom buys or equips it, so
## one stray tap never spends anything. Keyboard and gamepad move a cursor with the
## `move_*` actions and press with `fire` or `restart` (Enter): on a tile that moves
## the cursor to the button. While the menu is open it uses up every new touch, so
## nothing steers, fires or rolls behind it.

const TAB_GEAR := "tab_gear"
const TAB_PLANES := "tab_planes"
const ACTION := "action"
## The gear tab's last tile and the way out of the panel it opens (#74).
const MODULE := "module"
const MODULE_BACK := "module_back"
const MODULE_AREA := Rect2(32.0, 538.0, 656.0, 574.0)
const MODULE_CARDS: Dictionary[String, Rect2] = {
	Catalog.FOCUS: Rect2(48.0, 596.0, 304.0, 412.0),
	Catalog.SPREAD: Rect2(368.0, 596.0, 304.0, 412.0),
}
const MODULE_BACK_AREA := Rect2(190.0, 1016.0, 340.0, 88.0)
const TAKE_OFF := "take_off"
## The card about the next boss, between two levels only (#61). A tap opens its
## attack diagram and another tap closes it; CONTINUE works either way.
const NEXT := "next_boss"
## The receipt of this stop (#67): a tap opens it over the shop and another closes it.
const RECEIPT := "receipt"
const RECEIPT_BUTTON := Rect2(16.0, 418.0, 150.0, 88.0)
const RECEIPT_AREA := Rect2(32.0, 538.0, 656.0, 574.0)
## The preflight screen (#68), across from the receipt.
const OPTIONS := "options"
const OPTIONS_BUTTON := Rect2(554.0, 418.0, 150.0, 88.0)
const NEXT_AREA := Rect2(32.0, 300.0, 656.0, 102.0)
## The story caption (#73), between the jet and the next boss's card.
const STORY_AREA := Rect2(32.0, 236.0, 656.0, 58.0)
const DIAGRAM_AREA := Rect2(32.0, 412.0, 656.0, 700.0)

## The menu in viewport units: everything under MENU_TOP is covered, the jet is above.
const MARGIN := 32.0
const GAP := 14.0
const MENU_TOP := 408.0
const TAB_SIZE := Vector2(321.0, 88.0)
const TABS_TOP := 538.0
const TILE := Vector2(321.0, 88.0)
const PLANE_SIZE := Vector2(321.0, 100.0)
const PAGE_SIZE := 4
const PAGE_BACK := "page_back"
const PAGE_ON := "page_on"
const PAGE_BACK_AREA := Rect2(32.0, 854.0, 170.0, 88.0)
const PAGE_ON_AREA := Rect2(518.0, 854.0, 170.0, 88.0)
const COMPARE_AREA := Rect2(32.0, 946.0, 656.0, 168.0)
## Radians a second of the plane that is being looked at.
const TURN_SPEED := 1.6
const ITEMS_TOP := 640.0
const ACTION_AREA := Rect2(MARGIN, 1122.0, 400.0, 100.0)
const TAKE_OFF_AREA := Rect2(446.0, 1122.0, 242.0, 100.0)
## Presses right after the menu opens or after a purchase do nothing, so a second
## tap of a double tap never buys.
const PRESS_LOCK := 0.35
## The two buttons at the bottom lie under the thumbs that fire and steer. When the
## menu opens between two levels they wait longer, so a tap still meant for FIRE
## neither skips the shop nor buys. A visit is opened on purpose and does not wait.
const OPEN_LOCK := 1.0

const COVER := Color(0.03, 0.05, 0.1, 0.94)
const ITEM := Color(0.1, 0.16, 0.27)
const ITEM_DIM := Color(0.07, 0.1, 0.16)
const BUY := Color(0.95, 0.62, 0.12)
const DARK := Color(0.05, 0.05, 0.1)
const ACCENT := Color(0.45, 0.88, 1.0)
const GOLD := Color(1.0, 0.85, 0.3)
const TEXT := Color(1.0, 1.0, 1.0)
const TEXT_SOFT := Color(0.72, 0.82, 0.95)
const TEXT_DIM := Color(0.5, 0.57, 0.68)
const BETTER := Color(0.45, 0.95, 0.55)
const WORSE := Color(1.0, 0.55, 0.5)

@export var game_path := NodePath("../../Game")

## Where every item is on the screen, by its id. Gear and planes share the space;
## only those of the open tab take presses.
var areas: Dictionary[String, Rect2] = {}
var tab := TAB_GEAR
## The gear or plane the action button is about.
var focus := Catalog.ENGINE
## True while the next boss's diagram covers the shop.
var expanded := false
## True while the receipt covers the shop.
var receipt_open := false
## True while the weapon modules cover the shop.
var modules_open := false
## The page of planes that is shown, from 0.
var page := 0

var _game: Game
var _cursor := Catalog.ENGINE
## The cursor hides while the menu is used with touch or mouse.
var _show_cursor := true
var _lock := 0.0
var _bottom_lock := 0.0
## The frame the menu opened in. A press of that frame was still meant for the fight.
var _opened_in := -1
var _turn := 0.0
var _box := StyleBoxFlat.new()


func _ready() -> void:
	_game = get_node(game_path) as Game
	_game.hangar_opened.connect(_on_hangar_opened)
	_game.level_started.connect(func(_number: int) -> void: visible = false)
	_show_cursor = not DisplayServer.is_touchscreen_available()
	_box.set_corner_radius_all(14)
	_lay_out()
	visible = false


## The locks count game time, like the delay before the menu opens: a slow browser
## that runs the game below full speed gets the same game seconds.
func _physics_process(delta: float) -> void:
	if visible:
		_lock = maxf(_lock - delta, 0.0)
		_bottom_lock = maxf(_bottom_lock - delta, 0.0)


func _process(delta: float) -> void:
	if not visible:
		return
	queue_redraw()
	_show_off(delta)
	if _game.options_open:
		# BACK lies over FLY: a second tap on it must not take off.
		_bottom_lock = maxf(_bottom_lock, PRESS_LOCK)
		return
	if Engine.get_process_frames() == _opened_in:
		return
	var across := int(Input.is_action_just_pressed("move_right")) - int(Input.is_action_just_pressed("move_left"))
	var down := int(Input.is_action_just_pressed("move_down")) - int(Input.is_action_just_pressed("move_up"))
	if across != 0 or down != 0:
		_move_cursor(across, down)
	elif Input.is_action_just_pressed("fire") or Input.is_action_just_pressed("restart"):
		_show_cursor = true
		_press_item(_cursor, true)


func _input(event: InputEvent) -> void:
	if not visible or _game.options_open:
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
	return _cursor


## The level whose boss the card is about, or 0 when there is no card.
func next_boss_level() -> int:
	if _game.is_visiting() or Levels.is_last(_game.level):
		return 0
	return _game.level + 1


static func page_count() -> int:
	return ceili(Planes.ids().size() / float(PAGE_SIZE))


## The planes of the page that is shown.
func page_ids() -> Array:
	return Planes.ids().slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE)


## The ids that are on the screen now, row by row.
func rows() -> Array[Array]:
	if expanded:
		return [[NEXT], [TAKE_OFF]]
	if receipt_open:
		return [[RECEIPT], [TAKE_OFF]]
	if modules_open:
		return [[Catalog.FOCUS, Catalog.SPREAD], [MODULE_BACK], [ACTION, TAKE_OFF]]
	var found: Array[Array] = [[RECEIPT, TAB_PLANES, OPTIONS] if _game.is_visiting()
			else [RECEIPT, TAB_GEAR, TAB_PLANES, OPTIONS]]
	if next_boss_level() > 0:
		found.push_front([NEXT])
	var ids: Array = Catalog.ids() + [MODULE] if tab == TAB_GEAR else page_ids()
	for i in range(0, ids.size(), 2):
		found.append(ids.slice(i, i + 2))
	if tab == TAB_PLANES and page_count() > 1:
		found.append([PAGE_BACK, PAGE_ON])
	found.append([ACTION, TAKE_OFF])
	return found


## What the action button says for the chosen item.
func action_text() -> String:
	var price := Catalog.price(focus)
	if Planes.TABLE.has(focus) and _game.career.owns(focus):
		return "EQUIPPED" if _game.loadout.plane == focus else "EQUIP"
	match _game.why_not(focus):
		"": return "BUY  %d CR" % price
		"short": return "NEED %d MORE CR" % (price - _game.career.cr)
		"locked": return "LOCKED: CLEAR LEVEL %d" % Planes.TABLE[focus]["opens_after"]
		"needs": return "NEEDS %s" % Catalog.title(Catalog.GEAR[focus]["needs"])
		"full": return "FITTED" if focus != Catalog.REPAIR else "LIVES FULL"
		"early": return "AFTER LEVEL %d" % Catalog.MODULE_OPENS_AFTER
		"other": return "ONE MODULE A RUN"
		"single": return "ONE STREAM ONLY"
	return ""


## The line that says what the chosen item is and how long it lasts.
func detail_text() -> String:
	if Planes.TABLE.has(focus):
		return "%s: %s. Yours for good." % [Planes.TABLE[focus]["title"], Planes.TABLE[focus]["feel"]]
	if Catalog.MODULES.has(focus):
		if _game.loadout.is_single_stream():
			return "%s fires one stream: nothing for a module to move." % Planes.TABLE[_game.loadout.plane]["title"]
		return "%s: %s. This run only." % [Catalog.title(focus), Catalog.MODULES[focus]["effect"]]
	return "%s: %s. This run only." % [Catalog.GEAR[focus]["title"], Catalog.GEAR[focus]["effect"]]


## What the MODULE tile says on its right.
func module_tag() -> String:
	if _game.loadout.module != "":
		return "RESTING" if _game.loadout.is_single_stream() else "FITTED"
	if _game.level < Catalog.MODULE_OPENS_AFTER:
		return "LEVEL %d" % Catalog.MODULE_OPENS_AFTER
	return "ONE STREAM" if _game.loadout.is_single_stream() else "%d CR" % Catalog.price(Catalog.FOCUS)


func _can_act() -> bool:
	if Planes.TABLE.has(focus) and _game.career.owns(focus):
		return _game.loadout.plane != focus
	return _game.why_not(focus) == ""


func _press(at: Vector2) -> void:
	get_viewport().set_input_as_handled()
	_show_cursor = false
	# With the diagram or the receipt open, a tap anywhere but CONTINUE closes it
	# and does no more.
	if (expanded or receipt_open) and not areas[TAKE_OFF].has_point(at):
		if _lock == 0.0:
			_cursor = NEXT if expanded else RECEIPT
			expanded = false
			receipt_open = false
		return
	for row in rows():
		for id: String in row:
			if areas[id].has_point(at):
				_cursor = id
				_press_item(id, false)
				return
	# A tap beside the modules' cards and buttons closes them.
	if modules_open and _lock == 0.0:
		_close_modules()


func _press_item(id: String, by_key: bool) -> void:
	if _lock > 0.0 or (_bottom_lock > 0.0 and (id == TAKE_OFF or id == ACTION)):
		return
	if id == TAKE_OFF:
		_game.take_off()
	elif id == ACTION:
		var done := false
		if Planes.TABLE.has(focus):
			done = _game.choose_plane(focus) if _game.career.owns(focus) else _game.buy_plane(focus)
		elif Catalog.MODULES.has(focus):
			done = _game.buy_module(focus)
		else:
			done = _game.buy_gear(focus)
		if done:
			_lock = PRESS_LOCK
	elif id == NEXT:
		expanded = not expanded
	elif id == RECEIPT:
		receipt_open = not receipt_open
	elif id == OPTIONS:
		_game.open_options()
	elif id == MODULE:
		modules_open = true
		_look_at(_game.loadout.module if _game.loadout.module != "" else Catalog.FOCUS)
		_cursor = focus
	elif id == MODULE_BACK:
		_close_modules()
	elif id == TAB_GEAR or id == TAB_PLANES:
		_open_tab(id)
	elif id == PAGE_BACK or id == PAGE_ON:
		page = posmod(page + (1 if id == PAGE_ON else -1), page_count())
		_look_at(page_ids()[0])
	else:
		_look_at(id)
		if by_key:
			_cursor = ACTION
	queue_redraw()


func _open_tab(id: String) -> void:
	tab = id
	_look_at(Catalog.ENGINE if tab == TAB_GEAR else _game.loadout.plane)
	if tab == TAB_PLANES:
		page = Planes.ids().find(focus) / PAGE_SIZE


func _close_modules() -> void:
	modules_open = false
	_look_at(Catalog.ENGINE)
	_cursor = MODULE
	queue_redraw()


## Chooses what the button and the comparison are about.
func _look_at(id: String) -> void:
	if id != focus:
		_turn = 0.0
	focus = id


## The plane under the cursor turns above the menu; with gear in view it is the
## equipped one again.
func _show_off(delta: float) -> void:
	if Planes.TABLE.has(focus):
		_turn = wrapf(_turn + TURN_SPEED * delta, 0.0, TAU)
		_game.show_preview(focus, _turn)
	else:
		_game.show_preview(_game.loadout.plane, 0.0)


func _move_cursor(across: int, down: int) -> void:
	# The first press after a touch only brings the cursor back.
	if _show_cursor:
		var all := rows()
		var row := 0
		var column := 0
		for i in all.size():
			if all[i].has(_cursor):
				row = i
				column = all[i].find(_cursor)
		if down != 0:
			var x := areas[_cursor].get_center().x
			row = clampi(row + down, 0, all.size() - 1)
			# Up and down pass by the buttons beside the tabs; go left or right for them.
			column = -1
			for i in all[row].size():
				if all[row][i] in [RECEIPT, OPTIONS] and all[row].size() > 1:
					continue
				if column < 0 or absf(areas[all[row][i]].get_center().x - x) < absf(areas[all[row][column]].get_center().x - x):
					column = i
		_cursor = all[row][clampi(column + across, 0, all[row].size() - 1)]
		if _cursor != NEXT:
			expanded = false
		if _cursor != RECEIPT:
			receipt_open = false
		# Moving over an item chooses it, so the button below is about it.
		if Catalog.GEAR.has(_cursor) or Catalog.MODULES.has(_cursor) or Planes.TABLE.has(_cursor):
			_look_at(_cursor)
	_show_cursor = true
	queue_redraw()


func _on_hangar_opened() -> void:
	expanded = false
	receipt_open = false
	modules_open = false
	_open_tab(TAB_PLANES if _game.is_visiting() else TAB_GEAR)
	_cursor = focus
	visible = true
	_opened_in = Engine.get_process_frames()
	_lock = PRESS_LOCK
	_bottom_lock = 0.0 if _game.is_visiting() else OPEN_LOCK


func _lay_out() -> void:
	areas[TAB_GEAR] = Rect2(Vector2(MARGIN, TABS_TOP), TAB_SIZE)
	areas[TAB_PLANES] = Rect2(Vector2(MARGIN + TAB_SIZE.x + GAP, TABS_TOP), TAB_SIZE)
	var gear := Catalog.ids() + [MODULE]
	for i in gear.size():
		areas[gear[i]] = Rect2(Vector2(MARGIN + (i % 2) * (TILE.x + GAP), ITEMS_TOP + (i / 2) * (TILE.y + 8.0)), TILE)
	var planes := Planes.ids()
	for i in planes.size():
		areas[planes[i]] = Rect2(Vector2(MARGIN + (i % 2) * (PLANE_SIZE.x + GAP),
				ITEMS_TOP + (i % PAGE_SIZE / 2) * (PLANE_SIZE.y + 8.0)), PLANE_SIZE)
	areas[PAGE_BACK] = PAGE_BACK_AREA
	areas[PAGE_ON] = PAGE_ON_AREA
	areas[NEXT] = NEXT_AREA
	areas[RECEIPT] = RECEIPT_BUTTON
	areas[OPTIONS] = OPTIONS_BUTTON
	for id: String in MODULE_CARDS:
		areas[id] = MODULE_CARDS[id]
	areas[MODULE_BACK] = MODULE_BACK_AREA
	areas[ACTION] = ACTION_AREA
	areas[TAKE_OFF] = TAKE_OFF_AREA


## The line under the balance after a level; right after the rescue it says so (#70).
func subtitle() -> String:
	var line := "Earned %d CR this run. Next: %s" % [_game.score, Levels.title(_game.level + 1)]
	return "★ RESCUE RIBBON ★  " + line if _ribbon() else line


## The story caption before the next level, or "" (a visit, or captions off).
func story_text() -> String:
	if _game.is_visiting() or not _game.settings.story:
		return ""
	return Levels.story(_game.level + 1)


func _ribbon() -> bool:
	return not _game.is_visiting() and _game.rescue.rescued and not Levels.pods(_game.level).is_empty()


func _draw() -> void:
	var width := size.x
	draw_rect(Rect2(0.0, MENU_TOP, width, size.y - MENU_TOP), COVER)
	draw_rect(Rect2(0.0, MENU_TOP, width, 3.0), ACCENT)
	var visiting := _game.is_visiting()
	_text("HANGAR" if visiting else "LEVEL %d CLEAR" % _game.level, Vector2(0.0, 456.0), width, 44, TEXT)
	_text("BALANCE %d CR" % _game.career.cr, Vector2(0.0, 494.0), width, 34, GOLD)
	_text("Choose your plane" if visiting else subtitle(), Vector2(0.0, 524.0), width, 22,
			GOLD if _ribbon() else TEXT_SOFT)
	if not visiting:
		_draw_tab(TAB_GEAR, "GEAR (this run)")
	_draw_tab(TAB_PLANES, "PLANES (yours)")
	if tab == TAB_GEAR:
		for id in Catalog.ids():
			_draw_gear(id)
		_draw_module_tile()
	else:
		for id: String in page_ids():
			_draw_plane(id)
		if page_count() > 1:
			_draw_pager()
		_draw_compare()
	if modules_open:
		_draw_modules()
	var ready := _bottom_lock == 0.0
	_draw_box(ACTION, BUY if _can_act() and ready else ITEM_DIM, Color.TRANSPARENT)
	_text(action_text(), Vector2(ACTION_AREA.position.x, ACTION_AREA.position.y + 62.0), ACTION_AREA.size.x, 30,
			DARK if _can_act() and ready else TEXT_SOFT)
	_draw_box(TAKE_OFF, ITEM if ready else ITEM_DIM, ACCENT if ready else Color.TRANSPARENT)
	_text("FLY" if visiting else "CONTINUE", Vector2(TAKE_OFF_AREA.position.x, TAKE_OFF_AREA.position.y + 56.0),
			TAKE_OFF_AREA.size.x, 34, TEXT if ready else TEXT_DIM)
	_text("CR is saved" if not visiting else "starts a run",
			Vector2(TAKE_OFF_AREA.position.x, TAKE_OFF_AREA.position.y + 86.0), TAKE_OFF_AREA.size.x, 19, TEXT_SOFT)
	_draw_box(RECEIPT, ITEM, ACCENT if receipt_open else Color.TRANSPARENT)
	_text("RECEIPT", RECEIPT_BUTTON.position + Vector2(0.0, 52.0), RECEIPT_BUTTON.size.x, 22, TEXT)
	_draw_box(OPTIONS, ITEM, Color.TRANSPARENT)
	_text("CONTROLS", OPTIONS_BUTTON.position + Vector2(0.0, 52.0), OPTIONS_BUTTON.size.x, 22, TEXT)
	if receipt_open:
		_game.receipt.draw(self, RECEIPT_AREA, _game.career.cr, _game.career.notice)
	if story_text() != "":
		_box.bg_color = Color(0.04, 0.06, 0.12, 0.85)
		_box.border_color = Color.TRANSPARENT
		_box.set_border_width_all(0)
		draw_style_box(_box, STORY_AREA)
		draw_multiline_string(ThemeDB.fallback_font, STORY_AREA.position + Vector2(8.0, 24.0), story_text(),
				HORIZONTAL_ALIGNMENT_CENTER, STORY_AREA.size.x - 16.0, 20, 2, TEXT_SOFT)
	if next_boss_level() > 0:
		_draw_next()
	_text(detail_text(), Vector2(0.0, 1248.0), width, 22, TEXT)
	if _show_cursor:
		_text("Arrows or stick: choose    Fire or Enter: press", Vector2(0.0, 1272.0), width, 18, TEXT_SOFT)


## The next boss: its shape, one threat and the answer to it, and on request a
## picture of the attack. The words are in levels.gd.
func _draw_next() -> void:
	var number := next_boss_level()
	var kind: String = Levels.boss(number)["kind"]
	var intel: Dictionary = Levels.level(number)["intel"]
	var at := NEXT_AREA.position
	_draw_box(NEXT, Color(0.06, 0.1, 0.19, 0.96), ACCENT)
	BossArt.silhouette(self, kind, at + Vector2(62.0, 54.0), 0.9)
	_text("NEXT: %s" % Boss.NAMES[kind], at + Vector2(124.0, 32.0), -1.0, 26, GOLD)
	_text_right("close" if expanded else "tap for diagram", at + Vector2(NEXT_AREA.size.x - 14.0, 30.0), 18, TEXT_SOFT)
	_text(intel["threat"], at + Vector2(124.0, 62.0), -1.0, 22, TEXT)
	_text(intel["counter"], at + Vector2(124.0, 90.0), -1.0, 22, ACCENT)
	if expanded:
		_box.bg_color = Color(0.04, 0.06, 0.12)
		_box.border_color = ACCENT
		_box.set_border_width_all(3)
		draw_style_box(_box, DIAGRAM_AREA)
		BossArt.diagram(self, kind, DIAGRAM_AREA.grow(-10.0))


func _draw_tab(id: String, label: String) -> void:
	_draw_box(id, ITEM if tab == id else ITEM_DIM, GOLD if tab == id else Color.TRANSPARENT)
	_text(label, areas[id].position + Vector2(0.0, 54.0), areas[id].size.x, 28, TEXT if tab == id else TEXT_DIM)


func _draw_gear(id: String) -> void:
	var area := areas[id]
	var row: Dictionary = Catalog.GEAR[id]
	var why := _game.why_not(id)
	var open := why == ""
	_draw_box(id, ITEM if open else ITEM_DIM, GOLD if focus == id else Color.TRANSPARENT)
	var title: String = row["title"]
	if int(row["steps"]) > 1:
		title += " %d/%d" % [_game.loadout.step(id), row["steps"]]
	_text(title, area.position + Vector2(14.0, 36.0), -1.0, 24, TEXT if open else TEXT_DIM)
	_text(row["effect"], area.position + Vector2(14.0, 70.0), -1.0, 20, TEXT_SOFT if open else TEXT_DIM)
	var tag := "%d CR" % row["price"]
	if why == "full":
		tag = "FULL" if id == Catalog.REPAIR else "FITTED"
	elif why == "needs":
		tag = "LOCKED"
	_text_right(tag, area.position + Vector2(area.size.x - 14.0, 36.0), 22, GOLD if open else TEXT_DIM)


func _draw_module_tile() -> void:
	var area := areas[MODULE]
	var held := _game.loadout.module
	var open := held != "" or _game.why_not(Catalog.FOCUS) in ["", "short"]
	_draw_box(MODULE, ITEM if open else ITEM_DIM, Color.TRANSPARENT)
	var title := "MODULE" if held == "" else Catalog.title(held)
	_text(title, area.position + Vector2(14.0, 36.0), -1.0, 24, TEXT if open else TEXT_DIM)
	_text("focus or spread" if held == "" else str(Catalog.MODULES[held]["effect"]),
			area.position + Vector2(14.0, 70.0), -1.0, 20, TEXT_SOFT if open else TEXT_DIM)
	_text_right(module_tag(), area.position + Vector2(area.size.x - 14.0, 36.0), 20, GOLD if open else TEXT_DIM)


## The two modules over the shop, each with this jet's bolts drawn both ways.
func _draw_modules() -> void:
	_box.bg_color = Color(0.04, 0.06, 0.12)
	_box.border_color = ACCENT
	_box.set_border_width_all(3)
	draw_style_box(_box, MODULE_AREA)
	_text("ONE MODULE A RUN", Vector2(MODULE_AREA.position.x, 576.0), MODULE_AREA.size.x, 26, TEXT)
	for id: String in MODULE_CARDS:
		var area := areas[id]
		var row: Dictionary = Catalog.MODULES[id]
		_draw_box(id, ITEM, GOLD if focus == id else Color.TRANSPARENT)
		_text(row["title"], area.position + Vector2(0.0, 38.0), area.size.x, 30, TEXT)
		_text(row["use"], area.position + Vector2(0.0, 66.0), area.size.x, 20, TEXT_SOFT)
		ModulePreview.draw(self, Vector2(area.get_center().x, area.end.y - 60.0), _game.loadout, id)
		var state := "%d CR" % row["price"]
		if _game.loadout.module == id:
			state = "FITTED"
		elif _game.loadout.is_single_stream():
			state = "no effect on this plane"
		_text(state, Vector2(area.position.x, area.end.y - 14.0), area.size.x, 22, GOLD)
	_draw_box(MODULE_BACK, ITEM, ACCENT)
	_text("BACK TO GEAR", MODULE_BACK_AREA.position + Vector2(0.0, 54.0), MODULE_BACK_AREA.size.x, 26, TEXT)


func _draw_plane(id: String) -> void:
	var area := areas[id]
	var row: Dictionary = Planes.TABLE[id]
	var owned := _game.career.owns(id)
	var on_sale := owned or Planes.is_open(id, _game.career.best_level)
	_draw_box(id, ITEM if on_sale else ITEM_DIM, GOLD if focus == id else Color.TRANSPARENT)
	_text(row["title"], area.position + Vector2(0.0, 34.0), area.size.x, 28, TEXT if on_sale else TEXT_DIM)
	_text(row["feel"], area.position + Vector2(0.0, 61.0), area.size.x, 20, TEXT_SOFT if on_sale else TEXT_DIM)
	var state := "%d CR" % row["price"]
	if _game.loadout.plane == id:
		state = "EQUIPPED"
	elif owned:
		state = "OWNED"
	elif not on_sale:
		state = "locked: clear level %d" % row["opens_after"]
	_text(state, area.position + Vector2(0.0, 90.0), area.size.x, 23, GOLD if on_sale else TEXT_DIM)


func _draw_pager() -> void:
	_draw_box(PAGE_BACK, ITEM, Color.TRANSPARENT)
	_draw_box(PAGE_ON, ITEM, Color.TRANSPARENT)
	_text("< MORE", PAGE_BACK_AREA.position + Vector2(0.0, 54.0), PAGE_BACK_AREA.size.x, 26, TEXT)
	_text("MORE >", PAGE_ON_AREA.position + Vector2(0.0, 54.0), PAGE_ON_AREA.size.x, 26, TEXT)
	_text("page %d of %d" % [page + 1, page_count()], Vector2(0.0, 906.0), size.x, 22, TEXT_SOFT)


## The plane under the cursor beside the equipped one; the blue parts are this run's gear.
func _draw_compare() -> void:
	var top := COMPARE_AREA.position.y
	var other := focus != _game.loadout.plane
	_text("YOURS: %s" % Planes.TABLE[_game.loadout.plane]["title"], Vector2(250.0, top + 24.0), 210.0, 18, TEXT_SOFT)
	if other:
		_text(Planes.TABLE[focus]["title"], Vector2(470.0, top + 24.0), 210.0, 18, GOLD)
	var found := PlaneCompare.rows(_game.loadout, focus)
	var bonus := false
	for i in found.size():
		var row: Dictionary = found[i]
		var baseline := top + 56.0 + i * PlaneCompare.ROW
		_text(row["name"], Vector2(44.0, baseline), -1.0, 20, TEXT_SOFT)
		_draw_value(row["now"], row["now_bonus"], 355.0, baseline, TEXT)
		bonus = bonus or row["now_bonus"] != "" or (other and row["other_bonus"] != "")
		if other:
			var colour: Color = TEXT if row["better"] == 0 else (BETTER if row["better"] > 0 else WORSE)
			_draw_value(row["other"], row["other_bonus"], 575.0, baseline, colour)
	if bonus:
		_text("blue: added by this run's gear", Vector2(0.0, top + 166.0), size.x, 17, ACCENT)


## A number centred on `middle`, with the gear's part after it.
func _draw_value(value: String, bonus: String, middle: float, baseline: float, colour: Color) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 21).x
	var extra := " " + bonus if bonus != "" else ""
	var all := width + font.get_string_size(extra, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 19).x
	var x := middle - all / 2.0
	_text(value, Vector2(x, baseline), -1.0, 21, colour)
	if extra != "":
		_text(extra, Vector2(x + width, baseline), -1.0, 19, ACCENT)


## An item's background, with the cursor or else `ring` around it.
func _draw_box(id: String, colour: Color, ring: Color) -> void:
	var chosen := _show_cursor and _cursor == id
	_box.bg_color = colour
	_box.border_color = TEXT if chosen else ring
	_box.set_border_width_all(5 if chosen else (3 if ring.a > 0.0 else 0))
	draw_style_box(_box, areas[id])


## Text with its baseline at `at`; centred when a width is given.
func _text(text: String, at: Vector2, width: float, font_size: int, colour: Color) -> void:
	var alignment := HORIZONTAL_ALIGNMENT_CENTER if width > 0.0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(ThemeDB.fallback_font, at, text, alignment, width, font_size, colour)


func _text_right(text: String, at: Vector2, font_size: int, colour: Color) -> void:
	var width := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	_text(text, at - Vector2(width, 0.0), -1.0, font_size, colour)
