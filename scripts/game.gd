class_name Game
extends Node3D
## The arcade loop and its rules: run state, levels, lives, the CR earned, hit and contact
## decisions, the shop in the hangar, game over, victory and restart.
##
## Game calls its parts and decides what happens between them; the parts never
## reach back into Game. Enemies (scripts/enemies.gd, one type per ship) own the
## ship pools and their motion, Guns (scripts/guns.gd) the shots and twin shots,
## Crystals (scripts/crystals.gd) the pick-ups, Effects (scripts/effects.gd) the
## bursts, Mission (scripts/mission.gd) the waves and Boss (scripts/boss.gd) the
## eye and its pulses. Tuning lives with each owner; docs/MISSION.md lists every number.
##
## A run is the levels of scripts/levels.gd, one after the other. _begin_level() is
## the one place that hands the numbers of a level and of the jet (scripts/loadout.gd)
## to the parts. After each boss but the last the run waits in the hangar: the screen
## (scripts/hangar.gd) calls buy_gear(), buy_plane(), choose_plane() and take_off(),
## and the rules for them are here. The hangar can also be visited before a run.
##
## `score` is the CR this run has earned. It is paid into the player's balance
## (scripts/career.gd) when a level is cleared and when the run ends.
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
## which may clear the level or win the run); then, only if the run is still going, the jet's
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
## A level starts: the first one of a run, or the next one after the hangar.
signal level_started(number: int)
## The boss of a level that is not the last one fell.
signal level_cleared(number: int)
## The jet is in the hangar and choices are taken from now on.
signal hangar_opened
## Something was bought or equipped: `what` is the id of gear or a plane.
signal loadout_changed(what: String)
## The boss of the last level fell; `score` is the CR the run earned.
signal victory(score: int)
## Twin shots turned on (a crystal was collected) or off (the time ran out).
signal twin_changed(active: bool)
## The guns fired a volley (one signal for the whole volley, twin or not).
signal volley_fired(twin: bool)
## The jet started a barrel roll.
signal jet_rolled
## A ship was shot down.
signal ship_destroyed
## A Diver locked on to the jet.
signal diver_locked
## The jet picked up a crystal.
signal crystal_collected
## A temporary weapon was picked up: "lance" or "emp".
signal weapon_collected(kind: String)
## The chain changed: `chain` kills in a row, at `multiplier`, and the chain length
## `next_at` where the next step starts (0 at the top step).
signal chain_changed(chain: int, multiplier: int, next_at: int)
## A hit ended a chain of `length` kills (only sent when it was more than 0).
signal chain_lost(length: int)
## The mission moved on: "GET READY", "WAVE 2", "WAVE 2 CLEAR" or "BOSS".
signal stage_changed(text: String)
## The list of bosses to practise is open (#65).
signal practice_menu_opened
## A practice fight is over; `won` when the boss fell.
signal practice_ended(won: bool)
## A boss of the five-boss challenge fell and the next one is coming (#75).
signal challenge_boss_down(number: int)
## The preflight screen is open (#68).
signal options_opened
## Something hit the jet: where it was, what it was (HitMarks names them) and
## whether the shield took it (#69).
signal struck(from: Vector2, source: String, absorbed: bool)
## A beacon pod was collected; `count` of this attempt's pods so far (#70).
signal pod_rescued(count: int)
## The Storm Run's loaner choice (#78) was opened, in place of the opening window.
signal storm_menu_opened
## Gates flown this wave: `progress` of `of`. Sent with 0 when a wave starts.
signal storm_gates_changed(progress: int, of: int)
## The second gate of a wave was flown and the jet got its shield.
signal storm_shield_earned
## A Storm Run boss fell and the next stage waits.
signal storm_stage_cleared(stage: int)

enum State { PLAYING, HANGAR, GAME_OVER, VICTORY, PRACTICE_MENU, PRACTICE_OVER, OPTIONS, STORM_MENU }

const START_LIVES := 3
## After a hit the jet cannot be hit again for this long, and it blinks.
const PROTECTION_TIME := 1.2
const BLINK_HZ := 10.0
## A held fire button cannot restart by accident: fire or a tap only restarts
## after this long. The restart key works at once.
const RESTART_LOCKOUT := 0.7
const PLAYER_START := Vector3(0.0, -6.0, 0.0)
## For the boss of level 1; every level's boss is worth this times its number.
const BOSS_SCORE := 250
## The calm between two bosses of the challenge (#75).
const CHALLENGE_BREAK := 3.0
## The boss goes up in smoke for this long before the hangar opens. Presses before
## that do nothing, so a fire button held from the fight never buys anything.
const HANGAR_DELAY := 1.5
## Where the jet is shown in the hangar, and how much larger than in flight.
const HANGAR_SPOT := Vector3(0.0, 6.5, 0.0)
const HANGAR_SIZE := 2.0
## Between two levels the jet parks higher and smaller, above the next boss's card.
const BRIEFED_SPOT := Vector3(0.0, 7.3, 0.0)
const BRIEFED_SIZE := 1.6
## With a story caption under it the jet is parked a little smaller and higher.
const TOLD_SPOT := Vector3(0.0, 7.6, 0.0)
const TOLD_SIZE := 1.25
## How long after the start of a run the hangar can still be visited.
const OPENING_VISIT := 5.0

