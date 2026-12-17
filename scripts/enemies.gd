class_name Enemies
extends RefCounted
## The pools of enemy ships. All ships are built once, when the game starts, and
## reused for the whole session, so a long run never creates or frees a node.
##
## Game owns one Enemies. It asks for a launch (Mission says when), steps every
## ship once a tick, and loops over `ships` for hit tests. Each ship type decides
## its own motion (scout.gd, diver.gd); Game decides what a hit means.

## A Diver locked on to the jet.
signal diver_locked

const SCOUT_POOL_SIZE := 24
## At most this many Divers are alive at once; Mission's data is checked against it.
const DIVER_POOL_SIZE := 4

## Every pooled ship, alive or not, in a fixed order.
var ships: Array[Enemy] = []
## How fast this level's ships are: a factor on the speed of a Scout and of a dive.
## Game sets it when a level starts; it counts for ships launched after that.
var pace := 1.0

var _scouts: Array[Scout] = []
var _divers: Array[Diver] = []


## Builds the pools as children of `parent`.
func build(parent: Node3D) -> void:
	for i in SCOUT_POOL_SIZE:
		var scout := Scout.new()
		scout.name = "Scout%d" % i
		parent.add_child(scout)
		_scouts.append(scout)
		ships.append(scout)
	for i in DIVER_POOL_SIZE:
		var diver := Diver.new()
		diver.name = "Diver%d" % i
		diver.locked.connect(diver_locked.emit)
		parent.add_child(diver)
		_divers.append(diver)
		ships.append(diver)


## Launches a scout at `at`, or returns null when all are flying.
func launch_scout(at: Vector2, sway := 0.0, carrier := false) -> Scout:
	for scout in _scouts:
		if not scout.is_alive():
			scout.launch_scout(at, sway, carrier, pace)
			return scout
	return null


## Launches a diver above the top edge at `x`, or returns null when all are flying.
func launch_diver(x: float) -> Diver:
	for diver in _divers:
		if not diver.is_alive():
			diver.launch_diver(x, pace)
			return diver
	return null


## Moves every flying ship for one physics tick.
func step(delta: float, jet_at: Vector2) -> void:
	for ship in ships:
		if ship.is_alive():
			ship.step(delta, jet_at)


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


func diver_pool_size() -> int:
	return _divers.size()


## Puts every ship away.
func clear() -> void:
	for ship in ships:
		ship.remove()
