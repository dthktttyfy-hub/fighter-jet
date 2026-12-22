class_name CheckStory
extends RefCounted
## Self-test checks for the story captions (#73): five beats and a reply, short
## enough for a narrow screen, shown one at a time and never early, with no timing
## or input waiting for them. self_test.gd is the runner; see check_sides.gd.

var _t: Node
var _game: Game
var _hud: Hud
var _hangar: Hangar
var _screen: OptionsScreen


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_hud = runner._hud
	_hangar = runner._main.get_node("Hangar/Menu")
	_screen = runner._main.get_node("Hangar/Options")


func check_words() -> void:
	var lines: Array[String] = []
	for level in range(1, Levels.count() + 1):
		lines.append(Levels.story(level))
	lines.append(Levels.STORY_END)
	var font := ThemeDB.fallback_font
	var line_height := font.get_height(20)
	for i in lines.size():
		var line := lines[i]
		_t._expect(line != "" and line.length() <= Levels.STORY_LIMIT and lines.find(line) == i,
				"caption %d is its own, %d characters" % [i + 1, line.length()])
		var height := font.get_multiline_string_size(line, HORIZONTAL_ALIGNMENT_CENTER,
				Hangar.STORY_AREA.size.x - 16.0, 20).y
		_t._expect(height <= line_height * 2.0 + 1.0, "caption %d fits two lines" % [i + 1])
	_t._expect(not Hangar.STORY_AREA.intersects(Hangar.NEXT_AREA) and not Hangar.STORY_AREA.intersects(MuteButton.AREA),
			"the caption is clear of the next boss's card and the sound button")


## One run from the first caption to the reply.
func check_beats() -> void:
	await _t._reset_run()
	_t._expect(_hud.story_text() == Levels.story(1), "a run opens with the first line (%s)" % _hud.story_text())
	await _t._ticks(int(Hud.STORY_TIME * 60.0) + 30)
	await _t._settle()
	_t._expect(_hud.story_text() == "", "and it goes by itself")
	for level in range(1, Levels.count()):
		await _t._open_hangar(level)
		_t._expect(_hangar.story_text() == Levels.story(level + 1),
				"after level %d comes beat %d (%s)" % [level, level + 1, _hangar.story_text()])
		_t._expect(_game._player.position.is_equal_approx(Game.TOLD_SPOT), "the jet makes room for it")
		_t._expect(_hud.story_text() == "" and _hud.ending_text() == "", "and no other line shows")
	_game.take_off()
	await _t._settle()
	_t._expect(_hud.story_text() == "" and not _hangar.visible, "a later level starts without a caption")
	await _t._start_boss(3, Levels.count())
	await _t._fell_boss()
	await _t._settle()
	_t._expect(_hud.ending_text() == Levels.STORY_END, "the station answers when the Crown falls")

	_game.visit_hangar()
	_game.restart()
	_t._expect(_hud.ending_text() == "", "a new run takes the reply away")
	await _t._ticks(2)
	_game.visit_hangar()
	await _t._settle()
	_t._expect(_game.is_hangar_open() and _hangar.story_text() == "", "a visit before a run tells nothing")


## The tallest end panel, with the ribbon and the reply, stays above the buttons.
func check_room() -> void:
	await _t._start_boss(3, Levels.count())
	_game.rescue.rescued = true
	await _t._fell_boss()
	await _t._settle()
	var panel := _hud.end_panel_rect()
	var bottom := panel.end.y
	_t._expect(_hud.ending_text() != "" and bottom > 0.0 and bottom <= HangarButton.END_AREA.position.y,
			"the victory panel ends above the hangar button (%d)" % bottom)
	_t._expect(panel.position.y >= MuteButton.AREA.end.y and panel.position.x >= 0.0 and panel.end.x <= 720.0,
			"with the ribbon and the ending it starts below the sound button and fits the screen (%s)" % panel)


## A defeat and a restart go back to the first line.
func check_defeat() -> void:
	await _t._open_hangar(2)
	_game.take_off()
	await _t._lose_all_lives()
	_t._expect(_hud.is_game_over_shown() and _hud.ending_text() == "" and _hud.story_text() == "",
			"a lost run tells nothing more")
	_game.restart()
	await _t._settle()
	_t._expect(_hud.story_text() == Levels.story(1), "the next run starts at the first line again")
	_t._expect(_hud.story_lines() == 1
			and _hud.story_rect().end.y <= HangarButton.OPENING_AREA.position.y,
			"the opening line is one line above the buttons, clear of the jet and ROLL (%d)"
			% _hud.story_lines())


## The same stop with and without captions, on the same ticks.
func check_timing() -> void:
	var told := await _ticks_to_hangar(true)
	var untold := await _ticks_to_hangar(false)
	_t._expect(told == untold and told > 0, "the hangar opens as soon either way (%d, %d ticks)" % [told, untold])
	_game.settings.reset()


func check_choice() -> void:
	await _t._reset_run()
	_t._expect(_game.open_options(), "the controls screen opens")
	await _t._settle()
	var at: Vector2 = _screen.areas[OptionsScreen.STORY].get_center()
	_t._touch_event(8, at, true)
	_t._touch_event(8, at, false)
	await _t._settle()
	_t._expect(not _game.settings.story, "a tap turns the captions off")
	_game.close_options()
	await _t._settle()
	_t._expect(_hud.story_text() == "", "the run starts without one")
	await _t._open_hangar(1)
	_t._expect(_hangar.story_text() == "" and _game._player.position.is_equal_approx(Game.BRIEFED_SPOT),
			"nor in the hangar")
	_game.settings.reset()
	_t._expect(_hangar.story_text() == Levels.story(2) and _game._player.position.is_equal_approx(Game.TOLD_SPOT),
			"Reset brings them back at once")


func _ticks_to_hangar(story: bool) -> int:
	await _t._reset_run()
	_game.settings.choose("story", story)
	await _t._fell_boss()
	for tick in 600:
		if _game.is_hangar_open():
			return tick
		await _t._ticks(1)
	return -1