## Where the player's jet is; its collision sphere sets the contact radius.
@export var player_path := NodePath("../Playfield/Player")

var state := State.PLAYING
var score := 0
var lives := START_LIVES
## The level that is played, from 1; in the hangar the one just cleared.
var level := 1
## The balance and the planes, kept between runs.
var career: Career
## How the game feels and reads, kept apart from the career (scripts/settings.gd).
var settings := Settings.for_this_run()
## True while the preflight screen covers the start of a run or the hangar.
var options_open := false
## The bosses met, kept apart from the career (scripts/encounters.gd).
var encounters: Encounters
## True in Boss practice: one boss, nothing earned, nothing recorded.
var practice := false
## True in the five-boss challenge (#75): practice rules, every boss in order.
var challenge := false
## Ticks of combat in this challenge: the time that is recorded.
var challenge_ticks := 0
## True when the challenge just won was the fastest with its plane.
var challenge_new_best := false
## The fastest challenges, kept apart from the career (scripts/challenge_times.gd).
var challenge_times: ChallengeTimes
## True in the Storm Run (#78): practice rules, two stages of a wave and a boss each, a
## Storm Run loaner, and nothing kept. `practice` is true with it.
var storm := false
## 1 or 2, while `storm` is true.
var storm_stage := 1
## The loaner of this Storm Run ("dart" or "bastion"), kept for a retry.
var storm_loaner := ""
## Shields the gates gave in this Storm Run, and gates flown in all of it.
var storm_shields := 0
var storm_gates_total := 0
## Which layout of wave 2 the level is flown with: 0 or 1 (#63).
var wave_variant := 0
## Attempts at each level this session, so a retry gets the other layout.
var attempts: Dictionary[int, int] = {}
var kills := 0
## The most CR one run earned in this session; not saved.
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
var rescue := Rescue.new()
var effects := Effects.new()
## The scoring chain (scripts/score_chain.gd): the rules for the points of a kill.
var chain := ScoreChain.new()
## The plane and the gear of this run (scripts/loadout.gd).
var loadout := Loadout.new()
var missiles := Missiles.new()
## The Storm Run's gates (#78); the nodes are built the first time its menu opens.
var gates := StormGates.new()
## What moved the balance at the last stop (#67).
var receipt := Receipt.new()

var _player: Player
var _player_radius := 0.22
var _spawning := true
## Seconds left of the calm between two bosses of the challenge.
var _break_left := 0.0
var _protection := 0.0
## Seconds since the fighting stopped, in the hangar or on an end screen.
var _over_time := 0.0
var _hangar_open := false
var _hit_this_level := false
## This wave's shield has been given, or was not needed, so the third gate adds nothing.
var _storm_shield_given := false
## In the hangar before a run, not between two levels.
var _visiting := false
## How much of `score` is already in the balance, so nothing is paid twice.
var _banked := 0
var _shield: MeshInstance3D
var _touch_restart := false
var _fire_button: FireButton


