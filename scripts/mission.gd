class_name Mission
extends RefCounted
## The first mission: three short waves of Vesper Scouts, each followed by a
## breather, then the boss. This file holds every formation and every wave
## timing, so a designer can change an interval, a gap or a drift here without
## touching combat, input or the HUD.
##
## Game owns one Mission and calls update() every physics tick while the jet is
## flying. The Mission only decides WHEN and WHERE scouts appear (through
## scout_requested); Game turns them into pooled drones and does all hit tests.
## docs/MISSION.md has the timeline and the rationale.

## One scout to put on screen: where, how fast it drifts sideways, and whether
## it carries the crystal.
signal scout_requested(at: Vector2, drift: float, carrier: bool)
signal wave_started(number: int)
## A hazard-free pause began. `next_wave` is 0 when the boss comes next.
signal breather_started(next_wave: int)
## Emitted once per run, when the third wave is done.
signal boss_called

enum Phase { OPENING, WAVE, BREATHER, BOSS }

## Seconds of calm at the start of a run, before wave 1.
const OPENING_DELAY := 1.5
## Seconds with nothing hostile on screen between two waves.
const BREATHER_TIME := 3.0
## The same pause before the boss, a little shorter so the crystal is still useful.
const BOSS_BREATHER_TIME := 2.0
## Scouts appear at this height, the top edge of the field. Keep equal to
## Game.TOP_Y; the self-test fails if they differ.
const SPAWN_Y := 11.0

## A V of five scouts, offsets from the point scout. The point is lowest, so it
## arrives first and is the one to shoot.
const V_OFFSETS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(-1.3, 1.1), Vector2(1.3, 1.1),
	Vector2(-2.6, 2.2), Vector2(2.6, 2.2)]

## A sweeping row: ROW_SLOTS scouts ROW_SPACING apart, centred on x 0, with one
## slot left empty (the gap) and the whole row drifting sideways as it falls.
## 13 slots reach x +-9, so the drift never uncovers the playable width (+-4.6).
const ROW_SPACING := 1.5
const ROW_SLOTS := 13
## Scouts are circles of this radius for hits. Keep equal to Game.DRONE_RADIUS;
## the self-test fails if they differ.
const SCOUT_RADIUS := 0.55

## Every wave is a list of formations. Keys:
##   kind     "v" or "row"
##   delay    seconds after the wave starts
##   x        v: x of the point scout
##   gap      row: slot left empty, 0 .. ROW_SLOTS - 1 (6 is the middle)
##   drift    row: sideways speed in units a second
##   carrier  true: the point scout (v) carries the crystal
## A wave ends when all its formations have appeared and none is left on screen.
const WAVES: Array = [
	# Wave 1: three Vs. The second V's point scout carries the crystal.
	[
		{"kind": "v", "delay": 0.0, "x": -2.5},
		{"kind": "v", "delay": 2.0, "x": 2.5, "carrier": true},
		{"kind": "v", "delay": 4.0, "x": 0.0},
	],
	# Wave 2: two sweeping rows, drifting in opposite directions.
	[
		{"kind": "row", "delay": 0.0, "gap": 4, "drift": 0.8},
		{"kind": "row", "delay": 3.5, "gap": 8, "drift": -0.8},
	],
	# Wave 3: V, row, V, row. The last V's point scout carries a crystal for the boss.
	[
		{"kind": "v", "delay": 0.0, "x": 0.0},
		{"kind": "row", "delay": 2.6, "gap": 6, "drift": 0.8},
		{"kind": "v", "delay": 5.2, "x": -2.5},
		{"kind": "row", "delay": 7.8, "gap": 5, "drift": -0.8},
		{"kind": "v", "delay": 10.4, "x": 2.5, "carrier": true},
	],
]

var phase := Phase.OPENING
## 1-based; 0 until wave 1 starts.
var wave := 0

var _timer := OPENING_DELAY
var _wave_time := 0.0
var _next_formation := 0
var _boss_called := false


