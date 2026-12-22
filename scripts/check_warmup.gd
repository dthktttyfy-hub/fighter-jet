class_name CheckWarmup
extends RefCounted
## Self-test check for the cold-load freeze (#32): every kind of material the game has
## made by the end of the run was already drawn at the start, so no shader is left to
## build in mid-air. self_test.gd is the runner; see check_sides.gd.

var _t: Node


func _init(runner: Node) -> void:
	_t = runner


func check() -> void:
	var lit := {}
	var cold := {}
	for material: Material in Warmup.materials_under(_t._main):
		var kind := Warmup.kind_of(material)
		if not Warmup.drawn_kinds.has(kind):
			cold[kind] = true
		var base := material as BaseMaterial3D
		if base != null and base.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
			lit[kind] = true
	_t._expect(cold.is_empty(), "every kind of material in flight was warmed up at the start (missed %s)" % [cold.keys()])
	_t._expect(lit.size() == 1,
			"one kind of lit material: every other one costs seconds of loading (%s)" % [lit.keys()])