func _ready() -> void:
	_player = get_node(player_path) as Player
	var shape := _player.get_node("CollisionShape3D") as CollisionShape3D
	if shape != null and shape.shape is SphereShape3D:
		_player_radius = (shape.shape as SphereShape3D).radius
	enemies.build(self)
	guns.build(self)
	rescue.build(self)
	crystals.build(self)
	crystals.set_bold(settings.bold_symbols)
	settings.changed.connect(func() -> void:
		crystals.set_bold(settings.bold_symbols)
		boss.reduced_motion = settings.reduced_motion
		if is_hangar_open():
			_park())
	effects.build(self)
	missiles.build(self)
	_build_shield()
	if career == null:
		career = Career.for_this_run()
	if encounters == null:
		encounters = Encounters.for_this_run()
	if challenge_times == null:
		challenge_times = ChallengeTimes.for_this_run()
	boss = Boss.new()
	boss.name = "Boss"
	add_child(boss)
	mission.scout_requested.connect(_on_scout_requested)
	mission.diver_requested.connect(_on_diver_requested)
	mission.special_requested.connect(_on_special_requested)
	mission.wave_started.connect(_on_wave_started)
	mission.breather_started.connect(func(_n: int) -> void: _announce_stage())
	mission.boss_called.connect(_on_boss_called)
	boss.phase_changed.connect(_on_boss_phase_changed)
	guns.twin_changed.connect(_on_twin_changed)
	guns.volley_fired.connect(volley_fired.emit)
	enemies.diver_locked.connect(_on_diver_locked)
	gates.flown.connect(_on_gate_flown)
	_player.rolled.connect(_on_jet_rolled)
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
		missiles.update(delta, _player_position(), _fire_held(), loadout.step(Catalog.RACK) > 0)
		_update_mission(delta)
		rescue.step(delta)
		guns.update_twin(delta)
		boss.update(delta, _player_position())
		if challenge:
			_step_challenge(delta)
		elif storm:
			_step_storm(delta)
	elif state == State.PRACTICE_MENU or state == State.PRACTICE_OVER or state == State.STORM_MENU:
		_over_time += delta
	elif state == State.OPTIONS:
		pass  # the run waits and starts afresh on the way back
	elif state == State.HANGAR:
		_over_time += delta
		if not _hangar_open and _over_time >= HANGAR_DELAY:
			_open_hangar()
	else:
		# A finished run freezes the boss and its pulses where they are.
		_over_time += delta
		_check_restart()
	guns.move(delta)
	enemies.step(delta, _player_position())
	missiles.move(delta, loadout.step(Catalog.HOMING) > 0, enemies, boss)
	crystals.step(delta)
	if state == State.PLAYING and loadout.step(Catalog.MAGNET) > 0:
		crystals.attract(_player_position(), Catalog.MAGNET_RANGE, Catalog.MAGNET_SPEED * delta)
	_resolve_shot_hits()
	_resolve_boss_hits()
	_resolve_lance_hits()
	_resolve_missile_hits()
	if state == State.PLAYING:
		_resolve_contacts()
	guns.update_flashes(delta, _player_position(), state == State.PLAYING)
	effects.update(delta)
	boss.wind_down(delta)
	_shield.visible = state == State.PLAYING and loadout.step(Catalog.SHIELD) > 0
	_shield.position = _player.position


## Starts a fresh run: full lives, nothing earned, the equipped plane without gear
## and level 1.
func restart() -> void:
	practice = false
	challenge = false
	storm = false
	options_open = false
	_new_run()
	print("RUN start")
	run_started.emit()
	_begin_level(1)
	score_changed.emit(score)
	lives_changed.emit(lives)
	_emit_chain()


## Clears what a run or a practice fight builds up.
func _new_run() -> void:
	score = 0
	lives = START_LIVES
	kills = 0
	run_time = 0.0
	ships_skipped = 0
	_break_left = 0.0
	chain.reset()
	_banked = 0
	loadout.reset(career.selected)
	receipt.open(career.cr)
	rescue.reset_run()


## Starts a level from an empty sky, with wave 1 next and the jet back home. Earnings,
## lives, chain and gear stay as they are.
func _begin_level(number: int) -> void:
	level = number
	state = State.PLAYING
	_visiting = false
	_protection = 0.0
	_over_time = 0.0
	_hangar_open = false
	_hit_this_level = false
	_touch_restart = false
	wave_variant = 0
	if not practice:
		wave_variant = attempts.get(level, 0) % Levels.variants(level)
		attempts[level] = attempts.get(level, 0) + 1
	if storm:
		mission.waves = StormRun.waves(level)
		enemies.pace = StormRun.pace(level)
		boss.configure(StormRun.boss(level))
	else:
		mission.waves = Levels.waves(level, wave_variant)
		enemies.pace = Levels.pace(level)
		boss.configure(Levels.boss(level))
	boss.reduced_motion = settings.reduced_motion
	_fit_jet()
	clear_field()
	mission.reset()
	guns.reset()
	_player.place(PLAYER_START)
	_player.set_physics_process(true)
	print("%s level=%d plane=%s speed=%.2f interval=%.4f guns=%d twin=%.1f roll=%.1f" % [
			"STORM" if storm else "PRACTICE" if practice else "RUN", level, loadout.plane, loadout.speed(), loadout.fire_interval(),
			guns.muzzles.size(), loadout.twin_time(), loadout.roll_wait()])
	level_started.emit(level)
	_announce_stage()
	if not practice and Levels.variants(level) > 1:
		print("RUN layout level=%d wave=2 variant=%s" % [level, "AB"[wave_variant]])


## Hands the jet's plane and gear to the parts that use them.
func _fit_jet() -> void:
	_player.configure(loadout.speed(), loadout.roll_wait())
	_player.show_plane(loadout.plane)
	guns.configure(loadout.fire_interval(), loadout.gun_step(), loadout.twin_time(), loadout.is_burst(),
			loadout.active_module(), loadout.pattern())
	guns.shot_size = loadout.shot_radius() / Guns.SHOT_RADIUS


