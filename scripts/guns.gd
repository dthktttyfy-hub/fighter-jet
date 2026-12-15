class_name Guns
extends RefCounted
## The jet's guns: the shot pool, the firing rhythm, twin shots with their timer
## and the muzzle flashes. It knows nothing about what a shot hits; Game loops over
## `shots` and decides that, then hides the shot.
##
## Game owns one Guns. Every shot comes from a fixed pool built once, so a long run
## never creates or frees a node.

## Twin shots turned on (a crystal was picked up) or off (the time ran out).
signal twin_changed(active: bool)
## One volley left the guns (`twin` when the twin muzzles fired too), however many shots it holds.
signal volley_fired(twin: bool)

## Seconds between volleys while fire is held: 8 volleys a second.
const FIRE_INTERVAL := 0.125
## The two guns, relative to the centre of the jet.
const MUZZLES: Array[Vector2] = [Vector2(-0.35, 0.6), Vector2(0.35, 0.6)]
## Twin shots: a crystal adds a second, outer pair of guns for this long. Picking
## up another one while it runs starts the time over; it never stacks.
const TWIN_TIME := 8.0
const TWIN_MUZZLES: Array[Vector2] = [Vector2(-0.85, 0.5), Vector2(0.85, 0.5)]
const SHOT_SPEED := 24.0
const SHOT_RADIUS := 0.12
const POOL_SIZE := 64
const MUZZLE_FLASH_TIME := 0.04
const SHOT_COLOUR := Color(1.0, 0.8, 0.2)
const TWIN_SHOT_COLOUR := Color(0.4, 0.95, 1.0)

## Every pooled shot, flying or not, in a fixed order.
var shots: Array[Shot] = []
## Shots fired in this run, every gun counted.
var shots_fired := 0

var _twin_time := 0.0
var _fire_cooldown := 0.0
var _flash_time := 0.0
var _twin_material: StandardMaterial3D
var _flashes: Array[MeshInstance3D] = []


## Builds the shot and flash pools as children of `parent`.
func build(parent: Node3D) -> void:
	var shot_mesh := CapsuleMesh.new()
	shot_mesh.radius = 0.09
	shot_mesh.height = 0.6
	shot_mesh.radial_segments = 8
	shot_mesh.rings = 2
	shot_mesh.material = FlatMaterial.make(SHOT_COLOUR)
	_twin_material = FlatMaterial.make(TWIN_SHOT_COLOUR)
	for i in POOL_SIZE:
		var shot := Shot.new()
		shot.name = "Shot%d" % i
		shot.mesh = shot_mesh
		shot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shot.visible = false
		parent.add_child(shot)
		shots.append(shot)

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.16
	flash_mesh.height = 0.32
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	flash_mesh.material = FlatMaterial.make(Color(1.0, 0.95, 0.7))
	for i in MUZZLES.size():
		var flash := MeshInstance3D.new()
		flash.name = "MuzzleFlash%d" % i
		flash.mesh = flash_mesh
		flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.visible = false
		parent.add_child(flash)
		_flashes.append(flash)


## Starts a fresh run: no shots counted, the trigger ready and twin shots off.
func reset() -> void:
	shots_fired = 0
	_fire_cooldown = 0.0
	set_twin_time(0.0)


## Puts every shot and flash away.
func clear() -> void:
	for shot in shots:
		shot.visible = false
	for flash in _flashes:
		flash.visible = false


## Fires a volley when fire is held and the trigger is ready. `centre` is the
## middle of the jet.
func update(delta: float, centre: Vector2, firing: bool) -> void:
	if not firing:
		_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
		return
	_fire_cooldown -= delta
	if _fire_cooldown > 0.0:
		return
	_fire_cooldown += FIRE_INTERVAL
	for muzzle in MUZZLES:
		fire_shot(centre + muzzle, false)
	if twin_active():
		for muzzle in TWIN_MUZZLES:
			fire_shot(centre + muzzle, true)
	_flash_time = MUZZLE_FLASH_TIME
	volley_fired.emit(twin_active())


## Counts the twin shot time down.
func update_twin(delta: float) -> void:
	if _twin_time > 0.0:
		set_twin_time(maxf(_twin_time - delta, 0.0))


## Moves every flying shot, remembering where it was for the hit test.
func move(delta: float) -> void:
	for shot in shots:
		if not shot.visible:
			continue
		shot.from = shot.at()
		shot.position.y += SHOT_SPEED * delta
		if shot.position.y > Playfield.TOP_Y:
			shot.visible = false


## Shows the muzzle flashes while a volley is fresh and the jet is flying.
func update_flashes(delta: float, centre: Vector2, flying: bool) -> void:
	_flash_time = maxf(_flash_time - delta, 0.0)
	var flashing := _flash_time > 0.0 and flying
	for i in _flashes.size():
		var flash := _flashes[i]
		flash.visible = flashing
		flash.position = Vector3(centre.x + MUZZLES[i].x, centre.y + MUZZLES[i].y, 0.3)


func start_twin() -> void:
	set_twin_time(TWIN_TIME)


## Sets the twin shot time left; zero turns twin shots off. The signal is sent
## only when they switch on or off.
func set_twin_time(time: float) -> void:
	var was_active := _twin_time > 0.0
	_twin_time = time
	if (time > 0.0) != was_active:
		twin_changed.emit(time > 0.0)


func twin_active() -> bool:
	return _twin_time > 0.0


func twin_time_left() -> float:
	return _twin_time


func active_shots() -> Array[Shot]:
	var flying: Array[Shot] = []
	for shot in shots:
		if shot.visible:
			flying.append(shot)
	return flying


## Puts one shot at `at`, drawn in the twin colour when `twin`. A full pool fires nothing.
func fire_shot(at: Vector2, twin: bool) -> void:
	for shot in shots:
		if not shot.visible:
			shot.material_override = _twin_material if twin else null
			shot.position = Vector3(at.x, at.y, 0.0)
			shot.visible = true
			shot.reset_physics_interpolation()
			shot.from = at
			shots_fired += 1
			return
