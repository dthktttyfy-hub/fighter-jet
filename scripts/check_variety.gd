class_name CheckVariety
extends RefCounted
## Self-test checks for #54, #55 and #56: Snipers and Weavers, the five boss
## fights and the temporary weapons. self_test.gd is the runner; it builds this
## group and reaches its helpers through `_t` (see check_sides.gd).

## Attacks (Divers, Snipers and Weavers) per level before #55, at commit 1398e72.
const BASELINE_ATTACKS := [4, 6, 7, 9, 10]
## Ships per level at 1398e72: replacing Scouts must not change them.
const BASELINE_SHIPS := [58, 66, 72, 80, 91]
## The threat budget: no more attacks than this arrive within any THREAT_WINDOW seconds.
const THREAT_BUDGET := 8
const THREAT_WINDOW := 2.0
const KINDS := ["eye", "lancer", "fan", "sentinel", "crown"]

var _t: Node
var _game: Game
var _player: Player
var _hud: Hud


func _init(runner: Node) -> void:
	_t = runner
	_game = runner._game
	_player = runner._player
	_hud = runner._hud


func _expect(passed: bool, label: String) -> void:
	_t._expect(passed, label)


## What a level's formations send, in order: [wave, delay, {kind: count}].
func _spawns(level: int) -> Array:
	var spawns: Array = []
	var waves := Levels.waves(level)
	for wave in waves.size():
		for formation: Dictionary in waves[wave]:
			var counts := {}
			if formation["kind"] == "diver":
				counts["diver"] = 1
			for ship in Mission.layout(formation):
				counts[ship["kind"]] = counts.get(ship["kind"], 0) + 1
			spawns.append([wave + 1, float(formation["delay"]), counts])
	return spawns


func _attacks(counts: Dictionary) -> int:
	return counts.get("diver", 0) + counts.get("sniper", 0) + counts.get("weaver", 0)


## The order Mission really asks for a level's ships, run on its own.
func _mission_order(level: int) -> Array[String]:
	var mission := Mission.new()
	var order: Array[String] = []
	mission.scout_requested.connect(func(at: Vector2, _sway: float, carrier: bool) -> void:
		order.append("%d scout %.2f %s" % [mission.wave, at.x, carrier]))
	mission.diver_requested.connect(func(x: float) -> void:
		order.append("%d diver %.2f" % [mission.wave, x]))
	mission.special_requested.connect(func(kind: String, at: Vector2) -> void:
		order.append("%d %s %.2f" % [mission.wave, kind, at.x]))
	mission.waves = Levels.waves(level)
	mission.reset()
	var ticks := 0
	while mission.phase != Mission.Phase.BOSS and ticks < 60 * 200:
		mission.update(1.0 / 60.0, 0)
		ticks += 1
	# The lambdas hold the mission; letting go of them lets it be freed.
	for sent: Signal in [mission.scout_requested, mission.diver_requested, mission.special_requested]:
		for link in sent.get_connections():
			sent.disconnect(link["callable"])
	return order


