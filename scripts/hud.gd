class_name Hud
extends CanvasLayer
## Score, lives, the level and its stage, twin-shot timer, the boss warning and health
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
## The opening story caption (#73): how long it stays and where its top is.
const STORY_TIME := 6.0
const STORY_TOP := 516.0
## The end panel stands on this line, clear of the buttons under it.
const END_PANEL_BOTTOM := HangarButton.END_AREA.position.y - 12.0
## The victory title is one line: with the ribbon and the ending the panel is tall, and
## two lines pushed it over the sound button.
const OVER_TITLE_SIZE := 84
const VICTORY_TITLE_SIZE := 56
const TWIN_END_NOTE_TIME := 1.2
## Below this many seconds the twin-shot timer blinks.
const TWIN_WARN_TIME := 2.0
## The boss bar is centred and stops short of the labels in the corner beside it: the level
## (up to 175 px wide with the Storm Run's "STORM 1 OF 2") and the lance timer (#83).
const BOSS_BAR_SIZE := Vector2(280.0, 20.0)
const BOSS_BAR_TOP := 182.0
## The chain readout sits under the score: the multiplier pops when it goes up, and
## a calm note shows for a moment when a hit ends the chain.
const CHAIN_TOP := 98.0
const POP_TIME := 0.3
const POP_SCALE := 0.4
const CHAIN_LOST_NOTE_TIME := 1.5
## The level sits under the chain readout and left of the boss bar.
const LEVEL_TOP := 152.0
## The Storm Run's gate count sits under the level, clear of the lance timer.
const GATES_TOP := 232.0
## The build footer (version, build time, commit) is one small line along the bottom
## edge, below the thumb controls, which end at y 1240. It shows with the controls hint at
## the start of a run and on the game-over and victory panels.
const FOOTER_SIZE := 20
const FOOTER_BOTTOM := 8.0

@export var game_path := NodePath("../Game")

var _game: Game
var _score: Label
var _lives: Label
var _chain_box: Control
var _multiplier: Label
var _progress: Label
var _over_chain: Label
var _hint: Label
var _footer: Label
var _build_info := BuildInfo.load_from()
var _over_panel: Control
var _over_score: Label
var _over_best: Label
var _over_ribbon: Label
var _over_prompt: Label
var _over_title: Label
## True when the panel shows the mission result rather than game over.
var _victory := false
var _glow: Control
var _level: Label
var _stage: Label
var _banner: Label
var _story: Label
var _over_story: Label
var _story_left := 0.0
var _twin: Label
var _lance: Label
var _gates: Label
var _alert: Label
var _marks: HitMarks
var _boss_bar: Control
var _boss_fill: ColorRect
## The mark at half of the boss bar, shown for the Tempest, which changes there.
var _boss_half: ColorRect
var _gate_progress := 0
var _hint_left := HINT_TIME
var _glow_left := 0.0
var _banner_left := 0.0
var _twin_note_left := 0.0
var _pop_left := 0.0
var _chain_lost_left := 0.0
var _chain_length := 0
var _chain_multiplier := 1
var _chain_next := 0


