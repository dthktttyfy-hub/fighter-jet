class_name Enemies
extends RefCounted
## The pools of enemy ships. All ships are built once, when the game starts, and
## reused for the whole session, so a long run never creates or frees a node.
##
## Game owns one Enemies. It asks for a launch (Mission says when), steps every
## ship once a tick, and loops over `ships` for hit tests. Each ship type decides
## its own motion (scout.gd); Game decides what a hit means.

const SCOUT_POOL_SIZE := 24

## Every pooled ship, alive or not, in a fixed order.
var ships: Array[Enemy] = []

var _scouts: Array[Scout] = []


## Builds the pools as children of `parent`.
func build(parent: Node3D) -> void:
	for i in SCOUT_POOL_SIZE:
		var scout := Scout.new()
		scout.name = "Scout%d" % i
		parent.add_child(scout)
		_scouts.append(scout)
		ships.append(scout)


## Launches a scout at `at`, or returns null when all are flying.
func launch_scout(at: Vector2, sway := 0.0, carrier := false, sway_period := 1.0) -> Scout:
	for scout in _scouts:
		if not scout.is_alive():
			scout.launch_scout(at, sway, carrier, sway_period)
			return scout
	return null


## Moves every flying ship for one physics tick.
func step(delta: float) -> void:
	for ship in ships:
		if ship.is_alive():
			ship.step(delta)


func alive_count() -> int:
	var count := 0
	for ship in ships:
		if ship.is_alive():
			count += 1
	return count


## The ships that are flying now. Allocates; for checks and tools, not for the tick.
func alive() -> Array[Enemy]:
	var flying: Array[Enemy] = []
	for ship in ships:
		if ship.is_alive():
			flying.append(ship)
	return flying


func scout_pool_size() -> int:
	return _scouts.size()


## Puts every ship away.
func clear() -> void:
	for ship in ships:
		ship.remove()
