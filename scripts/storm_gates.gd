class_name StormGates
extends RefCounted
## The gates of the Storm Run (#78): a green frame with an opening that falls down
## the screen. Each wave has three. Fly the jet through the opening of two of them
## and the jet gets a shield (Game gives it; the gates only count).
##
## A gate is never dangerous: it cannot be shot, it does not touch the jet, and a gate
## that is missed simply falls off the bottom. The two posts, the dashed beam between
## them and the chevrons pointing down are green and are never used by an enemy.
##
## A gate counts once, on the tick when the jet and the gate pass the same height with
## the jet between the posts. It does not matter whether the jet moved or the gate fell,
## and touching it twice, or going back, counts nothing more.
##
## Game owns one StormGates and builds its few nodes the first time the Storm Run is
## opened; a run never creates or frees a node.

## One more gate was flown this wave; `progress` of GATES_PER_WAVE counted so far.
signal flown(progress: int)

const POOL_SIZE := 4
## Units a second. Slow enough to line up with, fast enough to not wait for.
const FALL_SPEED := 5.5
## Half of the opening: the jet counts when its middle is this close to the gate's.
const HALF_WIDTH := 1.1
const POST_HALF_WIDTH := 0.15
## Half of the whole gate as drawn, posts included.
const DRAWN_HALF_WIDTH := HALF_WIDTH + 2.0 * POST_HALF_WIDTH
const COLOUR := Color(0.3, 1.0, 0.55)
## A gate that has not been measured against the jet yet is taken to be this far above.
const FAR_ABOVE := 100.0

## Gates flown so far this wave.
var progress := 0
## Gates the mission wanted but the pool had no room for. Always 0 in a good run.
var skipped := 0

var _nodes: Array[MeshInstance3D] = []
var _counted: Array[bool] = []
## The gate's height above the jet at the end of the last tick; its sign says which
## side of the jet the gate was on.
var _gap: Array[float] = []


## Builds the pool as children of `parent`, once.
func build(parent: Node3D) -> void:
	if not _nodes.is_empty():
		return
	var parts: Array = []
	for side: float in [-1.0, 1.0]:
		parts.append(Shapes.box(Vector2(2.0 * POST_HALF_WIDTH, 1.2),
				Vector2(side * (HALF_WIDTH + POST_HALF_WIDTH), 0.0)))
		parts.append(Shapes.box(Vector2(0.55, 0.12), Vector2(side * (HALF_WIDTH + POST_HALF_WIDTH), 0.6)))
	var x := -0.75
	while x < 0.8:
		parts.append(Shapes.box(Vector2(0.3, 0.07), Vector2(x, 0.0)))
		parts.append(Shapes.prism(Vector2(0.4, 0.3), Vector2(x, 0.5), PI))
		x += 0.75
	var mesh := Shapes.merge(parts, FlatMaterial.make(COLOUR))
	for i in POOL_SIZE:
		var shown := Shapes.instance(mesh, "Gate%d" % i)
		shown.visible = false
		parent.add_child(shown)
		_nodes.append(shown)
		_counted.append(false)
		_gap.append(FAR_ABOVE)


func is_built() -> bool:
	return not _nodes.is_empty()


## Starts a wave's count again and puts the gates of the last one away.
func reset_wave() -> void:
	progress = 0
	clear()


## Puts every gate away. The count stays: gates not flown are not counted later.
func clear() -> void:
	for shown in _nodes:
		shown.visible = false


## Launches a gate above the top edge with its opening centred on `x`. Returns false
## when all are flying.
func launch(x: float, y: float) -> bool:
	for i in _nodes.size():
		if not _nodes[i].visible:
			_nodes[i].position = Vector3(x, y, -0.1)
			_nodes[i].visible = true
			_nodes[i].reset_physics_interpolation()
			_counted[i] = false
			_gap[i] = FAR_ABOVE
			return true
	skipped += 1
	return false


## Moves every gate for one tick and counts the ones the jet flew through.
func step(delta: float, jet_at: Vector2) -> void:
	for i in _nodes.size():
		var shown := _nodes[i]
		if not shown.visible:
			continue
		shown.position.y -= FALL_SPEED * delta
		var gap := shown.position.y - jet_at.y
		var crossed := (_gap[i] > 0.0 and gap <= 0.0) or (_gap[i] < 0.0 and gap >= 0.0)
		_gap[i] = gap
		if crossed and not _counted[i] and absf(jet_at.x - shown.position.x) <= HALF_WIDTH:
			_counted[i] = true
			if progress < StormRun.GATES_PER_WAVE:
				progress += 1
				flown.emit(progress)
		if shown.position.y < Playfield.BOTTOM_Y:
			shown.visible = false


## The gates on screen, as [x, y] pairs. Allocates; for checks and the pilot.
func flying() -> Array:
	var gates: Array = []
	for shown in _nodes:
		if shown.visible:
			gates.append(Vector2(shown.position.x, shown.position.y))
	return gates


## How many gates are on screen. A gate always leaves: it falls off the bottom in about
## 4 s, flown or not.
func flying_count() -> int:
	var count := 0
	for shown in _nodes:
		if shown.visible:
			count += 1
	return count


func pool_size() -> int:
	return _nodes.size()
