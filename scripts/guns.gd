class_name Guns
extends RefCounted
## The jet's guns: the shot pool, the firing rhythm, twin shots and the piercing
## lance with their timers, and the muzzle flashes. It knows nothing about what a shot hits; Game loops over
## `shots` and decides that, then hides the shot.
##
## Game owns one Guns. Every shot comes from a fixed pool built once, so a long run
## never creates or frees a node.

## Twin shots turned on (a crystal was picked up) or off (the time ran out).
signal twin_changed(active: bool)
## One volley left the guns (`twin` when the twin muzzles fired too), however many shots it holds.
signal volley_fired(twin: bool)

## Seconds between volleys while fire is held, without upgrades: 8 volleys a second.
const FIRE_INTERVAL := 0.125
## The guns of every gun step, relative to the centre of the jet: the two it starts
## with, then one in the nose, then two under the wings. A step keeps the guns before it.
const MUZZLE_STEPS: Array[Array] = [
	[Vector2(-0.35, 0.6), Vector2(0.35, 0.6)],
	[Vector2(-0.35, 0.6), Vector2(0.35, 0.6), Vector2(0.0, 0.95)],
	[Vector2(-0.35, 0.6), Vector2(0.35, 0.6), Vector2(0.0, 0.95), Vector2(-0.6, 0.35), Vector2(0.6, 0.35)],
]
## Twin shots: a crystal adds a second, outer pair of guns for this long. Picking
## up another one while it runs starts the time over; it never stacks.
const TWIN_TIME := 8.0
const TWIN_MUZZLES: Array[Vector2] = [Vector2(-0.85, 0.5), Vector2(0.85, 0.5)]
## A burst plane's three volleys, all down the middle; the last has one bolt more, so
## that over a long press it lands within a tenth of the two ordinary guns' damage.
const BURST_VOLLEYS: Array[Array] = [
	[Vector2(-0.18, 0.75), Vector2(0.0, 0.95), Vector2(0.18, 0.75)],
	[Vector2(-0.18, 0.75), Vector2(0.0, 0.95), Vector2(0.18, 0.75)],
	[Vector2(-0.27, 0.7), Vector2(-0.09, 0.9), Vector2(0.09, 0.9), Vector2(0.27, 0.7)],
]
## Seconds between the volleys of a burst, and from its last volley to the next burst.
const BURST_SPACING := 0.10
const BURST_RECOVERY := 0.45
const SHOT_SPEED := 24.0
const SHOT_RADIUS := 0.12
## Enough for the most guns firing as fast as upgrades allow, with twin shots, from
## the bottom of the field (63 in the air; checked by check_hangar.gd).
const POOL_SIZE := 64
## The piercing lance, a temporary weapon: long bolts that fly on through ships,
## fired beside the guns while fire is held. Picking up another one starts the time
## over; it never stacks.
const LANCE_TIME := 6.0
const LANCE_INTERVAL := 0.25
const LANCE_RADIUS := 0.22
const LANCE_POOL_SIZE := 6
const LANCE_MUZZLE := Vector2(0.0, 1.4)
const MUZZLE_FLASH_TIME := 0.04
const SHOT_COLOUR := Color(1.0, 0.8, 0.2)
const TWIN_SHOT_COLOUR := Color(0.4, 0.95, 1.0)

## Every pooled shot, flying or not, in a fixed order.
var shots: Array[Shot] = []
## Shots fired in this run, every gun counted.
var shots_fired := 0
## Drawn size of a bolt; the heavy cannon's are bigger.
var shot_size := 1.0
## What this jet's guns do, from its plane and upgrades; see configure().
var fire_interval := FIRE_INTERVAL
var muzzles: Array = MUZZLE_STEPS[0]
var twin_time := TWIN_TIME
## True for a burst plane; `fire_interval` is then the recovery between bursts.
var burst := false
## The weapon module in force (#74), or "". It moves only the guns off the middle.
var module := ""
## Sideways speed of each gun of a Storm Run loaner (#81); empty for every other plane.
var pattern_drifts: Array[float] = []

## Every pooled lance bolt, flying or not.
var lances: Array[Shot] = []

var _twin_time := 0.0
var _lance_time := 0.0
var _lance_cooldown := 0.0
## Which volley of the burst comes next. Letting go of fire does not start it over, so
## tapping is never faster than holding.
var _burst_next := 0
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

	var lance_mesh := Shapes.merge([
		Shapes.box(Vector2(0.2, 1.3), Vector2(0.0, -0.2)),
		Shapes.prism(Vector2(0.45, 0.55), Vector2(0.0, 0.72)),
	], FlatMaterial.make(Crystals.WEAPON_COLOURS[Crystals.LANCE]))
	for i in LANCE_POOL_SIZE:
		var lance := Shot.new()
		lance.name = "Lance%d" % i
		lance.mesh = lance_mesh
		lance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lance.visible = false
		parent.add_child(lance)
		lances.append(lance)

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.16
	flash_mesh.height = 0.32
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	flash_mesh.material = FlatMaterial.make(Color(1.0, 0.95, 0.7))
	for i in MUZZLE_STEPS[-1].size():
		var flash := MeshInstance3D.new()
		flash.name = "MuzzleFlash%d" % i
		flash.mesh = flash_mesh
		flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.visible = false
		parent.add_child(flash)
		_flashes.append(flash)


## Where the gun at `muzzle` sits with a module. The hangar draws its preview from
## this and drift_of(), so it cannot show what the guns do not do.
static func muzzle_at(muzzle: Vector2, with_module: String) -> Vector2:
	return Vector2(muzzle.x * Catalog.FOCUS_SCALE, muzzle.y) if with_module == Catalog.FOCUS else muzzle


