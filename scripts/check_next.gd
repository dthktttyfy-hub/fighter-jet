class_name CheckNext
extends RefCounted
## Self-test checks for the five additions of #61 to #65: the next boss's card,
## pause, the second layout of wave 2, the landscapes and Boss practice.
## self_test.gd is the runner; see check_sides.gd.

const SAVE_PATH := "user://selftest/encounters.json"

var _t: Node
var _game: Game
var _player: Player
var _hud: Hud
var _pause: PauseScreen
var _practice: PracticeScreen
var _hangar: Hangar
var _land: Landscape


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_hud = runner._hud
	_pause = runner._main.get_node("Overlay/Pause")
	_practice = runner._main.get_node("Overlay/Practice")
	_hangar = runner._main.get_node("Hangar/Menu")
	_land = runner._main.get_node("Landscape")


func _expect(passed: bool, label: String) -> void:
	_t._expect(passed, label)


# Alternate waves (#63).

func check_layouts() -> void:
	_expect(Levels.variants(1) == 1, "the first teaching wave of level 1 never changes")
	for level in range(2, 6):
		var first := Levels.waves(level)
		var second := Levels.waves(level, 1)
		_expect(Levels.variants(level) == 2 and first.size() == second.size() and first[1] != second[1],
				"level %d has a second wave 2" % level)
		_expect(first[0] == second[0] and first[2] == second[2], "level %d changes wave 2 only" % level)
		_expect(_tally(first[1]) == _tally(second[1]),
				"level %d: both layouts send the same ships and end at the same time (%s, %s)" % [
						level, _tally(first[1]), _tally(second[1])])
		for formation: Dictionary in second[1]:
			_expect(Mission.side_room(formation) >= 0.0, "level %d B: every %s fits between the sides" % [
					level, formation["kind"]])
			if formation["kind"] == "row":
				var gap := int(formation["gap"])
				_expect(gap >= 1 and gap <= Mission.ROW_SLOTS - 2, "level %d B: no lane is free beside a row" % level)
		for variant in 2:
			var order := _order(level, variant)
			_expect(order == _order(level, variant) and not order.is_empty(),
					"level %d layout %s plays the same way twice" % [level, "AB"[variant]])

	await _t._reset_run()
	for attempt in 3:
		_game.skip_to_level(3)
		_expect(_game.wave_variant == attempt % 2 and _game.mission.waves == Levels.waves(3, attempt % 2),
				"attempt %d at level 3 flies layout %s" % [attempt + 1, "AB"[attempt % 2]])

	# The stock jet flies layout B without a shot or a roll, from either edge.
	for level in range(2, 6):
		for edge: float in [-4.6, 4.6]:
			await _t._reset_run()
			_game.attempts[level] = 1
			_game.skip_to_level(level)
			_game.set_spawning(true)
			_game.skip_to_wave(2)
			_player.position.x = edge
			var pilot := AutoPilot.new(_game, _player)
			var ticks := 0
			while _game.mission.wave == 2 and _game.mission.phase == Mission.Phase.WAVE and ticks < 2400:
				pilot.fly()
				await _t._ticks(1)
				ticks += 1
			_expect(_game.wave_variant == 1 and _game.lives == Game.START_LIVES and ticks < 2400
					and _game.guns.shots_fired == 0,
					"level %d layout B has a way through from the %s edge (lives %d)" % [
							level, "left" if edge < 0.0 else "right", _game.lives])


## Ships by kind, and when the last one is sent.
func _tally(wave: Array) -> Array:
	var counts := {}
	var last := 0.0
	for formation: Dictionary in wave:
		last = maxf(last, float(formation["delay"]))
		var ships := 1 if formation["kind"] == "diver" else Mission.layout(formation).size()
		counts[formation["kind"]] = counts.get(formation["kind"], 0) + ships
	return [counts.get("row", 0), counts.get("diver", 0), counts.get("v", 0), last]


func _order(level: int, variant: int) -> Array[String]:
	var mission := Mission.new()
	var order: Array[String] = []
	mission.scout_requested.connect(func(at: Vector2, _sway: float, _carrier: bool) -> void:
		order.append("scout %.2f %d" % [at.x, roundi(mission._wave_time * 60.0)]))
	mission.diver_requested.connect(func(x: float) -> void:
		order.append("diver %.2f %d" % [x, roundi(mission._wave_time * 60.0)]))
	mission.waves = Levels.waves(level, variant)
	mission.skip_to(2)
	for tick in 60 * 20:
		if mission.wave != 2 or mission.phase != Mission.Phase.WAVE:
			break
		mission.update(1.0 / 60.0, 0)
	for sent: Signal in [mission.scout_requested, mission.diver_requested]:
		for link in sent.get_connections():
			sent.disconnect(link["callable"])
	return order


