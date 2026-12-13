extends Vampire
class_name Day03Puppet
## Day 3: a pack member on a scripted route. While `puppet` is true its own AI
## (senses, hearing, pack calls) is off and the day moves it with drive().
## wake() hands it back to the normal Vampire AI.

## Route: [{"p": Vector3, "dwell": float, "face": Vector3 (or INF)}]
var route: Array = []
var speed := 1.3
## State shown (posture, voice) while moving: PATROL walks, HUNT runs hunched.
var moving_state: State = State.PATROL
var puppet := true
var finished := false
var dwelling := false
var _leg := 0
var _dwell_left := 0.0


func _ready() -> void:
	super()
	set_physics_process(false)


func hear_noise(pos: Vector3, radius: float) -> void:
	if puppet:
		return
	super(pos, radius)


func pack_alert(from: Vector3, target_pos: Vector3, caller: Node, prey: Node3D = null) -> void:
	if puppet:
		return
	super(from, target_pos, caller, prey)


## Back to normal AI, going straight for `prey` if given.
func wake(prey: Node3D = null) -> void:
	if not puppet:
		return
	puppet = false
	dwelling = false
	set_physics_process(true)
	if prey != null:
		target = prey
		last_known = prey.global_position
		_set_state(State.HUNT)
	else:
		_set_state(State.PATROL, false)


## Moves along the route. Returns true while it still has somewhere to go.
func drive(delta: float) -> bool:
	if not puppet or finished:
		return false
	awareness = 0.0
	if _leg >= route.size():
		finished = true
		velocity = Vector3.ZERO
		return false
	var leg: Dictionary = route[_leg]
	var goal: Vector3 = leg["p"]
	goal.y = global_position.y
	var to := goal - global_position
	if dwelling:
		state = State.SUSPICIOUS
		velocity = Vector3.ZERO
		var face: Vector3 = leg.get("face", Vector3.INF)
		if face != Vector3.INF:
			_face(face, delta)
		_dwell_left -= delta
		if _dwell_left <= 0.0:
			dwelling = false
			_leg += 1
		return true
	state = moving_state
	var step := speed * delta
	if to.length() <= step:
		global_position = goal
		var dwell: float = leg.get("dwell", 0.0)
		if dwell > 0.0:
			dwelling = true
			_dwell_left = dwell
			velocity = Vector3.ZERO
		else:
			_leg += 1
		return true
	var dir := to.normalized()
	velocity = dir * speed
	global_position += dir * step
	_face(global_position + dir, delta)
	return true


func shriek() -> void:
	_say(["shriek"], 8.0)
	_voice_timer = 2.0
