class_name PracticeScreen
extends Control
## Boss practice (#65): the list of bosses met so far, the five-boss challenge under
## it (#75), and the panel after a practice fight with Retry and Exit. The same panel
## ends the Storm Run (#78). The rules are in Game; nothing here pays or saves.
##
## Touch or mouse press a row. Keyboard and gamepad move with `move_up`/`move_down`
## and press with fire or Enter; H or gamepad Y goes back. On the end panel Enter or
## R retries and H or Y exits.

const CHALLENGE_AREA := Rect2(80.0, 996.0, 560.0, 88.0)
const BACK_AREA := Rect2(190.0, 1096.0, 340.0, 96.0)
const RETRY_AREA := Rect2(190.0, 680.0, 340.0, 104.0)
const EXIT_AREA := Rect2(190.0, 808.0, 340.0, 104.0)
## Presses right after a screen appears do nothing, so a tap meant for the fight or
## for the button that opened it is not taken twice.
const PRESS_LOCK := 0.5

@export var game_path := NodePath("../../Game")

var _game: Game
var _box := StyleBoxFlat.new()
var _cursor := 0
var _lock := 0.0
var _won := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game = get_node(game_path) as Game
	_game.practice_menu_opened.connect(_on_menu_opened)
	_game.practice_ended.connect(_on_practice_ended)
	_box.set_corner_radius_all(14)


static func row_area(number: int) -> Rect2:
	return Rect2(80.0, 240.0 + (number - 1) * 152.0, 560.0, 136.0)


func _physics_process(delta: float) -> void:
	_lock = maxf(_lock - delta, 0.0)


func _process(_delta: float) -> void:
	queue_redraw()
	if _lock > 0.0:
		return
	if _game.state == Game.State.PRACTICE_MENU:
		var move := int(Input.is_action_just_pressed("move_down")) - int(Input.is_action_just_pressed("move_up"))
		if move != 0:
			_cursor = clampi(_cursor + move, 0, Levels.count() + 1)
		elif Input.is_action_just_pressed("hangar"):
			_game.exit_practice()
		elif Input.is_action_just_pressed("fire") or Input.is_action_just_pressed("restart"):
			if _cursor == Levels.count() + 1:
				_game.exit_practice()
			elif _cursor == Levels.count():
				_game.start_challenge()
			else:
				_game.start_practice(_cursor + 1)
	elif _game.state == Game.State.PRACTICE_OVER:
		if Input.is_action_just_pressed("restart"):
			_game.retry_practice()
		elif Input.is_action_just_pressed("hangar"):
			_game.exit_practice()


func _input(event: InputEvent) -> void:
	if _game.state != Game.State.PRACTICE_MENU and _game.state != Game.State.PRACTICE_OVER:
		return
	var at := Vector2.INF
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		at = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		at = event.position
	# The sound button stays in reach on the end panel.
	if at == Vector2.INF or (_game.state == Game.State.PRACTICE_OVER and MuteButton.AREA.has_point(at)):
		return
	get_viewport().set_input_as_handled()
	if _lock > 0.0:
		return
	if _game.state == Game.State.PRACTICE_MENU:
		if BACK_AREA.has_point(at):
			_game.exit_practice()
			return
		if CHALLENGE_AREA.has_point(at):
			_game.start_challenge()
			return
		for number in range(1, Levels.count() + 1):
			if row_area(number).has_point(at):
				_game.start_practice(number)
				return
	elif RETRY_AREA.has_point(at):
		_game.retry_practice()
	elif EXIT_AREA.has_point(at):
		_game.exit_practice()


func _on_menu_opened() -> void:
	_cursor = 0
	_lock = PRESS_LOCK


func _on_practice_ended(won: bool) -> void:
	_won = won
	_lock = PRESS_LOCK


