class_name Loadout
extends RefCounted
## What the jet is in this run: its plane (planes.gd) and its gear (catalog.gd),
## and what they add up to. Plain data without nodes. Game owns one, changes it when
## the player buys or equips something, and hands the totals to Player and Guns,
## which know nothing about the shop.
##
## Every total is worked out from the plane and the levels held, so switching planes
## back and forth can never stack anything.

var plane := Planes.NIGHTHAWK
## The weapon module bought this run (#74), or "".
var module := ""

var _steps: Dictionary[String, int] = {}


## The start of a run: the given plane without gear.
func reset(with_plane := Planes.NIGHTHAWK) -> void:
	plane = with_plane
	module = ""
	_steps.clear()


## How many levels of this gear the jet has.
func step(id: String) -> int:
	return _steps.get(id, 0)


func is_full(id: String) -> bool:
	return step(id) >= int(Catalog.GEAR[id]["steps"])


## Adds one level; false (and no change) when it is full.
func upgrade(id: String) -> bool:
	if is_full(id):
		return false
	_steps[id] = step(id) + 1
	return true


## Takes gear away again: the shield when it is used up.
func remove(id: String) -> void:
	_steps.erase(id)


## The same gear on another plane, to look at it without changing this one.
func with_plane(id: String) -> Loadout:
	var other := without_gear(id)
	other._steps = _steps.duplicate()
	other.module = module
	return other


## A plane as it is bought, with no gear.
func without_gear(id: String) -> Loadout:
	var other := Loadout.new()
	other.plane = id
	return other


## Units a second at full stick.
func speed() -> float:
	return Player.SPEED * _plane_number("speed") * (1.0 + Catalog.ENGINE_SPEED * step(Catalog.ENGINE)
			+ Catalog.HANDLING_SPEED * step(Catalog.HANDLING))


## Whether this plane fires in bursts.
func is_burst() -> bool:
	return Planes.stats(plane).get("burst", false)


## A plane that fires one stream down the middle has no gun for a module to move.
func is_single_stream() -> bool:
	return is_burst()


## The module that is working now: a held one rests while a single-stream plane flies.
func active_module() -> String:
	return "" if is_single_stream() else module


## Seconds between two volleys, or for a burst plane the recovery between two bursts.
func fire_interval() -> float:
	var base := Guns.BURST_RECOVERY if is_burst() else Guns.FIRE_INTERVAL
	return base * _plane_number("interval") * pow(Catalog.RAPID_INTERVAL, step(Catalog.RAPID))


## Which entry of Guns.MUZZLE_STEPS fires.
func gun_step() -> int:
	return mini(int(_plane_number("guns")), Guns.MUZZLE_STEPS.size() - 1)


## Guns that fire in one volley, without twin shots.
func gun_count() -> int:
	if Loaners.has(plane):
		return Loaners.TABLE[plane]["muzzles"].size()
	return Guns.BURST_VOLLEYS[0].size() if is_burst() else Guns.MUZZLE_STEPS[gun_step()].size()


## The guns of a Storm Run loaner (Loaners.pattern), or empty for a plane of the table.
func pattern() -> Dictionary:
	return Loaners.pattern(plane)


## Seconds a volley, taken over a long press.
func volley_interval() -> float:
	if not is_burst():
		return fire_interval()
	var volleys := Guns.BURST_VOLLEYS.size()
	return (Guns.BURST_SPACING * (volleys - 1) + fire_interval()) / volleys


## Hit radius of one bolt.
func shot_radius() -> float:
	return Catalog.CANNON_RADIUS if step(Catalog.CANNON) > 0 else Guns.SHOT_RADIUS


func boss_damage() -> int:
	return Catalog.CANNON_BOSS_DAMAGE if step(Catalog.CANNON) > 0 else 1


## How long a crystal's twin shots last.
func twin_time() -> float:
	return Guns.TWIN_TIME + _plane_number("twin_seconds")


## Seconds from the start of a barrel roll until the next one can start.
func roll_wait() -> float:
	return Player.ROLL_WAIT - _plane_number("roll_seconds") - Catalog.HANDLING_ROLL_SECONDS * step(Catalog.HANDLING)


func _plane_number(key: String) -> float:
	return float(Planes.stats(plane)[key])
