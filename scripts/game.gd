class_name Game
extends Node3D
## The arcade loop and its rules: run state, lives, score, hit and contact
## decisions, game over, victory and restart.
##
## Game calls its parts and decides what happens between them; the parts never
## reach back into Game. Enemies (scripts/enemies.gd, one type per ship) own the
## ship pools and their motion, Guns (scripts/guns.gd) the shots and twin shots,
## Crystals (scripts/crystals.gd) the pick-ups, Effects (scripts/effects.gd) the
## bursts, Mission (scripts/mission.gd) the waves and Boss (scripts/boss.gd) the
## eye and its pulses. Tuning lives with each owner; docs/MISSION.md lists every number.
##
## Everything that moves is a simple primitive taken from a fixed pool, so a long
## run never creates or frees nodes. Hits are circle tests on the gameplay plane
## (z = 0), checked once per physics tick after the player has moved. Shots are
## tested along the path they took during the tick, so a fast shot can never skip
## through a ship. docs/TECHNICAL_DESIGN.md explains why this replaces physics areas.
##
## The node must come after the Playfield in the scene, so the player moves first
## in every physics tick. The run state lives only here; restart() clears all of it.
##
## One physics tick, in order: guns, mission, twin timer and boss; then every
## shot, ship and crystal moves; then shots are resolved (ships, then the boss,
## which may win the run); then, only if the run is still going, the jet's
## contacts (crystals, ships, pulses, boss body). So when a shot that defeats the
## boss lands in the same tick as a fatal contact, victory wins. For the same reason
## a kill and a hit in one tick are scored in that order: the kill counts at the
## chain it had, then the hit ends the chain.
##
## Every run event is also printed on one "RUN ..." line, which the browser play
## test (tools/play_check.cjs) reads.

signal run_started
signal score_changed(score: int)
signal lives_changed(lives: int)
## The player lost a life; `lives` is what is left.
signal player_hit(lives: int)
signal run_ended(score: int)
## The boss fell; `score` is the final score.
signal victory(score: int)
## Twin shots turned on (a crystal was collected) or off (the time ran out).
signal twin_changed(active: bool)
## The guns fired a volley (one signal for the whole volley, twin or not).
signal volley_fired(twin: bool)
## A ship was shot down.
signal ship_destroyed
## A Diver locked on to the jet.
signal diver_locked
## The jet picked up a crystal.
signal crystal_collected
## The chain changed: `chain` kills in a row, at `multiplier`, and the chain length
## `next_at` where the next step starts (0 at the top step).
signal chain_changed(chain: int, multiplier: int, next_at: int)
## A hit ended a chain of `length` kills (only sent when it was more than 0).
signal chain_lost(length: int)
## The mission moved on: "GET READY", "WAVE 2", "WAVE 2 CLEAR" or "BOSS".
signal stage_changed(text: String)

enum State { PLAYING, GAME_OVER, VICTORY }

const START_LIVES := 3
## After a hit the jet cannot be hit again for this long, and it blinks.
const PROTECTION_TIME := 1.2
const BLINK_HZ := 10.0
## A held fire button cannot restart by accident: fire or a tap only restarts
## after this long. The restart key works at once.
const RESTART_LOCKOUT := 0.7
const PLAYER_START := Vector3(0.0, -6.0, 0.0)
const BOSS_SCORE := 250

## Where the player's jet is; its collision sphere sets the contact radius.
@export var player_path := NodePath("../Playfield/Player")

var state := State.PLAYING
var score := 0
var lives := START_LIVES
var kills := 0
## The best score in this session; not saved.
var best_score := 0
## Seconds since the current run started.
var run_time := 0.0
## Ships the mission wanted but the pool had no room for. Always 0 in a good run.
var ships_skipped := 0
## The parts. Mission is plain data and timers; the boss is a child node; the rest
## build their pooled nodes as children of this one.
var mission := Mission.new()
var boss: Boss
var enemies := Enemies.new()
var guns := Guns.new()
var crystals := Crystals.new()
var effects := Effects.new()
## The scoring chain (scripts/score_chain.gd): the rules for the points of a kill.
var chain := ScoreChain.new()

var _player: Player
var _player_radius := 0.22
var _spawning := true
var _protection := 0.0
var _over_time := 0.0
var _touch_restart := false
var _fire_button: FireButton


func _ready() -> void:
	_player = get_node(player_path) as Player
	var shape := _player.get_node("CollisionShape3D") as CollisionShape3D
	if shape != null and shape.shape is SphereShape3D:
		_player_radius = (shape.shape as SphereShape3D).radius
	enemies.build(self)
	guns.build(self)
	crystals.build(self)
	effects.build(self)
	boss = Boss.new()
	boss.name = "Boss"
	add_child(boss)
	mission.scout_requested.connect(_on_scout_requested)
	mission.diver_requested.connect(_on_diver_requested)
	mission.wave_started.connect(func(_n: int) -> void: _announce_stage())
	mission.breather_started.connect(func(_n: int) -> void: _announce_stage())
	mission.boss_called.connect(_on_boss_called)
	boss.phase_changed.connect(_on_boss_phase_changed)
	guns.twin_changed.connect(_on_twin_changed)
	guns.volley_fired.connect(volley_fired.emit)
	enemies.diver_locked.connect(_on_diver_locked)
	restart()


