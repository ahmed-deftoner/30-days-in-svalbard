extends CharacterBody3D
class_name Survivor
## A townsperson travelling with the player.
## Commands (Q, whole group): FOLLOW <-> WAIT.
## Hiding: when the player crouches in a hide zone, followers within 10 m crawl
## into the nearest hide zone and stay hidden until the player gets up.
## Panic: rises while a vampire is close; at 1.0 they scream (a 25 m noise) and the
## meter drops back. calm() lowers it (Day 5 uses this).
## Death is permanent: they are removed from GameState.survivors.
## Vampires treat survivors as prey just like the player.

signal died_signal(survivor: Survivor)
signal screamed(survivor: Survivor)

enum Order { FOLLOW, WAIT, HOLD }    # HOLD = scripted, ignores Q

const WALK := 3.0
const RUN := 5.2
const GRAVITY := 18.0

const OUTFITS := [
	{"coat": Color(0.24, 0.28, 0.34), "pants": Color(0.12, 0.13, 0.16), "hair": Color(0.2, 0.15, 0.1)},
	{"coat": Color(0.42, 0.14, 0.1), "pants": Color(0.1, 0.12, 0.18), "hair": Color(0.55, 0.5, 0.45)},
	{"coat": Color(0.3, 0.3, 0.2), "pants": Color(0.2, 0.17, 0.12), "hair": Color(0.08, 0.06, 0.05)},
	{"coat": Color(0.15, 0.2, 0.15), "pants": Color(0.12, 0.12, 0.12), "hair": Color(0.35, 0.22, 0.1)},
	{"coat": Color(0.35, 0.32, 0.3), "pants": Color(0.16, 0.14, 0.13), "hair": Color(0.7, 0.68, 0.65)},
]

var survivor_name := "Survivor"
var outfit_index := -1
var order: Order = Order.FOLLOW
var health := 60.0
var dead := false
var crouching := false
var panic := 0.0
var follow_distance := 2.5
## How fast panic rises near a vampire (per second, when not hidden).
var panic_rate := 0.25
var hold_point := Vector3.INF          # set by a day when order == HOLD

var agent: NavigationAgent3D
var player: Player
var _hide_target := Vector3.INF
var _unstick_t := 0.0
var _unstick_side := Vector3.ZERO
var _unstick_side_t := 0.0
var _hidden := false
var _noise_timer := 0.0
var _repath := 0.0
var _gait := 0.0
var _hips: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _shoulders: Array[Node3D] = []
var _body: Node3D
var _label: Label3D
var _voice: AudioStreamPlayer3D


func _ready() -> void:
	add_to_group("survivors")
	add_to_group("prey")
	collision_layer = 8
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.75
	col.shape = cap
	col.position.y = 0.875
	add_child(col)
	_build_body()
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 1.0
	agent.target_desired_distance = 1.0
	agent.path_height_offset = 0.5
	agent.radius = 0.4
	agent.height = 1.75
	add_child(agent)
	_voice = AudioStreamPlayer3D.new()
	_voice.unit_size = 6.0
	_voice.position.y = 1.6
	add_child(_voice)
	player = get_tree().get_first_node_in_group("player") as Player


