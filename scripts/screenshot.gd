extends Node
## Debug only: saves one rendered frame, then exits. Needs a real window.

const DEFAULT_PATH := "user://shot.png"
## Long enough for the cloud textures, which are generated in the background.
const SETTLE_SECONDS := 1.5
## How long a "--hold" action is held before the picture is taken. Short enough
## that the jet is still crossing the screen, long enough for the bank to settle.
const HOLD_SECONDS := 0.4
## Fixed drone positions for "--combat", so pictures compare between changes.
const COMBAT_DRONES: Array[Vector2] = [
	Vector2(-3.2, 6.5), Vector2(2.8, 4.0), Vector2(0.0, 1.5), Vector2(-1.5, 9.0)]


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("SHOT needs a window; run it without --headless")
		get_tree().quit(1)
		return
	await get_tree().create_timer(SETTLE_SECONDS).timeout
	# Optional "--hold=move_left": hold that action for a moment first, so a
	# banked jet can be captured.
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--hold="):
			Input.action_press(argument.trim_prefix("--hold="))
			await get_tree().create_timer(HOLD_SECONDS).timeout
	await _stage_combat()
	await RenderingServer.frame_post_draw
	var path := _requested_path()
	var error := get_viewport().get_texture().get_image().save_png(path)
	if error != OK:
		printerr("SHOT could not save %s (%s)" % [path, error_string(error)])
		get_tree().quit(1)
		return
	print("SHOT saved %s" % ProjectSettings.globalize_path(path))
	get_tree().quit(0)


func _requested_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shot="):
			return argument.trim_prefix("--shot=")
	return DEFAULT_PATH


