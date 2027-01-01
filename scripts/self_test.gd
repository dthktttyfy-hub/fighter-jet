extends Node
## Debug only: flies the real game scene with simulated input and checks the result.
##
## Prints one "SELFTEST ... -> PASS" line and exits with 0, or lists every failure
## and exits with 1. In a browser it only prints, because a page has no exit code
## (tools/web_check.cjs reads the line). Any engine or script error during the run
## also counts as a failure. The checks live in check_*.gd, one file per topic; this file
## has the start, their order, the helpers they share and the result. To add a check,
## write it in the file of its topic and call it from _run().

## A hang guard, not a check, in game seconds: most of a run goes at four times the real
## speed, so this is about 20 minutes. A run takes about 14 since the #66-#75 checks
## (12 before), and 3000 no longer covered it.
const TIMEOUT_SECONDS := 5000.0


## Counts engine and script errors, which would otherwise only reach the console.
class ErrorCounter:
	extends Logger

	var messages: PackedStringArray = []
	var _mutex := Mutex.new()

	func _log_error(
			_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_mutex.lock()
		messages.append("%s (%s:%d)" % [rationale if rationale else code, file, line])
		_mutex.unlock()


var _checks := 0
var _failures: PackedStringArray = []
var _finished := false
var _errors := ErrorCounter.new()

@onready var _main: Node3D = get_parent()
@onready var _camera: Camera3D = _main.get_node("Camera3D")
@onready var _player: Player = _main.get_node("Playfield/Player")
@onready var _bank_pivot: Node3D = _player.get_node("BankPivot")
@onready var _joystick: TouchJoystick = get_tree().get_first_node_in_group("touch_joystick")
@onready var _fire_button: FireButton = get_tree().get_first_node_in_group("fire_button")
@onready var _game: Game = _main.get_node("Game")
@onready var _hud: Hud = _main.get_node("Hud")


func _ready() -> void:
	OS.add_logger(_errors)
	get_tree().create_timer(TIMEOUT_SECONDS).timeout.connect(_on_timeout)
	_run()


func _run() -> void:
	# Let the main scene finish its own _ready() first.
	await get_tree().physics_frame
	# And the warm-up squares (#32) go, so that no count of nodes starts with them in it.
	for frame in Warmup.FRAMES + 2:
		await get_tree().process_frame
	var flight := CheckFlight.new(self)
	var touch := CheckTouch.new(self)
	var combat := CheckCombat.new(self)
	var mission := CheckMission.new(self)
	var boss := CheckBoss.new(self)
	# The flight checks need an empty sky; the combat checks place their own drones.
	touch.check_hint_at_start()
	_game.set_spawning(false)
	_game.restart()
	var only := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = argument.trim_prefix("--only=")
	if only in ["storm", "bosses", "gates"]:
		# A quick run of the Storm Run's own checks (#78 to #81) for whoever works on them,
		# of its two bosses alone (#80) or of its gates in a real wave alone (#82). The whole
		# run, and CI, always run the rest too.
		Engine.physics_ticks_per_second = 240
		Engine.time_scale = 4.0
		Engine.max_physics_steps_per_frame = 32
		await _storm_checks(only)
		_finish()
		return
	await flight.check_view()
	flight.check_player_setup()
	flight.check_exhaust_glow()
	flight.check_controls()
	await flight.check_movement()
	await flight.check_diagonal()
	await flight.check_bounds()
	await flight.check_banking()
	touch.check_layout()
	await touch.check_movement()
	await touch.check_precision()
	await touch.check_release_and_cancel()
	await touch.check_second_finger()
	await touch.check_zone_reach()
	combat.check_controls()
	await combat.check_firing()
	await combat.check_kills()
	await combat.check_escape()
	await combat.check_contact_and_protection()
	await combat.check_game_over_and_restart()
	await combat.check_touch_combat()
	await combat.check_drone_look()
	# The mission checks run the real waves and the boss, so they go four times
	# faster than real time. The engine hands the game a step of 4 x its length at
	# 4 x the rate, so the game still sees the usual 1/60 s steps, 60 to a game second.
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	# A browser without a graphics card draws about 10 pictures a second. With the usual
	# 8 steps per picture it could not reach the 240 steps a second asked for here.
	var usual_steps := Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 32
	for level in range(1, Levels.count() + 1):
		mission.check_data(level)
	boss.check_data()
	var sides := CheckSides.new(self)
	sides.check_data()
	await mission.check_row_gap_passable()
	await sides.check_edges()
	await sides.check_drawn_widths()
	await sides.check_levels_unarmed()
	var diver := CheckDiver.new(self)
	diver.check_data()
	diver.check_plan()
	await diver.check_phases()
	await diver.check_lock_and_dive()
	await diver.check_sides()
	await diver.check_shots()
	await diver.check_lock_after_game_over()
	await diver.check_pool()
	await diver.check_cleanup()
	var chain := CheckChain.new(self)
	chain.check_data()
	await chain.check_points()
	await chain.check_mixed()
	await chain.check_not_counted()
	await chain.check_same_tick()
	await chain.check_boss_bonus()
	await chain.check_game_over_and_restart()
	await chain.check_readout()
	var sound := CheckSound.new(self)
	sound.check_files()
	await sound.check_first_input()
	await sound.check_events()
	await sound.check_voices()
	await sound.check_hidden_and_mute()
	await sound.check_mute_button()
	await sound.check_layout()
	var build := CheckBuildInfo.new(self)
	build.check_parsing()
	await build.check_shown()
	await build.check_layout()
	await mission.check_flow()
	await mission.check_restart_during_breather()
	await mission.check_crystal_reaches_boss()
	await boss.check_skip_clears_boss()
	await combat.check_crystal()
	await boss.check_cycle()
	await boss.check_hits_and_pulses()
	await boss.check_outcomes()
	await boss.check_repeated_runs()
	var roll := CheckRoll.new(self)
	roll.check_controls()
	await roll.check_turn()
	await roll.check_safety()
	await roll.check_refused()
	await roll.check_button()
	var hangar := CheckHangar.new(self)
	hangar.check_data()
	hangar.check_layout()
	await hangar.check_gear_and_planes()
	await hangar.check_buying()
	hangar.check_save()
	await hangar.check_combat()
	await hangar.check_controls()
	var compare := CheckCompare.new(self)
	await compare.check_numbers()
	await compare.check_preview()
	var kestrel := CheckKestrel.new(self)
	kestrel.check_bursts()
	await kestrel.check_pool()
	await kestrel.check_page()
	var receipt := CheckReceipt.new(self)
	await receipt.check_stop()
	await receipt.check_rows()
	await receipt.check_screen()
	var options := CheckOptions.new(self)
	await options.check_curve()
	options.check_saved()
	await options.check_screen()
	var rollback := CheckRollback.new(self)
	rollback.check_files()
	rollback.check_old_build_between()
	rollback.check_earlier_shape()
	rollback.check_damaged()
	rollback.check_interrupted()
	await rollback.check_purchase()
	rollback.check_settings()
	var pickups := CheckPickups.new(self)
	await pickups.check_badges()
	await pickups.check_marks()
	var rescue := CheckRescue.new(self)
	rescue.check_data()
	await rescue.check_routes()
	await rescue.check_rules()
	var show := CheckBossShow.new(self)
	await show.check_entrance()
	await show.check_timing()
	await show.check_wreck()
	await show.check_interrupted()
	await show.check_choice()
	var story := CheckStory.new(self)
	story.check_words()
	await story.check_beats()
	await story.check_room()
	await story.check_defeat()
	await story.check_timing()
	await story.check_choice()
	var modules := CheckModules.new(self)
	modules.check_layout()
	await modules.check_offer()
	await modules.check_buying()
	await modules.check_width()
	await modules.check_others()
	await modules.check_switch()
	await modules.check_keys()
	var challenge := CheckChallenge.new(self)
	challenge.check_record()
	await challenge.check_locked()
	await challenge.check_victories()
	await challenge.check_defeat()
	var levels := CheckLevels.new(self)
	levels.check_data()
	await levels.check_fans()
	await levels.check_bonus()
	var variety := CheckVariety.new(self)
	variety.check_data()
	await variety.check_sniper()
	await variety.check_weaver()
	await variety.check_boss_windows()
	await variety.check_boss_threat()
	await variety.check_boss_exits()
	await variety.check_lance()
	await variety.check_emp()
	var next := CheckNext.new(self)
	await next.check_layouts()
	await next.check_pause()
	await next.check_card()
	await next.check_landscape()
	next.check_encounters()
	await next.check_practice()
	await levels.check_whole_run(false)
	await levels.check_whole_run(true)
	await _storm_checks()
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = usual_steps
	flight.check_clouds()
	CheckWarmup.new(self).check()
	_finish()


## The Storm Run's checks (#78 to #81), in the order they build on each other. `only` is
## "bosses" for just the checks of its two bosses (`--only=bosses`), "gates" for just its
## gates in a real wave (`--only=gates`) and "" for all of them.
func _storm_checks(only := "") -> void:
	if only == "gates":
		await CheckStorm.new(self).check_natural_gates()
		return
	if only != "bosses":
		await _storm_checks_before_bosses()
	var bosses := CheckStormBosses.new(self)
	bosses.check_setup()
	await bosses.check_cues()
	await bosses.check_breakwater()
	await bosses.check_lane_heights()
	await bosses.check_tempest()
	await bosses.check_dodge()
	await bosses.check_threat()
	await bosses.check_defeat()
	await bosses.check_lost()
	await bosses.check_records()


## The Storm Run's menu, gates, loaners and foes, before its bosses.
func _storm_checks_before_bosses() -> void:
	var storm := CheckStorm.new(self)
	storm.check_data()
	await storm.check_menu()
	await storm.check_gates()
	await storm.check_skip()
	await storm.check_natural_gates()
	await storm.check_pause()
	await storm.check_outcomes()
	await storm.check_saves()
	await storm.check_repeats()
	var loaners := CheckLoaners.new(self)
	await loaners.check_data()
	await loaners.check_speed()
	await loaners.check_shots()
	await loaners.check_damage()
	await loaners.check_weapons()
	await loaners.check_retry()
	await loaners.check_return()
	await loaners.check_models()
	var foes := CheckStormFoes.new(self)
	await foes.check_skimmer()
	await foes.check_skimmer_escape()
	await foes.check_beacon()
	await foes.check_beacon_kill()
	await foes.check_cleanup()
	await foes.check_flow()
	await foes.check_look()


func _player_radius_for_tests() -> float:
	return (_player.get_node("CollisionShape3D").shape as SphereShape3D).radius


func _connection_count() -> int:
	return _game.mission.scout_requested.get_connections().size() \
			+ _game.mission.diver_requested.get_connections().size() \
			+ _game.mission.wave_started.get_connections().size() \
			+ _game.mission.breather_started.get_connections().size() \
			+ _game.mission.boss_called.get_connections().size() \
			+ _game.boss.phase_changed.get_connections().size() \
			+ _game.stage_changed.get_connections().size() \
			+ _game.twin_changed.get_connections().size() \
			+ _game.victory.get_connections().size()


## Beats the boss of the level that is flown with one last shot.
func _fell_boss() -> void:
	_game.skip_to_wave(4)
	_player.position = Vector3(-4.6, 5.0, 0.0)  # beside the fan
	# Not every boss leaves this spot alone, and this helper is about what a kill pays.
	_game._protection = 60.0
	await _ticks(1)
	await _until_phase(Boss.Phase.EXPOSED)
	var boss := _game.boss
	boss.health = 1
	_game.guns.fire_shot(Vector2(boss.position.x, boss.position.y - 0.9), false)
	await _ticks(2)


## Clears `level` of a fresh run, or the level that is flown when 0, after `hits`
## hits, and waits until the hangar takes choices.
func _open_hangar(level: int, hits := 0) -> void:
	if level > 0:
		await _reset_run()
		_game.skip_to_level(level)
	for hit in hits:
		_game.enemies.launch_scout(_player_position())
		await _ticks(2)
		_game._protection = 0.0
	await _fell_boss()
	await _ticks(int((Game.HANGAR_DELAY + Hangar.OPEN_LOCK) * 60.0) + 10)  # past the press locks too
	await _settle()


## Starts a fresh run and calls the boss of a level at once.
func _start_boss(lives: int, level := 1) -> void:
	await _reset_run()
	_game.skip_to_level(level)
	_game.lives = lives
	_game.skip_to_wave(4)
	await _ticks(1)


func _until_phase(phase: Boss.Phase, limit := 1200) -> void:
	var ticks := 0
	while _game.boss.phase != phase and ticks < limit:
		await _ticks(1)
		ticks += 1


## A short key press, as a person makes it: an engine press reaches the game on
## the next physics tick, so hold it for a few.
func _tap_action(action: String) -> void:
	Input.action_press(action)
	await _ticks(3)
	Input.action_release(action)
	await _ticks(1)


## A key press for a screen that reads keys once a picture (the menus and the result
## panels): down for a few ticks and through two pictures, so that it is seen however
## slow the pictures come. A browser on a slow phone draws few of them, each after up
## to 32 ticks, and a key pressed and let go inside one is never seen (#82).
func _tap_key(action: String) -> void:
	Input.action_press(action)
	await _ticks(3)
	await _settle()
	Input.action_release(action)
	await _ticks(1)


## Ends the current run through real collisions.
func _lose_all_lives() -> void:
	while _game.state == Game.State.PLAYING:
		while _game.is_protected():
			await _ticks(1)
		_game.enemies.launch_scout(_player_position() + Vector2(0.0, 1.0))
		await _ticks(5)


func _expect_fresh_run(how: String) -> void:
	_expect(_game.score == 0 and _game.lives == Game.START_LIVES and _game.kills == 0,
			"%s starts a fresh run (score %d, lives %d)" % [how, _game.score, _game.lives])
	_expect(_game.enemies.alive().is_empty(), "%s clears the drones" % how)
	_expect(_player.visible and _player_position().is_equal_approx(Vector2(0.0, -6.0)),
			"%s brings the jet back home" % how)
	_expect(not _hud.is_game_over_shown(), "%s hides the game-over panel" % how)
	_expect(_hud.score_text() == "RUN CR 0" and _hud.lives_text() == "LIVES 3",
			"%s resets the score and lives display" % how)
	_expect(_game.crystals.active().is_empty() and not _game.guns.twin_active(),
			"%s clears crystals and twin shots" % how)
	_expect(_game.mission.phase == Mission.Phase.OPENING and _game.mission.wave == 0,
			"%s goes back to the start of wave 1" % how)
	_expect(not _game.boss.is_active() and _game.boss.active_pulses().is_empty()
			and not _hud.is_boss_bar_shown() and _hud.stage_text() == "GET READY",
			"%s puts the boss and its warning away (stage %s)" % [how, _hud.stage_text()])
	_expect(_game.level == 1 and _hud.level_text() == "LEVEL 1" and _game.loadout.plane == Planes.NIGHTHAWK
			and Catalog.ids().all(func(id: String) -> bool: return _game.loadout.step(id) == 0),
			"%s goes back to level 1 and the Nighthawk without gear" % how)


## A fresh run with no drones, no shots and no input held.
func _reset_run() -> void:
	_release_all()
	Input.action_release("fire")
	Input.action_release("restart")
	Input.action_release("roll")
	_joystick.release()
	_fire_button.release()
	_game.career = Career.new()  # nothing bought or owned, and nothing on disk
	_game.encounters = Encounters.new()
	_game.challenge_times = ChallengeTimes.new()
	_game.attempts.clear()
	_game.set_spawning(false)
	_game.restart()
	await _ticks(1)


func _reset_player() -> void:
	_release_all()
	_joystick.release()
	_player.place(Vector3.ZERO)
	await _ticks(1)


func _release_all() -> void:
	for action: String in CheckFlight.DIRECTIONS:
		Input.action_release(action)


## Delivers a screen touch event exactly as a finger would, at `position` in view
## units. Fingers report window pixels, which the window scales to the 720x1280 view.
func _touch_event(index: int, position: Vector2, pressed: bool, canceled := false) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = index
	touch.position = _to_window(position)
	touch.pressed = pressed
	touch.canceled = canceled
	Input.parse_input_event(touch)


## Delivers a finger drag with the same index as an earlier touch.
func _drag_event(index: int, position: Vector2) -> void:
	var drag := InputEventScreenDrag.new()
	drag.index = index
	drag.position = _to_window(position)
	Input.parse_input_event(drag)


## Window pixels for a point in view units, whatever the window size.
func _to_window(view_position: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * view_position


## A thumb that steers: it lands on the stick's home and slides to `at` (view
## units), the way a player steers. Landing alone never moves the jet (#57).
## Await _settle() after it, as after _touch_event().
func _stick_press(index: int, at: Vector2) -> void:
	_touch_event(index, _joystick.base_centre(), true)
	await _settle()
	_drag_event(index, at)


## Lets the engine deliver the events parsed just now.
func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame


func _player_position() -> Vector2:
	return Vector2(_player.position.x, _player.position.y)


func _ticks(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame


func _expect(passed: bool, label: String) -> void:
	_checks += 1
	if not passed:
		_failures.append(label)


func _on_timeout() -> void:
	_failures.append("timed out after %d seconds" % TIMEOUT_SECONDS)
	_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	OS.remove_logger(_errors)
	for message in _errors.messages:
		_failures.append("error logged: %s" % message)
	for failure in _failures:
		print("  FAIL: %s" % failure)
	print("SELFTEST %d checks, %d failed -> %s" % [
			_checks, _failures.size(), "FAIL" if _failures else "PASS"])
	# Quitting in a browser only shuts the engine down, which prints its own messages.
	if not OS.has_feature("web"):
		# The audio server lets go of a stopped voice on its next mix; give it that before quitting.
		_main.get_node("SoundFx").stop_all()
		await get_tree().create_timer(0.2, true, false, true).timeout
		get_tree().quit(1 if _failures else 0)