func _build_body() -> void:
	var o: Dictionary = OUTFITS[(outfit_index if outfit_index >= 0 else abs(hash(survivor_name))) % OUTFITS.size()]
	var coat := Mats.flat(o["coat"], 0.85)
	var pants := Mats.flat(o["pants"], 0.9)
	var skin := Mats.flat(Color(0.72, 0.56, 0.46), 0.6)
	var hair := Mats.flat(o["hair"], 0.8)
	var boots := Mats.flat(Color(0.08, 0.06, 0.05), 0.7)
	_body = Node3D.new()
	add_child(_body)
	var pelvis := _joint(_body, Vector3(0, 0.9, 0))
	_part(pelvis, _capsule(0.13, 0.34), pants, Vector3.ZERO, Vector3(0, 0, 90))
	for side in [-1.0, 1.0]:
		var hip := _joint(pelvis, Vector3(0.1 * side, 0, 0))
		_part(hip, _capsule(0.075, 0.48), pants, Vector3(0, -0.22, 0))
		var knee := _joint(hip, Vector3(0, -0.44, 0))
		_part(knee, _capsule(0.065, 0.46), pants, Vector3(0, -0.22, 0))
		_part(knee, _box(Vector3(0.12, 0.1, 0.27)), boots, Vector3(0, -0.43, -0.045))
		_hips.append(hip)
		_knees.append(knee)
	var spine := _joint(pelvis, Vector3(0, 0.05, 0))
	_part(spine, _capsule(0.2, 0.68), coat, Vector3(0, 0.32, 0), Vector3.ZERO, Vector3(1.05, 1.0, 0.78))
	var hood := TorusMesh.new()
	hood.inner_radius = 0.08
	hood.outer_radius = 0.15
	_part(spine, hood, Mats.flat(Color(0.35, 0.3, 0.24), 1.0), Vector3(0, 0.64, 0.02))
	for side in [-1.0, 1.0]:
		var sh := _joint(spine, Vector3(0.23 * side, 0.58, 0))
		_part(sh, _capsule(0.065, 0.48), coat, Vector3(0, -0.22, 0))
		_part(sh, _capsule(0.058, 0.44), coat, Vector3(0, -0.62, 0))
		_part(sh, _sphere(0.05), Mats.flat(Color(0.12, 0.1, 0.08), 0.9), Vector3(0, -0.88, 0))   # mitten
		_shoulders.append(sh)
	var head := _joint(spine, Vector3(0, 0.8, 0))
	_part(head, _sphere(0.11), skin, Vector3(0, 0.05, 0), Vector3.ZERO, Vector3(0.9, 1.1, 1.0))
	_part(head, _sphere(0.118), hair, Vector3(0, 0.1, 0.02), Vector3.ZERO, Vector3(0.95, 0.8, 1.0))
	for side in [-1.0, 1.0]:
		_part(head, _sphere(0.014), Mats.flat(Color(0.05, 0.04, 0.03), 0.3), Vector3(0.04 * side, 0.07, -0.098))
	_label = Label3D.new()
	_label.text = survivor_name
	_label.font_size = 28
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.modulate = Color(0.8, 0.85, 0.9, 0.0)
	_label.position.y = 2.1
	_label.no_depth_test = true
	add_child(_label)


func _joint(parent: Node3D, pos: Vector3) -> Node3D:
	var j := Node3D.new()
	j.position = pos
	parent.add_child(j)
	return j


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	mi.visibility_range_end = 60.0
	parent.add_child(mi)


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 10
	m.rings = 3
	return m


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 14
	m.rings = 7
	return m


func _box(s: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = s
	return m


# ---------------------------------------------------------- prey interface

func is_hidden() -> bool:
	return _hidden


func get_visibility() -> float:
	if _hidden:
		return 0.0
	return 0.12 if crouching else 0.3


func eye_position() -> Vector3:
	return global_position + Vector3.UP * (0.9 if crouching else 1.6)


func take_damage(amount: float) -> void:
	if dead:
		return
	health -= amount
	panic = 1.0
	if health <= 0.0:
		_die()


func calm(amount := 0.5) -> void:
	panic = maxf(0.0, panic - amount)


func set_order(o: Order) -> void:
	order = o
	if o != Order.FOLLOW:
		agent.target_position = global_position


# ------------------------------------------------------------------ logic

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
	if dead or player == null:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	_update_panic(delta)

	# Name tag shows when the player is near.
	var dp := global_position.distance_to(player.global_position)
	_label.modulate.a = clampf(1.0 - (dp - 3.0) / 3.0, 0.0, 0.8)

	var speed := 0.0
	var target := global_position

	# Hide with the player.
	if order != Order.HOLD and player.is_hidden() and dp < 10.0:
		if _hide_target == Vector3.INF:
			_hide_target = _nearest_hide_point()
		target = _hide_target
		crouching = true
		speed = RUN * 0.6
	else:
		_hide_target = Vector3.INF
		_hidden = false
		crouching = player.crouching and order == Order.FOLLOW and dp < 8.0
		match order:
			Order.FOLLOW:
				if dp > follow_distance:
					target = player.global_position
					speed = RUN if (dp > 8.0 or player.sprinting) else WALK
					if crouching:
						speed = 1.6
			Order.HOLD:
				if hold_point != Vector3.INF and global_position.distance_to(hold_point) > 0.6:
					target = hold_point
					speed = WALK
			Order.WAIT:
				pass

	_repath -= delta
	if _repath <= 0.0:
		_repath = 0.3
		agent.target_position = target

	var horiz := Vector3.ZERO
	if speed > 0.0 and not agent.is_navigation_finished():
		var next := agent.get_next_path_position()
		var dir := next - global_position
		dir.y = 0.0
		if dir.length() > 0.05:
			horiz = dir.normalized() * speed
			rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 8.0, 0.0, 1.0))
	elif _hide_target != Vector3.INF and global_position.distance_to(_hide_target) < 1.2:
		_hidden = true
	if _unstick_side_t > 0.0:
		_unstick_side_t -= delta
		horiz = _unstick_side * WALK
	velocity.x = move_toward(velocity.x, horiz.x, 20.0 * delta)
	velocity.z = move_toward(velocity.z, horiz.z, 20.0 * delta)
	move_and_slide()
	_unstick(horiz, delta)

	# Footstep noise.
	var hs := Vector2(velocity.x, velocity.z).length()
	if hs > 0.5:
		_noise_timer -= delta
		if _noise_timer <= 0.0:
			_noise_timer = 0.5
			get_tree().call_group("vampires", "hear_noise", global_position, 1.5 if crouching else 5.0)


