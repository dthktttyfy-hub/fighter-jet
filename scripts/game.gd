class_name Game
extends Node3D
## The arcade loop: the player's shots, the descending drones, score, lives,
## game over and restart.
##
## Everything that moves here is a simple primitive taken from a fixed pool, so a
## long run never creates or frees nodes. Hits are circle tests on the gameplay
## plane (z = 0), checked once per physics tick after the player has moved. Shots
## are tested along the path they took during the tick, so a fast shot can never
## skip through a drone. docs/TECHNICAL_DESIGN.md explains why this replaces
## physics areas.
##
## The node must come after the Playfield in the scene, so the player moves first
## in every physics tick. The run state lives only here; restart() clears all of it.
##
## Every run event is also printed on one "RUN ..." line, which the browser play
## test (tools/play_check.cjs) reads.

signal run_started
signal score_changed(score: int)
signal lives_changed(lives: int)
## The player lost a life; `lives` is what is left.
signal player_hit(lives: int)
signal run_ended(score: int)

enum State { PLAYING, GAME_OVER }

const START_LIVES := 3
const KILL_SCORE := 10
## Seconds between volleys while fire is held: 8 volleys a second.
const FIRE_INTERVAL := 0.125
## The two guns, relative to the centre of the jet.
const MUZZLES: Array[Vector2] = [Vector2(-0.35, 0.6), Vector2(0.35, 0.6)]
const SHOT_SPEED := 24.0
const SHOT_RADIUS := 0.12
const SHOT_POOL_SIZE := 64
const DRONE_POOL_SIZE := 24
const DRONE_SPEED := 7.0
const DRONE_RADIUS := 0.55
## Drones enter just above the view and leave just below it.
const TOP_Y := 11.0
const BOTTOM_Y := -11.0
## Drones enter anywhere across the width the player can reach.
const SPAWN_X_RANGE := 4.6
## The gap between drones shrinks from the first value to the second over the
## first SPAWN_RAMP_TIME seconds of a run, then stays there.
const SPAWN_INTERVAL_START := 1.0
const SPAWN_INTERVAL_MIN := 0.45
const SPAWN_RAMP_TIME := 60.0
## A short breather before the first drone of a run.
const FIRST_SPAWN_DELAY := 0.8
## After a hit the jet cannot be hit again for this long, and it blinks.
const PROTECTION_TIME := 1.2
const BLINK_HZ := 10.0
## A held fire button cannot restart by accident: fire or a tap only restarts
## after this long. The restart key works at once.
const RESTART_LOCKOUT := 0.7
const PLAYER_START := Vector3(0.0, -6.0, 0.0)
const MUZZLE_FLASH_TIME := 0.04
const BURST_TIME := 0.3
const BURST_POOL_SIZE := 12

const SHOT_COLOUR := Color(1.0, 0.8, 0.2)
const DRONE_HULL_COLOUR := Color(0.36, 0.16, 0.55)
const DRONE_CORE_COLOUR := Color(0.3, 1.0, 0.95)
const BURST_COLOUR := Color(1.0, 0.55, 0.1)

## Where the player's jet is; its collision sphere sets the contact radius.
@export var player_path := NodePath("../Playfield/Player")

var state := State.PLAYING
var score := 0
var lives := START_LIVES
var kills := 0
## Shots fired in this run, both guns counted.
var shots_fired := 0
## The best score in this session; not saved.
var best_score := 0
## Seconds since the current run started.
var run_time := 0.0
## Drives the drone positions; set its seed for a repeatable run.
var rng := RandomNumberGenerator.new()

var _player: Player
var _player_radius := 0.22
var _spawning := true
var _spawn_timer := FIRST_SPAWN_DELAY
var _fire_cooldown := 0.0
var _protection := 0.0
var _over_time := 0.0
var _touch_restart := false
var _fire_button: FireButton

var _shots: Array[MeshInstance3D] = []
var _shot_from: PackedVector2Array = []
var _drones: Array[Node3D] = []
var _drone_from: PackedVector2Array = []
var _bursts: Array[MeshInstance3D] = []
var _burst_age: PackedFloat32Array = []
var _burst_size: PackedFloat32Array = []
var _flashes: Array[MeshInstance3D] = []
var _flash_time := 0.0


