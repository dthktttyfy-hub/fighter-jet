extends Node
## Debug only: plays one whole mission with a fixed bot and writes what happened.
##
##     godot --headless --path . -- --trace=C:/out/trace.txt
##
## The bot always holds fire and steers under the lowest scout (or the falling
## crystal, or the open eye), never dodging, so it also takes hits. Nothing random
## is involved, so two builds with the same rules write the same file. Use it to
## prove that a refactor changed no gameplay: run it before and after, then diff.
##
## One line per event: tick, seconds into the run, what happened and where. A
## digest of every ship, shot, crystal, pulse and score is chained every tick and
## printed once a second and at the end, so a single moved pixel shows up.
##
## It only reads signals and node names (Drone* or Scout*, Shot*, Crystal*, Burst*),
## so it works on any layout of the game scripts. Ships are listed as enemy<N>.

## The mission takes about a minute, so it runs four times faster than real time.
const SPEED := 4
const MAX_TICKS := 9000
## Ships are named Drone<N> before the split of game.gd and Scout<N> after it.
const SHIP_PREFIXES := ["Drone", "Scout"]
const LOW := Vector2(-4.6, -8.7)
const HIGH := Vector2(4.6, 5.5)

var _path := ""
var _lines: PackedStringArray = []
var _tick := 0
var _digest := ""
var _seen := {}
var _score := 0
var _lives := 0
var _done := false
var _pending: PackedStringArray = []

@onready var _game: Game = get_parent().get_node("Game")
@onready var _player: Player = get_parent().get_node("Playfield/Player")


func start(path: String) -> void:
	_path = path


func _ready() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED
	Engine.time_scale = float(SPEED)
	# Let the main scene finish its own _ready() first.
	await get_tree().physics_frame
	_game.restart()
	_game.lives = 1000
	_score = _game.score
	_lives = _game.lives
	_game.score_changed.connect(func(score: int) -> void:
		_pending.append("score %d (%+d)" % [score, score - _score])
		_score = score)
	_game.lives_changed.connect(func(lives: int) -> void:
		_pending.append("lives %d" % lives))
	_game.stage_changed.connect(func(text: String) -> void: _pending.append("stage %s" % text))
	_game.twin_changed.connect(func(on: bool) -> void: _pending.append("twin %s" % ("on" if on else "off")))
	_game.victory.connect(func(score: int) -> void: _pending.append("VICTORY %d" % score))
	_game.run_ended.connect(func(score: int) -> void: _pending.append("GAME OVER %d" % score))
	Input.action_press("fire")


func _physics_process(_delta: float) -> void:
	if _path == "" or _done or not _game.is_node_ready():
		return
	_tick += 1
	_observe()
	_steer()
	if _game.state != Game.State.PLAYING or _tick >= MAX_TICKS:
		_finish()


## Everything that changed this tick, then the chained digest of the whole field.
func _observe() -> void:
	var state := PackedStringArray()
	state.append("p%.4f,%.4f" % [_player.position.x, _player.position.y])
	state.append("s%d l%d k%d" % [_game.score, _game.lives, _game.kills])
	var by_kind := {"Ship": PackedStringArray(), "Shot": PackedStringArray(),
			"Crystal": PackedStringArray(), "Burst": PackedStringArray()}
	for node in _game.get_children():
		var kind := ""
		for prefix in SHIP_PREFIXES + ["Shot", "Crystal", "Burst"]:
			if node.name.begins_with(prefix):
				kind = "Ship" if prefix in SHIP_PREFIXES else prefix
				break
		if kind == "":
			continue
		var visible: bool = node.visible
		var key: String = node.name
		if kind == "Ship":
			key = "enemy" + key.trim_prefix("Drone").trim_prefix("Scout")
		var was: bool = _seen.get(key, false)
		if visible:
			by_kind[kind].append("%s@%.4f,%.4f" % [key, node.position.x, node.position.y])
		if kind == "Ship" or kind == "Crystal":
			if visible and not was:
				_pending.append("%s appears at %.3f,%.3f" % [key, node.position.x, node.position.y])
			elif was and not visible:
				_pending.append("%s gone at %.3f,%.3f" % [key, node.position.x, node.position.y])
		_seen[key] = visible
	# A fixed order, so the digest does not depend on where the pools sit in the tree.
	for kind in by_kind:
		state.append_array(by_kind[kind])
	var boss := _game.boss
	state.append("b%s h%d %.4f,%.4f" % [boss.phase, boss.health, boss.position.x, boss.position.y])
	if _seen.get("boss_phase", -1) != boss.phase:
		_pending.append("boss phase %s" % Boss.Phase.keys()[boss.phase].to_lower())
		_seen["boss_phase"] = boss.phase
	for pulse in boss.active_pulses():
		state.append("u%.4f,%.4f" % [pulse.position.x, pulse.position.y])
	var line := " ".join(state)
	_digest = (_digest + line).sha256_text()
	for event in _pending:
		_lines.append("%05d %7.3f %s | player %.3f,%.3f" % [
				_tick, _game.run_time, event, _player.position.x, _player.position.y])
	_pending.clear()
	if _tick % 60 == 0:
		_lines.append("%05d %7.3f digest %s" % [_tick, _game.run_time, _digest.substr(0, 16)])


func _steer() -> void:
	var target_x := NAN
	var lowest := 99.0
	for node in _game.get_children():
		if node.visible and _is_ship(node) and node.position.y > -4.0 and node.position.y < lowest:
			lowest = node.position.y
			target_x = node.position.x
	for node in _game.get_children():
		if node.visible and node.name.begins_with("Crystal"):
			target_x = node.position.x
	if _game.boss.is_active() and _game.boss.phase == Boss.Phase.EXPOSED:
		target_x = _game.boss.position.x
	if not is_nan(target_x):
		_player.position.x = clampf(target_x, LOW.x, HIGH.x)


func _is_ship(node: Node) -> bool:
	for prefix in SHIP_PREFIXES:
		if node.name.begins_with(prefix):
			return true
	return false


func _finish() -> void:
	_done = true
	Input.action_release("fire")
	_lines.append("%05d %7.3f end state=%s score=%d lives=%d kills=%d digest %s" % [
			_tick, _game.run_time, Game.State.keys()[_game.state], _game.score,
			_game.lives, _game.kills, _digest])
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write %s" % _path)
		get_tree().quit(1)
		return
	file.store_string("\n".join(_lines) + "\n")
	file.close()
	print("TRACE %d lines, %d ticks, final digest %s -> %s" % [
			_lines.size(), _tick, _digest.substr(0, 16), _path])
	get_tree().quit(0)
