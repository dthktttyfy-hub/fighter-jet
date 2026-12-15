class_name ScoreChain
extends RefCounted
## The scoring chain (#38): kills in a row without losing a life multiply the points.
## Plain data and rules, no nodes: Game asks it for points and tells it about kills,
## hits and restarts; the HUD only shows what Game reports. docs/MISSION.md says where to tune.
##
## Ships that get past, hits on the boss, and ships that break up on the jet do not
## touch it; only a ship shot down adds 1 (`kill`) and only a lost life ends it (`hit`).

## The steps, lowest first: from `kills` kills in a row, every kill (and the boss
## bonus) is worth `multiplier` times its base points. The kill that reaches a step
## already counts at that step. The only table a designer needs to change.
const STEPS: Array[Dictionary] = [
	{"kills": 0, "multiplier": 1},
	{"kills": 10, "multiplier": 2},
	{"kills": 25, "multiplier": 3},
]

## Kills in a row now, and the most in a row during this run.
var chain := 0
var longest := 0


func reset() -> void:
	chain = 0
	longest = 0


## The multiplier for a chain of `length` kills.
static func multiplier_for(length: int) -> int:
	var multiplier := 1
	for step in STEPS:
		if length >= int(step["kills"]):
			multiplier = int(step["multiplier"])
	return multiplier


func multiplier() -> int:
	return multiplier_for(chain)


## Kills still needed for the next step, or 0 when the top step is reached.
func kills_to_next() -> int:
	for step in STEPS:
		if int(step["kills"]) > chain:
			return int(step["kills"]) - chain
	return 0


## The chain length that starts the next step, or 0 at the top step.
func next_step_at() -> int:
	var left := kills_to_next()
	return chain + left if left > 0 else 0


## A ship was shot down: adds one to the chain and returns the points for it, at
## the multiplier the chain has now (so the kill that reaches a step counts at it).
func kill(base_points: int) -> int:
	chain += 1
	longest = maxi(longest, chain)
	return base_points * multiplier()


## `base_points` at the current multiplier, without touching the chain (the boss bonus).
func scaled(base_points: int) -> int:
	return base_points * multiplier()


## A life was lost: the chain ends. Returns how long it was.
func hit() -> int:
	var lost := chain
	chain = 0
	return lost
