class_name Game
extends Node3D
## The arcade loop: the player's shots, the Vesper waves, the crystal and twin
## shots, the boss, score, lives, game over, victory and restart.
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
## What happens when is split three ways: Mission (scripts/mission.gd) decides
## which scouts appear and when, Boss (scripts/boss.gd) runs the eye and its
## pulses, and this class moves things, resolves hits and keeps score. Tuning
## lives with each owner; docs/MISSION.md lists every number.
##
## One physics tick, in order: guns, mission, boss and twin timer; then every
## shot, scout and crystal moves; then shots are resolved (scouts, then the boss,
## which may win the run); then, only if the run is still going, the jet's
## contacts (crystals, scouts, pulses, boss body). So when a shot that defeats the
## boss lands in the same tick as a fatal contact, victory wins.
##
## Every run event is also printed on one "RUN ..." line, which the browser play
## test (tools/play_check.cjs) reads.

signal run_started
signal score_changed(score: int)
signal lives_changed(lives: int)
## The player lost a life; `lives` is what is left.
signal player_hit(lives: int)
signal run_ended(score: int)
## The boss fell; `score` is the final score.
signal victory(score: int)
## Twin shots turned on (a crystal was collected) or off (the time ran out).
signal twin_changed(active: bool)
## The mission moved on: "GET READY", "WAVE 2", "WAVE 2 CLEAR" or "BOSS".
signal stage_changed(text: String)

enum State { PLAYING, GAME_OVER, VICTORY }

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
## Twin shots: a crystal adds a second, outer pair of guns for this long. Picking
## up another one while it runs starts the time over; it never stacks.
const TWIN_TIME := 8.0
const TWIN_MUZZLES: Array[Vector2] = [Vector2(-0.85, 0.5), Vector2(0.85, 0.5)]
const CRYSTAL_POOL_SIZE := 4
const CRYSTAL_SPEED := 3.5
const CRYSTAL_RADIUS := 0.45
const BOSS_SCORE := 250

## The alien scout every drone looks like; see docs/ENEMY_VESPER_SCOUT.md.
const DRONE_VISUAL := preload("res://assets/enemies/vesper_scout/vesper_scout_visual.tscn")
const SHOT_COLOUR := Color(1.0, 0.8, 0.2)
const TWIN_SHOT_COLOUR := Color(0.4, 0.95, 1.0)
const CRYSTAL_COLOUR := Color(0.35, 1.0, 0.95)
const CARRIER_COLOUR := Color(1.0, 0.85, 0.2)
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
## Scouts the mission wanted but the pool had no room for. Always 0 in a good run.
var drones_skipped := 0
## The waves and breathers, and the boss; both are children of the run.
var mission := Mission.new()
var boss: Boss

var _player: Player
var _player_radius := 0.22
var _spawning := true
var _twin_time := 0.0
var _fire_cooldown := 0.0
var _protection := 0.0
var _over_time := 0.0
var _touch_restart := false
var _fire_button: FireButton

var _shots: Array[MeshInstance3D] = []
var _shot_from: PackedVector2Array = []
var _drones: Array[Node3D] = []
var _drone_from: PackedVector2Array = []
var _drone_vx: PackedFloat32Array = []
var _drone_carrier: PackedByteArray = []
var _crystals: Array[MeshInstance3D] = []
var _twin_material: StandardMaterial3D
var _bursts: Array[MeshInstance3D] = []
var _burst_age: PackedFloat32Array = []
var _burst_size: PackedFloat32Array = []
var _flashes: Array[MeshInstance3D] = []
var _flash_time := 0.0


func _ready() -> void:
	_player = get_node(player_path) as Player
	var shape := _player.get_node("CollisionShape3D") as CollisionShape3D
	if shape != null and shape.shape is SphereShape3D:
		_player_radius = (shape.shape as SphereShape3D).radius
	_build_pools()
	boss = Boss.new()
	boss.name = "Boss"
	add_child(boss)
	mission.scout_requested.connect(_on_scout_requested)
	mission.wave_started.connect(func(_n: int) -> void: _announce_stage())
	mission.breather_started.connect(func(_n: int) -> void: _announce_stage())
	mission.boss_called.connect(_on_boss_called)
	boss.phase_changed.connect(_on_boss_phase_changed)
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
		_update_mission(delta)
		_update_twin(delta)
		boss.update(delta)
	else:
		# A finished run freezes the boss and its pulses where they are.
		_over_time += delta
		_check_restart()
	_move_shots(delta)
	_move_drones(delta)
	_move_crystals(delta)
	_resolve_shot_hits()
	_resolve_boss_hits()
	if state == State.PLAYING:
		_resolve_contacts()
	_update_effects(delta)


## Starts a fresh run: full lives, no score, an empty sky, wave 1 next and the
## jet back home.
func restart() -> void:
	clear_field()
	state = State.PLAYING
	score = 0
	lives = START_LIVES
	kills = 0
	shots_fired = 0
	run_time = 0.0
	drones_skipped = 0
	mission.reset()
	_set_twin(0.0)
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
	_announce_stage()
	score_changed.emit(score)
	lives_changed.emit(lives)


