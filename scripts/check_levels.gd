class_name CheckLevels
extends RefCounted
## Self-test checks for #45, the five levels: the documented numbers, every level
## harder than the one before, the bonus, what carries over, and one whole run from
## GET READY to the victory panel. self_test.gd is the runner; it builds this group
## and reaches its helpers through `_t` (see check_sides.gd).
##
## That every level fits the sides, the pools and the dive gaps, and has a way
## through without a shot, is proved by check_sides.gd and check_diver.gd.

## docs/MISSION.md: pace, boss health, pulse speed, guard time, open time.
const DOCUMENTED := [
	[1.0, 60, 5.0, 1.0, 3.0],
	[1.08, 85, 5.4, 0.9, 2.8],
	[1.16, 110, 5.8, 0.8, 2.6],
	[1.24, 140, 6.2, 0.7, 2.4],
	[1.32, 180, 6.6, 0.6, 2.2],
]
## What the pilot of the shopping run buys, in this order, as soon as it can.
const BUYS := ["cannon", "rack", "shield", "rapid", "homing", "engine", "magnet", "rapid"]
const LONGEST_RUN := 60 * 600

var _t: Node
var _game: Game
var _player: Player


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player


func check_data() -> void:
	_t._expect(Levels.count() == 5 and Levels.is_last(5) and not Levels.is_last(4), "there are five levels")
	var names := {}
	var ships_before := 0
	for number in range(1, 6):
		var boss := Levels.boss(number)
		var numbers := [Levels.pace(number), boss["health"], boss["pulse_speed"], boss["guard_time"], boss["exposed_time"]]
		_t._expect(numbers == DOCUMENTED[number - 1], "level %d has the documented numbers (%s)" % [number, numbers])
		names[Levels.title(number)] = true
		var ships := _ships_in(number)
		_t._expect(ships > ships_before, "level %d sends more ships than the one before (%d, %d)" % [
				number, ships, ships_before])
		ships_before = ships
		if number > 1:
			var before := Levels.boss(number - 1)
			_t._expect(Levels.pace(number) > Levels.pace(number - 1) and boss["health"] > before["health"]
					and boss["pulse_speed"] > before["pulse_speed"] and boss["guard_time"] < before["guard_time"]
					and boss["exposed_time"] < before["exposed_time"],
					"level %d is harder than level %d in speed, health, pulses, guard and open time" % [number, number - 1])
	_t._expect(names.size() == 5, "every level has its own name")


## How many ships the waves of a level send.
func _ships_in(number: int) -> int:
	var ships := 0
	for wave: Array in Levels.waves(number):
		for formation: Dictionary in wave:
			ships += 1 if formation["kind"] == "diver" else Mission.layout(formation).size()
	return ships


## A fan's pulses are gone before the next fan leaves, at every level, watched on
## three fans of the real boss with the jet out of the way.
func check_fans() -> void:
	for level in range(1, 6):
		await _t._start_boss(1000, level)
		var boss := _game.boss
		_player.position = Vector3(-4.6, 5.0, 0.0)
		var fans := 0
		var left_over := 0
		var last := boss.phase
		var ticks := 0
		while fans < 4 and ticks < 3000:
			await _t._ticks(1)
			ticks += 1
			if boss.phase == Boss.Phase.WARNING and last != Boss.Phase.WARNING:
				fans += 1
				left_over += boss.active_pulses().size()
			last = boss.phase
		_t._expect(fans == 4 and left_over == 0,
				"level %d: no pulse is left when the next fan is announced (%d of %d fans, %d left)" % [level, fans, 4, left_over])
	await _t._reset_run()


## The boss of every level pays 250 x level x chain, at x1, x2 and x3; levels 1 to 4
## go on with the same score, lives and chain, and level 5 wins.
func check_bonus() -> void:
	for level in range(1, 6):
		for chain in [0, 10, 25]:
			await _t._reset_run()
			_game.skip_to_level(level)
			for i in chain:
				_game._kill_ship(_game.enemies.launch_scout(Vector2(3.0, 3.0)))
			_game.lives = 7
			var before := _game.score
			await _t._fell_boss()
			var step := 1 + int(chain >= 10) + int(chain >= 25)
			var paid := 250 * level * step + Catalog.CLEAN_BONUS
			_t._expect(_game.score - before == paid,
					"level %d with a chain of %d pays %d (got %d)" % [level, chain, paid, _game.score - before])
			if level == 5:
				_t._expect(_game.state == Game.State.VICTORY, "clearing level 5 wins the run")
			else:
				await _check_next_level(level, chain)
	# Twin shots stay behind.
	await _t._reset_run()
	_game.guns.start_twin()
	await _t._open_hangar(0)
	_t._expect(_game.take_off() and _game.guns.twin_time_left() == 0.0, "twin shots do not carry over to the next level")
	await _t._reset_run()


func _check_next_level(level: int, chain: int) -> void:
	_t._expect(_game.state == Game.State.HANGAR and not _game.is_over(), "clearing level %d does not end the run" % level)
	await _t._settle()
	_t._expect(_t._hud.banner_text().contains("LEVEL %d" % level),
			"the HUD says which level is clear (%s)" % _t._hud.banner_text().replace("\n", " "))
	await _t._ticks(int(Game.HANGAR_DELAY * 60.0) + 3)
	var score := _game.score
	_t._expect(_game.take_off() and _game.level == level + 1 and _game.state == Game.State.PLAYING,
			"the jet takes off to level %d" % (level + 1))
	_t._expect(_game.score == score and _game.lives == 7 and _game.chain.chain == chain and _game.chain.longest == chain,
			"score, lives and chain carry over to level %d (%d, %d)" % [level + 1, _game.lives, _game.chain.chain])
	await _t._ticks(1)
	_t._expect(_t._hud.level_text() == "LEVEL %d" % (level + 1) and _game.mission.wave == 0
			and _game.mission.phase == Mission.Phase.OPENING, "level %d starts before its first wave" % (level + 1))
	var scout := _game.enemies.launch_scout(Vector2(4.0, 7.0))
	await _t._ticks(30)
	var speed := (7.0 - scout.position.y) / 0.5
	var documented: float = Scout.SPEED * DOCUMENTED[level][0]
	_t._expect(absf(speed - documented) < 0.01,
			"ships of level %d really fly %.2f units a second (%.2f)" % [level + 1, documented, speed])