func _ready() -> void:
	# Runs while paused, only to keep the version line in view.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_game = get_node(game_path) as Game
	# Under the texts and the panels, over the red edge glow.
	_marks = HitMarks.new(_game)
	_glow.add_sibling(_marks)
	_game.score_changed.connect(_on_score_changed)
	_game.lives_changed.connect(_on_lives_changed)
	_game.player_hit.connect(_on_player_hit)
	_game.run_started.connect(_on_run_started)
	_game.run_ended.connect(_on_run_ended)
	_game.practice_menu_opened.connect(func() -> void:
		_over_panel.visible = false
		_hint.visible = false
		_hide_story())
	_game.storm_menu_opened.connect(func() -> void:
		_over_panel.visible = false
		_hint.visible = false
		_hide_story())
	_game.options_opened.connect(func() -> void:
		_hint.visible = false
		_hide_story())
	_game.settings.changed.connect(func() -> void:
		if not _game.settings.story:
			_hide_story())
	_game.victory.connect(_on_victory)
	_game.level_started.connect(_on_level_started)
	_game.level_cleared.connect(_on_level_cleared)
	_game.hangar_opened.connect(_show_fight.bind(false))
	_game.pod_rescued.connect(func(count: int) -> void:
		_show_banner("BOTH PODS SAFE" if count == Rescue.COUNT else "POD %d OF %d" % [count, Rescue.COUNT]))
	_game.stage_changed.connect(_on_stage_changed)
	_game.challenge_boss_down.connect(func(number: int) -> void:
		_stage.text = ""
		_show_banner("BOSS %d DOWN\nNEXT: %s" % [number, Boss.NAMES[Levels.boss(number + 1)["kind"]]]))
	_game.storm_gates_changed.connect(func(progress: int, _of: int) -> void: _gate_progress = progress)
	_game.storm_shield_earned.connect(func() -> void: _show_banner("SHIELD UP"))
	_game.storm_stage_cleared.connect(func(stage: int) -> void:
		_stage.text = ""
		_show_banner("STAGE %d CLEAR\nNEXT: %s" % [stage, Boss.NAMES[StormRun.boss(stage + 1)["kind"]]]))
	_game.twin_changed.connect(_on_twin_changed)
	_game.chain_changed.connect(_on_chain_changed)
	_game.chain_lost.connect(_on_chain_lost)
	_game.weapon_collected.connect(func(kind: String) -> void: _show_banner(kind.to_upper()))
	_on_score_changed(_game.score)
	_on_lives_changed(_game.lives)
	_on_level_started(_game.level)
	_over_panel.visible = _game.state == Game.State.GAME_OVER
	_on_stage_changed(_game.mission.status_text())
	_on_chain_changed(_game.chain.chain, _game.chain.multiplier(), _game.chain.next_step_at())


func _process(delta: float) -> void:
	# While paused every timer here stands still; only the version line comes up.
	if get_tree().paused:
		_footer.visible = true
		return
	_update_mission_display(delta)
	_marks.step(delta)
	if _hint.visible:
		_hint_left -= delta
		_hint.modulate.a = clampf(_hint_left, 0.0, 1.0)
		_hint.visible = _hint_left > 0.0
	if _story.visible:
		_story_left -= delta
		_story.modulate.a = clampf(_story_left, 0.0, 1.0)
		_story.visible = _story_left > 0.0
	if _glow_left > 0.0:
		_glow_left = maxf(_glow_left - delta, 0.0)
		_glow.queue_redraw()
	if _over_panel.visible:
		_over_prompt.visible = _game.restart_unlocked()
	_footer.visible = _hint.visible or _over_panel.visible \
			or _game.state == Game.State.PRACTICE_MENU or _game.state == Game.State.PRACTICE_OVER \
			or _game.state == Game.State.STORM_MENU or _game.options_open
	_update_chain_display(delta)


## The multiplier (with a short pop when it goes up), the progress towards the next
## step, and the note after a lost chain. Hidden at x1 with no chain.
func _update_chain_display(delta: float) -> void:
	_pop_left = maxf(_pop_left - delta, 0.0)
	_chain_lost_left = maxf(_chain_lost_left - delta, 0.0)
	var scale_now := 1.0 + POP_SCALE * _pop_left / POP_TIME
	_multiplier.scale = Vector2(scale_now, scale_now)
	_multiplier.visible = _chain_multiplier > 1
	_multiplier.text = "×%d" % _chain_multiplier
	if _chain_lost_left > 0.0:
		_progress.text = "CHAIN LOST"
		_progress.modulate = Color(0.75, 0.85, 1.0, clampf(_chain_lost_left, 0.0, 1.0))
		_progress.visible = true
	elif _chain_length > 0:
		_progress.text = "%d/%d" % [_chain_length, _chain_next] if _chain_next > 0 else "%d MAX" % _chain_length
		_progress.modulate = Color.WHITE
		_progress.visible = true
	else:
		_progress.visible = false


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

	_lance.visible = _game.guns.lance_active() and _level.visible
	_lance.text = "LANCE %.1f" % _game.guns.lance_time_left() if _lance.visible else ""

	var boss := _game.boss
	_boss_bar.visible = boss.is_active()
	if _boss_bar.visible:
		_boss_fill.size.x = BOSS_BAR_SIZE.x * boss.health_fraction()
		_boss_half.visible = boss.kind == "tempest"
	_gates.visible = _game.storm and _game.state == Game.State.PLAYING and not boss.is_active() and _level.visible
	if _gates.visible:
		_gates.text = "GATES %d OF %d" % [_gate_progress, StormRun.GATES_PER_WAVE]
		if _game.loadout.step(Catalog.SHIELD) > 0:
			_gates.text += "  SHIELD"
	var alert := ""
	if _game.state == Game.State.PLAYING:
		if boss.phase == Boss.Phase.WARNING:
			alert = boss.warning_text()
		elif boss.phase == Boss.Phase.EXPOSED:
			alert = boss.open_text()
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


