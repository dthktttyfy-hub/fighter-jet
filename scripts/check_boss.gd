class_name CheckBoss
extends RefCounted
## Self-test checks for the first boss: its fan, its cycle, hits and pulses, winning and
## losing, and whole fights back to back that leave nothing behind.
## self_test.gd is the runner; see check_sides.gd.

## The scene must stay lean for phones: it was 337 nodes after the Vesper mission and 392
## at 1398e72. The bosses, Snipers, Weavers and weapons of #54-56 are pooled and hidden
## when unused; they brought it to about 503 (507 at v2.19). #69-#73 add about 40 more,
## all built once: 21 boss hull parts that move or go dark on their own (#71), 8 pickup
## badges and the hit marker (#69), two rescue pods (#70) and a few screen and text nodes.
const NODE_BUDGET := 560

var _t: Node
var _player: Player
var _game: Game
var _hud: Hud


func _init(runner: Node) -> void:
	_t = runner
	_player = runner._player
	_game = runner._game
	_hud = runner._hud


func check_data() -> void:
	# The boss fan: every opening is inside the reachable width, with room to fly.
	for entry in Boss.PATTERN:
		var gap := int(entry["gap"])
		_t._expect(gap > 0 and gap < Boss.FAN_SLOTS - 1, "a fan opening is not at the edge")
		for y in [-2.0, -6.0]:
			var mid := _lane(entry, gap, y)
			var corridor: float = _lane(entry, gap + 1, y) - _lane(entry, gap - 1, y) \
					- 2.0 * (Boss.PULSE_RADIUS + _t._player_radius_for_tests())
			_t._expect(absf(mid) <= CheckFlight.HIGH.x, "the fan opening is reachable at y %.0f (x %.2f)" % [y, mid])
			_t._expect(corridor >= 1.0, "the fan opening is wide enough to fly through at y %.0f (%.2f)" % [y, corridor])
	_t._expect(Boss.WARNING_TIME >= 1.0, "the warning before a fan lasts a second or more")


## The picture and test hook that jumps ahead leaves no old boss behind.
func check_skip_clears_boss() -> void:
	await _t._start_boss(3)
	await _t._until_phase(Boss.Phase.FAN)
	_t._expect(not _game.boss.active_pulses().is_empty(), "the boss fires a fan before the jump")
	_game.skip_to_wave(2)
	_t._expect(not _game.boss.is_active() and _game.boss.active_pulses().is_empty() and not _game.boss.visible,
			"skipping to a wave puts the boss and its pulses away")
	await _t._reset_run()


func check_cycle() -> void:
	await _t._reset_run()
	_t._expect(not _game.boss.visible and _game.boss.phase == Boss.Phase.OFF, "the boss is away until it is called")
	var phases: Array[int] = []
	var times: Array[float] = []
	var on_phase := func(phase: Boss.Phase) -> void:
		phases.append(phase)
		times.append(_game.run_time)
	_game.boss.phase_changed.connect(on_phase)
	_game.lives = 1000
	_game.skip_to_wave(4)
	var warning_alert := false
	var open_alert := false
	var most_pulses := 0
	var ticks := 0
	while phases.size() < 9 and ticks < 1500:
		await _t._ticks(1)
		ticks += 1
		warning_alert = warning_alert or _hud.alert_text() == "WARNING!"
		open_alert = open_alert or _hud.alert_text() == "EYE OPEN: FIRE!"
		most_pulses = maxi(most_pulses, _game.boss.active_pulses().size())
	_game.boss.phase_changed.disconnect(on_phase)
	var expected: Array[int] = [Boss.Phase.ENTER, Boss.Phase.GUARD, Boss.Phase.WARNING,
			Boss.Phase.FAN, Boss.Phase.EXPOSED, Boss.Phase.GUARD, Boss.Phase.WARNING,
			Boss.Phase.FAN, Boss.Phase.EXPOSED]
	_t._expect(phases == expected, "the boss cycles enter, guard, warning, fan, exposed, guard...: %s" % [phases])
	if phases.size() >= 9:
		var lengths := [1.6, 1.0, 1.2, 1.0, 3.0]  # level 1, docs/MISSION.md
		for i in 5:
			_t._expect(absf(times[i + 1] - times[i] - lengths[i]) < 0.03,
					"phase %d lasts %.1f s (%.2f)" % [i, lengths[i], times[i + 1] - times[i]])
		_t._expect(absf(times[6] - times[5] - 1.0) < 0.03 and absf(times[8] - times[7] - Boss.FAN_TIME) < 0.03,
				"the second cycle repeats the first")
		print("BOSS phase times (s into the run, relative to its entry): %s" % [times.map(func(t: float) -> float: return snappedf(t - times[0], 0.01))])
	_t._expect(warning_alert and open_alert, "the HUD shows the warning and the open eye")
	_t._expect(most_pulses == Boss.FAN_SLOTS - 1 and most_pulses <= _game.boss.pulse_pool_size(),
			"a fan is %d pulses from a pool of %d (%d)" % [Boss.FAN_SLOTS - 1, _game.boss.pulse_pool_size(), most_pulses])
	await _t._reset_run()


