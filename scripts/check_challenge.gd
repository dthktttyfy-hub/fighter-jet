class_name CheckChallenge
extends RefCounted
## Self-test checks for the five-boss challenge (#75): locked until the campaign is
## won, five bosses in order with three shared lives, a calm between them, a time that
## counts combat only, and a record kept only when faster. self_test.gd is the runner;
## see check_sides.gd.

const SAVE_PATH := "user://selftest_challenge.json"

var _t: Node
var _game: Game
var _hud: Node
var _pause: PauseScreen
var _practice: PracticeScreen


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_hud = runner._hud
	_pause = runner._main.get_node("Overlay/Pause")
	_practice = runner._main.get_node("Overlay/Practice")


func check_record() -> void:
	DirAccess.remove_absolute(SAVE_PATH)
	var times := ChallengeTimes.new(SAVE_PATH)
	_t._expect(times.ticks("nighthawk") == 0, "there is no time to begin with")
	_t._expect(times.record("nighthawk", 7200) and times.ticks("nighthawk") == 7200, "the first time is kept")
	_t._expect(not times.record("nighthawk", 7300) and not times.record("nighthawk", 7200)
			and times.ticks("nighthawk") == 7200, "a slower or equal time is not")
	_t._expect(times.record("nighthawk", 7100) and times.record("kestrel", 9000), "a faster one is, plane by plane")
	_t._expect(not times.record("nighthawk", 0) and not times.record("saucer", 10), "no empty time or unknown plane")
	var again := ChallengeTimes.new(SAVE_PATH)
	_t._expect(again.ticks("nighthawk") == 7100 and again.ticks("kestrel") == 9000, "the times are read back")
	_t._expect(ChallengeTimes.clock(7100) == "1:58.3" and ChallengeTimes.clock(59) == "0:01.0",
			"a time reads as minutes and seconds (%s)" % ChallengeTimes.clock(7100))
	for text: String in ["not json", '{"version":1,"best":{"nighthawk":-3,"saucer":5,"raptor":1.5}}']:
		_write(text)
		_t._expect(ChallengeTimes.new(SAVE_PATH).best.is_empty(), "a bad file is read as no times")
	var newer := '{"version":2,"best":{"nighthawk":5}}'
	_write(newer)
	var old := ChallengeTimes.new(SAVE_PATH)
	old.record("nighthawk", 100)
	_t._expect(FileAccess.get_file_as_string(SAVE_PATH) == newer, "a newer file is left alone")
	DirAccess.remove_absolute(SAVE_PATH)


func check_locked() -> void:
	await _t._reset_run()
	_game.encounters.mark(1)
	_game.career.best_level = 4
	_t._expect(not _game.challenge_unlocked() and not _game.start_challenge(), "four levels do not open it")
	await _open_list()
	await _tap(PracticeScreen.CHALLENGE_AREA)
	_t._expect(_game.state == Game.State.PRACTICE_MENU and not _game.start_challenge(),
			"a tap on the locked row does nothing")
	_t._expect(_practice.challenge_note() == "Win the campaign to unlock", "and it says how to open it")
	_game.exit_practice()
	_game.career.best_level = Levels.count()
	_t._expect(_game.challenge_unlocked() and not _game.start_challenge(),
			"a campaign win opens it, from the practice list only")
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	var area := PracticeScreen.CHALLENGE_AREA
	_t._expect(view.encloses(area) and area.size.y >= 88.0 and not area.intersects(PracticeScreen.BACK_AREA)
			and not area.intersects(PracticeScreen.row_area(Levels.count())), "its row has its own place")


