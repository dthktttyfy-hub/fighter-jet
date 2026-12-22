class_name CheckChain
extends RefCounted
## Self-test checks for #38, the scoring chain: the steps, the points at every step
## for both ships, what ends the chain and what does not, the boss bonus, the order
## inside one tick, the panels and the layout. self_test.gd is the runner; it builds
## this group and reaches its helpers through `_t` (see check_sides.gd).
##
## Every chain here is built the way a player builds one, by shooting ships, so the
## RUN lines of these runs can be replayed by tools/run_total.py as well.

## The ranges the documentation promises, written out on purpose: if the table in
## ScoreChain changes, the documentation and these numbers must change with it.
const DOCUMENTED := [[1, 1], [9, 1], [10, 2], [11, 2], [24, 2], [25, 3], [26, 3]]

var _t: Node


func _init(runner: Node) -> void:
	_t = runner


func _expected(length: int) -> int:
	if length >= 25:
		return 3
	return 2 if length >= 10 else 1


## A fresh run with the jet at home and lives to spare.
func _fresh(lives := 1000) -> void:
	await _t._reset_run()
	_t._game.lives = lives


## Shoots one ship down and returns the points it gave.
func _shoot_down(kind: String) -> int:
	var before: int = _t._game.score
	var ship: Enemy
	if kind == "diver":
		ship = _t._game.enemies.launch_diver(3.0)
		await _t._ticks(5)  # it has to come on screen first
	else:
		ship = _t._game.enemies.launch_scout(Vector2(3.0, 3.0))
	_t._game.guns.fire_shot(ship.at(), false)
	await _t._ticks(2)
	return _t._game.score - before if not ship.is_alive() else -1


# --- Rules ------------------------------------------------------------------


func check_data() -> void:
	var steps: Array[Dictionary] = ScoreChain.STEPS
	_t._expect(steps.size() == 3 and int(steps[0]["kills"]) == 0 and int(steps[0]["multiplier"]) == 1
			and int(steps[1]["kills"]) == 10 and int(steps[1]["multiplier"]) == 2
			and int(steps[2]["kills"]) == 25 and int(steps[2]["multiplier"]) == 3,
			"the chain steps are x1 from 0, x2 from 10 and x3 from 25 kills")
	var rising := true
	for i in range(1, steps.size()):
		rising = rising and int(steps[i]["kills"]) > int(steps[i - 1]["kills"]) \
				and int(steps[i]["multiplier"]) > int(steps[i - 1]["multiplier"])
	_t._expect(rising, "the steps rise in both kills and multiplier")
	for pair: Array in DOCUMENTED:
		_t._expect(ScoreChain.multiplier_for(pair[0]) == pair[1],
				"a chain of %d is x%d (got x%d)" % [pair[0], pair[1], ScoreChain.multiplier_for(pair[0])])
	var chain := ScoreChain.new()
	_t._expect(chain.kills_to_next() == 10 and chain.next_step_at() == 10, "a new chain is 10 kills from x2")
	for i in 25:
		chain.kill(10)
	_t._expect(chain.kills_to_next() == 0 and chain.next_step_at() == 0, "at x3 there is no next step")