func _physics_process(delta: float) -> void:
	if _fire_button == null or not is_instance_valid(_fire_button):
		_fire_button = get_tree().get_first_node_in_group("fire_button") as FireButton
		if _fire_button != null:
			_fire_button.touch_started.connect(_on_touch_started)
	run_time += delta
	if state == State.PLAYING:
		_update_protection(delta)
		guns.update(delta, _player_position(), _fire_held())
		_update_mission(delta)
		guns.update_twin(delta)
		boss.update(delta)
	else:
		# A finished run freezes the boss and its pulses where they are.
		_over_time += delta
		_check_restart()
	guns.move(delta)
	enemies.step(delta, _player_position())
	crystals.step(delta)
	_resolve_shot_hits()
	_resolve_boss_hits()
	if state == State.PLAYING:
		_resolve_contacts()
	guns.update_flashes(delta, _player_position(), state == State.PLAYING)
	effects.update(delta)


## Starts a fresh run: full lives, no score, an empty sky, wave 1 next and the
## jet back home.
func restart() -> void:
	clear_field()
	state = State.PLAYING
	score = 0
	lives = START_LIVES
	kills = 0
	run_time = 0.0
	ships_skipped = 0
	mission.reset()
	guns.reset()
	chain.reset()
	_protection = 0.0
	_over_time = 0.0
	_touch_restart = false
	_player.position = PLAYER_START
	_player.velocity = Vector2.ZERO
	(_player.get_node("BankPivot") as Node3D).rotation = Vector3.ZERO
	_player.visible = true
	_player.set_physics_process(true)
	_player.reset_physics_interpolation()
	print("RUN start")
	run_started.emit()
	_announce_stage()
	score_changed.emit(score)
	lives_changed.emit(lives)
	_emit_chain()


## Removes every shot, ship, crystal, pulse and effect, leaving the run state alone.
func clear_field() -> void:
	guns.clear()
	enemies.clear()
	crystals.clear()
	if boss != null:
		boss.reset()
	effects.clear()


## Turns the mission on or off (no scouts are called while it is off). The
## automated checks turn it off to place scouts by hand.
func set_spawning(on: bool) -> void:
	_spawning = on


## Jumps the mission to a wave (1 to 3), or to the boss for a larger number, from
## a clean sky. For the automated checks and the picture tool; the normal game
## never calls it.
func skip_to_wave(number: int) -> void:
	clear_field()  # also puts an active boss and its pulses away
	mission.skip_to(number)
	_announce_stage()


## True while the jet blinks after a hit and cannot be hit again.
func is_protected() -> bool:
	return _protection > 0.0


## True when fire or a tap may restart a finished run.
func restart_unlocked() -> bool:
	return state != State.PLAYING and _over_time >= RESTART_LOCKOUT


## True when a circle moving from `from` to `to` touches a circle of the given
## radius at the origin. Both are relative to the target, so its own motion
## during the tick is already taken into account.
static func sweep_hits(from: Vector2, to: Vector2, radius: float) -> bool:
	var path := to - from
	var length_squared := path.length_squared()
	var t := 0.0
	if length_squared > 0.0:
		t = clampf(-from.dot(path) / length_squared, 0.0, 1.0)
	return (from + path * t).length_squared() <= radius * radius


func _fire_held() -> bool:
	if Input.is_action_pressed("fire"):
		return true
	return _fire_button != null and _fire_button.is_held()


func _update_mission(delta: float) -> void:
	if _spawning:
		mission.update(delta, enemies.alive_count())


func _on_twin_changed(active: bool) -> void:
	print("RUN twin %s" % ("on" if active else "off"))
	twin_changed.emit(active)


func _on_scout_requested(at: Vector2, sway: float, carrier: bool, sway_period: float) -> void:
	if enemies.launch_scout(at, sway, carrier, sway_period) == null:
		ships_skipped += 1


func _on_diver_requested(x: float) -> void:
	if enemies.launch_diver(x) == null:
		ships_skipped += 1


## Ships fly on behind the game-over panel; a lock there warns nobody.
func _on_diver_locked() -> void:
	if state == State.PLAYING:
		diver_locked.emit()


func _announce_stage() -> void:
	print("RUN stage=%s" % mission.status_text())
	stage_changed.emit(mission.status_text())


func _emit_chain() -> void:
	chain_changed.emit(chain.chain, chain.multiplier(), chain.next_step_at())


func _on_boss_called() -> void:
	boss.start()
	_announce_stage()