## Touch: two victories in a row, with pause and the calm between fights.
func check_victories() -> void:
	await _t._reset_run()
	_game.career.best_level = Levels.count()
	_game.career.cr = 321
	var before := _record()
	await _open_list()
	await _tap(PracticeScreen.CHALLENGE_AREA)
	_t._expect(_game.challenge and _game.practice and _game.level == 1 and _game.lives == 3
			and _game.boss.is_active() and _game.loadout.module == "", "a tap starts at boss 1 with three lives")
	_t._expect(_hud._level.text == "BOSS 1 OF 5", "the screen counts the bosses (%s)" % _hud._level.text)
	await _t._ticks(20)
	_t._expect(_game.boss.phase == Boss.Phase.ENTER and _game.challenge_ticks == 0,
			"an arriving boss is not timed yet")
	_game._protection = 600.0
	await _t._until_phase(Boss.Phase.GUARD)
	var at := _game.challenge_ticks
	await _t._ticks(30)
	_t._expect(_game.challenge_ticks >= at + 29 and _game.challenge_ticks <= at + 31,
			"combat is timed tick by tick (%d, then %d)" % [at, _game.challenge_ticks])

	_t._expect(_pause.pause(), "the challenge can pause")
	at = _game.challenge_ticks
	await _t._ticks(60)
	_t._expect(_game.challenge_ticks == at, "a pause is not timed")
	_pause.close()
	await _t._settle()

	await _fell(1)
	_t._expect(_game.state == Game.State.PLAYING and _game.level == 1 and not _game.boss.is_active(),
			"a calm follows the first boss")
	_t._expect(_game.boss.active_pulses().is_empty()
			and _game.guns.shots.all(func(shot: Node3D) -> bool: return not shot.visible),
			"no shot of either side is left in the air")
	at = _game.challenge_ticks
	await _t._ticks(int(Game.CHALLENGE_BREAK * 60.0) - 20)
	_t._expect(_game.level == 1 and _game.challenge_ticks == at, "the calm is not timed")
	await _t._ticks(30)
	_t._expect(_game.level == 2 and _game.boss.is_active() and _game.boss.kind == Levels.boss(2)["kind"],
			"then the second boss arrives, about three seconds later")
	for number in range(2, Levels.count() + 1):
		_game._protection = 600.0
		await _fell(number)
		if number < Levels.count():
			await _next(number + 1)
	var first := _game.challenge_ticks
	_t._expect(_game.state == Game.State.PRACTICE_OVER and _practice.headline() == "ALL FIVE DOWN",
			"the fifth boss ends it")
	_t._expect(_game.challenge_new_best and _game.challenge_times.ticks("nighthawk") == first and first > 0,
			"the first full clear is the best (%d ticks)" % first)
	_t._expect(_practice.result_lines() == ["%s with %s" % [ChallengeTimes.clock(first),
			Catalog.title("nighthawk")], "NEW BEST"], "the panel gives the time (%s)" % [_practice.result_lines()])
	_t._expect(_record() == before, "the campaign is as it was (%s)" % [_record()])

	# The second one, from the panel, takes longer and is not kept.
	await _t._ticks(int(PracticeScreen.PRESS_LOCK * 60.0) + 4)
	await _tap(PracticeScreen.RETRY_AREA)
	_t._expect(_game.challenge and _game.level == 1 and _game.lives == 3 and _game.challenge_ticks == 0
			and _game.boss.is_active(), "RESTART begins again at boss 1")
	for number in range(1, Levels.count() + 1):
		_game._protection = 600.0
		await _t._until_phase(Boss.Phase.EXPOSED)
		await _t._ticks(60)
		await _fell(number)
		if number < Levels.count():
			await _next(number + 1)
	_t._expect(_game.state == Game.State.PRACTICE_OVER and _game.challenge_ticks > first,
			"two clears in a row (%d, then %d ticks)" % [first, _game.challenge_ticks])
	_t._expect(not _game.challenge_new_best and _game.challenge_times.ticks("nighthawk") == first,
			"a slower clear leaves the best as it was")
	_t._expect(_practice.result_lines()[1] == "Best: %s" % ChallengeTimes.clock(first), "and the panel shows it")
	_t._expect(_record() == before, "still with nothing earned or recorded")
	await _t._ticks(int(PracticeScreen.PRESS_LOCK * 60.0) + 4)
	await _tap(PracticeScreen.EXIT_AREA)
	_t._expect(_game.state == Game.State.PLAYING and not _game.practice and not _game.challenge
			and _game.level == 1, "EXIT goes back to a normal run")