## Removes every shot, ship, crystal, pulse and effect, leaving the run state alone.
func clear_field() -> void:
	guns.clear()
	missiles.clear()
	enemies.clear()
	gates.clear()
	crystals.clear()
	rescue.clear()
	if boss != null:
		boss.reset()
	effects.clear()


## Turns the mission on or off (no scouts are called while it is off). The
## automated checks turn it off to place scouts by hand.
func set_spawning(on: bool) -> void:
	_spawning = on


## Starts a level at once, as if the ones before it were cleared. For the automated
## checks and the picture tool; the normal game never calls it.
func skip_to_level(number: int) -> void:
	_begin_level(number)


## Jumps the mission to a wave of this level, or to the boss for a larger number, from
## a clean sky. For the automated checks and the picture tool; the normal game
## never calls it.
func skip_to_wave(number: int) -> void:
	clear_field()  # also puts an active boss and its pulses away
	mission.skip_to(number)
	_announce_stage()


## True while nothing can hit the jet: it blinks after a hit, or it rolls.
func is_protected() -> bool:
	return _protection > 0.0 or _player.is_rolling()


## True when the run is over, won or lost.
func is_over() -> bool:
	return state == State.GAME_OVER or state == State.VICTORY


## True when fire or a tap may restart a finished run.
func restart_unlocked() -> bool:
	return is_over() and _over_time >= RESTART_LOCKOUT


## True while the hangar takes choices.
func is_hangar_open() -> bool:
	return state == State.HANGAR and _hangar_open


## True in a hangar visit before a run: planes only, no gear.
func is_visiting() -> bool:
	return is_hangar_open() and _visiting


## The hangar is open to a visit at the very start of a run and after its end.
func can_visit_hangar() -> bool:
	if practice or state == State.PRACTICE_MENU or state == State.STORM_MENU:
		return false
	if is_over():
		return restart_unlocked()
	return state == State.PLAYING and level == 1 and score == 0 and lives == START_LIVES \
			and run_time < OPENING_VISIT and not boss.is_active()


func visit_hangar() -> bool:
	if not can_visit_hangar():
		return false
	state = State.HANGAR
	_visiting = true
	_protection = 0.0
	_player.visible = true
	_player.velocity = Vector2.ZERO
	_open_hangar()
	return true


## The preflight screen is offered in the hangar and at the very start of a run.
func can_open_options() -> bool:
	return is_hangar_open() or (can_visit_hangar() and not is_over())


func open_options() -> bool:
	if options_open or not can_open_options():
		return false
	options_open = true
	if state == State.PLAYING:
		state = State.OPTIONS
		clear_field()
		_player.velocity = Vector2.ZERO
		_player.set_physics_process(false)
	options_opened.emit()
	return true


## Back to the hangar, or to a fresh run.
func close_options() -> void:
	if not options_open:
		return
	options_open = false
	if state == State.OPTIONS:
		_player.set_physics_process(true)
		restart()


## Practice is offered where the hangar is, once any boss has been met.
func can_practice() -> bool:
	return can_visit_hangar() and encounters.any(career)


func open_practice_menu() -> bool:
	if not can_practice():
		return false
	state = State.PRACTICE_MENU
	_over_time = 0.0
	_player.velocity = Vector2.ZERO
	_player.set_physics_process(false)
	practice_menu_opened.emit()
	return true


## Starts, or retries, the fight with the boss of level `number`: three lives, the
## equipped plane and no gear.
func start_practice(number: int) -> bool:
	if not (practice or state == State.PRACTICE_MENU) or not encounters.has(number, career):
		return false
	practice = true
	challenge = false
	storm = false
	_new_run()
	run_started.emit()
	_begin_level(number)
	score_changed.emit(score)
	lives_changed.emit(lives)
	_emit_chain()
	skip_to_wave(mission.waves.size() + 1)
	return true


## The challenge opens once the campaign has been won.
func challenge_unlocked() -> bool:
	return career.best_level >= Levels.count()


## Starts, or restarts, the five-boss challenge from the first boss: practice rules,
## with the same three lives kept from fight to fight.
func start_challenge() -> bool:
	if not (practice or state == State.PRACTICE_MENU) or not challenge_unlocked():
		return false
	practice = true
	challenge = true
	storm = false
	challenge_ticks = 0
	challenge_new_best = false
	_new_run()
	run_started.emit()
	_begin_level(1)
	score_changed.emit(score)
	lives_changed.emit(lives)
	_emit_chain()
	skip_to_wave(mission.waves.size() + 1)
	return true


## Retry after a practice fight, or from the pause screen.
func retry_practice() -> bool:
	if storm:
		return start_storm(storm_loaner)
	return start_challenge() if challenge else start_practice(level)


## The Storm Run (#78) is offered where the controls are: in the first seconds of a run,
## the window the hangar has too. It is free, so it needs nothing from the career.
func can_open_storm() -> bool:
	return can_visit_hangar() and not is_over()


