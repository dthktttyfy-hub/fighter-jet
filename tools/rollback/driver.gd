extends SceneTree
## Plays the real game scene for tools/check_rollback.py (#72). It is run with --script
## from a project folder of either build, v2.19 or this one, so it uses only what both
## have: the main scene, Game, the hangar calls and AutoPilot. It never knows which
## build it is in; the script prints what the career holds, and the checker judges.
##
##   godot --headless --path <project> --script tools/rollback/driver.gd -- --mode=where
##   ... -- --mode=hangar --steps=buy:kestrel,choose:kestrel
##   ... -- --mode=play --seconds=30
##   ... -- --mode=state
##
## The game reads and writes user://career.json as for a player, so the checker points
## the user folder at an empty temporary one (APPDATA, XDG_DATA_HOME) before it starts this.
## Lines for the checker start with ROLLBACK.

const MAIN := "res://scenes/main.tscn"
## Give up waiting for a death after this many seconds of play.
const LONGEST_DEATH := 120.0

var _options := {}
var _game: Game
var _player: Player


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		var parts := argument.trim_prefix("--").split("=", true, 1)
		_options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var mode: String = _options.get("mode", "")
	if mode == "where":
		print("ROLLBACK where %s" % ProjectSettings.globalize_path("user://"))
		quit(0)
		return
	_run(mode)


func _run(mode: String) -> void:
	var main: Node = (load(MAIN) as PackedScene).instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	_player = main.get_node("Playfield/Player")
	await physics_frame
	for frame in 30:
		await process_frame
	_report("loaded")
	if mode == "hangar":
		await _hangar(str(_options.get("steps", "")))
	elif mode == "play":
		await _play(float(_options.get("seconds", "20")))
	elif mode != "state":
		print("ROLLBACK error unknown mode %s" % mode)
		quit(2)
		return
	_report("done")
	quit(0)


## One visit to the hangar at the start of a run, as a player makes it: `steps` is a list
## of buy:<plane> and choose:<plane>, and each says whether it worked.
func _hangar(steps: String) -> void:
	_game.restart()
	await physics_frame
	var visited := _game.visit_hangar()
	print("ROLLBACK step visit ok=%s" % visited)
	await physics_frame
	for step in steps.split(",", false):
		var parts := step.split(":")
		var worked := false
		if parts[0] == "buy":
			worked = _game.buy_plane(parts[1])
		elif parts[0] == "choose":
			worked = _game.choose_plane(parts[1])
		print("ROLLBACK step %s ok=%s" % [step, worked])
		await physics_frame
	_game.take_off()
	await physics_frame


## A run flown by AutoPilot with the guns firing, then left to be hit until it ends, so
## that the game banks what it earned and saves, as it does after a death.
func _play(seconds: float) -> void:
	_game.restart()
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	var pilot := AutoPilot.new(_game, _player)
	Input.action_press("fire")
	var ticks := 0
	while ticks < int(seconds * Engine.physics_ticks_per_second) and not _game.is_over():
		if _game.state == Game.State.PLAYING:
			pilot.fly(pilot.best_target())
		await physics_frame
		ticks += 1
	print("ROLLBACK step flew score=%d lives=%d over=%s" % [_game.score, _game.lives, _game.is_over()])
	# Let the jet be hit, as a player's last life goes.
	var waited := 0
	while not _game.is_over() and waited < int(LONGEST_DEATH * Engine.physics_ticks_per_second):
		await physics_frame
		waited += 1
	var forced := not _game.is_over()
	if forced:
		_game._end_run()
	Input.action_release("fire")
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	await physics_frame
	print("ROLLBACK step ended score=%d forced=%s" % [_game.score, forced])


func _report(label: String) -> void:
	var career := _game.career
	print("ROLLBACK state %s cr=%d owned=%s selected=%s best=%d score=%d notice=%s" % [label, career.cr,
			",".join(career.owned), career.selected, career.best_level, _game.score, career.notice])
