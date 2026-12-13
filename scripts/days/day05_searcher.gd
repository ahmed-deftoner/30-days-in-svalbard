extends Vampire
class_name Day05Searcher
## Day 5: a pack member searching the attic house on a script.
## Uses the shared creature rig and voice, but no AI: it walks a queue of
## commands in the house's local frame and ignores noise events (the day's
## GROUP NOISE meter decides whether the attic is found).
## Commands: ["go", Vector3] ["wait", s] ["sniff", s] ["scrape", s] ["leave"]

signal looked_up(searcher: Day05Searcher)
signal scraped(searcher: Day05Searcher)
signal left_house(searcher: Day05Searcher)

const SEARCH_WALK := 1.3
const STEP_EVERY := 0.62

var frame: Node3D                  # house root; command points are in its local space
var commands: Array = []
var looking_up := false
var scraping := false
var inside := false                # set by the day from the house bounds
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
	_steps.max_distance = 30.0
	_steps.volume_db = 2.0
	add_child(_steps)
	_fx = AudioStreamPlayer3D.new()
	_fx.unit_size = 5.0
	_fx.max_distance = 30.0
	_fx.position.y = 1.6
	add_child(_fx)


## Noise does not steer a scripted searcher.
func hear_noise(_pos: Vector3, _radius: float) -> void:
	pass


func pack_alert(_from: Vector3, _target_pos: Vector3, _caller: Node, _prey: Node3D = null) -> void:
	pass


func push_front(cmds: Array) -> void:
	var c := cmds.duplicate()
	c.append_array(commands)
	commands = c
	_cmd_t = 0.0
	looking_up = false
	scraping = false


func _process(delta: float) -> void:
	super._process(delta)
	if looking_up:
		_neck.rotation.x -= 0.5
		_head.rotation.x -= 0.6
	if scraping:
		_shoulders[0].rotation.x = 2.6 + sin(_time * 9.0) * 0.25
		_shoulders[1].rotation.x = 2.6 + sin(_time * 9.0 + 1.7) * 0.25
		_elbows[0].rotation.x = 0.1
		_elbows[1].rotation.x = 0.1


func _physics_process(delta: float) -> void:
	velocity = Vector3.ZERO
	if commands.is_empty() or frame == null:
		looking_up = false
		scraping = false
		return
	var cmd: Array = commands[0]
	match cmd[0]:
		"go":
			var target: Vector3 = frame.to_global(cmd[1])
			var to := target - global_position
			var dist := to.length()
			var step := SEARCH_WALK * delta
			if dist <= step:
				global_position = target
				_next()
			else:
				var dir := to / dist
				global_position += dir * step
				velocity = dir * SEARCH_WALK
				var flat := Vector3(dir.x, 0.0, dir.z)
				if flat.length() > 0.05:
					rotation.y = lerp_angle(rotation.y, atan2(-flat.x, -flat.z), clampf(delta * 6.0, 0.0, 1.0))
				_step_t -= delta
				if _step_t <= 0.0:
					_step_t = STEP_EVERY
					_steps.stream = Sfx.pick(["step_1", "step_2", "step_3", "step_4"])
					_steps.pitch_scale = randf_range(0.55, 0.68)
					_steps.play()
		"wait":
			_cmd_t += delta
			if _cmd_t >= float(cmd[1]):
				_next()
		"sniff":
			if _cmd_t == 0.0:
				looking_up = true
				_act_t = 0.0
				looked_up.emit(self)
			_cmd_t += delta
			_act_t -= delta
			if _act_t <= 0.0:
				_act_t = randf_range(1.6, 2.6)
				_fx.stream = Sfx.get_stream("day05_sniff")
				_fx.pitch_scale = randf_range(0.7, 0.85)
				_fx.volume_db = 0.0
				_fx.play()
			if _cmd_t >= float(cmd[1]):
				looking_up = false
				_next()
		"scrape":
			if _cmd_t == 0.0:
				looking_up = true
				scraping = true
				_act_t = 0.0
			_cmd_t += delta
			_act_t -= delta
			if _act_t <= 0.0:
				_act_t = 1.7
				_fx.stream = Sfx.get_stream("day05_scrape")
				_fx.pitch_scale = randf_range(0.8, 1.0)
				_fx.volume_db = 4.0
				_fx.play()
				scraped.emit(self)
			if _cmd_t >= float(cmd[1]):
				looking_up = false
				scraping = false
				_next()
		"leave":
			commands.clear()
			left_house.emit(self)
			queue_free()
		_:
			_next()


func _next() -> void:
	commands.pop_front()
	_cmd_t = 0.0