func _on_boss_phase_changed(phase: Boss.Phase) -> void:
	print("RUN boss %s" % Boss.Phase.keys()[phase].to_lower())


func _update_protection(delta: float) -> void:
	if _protection <= 0.0:
		return
	_protection = maxf(_protection - delta, 0.0)
	# A blink of the small jet only, never the whole screen.
	_player.visible = _protection == 0.0 or fmod(_protection * BLINK_HZ, 1.0) >= 0.5


func _resolve_shot_hits() -> void:
	for ship in enemies.ships:
		if not ship.is_alive():
			continue
		var reach := ship.radius + Guns.SHOT_RADIUS
		for shot in guns.shots:
			if not shot.visible:
				continue
			if sweep_hits(shot.from - ship.from, shot.at() - ship.at(), reach):
				shot.visible = false
				_kill_ship(ship)
				# The ship is gone, so other shots this tick fly on and score nothing.
				break


## A boss hit by a shot: the shield turns it away, an open eye takes the damage.
func _resolve_boss_hits() -> void:
	if state != State.PLAYING or not boss.is_active():
		return
	var boss_at := Vector2(boss.position.x, boss.position.y)
	var reach := Boss.RADIUS + Guns.SHOT_RADIUS
	for shot in guns.shots:
		if not shot.visible:
			continue
		if not sweep_hits(shot.from - boss.position_from, shot.at() - boss_at, reach):
			continue
		shot.visible = false
		match boss.take_hit():
			Boss.Hit.DAMAGE:
				effects.start(shot.at(), 0.35)
			Boss.Hit.DEFEATED:
				_win(boss_at)
				return


func _win(boss_at: Vector2) -> void:
	state = State.VICTORY
	_over_time = 0.0
	_protection = 0.0
	_player.visible = true
	var bonus := chain.scaled(BOSS_SCORE)
	score += bonus
	best_score = maxi(best_score, score)
	guns.set_twin_time(0.0)
	effects.start(boss_at, 3.0)
	print("RUN victory score=%d bonus=%d base=%d mult=%d longest=%d" % [
			score, bonus, BOSS_SCORE, chain.multiplier(), chain.longest])
	victory.emit(score)
	score_changed.emit(score)


## A ship shot down: it is worth its points at the chain's multiplier and a carrier
## drops its crystal. A shot still in the air when the run ends breaks the ship, but
## the score on the panel is final.
func _kill_ship(ship: Enemy) -> void:
	ship.remove()
	effects.start(ship.at(), 1.0)
	if state != State.PLAYING:
		return
	if ship.drops_crystal and crystals.drop(ship.at()):
		print("RUN crystal dropped")
	kills += 1
	var gained := chain.kill(ship.points)
	score += gained
	best_score = maxi(best_score, score)
	print("RUN kill score=%d points=%d base=%d mult=%d chain=%d" % [
			score, gained, ship.points, chain.multiplier(), chain.chain])
	score_changed.emit(score)
	_emit_chain()
	ship_destroyed.emit()


func _resolve_contacts() -> void:
	var player_at := _player_position()
	for i in crystals.collect(player_at, _player_radius):
		guns.start_twin()
		print("RUN crystal collected")
		crystal_collected.emit()
	# A hit leaves the jet immune for a moment; it takes nothing and spends nothing.
	if is_protected():
		return
	for ship in enemies.ships:
		if not ship.is_alive():
			continue
		if ship.at().distance_to(player_at) > ship.radius + _player_radius:
			continue
		# The ship breaks up on the jet; the player earns nothing for it.
		ship.remove()
		effects.start(ship.at(), 1.0)
		_lose_life()
		return
	if boss.pulse_touches(player_at, _player_radius) or boss.body_touches(player_at, _player_radius):
		_lose_life()


func _lose_life() -> void:
	lives -= 1
	var lost := chain.hit()
	print("RUN hit lives=%d chain_lost=%d" % [lives, lost])
	player_hit.emit(lives)
	lives_changed.emit(lives)
	_emit_chain()
	if lost > 0:
		chain_lost.emit(lost)
	if lives <= 0:
		_end_run()
		return
	_protection = PROTECTION_TIME


func _end_run() -> void:
	state = State.GAME_OVER
	_over_time = 0.0
	_protection = 0.0
	best_score = maxi(best_score, score)
	guns.set_twin_time(0.0)
	effects.start(_player_position(), 2.0)
	_player.visible = false
	_player.velocity = Vector2.ZERO
	_player.set_physics_process(false)
	print("RUN over score=%d longest=%d" % [score, chain.longest])
	run_ended.emit(score)


func _check_restart() -> void:
	if Input.is_action_just_pressed("restart"):
		restart()
	elif restart_unlocked() and (Input.is_action_just_pressed("fire") or _touch_restart):
		restart()
	_touch_restart = false


func _on_touch_started() -> void:
	if restart_unlocked():
		_touch_restart = true


func _player_position() -> Vector2:
	return Vector2(_player.position.x, _player.position.y)