func _ready() -> void:
	rng.randomize()
	_player = get_node(player_path) as Player
	var shape := _player.get_node("CollisionShape3D") as CollisionShape3D
	if shape != null and shape.shape is SphereShape3D:
		_player_radius = (shape.shape as SphereShape3D).radius
	_build_pools()
	restart()


func _physics_process(delta: float) -> void:
	if _fire_button == null or not is_instance_valid(_fire_button):
		_fire_button = get_tree().get_first_node_in_group("fire_button") as FireButton
		if _fire_button != null:
			_fire_button.touch_started.connect(_on_touch_started)
	run_time += delta
	if state == State.PLAYING:
		_update_protection(delta)
		_update_guns(delta)
		_update_spawner(delta)
	else:
		_over_time += delta
		_check_restart()
	_move_shots(delta)
	_move_drones(delta)
	_resolve_shot_hits()
	if state == State.PLAYING:
		_resolve_contacts()
	_update_effects(delta)


## Starts a fresh run: full lives, no score, an empty sky and the jet back home.
func restart() -> void:
	clear_field()
	state = State.PLAYING
	score = 0
	lives = START_LIVES
	kills = 0
	shots_fired = 0
	run_time = 0.0
	_spawn_timer = FIRST_SPAWN_DELAY
	_fire_cooldown = 0.0
	_protection = 0.0
	_over_time = 0.0
	_touch_restart = false
	_player.position = PLAYER_START
	_player.velocity = Vector2.ZERO
	(_player.get_node("BankPivot") as Node3D).rotation = Vector3.ZERO
	_player.visible = true
	_player.set_physics_process(true)
	_player.reset_physics_interpolation()
	print("RUN start")
	run_started.emit()
	score_changed.emit(score)
	lives_changed.emit(lives)


## Removes every shot, drone and effect, leaving the run state alone.
func clear_field() -> void:
	for shot in _shots:
		shot.visible = false
	for drone in _drones:
		drone.visible = false
	for burst in _bursts:
		burst.visible = false
	for flash in _flashes:
		flash.visible = false


## Turns the drone spawner on or off. The automated checks turn it off.
func set_spawning(on: bool) -> void:
	_spawning = on


## True while the jet blinks after a hit and cannot be hit again.
func is_protected() -> bool:
	return _protection > 0.0


## True when fire or a tap may restart a finished run.
func restart_unlocked() -> bool:
	return state == State.GAME_OVER and _over_time >= RESTART_LOCKOUT


## Puts a drone at `at` on the gameplay plane, or returns null when all are flying.
func spawn_drone(at: Vector2) -> Node3D:
	for i in _drones.size():
		var drone := _drones[i]
		if not drone.visible:
			drone.position = Vector3(at.x, at.y, 0.0)
			drone.visible = true
			drone.reset_physics_interpolation()
			_drone_from[i] = at
			return drone
	return null


func active_shots() -> Array[MeshInstance3D]:
	var flying: Array[MeshInstance3D] = []
	for shot in _shots:
		if shot.visible:
			flying.append(shot)
	return flying


func active_drones() -> Array[Node3D]:
	var flying: Array[Node3D] = []
	for drone in _drones:
		if drone.visible:
			flying.append(drone)
	return flying


func active_bursts() -> int:
	var count := 0
	for burst in _bursts:
		if burst.visible:
			count += 1
	return count


func shot_pool_size() -> int:
	return _shots.size()


func drone_pool_size() -> int:
	return _drones.size()


## Seconds between drones at `time` seconds into a run.
static func spawn_interval(time: float) -> float:
	return lerpf(SPAWN_INTERVAL_START, SPAWN_INTERVAL_MIN, clampf(time / SPAWN_RAMP_TIME, 0.0, 1.0))


## True when a circle moving from `from` to `to` touches a circle of the given
## radius at the origin. Both are relative to the target, so its own motion
## during the tick is already taken into account.
static func sweep_hits(from: Vector2, to: Vector2, radius: float) -> bool:
	var path := to - from
	var length_squared := path.length_squared()
	var t := 0.0
	if length_squared > 0.0:
		t = clampf(-from.dot(path) / length_squared, 0.0, 1.0)
	return (from + path * t).length_squared() <= radius * radius


func _fire_held() -> bool:
	if Input.is_action_pressed("fire"):
		return true
	return _fire_button != null and _fire_button.is_held()