func check_data() -> void:
	var attacks_before := 0
	var drops_by_level: Array = []
	for level in range(1, 6):
		var ships := 0
		var attacks := 0
		var found := {"sniper": 0, "weaver": 0, "diver": 0}
		var drops: Array[String] = []
		var spawns := _spawns(level)
		var peak := 0
		for spawn: Array in spawns:
			var counts: Dictionary = spawn[2]
			for kind: String in counts:
				ships += counts[kind]
				if found.has(kind):
					found[kind] += counts[kind]
				if kind in [Crystals.LANCE, Crystals.EMP]:
					drops.append(kind)
			attacks += _attacks(counts)
			var window := 0
			for other: Array in spawns:
				if other[0] == spawn[0] and other[1] >= spawn[1] and other[1] < spawn[1] + THREAT_WINDOW:
					window += _attacks(other[2])
			peak = maxi(peak, window)
		drops_by_level.append(drops)
		print("VARIETY level %d: %d ships, attacks %d (was %d) %s, at most %d within %.0f s, drops %s" % [
				level, ships, attacks, BASELINE_ATTACKS[level - 1], found, peak, THREAT_WINDOW, drops])
		_expect(ships == BASELINE_SHIPS[level - 1], "level %d keeps its %d ships and bounties (%d)" % [
				level, BASELINE_SHIPS[level - 1], ships])
		_expect((found["sniper"] > 0) == (level >= 2), "Snipers start at level 2 (level %d)" % level)
		_expect((found["weaver"] > 0) == (level >= 3), "Weavers start at level 3 (level %d)" % level)
		_expect(attacks > attacks_before and (attacks > BASELINE_ATTACKS[level - 1] or level == 1),
				"level %d presses harder than the one before and than before #55" % level)
		attacks_before = attacks
		_expect(peak <= THREAT_BUDGET, "level %d stays inside the threat budget (%d)" % [level, peak])
		var order := _mission_order(level)
		_expect(order.size() == ships and order == _mission_order(level),
				"level %d sends the same ships in the same order every time" % level)
		_expect(Levels.boss(level)["kind"] == KINDS[level - 1], "level %d has its own boss" % level)
	_expect(drops_by_level[0].is_empty() and drops_by_level[1] == ["lance", "lance"],
			"level 1 has no weapons and level 2 only the lance")
	for level in [3, 4, 5]:
		_expect(drops_by_level[level - 1] == ["lance", "emp", "lance", "emp"],
				"level %d alternates the lance and the EMP" % level)


func check_sniper() -> void:
	await _t._reset_run()
	_player.position = Vector3(2.0, -6.0, 0.0)
	var sniper := _game.enemies.launch_sniper(Vector2(2.0, Playfield.TOP_Y))
	var lane: MeshInstance3D = sniper.get_node("LockLane")
	_expect(not lane.visible and sniper.time_to_fire() > Sniper.MARK_TIME, "a Sniper flies in unmarked")
	var ticks := 0
	while sniper.phase == Sniper.Phase.ENTER and ticks < 600:
		await _t._ticks(1)
		ticks += 1
	_expect(lane.visible and is_equal_approx(sniper.position.y, Sniper.HOVER_Y), "it stops and marks its lane")
	var marked := sniper.position.x
	_player.position.x = -3.0
	ticks = 0
	while _game.enemies.bolts().is_empty() and ticks < 600:
		_expect(sniper.position.x == marked, "the marked lane does not follow the jet")
		await _t._ticks(1)
		ticks += 1
	_expect(absf(ticks / 60.0 - Sniper.MARK_TIME) < 0.05, "the warning lasts %.2f s" % (ticks / 60.0))
	_expect(not lane.visible and _game.enemies.bolts()[0][0].x == marked, "one bolt leaves down that lane")
	var lives := _game.lives
	await _t._ticks(90)
	_expect(_game.lives == lives, "stepping out of the lane is enough")
	await _t._ticks(120)
	_expect(not sniper.is_alive() and _game.enemies.bolts().is_empty(), "ship and bolt are gone")

	_player.position = Vector3(0.0, -6.0, 0.0)
	_game.enemies.launch_sniper(Vector2(0.0, Playfield.TOP_Y))
	ticks = 0
	while _game.lives == lives and ticks < 300:
		await _t._ticks(1)
		ticks += 1
	_expect(_game.lives == lives - 1, "staying in the lane costs a life")

	_game.enemies.launch_sniper(Vector2(3.0, Playfield.TOP_Y))
	await _t._ticks(150)
	_expect(not _game.enemies.bolts().is_empty(), "a bolt is in the air")
	_game.clear_field()
	_expect(_game.enemies.alive().is_empty() and _game.enemies.bolts().is_empty(),
			"clearing the field takes ships and bolts")


func check_weaver() -> void:
	await _t._reset_run()
	_player.position = Vector3(-4.6, -8.7, 0.0)
	var weaver := _game.enemies.launch_weaver(Vector2(2.6, Playfield.TOP_Y))
	var lane: MeshInstance3D = weaver.get_node("LockLane")
	_expect(lane.visible and is_equal_approx(weaver.end_x, -2.6), "a Weaver shows its whole arc from the start")
	var widest := 0.0
	var off_path := 0.0
	var ticks := 0
	while weaver.is_alive() and ticks < 600:
		await _t._ticks(1)
		if weaver.is_alive():
			widest = maxf(widest, absf(weaver.position.x))
			off_path = maxf(off_path, absf(weaver.position.x
					- Weaver.path_x(2.6, -2.6, weaver.position.y)))
		ticks += 1
	_expect(off_path < 0.001 and widest <= Playfield.side_limit(Weaver.DRAWN_HALF_WIDTH),
			"it stays on the drawn arc, inside the sides")
	_expect(not weaver.is_alive() and not lane.visible, "ship and arc leave together")