## Removes every shot, scout, crystal, pulse and effect, leaving the run state alone.
func clear_field() -> void:
	for shot in _shots:
		shot.visible = false
	for drone in _drones:
		drone.visible = false
	for crystal in _crystals:
		crystal.visible = false
	if boss != null:
		boss.reset()
	for burst in _bursts:
		burst.visible = false
	for flash in _flashes:
		flash.visible = false


## Turns the mission on or off (no scouts are called while it is off). The
## automated checks turn it off to place scouts by hand.
func set_spawning(on: bool) -> void:
	_spawning = on


## Jumps the mission to a wave (1 to 3), or to the boss for a larger number, from
## a clean sky. For the automated checks and the picture tool; the normal game
## never calls it.
func skip_to_wave(number: int) -> void:
	for drone in _drones:
		drone.visible = false
	for crystal in _crystals:
		crystal.visible = false
	mission.skip_to(number)
	_announce_stage()


## True while twin shots are on.
func twin_active() -> bool:
	return _twin_time > 0.0


func twin_time_left() -> float:
	return _twin_time


## True while the jet blinks after a hit and cannot be hit again.
func is_protected() -> bool:
	return _protection > 0.0


## True when fire or a tap may restart a finished run.
func restart_unlocked() -> bool:
	return state != State.PLAYING and _over_time >= RESTART_LOCKOUT


## Puts a scout at `at` on the gameplay plane, or returns null when all are
## flying. `drift` is its sideways speed; a `carrier` is marked and drops a
## crystal if a shot destroys it.
func spawn_drone(at: Vector2, drift := 0.0, carrier := false) -> Node3D:
	for i in _drones.size():
		var drone := _drones[i]
		if not drone.visible:
			drone.position = Vector3(at.x, at.y, 0.0)
			drone.visible = true
			drone.reset_physics_interpolation()
			_drone_from[i] = at
			_drone_vx[i] = drift
			_drone_carrier[i] = 1 if carrier else 0
			drone.get_node("Mark").visible = carrier
			return drone
	return null


## True when `drone` is a marked crystal carrier.
func is_carrier(drone: Node3D) -> bool:
	return _drone_carrier[_drones.find(drone)] == 1


func active_crystals() -> Array[MeshInstance3D]:
	var falling: Array[MeshInstance3D] = []
	for crystal in _crystals:
		if crystal.visible:
			falling.append(crystal)
	return falling


func crystal_pool_size() -> int:
	return _crystals.size()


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
		_fire_shot(centre + muzzle, false)
	if twin_active():
		for muzzle in TWIN_MUZZLES:
			_fire_shot(centre + muzzle, true)
	_flash_time = MUZZLE_FLASH_TIME


func _fire_shot(at: Vector2, twin: bool) -> void:
	for i in _shots.size():
		var shot := _shots[i]
		if not shot.visible:
			shot.material_override = _twin_material if twin else null
			shot.position = Vector3(at.x, at.y, 0.0)
			shot.visible = true
			shot.reset_physics_interpolation()
			_shot_from[i] = at
			shots_fired += 1
			return


func _update_mission(delta: float) -> void:
	if _spawning:
		mission.update(delta, active_drones().size())


func _update_twin(delta: float) -> void:
	if _twin_time > 0.0:
		_set_twin(maxf(_twin_time - delta, 0.0))


func _set_twin(time: float) -> void:
	var was_active := _twin_time > 0.0
	_twin_time = time
	if (time > 0.0) != was_active:
		print("RUN twin %s" % ("on" if time > 0.0 else "off"))
		twin_changed.emit(time > 0.0)


func _on_scout_requested(at: Vector2, drift: float, carrier: bool) -> void:
	if spawn_drone(at, drift, carrier) == null:
		drones_skipped += 1


func _announce_stage() -> void:
	print("RUN stage=%s" % mission.status_text())
	stage_changed.emit(mission.status_text())


func _on_boss_called() -> void:
	boss.start()
	_announce_stage()


func _on_boss_phase_changed(phase: Boss.Phase) -> void:
	print("RUN boss %s" % Boss.Phase.keys()[phase].to_lower())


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
		drone.position.x += _drone_vx[i] * delta
		# A drone that gets past costs nothing; it just leaves, and a carrier that
		# gets away takes its crystal with it.
		if drone.position.y < BOTTOM_Y:
			drone.visible = false


func _move_crystals(delta: float) -> void:
	for crystal in _crystals:
		if not crystal.visible:
			continue
		crystal.position.y -= CRYSTAL_SPEED * delta
		crystal.rotation.y += 3.0 * delta
		if crystal.position.y < BOTTOM_Y:
			crystal.visible = false


func _drop_crystal(at: Vector2) -> void:
	for crystal in _crystals:
		if not crystal.visible:
			crystal.position = Vector3(at.x, at.y, 0.0)
			crystal.visible = true
			crystal.reset_physics_interpolation()
			print("RUN crystal dropped")
			return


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
				_kill_drone(drone, _drone_carrier[d] == 1)
				# The drone is gone, so other shots this tick fly on and score nothing.
				break