## Opens the loaner choice. The Storm Run's ships, gates and bosses are built the first
## time, here, and never while it is flown.
func open_storm_menu() -> bool:
	if not can_open_storm():
		return false
	_ensure_storm_parts()
	state = State.STORM_MENU
	_over_time = 0.0
	_player.velocity = Vector2.ZERO
	_player.set_physics_process(false)
	storm_menu_opened.emit()
	return true


## Starts, or retries, the Storm Run with `loaner`: three lives, two stages, nothing kept.
## The career keeps its plane, its balance and its records; only this run's loadout
## is the loaner.
func start_storm(loaner: String) -> bool:
	if not (state == State.STORM_MENU or (practice and storm)) or not Loaners.has(loaner):
		return false
	_ensure_storm_parts()
	practice = true
	challenge = false
	storm = true
	storm_stage = 1
	storm_loaner = loaner
	storm_shields = 0
	storm_gates_total = 0
	_storm_shield_given = false
	gates.skipped = 0
	gates.reset_wave()
	enemies.aimed_skipped = 0
	boss.pulses_skipped = 0
	_new_run()
	loadout.reset(loaner)
	run_started.emit()
	_begin_level(1)
	score_changed.emit(score)
	lives_changed.emit(lives)
	_emit_chain()
	storm_gates_changed.emit(0, StormRun.GATES_PER_WAVE)
	return true


## Builds what only the Storm Run uses, once.
func _ensure_storm_parts() -> void:
	if enemies.storm_built():
		return
	enemies.build_storm(self)
	gates.build(self)
	boss.build_storm_hulls()


## Moves the gates, and counts the calm between the two stages.
func _step_storm(delta: float) -> void:
	gates.step(delta, _player_position())
	if _break_left > 0.0:
		_break_left -= delta
		if _break_left <= 0.0:
			storm_stage += 1
			_begin_level(storm_stage)


func _on_gate_flown(progress: int) -> void:
	storm_gates_total += 1
	print("STORM gate %d of %d" % [progress, StormRun.GATES_PER_WAVE])
	storm_gates_changed.emit(progress, StormRun.GATES_PER_WAVE)
	if progress < StormRun.GATES_FOR_SHIELD or _storm_shield_given:
		return
	_storm_shield_given = true
	# The shield does not stack: a jet that still has one gets nothing more.
	if loadout.step(Catalog.SHIELD) == 0:
		loadout.upgrade(Catalog.SHIELD)
		storm_shields += 1
		print("STORM shield earned")
		storm_shield_earned.emit()


## Counts combat time, and calls the next boss when the calm is over.
func _step_challenge(delta: float) -> void:
	if _break_left > 0.0:
		_break_left -= delta
		if _break_left <= 0.0:
			_begin_level(level + 1)
			skip_to_wave(mission.waves.size() + 1)
	elif boss.is_active() and boss.phase != Boss.Phase.ENTER:
		challenge_ticks += 1


## A boss of the challenge fell and another waits: the sky is cleared of shots and
## the lives stay as they are.
func _start_break(boss_at: Vector2) -> void:
	_calm(boss_at, CHALLENGE_BREAK)
	print("PRACTICE challenge boss_down=%d lives=%d ticks=%d" % [level, lives, challenge_ticks])
	challenge_boss_down.emit(level)


## A Storm Run boss fell and the second stage waits; the lives and the shield stay.
func _start_storm_break(boss_at: Vector2) -> void:
	_calm(boss_at, StormRun.STAGE_BREAK)
	gates.clear()
	print("STORM stage_down=%d lives=%d" % [storm_stage, lives])
	storm_stage_cleared.emit(storm_stage)


## The sky is cleared of shots and pulses for `seconds`, with the jet whole.
func _calm(boss_at: Vector2, seconds: float) -> void:
	_break_left = seconds
	_protection = 0.0
	_player.visible = true
	guns.clear()
	guns.stop_lance()
	missiles.clear()
	enemies.clear_bolts()
	boss.clear_pulses()
	effects.start(boss_at, 3.0)


## Leaves practice, or its list, for a fresh run.
func exit_practice() -> bool:
	if not (practice or state == State.PRACTICE_MENU or state == State.STORM_MENU):
		return false
	restart()
	return true


