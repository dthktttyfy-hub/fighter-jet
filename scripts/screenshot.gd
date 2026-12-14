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
## to break up. Optional "--game-over": the end-of-run panel.
func _stage_combat() -> void:
	var args := OS.get_cmdline_user_args()
	var game := get_parent().get_node_or_null("Game") as Game
	if game == null:
		return
	if args.has("--combat"):
		game.set_spawning(false)
		game.clear_field()
		for at in COMBAT_DRONES:
			game.spawn_drone(at)
		Input.action_press("fire")
		await get_tree().create_timer(0.25).timeout
	elif args.has("--game-over"):
		game.set_spawning(false)
		game.clear_field()
		game.lives = 1
		var player := get_parent().get_node("Playfield/Player") as Node3D
		game.spawn_drone(Vector2(player.position.x, player.position.y + 0.5))
		await get_tree().create_timer(Game.RESTART_LOCKOUT + 0.3).timeout