func check_hits_and_pulses() -> void:
	# Shots bounce off the shield, and cost health once the eye is open.
	await _t._start_boss(1000)
	await _t._until_phase(Boss.Phase.GUARD)
	_t._expect(_game.boss.take_hit() == Boss.Hit.SHIELD, "a shot on the shield is turned away")
	await _t._until_phase(Boss.Phase.WARNING)
	_t._expect(_game.boss.take_hit() == Boss.Hit.SHIELD and _game.boss.health == 60,
			"the shield holds during the warning")
	_player.position.x = _game.boss.position.x
	Input.action_press("fire")
	await _t._ticks(30)
	_t._expect(_game.boss.health == 60 and _game.boss.phase == Boss.Phase.WARNING,
			"shots at the shield cost the boss nothing")
	await _t._until_phase(Boss.Phase.EXPOSED)
	var window := 0
	while _game.boss.phase == Boss.Phase.EXPOSED and window < 400:
		_player.position.x = _game.boss.position.x
		await _t._ticks(1)
		window += 1
	Input.action_release("fire")
	var lost := 60 - _game.boss.health
	_t._expect(lost >= 30 and _game.boss.health > 0,
			"one open eye costs real health, not all of it (lost %d of %d)" % [lost, 60])
	_t._expect(_game.state == Game.State.PLAYING and _game.score == 0, "a damaged boss gives no score yet")

	# The opening is passable, the pulses next to it are not, and immunity is respected.
	for case in ["gap", "lane", "protected", "body"]:
		await _t._start_boss(Game.START_LIVES)
		await _t._until_phase(Boss.Phase.GUARD)
		if case == "body":
			_player.position = Vector3(_game.boss.position.x, _game.boss.position.y - 1.2, 0.0)
			await _t._ticks(2)
			_t._expect(_game.lives == Game.START_LIVES - 1, "touching the boss costs a life")
			await _t._ticks(20)
			_t._expect(_game.lives == Game.START_LIVES - 1, "the jet is immune just after a hit")
			continue
		# From the warning on, sit in the opening (or the lane beside it) until the
		# fan has been and gone.
		var protect_armed: bool = case == "protected"
		var fan_seen := false
		var ticks := 0
		while ticks < 1200 and not (fan_seen and _game.boss.active_pulses().is_empty()):
			if _game.boss.phase == Boss.Phase.WARNING or _game.boss.phase == Boss.Phase.FAN \
					or _game.boss.phase == Boss.Phase.EXPOSED:
				var slot: int = _game.boss.gap_slot() + (0 if case == "gap" else 1)
				_player.position.x = _game.boss.lane_x(slot, _player.position.y)
			if _game.boss.phase == Boss.Phase.FAN:
				fan_seen = true
				if protect_armed:
					_game._protection = 3.0
					protect_armed = false
			await _t._ticks(1)
			ticks += 1
		_t._expect(fan_seen, "the fan came in the %s check" % case)
		match case:
			"gap":
				_t._expect(_game.lives == Game.START_LIVES, "flying through the opening of the fan takes no hit")
			"lane":
				_t._expect(_game.lives < Game.START_LIVES, "sitting in a pulse lane does take a hit")
			"protected":
				_t._expect(_game.lives == Game.START_LIVES, "pulses pass through a jet that is immune")
	await _t._reset_run()