func _end_practice(won: bool) -> void:
	state = State.PRACTICE_OVER
	_over_time = 0.0
	_protection = 0.0
	guns.set_twin_time(0.0)
	guns.stop_lance()
	if challenge and won:
		challenge_new_best = challenge_times.record(loadout.plane, challenge_ticks)
		print("PRACTICE challenge plane=%s ticks=%d best=%d" % [loadout.plane, challenge_ticks,
				int(challenge_new_best)])
	if won:
		_player.visible = true
		effects.start(Vector2(boss.position.x, boss.position.y), 3.0)
	else:
		effects.start(_player_position(), 2.0)
		_player.visible = false
	_player.velocity = Vector2.ZERO
	_player.set_physics_process(false)
	if storm:
		# Nothing of the storm flies on behind the results: no lane, mark, bolt, pulse or gate.
		enemies.clear()
		gates.clear()
		boss.clear_pulses()
	print("PRACTICE %s boss=%s" % ["won" if won else "lost", boss.kind])
	if storm:
		print("STORM %s stage=%d loaner=%s gates=%d shields=%d" % ["won" if won else "lost", storm_stage,
				storm_loaner, storm_gates_total, storm_shields])
	practice_ended.emit(won)


## Why this gear or plane cannot be bought now, or "" when it can.
func why_not(id: String) -> String:
	if not is_hangar_open():
		return "closed"
	if Planes.TABLE.has(id):
		if career.owns(id):
			return "owned"
		if not Planes.is_open(id, career.best_level):
			return "locked"
	elif Catalog.MODULES.has(id):
		var barred := _module_barred(id)
		if barred != "":
			return barred
	else:
		if _visiting:
			return "closed"
		if id == Catalog.REPAIR:
			if lives >= Catalog.MAX_LIVES:
				return "full"
		elif loadout.is_full(id):
			return "full"
		var needs: String = Catalog.GEAR[id].get("needs", "")
		if needs != "" and loadout.step(needs) == 0:
			return "needs"
	return "short" if career.cr < Catalog.price(id) else ""


## Buys gear for this run, between two levels.
func buy_gear(id: String) -> bool:
	if not Catalog.GEAR.has(id) or why_not(id) != "":
		return false
	career.cr -= Catalog.price(id)
	if id == Catalog.REPAIR:
		lives += 1
		lives_changed.emit(lives)
	else:
		loadout.upgrade(id)
		_fit_jet()
		_park()
	_bought(id)
	return true


func _module_barred(id: String) -> String:
	if _visiting:
		return "closed"
	if level < Catalog.MODULE_OPENS_AFTER:
		return "early"
	if loadout.module != "":
		return "full" if loadout.module == id else "other"
	return "single" if loadout.is_single_stream() else ""


## Buys this run's weapon module (#74); a run takes only one.
func buy_module(id: String) -> bool:
	if not Catalog.MODULES.has(id) or why_not(id) != "":
		return false
	career.cr -= Catalog.price(id)
	loadout.module = id
	_fit_jet()
	_park()
	_bought(id)
	return true


## Buys a plane for good. Equipping it is a separate step.
func buy_plane(id: String) -> bool:
	if not Planes.TABLE.has(id) or why_not(id) != "":
		return false
	career.cr -= Catalog.price(id)
	career.owned.append(id)
	_bought(id)
	return true


## Equips a plane that is owned. Returns whether it changed.
func choose_plane(id: String) -> bool:
	if not is_hangar_open() or id == loadout.plane or not career.owns(id):
		return false
	loadout.plane = id
	career.selected = id
	career.save()
	_player.show_plane(id)
	print("RUN plane %s" % id)
	loadout_changed.emit(id)
	return true


## Shows plane `id` in the hangar, turned by `angle`. Nothing is equipped by it: the
## equipped plane is put back when the jet takes off.
func show_preview(id: String, angle: float) -> void:
	if not is_hangar_open():
		return
	_player.show_plane(id)
	_player.turn(angle)


## Leaves the hangar: for the next level, or for a new run after a visit.
func take_off() -> bool:
	if not is_hangar_open():
		return false
	if _visiting:
		_player.set_physics_process(true)
		restart()
	else:
		_begin_level(level + 1)
	return true


func _bought(id: String) -> void:
	receipt.spend(id, Catalog.price(id))
	career.save()
	print("RUN buy item=%s cost=%d cr=%d lives=%d" % [id, Catalog.price(id), career.cr, lives])
	loadout_changed.emit(id)


## Pays what was earned since the last time into the balance and saves.
func _bank() -> void:
	if practice:
		return
	var earned := score - _banked
	var added := mini(career.cr + earned, Career.MAX_CR) - career.cr
	receipt.open(career.cr)
	receipt.deposit(earned, added)
	career.cr += added
	_banked = score
	career.save()


func _build_shield() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.98
	ring.outer_radius = 1.08
	ring.rings = 24
	ring.ring_segments = 6
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.35, 0.75, 1.0, 0.55)
	ring.material = material
	_shield = MeshInstance3D.new()
	_shield.name = "Shield"
	_shield.mesh = ring
	# The torus lies flat; stand it up to face the camera.
	_shield.rotation.x = PI / 2.0
	_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shield.visible = false
	add_child(_shield)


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
	if not _spawning:
		return
	var waiting := enemies.alive_count()
	if storm:
		# A wave of the Storm Run is not over while one of its gates is in the air (#83): the
		# third launches last and needs about 3 s to reach the jet, and the boss call puts
		# every gate away. A gate leaves by itself within about 4 s, so this cannot hold it up.
		waiting += gates.flying_count()
	mission.update(delta, waiting)