## Optional "--combat": a fixed fight, with the guns firing and one drone about
## to break up. Optional "--game-over": the end-of-run panel. Mission pictures:
## "--wave=1|2|3" (a wave a moment after it appears), "--diver-aim", "--diver-lock",
## "--diver-dive" (a Diver in that phase, aimed at the jet), "--chain=4|10|25" (that many
## kills in a row) and "--chain-lost" (12, then a hit), "--crystal" (a marked carrier
## and a crystal), "--twin" (twin shots firing), "--boss-warning", "--boss-open"
## and "--victory" (always the last level). "--boss-enter" (the boss half unfolded),
## "--boss-wreck" (going dark after the last hit). "--hangar" (after the boss of the level),
## "--roll" (leaning into a barrel roll), "--hangar-ready" (some gear bought),
## "--hangar-planes" (the planes tab), "--hangar-modules" (the weapon modules, after
## "--level=2"), "--visit" (the hangar before a run) and "--storm-menu" (the Storm Run's choice).
## "--pickups" (the three badges) and "--hit" (a shield breaking; "--ahead" for a ram from straight
## ahead), with "--bold" for bold symbols, "--victory --ribbon" (with the rescue ribbon), "--rescue" (a pod in its gap), "--card" (the next boss's diagram), "--pause", "--practice", "--practice-over",
## "--challenge" (the list with the challenge open), "--challenge-over" (its panel after
## a full clear) and
## "--landmark" (the level's landmark, with no ships).
## Before any of them: "--level=2" starts that level, "--plane=sr71" changes the
## jet, "--gear=rack,homing" fits gear, "--cr=2000" sets the balance, and "--muted" turns the sound off. The jet gets many
## lives so the picture is not cut short.
func _stage_combat() -> void:
	var args := OS.get_cmdline_user_args()
	var game := get_parent().get_node_or_null("Game") as Game
	if game == null:
		return
	if args.has("--muted"):
		get_parent().get_node("SoundFx").set_muted(true)
	_fit_out(game)
	if args.has("--combat"):
		game.set_spawning(false)
		game.clear_field()
		for at in COMBAT_DRONES:
			game.enemies.launch_scout(at)
		Input.action_press("fire")
		await get_tree().create_timer(0.25).timeout
	elif args.has("--game-over"):
		game.set_spawning(false)
		game.clear_field()
		game.lives = 1
		var player := get_parent().get_node("Playfield/Player") as Node3D
		game.enemies.launch_scout(Vector2(player.position.x, player.position.y + 0.5))
		await get_tree().create_timer(Game.RESTART_LOCKOUT + 0.3).timeout
	elif args.has("--wave=1") or args.has("--wave=2") or args.has("--wave=3"):
		var number := 1 if args.has("--wave=1") else (2 if args.has("--wave=2") else 3)
		game.lives = 1000
		game.skip_to_wave(number)
		await get_tree().create_timer(1.1).timeout
	elif args.has("--diver-aim") or args.has("--diver-lock") or args.has("--diver-dive"):
		game.set_spawning(false)
		game.clear_field()
		game.lives = 1000
		var jet := get_parent().get_node("Playfield/Player") as Node3D
		jet.position = Vector3(-1.5, -5.0, 0.0)
		var diver := game.enemies.launch_diver(2.0)
		var wanted := Diver.Phase.AIM if args.has("--diver-aim") \
				else (Diver.Phase.LOCK if args.has("--diver-lock") else Diver.Phase.DIVE)
		await _until(func() -> bool: return diver.phase == wanted)
		await get_tree().create_timer(0.3 if wanted == Diver.Phase.DIVE else 0.1).timeout
	elif args.has("--chain=4") or args.has("--chain=10") or args.has("--chain=25") or args.has("--chain-lost"):
		game.set_spawning(false)
		game.clear_field()
		game.lives = 1000
		var kills := 25 if args.has("--chain=25") else (10 if args.has("--chain=10") else 4)
		kills = 12 if args.has("--chain-lost") else kills
		for number in kills:
			var target := game.enemies.launch_scout(Vector2(-3.0 + 0.5 * (number % 13), 3.0))
			game.guns.fire_shot(target.at(), false)
			await get_tree().physics_frame
			await get_tree().physics_frame
		for at in COMBAT_DRONES:
			game.enemies.launch_scout(at)
		if args.has("--chain-lost"):
			var jet := get_parent().get_node("Playfield/Player") as Node3D
			game.enemies.launch_scout(Vector2(jet.position.x, jet.position.y + 0.3))
		await get_tree().create_timer(0.15).timeout
	elif args.has("--crystal"):
		game.set_spawning(false)
		game.clear_field()
		game.enemies.launch_scout(Vector2(-2.5, 5.0), 0.0, true)
		game.enemies.launch_scout(Vector2(2.0, 6.0))
		game.enemies.launch_scout(Vector2(0.0, 8.5), 0.0, true)
		await get_tree().create_timer(0.1).timeout
	elif args.has("--pickups") or args.has("--hit"):
		game.set_spawning(false)
		game.clear_field()
		game.lives = 1000
		if args.has("--bold"):
			game.settings.choose("bold_symbols", true)
		var jet := get_parent().get_node("Playfield/Player") as Node3D
		var at := Vector2(jet.position.x, jet.position.y)
		if args.has("--pickups"):
			game.crystals.drop(at + Vector2(-2.6, 4.0))
			game.crystals.drop_weapon(at + Vector2(0.0, 4.0), Crystals.LANCE)
			game.crystals.drop_weapon(at + Vector2(2.6, 4.0), Crystals.EMP)
			await get_tree().create_timer(0.2).timeout
		else:
			game.loadout.upgrade(Catalog.SHIELD)
			game.enemies.launch_scout(at + (Vector2(0.0, 0.3) if args.has("--ahead") else Vector2(0.5, 0.2)))
			await get_tree().create_timer(0.15).timeout
	elif args.has("--rescue"):
		game.lives = 1000
		game.skip_to_level(2)
		game.skip_to_wave(2)
		await get_tree().create_timer(1.0).timeout
	elif args.has("--twin"):
		game.set_spawning(false)
		game.clear_field()
		game.lives = 1000
		game.guns.start_twin()
		Input.action_press("fire")
		await get_tree().create_timer(0.4).timeout
	elif args.has("--boss-warning"):
		game.lives = 1000
		game.skip_to_wave(4)
		await _until(func() -> bool: return game.boss.phase == Boss.Phase.WARNING \
				and game.boss.phase_time() > 0.7)
	elif args.has("--boss-open"):
		game.lives = 1000
		game.skip_to_wave(4)
		await _until(func() -> bool: return game.boss.phase == Boss.Phase.EXPOSED \
				and game.boss.phase_time() > 0.4)
	elif args.has("--boss-enter"):
		game.lives = 1000
		game.skip_to_wave(4)
		await _until(func() -> bool: return game.boss.phase == Boss.Phase.ENTER \
				and game.boss.phase_time() > Boss.ENTER_TIME * 0.76)
	elif args.has("--boss-wreck"):
		await _beat_boss(game)
		await _until(func() -> bool: return game.boss.phase_time() > 0.45)
	elif args.has("--victory"):
		game.skip_to_level(Levels.count())
		game.rescue.rescued = args.has("--ribbon")
		await _beat_boss(game)
		await get_tree().create_timer(Game.RESTART_LOCKOUT + 0.3).timeout
	elif args.has("--hangar") or args.has("--hangar-ready") or args.has("--hangar-planes") \
			or args.has("--hangar-modules"):
		await _beat_boss(game)
		await _until(game.is_hangar_open)
		var menu := get_parent().get_node("Hangar/Menu") as Hangar
		await get_tree().create_timer(0.5).timeout
		if args.has("--hangar-ready"):
			for id in ["cannon", "rack", "shield"]:
				game.buy_gear(id)
		if args.has("--hangar-planes"):
			menu.tab = Hangar.TAB_PLANES
			menu.focus = Planes.RAPTOR
		if args.has("--hangar-modules"):
			menu.modules_open = true
			menu.focus = Catalog.SPREAD
		await get_tree().create_timer(0.2).timeout
	elif args.has("--card"):
		await _beat_boss(game)
		await _until(game.is_hangar_open)
		(get_parent().get_node("Hangar/Menu") as Hangar).expanded = true
		await get_tree().create_timer(0.3).timeout
	elif args.has("--pause"):
		game.lives = 1000
		game.skip_to_wave(2)
		await get_tree().create_timer(2.0).timeout
		(get_parent().get_node("Overlay/Pause") as PauseScreen).pause()
		await get_tree().create_timer(0.3).timeout
	elif args.has("--practice") or args.has("--practice-over"):
		game.encounters.mark(1)
		game.encounters.mark(2)
		game.open_practice_menu()
		if args.has("--practice-over"):
			game.start_practice(2)
			await get_tree().create_timer(1.0).timeout
			game.boss.health = 1
			await _until(func() -> bool: return game.boss.phase == Boss.Phase.EXPOSED)
			game.boss.health = 1
			var jet := get_parent().get_node("Playfield/Player") as Node3D
			jet.position.x = game.boss.position.x
			Input.action_press("fire")
			await _until(func() -> bool: return game.state != Game.State.PLAYING)
			Input.action_release("fire")
		await get_tree().create_timer(0.8).timeout
	elif args.has("--challenge") or args.has("--challenge-over"):
		game.career.best_level = Levels.count()
		game.challenge_times.record(game.career.selected, 9000)
		game.open_practice_menu()
		if args.has("--challenge-over"):
			game.start_challenge()
			game.challenge_ticks = 7400  # as if four bosses were already down
			game.skip_to_level(Levels.count())
			game.skip_to_wave(game.mission.waves.size() + 1)
			await _until(func() -> bool: return game.boss.phase == Boss.Phase.EXPOSED)
			game.boss.health = 1
			var jet := get_parent().get_node("Playfield/Player") as Node3D
			jet.position.x = game.boss.position.x
			Input.action_press("fire")
			await _until(func() -> bool: return game.state != Game.State.PLAYING)
			Input.action_release("fire")
		await get_tree().create_timer(0.8).timeout
	elif args.has("--landmark"):
		game.set_spawning(false)
		game.clear_field()
		game.mission.wave = 3
		await get_tree().create_timer(10.0).timeout
	elif args.has("--visit"):
		game.visit_hangar()
		await get_tree().create_timer(0.5).timeout
	elif args.has("--storm-menu"):
		game.open_storm_menu()
		await get_tree().create_timer(0.3).timeout
	elif args.has("--roll"):
		game.set_spawning(false)
		game.clear_field()
		for at in COMBAT_DRONES:
			game.enemies.launch_scout(at)
		Input.action_press("move_right")
		Input.action_press("roll")
		await get_tree().create_timer(Player.ROLL_TIME * 0.25).timeout


