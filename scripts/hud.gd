class_name Hud
extends CanvasLayer
## Score, lives, the game-over panel, a short controls hint and a red edge glow
## when the jet is hit. It only shows what the Game reports; it holds no run state.
##
## Text is large, white with a dark outline, so it reads on any part of the sky.
## A hit only tints the screen edges briefly: no full-screen flash.

## How long the controls hint stays at the start of the first run, in seconds.
const HINT_TIME := 5.0
## How long the red edge glow lasts after a hit, in seconds.
const HIT_GLOW_TIME := 0.35
const MARGIN := 32.0

@export var game_path := NodePath("../Game")

var _game: Game
var _score: Label
var _lives: Label
var _hint: Label
var _over_panel: Control
var _over_score: Label
var _over_best: Label
var _over_prompt: Label
var _glow: Control
var _hint_left := HINT_TIME
var _glow_left := 0.0


func _ready() -> void:
	_build()
	_game = get_node(game_path) as Game
	_game.score_changed.connect(_on_score_changed)
	_game.lives_changed.connect(_on_lives_changed)
	_game.player_hit.connect(_on_player_hit)
	_game.run_started.connect(_on_run_started)
	_game.run_ended.connect(_on_run_ended)
	_on_score_changed(_game.score)
	_on_lives_changed(_game.lives)
	_over_panel.visible = _game.state == Game.State.GAME_OVER


func _process(delta: float) -> void:
	if _hint.visible:
		_hint_left -= delta
		_hint.modulate.a = clampf(_hint_left, 0.0, 1.0)
		_hint.visible = _hint_left > 0.0
	if _glow_left > 0.0:
		_glow_left = maxf(_glow_left - delta, 0.0)
		_glow.queue_redraw()
	if _over_panel.visible:
		_over_prompt.visible = _game.restart_unlocked()


func score_text() -> String:
	return _score.text


func lives_text() -> String:
	return _lives.text


func is_game_over_shown() -> bool:
	return _over_panel.visible


func game_over_text() -> String:
	return "%s %s %s" % [_over_score.text, _over_best.text, _over_prompt.text]


func is_hint_shown() -> bool:
	return _hint.visible


func hit_glow() -> float:
	return _glow_left


func _on_score_changed(score: int) -> void:
	_score.text = "SCORE %d" % score


func _on_lives_changed(lives: int) -> void:
	_lives.text = "LIVES %d" % maxi(lives, 0)


func _on_player_hit(_lives_left: int) -> void:
	_glow_left = HIT_GLOW_TIME
	_glow.queue_redraw()


func _on_run_started() -> void:
	_over_panel.visible = false
	_glow_left = 0.0
	_glow.queue_redraw()


func _on_run_ended(score: int) -> void:
	_hint.visible = false
	_over_score.text = "SCORE %d" % score
	_over_best.text = "BEST %d" % _game.best_score
	_over_prompt.visible = false
	_over_panel.visible = true


func _touch_controls() -> bool:
	return DisplayServer.is_touchscreen_available() \
			or OS.get_cmdline_user_args().has("--touch-ui")


func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_glow = Control.new()
	_glow.name = "HitGlow"
	_glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.draw.connect(_draw_glow)
	root.add_child(_glow)

	_score = _label("Score", 44)
	_score.position = Vector2(MARGIN, MARGIN)
	root.add_child(_score)

	_lives = _label("Lives", 44)
	_lives.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_lives.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lives.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_lives.offset_right = -MARGIN
	_lives.offset_top = MARGIN
	root.add_child(_lives)

	_hint = _label("Hint", 32)
	_hint.text = ("Left thumb: steer\nRight thumb: hold to fire" if _touch_controls()
			else "Move: arrows, WASD or stick\nFire: hold Space or A")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = 150.0
	root.add_child(_hint)

	_over_panel = PanelContainer.new()
	_over_panel.name = "GameOver"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.12, 0.78)
	style.set_corner_radius_all(24)
	style.set_content_margin_all(40.0)
	_over_panel.add_theme_stylebox_override("panel", style)
	_over_panel.set_anchors_preset(Control.PRESET_CENTER)
	_over_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_over_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_over_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_over_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	_over_panel.add_child(column)
	var title := _label("Title", 84)
	title.text = "GAME OVER"
	column.add_child(title)
	_over_score = _label("FinalScore", 48)
	column.add_child(_over_score)
	_over_best = _label("Best", 36)
	column.add_child(_over_best)
	_over_prompt = _label("Prompt", 32)
	_over_prompt.text = ("Tap to fly again" if _touch_controls()
			else "Press R, Fire or Start\nto fly again")
	column.add_child(_over_prompt)
	for label: Label in [title, _over_score, _over_best, _over_prompt]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_over_panel.visible = false


func _label(node_name: String, size: int) -> Label:
	var label := Label.new()
	label.name = node_name
	var settings := LabelSettings.new()
	settings.font_size = size
	settings.font_color = Color.WHITE
	settings.outline_size = maxi(6, roundi(size / 6.0))
	settings.outline_color = Color(0.02, 0.03, 0.08)
	label.label_settings = settings
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _draw_glow() -> void:
	if _glow_left <= 0.0:
		return
	var strength := _glow_left / HIT_GLOW_TIME
	var size := _glow.size
	var width := 28.0
	var colour := Color(1.0, 0.15, 0.1, 0.45 * strength)
	_glow.draw_rect(Rect2(0.0, 0.0, size.x, width), colour)
	_glow.draw_rect(Rect2(0.0, size.y - width, size.x, width), colour)
	_glow.draw_rect(Rect2(0.0, width, width, size.y - width * 2.0), colour)
	_glow.draw_rect(Rect2(size.x - width, width, width, size.y - width * 2.0), colour)
