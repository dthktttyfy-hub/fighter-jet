class_name Hud
extends CanvasLayer
## Score, lives, the mission stage and twin-shot timer, the boss warning and health
## bar, the game-over and victory panel, a short controls hint and a red edge glow
## when the jet is hit. It only shows what the Game reports; it holds no run state.
##
## Text is large, white with a dark outline, so it reads on any part of the sky.
## A hit only tints the screen edges briefly: no full-screen flash.

## How long the controls hint stays at the start of the first run, in seconds.
const HINT_TIME := 5.0
## How long the red edge glow lasts after a hit, in seconds.
const HIT_GLOW_TIME := 0.35
const MARGIN := 32.0
## How long the big wave banner stays, and the "twin shot ended" note.
const BANNER_TIME := 2.0
const TWIN_END_NOTE_TIME := 1.2
## Below this many seconds the twin-shot timer blinks.
const TWIN_WARN_TIME := 2.0
const BOSS_BAR_SIZE := Vector2(420.0, 20.0)

@export var game_path := NodePath("../Game")

var _game: Game
var _score: Label
var _lives: Label
var _hint: Label
var _over_panel: Control
var _over_score: Label
var _over_best: Label
var _over_prompt: Label
var _over_title: Label
## True when the panel shows the mission result rather than game over.
var _victory := false
var _glow: Control
var _stage: Label
var _banner: Label
var _twin: Label
var _alert: Label
var _boss_bar: Control
var _boss_fill: ColorRect
var _hint_left := HINT_TIME
var _glow_left := 0.0
var _banner_left := 0.0
var _twin_note_left := 0.0


func _ready() -> void:
	_build()
	_game = get_node(game_path) as Game
	_game.score_changed.connect(_on_score_changed)
	_game.lives_changed.connect(_on_lives_changed)
	_game.player_hit.connect(_on_player_hit)
	_game.run_started.connect(_on_run_started)
	_game.run_ended.connect(_on_run_ended)
	_game.victory.connect(_on_victory)
	_game.stage_changed.connect(_on_stage_changed)
	_game.twin_changed.connect(_on_twin_changed)
	_on_score_changed(_game.score)
	_on_lives_changed(_game.lives)
	_over_panel.visible = _game.state == Game.State.GAME_OVER
	_on_stage_changed(_game.mission.status_text())


func _process(delta: float) -> void:
	_update_mission_display(delta)
	if _hint.visible:
		_hint_left -= delta
		_hint.modulate.a = clampf(_hint_left, 0.0, 1.0)
		_hint.visible = _hint_left > 0.0
	if _glow_left > 0.0:
		_glow_left = maxf(_glow_left - delta, 0.0)
		_glow.queue_redraw()
	if _over_panel.visible:
		_over_prompt.visible = _game.restart_unlocked()


## The wave banner, twin-shot timer, boss warning and health bar, read from Game.
func _update_mission_display(delta: float) -> void:
	_banner_left = maxf(_banner_left - delta, 0.0)
	_banner.visible = _banner_left > 0.0
	_banner.modulate.a = clampf(_banner_left / (BANNER_TIME * 0.5), 0.0, 1.0)

	_twin_note_left = maxf(_twin_note_left - delta, 0.0)
	if _game.guns.twin_active():
		var left := _game.guns.twin_time_left()
		_twin.text = "TWIN SHOT %.1f" % left
		_twin.visible = left > TWIN_WARN_TIME or fmod(left * 4.0, 1.0) < 0.6
		_twin.modulate = Color(0.5, 1.0, 1.0)
	elif _twin_note_left > 0.0:
		_twin.text = "TWIN SHOT ENDED"
		_twin.visible = true
		_twin.modulate = Color(1.0, 0.7, 0.4)
	else:
		_twin.text = ""
		_twin.visible = false

	var boss := _game.boss
	_boss_bar.visible = boss.is_active()
	if _boss_bar.visible:
		_boss_fill.size.x = BOSS_BAR_SIZE.x * boss.health_fraction()
	var alert := ""
	if _game.state == Game.State.PLAYING:
		if boss.phase == Boss.Phase.WARNING:
			alert = "WARNING!"
		elif boss.phase == Boss.Phase.EXPOSED:
			alert = "EYE OPEN: FIRE!"
	_alert.text = alert
	_alert.visible = alert != ""
	if boss.phase == Boss.Phase.WARNING:
		_alert.modulate = Color(1.0, 0.35, 0.3)
	else:
		_alert.modulate = Color(1.0, 0.95, 0.5)