func _draw() -> void:
	var width := size.x
	var soft := Color(0.72, 0.82, 0.95)
	if _game.state == Game.State.PRACTICE_MENU:
		# The bottom strip stays open for the version line.
		draw_rect(Rect2(0.0, 0.0, width, 1200.0), Color(0.03, 0.05, 0.1, 0.97))
		_text("BOSS PRACTICE", 140.0, 56, Color.WHITE)
		_text("No CR or gear. Three lives, your plane.", 192.0, 24, soft)
		var keys := not DisplayServer.is_touchscreen_available()
		for number in range(1, Levels.count() + 1):
			var area := row_area(number)
			var met := _game.encounters.has(number, _game.career)
			_panel(area, met, keys and _cursor == number - 1)
			var kind: String = Levels.boss(number)["kind"]
			BossArt.silhouette(self, kind, area.position + Vector2(84.0, 66.0), 1.0,
					BossArt.HULL if met else Color(0.2, 0.25, 0.35))
			var boss_name: String = Boss.NAMES[kind] if met else "???"
			_left(boss_name, area.position + Vector2(180.0, 62.0), 38, Color.WHITE if met else Color(0.5, 0.57, 0.68))
			_left("Level %d" % number if met else "Level %d: not met yet" % number,
					area.position + Vector2(180.0, 104.0), 24, soft)
		_challenge_row(keys and _cursor == Levels.count())
		_button(BACK_AREA, "BACK", keys and _cursor == Levels.count() + 1)
	elif _game.state == Game.State.PRACTICE_OVER and _game.storm:
		draw_rect(Rect2(60.0, 420.0, width - 120.0, 540.0), Color(0.04, 0.06, 0.12, 0.93))
		_text("STORM RUN", 484.0, 32, soft)
		_text(storm_headline(), 552.0, 56, Color.WHITE)
		var lines := storm_lines()
		_text(lines[0], 604.0, 30, Color.WHITE)
		_text(lines[1], 648.0, 28, soft)
		_button(RETRY_AREA, "RETRY", false)
		_button(EXIT_AREA, "EXIT", false)
	elif _game.state == Game.State.PRACTICE_OVER and _game.challenge:
		draw_rect(Rect2(60.0, 420.0, width - 120.0, 540.0), Color(0.04, 0.06, 0.12, 0.93))
		_text("FIVE-BOSS CHALLENGE", 484.0, 32, soft)
		_text(headline(), 552.0, 56, Color.WHITE)
		var lines := result_lines()
		_text(lines[0], 604.0, 30, Color.WHITE)
		_text(lines[1], 648.0, 28, Color(1.0, 0.82, 0.3) if _game.challenge_new_best else soft)
		_button(RETRY_AREA, "RESTART", false)
		_button(EXIT_AREA, "EXIT", false)
	elif _game.state == Game.State.PRACTICE_OVER:
		draw_rect(Rect2(60.0, 420.0, width - 120.0, 540.0), Color(0.04, 0.06, 0.12, 0.93))
		_text("PRACTICE", 500.0, 36, soft)
		_text("%s DOWN" % _game.boss.title() if _won else "SHOT DOWN", 580.0, 60, Color.WHITE)
		_text("Nothing was earned or lost.", 634.0, 26, soft)
		_button(RETRY_AREA, "RETRY", false)
		_button(EXIT_AREA, "EXIT", false)


## The second line of the challenge's row: how to open it, or the time to beat.
func challenge_note() -> String:
	if not _game.challenge_unlocked():
		return "Win the campaign to unlock"
	var plane := _game.career.selected
	var best := _game.challenge_times.ticks(plane)
	if best == 0:
		return "%s: no full clear yet" % Catalog.title(plane)
	return "%s best: %s" % [Catalog.title(plane), ChallengeTimes.clock(best)]


## What the panel after a Storm Run says: the large line and two lines under it.
func storm_headline() -> String:
	return "STORM CLEARED" if _won else "SHOT DOWN"


func storm_lines() -> Array[String]:
	var first := "%s and %s down" % [Boss.NAMES[StormRun.boss(1)["kind"]], Boss.NAMES[StormRun.boss(2)["kind"]]] \
			if _won else "Shot down in stage %d of %d" % [_game.storm_stage, StormRun.STAGES]
	return [first, "%s, %s. Nothing was saved." % [_counted(_game.storm_gates_total, "gate"),
			_counted(_game.storm_shields, "shield")]]


## "1 gate", "2 gates", "0 shields": the word agrees with the number (#83).
static func _counted(count: int, word: String) -> String:
	return "%d %s%s" % [count, word, "" if count == 1 else "s"]


## What the panel after a challenge says, in large and then in two lines.
func headline() -> String:
	return "ALL FIVE DOWN" if _won else "SHOT DOWN"


func result_lines() -> Array[String]:
	var plane := _game.loadout.plane
	if not _won:
		return ["At boss %d of %d" % [_game.level, Levels.count()], "No time saved."]
	var time := "%s with %s" % [ChallengeTimes.clock(_game.challenge_ticks), Catalog.title(plane)]
	if _game.challenge_new_best:
		return [time, "NEW BEST"]
	return [time, "Best: %s" % ChallengeTimes.clock(_game.challenge_times.ticks(plane))]


func _challenge_row(chosen: bool) -> void:
	var open := _game.challenge_unlocked()
	_panel(CHALLENGE_AREA, open, chosen)
	var font := ThemeDB.fallback_font
	draw_string(font, CHALLENGE_AREA.position + Vector2(0.0, 40.0), "FIVE-BOSS CHALLENGE",
			HORIZONTAL_ALIGNMENT_CENTER, CHALLENGE_AREA.size.x, 34,
			Color.WHITE if open else Color(0.5, 0.57, 0.68))
	draw_string(font, CHALLENGE_AREA.position + Vector2(0.0, 72.0), challenge_note(),
			HORIZONTAL_ALIGNMENT_CENTER, CHALLENGE_AREA.size.x, 22, Color(0.72, 0.82, 0.95))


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
