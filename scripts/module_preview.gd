class_name ModulePreview
extends RefCounted
## The picture of a weapon module before it is bought (#74): where this jet's bolts
## would go, beside where they go now. Both come from Guns.muzzle_at() and
## Guns.drift_of(), the same sums the guns use.

## Units of flight the picture shows ahead of the guns.
const RANGE := 5.8
const PIXELS_PER_UNIT := 40.0
const NOW := Color(0.5, 0.57, 0.68, 0.8)
const NEW := Color(1.0, 0.8, 0.2)


## One line per gun, as [start, end] in units from the jet's middle. A single-stream
## loadout has nothing to move, so a module leaves its lines as they are.
static func paths(loadout: Loadout, module: String) -> Array[PackedVector2Array]:
	var guns: Array = Guns.BURST_VOLLEYS[0] if loadout.is_burst() else Guns.MUZZLE_STEPS[loadout.gun_step()]
	var moved := "" if loadout.is_single_stream() else module
	var found: Array[PackedVector2Array] = []
	for muzzle: Vector2 in guns:
		var from := Guns.muzzle_at(muzzle, moved)
		var drift := Guns.drift_of(muzzle, moved)
		found.append(PackedVector2Array([from, from + Vector2(drift * RANGE / Guns.SHOT_SPEED, RANGE)]))
	return found


## Draws into the space above `base`, the middle of the jet on screen.
static func draw(canvas: CanvasItem, base: Vector2, loadout: Loadout, module: String) -> void:
	canvas.draw_colored_polygon(PackedVector2Array([base + Vector2(0.0, -26.0),
			base + Vector2(30.0, 14.0), base + Vector2(-30.0, 14.0)]), Color(0.3, 0.36, 0.48))
	for path in paths(loadout, ""):
		canvas.draw_dashed_line(_on_screen(base, path[0]), _on_screen(base, path[1]), NOW, 2.0, 8.0)
	for path in paths(loadout, module):
		canvas.draw_line(_on_screen(base, path[0]), _on_screen(base, path[1]), NEW, 4.0)


static func _on_screen(base: Vector2, at: Vector2) -> Vector2:
	return base + Vector2(at.x, -at.y) * PIXELS_PER_UNIT