## Wanting to move but pinned against something: climb it if it's a step,
## otherwise sidestep for a moment.
func _unstick(want: Vector3, delta: float) -> void:
	var moving := Vector2(velocity.x, velocity.z).length() > 0.3
	if want.length() < 0.5 or moving:
		_unstick_t = 0.0
		return
	_unstick_t += delta
	if _unstick_t < 0.35:
		return
	_unstick_t = 0.0
	var dir := want.normalized()
	var up := Vector3.UP * 0.45
	if not test_move(global_transform, up) and not test_move(global_transform.translated(up), dir * 0.3):
		global_position += up + dir * 0.3
		return
	var side := Vector3(-dir.z, 0.0, dir.x) * (1.0 if randf() < 0.5 else -1.0)
	_unstick_side = (side + dir * 0.3).normalized()
	_unstick_side_t = 0.6


func _update_panic(delta: float) -> void:
	var threat := false
	for v in get_tree().get_nodes_in_group("vampires"):
		var vv := v as Vampire
		var d := global_position.distance_to(vv.global_position)
		if d < 7.0 or (vv.state == Vampire.State.HUNT and d < 14.0):
			threat = true
			break
	if threat and not _hidden:
		panic += delta * panic_rate
	elif threat:
		panic += delta * panic_rate * 0.32
	else:
		panic = maxf(0.0, panic - delta * 0.1)
	if panic >= 1.0:
		panic = 0.4
		_voice.stream = Sfx.get_stream("snarl")
		_voice.pitch_scale = 1.6
		_voice.play()
		get_tree().call_group("vampires", "hear_noise", global_position, 25.0)
		screamed.emit(self)


func _nearest_hide_point() -> Vector3:
	var best := global_position
	var best_d := INF
	for z in get_tree().get_nodes_in_group("hide_zones"):
		var p: Vector3 = (z as Node3D).global_position
		var d := p.distance_to(player.global_position)
		if d < best_d:
			best_d = d
			best = p
	# Aim for the edge nearest us so we actually get in.
	return Vector3(best.x, 0.0, best.z)


func _die() -> void:
	dead = true
	remove_from_group("prey")
	GameState.survivors.erase(survivor_name)
	# Blood, a pool spreading under them, and a scream that stops short.
	var at := global_position
	var host := get_parent()
	Gore.burst(host, at + Vector3(0, 1.1, 0), Vector3.ZERO, 1.5)
	Gore.pool(host, at, randf_range(2.2, 3.0), 10.0)
	var cry := AudioStreamPlayer3D.new()
	cry.stream = Sfx.get_stream("day09_scream_%d" % (randi() % 3 + 1))
	cry.unit_size = 10.0
	add_child(cry)
	cry.play()
	get_tree().create_timer(randf_range(0.6, 1.0), false).timeout.connect(func():
		if is_instance_valid(cry):
			cry.stop())
	var t := create_tween()
	t.tween_property(_body, "rotation:x", deg_to_rad(-85.0), 0.5)
	t.parallel().tween_property(_body, "position:y", 0.2, 0.5)
	died_signal.emit(self)


func _process(delta: float) -> void:
	if dead:
		return
	var hs := Vector2(velocity.x, velocity.z).length()
	_gait += delta * hs * 2.2
	var k := clampf(hs / 3.0, 0.0, 1.5)
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		_hips[i].rotation.x = sin(_gait) * sgn * 0.5 * k + (1.0 if crouching else 0.0)
		_knees[i].rotation.x = -(0.05 + 0.7 * k * maxf(0.0, cos(_gait) * sgn)) - (1.4 if crouching else 0.0)
		_shoulders[i].rotation.x = -sin(_gait) * sgn * 0.35 * k
	_body.position.y = -0.45 if crouching else 0.0