## The multiplier shown ("x2") or "" at x1.
func multiplier_text() -> String:
	return _multiplier.text if _multiplier.visible else ""


## The chain progress ("7/10", "26 MAX"), the note "CHAIN LOST", or "".
func chain_text() -> String:
	return _progress.text if _progress.visible else ""


## The readout's screen rectangle, for the layout check.
func chain_rect() -> Rect2:
	return _chain_box.get_global_rect()


func longest_chain_text() -> String:
	return _over_chain.text


func is_game_over_shown() -> bool:
	return _over_panel.visible


func game_over_text() -> String:
	return "%s %s %s %s" % [_over_score.text, _over_chain.text, _over_best.text, _over_prompt.text]


func is_victory_shown() -> bool:
	return _over_panel.visible and _victory


func level_text() -> String:
	return _level.text if _level.visible else ""


func stage_text() -> String:
	return _stage.text


## "GATES n OF 3", with "SHIELD" while the jet has one, in the Storm Run between
## bosses; else "".
func gates_text() -> String:
	return _gates.text if _gates.visible else ""


## True while the mark at half of the boss bar shows.
func is_half_mark_shown() -> bool:
	return _boss_bar.visible and _boss_half.visible


## The big "WAVE n" banner, or "" once it has faded.
func banner_text() -> String:
	return _banner.text if _banner.visible else ""


## "TWIN SHOT n.n" while it runs, a short "ended" note afterwards, else "".
func twin_text() -> String:
	return _twin.text if _twin.visible else ""


## "LANCE n.n" while the lance runs, else "".
func lance_text() -> String:
	return _lance.text if _lance.visible else ""


## The boss warning, the open call ("EYE OPEN: FIRE!") or "".
func alert_text() -> String:
	return _alert.text if _alert.visible else ""


func is_boss_bar_shown() -> bool:
	return _boss_bar.visible


func is_hint_shown() -> bool:
	return _hint.visible


func footer_text() -> String:
	return _footer.text


func is_footer_shown() -> bool:
	return _footer.visible


## The story caption at the start of a run, or "" once it has gone (#73).
func story_text() -> String:
	return _story.text if _story.visible else ""


## The caption's lines and where it is on screen; 0 and empty once it has gone.
func story_lines() -> int:
	return _story.get_line_count() if _story.visible else 0


func story_rect() -> Rect2:
	return _story.get_global_rect() if _story.visible else Rect2()


## The last words of the story on the victory panel, or "".
func ending_text() -> String:
	return _over_story.text if _over_panel.visible and _over_story.visible else ""


## Where the end panel is on screen; empty when it is not shown.
func end_panel_rect() -> Rect2:
	return _over_panel.get_global_rect() if _over_panel.visible else Rect2()


func _hide_story() -> void:
	_story.visible = false


## The part of the screen the footer text really covers, in game pixels.
func footer_rect() -> Rect2:
	var box := _footer.get_global_rect()
	var width := minf(_footer.get_minimum_size().x, box.size.x)
	return Rect2(box.position.x + (box.size.x - width) / 2.0, box.position.y, width, box.size.y)


## True when the end panel shows the rescue ribbon (#70).
func is_ribbon_shown() -> bool:
	return _over_panel.visible and _over_ribbon.visible


func hit_marks() -> HitMarks:
	return _marks


func hit_glow() -> float:
	return _glow_left


func _on_score_changed(score: int) -> void:
	_score.text = "RUN CR %d" % score


func _on_lives_changed(lives: int) -> void:
	_lives.text = "LIVES %d" % maxi(lives, 0)


func _on_player_hit(_lives_left: int) -> void:
	_glow_left = HIT_GLOW_TIME
	_glow.queue_redraw()


func _on_run_started() -> void:
	_over_panel.visible = false
	_victory = false
	_banner_left = 0.0
	_chain_lost_left = 0.0
	_pop_left = 0.0
	_glow_left = 0.0
	_glow.queue_redraw()


func _on_chain_changed(length: int, multiplier: int, next_at: int) -> void:
	if multiplier > _chain_multiplier:
		_pop_left = POP_TIME
	_chain_length = length
	_chain_multiplier = multiplier
	_chain_next = next_at
	if length > 0:
		_chain_lost_left = 0.0