## One fight up to `cycles` openings: what happened on every tick.
func _fight(level: int, start: Vector2, half_health: bool, cycles: int, fly: bool) -> Dictionary:
	await _t._start_boss(3, level)
	_player.position = Vector3(start.x, start.y, 0.0)
	var boss := _game.boss
	if half_health:
		boss.health = boss.max_health / 2
	var pilot := AutoPilot.new(_game, _player)
	var trace: Array[String] = []
	var openings := 0
	var last := boss.phase
	var both := false
	var ticks := 0
	while openings < cycles and ticks < 60 * 60 and _game.state == Game.State.PLAYING:
		if fly:
			pilot.fly()
		await _t._ticks(1)
		ticks += 1
		both = both or boss.second_phase
		if boss.phase != last:
			last = boss.phase
			trace.append("%d %s %.2f %s" % [ticks, Boss.Phase.keys()[last], boss.position.x,
					boss.active_pulses().size()])
			if last == Boss.Phase.EXPOSED:
				openings += 1
	return {"trace": trace, "openings": openings, "lives": _game.lives, "second": both}


func check_boss_exits() -> void:
	for level in range(1, 6):
		for x: float in [-4.6, 0.0, 4.6]:
			for y: float in [-7.5, -4.0]:
				var fight := await _fight(level, Vector2(x, y), false, 4, true)
				_expect(fight["openings"] == 4 and fight["lives"] == 3,
						"a stock jet at (%.1f, %.1f) gets through 4 cycles of boss %d (lives %d)" % [
						x, y, level, fight["lives"]])
	for x: float in [-4.6, 0.0, 4.6]:
		var fight := await _fight(5, Vector2(x, -6.0), true, 4, true)
		_expect(fight["second"] and fight["openings"] == 4 and fight["lives"] == 3,
				"and through the Crown's second phase from x %.1f (lives %d)" % [x, fight["lives"]])


## Without moving, the fixed starts must be hit: the attacks are real.
func check_boss_threat() -> void:
	for level in range(1, 6):
		var fight := await _fight(level, Vector2(-2.0, -6.0), false, 3, false)
		var again := await _fight(level, Vector2(-2.0, -6.0), false, 3, false)
		_expect(fight["trace"] == again["trace"], "boss %d does the same every time" % level)
		if level != 1:
			_expect(fight["lives"] < 3, "boss %d hits a jet that never moves (lives %d)" % [level, fight["lives"]])


