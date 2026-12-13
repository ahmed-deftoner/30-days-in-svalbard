extends Survivor
class_name Day02Stranger
## Day 2: the Stranger. A gaunt drifter who serves the pack. Built on Survivor for
## the rig helpers, but he is NOT prey (the vampires leave him alone), not part of
## the player's group (Q does nothing to him) and he never panics.
##
## States: SITTING (at the pumps) -> CUFFED (follows the player, stalls past
## STALL_DIST) -> JAILING (scripted walk into the cell) -> JAILED. ESCAPED = ran.
##
## Building entry: the street navmesh stops at the porch steps, so when the
## player is inside `building` he walks to its door point by navmesh, then
## straight up the steps and through the doorway (with a small step-up).

enum Mode { SITTING, CUFFED, JAILING, JAILED, ESCAPED }

const STALL_DIST := 10.0
const STEP_HEIGHT := 0.45

var mode: Mode = Mode.SITTING
var building: Dictionary = {}          # landmark info of the building he can enter
var scripted_path: Array[Vector3] = [] # JAILING waypoints (world)
var run_target := Vector3.INF          # ESCAPED destination
var stalled := false

var _spine: Node3D
var _head: Node3D
var _cuffs: Array[Node3D] = []
var _walk_t := 0.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO

signal reached_cell


func _ready() -> void:
	survivor_name = "The Stranger"
	super._ready()
	# He serves them: not prey, not one of ours.
	remove_from_group("prey")
	remove_from_group("survivors")
	add_to_group("day02_stranger")
	order = Order.HOLD
	agent.max_speed = RUN
	# The baked navmesh sits ~0.5 m above the snow; without this the agent can
	# stall on a path point directly above its own feet.
	agent.path_height_offset = 0.5
	agent.path_desired_distance = 0.7
	agent.target_desired_distance = 0.5


# ------------------------------------------------------------------ body

func _build_body() -> void:
	var canvas := Mats.flat(Color(0.33, 0.27, 0.17), 0.95)      # filthy canvas work coat
	var grime := Mats.flat(Color(0.2, 0.16, 0.1), 1.0)
	var pants := Mats.flat(Color(0.13, 0.12, 0.11), 0.95)
	var skin := Mats.flat(Color(0.62, 0.52, 0.44), 0.65)        # sallow
	var stubble := Mats.flat(Color(0.16, 0.14, 0.12), 1.0)
	var hair := Mats.flat(Color(0.1, 0.09, 0.08), 0.5)          # greasy
	var boots := Mats.flat(Color(0.07, 0.05, 0.04), 0.7)
	var hollow := Mats.flat(Color(0.18, 0.12, 0.11), 0.8)
	var steel := Mats.flat(Color(0.55, 0.56, 0.58), 0.3, 0.8)

	_body = Node3D.new()
	add_child(_body)
	var pelvis := _joint(_body, Vector3(0, 0.95, 0))
	_part(pelvis, _capsule(0.11, 0.3), pants, Vector3.ZERO, Vector3(0, 0, 90))
	for side in [-1.0, 1.0]:
		var hip := _joint(pelvis, Vector3(0.09 * side, 0, 0))
		_part(hip, _capsule(0.06, 0.5), pants, Vector3(0, -0.23, 0))
		var knee := _joint(hip, Vector3(0, -0.47, 0))
		_part(knee, _capsule(0.052, 0.48), pants, Vector3(0, -0.23, 0))
		_part(knee, _box(Vector3(0.11, 0.11, 0.28)), boots, Vector3(0, -0.45, -0.05))
		_hips.append(hip)
		_knees.append(knee)
	_spine = _joint(pelvis, Vector3(0, 0.05, 0))
	# Narrow, stooped torso under a long, open canvas coat.
	_part(_spine, _capsule(0.16, 0.72), canvas, Vector3(0, 0.34, 0), Vector3.ZERO, Vector3(1.05, 1.0, 0.72))
	_part(_spine, _box(Vector3(0.36, 0.5, 0.2)), canvas, Vector3(0, -0.1, 0.02))   # coat skirt
	_part(_spine, _box(Vector3(0.2, 0.18, 0.02)), grime, Vector3(0.06, 0.18, -0.12))   # stain
	_part(_spine, _box(Vector3(0.3, 0.06, 0.16)), grime, Vector3(0, 0.66, 0.0))       # collar
	for side in [-1.0, 1.0]:
		var sh := _joint(_spine, Vector3(0.2 * side, 0.6, 0))
		_part(sh, _capsule(0.052, 0.48), canvas, Vector3(0, -0.22, 0))
		_part(sh, _capsule(0.046, 0.44), canvas, Vector3(0, -0.6, 0))
		_part(sh, _sphere(0.045), skin, Vector3(0, -0.86, 0))                       # bare, bony hand
		var cuff := _joint(sh, Vector3(0, -0.8, 0))
		_part(cuff, _box(Vector3(0.11, 0.035, 0.11)), steel, Vector3.ZERO)
		cuff.visible = false
		_cuffs.append(cuff)
		_shoulders.append(sh)
	_head = _joint(_spine, Vector3(0, 0.78, -0.03))
	_part(_head, _capsule(0.022, 0.1), skin, Vector3(0, -0.03, 0))                   # thin neck
	_part(_head, _sphere(0.1), skin, Vector3(0, 0.08, 0), Vector3.ZERO, Vector3(0.82, 1.18, 0.95))
	_part(_head, _sphere(0.096), stubble, Vector3(0, 0.03, -0.012), Vector3.ZERO, Vector3(0.84, 0.75, 0.95))
	_part(_head, _sphere(0.107), hair, Vector3(0, 0.13, 0.025), Vector3.ZERO, Vector3(0.9, 0.85, 1.0))
	_part(_head, _box(Vector3(0.18, 0.2, 0.05)), hair, Vector3(0, 0.02, 0.08))      # lank hair at the back
	for side in [-1.0, 1.0]:
		_part(_head, _sphere(0.022), hollow, Vector3(0.036 * side, 0.1, -0.078))     # sunken sockets
		_part(_head, _sphere(0.009), Mats.flat(Color(0.75, 0.7, 0.55), 0.2), Vector3(0.036 * side, 0.1, -0.094))
		_part(_head, _sphere(0.03), hollow, Vector3(0.055 * side, 0.03, -0.06), Vector3.ZERO, Vector3(0.6, 1.2, 0.5))  # hollow cheeks
	_label = Label3D.new()
	_label.text = "the Stranger"
	_label.font_size = 28
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.modulate = Color(0.8, 0.8, 0.75, 0.0)
	_label.position.y = 2.1
	_label.no_depth_test = true
	add_child(_label)


