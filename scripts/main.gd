extends Node3D
## Root of the game. Also starts the debug-only checks requested on the command line.
##
##     godot --path . -- --selftest          run the automated checks
##     godot --path . -- --shot              save a picture to user://shot.png
##     godot --path . -- --shot=C:/pic.png   save it somewhere else
##     godot --headless --path . -- --trace=C:/out.txt   play one mission and write what happened


func _ready() -> void:
	if not OS.is_debug_build():
		return
	for argument in OS.get_cmdline_user_args():
		if argument == "--selftest":
			_start_check("res://scripts/self_test.gd")
		elif argument == "--shot" or argument.begins_with("--shot="):
			_start_check("res://scripts/screenshot.gd")
		elif argument.begins_with("--trace="):
			_start_check("res://scripts/mission_trace.gd").start(argument.trim_prefix("--trace="))


func _start_check(script_path: String) -> Node:
	var script := load(script_path) as GDScript
	if script == null or not script.can_instantiate():
		push_error("Cannot run %s" % script_path)
		get_tree().quit(1)
		return null
	var check := Node.new()
	check.set_script(script)
	add_child(check)
	return check
