class_name Loadout
extends RefCounted
## What the jet is in this run: its plane (planes.gd) and its upgrades (upgrades.gd),
## and what they add up to. Plain data without nodes. Game owns one, changes it when
## the player picks something in the hangar, and hands the totals to Player and Guns,
## which know nothing about planes or upgrades.

var plane := Planes.NIGHTHAWK

var _steps: Dictionary[String, int] = {}


## The start of a run: the Nighthawk without upgrades.
func reset() -> void:
	plane = Planes.NIGHTHAWK
	_steps.clear()


## How many steps of this upgrade the jet has.
func step(id: String) -> int:
	return _steps.get(id, 0)


## True when one more step does nothing for this jet. A plane that brings guns along
## is full one step sooner, so no pick is ever wasted.
func is_full(id: String) -> bool:
	return step(id) >= Upgrades.steps(id) or (id == Upgrades.GUNS and gun_step() == Guns.MUZZLE_STEPS.size() - 1)


## True when no upgrade can be picked any more.
func is_complete() -> bool:
	return Upgrades.ids().all(is_full)


## Adds one step; false (and no change) when the upgrade is full.
func upgrade(id: String) -> bool:
	if is_full(id):
		return false
	_steps[id] = step(id) + 1
	return true


## Units a second at full stick.
func speed() -> float:
	return Player.SPEED * _plane_number("speed") * (1.0 + Upgrades.ENGINE_SPEED * step(Upgrades.ENGINE))


## Seconds between two volleys.
func fire_interval() -> float:
	return Guns.FIRE_INTERVAL * _plane_number("interval") * pow(Upgrades.RAPID_INTERVAL, step(Upgrades.RAPID))


## Which entry of Guns.MUZZLE_STEPS fires; the last one is the most a jet can have.
func gun_step() -> int:
	return mini(int(_plane_number("guns")) + step(Upgrades.GUNS), Guns.MUZZLE_STEPS.size() - 1)


## How long a crystal's twin shots last.
func twin_time() -> float:
	return Guns.TWIN_TIME + _plane_number("twin_seconds") + Upgrades.TWIN_SECONDS * step(Upgrades.TWIN)


## Seconds from the start of a barrel roll until the next one can start.
func roll_wait() -> float:
	return Player.ROLL_WAIT - _plane_number("roll_seconds") - Upgrades.ROLL_SECONDS * step(Upgrades.ROLL)


func _plane_number(key: String) -> float:
	return float(Planes.TABLE[plane][key])