func reset() -> void:
	phase = Phase.OPENING
	wave = 0
	_timer = OPENING_DELAY
	_wave_time = 0.0
	_next_formation = 0
	_boss_called = false


## Jumps straight into a wave (1 to WAVES.size()), or to the boss for a larger
## number. For the automated checks and the picture tool only.
func skip_to(number: int) -> void:
	reset()
	if number > WAVES.size():
		_call_boss()
	elif number >= 1:
		_start_wave(number)


## Advances the mission. `scouts_alive` is how many scouts are still flying.
func update(delta: float, scouts_alive: int) -> void:
	match phase:
		Phase.OPENING:
			_timer -= delta
			if _timer <= 0.0:
				_start_wave(1)
		Phase.WAVE:
			_wave_time += delta
			var formations: Array = WAVES[wave - 1]
			var spawned := false
			while _next_formation < formations.size() \
					and _wave_time >= float(formations[_next_formation]["delay"]):
				_spawn_formation(formations[_next_formation])
				_next_formation += 1
				spawned = true
			# `scouts_alive` was counted before this tick's spawns, so it only
			# counts as "none left" on a tick that spawned nothing.
			if not spawned and _next_formation >= formations.size() and scouts_alive == 0:
				_start_breather()
		Phase.BREATHER:
			_timer -= delta
			if _timer <= 0.0:
				if wave < WAVES.size():
					_start_wave(wave + 1)
				else:
					_call_boss()
		Phase.BOSS:
			pass


## Short text for the HUD: the current wave, what is coming, or the boss.
func status_text() -> String:
	match phase:
		Phase.OPENING:
			return "GET READY"
		Phase.WAVE:
			return "WAVE %d" % wave
		Phase.BREATHER:
			return "WAVE %d CLEAR" % wave
		_:
			return "BOSS"


## Where every scout of a formation starts, as {"at", "drift", "carrier"} entries.
static func layout(formation: Dictionary) -> Array[Dictionary]:
	var scouts: Array[Dictionary] = []
	if formation["kind"] == "v":
		for i in V_OFFSETS.size():
			scouts.append({
				"at": Vector2(float(formation["x"]) + V_OFFSETS[i].x, SPAWN_Y + V_OFFSETS[i].y),
				"drift": 0.0,
				"carrier": i == 0 and bool(formation.get("carrier", false)),
			})
	else:
		for slot in ROW_SLOTS:
			if slot == int(formation["gap"]):
				continue
			scouts.append({
				"at": Vector2(row_slot_x(slot), SPAWN_Y),
				"drift": float(formation["drift"]),
				"carrier": false,
			})
	return scouts


static func row_slot_x(slot: int) -> float:
	return (slot - (ROW_SLOTS - 1) / 2.0) * ROW_SPACING


## Free width in the gap of a row, between the edges of the two scouts beside it.
static func row_gap_clear_width() -> float:
	return 2.0 * ROW_SPACING - 2.0 * SCOUT_RADIUS


## Where a row's gap is `seconds` after the row appeared.
static func row_gap_x(formation: Dictionary, seconds: float) -> float:
	return row_slot_x(int(formation["gap"])) + float(formation["drift"]) * seconds


func _start_wave(number: int) -> void:
	phase = Phase.WAVE
	wave = number
	_wave_time = 0.0
	_next_formation = 0
	wave_started.emit(wave)


func _start_breather() -> void:
	phase = Phase.BREATHER
	var last := wave >= WAVES.size()
	_timer = BOSS_BREATHER_TIME if last else BREATHER_TIME
	breather_started.emit(0 if last else wave + 1)


func _call_boss() -> void:
	phase = Phase.BOSS
	if _boss_called:
		return
	_boss_called = true
	boss_called.emit()


func _spawn_formation(formation: Dictionary) -> void:
	for scout in layout(formation):
		scout_requested.emit(scout["at"], scout["drift"], scout["carrier"])