## One long run per ship type: kills 1 to 27 each give base x the documented
## multiplier, and the kill that reaches 10 or 25 already counts at the new step.
func check_points() -> void:
	for kind in ["scout", "diver"]:
		await _fresh()
		var base: int = Diver.POINTS if kind == "diver" else Scout.POINTS
		var wrong := []
		for n in range(1, 28):
			var gained: int = await _shoot_down(kind)
			if gained != base * _expected(n):
				wrong.append("%d: %d" % [n, gained])
		_t._expect(wrong.is_empty(), "every %s kill from 1 to 27 scores %d x its step (wrong: %s)" % [kind, base, wrong])
		_t._expect(_t._game.chain.chain == 27 and _t._game.chain.longest == 27, "27 %s kills make a chain of 27" % kind)
		var expected := 0
		for n in range(1, 28):
			expected += base * _expected(n)
		_t._expect(_t._game.score == expected, "the %s run totals %d (got %d)" % [kind, expected, _t._game.score])

		# A hit at x3 ends the chain; the next kill is worth x1 again; the longest stays.
		_t._game.enemies.launch_scout(_t._player_position())
		await _t._ticks(2)
		_t._expect(_t._game.chain.chain == 0 and _t._game.chain.longest == 27,
				"a hit at x3 ends the chain and keeps the longest (%d, %d)" % [_t._game.chain.chain, _t._game.chain.longest])
		_t._game._protection = 0.0
		var gained: int = await _shoot_down(kind)
		_t._expect(gained == base, "the next %s kill after a hit is worth x1 (%d)" % [kind, gained])
	await _fresh()


## Mixed ships share one chain.
func check_mixed() -> void:
	await _fresh()
	for n in 12:
		await _shoot_down("scout" if n % 2 == 0 else "diver")
	_t._expect(_t._game.chain.chain == 12, "Scouts and Divers add to the same chain")
	await _fresh()


# --- What does and does not count --------------------------------------------


func check_not_counted() -> void:
	await _fresh()
	for n in 4:
		await _shoot_down("scout")
	var score: int = _t._game.score
	# A ship that breaks up on the jet scores nothing and adds nothing; it costs the chain.
	_t._game.enemies.launch_scout(_t._player_position())
	await _t._ticks(2)
	_t._expect(_t._game.score == score and _t._game.kills == 4 and _t._game.chain.chain == 0,
			"contact scores nothing and ends the chain (score %d, kills %d)" % [_t._game.score, _t._game.kills])

	# A ship that gets past is not a hit and not a kill.
	await _fresh()
	for n in 3:
		await _shoot_down("scout")
	_t._player.position.x = -4.0
	var passing: Scout = _t._game.enemies.launch_scout(Vector2(4.0, 8.0))
	var ticks := 0
	while passing.is_alive() and ticks < 600:
		await _t._ticks(1)
		ticks += 1
	_t._expect(not passing.is_alive() and _t._game.chain.chain == 3 and _t._game.kills == 3,
			"a ship that gets past leaves the chain at 3 (chain %d, kills %d)" % [_t._game.chain.chain, _t._game.kills])

	# Two shots on one ship in one tick count once.
	await _fresh()
	var ship: Scout = _t._game.enemies.launch_scout(Vector2(3.0, 3.0))
	_t._game.guns.fire_shot(ship.at(), false)
	_t._game.guns.fire_shot(ship.at(), false)
	await _t._ticks(2)
	_t._expect(_t._game.chain.chain == 1 and _t._game.kills == 1 and _t._game.score == Scout.POINTS,
			"two shots on one ship count once (chain %d, score %d)" % [_t._game.chain.chain, _t._game.score])
	await _fresh()


## A kill and a hit in one tick: the shot is resolved first, so the kill counts at
## the chain it had, and then the hit ends the chain (documented in game.gd).
func check_same_tick() -> void:
	await _fresh()
	for n in 9:
		await _shoot_down("scout")
	var score: int = _t._game.score
	var target: Scout = _t._game.enemies.launch_scout(Vector2(3.0, 3.0))
	_t._game.enemies.launch_scout(_t._player_position())
	_t._game.guns.fire_shot(target.at(), false)
	await _t._ticks(2)
	_t._expect(_t._game.score - score == Scout.POINTS * 2,
			"the 10th kill in a tick with a hit still counts at x2 (+%d)" % (_t._game.score - score))
	_t._expect(_t._game.chain.chain == 0 and _t._game.chain.longest == 10 and _t._game.lives == 999,
			"and then the hit ends the chain (chain %d, longest %d)" % [_t._game.chain.chain, _t._game.chain.longest])
	await _fresh()