## Keyboard: opened from the list, lost on the fourth boss, restarted from the pause.
func check_defeat() -> void:
	await _t._reset_run()
	_game.career.best_level = Levels.count()
	var before := _record()
	await _open_list()
	for i in Levels.count():
		await _press("move_down")
	await _press("fire")
	_t._expect(_game.challenge and _game.level == 1, "the keys reach the challenge and start it")
	for number in range(1, 4):
		_game._protection = 600.0
		await _t._until_phase(Boss.Phase.EXPOSED)
		if number == 2:
			await _hit()
			_t._expect(_game.lives == 2, "a hit on the second boss costs a life")
			_game._protection = 600.0
		await _fell(number)
		await _next(number + 1)
	_t._expect(_game.level == 4 and _game.lives == 2, "lives carry over to the fourth boss (%d)" % _game.lives)
	await _hit()
	await _hit()
	_t._expect(_game.state == Game.State.PRACTICE_OVER and _practice.headline() == "SHOT DOWN"
			and _practice.result_lines()[0] == "At boss 4 of 5", "the last life ends it on boss 4")
	_t._expect(_game.challenge_times.best.is_empty() and _record() == before,
			"no time is saved and the campaign is as it was")

	await _t._ticks(int(PracticeScreen.PRESS_LOCK * 60.0) + 4)
	await _press("restart")
	_t._expect(_game.challenge and _game.level == 1 and _game.lives == 3, "R restarts it")
	_game._protection = 600.0
	await _fell(1)
	await _next(2)
	_t._expect(_pause.pause(), "paused on the second boss")
	await _tap(PauseScreen.RETRY_AREA)
	_t._expect(not _t.get_tree().paused and _game.challenge and _game.level == 1 and _game.lives == 3
			and _game.challenge_ticks == 0, "the pause screen restarts it at boss 1")
	# A restart in the calm leaves no next boss waiting.
	_game._protection = 600.0
	await _fell(1)
	_t._expect(_game.retry_practice(), "restarted in the calm")
	await _t._ticks(int(Game.CHALLENGE_BREAK * 60.0) + 20)
	_t._expect(_game.level == 1, "the old calm does not skip a boss")
	_t._expect(_pause.pause(), "paused again")
	await _tap(PauseScreen.EXIT_AREA)
	_t._expect(not _t.get_tree().paused and not _game.practice and not _game.challenge, "and it can be left")
	_t._expect(_game.start_practice(1) == false, "from a run there is no retry")
	await _t._reset_run()


## Kills the boss of level `number` with one shot in its next open moment.
func _fell(number: int) -> void:
	_t._player.position = Vector3(-4.6, 5.0, 0.0)
	await _t._until_phase(Boss.Phase.EXPOSED)
	_game.boss.health = 1
	_game.guns.fire_shot(Vector2(_game.boss.position.x, _game.boss.position.y - 0.9), false)
	await _t._ticks(2)
	_t._expect(not _game.boss.is_active(), "boss %d falls" % number)


## Waits out the calm and checks that boss `number` is there.
func _next(number: int) -> void:
	await _t._ticks(int(Game.CHALLENGE_BREAK * 60.0) + 4)
	_t._expect(_game.level == number and _game.boss.is_active(), "boss %d arrives" % number)


## A scout flies into the jet.
func _hit() -> void:
	_game._protection = 0.0
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(2)


func _record() -> Array:
	return [_game.career.cr, _game.career.best_level, _game.career.owned.duplicate(), _game.career.selected,
			_game.encounters.met.duplicate(), _game.attempts.duplicate(), _game.best_score]


func _open_list() -> void:
	_t._expect(_game.open_practice_menu(), "the list opens")
	await _t._ticks(int(PracticeScreen.PRESS_LOCK * 60.0) + 4)
	await _t._settle()


func _tap(area: Rect2) -> void:
	_t._touch_event(8, area.get_center(), true)
	_t._touch_event(8, area.get_center(), false)
	await _t._ticks(4)
	await _t._settle()


func _press(action: String) -> void:
	Input.action_press(action)
	await _t._settle()
	Input.action_release(action)
	await _t._ticks(4)
	await _t._settle()


func _write(text: String) -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()