## One whole run the way a player flies it: five levels and the victory panel, once
## without buying anything (the game has to be winnable that way) and once shopping at
## every stop. run_total.py works the total out again from the RUN lines this prints.
func check_whole_run(shopping: bool) -> void:
	await _t._reset_run()
	_game.set_spawning(true)
	_game.restart()
	var nodes: int = _t.get_tree().get_node_count()
	var connections: int = _t._connection_count()
	var pilot := AutoPilot.new(_game, _player)
	var levels_flown := [1]
	var sent := {}
	var count_scout := func(_at: Vector2, _sway: float, _carrier: bool) -> void: sent[_game.level] = sent.get(_game.level, 0) + 1
	var count_diver := func(_x: float) -> void: sent[_game.level] = sent.get(_game.level, 0) + 1
	_game.mission.scout_requested.connect(count_scout)
	_game.mission.diver_requested.connect(count_diver)
	var count_special := func(_kind: String, _at: Vector2) -> void: sent[_game.level] = sent.get(_game.level, 0) + 1
	_game.mission.special_requested.connect(count_special)
	# Attacks that really strike (#55): Sniper bolts fired and Divers that lock on. Gear
	# kills ships sooner, so this shows how much of the threat is left with upgrades.
	var bolts := {}
	var locks := {}
	var count_bolt := func(_from: Vector2) -> void: bolts[_game.level] = bolts.get(_game.level, 0) + 1
	var count_lock := func() -> void: locks[_game.level] = locks.get(_game.level, 0) + 1
	for sniper: Sniper in _game.enemies._snipers:
		sniper.fired.connect(count_bolt)
	_game.enemies.diver_locked.connect(count_lock)
	var waves := {}
	var ticks := 0
	var bought: Array[String] = []
	var balances: Array[int] = []
	Input.action_press("fire")
	while not _game.is_over() and ticks < LONGEST_RUN:
		if _game.is_hangar_open():
			balances.append(_game.career.cr)
			if shopping:
				for plane: String in [Planes.RAPTOR, Planes.SPIRIT, Planes.BLACKBIRD]:
					if _game.buy_plane(plane):
						_game.choose_plane(plane)
						bought.append(plane)
				for id: String in BUYS:
					if _game.buy_gear(id):
						bought.append(id)
			_game.take_off()
			levels_flown.append(_game.level)
		elif _game.state == Game.State.PLAYING:
			pilot.fly(pilot.best_target())
			waves["%d.%d" % [_game.level, _game.mission.wave]] = true
		await _t._ticks(1)
		ticks += 1
	Input.action_release("fire")
	_game.mission.scout_requested.disconnect(count_scout)
	_game.mission.diver_requested.disconnect(count_diver)
	_game.mission.special_requested.disconnect(count_special)
	for sniper: Sniper in _game.enemies._snipers:
		sniper.fired.disconnect(count_bolt)
	_game.enemies.diver_locked.disconnect(count_lock)
	var struck := range(1, 6).map(func(level: int) -> String:
		return "%d bolts %d locks" % [bolts.get(level, 0), locks.get(level, 0)])
	print("LEVELS attacks that struck (%s) by level: %s" % ["shopping" if shopping else "no purchases", struck])
	for level in range(2, 6):
		_t._expect(bolts.get(level, 0) > 0,
				"Snipers still fire at level %d %s (%d bolts)" % [
				level, "with the gear bought" if shopping else "without gear", bolts.get(level, 0)])
	print("LEVELS a whole run (%s) took %.0f s: earned %d CR, balance at the stops %s, bought %s, lives %d" % [
			"shopping" if shopping else "no purchases", ticks / 60.0, _game.score, balances, bought, _game.lives])
	_t._expect(_game.state == Game.State.VICTORY and levels_flown == [1, 2, 3, 4, 5],
			"the pilot flies five levels in a row and wins (levels %s, lives %d)" % [levels_flown, _game.lives])
	for level in range(1, 6):
		_t._expect(range(1, 4).all(func(wave: int) -> bool: return waves.has("%d.%d" % [level, wave])),
				"all three waves of level %d were flown" % level)
		_t._expect(sent.get(level, 0) == _ships_in(level),
				"level %d really sends its own %d ships (%d)" % [level, _ships_in(level), sent.get(level, 0)])
	_t._expect(_game.ships_skipped == 0, "no ship was left out")
	_t._expect(bought.size() >= 4 if shopping else bought.is_empty(), "the pilot shopped as told (%s)" % [bought])
	_t._expect(_game.career.best_level == 5 and (shopping or _game.career.cr == _game.score),
			"the whole run is in the balance once (%d, earned %d)" % [_game.career.cr, _game.score])
	_t._expect(_t.get_tree().get_node_count() == nodes and _t._connection_count() == connections,
			"a whole run makes no node and no connection (%d, %d)" % [
					_t.get_tree().get_node_count() - nodes, _t._connection_count() - connections])
	await _t._settle()
	_t._expect(_t._hud.is_victory_shown(), "the victory panel is shown")
	await _t._reset_run()
