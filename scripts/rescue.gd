class_name Rescue
extends RefCounted
## The two beacon pods of the rescue in level 2 (#70). Each one rides in the gap
## of an authored row of wave 2, so where the pod is, it is safe to fly. Collecting
## both gives the run a rescue ribbon. That is all it gives: no CR, the magnet does
## not pull pods, they cannot hurt, and the Mission never looks at them, so missing
## them changes nothing.

const COUNT := 2
## Half the reach of a pod; with the jet's own radius this is the pick-up circle.
const RADIUS := 0.6
const BODY := Color(0.4, 1.0, 0.45)
const BEACON := Color(0.95, 0.97, 1.0)

## Every pooled pod, in the order the rows release them.
var pool: Array[MeshInstance3D] = []
## Both pods were collected in this run.
var rescued := false
## How many have been collected in this attempt.
var taken := 0

## The row each pod rides in, or nothing while no rescue runs.
var _rows: Array[Dictionary] = []
var _got: Array[bool] = [false, false]
var _pace := 1.0
var _time := 0.0


## Builds the pool as children of `parent`.
func build(parent: Node3D) -> void:
	var mesh := _mesh()
	for i in COUNT:
		var pod := Shapes.instance(mesh, "Pod%d" % i)
		pod.visible = false
		parent.add_child(pod)
		pool.append(pod)


## A new run has no ribbon.
func reset_run() -> void:
	clear()
	rescued = false
	taken = 0


## Wave 2 starts: `rows` says which of its `formations` carry a pod.
func start(formations: Array, rows: Array, pace: float) -> void:
	clear()
	taken = 0
	_pace = pace
	for index: int in rows:
		_rows.append(formations[index])


func clear() -> void:
	_rows.clear()
	_got = [false, false]
	_time = 0.0
	for pod in pool:
		pod.visible = false


## Moves the pods as their rows move. One that leaves the bottom is gone.
func step(delta: float) -> void:
	if _rows.is_empty():
		return
	_time += delta
	for i in _rows.size():
		var age := _time - float(_rows[i]["delay"])
		if _got[i] or age < 0.0:
			continue
		var y := Playfield.TOP_Y - Scout.SPEED * _pace * age
		var pod := pool[i]
		var appeared := not pod.visible
		pod.visible = y >= Playfield.BOTTOM_Y
		pod.position = Vector3(x_of(i), y, 0.0)
		if appeared:
			pod.reset_physics_interpolation()


## Where pod `i` is across the screen, or will be when it appears.
func x_of(i: int) -> float:
	return Mission.row_gap_x(_rows[i], maxf(_time - float(_rows[i]["delay"]), 0.0))


## Takes the pods touching a jet at `at`; returns how many, each only once.
func collect(at: Vector2, radius: float) -> int:
	var found := 0
	for i in _rows.size():
		var pod := pool[i]
		if pod.visible and Vector2(pod.position.x, pod.position.y).distance_to(at) <= RADIUS + radius:
			pod.visible = false
			_got[i] = true
			found += 1
	taken += found
	rescued = rescued or taken == COUNT
	return found


## True while a pod is still to come or on the screen.
func is_running() -> bool:
	for i in _rows.size():
		if not _got[i] and (pool[i].visible or _time < float(_rows[i]["delay"])):
			return true
	return false


## A round capsule in a light ring, with a dashed line down to the jet's side.
static func _mesh() -> ArrayMesh:
	var mesh := Shapes.merge([Shapes.ring(0.01, 0.34), Shapes.box(Vector2(0.14, 0.34), Vector2(0.0, 0.46))],
			FlatMaterial.make(BODY))
	var beacon := SurfaceTool.new()
	for part: Array in [Shapes.ring(0.5, 0.6), Shapes.box(Vector2(0.1, 0.3), Vector2(0.0, -0.95)),
			Shapes.box(Vector2(0.1, 0.3), Vector2(0.0, -1.4))]:
		beacon.append_from(part[0], 0, part[1])
	beacon.commit(mesh)
	mesh.surface_set_material(1, FlatMaterial.make(BEACON))
	return mesh