# --- Boss bonus and the end panels --------------------------------------------


func check_boss_bonus() -> void:
	for kills in [0, 10, 25]:
		await _fresh(3)
		_t._game.skip_to_level(Levels.count())
		for n in kills:
			await _shoot_down("scout")
		var step := _expected(kills)
		_t._game.skip_to_wave(4)
		await _t._ticks(1)
		await _t._until_phase(Boss.Phase.EXPOSED)
		var boss: Boss = _t._game.boss
		_t._player.position.x = boss.position.x
		var score: int = _t._game.score
		boss.health = 2
		_t._game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false)
		await _t._ticks(2)
		_t._expect(_t._game.chain.chain == kills and _t._game.score == score and boss.health == 1,
				"a boss hit adds nothing to the chain or the score (chain %d)" % _t._game.chain.chain)
		_t._game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false)
		await _t._ticks(2)
		_t._expect(_t._game.state == Game.State.VICTORY, "the boss falls with a chain of %d" % kills)
		_t._expect(_t._game.score == score + 1250 * step + Catalog.CLEAN_BONUS,
				"the boss bonus at a chain of %d is %d x %d (got %d)" % [kills, 1250, step, _t._game.score - score])
		await _t._settle()
		_t._expect(_t._hud.longest_chain_text() == "LONGEST CHAIN %d" % kills and _t._hud.is_victory_shown(),
				"the victory panel shows the longest chain (%s)" % _t._hud.longest_chain_text())
	await _fresh()


## Game over shows the longest chain, not the one at the end; restart clears it.
func check_game_over_and_restart() -> void:
	await _fresh(2)
	for n in 12:
		await _shoot_down("scout")
	_t._game.enemies.launch_scout(_t._player_position())
	await _t._ticks(2)
	_t._game._protection = 0.0
	for n in 3:
		await _shoot_down("scout")
	_t._game.enemies.launch_scout(_t._player_position())
	await _t._ticks(2)
	_t._expect(_t._game.state == Game.State.GAME_OVER, "the second hit ends the run")
	await _t._settle()
	_t._expect(_t._hud.longest_chain_text() == "LONGEST CHAIN 12" and _t._hud.game_over_text().contains("LONGEST CHAIN 12"),
			"the game-over panel shows the longest chain, 12, not the last (%s)" % _t._hud.longest_chain_text())
	_check_panel_fits("game over")
	# A shot still in the air when the run ended: the ship breaks, the total is final.
	var score: int = _t._game.score
	var late: Scout = _t._game.enemies.launch_scout(Vector2(3.0, 3.0))
	_t._game.guns.fire_shot(Vector2(3.0, 2.9), false)
	await _t._ticks(2)
	_t._expect(not late.is_alive() and _t._game.score == score and _t._game.chain.chain == 0,
			"a shot that lands after the run ended changes no score (%d, was %d)" % [_t._game.score, score])
	_t._game.restart()
	await _t._ticks(1)
	await _t._settle()
	_t._expect(_t._game.chain.chain == 0 and _t._game.chain.longest == 0 and _t._hud.multiplier_text() == ""
			and _t._hud.chain_text() == "", "a new run starts with no chain and nothing on screen")
	await _fresh()


# --- Screen -----------------------------------------------------------------