func _on_twin_changed(active: bool) -> void:
	print("RUN twin %s" % ("on" if active else "off"))
	twin_changed.emit(active)


func _on_jet_rolled() -> void:
	print("RUN roll")
	jet_rolled.emit()


func _on_scout_requested(at: Vector2, sway: float, carrier: bool) -> void:
	if enemies.launch_scout(at, sway, carrier) == null:
		ships_skipped += 1


func _on_diver_requested(x: float) -> void:
	if enemies.launch_diver(x) == null:
		ships_skipped += 1


func _on_special_requested(kind: String, at: Vector2) -> void:
	var ship: Enemy
	match kind:
		"sniper":
			ship = enemies.launch_sniper(at)
		"weaver":
			ship = enemies.launch_weaver(at)
		"skimmer":
			ship = enemies.launch_skimmer(at)
		"beacon":
			ship = enemies.launch_beacon(at)
		"gate":
			if not gates.launch(at.x, at.y):
				ships_skipped += 1
			return
		_:
			ship = enemies.launch_scout(at, 0.0, false, kind)
	if ship == null:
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


func _on_wave_started(number: int) -> void:
	# The rescue (#70) rides on wave 2 of a level that has one.
	var rows := Levels.pods(level, wave_variant)
	if number == 2 and not rows.is_empty() and not practice:
		rescue.start(mission.waves[1], rows, Levels.pace(level))
	if storm:
		# Every wave counts its own gates, and one shield is on offer in each.
		gates.reset_wave()
		_storm_shield_given = false
		storm_gates_changed.emit(0, StormRun.GATES_PER_WAVE)
	_announce_stage()


func _on_boss_called() -> void:
	rescue.clear()
	gates.clear()
	if storm:
		# The wave is over: a Beacon bolt still in the air does not follow the jet into the boss.
		enemies.clear()
	if not practice:
		encounters.mark(level)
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
		var reach := ship.radius + loadout.shot_radius()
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
	var reach := Boss.RADIUS + loadout.shot_radius()
	for shot in guns.shots:
		if not shot.visible:
			continue
		if not sweep_hits(shot.from - boss.position_from, shot.at() - boss_at, reach):
			continue
		shot.visible = false
		if _hit_boss(loadout.boss_damage(), shot.at()):
			return


## A lance bolt flies on through every ship in its way. The boss stops it, and it
## counts there as one hit.
func _resolve_lance_hits() -> void:
	for lance in guns.lances:
		if not lance.visible:
			continue
		for ship in enemies.ships:
			if ship.is_alive() and sweep_hits(lance.from - ship.from, lance.at() - ship.at(),
					ship.radius + Guns.LANCE_RADIUS):
				_kill_ship(ship)
		if state != State.PLAYING or not boss.is_active():
			continue
		var boss_at := Vector2(boss.position.x, boss.position.y)
		if sweep_hits(lance.from - boss.position_from, lance.at() - boss_at, Boss.RADIUS + Guns.LANCE_RADIUS):
			lance.visible = false
			_hit_boss(loadout.boss_damage(), lance.at())


## Returns whether that hit ended the fight.
func _hit_boss(damage: int, where: Vector2) -> bool:
	var boss_at := Vector2(boss.position.x, boss.position.y)
	match boss.take_hit(damage, where.x):
		Boss.Hit.DAMAGE:
			effects.start(where, 0.35)
		Boss.Hit.DEFEATED:
			if storm and storm_stage < StormRun.STAGES:
				_start_storm_break(boss_at)
			elif challenge and not Levels.is_last(level):
				_start_break(boss_at)
			elif practice:
				_end_practice(true)
			elif Levels.is_last(level):
				_win(boss_at)
			else:
				_clear_level(boss_at)
			return true
	return false


## A missile is spent on the first ship or boss it touches.
func _resolve_missile_hits() -> void:
	for i in Missiles.POOL_SIZE:
		var missile := missiles.pool[i]
		if not missile.visible:
			continue
		for ship in enemies.ships:
			if ship.is_alive() and sweep_hits(missiles.from(i) - ship.from, missiles.at(i) - ship.at(),
					ship.radius + Missiles.RADIUS):
				missile.visible = false
				_kill_ship(ship)
				break
		if not missile.visible or state != State.PLAYING or not boss.is_active():
			continue
		var boss_at := Vector2(boss.position.x, boss.position.y)
		if sweep_hits(missiles.from(i) - boss.position_from, missiles.at(i) - boss_at, Boss.RADIUS + Missiles.RADIUS):
			missile.visible = false
			_hit_boss(Missiles.BOSS_DAMAGE, missiles.at(i))