## Sideways speed of a bolt from the gun at `muzzle` with a module.
static func drift_of(muzzle: Vector2, with_module: String) -> float:
	if with_module != Catalog.SPREAD:
		return 0.0
	return signf(muzzle.x) * SHOT_SPEED * tan(deg_to_rad(Catalog.SPREAD_DEGREES))


## Takes the jet's numbers: seconds between volleys (between bursts for a burst
## plane), the gun step (an index in MUZZLE_STEPS), how long twin shots last and the
## weapon module. A loaner brings its own guns (Loaners.pattern) instead of a gun step.
func configure(interval: float, gun_step: int, twin_seconds: float, in_bursts := false, with_module := "",
		with_pattern := {}) -> void:
	module = with_module
	fire_interval = interval
	burst = in_bursts
	_burst_next = 0
	pattern_drifts = []
	if with_pattern.is_empty():
		muzzles = BURST_VOLLEYS[0] if burst else MUZZLE_STEPS[gun_step]
	else:
		muzzles = with_pattern["muzzles"]
		pattern_drifts.assign(with_pattern["drifts"])
	twin_time = twin_seconds


## Starts a fresh run: no shots counted, the trigger ready and twin shots off.
func reset() -> void:
	shots_fired = 0
	_fire_cooldown = 0.0
	_burst_next = 0
	set_twin_time(0.0)
	stop_lance()


## Puts every shot and flash away.
func clear() -> void:
	for shot in shots + lances:
		shot.visible = false
	for flash in _flashes:
		flash.visible = false


## Fires a volley when fire is held and the trigger is ready. `centre` is the
## middle of the jet.
func update(delta: float, centre: Vector2, firing: bool) -> void:
	_update_lance(delta, centre, firing)
	if not firing:
		_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
		return
	_fire_cooldown -= delta
	if _fire_cooldown > 0.0:
		return
	_fire_cooldown += _next_wait()
	for i in muzzles.size():
		var muzzle: Vector2 = muzzles[i]
		var lean := pattern_drifts[i] if i < pattern_drifts.size() else 0.0
		fire_shot(centre + muzzle_at(muzzle, module), false, drift_of(muzzle, module) + lean)
	if twin_active():
		for muzzle in TWIN_MUZZLES:
			fire_shot(centre + muzzle_at(muzzle, module), true, drift_of(muzzle, module))
	_flash_time = MUZZLE_FLASH_TIME
	volley_fired.emit(twin_active())


## Seconds until the volley after the one that is leaving now, whose guns it picks.
func _next_wait() -> float:
	if not burst:
		return fire_interval
	muzzles = BURST_VOLLEYS[_burst_next]
	_burst_next = (_burst_next + 1) % BURST_VOLLEYS.size()
	return fire_interval if _burst_next == 0 else BURST_SPACING


## Counts the twin shot time down.
func update_twin(delta: float) -> void:
	if _twin_time > 0.0:
		set_twin_time(maxf(_twin_time - delta, 0.0))


## Moves every flying shot, remembering where it was for the hit test.
func move(delta: float) -> void:
	for shot in shots + lances:
		if not shot.visible:
			continue
		shot.from = shot.at()
		shot.position.y += SHOT_SPEED * delta
		shot.position.x += shot.drift * delta
		if shot.position.y > Playfield.TOP_Y or absf(shot.position.x) > Playfield.HALF_VIEW_X + LANCE_RADIUS:
			shot.visible = false


## Shows the muzzle flashes while a volley is fresh and the jet is flying.
func update_flashes(delta: float, centre: Vector2, flying: bool) -> void:
	_flash_time = maxf(_flash_time - delta, 0.0)
	var flashing := _flash_time > 0.0 and flying
	for i in _flashes.size():
		var flash := _flashes[i]
		# The place is kept up to date while hidden too, so a flash never slides in.
		var at: Vector2 = centre + muzzle_at(muzzles[mini(i, muzzles.size() - 1)], module)
		flash.position = Vector3(at.x, at.y, 0.3)
		flash.visible = flashing and i < muzzles.size()


func start_twin() -> void:
	set_twin_time(twin_time)


func start_lance() -> void:
	_lance_time = LANCE_TIME


func stop_lance() -> void:
	_lance_time = 0.0
	_lance_cooldown = 0.0


func lance_active() -> bool:
	return _lance_time > 0.0


func lance_time_left() -> float:
	return _lance_time


func _update_lance(delta: float, centre: Vector2, firing: bool) -> void:
	_lance_cooldown = maxf(_lance_cooldown - delta, 0.0)
	if _lance_time <= 0.0:
		return
	_lance_time = maxf(_lance_time - delta, 0.0)
	if not firing or _lance_cooldown > 0.0:
		return
	for lance in lances:
		if not lance.visible:
			var at := centre + LANCE_MUZZLE
			lance.position = Vector3(at.x, at.y, 0.0)
			lance.visible = true
			lance.reset_physics_interpolation()
			lance.from = at
			_lance_cooldown = LANCE_INTERVAL
			return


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


## Puts one shot at `at`, drawn in the twin colour when `twin`, leaning the way it
## drifts. A full pool fires nothing.
func fire_shot(at: Vector2, twin: bool, drift := 0.0) -> void:
	for shot in shots:
		if not shot.visible:
			shot.material_override = _twin_material if twin else null
			shot.position = Vector3(at.x, at.y, 0.0)
			shot.visible = true
			shot.scale = Vector3.ONE * shot_size
			shot.drift = drift
			shot.rotation.z = -atan(drift / SHOT_SPEED)
			shot.reset_physics_interpolation()
			shot.from = at
			shots_fired += 1
			return