func _update_guns(delta: float) -> void:
	if not _fire_held():
		_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
		return
	_fire_cooldown -= delta
	if _fire_cooldown > 0.0:
		return
	_fire_cooldown += FIRE_INTERVAL
	var centre := _player_position()
	for muzzle in MUZZLES:
		_fire_shot(centre + muzzle)
	_flash_time = MUZZLE_FLASH_TIME


func _fire_shot(at: Vector2) -> void:
	for i in _shots.size():
		var shot := _shots[i]
		if not shot.visible:
			shot.position = Vector3(at.x, at.y, 0.0)
			shot.visible = true
			shot.reset_physics_interpolation()
			_shot_from[i] = at
			shots_fired += 1
			return


func _update_spawner(delta: float) -> void:
	if not _spawning:
		return
	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return
	_spawn_timer += spawn_interval(run_time)
	spawn_drone(Vector2(rng.randf_range(-SPAWN_X_RANGE, SPAWN_X_RANGE), TOP_Y))


func _update_protection(delta: float) -> void:
	if _protection <= 0.0:
		return
	_protection = maxf(_protection - delta, 0.0)
	# A blink of the small jet only, never the whole screen.
	_player.visible = _protection == 0.0 or fmod(_protection * BLINK_HZ, 1.0) >= 0.5


func _move_shots(delta: float) -> void:
	for i in _shots.size():
		var shot := _shots[i]
		if not shot.visible:
			continue
		_shot_from[i] = Vector2(shot.position.x, shot.position.y)
		shot.position.y += SHOT_SPEED * delta
		if shot.position.y > TOP_Y:
			shot.visible = false


func _move_drones(delta: float) -> void:
	for i in _drones.size():
		var drone := _drones[i]
		if not drone.visible:
			continue
		_drone_from[i] = Vector2(drone.position.x, drone.position.y)
		drone.position.y -= DRONE_SPEED * delta
		# A drone that gets past costs nothing; it just leaves.
		if drone.position.y < BOTTOM_Y:
			drone.visible = false


func _resolve_shot_hits() -> void:
	var reach := DRONE_RADIUS + SHOT_RADIUS
	for d in _drones.size():
		var drone := _drones[d]
		if not drone.visible:
			continue
		var drone_at := Vector2(drone.position.x, drone.position.y)
		for s in _shots.size():
			var shot := _shots[s]
			if not shot.visible:
				continue
			var shot_at := Vector2(shot.position.x, shot.position.y)
			if sweep_hits(_shot_from[s] - _drone_from[d], shot_at - drone_at, reach):
				shot.visible = false
				_kill_drone(drone)
				# The drone is gone, so other shots this tick fly on and score nothing.
				break


func _kill_drone(drone: Node3D) -> void:
	drone.visible = false
	kills += 1
	score += KILL_SCORE
	best_score = maxi(best_score, score)
	_start_burst(Vector2(drone.position.x, drone.position.y), 1.0)
	print("RUN kill score=%d" % score)
	score_changed.emit(score)


func _resolve_contacts() -> void:
	if is_protected():
		return
	var reach := DRONE_RADIUS + _player_radius
	var player_at := _player_position()
	for drone in _drones:
		if not drone.visible:
			continue
		if Vector2(drone.position.x, drone.position.y).distance_to(player_at) > reach:
			continue
		# The drone breaks up on the jet; the player earns nothing for it.
		drone.visible = false
		_start_burst(Vector2(drone.position.x, drone.position.y), 1.0)
		_lose_life()
		return


func _lose_life() -> void:
	lives -= 1
	print("RUN hit lives=%d" % lives)
	player_hit.emit(lives)
	lives_changed.emit(lives)
	if lives <= 0:
		_end_run()
		return
	_protection = PROTECTION_TIME


func _end_run() -> void:
	state = State.GAME_OVER
	_over_time = 0.0
	_protection = 0.0
	best_score = maxi(best_score, score)
	_start_burst(_player_position(), 2.0)
	_player.visible = false
	_player.velocity = Vector2.ZERO
	_player.set_physics_process(false)
	print("RUN over score=%d" % score)
	run_ended.emit(score)


func _check_restart() -> void:
	if Input.is_action_just_pressed("restart"):
		restart()
	elif restart_unlocked() and (Input.is_action_just_pressed("fire") or _touch_restart):
		restart()
	_touch_restart = false


func _on_touch_started() -> void:
	if restart_unlocked():
		_touch_restart = true