func _on_chain_lost(_length: int) -> void:
	_chain_lost_left = CHAIN_LOST_NOTE_TIME


## A level opens with its number and name on the banner, every stage after that with
## its own text.
func _on_stage_changed(text: String) -> void:
	_stage.text = text
	var opening := _game.mission.phase == Mission.Phase.OPENING
	var banner := "LEVEL %d\n%s" % [_game.level, Levels.title(_game.level)] if opening else text
	if opening and _game.storm:
		banner = "STORM %d OF %d\n%s" % [_game.level, StormRun.STAGES, StormRun.stage_name(_game.level)]
	if _game.mission.phase == Mission.Phase.WAVE and _game.rescue.is_running():
		# One line, so it does not cover the pods; the wave number stands at the top.
		banner = "RESCUE THE PODS"
	if _game.mission.phase == Mission.Phase.BOSS:
		banner = "BOSS\n%s" % _game.boss.title()
	_show_banner(banner)


func _on_level_started(number: int) -> void:
	_level.text = "PRACTICE" if _game.practice else "LEVEL %d" % number
	if _game.challenge:
		_level.text = "BOSS %d OF %d" % [number, Levels.count()]
	elif _game.storm:
		_level.text = "STORM %d OF %d" % [number, StormRun.STAGES]
	# The guns were made ready just now, which also ends twin shots of the run before.
	_twin_note_left = 0.0
	_show_fight(true)
	# Only the first line of the story shows here; the others wait in the hangar.
	_story.visible = number == 1 and not _game.practice and _game.settings.story
	_story_left = STORY_TIME
	_story.modulate.a = 1.0
	_story.text = Levels.story(1) if _story.visible else ""


func _on_level_cleared(number: int) -> void:
	_stage.text = ""
	_show_banner("LEVEL %d\nCLEAR" % number)


## Shows or hides what only means something in a fight; the hangar has its own text.
func _show_fight(on: bool) -> void:
	_level.visible = on
	_stage.visible = on
	_chain_box.visible = on
	_hint.visible = _hint.visible and on
	if not on:
		_banner_left = 0.0
		_hide_story()


func _show_banner(text: String) -> void:
	_banner.text = text
	_banner_left = BANNER_TIME


func _on_twin_changed(active: bool) -> void:
	if not active and _game.state == Game.State.PLAYING:
		_twin_note_left = TWIN_END_NOTE_TIME


func _on_victory(score: int) -> void:
	_victory = true
	_hint.visible = false
	_over_title.text = "MISSION COMPLETE"
	_over_title.label_settings.font_size = VICTORY_TITLE_SIZE
	_over_score.text = "EARNED %d CR" % score
	_over_best.text = "BALANCE %d CR" % _game.career.cr
	_over_chain.text = "LONGEST CHAIN %d" % _game.chain.longest
	_over_ribbon.visible = _game.rescue.rescued
	_over_story.visible = _game.settings.story
	_over_prompt.visible = false
	_over_panel.visible = true
	_hide_story()