func set_cuffed(on: bool) -> void:
	for c in _cuffs:
		c.visible = on


# --------------------------------------------------------------- behaviour

## He isn't prey; these exist only so nothing errors if something asks.
func take_damage(_amount: float) -> void:
	pass


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
	if player == null or mode == Mode.SITTING or mode == Mode.JAILED:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	var dp := global_position.distance_to(player.global_position)
	_label.modulate.a = clampf(1.0 - (dp - 3.0) / 3.0, 0.0, 0.8)

	var goal := global_position
	var stop := 0.25
	var speed := WALK
	stalled = false
	match mode:
		Mode.CUFFED:
			if dp > STALL_DIST:
				stalled = true
			else:
				goal = player.global_position
				stop = follow_distance
				if dp > 5.0:
					speed = 4.4
		Mode.JAILING:
			if scripted_path.is_empty():
				reached_cell.emit()
				mode = Mode.JAILED
				return
			goal = scripted_path[0]
			if _flat_dist(goal) < 0.3:
				scripted_path.pop_front()
				return
			speed = 2.2
		Mode.ESCAPED:
			goal = run_target
			speed = RUN

	var horiz := Vector3.ZERO
	if not stalled and _flat_dist(goal) > stop:
		var direct := true
		var steer := goal
		if mode != Mode.JAILING and not building.is_empty():
			var r := _route(goal)
			steer = r[0]
			direct = r[1]
		elif mode == Mode.ESCAPED:
			direct = false
		if direct:
			var d := steer - global_position
			d.y = 0.0
			if d.length() > 0.05:
				horiz = d.normalized() * speed
		else:
			_repath -= delta
			if _repath <= 0.0:
				_repath = 0.3
				agent.target_position = steer
			if not agent.is_navigation_finished():
				var d := agent.get_next_path_position() - global_position
				d.y = 0.0
				if d.length() > 0.05:
					horiz = d.normalized() * speed
	if horiz.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-horiz.x, -horiz.z), clampf(delta * 8.0, 0.0, 1.0))
	velocity.x = move_toward(velocity.x, horiz.x, 20.0 * delta)
	velocity.z = move_toward(velocity.z, horiz.z, 20.0 * delta)
	if horiz.length() > 0.1 and is_on_floor():
		_try_step_up(horiz.normalized())
	move_and_slide()

	# Stuck on a step edge or a door frame while scripted: nudge him along.
	if horiz.length() > 0.1:
		if global_position.distance_to(_last_pos) < 0.02:
			_stuck_t += delta
			if _stuck_t > 1.5 and mode == Mode.JAILING:
				global_position = scripted_path[0] if not scripted_path.is_empty() else global_position
				_stuck_t = 0.0
		else:
			_stuck_t = 0.0
	_last_pos = global_position


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


