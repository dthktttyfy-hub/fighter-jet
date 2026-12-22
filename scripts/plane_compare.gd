class_name PlaneCompare
extends RefCounted
## The numbers of the plane under the cursor beside the equipped one (#66). Both are
## worked out by temporary loadouts, the same sums the flight uses, so the hangar
## cannot promise what the jet does not do. Every number comes in two parts: what the
## plane does by itself, and what this run's gear adds to it.

## name, decimals, unit and whether more is better.
const STATS := [
	{"name": "Speed", "decimals": 1, "unit": "", "more_is_better": true},
	{"name": "Seconds a volley", "decimals": 3, "unit": " s", "more_is_better": false},
	{"name": "Guns", "decimals": 0, "unit": "", "more_is_better": true},
	{"name": "Roll ready in", "decimals": 1, "unit": " s", "more_is_better": false},
]
const ROW := 27.0


## The four numbers of a loadout, in the order of STATS.
static func numbers(loadout: Loadout) -> Array[float]:
	return [loadout.speed(), loadout.volley_interval(), float(loadout.gun_count()), loadout.roll_wait()]


## One row per number: "name", then for the equipped plane and for plane `id` the
## text without gear and with it ("now", "now_bonus", "other", "other_bonus"), and
## "better": 1 when `id` does better with this run's gear, -1 when worse, 0 when alike.
static func rows(loadout: Loadout, id: String) -> Array[Dictionary]:
	var now_base := numbers(loadout.without_gear(loadout.plane))
	var now := numbers(loadout)
	var other_base := numbers(loadout.without_gear(id))
	var other := numbers(loadout.with_plane(id))
	var found: Array[Dictionary] = []
	for i in STATS.size():
		var stat: Dictionary = STATS[i]
		var difference := other[i] - now[i]
		if is_zero_approx(difference):
			difference = 0.0
		found.append({
			"name": stat["name"],
			"now": _number(now_base[i], stat), "now_bonus": _bonus(now[i] - now_base[i], stat),
			"other": _number(other_base[i], stat), "other_bonus": _bonus(other[i] - other_base[i], stat),
			"better": int(signf(difference)) * (1 if stat["more_is_better"] else -1),
		})
	return found


static func _number(value: float, stat: Dictionary) -> String:
	return String.num(value, stat["decimals"]).pad_decimals(stat["decimals"]) + str(stat["unit"])


static func _bonus(value: float, stat: Dictionary) -> String:
	if absf(value) < 0.5 * pow(10.0, -int(stat["decimals"])):
		return ""
	return ("+" if value > 0.0 else "-") + String.num(absf(value), stat["decimals"]).pad_decimals(stat["decimals"])
