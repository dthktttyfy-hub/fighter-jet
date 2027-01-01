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
## The Storm Run ships (#79). Built the first time the Storm Run is opened, not at
## start-up, so the campaign never carries them.
const SKIMMER_POOL_SIZE := 4
const BEACON_POOL_SIZE := 2
## Three bolts a burst, two Beacons at most: this is enough for both to fire at once.
const AIMED_POOL_SIZE := 12
const AIMED_BOLT_RADIUS := 0.2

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
## Bolts a Beacon could not fire because every aimed bolt was in the air. Stays 0
## while the pool is big enough; a check keeps it there.
var aimed_skipped := 0

var _skimmers: Array[Skimmer] = []
var _beacons: Array[Beacon] = []
## Sniper bolts in the air, and how fast each one falls.
var _bolts: Array[MeshInstance3D] = []
var _bolt_speeds: Array[float] = []
## Beacon bolts in the air, and the velocity each one keeps from where it was fired.
var _aimed: Array[MeshInstance3D] = []
var _aimed_velocities: Array[Vector2] = []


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


## Builds the Storm Run ships and bolts as children of `parent`, once. Nothing is
## created after this: a later call returns at once.
func build_storm(parent: Node3D) -> void:
	if not _skimmers.is_empty():
		return
	for i in SKIMMER_POOL_SIZE:
		var skimmer := Skimmer.new()
		skimmer.name = "Skimmer%d" % i
		parent.add_child(skimmer)
		_skimmers.append(skimmer)
		ships.append(skimmer)
	for i in BEACON_POOL_SIZE:
		var beacon := Beacon.new()
		beacon.name = "Beacon%d" % i
		beacon.fired.connect(_fire_aimed.bind(beacon))
		parent.add_child(beacon)
		_beacons.append(beacon)
		ships.append(beacon)
	var bolt := Shapes.merge([
		Shapes.ring(0.1, 0.22, Vector2.ZERO, 4),
		Shapes.box(Vector2(0.12, 0.12)),
	], FlatMaterial.make(Beacon.MARK_COLOUR))
	for i in AIMED_POOL_SIZE:
		var shown := Shapes.instance(bolt, "AimedBolt%d" % i)
		shown.visible = false
		parent.add_child(shown)
		_aimed.append(shown)
		_aimed_velocities.append(Vector2.ZERO)


func storm_built() -> bool:
	return not _skimmers.is_empty()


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


## Launches a skimmer waiting at `at` (just outside a side), or returns null when
## all are flying or the Storm Run ships are not built.
func launch_skimmer(at: Vector2) -> Skimmer:
	for skimmer in _skimmers:
		if not skimmer.is_alive():
			skimmer.launch_skimmer(at, pace)
			return skimmer
	return null


## Launches a beacon above the top edge at `at`, or returns null likewise.
func launch_beacon(at: Vector2) -> Beacon:
	for beacon in _beacons:
		if not beacon.is_alive():
			beacon.launch_beacon(at, pace)
			return beacon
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
	for i in _aimed.size():
		if not _aimed[i].visible:
			continue
		_aimed[i].position += Vector3(_aimed_velocities[i].x, _aimed_velocities[i].y, 0.0) * delta
		if _aimed[i].position.y < Playfield.BOTTOM_Y or _aimed[i].position.y > Playfield.TOP_Y + 2.0 \
				or absf(_aimed[i].position.x) > Playfield.HALF_VIEW_X + 1.0:
			_aimed[i].visible = false


## The bolts in the air, as [position, speed] pairs. Allocates; for the pilot and checks.
func bolts() -> Array:
	var flying: Array = []
	for i in _bolts.size():
		if _bolts[i].visible:
			flying.append([Vector2(_bolts[i].position.x, _bolts[i].position.y), _bolt_speeds[i]])
	return flying


## The Beacon bolts in the air, as [position, velocity] pairs. Allocates.
func aimed_bolts() -> Array:
	var flying: Array = []
	for i in _aimed.size():
		if _aimed[i].visible:
			flying.append([Vector2(_aimed[i].position.x, _aimed[i].position.y), _aimed_velocities[i]])
	return flying


func aimed_pool_size() -> int:
	return _aimed.size()


## True when a bolt touches a circle at `at`; that bolt is spent.
func bolt_touches(at: Vector2, radius: float) -> bool:
	for bolt in _bolts:
		if bolt.visible and Vector2(bolt.position.x, bolt.position.y).distance_to(at) \
				<= radius + BOLT_RADIUS:
			bolt.visible = false
			hit_at = Vector2(bolt.position.x, bolt.position.y)
			return true
	for bolt in _aimed:
		if bolt.visible and Vector2(bolt.position.x, bolt.position.y).distance_to(at) \
				<= radius + AIMED_BOLT_RADIUS:
			bolt.visible = false
			hit_at = Vector2(bolt.position.x, bolt.position.y)
			return true
	return false


func clear_bolts() -> void:
	for bolt in _bolts:
		bolt.visible = false
	for bolt in _aimed:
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


## A Beacon fired one bolt: it takes the next free one along the marked line.
func _fire_aimed(from: Vector2, direction: Vector2, beacon: Beacon) -> void:
	for i in _aimed.size():
		if not _aimed[i].visible:
			_aimed[i].position = Vector3(from.x, from.y, 0.0)
			_aimed[i].visible = true
			_aimed[i].reset_physics_interpolation()
			_aimed_velocities[i] = direction * Beacon.BOLT_SPEED * beacon.pace
			print("RUN shot beacon x=%.2f" % from.x)
			return
	aimed_skipped += 1