func check_boss_windows() -> void:
	var titles := {}
	for level in range(1, 6):
		await _t._start_boss(3, level)
		var boss := _game.boss
		titles[boss.title()] = true
		_player.position = Vector3(-4.6, -8.7, 0.0)
		# The attacks are checked elsewhere; here the clean bonus must survive them.
		_game._protection = 60.0
		await _t._settle()
		_expect(_hud.banner_text() == "BOSS\n" + boss.title() and _hud.stage_text() == "BOSS",
				"boss %d is named when it arrives (%s)" % [level, _hud.banner_text()])
		for hull: String in KINDS.slice(1):
			_expect((boss.get_node("Ship/Hull_%s" % hull) as Node3D).visible == (hull == boss.kind),
					"boss %d wears only its own hull" % level)
		for phase: Boss.Phase in [Boss.Phase.GUARD, Boss.Phase.WARNING, Boss.Phase.FAN]:
			await _t._until_phase(phase)
			_expect(boss.take_hit(1, boss.position.x) == Boss.Hit.SHIELD,
					"boss %d is shielded in %s" % [level, Boss.Phase.keys()[phase]])
			if phase == Boss.Phase.WARNING:
				await _t._settle()
				_expect(_hud.alert_text() == boss.warning_text() and _hud.alert_text().begins_with("WARNING"),
						"boss %d warns (%s)" % [level, _hud.alert_text()])
				var rails := boss.get_children().filter(func(node: Node) -> bool:
					return node.name.begins_with("Rail") and node.visible).size()
				_expect(rails > 0 or (boss.get_node("Lane") as Node3D).visible or boss.kind in ["eye", "fan"],
						"boss %d marks the danger" % level)
		await _t._until_phase(Boss.Phase.EXPOSED)
		await _t._settle()
		_expect(_hud.alert_text() == boss.open_text(), "boss %d calls its opening" % level)
		var health := boss.health
		_expect(boss.take_hit(1, boss.position.x) == Boss.Hit.DAMAGE and boss.health == health - 1,
				"boss %d takes damage in the opening" % level)
		if boss.kind == "sentinel":
			# The first volley came down the left, so the left plate stays armoured.
			_expect(boss.take_hit(1, boss.position.x - 1.2) == Boss.Hit.SHIELD, "the armoured flank bounces")
			_expect(boss.take_hit(1, boss.position.x + 1.2) == Boss.Hit.DAMAGE, "the other flank does not")
			await _t._until_phase(Boss.Phase.GUARD)
			await _t._until_phase(Boss.Phase.EXPOSED)
			_expect(boss.take_hit(1, boss.position.x + 1.2) == Boss.Hit.SHIELD
					and boss.take_hit(1, boss.position.x - 1.2) == Boss.Hit.DAMAGE, "then the sides change over")

		var cleared := []
		var count := func(number: int) -> void: cleared.append(number)
		var signal_name := "victory" if level == 5 else "level_cleared"
		_game.connect(signal_name, count)
		boss.health = 1
		var score := _game.score
		var bonus := _game.chain.scaled(Game.BOSS_SCORE * level) + Catalog.CLEAN_BONUS
		_game._hit_boss(1, Vector2(boss.position.x, boss.position.y))
		var paid := _game.score - score
		_game._hit_boss(1, Vector2(boss.position.x, boss.position.y))
		await _t._ticks(5)
		_game.disconnect(signal_name, count)
		_expect(cleared.size() == 1 and paid == bonus and _game.score == score + bonus,
				"boss %d pays once (%d, expected %d)" % [level, paid, bonus])

		await _t._reset_run()
		var shown := boss.get_children().filter(func(node: Node) -> bool:
			return (node.name.begins_with("Rail") or node.name.begins_with("Pulse")) and node.visible)
		_expect(shown.is_empty() and boss.phase == Boss.Phase.OFF and not boss.second_phase,
				"a restart leaves nothing of boss %d" % level)
	_expect(titles.size() == 5, "five bosses, five names")


