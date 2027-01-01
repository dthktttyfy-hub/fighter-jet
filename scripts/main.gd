extends Node3D
## Root of the game. Also starts the debug-only checks requested on the command line.
##
##     godot --path . -- --selftest          run the automated checks
##     godot --path . -- --selftest --only=storm
##                                           only the Storm Run checks (a few minutes)
##     godot --path . -- --selftest --only=bosses
##                                           only the Storm Run's two boss checks
##     godot --path . -- --selftest --only=gates
##                                           only the Storm Run's gates in a real wave
##     godot --path . -- --shot              save a picture to user://shot.png
##     godot --path . -- --shot=C:/pic.png   save it somewhere else


func _ready() -> void:
	# In every build, so the browser checks can compare it with build.json.
	print(BuildInfo.load_from().log_line())
	# Every child is ready by now, so every pool and its materials exist (#32).
	var game := get_node("Game") as Game
	var stick := get_tree().get_first_node_in_group("touch_joystick") as TouchJoystick
	stick.fine = game.settings.fine
	game.settings.changed.connect(func() -> void: stick.fine = game.settings.fine)
	var warmup := Warmup.new()
	add_child(warmup)
	warmup.start(self)
	if not OS.is_debug_build():
		return
	for argument in OS.get_cmdline_user_args():
		if argument == "--selftest":
			_start_check("res://scripts/self_test.gd")
		elif argument == "--shot" or argument.begins_with("--shot="):
			_start_check("res://scripts/screenshot.gd")


func _start_check(script_path: String) -> void:
	var script := load(script_path) as GDScript
	if script == null or not script.can_instantiate():
		push_error("Cannot run %s" % script_path)
		get_tree().quit(1)
		return
	var check := Node.new()
	check.set_script(script)
	add_child(check)