func score_text() -> String:
	return _score.text


func lives_text() -> String:
	return _lives.text


func is_game_over_shown() -> bool:
	return _over_panel.visible


func game_over_text() -> String:
	return "%s %s %s" % [_over_score.text, _over_best.text, _over_prompt.text]


func is_victory_shown() -> bool:
	return _over_panel.visible and _victory


func stage_text() -> String:
	return _stage.text


## The big "WAVE n" banner, or "" once it has faded.
func banner_text() -> String:
	return _banner.text if _banner.visible else ""


## "TWIN SHOT n.n" while it runs, a short "ended" note afterwards, else "".
func twin_text() -> String:
	return _twin.text if _twin.visible else ""


## "WARNING!", "EYE OPEN: FIRE!" or "".
func alert_text() -> String:
	return _alert.text if _alert.visible else ""


func is_boss_bar_shown() -> bool:
	return _boss_bar.visible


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
	_victory = false
	_banner_left = 0.0
	_twin_note_left = 0.0
	_glow_left = 0.0
	_glow.queue_redraw()


func _on_stage_changed(text: String) -> void:
	_stage.text = text
	_banner.text = text
	_banner_left = BANNER_TIME


func _on_twin_changed(active: bool) -> void:
	if not active and _game.state == Game.State.PLAYING:
		_twin_note_left = TWIN_END_NOTE_TIME


func _on_victory(score: int) -> void:
	_victory = true
	_hint.visible = false
	_over_title.text = "MISSION\nCOMPLETE"
	_over_score.text = "SCORE %d" % score
	_over_best.text = "BEST %d" % _game.best_score
	_over_prompt.visible = false
	_over_panel.visible = true


func _on_run_ended(score: int) -> void:
	_victory = false
	_hint.visible = false
	_over_title.text = "GAME OVER"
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

	_stage = _label("Stage", 32)
	_stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_stage.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_stage.offset_top = 92.0
	root.add_child(_stage)

	_twin = _label("Twin", 32)
	_twin.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_twin.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_twin.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_twin.offset_top = 134.0
	_twin.visible = false
	root.add_child(_twin)

	_boss_bar = Control.new()
	_boss_bar.name = "BossBar"
	_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_bar.offset_left = -BOSS_BAR_SIZE.x / 2.0
	_boss_bar.offset_right = BOSS_BAR_SIZE.x / 2.0
	_boss_bar.offset_top = 182.0
	_boss_bar.offset_bottom = 182.0 + BOSS_BAR_SIZE.y
	var back := ColorRect.new()
	back.color = Color(0.02, 0.03, 0.08, 0.8)
	back.size = BOSS_BAR_SIZE
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bar.add_child(back)
	_boss_fill = ColorRect.new()
	_boss_fill.name = "Fill"
	_boss_fill.color = Color(1.0, 0.3, 0.3)
	_boss_fill.size = BOSS_BAR_SIZE
	_boss_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bar.add_child(_boss_fill)
	_boss_bar.visible = false
	root.add_child(_boss_bar)

	_banner = _label("Banner", 76)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = -330.0
	_banner.visible = false
	root.add_child(_banner)

	_alert = _label("Alert", 60)
	_alert.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert.set_anchors_preset(Control.PRESET_CENTER)
	_alert.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_alert.grow_vertical = Control.GROW_DIRECTION_BOTH
	_alert.offset_top = -200.0
	_alert.visible = false
	root.add_child(_alert)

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
	style.bg_color = Color(0.04, 0.06, 0.12, 0.9)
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
	_over_title = title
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