func _update_effects(delta: float) -> void:
	_flash_time = maxf(_flash_time - delta, 0.0)
	var flashing := _flash_time > 0.0 and state == State.PLAYING
	var centre := _player_position()
	for i in _flashes.size():
		var flash := _flashes[i]
		flash.visible = flashing
		flash.position = Vector3(centre.x + MUZZLES[i].x, centre.y + MUZZLES[i].y, 0.3)
	for i in _bursts.size():
		var burst := _bursts[i]
		if not burst.visible:
			continue
		_burst_age[i] += delta
		var progress := _burst_age[i] / BURST_TIME
		if progress >= 1.0:
			burst.visible = false
			continue
		burst.scale = Vector3.ONE * lerpf(0.4, 1.6, progress) * _burst_size[i]
		var material := burst.material_override as StandardMaterial3D
		material.albedo_color.a = 1.0 - progress * progress


func _start_burst(at: Vector2, size: float) -> void:
	for i in _bursts.size():
		var burst := _bursts[i]
		if burst.visible:
			continue
		burst.position = Vector3(at.x, at.y, 0.5)
		burst.scale = Vector3.ONE * 0.4 * size
		burst.visible = true
		burst.reset_physics_interpolation()
		_burst_age[i] = 0.0
		_burst_size[i] = size
		return


func _player_position() -> Vector2:
	return Vector2(_player.position.x, _player.position.y)


func _build_pools() -> void:
	var shot_mesh := CapsuleMesh.new()
	shot_mesh.radius = 0.09
	shot_mesh.height = 0.6
	shot_mesh.radial_segments = 8
	shot_mesh.rings = 2
	shot_mesh.material = _flat_material(SHOT_COLOUR)
	for i in SHOT_POOL_SIZE:
		var shot := MeshInstance3D.new()
		shot.name = "Shot%d" % i
		shot.mesh = shot_mesh
		shot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shot.visible = false
		add_child(shot)
		_shots.append(shot)
	_shot_from.resize(SHOT_POOL_SIZE)

	var hull_mesh := PrismMesh.new()
	hull_mesh.size = Vector3(1.3, 1.1, 0.25)
	var hull_material := StandardMaterial3D.new()
	hull_material.albedo_color = DRONE_HULL_COLOUR
	hull_mesh.material = hull_material
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.18
	core_mesh.height = 0.36
	core_mesh.radial_segments = 12
	core_mesh.rings = 6
	core_mesh.material = _flat_material(DRONE_CORE_COLOUR)
	for i in DRONE_POOL_SIZE:
		var drone := Node3D.new()
		drone.name = "Drone%d" % i
		var hull := MeshInstance3D.new()
		hull.name = "Hull"
		hull.mesh = hull_mesh
		# A prism's point is at its top; turn it to point down, the way it flies.
		hull.rotation.z = PI
		hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		drone.add_child(hull)
		var core := MeshInstance3D.new()
		core.name = "Core"
		core.mesh = core_mesh
		core.position = Vector3(0.0, 0.12, 0.2)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		drone.add_child(core)
		drone.visible = false
		add_child(drone)
		_drones.append(drone)
	_drone_from.resize(DRONE_POOL_SIZE)

	var burst_mesh := SphereMesh.new()
	burst_mesh.radius = 0.5
	burst_mesh.height = 1.0
	burst_mesh.radial_segments = 16
	burst_mesh.rings = 8
	for i in BURST_POOL_SIZE:
		var burst := MeshInstance3D.new()
		burst.name = "Burst%d" % i
		burst.mesh = burst_mesh
		# Each burst fades on its own, so each has its own material.
		var material := _flat_material(BURST_COLOUR)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		burst.material_override = material
		burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		burst.visible = false
		add_child(burst)
		_bursts.append(burst)
	_burst_age.resize(BURST_POOL_SIZE)
	_burst_size.resize(BURST_POOL_SIZE)

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.16
	flash_mesh.height = 0.32
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	flash_mesh.material = _flat_material(Color(1.0, 0.95, 0.7))
	for i in MUZZLES.size():
		var flash := MeshInstance3D.new()
		flash.name = "MuzzleFlash%d" % i
		flash.mesh = flash_mesh
		flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.visible = false
		add_child(flash)
		_flashes.append(flash)


func _flat_material(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = colour
	return material