# Pause (#62).

## Everything that must stand still while paused.
func _snapshot() -> Array:
	var state: Array = [_player.position, _player._roll_left, _game.mission._wave_time, _game.score,
			_game.career.cr, _game.lives, _game._protection, _game.guns._lance_time, _game.guns.shots_fired,
			_game.boss.phase, _game.boss.phase_time(), _game.boss.position, _land.scrolled()]
	for ship in _game.enemies.alive():
		state.append(ship.position)
	for shot in _game.guns.shots + _game.guns.lances:
		state.append([shot.visible, shot.position])
	for pulse in _game.boss.active_pulses():
		state.append(pulse.position)
	return state


func check_pause() -> void:
	_expect(_pause.mode == PauseScreen.Mode.OFF, "no pause to begin with")
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	for area: Rect2 in [PauseScreen.ICON_AREA, PauseScreen.RESUME_AREA, PauseScreen.RETRY_AREA,
			PauseScreen.EXIT_AREA]:
		_expect(view.encloses(area) and area.size.y >= 88.0 and not area.intersects(MuteButton.AREA),
				"the pause buttons are large, on screen and clear of the sound button (%s)" % area)

	# Mid-roll, with a Diver on its way, shots in the air and the lance running.
	await _t._reset_run()
	_game.lives = 1000
	_game.enemies.launch_diver(2.0)
	_game.enemies.launch_scout(Vector2(-3.0, 6.0))
	_game.guns.start_lance()
	Input.action_press("fire")
	Input.action_press("move_right")
	await _t._ticks(20)
	Input.action_press("roll")
	await _t._ticks(5)
	_expect(_player.is_rolling(), "the jet is mid-roll before the pause")
	await _interrupt("mid-roll, mid-charge and during the Lance")

	# A boss in the middle of its warning.
	await _t._start_boss(1000, 2)
	await _t._until_phase(Boss.Phase.WARNING)
	await _t._ticks(10)
	await _interrupt("during a boss warning")

	await _t._reset_run()
	_game.lives = 1
	await _t._lose_all_lives()
	_expect(not _pause.pause() and not _t.get_tree().paused, "nothing to pause after the run")
	await _t._reset_run()


## Pauses what is flying now, interrupts the countdown, and resumes.
func _interrupt(when: String) -> void:
	var cr := _game.career.cr
	_expect(_pause.pause() and _t.get_tree().paused, "%s: the flight pauses" % when)
	var held := ["fire", "move_right", "roll"].filter(func(action: String) -> bool:
		return Input.is_action_pressed(action))
	_expect(held.is_empty(), "%s: held controls are let go (%s)" % [when, held])
	var before := _snapshot()
	await _t._ticks(200)
	_expect(_snapshot() == before and _pause.mode == PauseScreen.Mode.PAUSED,
			"%s: nothing moves, and no countdown starts by itself" % when)
	_pause.start_countdown()
	await _t._ticks(100)
	_expect(_pause.mode == PauseScreen.Mode.COUNTDOWN and _pause.beat() == 1 and _snapshot() == before,
			"%s: the field stays still through the beats" % when)
	for blur in 3:
		_pause.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_expect(_pause.mode == PauseScreen.Mode.PAUSED, "%s: losing focus again goes back to the pause" % when)
	_pause.start_countdown()
	Input.action_press("fire")
	await _t._ticks(100)
	_expect(_t.get_tree().paused and _snapshot() == before,
			"%s: the countdown starts over and fire does nothing" % when)
	await _t._ticks(40)
	_expect(not _t.get_tree().paused and _pause.mode == PauseScreen.Mode.OFF
			and not Input.is_action_pressed("fire") and _game.career.cr == cr,
			"%s: after three beats the flight goes on, with nothing held or banked" % when)
	_t._release_all()


# The next boss's card (#61).

