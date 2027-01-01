class_name AutoPilot
extends RefCounted
## A pilot for the automated checks: it flies the jet sideways through everything on
## the screen, with or without firing. The game itself never uses it.
##
## It proves that a way through exists. It looks LOOK_AHEAD seconds ahead at what is
## already on the screen (never at the level data), works out from the far end back
## which places are safe at every moment, and flies to the safe place nearest to
## where it wants to be. To leave room for a person it keeps MARGIN away from every
## ship and uses only part of the jet's speed (`effort`).

const LOOK_AHEAD := 1.8
const TIME_STEP := 0.05
const CELL := 0.1
const MARGIN := 0.15
## Physics ticks between two plans; in between it flies to the last one.
const PLAN_EVERY := 3

## The part of the jet's top speed it uses.
var effort := 0.8

var _game: Game
var _player: Player
var _player_radius := 0.0
var _cells := 0
var _left := 0.0
var _ticks := 0
var _target := 0.0


func _init(game: Game, player: Player) -> void:
	_game = game
	_player = player
	_player_radius = (player.get_node("CollisionShape3D").shape as SphereShape3D).radius
	_left = Playfield.PLAYER_BOUNDS.position.x
	_cells = roundi(Playfield.PLAYER_BOUNDS.size.x / CELL) + 1


## Moves the jet by one physics tick of 1/60 s towards `wanted`, or around what is
## in the way. NAN stays where it is. Call it before the tick.
func fly(wanted := NAN) -> void:
	if _ticks % PLAN_EVERY == 0:
		_target = _plan(_player.position.x if is_nan(wanted) else wanted)
	_ticks += 1
	_player.position.x = move_toward(_player.position.x, _target, _player.top_speed * effort / 60.0)


## Where a gunner wants to be: under a falling crystal or weapon, then the open eye, then the
## lowest ship that can still be shot. NAN when there is nothing to do.
func best_target() -> float:
	for crystal in _game.crystals.active():
		return crystal.position.x
	for weapon in _game.crystals.active_weapons():
		return weapon.position.x
	if _game.boss.is_active():
		return _game.boss.position.x
	var at := NAN
	var lowest := INF
	for ship in _game.enemies.alive():
		if ship.position.y > _player.position.y + 2.0 and ship.position.y < lowest:
			lowest = ship.position.y
			at = ship.position.x
	return at


func _plan(wanted: float) -> float:
	var steps := roundi(LOOK_AHEAD / TIME_STEP)
	var blocked: Array[PackedByteArray] = []
	for i in steps:
		var row := PackedByteArray()
		row.resize(_cells)
		blocked.append(row)
	for ship in _game.enemies.alive():
		for i in steps:
			_block(blocked[i], _ship_ahead(ship, (i + 1) * TIME_STEP), ship.radius)
	for i in steps:
		for danger in _game.boss.forecast((i + 1) * TIME_STEP):
			_block(blocked[i], Vector2(danger.x, danger.y), danger.z)
	for bolt: Array in _game.enemies.bolts():
		for i in steps:
			_block(blocked[i], bolt[0] + Vector2(0.0, -1.0) * bolt[1] * (i + 1) * TIME_STEP, Enemies.BOLT_RADIUS)
	# A marked lane is a bolt that has not left yet.
	for ship in _game.enemies.alive():
		var sniper := ship as Sniper
		if sniper == null or sniper.time_to_fire() < 0.0:
			continue
		var muzzle := Vector2(sniper.position.x,
				minf(sniper.position.y, Sniper.HOVER_Y) - Sniper.MUZZLE)
		for i in steps:
			var since := (i + 1) * TIME_STEP - sniper.time_to_fire()
			if since >= 0.0:
				_block(blocked[i], muzzle + Vector2(0.0, -1.0) * Sniper.BOLT_SPEED * sniper.pace * since,
						Enemies.BOLT_RADIUS)

	# From the last moment back: a place is safe when nothing is there and a safe
	# place of the next moment is within reach.
	var reach := int(_player.top_speed * effort * TIME_STEP / CELL)
	var safe := blocked[steps - 1]
	for i in range(steps - 2, -1, -1):
		var now := blocked[i]
		for cell in _cells:
			if now[cell] == 0:
				now[cell] = 1
				for next in range(maxi(cell - reach, 0), mini(cell + reach, _cells - 1) + 1):
					if safe[next] == 0:
						now[cell] = 0
						break
		safe = now
	var here := roundi((_player.position.x - _left) / CELL)
	var goal := clampi(roundi((wanted - _left) / CELL), 0, _cells - 1)
	var best := -1
	for cell in range(maxi(here - reach, 0), mini(here + reach, _cells - 1) + 1):
		if safe[cell] == 0 and (best < 0 or absi(cell - goal) < absi(best - goal)):
			best = cell
	return _player.position.x if best < 0 else _left + best * CELL


func _block(row: PackedByteArray, at: Vector2, radius: float) -> void:
	var reach := radius + _player_radius + MARGIN
	var down := at.y - _player.position.y
	if absf(down) >= reach:
		return
	var side := sqrt(reach * reach - down * down)
	for cell in range(maxi(ceili((at.x - side - _left) / CELL), 0),
			mini(floori((at.x + side - _left) / CELL), _cells - 1) + 1):
		row[cell] = 1


## Where a ship will be, as far as a player could know it now: a Diver that has not
## locked on yet just hovers.
func _ship_ahead(ship: Enemy, seconds: float) -> Vector2:
	if ship is Scout:
		var scout := ship as Scout
		return Vector2(scout._centre_x + Scout.sway_offset(scout.sway, scout._age + seconds),
				scout.position.y - scout._speed * seconds)
	if ship is Weaver:
		return (ship as Weaver).ahead(seconds)
	if ship is Sniper:
		return ship.at()
	var diver := ship as Diver
	if diver == null:
		# A Skimmer and a Beacon (#79) are drawn as they are: the lane and the mark are
		# what the pilot reads, and a Skimmer's hull is blocked from the lane below.
		return ship.at()
	match diver.phase:
		Diver.Phase.LOCK:
			var diving := maxf(seconds - (Diver.LOCK_TIME - diver._phase_time), 0.0)
			return diver.at() + diver.dive_direction * diver._dive_speed * diving
		Diver.Phase.DIVE:
			return diver.at() + diver.dive_direction * diver._dive_speed * seconds
		_:
			return diver.at()