## The readout shows nothing at x1 with no chain, then progress, the multiplier at
## x2 and x3, the calm note after a hit and nothing after the note.
func check_readout() -> void:
	await _fresh()
	await _t._settle()
	_t._expect(_t._hud.multiplier_text() == "" and _t._hud.chain_text() == "", "no chain shows nothing")
	# The start hint only shows in the first seconds of the app, when the readout is a
	# few characters (its place is measured even once the hint has faded).
	await _shoot_down("scout")
	await _t._settle()
	var hint: Control = _t._hud.find_child("Hint", true, false)
	_t._expect(not _t._hud.chain_rect().intersects(hint.get_global_rect()),
			"the first kill's readout %s clears the start hint %s" % [_t._hud.chain_rect(), hint.get_global_rect()])
	for n in 8:
		await _shoot_down("scout")
	await _t._settle()
	_t._expect(_t._hud.multiplier_text() == "" and _t._hud.chain_text() == "9/10",
			"9 kills show 9/10 and no multiplier (%s, %s)" % [_t._hud.multiplier_text(), _t._hud.chain_text()])
	await _shoot_down("scout")
	await _t._settle()
	_t._expect(_t._hud.multiplier_text() == "×2" and _t._hud.chain_text() == "10/25",
			"10 kills show x2 and 10/25 (%s, %s)" % [_t._hud.multiplier_text(), _t._hud.chain_text()])
	for n in 15:
		await _shoot_down("scout")
	await _t._settle()
	_t._expect(_t._hud.multiplier_text() == "×3" and _t._hud.chain_text() == "25 MAX",
			"25 kills show x3 and 25 MAX (%s, %s)" % [_t._hud.multiplier_text(), _t._hud.chain_text()])
	await _check_layout()
	# The flash is short, so it is read at the hit: a slow browser may not draw it in time.
	var glow: Array[float] = []
	_t._game.player_hit.connect(func(_lives: int) -> void: glow.append(_t._hud.hit_glow()), CONNECT_ONE_SHOT)
	_t._game.enemies.launch_scout(_t._player_position())
	await _t._ticks(2)
	await _t._settle()
	_t._expect(_t._hud.multiplier_text() == "" and _t._hud.chain_text() == "CHAIN LOST",
			"a lost chain shows a calm note (%s)" % _t._hud.chain_text())
	_t._expect(glow.size() == 1 and glow[0] > 0.0, "the existing hit flash is the only extra effect")
	await _t._ticks(int((Hud.CHAIN_LOST_NOTE_TIME + 0.5) * 60.0))
	await _t._settle()
	_t._expect(_t._hud.chain_text() == "", "the note is gone after a moment (%s)" % _t._hud.chain_text())
	await _fresh()


## The readout clears score, lives, wave text, twin timer, hint and boss bar, at the
## design view 720x1280, with a four-digit score and the longest real texts.
func _check_layout() -> void:
	var view: Vector2 = _t.get_viewport().get_visible_rect().size
	_t._expect(view == Vector2(720.0, 1280.0), "the chain layout is checked at 720x1280 (got %s)" % view)
	var hud: Node = _t._hud
	_t._game.score_changed.emit(9999)
	_t._game.guns.start_twin()
	_t._game.stage_changed.emit("WAVE 3 CLEAR")
	await _t._ticks(2)
	await _t._settle()
	var readout: Rect2 = hud.chain_rect()
	_t._expect(Rect2(Vector2.ZERO, view).encloses(readout), "the chain readout is inside the screen (%s)" % readout)
	_t._expect(hud.score_text() == "RUN CR 9999" and hud.twin_text().begins_with("TWIN SHOT"),
			"the layout is measured with a 4-digit score and the twin timer (%s, %s)" % [hud.score_text(), hud.twin_text()])
	for name in ["Score", "Lives", "Stage", "Twin", "BossBar"]:
		var other: Control = hud.find_child(name, true, false)
		_t._expect(other != null, "the HUD has %s" % name)
		if other != null:
			var rect := other.get_global_rect()
			_t._expect(not readout.intersects(rect),
					"the chain readout %s does not overlap %s %s" % [readout, name, rect])


func _check_panel_fits(label: String) -> void:
	var panel: Control = _t._hud.find_child("GameOver", true, false)
	var view: Vector2 = _t.get_viewport().get_visible_rect().size
	_t._expect(Rect2(Vector2.ZERO, view).encloses(panel.get_global_rect()),
			"the %s panel with the longest chain fits the screen (%s)" % [label, panel.get_global_rect()])