func check_card() -> void:
	for level in range(2, 6):
		var intel: Dictionary = Levels.level(level)["intel"]
		for line: String in [intel["threat"], intel["counter"]]:
			var width := ThemeDB.fallback_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 22).x
			_expect(width <= Hangar.NEXT_AREA.size.x - 134.0, "'%s' fits the card (%.0f)" % [line, width])

	await _t._open_hangar(1)
	_expect(_hangar.next_boss_level() == 2 and _hangar.rows()[0] == [Hangar.NEXT],
			"after level 1 the card is about level 2")
	var cr := _game.career.cr
	_hangar._press(Hangar.NEXT_AREA.get_center())
	_expect(_hangar.expanded, "a tap on the card opens the diagram")
	_hangar._press(_hangar.areas[Catalog.ENGINE].get_center())
	_expect(not _hangar.expanded and _game.career.cr == cr, "a tap elsewhere closes it and buys nothing")
	_hangar._press(Hangar.NEXT_AREA.get_center())
	_hangar._press(Hangar.TAKE_OFF_AREA.get_center())
	await _t._ticks(2)
	_expect(_game.level == 2 and not _hangar.visible, "one tap on CONTINUE still flies on")

	# Every transition (#61): the card names the boss of the next level, and its diagram
	# draws without an error (the runner fails on any error logged).
	for level in range(2, Levels.count()):
		await _t._open_hangar(level)
		var kind: String = Levels.boss(level + 1)["kind"]
		_expect(_hangar.next_boss_level() == level + 1 and _hangar.rows()[0] == [Hangar.NEXT],
				"after level %d the card is about the %s" % [level, Boss.NAMES[kind]])
		_hangar._press(Hangar.NEXT_AREA.get_center())
		_hangar.queue_redraw()
		await _t._ticks(2)
		_expect(_hangar.expanded and _hangar.rows() == [[Hangar.NEXT], [Hangar.TAKE_OFF]],
				"the %s diagram opens with only CONTINUE beside it" % Boss.NAMES[kind])
	_game.skip_to_level(Levels.count())
	_expect(_hangar.next_boss_level() == 0, "there is no card after the last level")

	await _t._reset_run()
	_expect(_game.visit_hangar(), "the hangar opens before a run")
	await _t._ticks(2)
	# The first row of a visit is the receipt, the planes tab and the controls (#67, #68).
	_expect(_hangar.next_boss_level() == 0 and _hangar.rows()[0] == [Hangar.RECEIPT, Hangar.TAB_PLANES, Hangar.OPTIONS]
			and not _hangar.rows().any(func(row: Array) -> bool: return row.has(Hangar.NEXT)),
			"a visit has no card")
	await _t._reset_run()


# Landscapes (#64).

func check_landscape() -> void:
	await _t._reset_run()
	var seen := {}
	for level in range(1, Levels.count() + 1):
		_game.skip_to_level(level)
		seen[_land.strip] = true
		_expect(_land.strip == level - 1 and not _land.landmark_shown(),
				"level %d starts over its own ground, the landmark still ahead" % level)
		_game.skip_to_wave(Landscape.LANDMARK_WAVE)
		_land.advance(0.0)
		_expect(_land.landmark_shown() and _land.strip == level - 1,
				"level %d shows its landmark before the boss, on the same ground" % level)
	_expect(seen.size() == Landscape.NAMES.size(), "five different strips")
	var from := _land.scrolled()
	_land.advance(Landscape.CELL_SIZE.y / Landscape.SCROLL_SPEED)
	_expect(is_equal_approx(_land.scrolled(), from), "the strip repeats after its own height")
	_expect(_land.find_children("*", "CollisionObject3D", true, false).is_empty(), "the ground cannot be hit")
	await _t._reset_run()


# Boss practice (#65).

func check_encounters() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir())
	DirAccess.remove_absolute(SAVE_PATH)
	var career := Career.new()
	var first := Encounters.new(SAVE_PATH)
	_expect(not first.any(career), "a new player has met no boss")
	first.mark(2)
	var again := Encounters.new(SAVE_PATH)
	_expect(again.has(2, career) and not again.has(1, career), "a met boss is still met after a reload")
	career.best_level = 3
	_expect(Encounters.new().has(3, career) and not Encounters.new().has(4, career),
			"an older save counts the bosses of its cleared levels")
	_write("not json")
	_expect(not Encounters.new(SAVE_PATH).any(Career.new()), "a broken file counts as empty")
	var newer := JSON.stringify({"version": Encounters.VERSION + 1, "met": [5]})
	_write(newer)
	Encounters.new(SAVE_PATH).mark(1)
	_expect(FileAccess.get_file_as_string(SAVE_PATH) == newer, "a newer file is not overwritten")
	DirAccess.remove_absolute(SAVE_PATH)