## A boss hit by a shot: the shield turns it away, an open eye takes the damage.
func _resolve_boss_hits() -> void:
	if state != State.PLAYING or not boss.is_active():
		return
	var boss_at := Vector2(boss.position.x, boss.position.y)
	var reach := Boss.RADIUS + SHOT_RADIUS
	for s in _shots.size():
		var shot := _shots[s]
		if not shot.visible:
			continue
		var shot_at := Vector2(shot.position.x, shot.position.y)
		if not sweep_hits(_shot_from[s] - boss.position_from, shot_at - boss_at, reach):
			continue
		shot.visible = false
		match boss.take_hit():
			Boss.Hit.DAMAGE:
				_start_burst(shot_at, 0.35)
			Boss.Hit.DEFEATED:
				_win(boss_at)
				return


func _win(boss_at: Vector2) -> void:
	state = State.VICTORY
	_over_time = 0.0
	_protection = 0.0
	_player.visible = true
	score += BOSS_SCORE
	best_score = maxi(best_score, score)
	_set_twin(0.0)
	_start_burst(boss_at, 3.0)
	print("RUN victory score=%d" % score)
	victory.emit(score)
	score_changed.emit(score)


func _kill_drone(drone: Node3D, carrier: bool) -> void:
	drone.visible = false
	if carrier:
		_drop_crystal(Vector2(drone.position.x, drone.position.y))
	kills += 1
	score += KILL_SCORE
	best_score = maxi(best_score, score)
	_start_burst(Vector2(drone.position.x, drone.position.y), 1.0)
	print("RUN kill score=%d" % score)
	score_changed.emit(score)


func _resolve_contacts() -> void:
	var player_at := _player_position()
	for crystal in _crystals:
		if crystal.visible and Vector2(crystal.position.x, crystal.position.y).distance_to(player_at) \
				<= CRYSTAL_RADIUS + _player_radius:
			crystal.visible = false
			_set_twin(TWIN_TIME)
			print("RUN crystal collected")
	# A hit leaves the jet immune for a moment; it takes nothing and spends nothing.
	if is_protected():
		return
	var reach := DRONE_RADIUS + _player_radius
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
	if boss.pulse_touches(player_at, _player_radius) or boss.body_touches(player_at, _player_radius):
		_lose_life()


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
	_set_twin(0.0)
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
	_twin_material = _flat_material(TWIN_SHOT_COLOUR)
	for i in SHOT_POOL_SIZE:
		var shot := MeshInstance3D.new()
		shot.name = "Shot%d" % i
		shot.mesh = shot_mesh
		shot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shot.visible = false
		add_child(shot)
		_shots.append(shot)
	_shot_from.resize(SHOT_POOL_SIZE)

	for i in DRONE_POOL_SIZE:
		var drone := Node3D.new()
		drone.name = "Drone%d" % i
		# Movement and hits stay on the Drone node; the ship is only its looks.
		var ship := DRONE_VISUAL.instantiate()
		ship.name = "Ship"
		drone.add_child(ship)
		drone.add_child(_build_carrier_mark())
		drone.visible = false
		add_child(drone)
		_drones.append(drone)
	_drone_from.resize(DRONE_POOL_SIZE)
	_drone_vx.resize(DRONE_POOL_SIZE)
	_drone_carrier.resize(DRONE_POOL_SIZE)

	var crystal_mesh := SphereMesh.new()
	crystal_mesh.radius = CRYSTAL_RADIUS
	crystal_mesh.height = CRYSTAL_RADIUS * 2.6
	crystal_mesh.radial_segments = 4
	crystal_mesh.rings = 2
	crystal_mesh.material = _flat_material(CRYSTAL_COLOUR)
	for i in CRYSTAL_POOL_SIZE:
		var crystal := MeshInstance3D.new()
		crystal.name = "Crystal%d" % i
		crystal.mesh = crystal_mesh
		crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crystal.visible = false
		add_child(crystal)
		_crystals.append(crystal)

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


## The marking of a crystal carrier: a gold ring around the scout, with a gold
## diamond on its back. Shape, not just colour.
func _build_carrier_mark() -> Node3D:
	var mark := Node3D.new()
	mark.name = "Mark"
	mark.visible = false
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.72
	ring_mesh.outer_radius = 0.86
	ring_mesh.rings = 20
	ring_mesh.ring_segments = 6
	ring_mesh.material = _flat_material(CARRIER_COLOUR)
	ring.mesh = ring_mesh
	ring.rotation.x = PI / 2.0
	ring.position.z = 0.3
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.add_child(ring)
	var gem := MeshInstance3D.new()
	var gem_mesh := SphereMesh.new()
	gem_mesh.radius = 0.22
	gem_mesh.height = 0.6
	gem_mesh.radial_segments = 4
	gem_mesh.rings = 2
	gem_mesh.material = _flat_material(CARRIER_COLOUR)
	gem.mesh = gem_mesh
	gem.position.z = 0.6
	gem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.add_child(gem)
	return mark


func _flat_material(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = colour
	return material
