extends Vampire
class_name Day12Sweeper
## Day 12: a pack member sweeping Second Street house by house. Shared creature rig
## and voice, but no hunting AI: it walks a queue of world-space commands, and noise
## doesn't steer it (the day's NOISE meter decides whether the attic is found).
## Commands:
##   ["go", Vector3, speed?]  walk there (default WALK)
##   ["wait", s]  ["sniff", s]  ["look", s] (stares up at the roof)
##   ["kick", s]  (kicks the door in: a bang heard down the street)
##   ["scrape", s] (claws at the pilings)   ["leave"]  (gone)

signal kicked(sweeper: Day12Sweeper)
signal sniffed(sweeper: Day12Sweeper)
signal looked_up(sweeper: Day12Sweeper)
signal scraped(sweeper: Day12Sweeper)
signal left(sweeper: Day12Sweeper)

const WALK := 1.4
const STEP_EVERY := 0.6

var commands: Array = []
var looking_up := false
var clawing := false
var _cmd_t := 0.0
var _step_t := 0.0
var _act_t := 0.0
var _steps: AudioStreamPlayer3D
var _fx: AudioStreamPlayer3D


func _ready() -> void:
	super._ready()
	state = State.SEARCH
	_steps = AudioStreamPlayer3D.new()
	_steps.unit_size = 5.0
	_steps.max_distance = 35.0
	_steps.volume_db = 0.0
	add_child(_steps)
	_fx = AudioStreamPlayer3D.new()
	_fx.unit_size = 9.0
	_fx.max_distance = 110.0
	_fx.position.y = 1.4
	add_child(_fx)


func hear_noise(_pos: Vector3, _radius: float) -> void:
	pass


func pack_alert(_from: Vector3, _target_pos: Vector3, _caller: Node, _prey: Node3D = null) -> void:
	pass


func spray_hit(_t: float) -> void:
	pass


## Interrupt: do these first, then carry on with the old list.
func push_front(cmds: Array) -> void:
	var c := cmds.duplicate()
	c.append_array(commands)
	commands = c
	_cmd_t = 0.0
	looking_up = false
	clawing = false


## True if one of its next `look_ahead` commands already takes it to p.
func busy_at(p: Vector3, r: float, look_ahead := 3) -> bool:
	for i in mini(look_ahead, commands.size()):
		var c: Array = commands[i]
		if c[0] == "go" and (c[1] as Vector3).distance_to(p) < r:
			return true
	return false


func _process(delta: float) -> void:
	super._process(delta)
	if looking_up:
		_neck.rotation.x -= 0.55
		_head.rotation.x -= 0.65
	if clawing:
		_shoulders[0].rotation.x = 2.4 + sin(_time * 9.0) * 0.3
		_shoulders[1].rotation.x = 2.4 + sin(_time * 9.0 + 1.7) * 0.3
		_elbows[0].rotation.x = 0.1
		_elbows[1].rotation.x = 0.1


func _physics_process(delta: float) -> void:
	velocity = Vector3.ZERO
	if commands.is_empty():
		looking_up = false
		clawing = false
		return
	var cmd: Array = commands[0]
	match cmd[0]:
		"go":
			var target: Vector3 = cmd[1]
			var speed: float = cmd[2] if cmd.size() > 2 else WALK
			var to := target - global_position
			to.y = 0.0
			var dist := to.length()
			var step := speed * delta
			if dist <= step:
				global_position = Vector3(target.x, global_position.y, target.z)
				_next()
			else:
				var dir := to / dist
				global_position += dir * step
				velocity = dir * speed
				rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 6.0, 0.0, 1.0))
				_step_t -= delta
				if _step_t <= 0.0:
					_step_t = STEP_EVERY * WALK / speed
					_steps.stream = Sfx.pick(["step_1", "step_2", "step_3", "step_4"])
					_steps.pitch_scale = randf_range(0.55, 0.68)
					_steps.play()
		"wait":
			_tick(cmd)
		"sniff":
			if _cmd_t == 0.0:
				_act_t = 0.0
				sniffed.emit(self)
			_act_t -= delta
			if _act_t <= 0.0:
				_act_t = randf_range(1.5, 2.4)
				_play("day05_sniff", 0.0, randf_range(0.7, 0.85))
			_tick(cmd)
		"look":
			if _cmd_t == 0.0:
				looking_up = true
				looked_up.emit(self)
			_tick(cmd)
		"kick":
			if _cmd_t == 0.0:
				clawing = true
				_play("day12_door", 6.0, randf_range(0.85, 1.1))
				kicked.emit(self)
			if _cmd_t > 0.6:
				clawing = false
			_tick(cmd)
		"scrape":
			if _cmd_t == 0.0:
				clawing = true
				_act_t = 0.0
			_act_t -= delta
			if _act_t <= 0.0:
				_act_t = 1.6
				_play("day05_scrape", 4.0, randf_range(0.8, 1.0))
				scraped.emit(self)
			_tick(cmd)
		"leave":
			commands.clear()
			left.emit(self)
			queue_free()
		_:
			_next()


func _tick(cmd: Array) -> void:
	_cmd_t += get_physics_process_delta_time()
	if _cmd_t >= float(cmd[1]):
		looking_up = false
		clawing = false
		_next()


func _play(sound: String, db: float, pitch: float) -> void:
	_fx.stream = Sfx.get_stream(sound)
	_fx.volume_db = db
	_fx.pitch_scale = pitch
	_fx.play()


func _next() -> void:
	commands.pop_front()
	_cmd_t = 0.0