func _on_run_ended(score: int) -> void:
	_victory = false
	_hint.visible = false
	_over_title.text = "GAME OVER"
	_over_title.label_settings.font_size = OVER_TITLE_SIZE
	_over_score.text = "EARNED %d CR" % score
	_over_best.text = "BALANCE %d CR" % _game.career.cr
	_over_chain.text = "LONGEST CHAIN %d" % _game.chain.longest
	_over_ribbon.visible = _game.rescue.rescued
	_over_story.visible = false
	_over_prompt.visible = false
	_over_panel.visible = true
	_hide_story()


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

	_chain_box = HBoxContainer.new()
	_chain_box.name = "Chain"
	_chain_box.position = Vector2(MARGIN, CHAIN_TOP)
	_chain_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chain_box.add_theme_constant_override("separation", 14)
	root.add_child(_chain_box)
	_multiplier = _label("Multiplier", 44)
	_multiplier.modulate = Color(1.0, 0.85, 0.2)
	_multiplier.pivot_offset = Vector2(0.0, 24.0)
	_chain_box.add_child(_multiplier)
	_progress = _label("Progress", 28)
	_progress.size_flags_vertical = Control.SIZE_SHRINK_END
	_chain_box.add_child(_progress)

	_level = _label("Level", 26)
	_level.position = Vector2(MARGIN, LEVEL_TOP)
	root.add_child(_level)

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

	_lance = _label("Lance", 32)
	_lance.position = Vector2(MARGIN, LEVEL_TOP + 40.0)
	_lance.modulate = Crystals.WEAPON_COLOURS[Crystals.LANCE]
	_lance.visible = false
	root.add_child(_lance)

	_gates = _label("Gates", 28)
	_gates.position = Vector2(MARGIN, GATES_TOP)
	_gates.modulate = Color(0.45, 1.0, 0.6)
	_gates.visible = false
	root.add_child(_gates)

	_boss_bar = Control.new()
	_boss_bar.name = "BossBar"
	_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_bar.offset_left = -BOSS_BAR_SIZE.x / 2.0
	_boss_bar.offset_right = BOSS_BAR_SIZE.x / 2.0
	_boss_bar.offset_top = BOSS_BAR_TOP
	_boss_bar.offset_bottom = BOSS_BAR_TOP + BOSS_BAR_SIZE.y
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
	_boss_half = ColorRect.new()
	_boss_half.name = "HalfMark"
	_boss_half.color = Color(1.0, 1.0, 1.0, 0.9)
	_boss_half.position = Vector2(BOSS_BAR_SIZE.x / 2.0 - 2.0, -5.0)
	_boss_half.size = Vector2(4.0, BOSS_BAR_SIZE.y + 10.0)
	_boss_half.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_half.visible = false
	_boss_bar.add_child(_boss_half)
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

	_story = _label("Story", 24)
	_story.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story.set_anchors_preset(Control.PRESET_TOP_WIDE)
	# Wide enough for one line, which fits between the level's name and CHANGE PLANE.
	_story.offset_left = MARGIN * 0.5
	_story.offset_right = -MARGIN * 0.5
	_story.offset_top = STORY_TOP
	_story.visible = false
	root.add_child(_story)

	_alert = _label("Alert", 60)
	_alert.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert.set_anchors_preset(Control.PRESET_CENTER)
	_alert.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_alert.grow_vertical = Control.GROW_DIRECTION_BOTH
	_alert.offset_top = -200.0
	_alert.visible = false
	root.add_child(_alert)

	_hint = _label("Hint", 32)
	_hint.text = ("Left thumb: steer\nRight thumb: hold to fire\nROLL: nothing can hit you" if _touch_controls()
			else "Move: arrows, WASD or stick\nFire: hold Space or A\nRoll past danger: E, X or B")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = 186.0
	root.add_child(_hint)

	_footer = _label("BuildFooter", FOOTER_SIZE)
	_footer.text = _build_info.footer_text()
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_footer.offset_bottom = -FOOTER_BOTTOM
	root.add_child(_footer)

	_over_panel = PanelContainer.new()
	_over_panel.name = "GameOver"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.12, 0.9)
	style.set_corner_radius_all(24)
	style.set_content_margin_all(40.0)
	_over_panel.add_theme_stylebox_override("panel", style)
	_over_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_over_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_over_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_over_panel.offset_top = END_PANEL_BOTTOM
	_over_panel.offset_bottom = END_PANEL_BOTTOM
	_over_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_over_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	_over_panel.add_child(column)
	var title := _label("Title", OVER_TITLE_SIZE)
	title.text = "GAME OVER"
	_over_title = title
	column.add_child(title)
	_over_score = _label("FinalScore", 48)
	column.add_child(_over_score)
	_over_chain = _label("LongestChain", 36)
	column.add_child(_over_chain)
	_over_best = _label("Best", 36)
	column.add_child(_over_best)
	_over_ribbon = _label("RescueRibbon", 36)
	_over_ribbon.text = "★ RESCUE RIBBON ★"
	_over_ribbon.modulate = Color(1.0, 0.85, 0.3)
	_over_ribbon.visible = false
	column.add_child(_over_ribbon)
	_over_story = _label("Ending", 28)
	_over_story.text = Levels.STORY_END
	_over_story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_over_story.custom_minimum_size.x = 520.0
	_over_story.visible = false
	column.add_child(_over_story)
	_over_prompt = _label("Prompt", 32)
	_over_prompt.text = ("Tap to fly again" if _touch_controls()
			else "Press R, Fire or Start\nto fly again")
	column.add_child(_over_prompt)
	for label: Label in [title, _over_score, _over_chain, _over_best, _over_ribbon, _over_story, _over_prompt]:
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