func check_outcomes() -> void:
	var wins: Array[int] = []
	var losses: Array[int] = []
	var on_win := func(final: int) -> void: wins.append(final)
	var on_loss := func(final: int) -> void: losses.append(final)
	_game.victory.connect(on_win)
	_game.run_ended.connect(on_loss)

	# Victory: once, with the final score, the fire stops, and replay starts wave 1.
	var last := Levels.count()
	var bonus := 1250 + Catalog.CLEAN_BONUS  # five times the 250 of level 1, and no life lost
	await _t._start_boss(3, last)
	await _t._until_phase(Boss.Phase.EXPOSED)
	_game.boss.health = 1
	_player.position.x = _game.boss.position.x
	Input.action_press("fire")
	var wait := 0
	while _game.state == Game.State.PLAYING and wait < 300:
		await _t._ticks(1)
		wait += 1
	_t._expect(_game.state == Game.State.VICTORY and wins == [bonus],
			"defeating the boss wins exactly once (%s)" % [wins])
	_t._expect(not _game.restart_unlocked(), "the victory screen cannot be skipped by a held fire button")
	_t._expect(_game.boss.phase == Boss.Phase.DEFEATED and _game.boss.active_pulses().is_empty(),
			"a defeated boss leaves no pulses")
	_t._expect(_hud.is_victory_shown() and _hud.game_over_text().contains("EARNED %d CR" % bonus),
			"the victory panel shows the final score (%s)" % _hud.game_over_text())
	var fired := _game.guns.shots_fired
	await _t._ticks(30)
	_t._expect(_game.guns.shots_fired == fired and wins.size() == 1 and losses.is_empty(),
			"combat stops after victory and nothing repeats")
	Input.action_release("fire")
	await _t._ticks(int(Game.RESTART_LOCKOUT * 60.0) + 5)
	_t._expect(_game.restart_unlocked() and _hud.game_over_text().contains("fly again"), "replay is offered after a moment")
	await _t._tap_action("restart")
	await _t._ticks(2)
	await _t._expect_fresh_run("replay after victory")
	_t._expect(_game.state == Game.State.PLAYING and not _hud.is_victory_shown(), "replay starts a run")

	# Loss: touching the boss on the last life ends the run, once.
	await _t._start_boss(1)
	await _t._until_phase(Boss.Phase.GUARD)
	_player.position = Vector3(_game.boss.position.x, _game.boss.position.y - 1.2, 0.0)
	await _t._ticks(5)
	_t._expect(_game.state == Game.State.GAME_OVER and losses.size() == 1 and wins.size() == 1,
			"losing the last life against the boss ends the run once")
	var pulses_then := _game.boss.active_pulses().size()
	await _t._ticks(60)
	_t._expect(_game.boss.active_pulses().size() == pulses_then and _game.lives == 0, "the boss freezes when the run is over")
	await _t._ticks(int(Game.RESTART_LOCKOUT * 60.0))
	Input.action_press("fire")
	await _t._ticks(3)
	Input.action_release("fire")
	await _t._ticks(2)
	await _t._settle()  # the HUD redraws on render frames, of which a browser runs fewer than ticks
	await _t._expect_fresh_run("replay after defeat")

	# Both at once: the shot that wins and the contact that kills land in one tick.
	await _t._start_boss(1, last)
	await _t._until_phase(Boss.Phase.EXPOSED)
	_game.boss.health = 1
	_player.position = Vector3(_game.boss.position.x, _game.boss.position.y - 1.2, 0.0)
	_game.guns.fire_shot(Vector2(_game.boss.position.x, _game.boss.position.y - 0.9), false)
	await _t._ticks(2)
	_t._expect(_game.state == Game.State.VICTORY and _game.lives == 1 and wins.size() == 2 and losses.size() == 1,
			"a winning shot beats a deadly touch in the same tick")
	_game.victory.disconnect(on_win)
	_game.run_ended.disconnect(on_loss)
	await _t._reset_run()


## Three whole boss fights back to back leave no nodes, signals or pulses behind.
func check_repeated_runs() -> void:
	await _t._reset_run()
	var nodes := _game.get_child_count()
	var boss_nodes := _game.boss.get_child_count()
	var connections: int = _t._connection_count()
	var most_pulses := 0
	var most_shots := 0
	for run in 3:
		await _t._start_boss(1000, Levels.count())
		Input.action_press("fire")
		var ticks := 0
		while _game.state == Game.State.PLAYING and ticks < 3600:
			_player.position.x = clampf(_game.boss.position.x, CheckFlight.LOW.x, CheckFlight.HIGH.x)
			await _t._ticks(1)
			ticks += 1
			most_pulses = maxi(most_pulses, _game.boss.active_pulses().size())
			most_shots = maxi(most_shots, _game.guns.active_shots().size())
		Input.action_release("fire")
		_t._expect(_game.state == Game.State.VICTORY, "boss fight %d can be won (%d ticks)" % [run + 1, ticks])
	_t._expect(most_pulses <= _game.boss.pulse_pool_size() and most_shots <= _game.guns.shots.size(),
			"pulses and shots stay inside their pools (%d, %d)" % [most_pulses, most_shots])
	_t._expect(_game.get_child_count() == nodes and _game.boss.get_child_count() == boss_nodes,
			"repeated boss fights create no nodes")
	_t._expect(_t._connection_count() == connections, "repeated boss fights add no signal connections")
	var total := _t.get_tree().get_node_count()
	print("NODES %d" % total)
	_t._expect(total < NODE_BUDGET, "the whole scene stays under %d nodes (%d)" % [NODE_BUDGET, total])
	await _t._reset_run()


func _lane(entry: Dictionary, slot: int, y: float) -> float:
	var angle := (slot - (Boss.FAN_SLOTS - 1) / 2.0) * Boss.ANGLE_STEP
	return float(entry["x"]) + (Boss.HOME_Y - y) * tan(angle)
