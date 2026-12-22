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
const SNIPER_POOL_SIZE := 4
const WEAVER_POOL_SIZE := 8
const BOLT_POOL_SIZE := 6
const BOLT_RADIUS := 0.2

## Every pooled ship, alive or not, in a fixed order.
var ships: Array[Enemy] = []
## How fast this level's ships are: a factor on the speed of a Scout and of a dive.
## Game sets it when a level starts; it counts for ships launched after that.
var pace := 1.0
## Where the bolt that last touched the jet was (#69).
var hit_at := Vector2.ZERO

var _scouts: Array[Scout] = []
var _divers: Array[Diver] = []
var _snipers: Array[Sniper] = []
var _weavers: Array[Weaver] = []
## Sniper bolts in the air, and how fast each one falls.
var _bolts: Array[MeshInstance3D] = []
var _bolt_speeds: Array[float] = []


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
	for i in SNIPER_POOL_SIZE:
		var sniper := Sniper.new()
		sniper.name = "Sniper%d" % i
		sniper.fired.connect(_fire_bolt.bind(sniper))
		parent.add_child(sniper)
		_snipers.append(sniper)
		ships.append(sniper)
	for i in WEAVER_POOL_SIZE:
		var weaver := Weaver.new()
		weaver.name = "Weaver%d" % i
		parent.add_child(weaver)
		_weavers.append(weaver)
		ships.append(weaver)
	var bolt := Shapes.merge([
		Shapes.prism(Vector2(0.3, 0.55), Vector2(0.0, 0.27)),
		Shapes.prism(Vector2(0.3, 0.55), Vector2(0.0, -0.27), PI),
	], FlatMaterial.make(Sniper.LANE_COLOUR))
	for i in BOLT_POOL_SIZE:
		var shown := Shapes.instance(bolt, "Bolt%d" % i)
		shown.visible = false
		parent.add_child(shown)
		_bolts.append(shown)
		_bolt_speeds.append(0.0)


## Launches a scout at `at`, or returns null when all are flying. `weapon` is the
## temporary weapon a marked scout carries ("" for none).
func launch_scout(at: Vector2, sway := 0.0, carrier := false, weapon := "") -> Scout:
	for scout in _scouts:
		if not scout.is_alive():
			scout.launch_scout(at, sway, carrier, pace, weapon)
			return scout
	return null


## Launches a diver above the top edge at `x`, or returns null when all are flying.
func launch_diver(x: float) -> Diver:
	for diver in _divers:
		if not diver.is_alive():
			diver.launch_diver(x, pace)
			return diver
	return null


## Launches a sniper above the top edge, or returns null when all are flying.
func launch_sniper(at: Vector2) -> Sniper:
	for sniper in _snipers:
		if not sniper.is_alive():
			sniper.launch_sniper(at, pace)
			return sniper
	return null


## Launches a weaver at `at`, or returns null when all are flying.
func launch_weaver(at: Vector2) -> Weaver:
	for weaver in _weavers:
		if not weaver.is_alive():
			weaver.launch_weaver(at, pace)
			return weaver
	return null


## Moves every flying ship and bolt for one physics tick.
func step(delta: float, jet_at: Vector2) -> void:
	for ship in ships:
		if ship.is_alive():
			ship.step(delta, jet_at)
	for i in _bolts.size():
		if not _bolts[i].visible:
			continue
		_bolts[i].position.y -= _bolt_speeds[i] * delta
		if _bolts[i].position.y < Playfield.BOTTOM_Y:
			_bolts[i].visible = false


## The bolts in the air, as [position, speed] pairs. Allocates; for the pilot and checks.
func bolts() -> Array:
	var flying: Array = []
	for i in _bolts.size():
		if _bolts[i].visible:
			flying.append([Vector2(_bolts[i].position.x, _bolts[i].position.y), _bolt_speeds[i]])
	return flying


## True when a bolt touches a circle at `at`; that bolt is spent.
func bolt_touches(at: Vector2, radius: float) -> bool:
	for bolt in _bolts:
		if bolt.visible and Vector2(bolt.position.x, bolt.position.y).distance_to(at) \
				<= radius + BOLT_RADIUS:
			bolt.visible = false
			hit_at = Vector2(bolt.position.x, bolt.position.y)
			return true
	return false


func clear_bolts() -> void:
	for bolt in _bolts:
		bolt.visible = false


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


## Puts every ship and bolt away.
func clear() -> void:
	for ship in ships:
		ship.remove()
	clear_bolts()


func _fire_bolt(from: Vector2, sniper: Sniper) -> void:
	for i in _bolts.size():
		if not _bolts[i].visible:
			_bolts[i].position = Vector3(from.x, from.y - Sniper.MUZZLE, 0.0)
			_bolts[i].visible = true
			_bolts[i].reset_physics_interpolation()
			_bolt_speeds[i] = Sniper.BOLT_SPEED * sniper.pace
			print("RUN shot sniper x=%.2f" % from.x)
			return