func _write(text: String) -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Everything a practice fight must leave alone.
func _record() -> Array:
	var career := _game.career
	return [career.cr, career.owned.duplicate(), career.selected, career.best_level]


func check_practice() -> void:
	# Lose to the Lancer in a real run: it can be practised afterwards.
	await _t._reset_run()
	_expect(not _game.can_practice() and not _game.open_practice_menu(), "nothing to practise yet")
	await _t._start_boss(1, 2)
	_game._protection = 0.0
	_game.enemies.launch_scout(_t._player_position())
	await _t._ticks(2)
	_expect(_game.state == Game.State.GAME_OVER and _game.encounters.has(2, _game.career)
			and not _game.encounters.has(3, _game.career), "a defeat still unlocks the Lancer")
	_game.career.cr = 123
	var record := _record()
	# The end panel takes presses after the same short wait as the hangar.
	await _t._ticks(60)
	# Gear of the run just lost must not come along into practice.
	_game.loadout.upgrade(Catalog.ENGINE)
	_expect(_game.loadout.step(Catalog.ENGINE) == 1, "the lost run had gear")
	_expect(_game.can_practice() and _game.open_practice_menu(), "practice opens from the end panel")
	_expect(not _game.start_practice(3), "a boss not met stays locked")
	_expect(_game.start_practice(2) and _game.practice and _game.lives == Game.START_LIVES
			and _game.boss.kind == "lancer"
			and Catalog.ids().all(func(id: String) -> bool: return _game.loadout.step(id) == 0),
			"practice is the Lancer, three lives and no gear")
	_expect(_hud.level_text() == "PRACTICE" and not _game.can_visit_hangar(), "the screen says it is practice")

	for hit in Game.START_LIVES:
		_game._protection = 0.0
		_game.enemies.launch_scout(_t._player_position())
		await _t._ticks(2)
	_expect(_game.state == Game.State.PRACTICE_OVER and _record() == record,
			"losing practice changes nothing (%s, %s)" % [_record(), record])
	var attempts := _game.attempts.duplicate()
	_expect(_game.start_practice(2) and _game.state == Game.State.PLAYING and _game.lives == Game.START_LIVES,
			"retry is immediate")
	_expect(_game.attempts == attempts and _game.wave_variant == 0,
			"practice does not change which wave 2 layout a real run flies next")
	_expect(_pause.pause(), "practice can pause")
	_game.exit_practice()
	_expect(not _t.get_tree().paused and not _game.practice and _game.level == 1
			and _game.state == Game.State.PLAYING, "exit goes back to a fresh run")

	# Beat the Crown in practice: still nothing is earned.
	await _t._reset_run()
	_game.encounters.mark(5)
	_game.career.cr = 123
	record = _record()
	_expect(_game.open_practice_menu() and _game.start_practice(5), "the Crown can be practised")
	_game._protection = 60.0
	await _t._ticks(1)
	await _t._until_phase(Boss.Phase.EXPOSED)
	_game.boss.health = 1
	_game.guns.fire_shot(Vector2(_game.boss.position.x, _game.boss.position.y - 0.9), false)
	await _t._ticks(2)
	_expect(_game.state == Game.State.PRACTICE_OVER and _record() == record and _game.score == 0,
			"beating the Crown in practice pays and records nothing (%s, %d CR)" % [_record(), _game.score])
	_game.exit_practice()

	# The list and the buttons.
	var view := Rect2(Vector2.ZERO, _t.get_viewport().get_visible_rect().size)
	var areas: Array[Rect2] = [PracticeScreen.BACK_AREA]
	for number in range(1, Levels.count() + 1):
		areas.append(PracticeScreen.row_area(number))
	for i in areas.size():
		_expect(view.encloses(areas[i]) and areas[i].size.y >= 88.0, "the list is on screen (%s)" % areas[i])
		for j in range(i + 1, areas.size()):
			_expect(not areas[i].intersects(areas[j]), "the list's buttons do not overlap")
	for button: Rect2 in [HangarButton.PRACTICE_OPENING_AREA, HangarButton.PRACTICE_END_AREA]:
		_expect(view.encloses(button) and not button.intersects(HangarButton.OPENING_AREA)
				and not button.intersects(HangarButton.END_AREA), "the practice button has its own place")
	_expect(_practice.visible, "the practice screen is in the scene")
	await _t._reset_run()