## Where to steer and whether to steer directly (true) or by navmesh (false),
## handling the gap between the street navmesh and the building interior.
func _route(goal: Vector3) -> Array:
	var me_in := _in_building(global_position)
	var goal_in := _in_building(goal)
	var root: Node3D = building["root"]
	var d: float = building["d"]
	var dz: float = building["dz"]
	var fy: float = Town.FLOOR_Y + 0.3
	var lane_in := root.to_global(Vector3(-d / 2.0 + 1.0, fy, dz))
	var door: Vector3 = building["door"]
	if not me_in and not goal_in:
		return [goal, false]
	if not me_in and goal_in:
		if _flat_dist(door) > 0.7:
			return [door, false]
		return [lane_in, true]
	var lp := root.to_local(global_position)
	if me_in and goal_in:
		if lp.x < -d / 2.0 + 0.6:
			return [lane_in, true]
		return [goal, true]
	# Inside, heading out.
	if lp.x > -d / 2.0 + 1.3 or absf(lp.z - dz) > 0.35:
		if lp.x > -d / 2.0 + 0.6:
			return [lane_in, true]
	return [door, true]


## Inside the building, on its porch or on its steps.
func _in_building(p: Vector3) -> bool:
	var root: Node3D = building["root"]
	var lp := root.to_local(p)
	var d: float = building["d"]
	var w: float = building["w"]
	var dz: float = building["dz"]
	if lp.x > -d / 2.0 and lp.x < d / 2.0 and absf(lp.z) < w / 2.0 and p.y > 1.0:
		return true
	return lp.x > -d / 2.0 - 2.3 and lp.x <= -d / 2.0 and absf(lp.z - dz) < 1.2 and p.y > 0.2


func _try_step_up(dir: Vector3) -> void:
	var up := Vector3.UP * STEP_HEIGHT
	var fwd := dir * 0.25
	if test_move(global_transform, fwd) == false:
		return
	if test_move(global_transform, up):
		return
	var raised := global_transform.translated(up)
	if test_move(raised, fwd):
		return
	global_position += up + fwd
	apply_floor_snap()


# ------------------------------------------------------------------ pose

func _process(delta: float) -> void:
	_walk_t += delta
	match mode:
		Mode.SITTING:
			_body.position.y = -0.78
			for i in 2:
				_hips[i].rotation.x = 1.45
				_hips[i].rotation.z = (0.12 if i == 0 else -0.12)
				_knees[i].rotation.x = -0.12 - (0.18 if i == 1 else 0.0)
				_shoulders[i].rotation.x = 0.25
				_shoulders[i].rotation.z = (-0.15 if i == 0 else 0.15)
			_spine.rotation.x = 0.15
			_head.rotation.x = -0.45 + sin(_walk_t * 0.6) * 0.05
			return
	_body.position.y = 0.0
	for i in 2:
		_hips[i].rotation.z = 0.0
	var hs := Vector2(velocity.x, velocity.z).length()
	_gait += delta * hs * 2.2
	var k := clampf(hs / 3.0, 0.0, 1.5)
	var cuffed := _cuffs[0].visible
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		_hips[i].rotation.x = sin(_gait) * sgn * 0.5 * k
		_knees[i].rotation.x = -(0.05 + 0.7 * k * maxf(0.0, cos(_gait) * sgn))
		if cuffed and mode != Mode.ESCAPED:
			# Hands behind his back.
			_shoulders[i].rotation.x = -0.35
			_shoulders[i].rotation.z = 0.32 * sgn
		else:
			_shoulders[i].rotation.x = -sin(_gait) * sgn * 0.45 * k
			_shoulders[i].rotation.z = 0.0
	_spine.rotation.x = -0.2    # stooped
	_head.rotation.x = 0.1 + sin(_walk_t * 0.9) * 0.04