func check_lance() -> void:
	await _t._reset_run()
	_player.position = Vector3(0.0, -6.0, 0.0)
	var armed := _game.enemies.launch_scout(Vector2(0.0, 0.0), 0.0, false, Crystals.LANCE)
	_game._kill_ship(armed)
	_expect(_game.crystals.active_weapons().size() == 1 and _game.crystals.active().is_empty(),
			"a marked scout drops its weapon, not a crystal")
	var ticks := 0
	while not _game.guns.lance_active() and ticks < 300:
		await _t._ticks(1)
		ticks += 1
	_expect(_game.guns.lance_active() and _game.guns.lance_time_left() > Guns.LANCE_TIME - 0.1,
			"catching it starts the lance")
	await _t._settle()
	_expect(_hud.banner_text() == "LANCE" and _hud.lance_text().begins_with("LANCE "),
			"the HUD names it and shows the time (%s)" % _hud.lance_text())
	await _t._ticks(60)
	_game.guns.start_lance()
	_expect(_game.guns.lance_time_left() == Guns.LANCE_TIME, "a second one starts the time over, no stacking")

	var kills := _game.kills
	var cr := _game.career.cr
	var score := _game.score
	for y: float in [-1.0, 1.0, 3.0]:
		_game.enemies.launch_scout(Vector2(0.0, y))
	_game.guns.clear()
	var lance := _game.guns.lances[0]
	lance.position = Vector3(0.0, -3.0, 0.0)
	lance.from = lance.at()
	lance.visible = true
	await _t._ticks(30)
	_expect(_game.kills == kills + 3, "one lance bolt goes through all three (%d)" % (_game.kills - kills))
	_expect(_game.score - score == 30 and _game.career.cr == cr,
			"each pays once, and nothing is banked twice (%d)" % (_game.score - score))

	var ship := _game.enemies.launch_scout(Vector2(3.0, 0.0))
	kills = _game.kills
	lance.position = Vector3(3.0, ship.position.y, 0.0)
	lance.from = lance.at()
	lance.visible = true
	var missile := _game.missiles.pool[0]
	missile.position = lance.position
	_game.missiles._from[0] = lance.at()
	missile.visible = true
	_game._resolve_lance_hits()
	_game._resolve_missile_hits()
	_game._resolve_lance_hits()
	_expect(_game.kills == kills + 1, "a ship dies once however much hits it")

	await _t._ticks(int(Guns.LANCE_TIME * 60.0) + 5)
	_expect(not _game.guns.lance_active() and _hud.lance_text() == "", "the lance runs out")

	_game.guns.start_lance()
	_game.restart()
	_expect(not _game.guns.lance_active(), "a restart takes the lance away")

	await _t._start_boss(3, 2)
	var boss := _game.boss
	_player.position = Vector3(-4.6, -8.7, 0.0)
	for phase: Boss.Phase in [Boss.Phase.GUARD, Boss.Phase.EXPOSED]:
		await _t._until_phase(phase)
		var health := boss.health
		_game.guns.clear()
		lance.position = Vector3(boss.position.x, boss.position.y - 0.5, 0.0)
		lance.from = lance.at()
		lance.visible = true
		_game._resolve_lance_hits()
		_game._resolve_lance_hits()
		var lost := health - boss.health
		_expect(not lance.visible and lost == (0 if phase == Boss.Phase.GUARD else 1),
				"the boss stops the lance, and takes one hit only when open (%d)" % lost)
	_game.guns.start_lance()
	boss.health = 1
	_game._hit_boss(1, Vector2(boss.position.x, boss.position.y))
	_expect(_game.state == Game.State.HANGAR and not _game.guns.lance_active(), "the shop stop ends the lance")


func check_emp() -> void:
	await _t._start_boss(3, 3)
	_player.position = Vector3(-4.6, -8.7, 0.0)
	await _t._until_phase(Boss.Phase.FAN)
	await _t._ticks(20)
	_game.enemies.launch_sniper(Vector2(3.0, Playfield.TOP_Y))
	_game.enemies._fire_bolt(Vector2(3.0, 5.0), _game.enemies.ships.filter(
			func(ship: Enemy) -> bool: return ship is Sniper)[0])
	_expect(not _game.boss.active_pulses().is_empty() and not _game.enemies.bolts().is_empty(),
			"there are hostile shots in the air")
	var lives := _game.lives
	_game.crystals.drop_weapon(Vector2(_player.position.x, _player.position.y), Crystals.EMP)
	await _t._ticks(2)
	_expect(_game.boss.active_pulses().is_empty() and _game.enemies.bolts().is_empty()
			and _game.lives == lives, "the EMP clears every shot in the air")
	await _t._settle()
	_expect(_hud.banner_text() == "EMP", "and says so")
	await _t._until_phase(Boss.Phase.WARNING)
	await _t._until_phase(Boss.Phase.FAN)
	await _t._ticks(2)
	_expect(not _game.boss.active_pulses().is_empty(), "only once: the next attack still comes")

	await _t._reset_run()
	_player.position = Vector3(0.0, -6.0, 0.0)
	_game.loadout.upgrade(Catalog.MAGNET)
	_game.crystals.drop_weapon(Vector2(1.6, -5.0), Crystals.LANCE)
	await _t._ticks(40)
	_expect(_game.guns.lance_active(), "the magnet pulls weapons in")
	_game.crystals.drop_weapon(Vector2(3.0, 3.0), Crystals.EMP)
	_game.restart()
	_expect(_game.crystals.active_weapons().is_empty(), "a restart clears falling weapons")
	_game.career = Career.new()