## The level, plane, gear and balance asked for on the command line.
func _fit_out(game: Game) -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--plane="):
			game.loadout.plane = argument.trim_prefix("--plane=")
			game.career.owned.append(game.loadout.plane)
		elif argument.begins_with("--gear="):
			for id in argument.trim_prefix("--gear=").split(","):
				game.loadout.upgrade(id)
		elif argument.begins_with("--cr="):
			game.career.cr = int(argument.trim_prefix("--cr="))
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--level="):
			game.level = int(argument.trim_prefix("--level="))
	game.skip_to_level(game.level)


## Shoots the boss of the level down from right under it.
func _beat_boss(game: Game) -> void:
	game.lives = 1000
	game.skip_to_wave(Levels.waves(game.level).size() + 1)
	await _until(func() -> bool: return game.boss.phase == Boss.Phase.EXPOSED)
	game.boss.health = 1
	var player := get_parent().get_node("Playfield/Player") as Node3D
	player.position.x = game.boss.position.x
	Input.action_press("fire")
	await _until(func() -> bool: return game.state != Game.State.PLAYING)
	Input.action_release("fire")
	game.lives = Game.START_LIVES
	game.lives_changed.emit(game.lives)


## Waits for `done` to be true, up to 30 seconds.
func _until(done: Callable) -> void:
	var waited := 0.0
	while not done.call() and waited < 30.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
