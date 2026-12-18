class_name Missiles
extends RefCounted
## The missile rack: a small fixed pool. While the fire button is held the rack
## launches by itself, one missile at a time from alternating wings. With homing
## they turn towards the nearest target ahead; without it they fly straight up.
## Hits are decided by Game, like the shots'.

const POOL_SIZE := 4
## The fire button has to be held this long before the first launch.
const ARM_TIME := 0.4
const COOLDOWN := 1.3
const SPEED := 13.0
## Radians a second a homing missile can turn.
const TURN := 4.5
const LIFE_TIME := 2.0
const RADIUS := 0.22
const BOSS_DAMAGE := 4
const COLOUR := Color(1.0, 0.42, 0.12)

var pool: Array[MeshInstance3D] = []
## Counts launches, for the checks.
var launched := 0

var _from: Array[Vector2] = []
var _heading: Array[Vector2] = []
var _age: Array[float] = []
var _target: Array[Object] = []
var _held := 0.0
var _wait := 0.0


func build(parent: Node3D) -> void:
	# A fat orange dart, longer and wider than a bolt, so it reads as a missile.
	var body := CylinderMesh.new()
	body.top_radius = 0.02
	body.bottom_radius = 0.12
	body.height = 0.6
	body.radial_segments = 6
	body.rings = 0
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = COLOUR
	body.material = material
	for i in POOL_SIZE:
		var missile := MeshInstance3D.new()
		missile.name = "Missile%d" % i
		missile.mesh = body
		missile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		missile.visible = false
		parent.add_child(missile)
		pool.append(missile)
		_from.append(Vector2.ZERO)
		_heading.append(Vector2.UP)
		_age.append(0.0)
		_target.append(null)


func clear() -> void:
	for missile in pool:
		missile.visible = false
	_held = 0.0
	_wait = 0.0


## Launches when armed. `jet` is where the jet is.
func update(delta: float, jet: Vector2, firing: bool, has_rack: bool) -> void:
	_wait = maxf(_wait - delta, 0.0)
	_held = _held + delta if firing and has_rack else 0.0
	if _held < ARM_TIME or _wait > 0.0:
		return
	for i in POOL_SIZE:
		if pool[i].visible:
			continue
		var side := -0.55 if launched % 2 == 0 else 0.55
		_from[i] = jet + Vector2(side, 0.0)
		_heading[i] = Vector2(0.0, 1.0)
		_age[i] = 0.0
		_target[i] = null
		_place(i, _from[i])
		pool[i].visible = true
		launched += 1
		_wait = COOLDOWN
		return


## Moves every missile. `enemies` and `boss` are what homing ones may chase.
func move(delta: float, homing: bool, enemies: Enemies, boss: Boss) -> void:
	for i in POOL_SIZE:
		if not pool[i].visible:
			continue
		var here := at(i)
		_from[i] = here
		_age[i] += delta
		if homing:
			if not _is_target(_target[i], boss):
				_target[i] = _nearest(here, enemies, boss)
			if _target[i] != null:
				var wanted: Vector2 = _spot(_target[i]) - here
				var turn := clampf(_heading[i].angle_to(wanted), -TURN * delta, TURN * delta)
				_heading[i] = _heading[i].rotated(turn)
		here += _heading[i] * SPEED * delta
		_place(i, here)
		if _age[i] >= LIFE_TIME or here.y > 11.0 or here.y < -11.0 or absf(here.x) > 7.0:
			pool[i].visible = false


func at(i: int) -> Vector2:
	return Vector2(pool[i].position.x, pool[i].position.y)


## Where it was at the start of the tick.
func from(i: int) -> Vector2:
	return _from[i]


func target(i: int) -> Object:
	return _target[i]


func _place(i: int, here: Vector2) -> void:
	pool[i].position = Vector3(here.x, here.y, 0.0)
	pool[i].rotation.z = Vector2(0.0, 1.0).angle_to(_heading[i])


## A target that has been shot down, has flown off or is gone is dropped.
func _is_target(thing: Object, boss: Boss) -> bool:
	if thing == null:
		return false
	return boss.is_active() if thing == boss else (thing as Enemy).is_alive()


func _spot(thing: Object) -> Vector2:
	if thing is Boss:
		var body := thing as Boss
		return Vector2(body.position.x, body.position.y)
	return (thing as Enemy).at()


## The closest live target that is not behind the missile.
func _nearest(here: Vector2, enemies: Enemies, boss: Boss) -> Object:
	var best: Object = boss if boss.is_active() and boss.position.y > here.y else null
	var reach := here.distance_to(_spot(boss)) if best != null else INF
	for ship in enemies.ships:
		if ship.is_alive() and ship.at().y > here.y and ship.at().y < 10.0 \
				and here.distance_to(ship.at()) < reach:
			best = ship
			reach = here.distance_to(ship.at())
	return best