## The last boss fell: the run is won.
func _win(boss_at: Vector2) -> void:
	var paid := _finish_fight(State.VICTORY, boss_at)
	print("RUN victory %s longest=%d" % [paid, chain.longest])
	victory.emit(score)
	score_changed.emit(score)


## A boss fell and there is a next level: the run goes on in the hangar.
func _clear_level(boss_at: Vector2) -> void:
	var paid := _finish_fight(State.HANGAR, boss_at)
	print("RUN level_clear level=%d %s" % [level, paid])
	level_cleared.emit(level)
	score_changed.emit(score)


## Stops the fight in `next` and pays the boss bonus. Returns the numbers for the log.
func _finish_fight(next: State, boss_at: Vector2) -> String:
	state = next
	_over_time = 0.0
	_protection = 0.0
	_player.visible = true
	var base := BOSS_SCORE * level
	var bonus := chain.scaled(base)
	var clean := 0 if _hit_this_level else Catalog.CLEAN_BONUS
	score += bonus + clean
	best_score = maxi(best_score, score)
	career.best_level = maxi(career.best_level, level)
	_bank()
	guns.set_twin_time(0.0)
	guns.stop_lance()
	effects.start(boss_at, 3.0)
	return "score=%d bonus=%d base=%d mult=%d clean=%d" % [score, bonus, base, chain.multiplier(), clean]


## The smoke is gone: the jet is parked, larger, and the player can choose.
func _open_hangar() -> void:
	_hangar_open = true
	clear_field()
	_player.set_physics_process(false)
	_park()
	print("RUN hangar level=%d cr=%d visit=%d" % [level, career.cr, int(_visiting)])
	hangar_opened.emit()


## Where the jet stands in the hangar.
func _park() -> void:
	if _visiting:
		_player.place(HANGAR_SPOT, HANGAR_SIZE)
	elif settings.story:
		_player.place(TOLD_SPOT, TOLD_SIZE)
	else:
		_player.place(BRIEFED_SPOT, BRIEFED_SIZE)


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
	var scout := ship as Scout
	if scout != null and scout.weapon != "" and crystals.drop_weapon(ship.at(), scout.weapon):
		print("RUN weapon dropped %s" % scout.weapon)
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
	for kind in crystals.collect_weapons(player_at, _player_radius):
		_use_weapon(kind)
	if rescue.collect(player_at, _player_radius) > 0:
		print("RUN pod rescued %d" % rescue.taken)
		pod_rescued.emit(rescue.taken)
	# A jet that was just hit or that rolls is immune; it takes nothing and spends nothing.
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
		_take_hit(ship.at(), HitMarks.SHIP)
		return
	if enemies.bolt_touches(player_at, _player_radius):
		_take_hit(enemies.hit_at, HitMarks.SHOT)
		return
	if boss.pulse_touches(player_at, _player_radius):
		_take_hit(boss.hit_at, HitMarks.PULSE)
	elif boss.body_touches(player_at, _player_radius):
		_take_hit(Vector2(boss.position.x, boss.position.y), HitMarks.BOSS)


## The lance starts its time; the EMP clears every hostile shot in the air, once.
func _use_weapon(kind: String) -> void:
	print("RUN weapon collected %s" % kind)
	if kind == Crystals.LANCE:
		guns.start_lance()
	else:
		enemies.clear_bolts()
		boss.clear_pulses()
		effects.start(_player_position(), 3.0)
	crystal_collected.emit()
	weapon_collected.emit(kind)


## The shield takes the hit if there is one: no life, chain and clean level are kept.
func _take_hit(from: Vector2, source: String) -> void:
	var shielded := loadout.step(Catalog.SHIELD) > 0
	struck.emit(from, source, shielded)
	if shielded:
		loadout.remove(Catalog.SHIELD)
		_protection = PROTECTION_TIME
		print("RUN shield lives=%d" % lives)
		return
	_lose_life()


func _lose_life() -> void:
	lives -= 1
	_hit_this_level = true
	var lost := chain.hit()
	print("PRACTICE hit lives=%d" % lives if practice else "RUN hit lives=%d chain_lost=%d" % [lives, lost])
	player_hit.emit(lives)
	lives_changed.emit(lives)
	_emit_chain()
	if lost > 0:
		chain_lost.emit(lost)
	if lives <= 0:
		if practice:
			_end_practice(false)
		else:
			_end_run()
		return
	_protection = PROTECTION_TIME


func _end_run() -> void:
	state = State.GAME_OVER
	_over_time = 0.0
	_protection = 0.0
	best_score = maxi(best_score, score)
	_bank()
	guns.set_twin_time(0.0)
	guns.stop_lance()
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
