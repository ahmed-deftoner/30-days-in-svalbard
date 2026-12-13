extends CharacterBody3D
class_name Vampire
## Pack hunter. Senses: sight (range scales with the player's light),
## hearing (noise events) and memory of the last known position.
## States: PATROL -> SUSPICIOUS -> SEARCH -> HUNT.
## Original greybox creature: emaciated, hunched, elongated skull,
## needle teeth, ember pupils, long claws, tattered coat, blood-soaked chin.
## Animated procedurally (no skeleton/rig file needed).

signal started_hunt

enum State { PATROL, SUSPICIOUS, SEARCH, HUNT }

const PATROL_SPEED := 1.8
const SEARCH_SPEED := 3.4
const HUNT_SPEED := 6.2
const FOV_DEG := 120.0
const ATTACK_RANGE := 1.8
const ATTACK_DAMAGE := 34.0
const GRAVITY := 18.0

var state: State = State.PATROL
var awareness := 0.0          # 0..1, at 1 the hunt starts
var home := Vector3.ZERO
var seeing := false
var last_known := Vector3.ZERO

var agent: NavigationAgent3D
var player: Player
var _rng := RandomNumberGenerator.new()
var _lost_timer := 0.0
var _search_timer := 0.0
var _wander_timer := 0.0
var _suspicious_timer := 0.0
var _idle_timer := 0.0
var _repath_timer := 0.0
var _attack_cd := 0.0
var _attack_anim := 0.0

# Rig.
var _pelvis: Node3D
var _spine: Node3D
var _neck: Node3D
var _head: Node3D
var _jaw: Node3D
var _hips: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _shoulders: Array[Node3D] = []
var _elbows: Array[Node3D] = []
var _gait := 0.0
var _time := 0.0
var _lean := -0.35
var _twitch := Vector3.ZERO
var _twitch_target := Vector3.ZERO
var _twitch_timer := 0.0

# Voice.
var _voice: AudioStreamPlayer3D
var _voice_timer := 2.0


func _ready() -> void:
	add_to_group("vampires")
	collision_layer = 4
	collision_mask = 1
	_rng.randomize()
	_gait = _rng.randf() * TAU

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.95
	col.shape = cap
	col.position.y = 0.975
	add_child(col)

	_build_rig()

	_voice = AudioStreamPlayer3D.new()
	_voice.unit_size = 5.0
	_voice.max_distance = 45.0
	_voice.max_db = 4.0
	_voice.position.y = 1.7
	add_child(_voice)
	_voice_timer = _rng.randf_range(1.0, 5.0)

	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.8
	agent.radius = 0.5
	agent.height = 1.9
	add_child(agent)

	player = get_tree().get_first_node_in_group("player") as Player
	_pick_patrol_point()


# ------------------------------------------------------------------ rig

func _joint(parent: Node3D, pos: Vector3) -> Node3D:
	var j := Node3D.new()
	j.position = pos
	parent.add_child(j)
	return j


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	parent.add_child(mi)
	return mi


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 12
	m.rings = 4
	return m


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 16
	m.rings = 8
	return m


func _cone(r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = 0.0
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 6
	m.rings = 1
	return m


func _boxm(s: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = s
	return m


func _build_rig() -> void:
	var skin := Mats.skin()
	var cloth := Mats.flat(Color(0.03, 0.03, 0.035))
	var dark := Mats.flat(Color(0.0, 0.0, 0.0), 1.0)
	var mouth := Mats.flat(Color(0.12, 0.0, 0.01), 0.3)
	var tooth := Mats.flat(Color(0.78, 0.74, 0.62), 0.35)
	var claw := Mats.flat(Color(0.2, 0.18, 0.12), 0.4)
	var ember := Mats.glow(Color(1.0, 0.18, 0.05), 4.0)
	var blood := Mats.blood()

	var model := _joint(self, Vector3.ZERO)
	_pelvis = _joint(model, Vector3(0, 1.0, 0))
	_part(_pelvis, _capsule(0.12, 0.34), cloth, Vector3.ZERO, Vector3(0, 0, 90))

	# Legs: thin, wrapped in rags, bare clawed feet.
	for side in [-1.0, 1.0]:
		var hip := _joint(_pelvis, Vector3(0.11 * side, 0, 0))
		_part(hip, _capsule(0.055, 0.54), cloth, Vector3(0, -0.25, 0))
		var knee := _joint(hip, Vector3(0, -0.5, 0))
		_part(knee, _capsule(0.042, 0.54), skin, Vector3(0, -0.25, 0))
		_part(knee, _boxm(Vector3(0.08, 0.04, 0.24)), skin, Vector3(0, -0.5, -0.07))
		for t in 3:
			_part(knee, _cone(0.008, 0.07), claw, Vector3(-0.025 + t * 0.025, -0.51, -0.21), Vector3(-90, 0, 0))
		_hips.append(hip)
		_knees.append(knee)

	_spine = _joint(_pelvis, Vector3(0, 0.05, 0))
	# Narrow chest with ribs showing through the open coat.
	_part(_spine, _capsule(0.15, 0.72), skin, Vector3(0, 0.36, 0), Vector3.ZERO, Vector3(1.0, 1.0, 0.7))
	for i in 5:
		_part(_spine, _capsule(0.011, 0.24 - i * 0.015), skin, Vector3(0, 0.3 + i * 0.065, -0.1), Vector3(0, 0, 90))
	var coat_mesh := CylinderMesh.new()
	coat_mesh.top_radius = 0.18
	coat_mesh.bottom_radius = 0.36
	coat_mesh.height = 1.35
	coat_mesh.cap_top = false
	coat_mesh.cap_bottom = false
	coat_mesh.radial_segments = 20
	coat_mesh.rings = 6
	_part(_spine, coat_mesh, Mats.coat(), Vector3(0, 0.0, 0.02))
	# Old blood down the chest.
	for i in 4:
		_part(_spine, _capsule(0.013, _rng.randf_range(0.18, 0.34)), blood, Vector3(_rng.randf_range(-0.06, 0.06), 0.5, -0.108), Vector3(0, 0, _rng.randf_range(-8, 8)))

	# Arms: too long, with long claws.
	for side in [-1.0, 1.0]:
		var sh := _joint(_spine, Vector3(0.21 * side, 0.64, 0))
		_part(sh, _sphere(0.045), cloth, Vector3.ZERO)
		_part(sh, _capsule(0.042, 0.56), skin, Vector3(0, -0.26, 0))
		var el := _joint(sh, Vector3(0, -0.52, 0))
		_part(el, _capsule(0.035, 0.56), skin, Vector3(0, -0.26, 0))
		var hand := _joint(el, Vector3(0, -0.54, 0))
		_part(hand, _boxm(Vector3(0.03, 0.09, 0.075)), skin, Vector3(0, -0.03, 0))
		_part(hand, _sphere(0.03), blood, Vector3(0, -0.04, -0.01), Vector3.ZERO, Vector3(1.2, 1.4, 1.2))
		for f in 4:
			_part(hand, _cone(0.008, 0.21), claw, Vector3(0, -0.17, -0.035 + f * 0.023), Vector3(180 + _rng.randf_range(-12, 12), 0, _rng.randf_range(-8, 8)))
		_shoulders.append(sh)
		_elbows.append(el)

	# Neck and head.
	_neck = _joint(_spine, Vector3(0, 0.7, -0.02))
	_part(_neck, _capsule(0.045, 0.26), skin, Vector3(0, 0.1, 0))
	_head = _joint(_neck, Vector3(0, 0.2, -0.02))
	# Long narrow skull, heavy brow, slanted sunken sockets.
	_part(_head, _sphere(0.11), skin, Vector3(0, 0.08, 0.01), Vector3.ZERO, Vector3(0.8, 1.35, 1.0))
	_part(_head, _boxm(Vector3(0.12, 0.028, 0.04)), skin, Vector3(0, 0.118, -0.088), Vector3(12, 0, 0))
	for side in [-1.0, 1.0]:
		_part(_head, _sphere(0.026), dark, Vector3(0.04 * side, 0.09, -0.092), Vector3(0, 0, -18.0 * side), Vector3(1.35, 0.7, 0.6))
		_part(_head, _sphere(0.007), ember, Vector3(0.04 * side, 0.088, -0.106))
	_part(_head, _boxm(Vector3(0.018, 0.03, 0.012)), dark, Vector3(0, 0.035, -0.112))  # nose cavity
	var hollow := Mats.flat(Color(0.12, 0.11, 0.12), 0.8)
	for side in [-1.0, 1.0]:
		_part(_head, _capsule(0.012, 0.07), skin, Vector3(0.062 * side, 0.045, -0.06), Vector3(0, 25.0 * side, 90))   # cheekbone
		_part(_head, _sphere(0.03), hollow, Vector3(0.06 * side, 0.0, -0.045), Vector3.ZERO, Vector3(0.5, 1.2, 1.0))     # sunken cheek
		_part(_head, _sphere(0.035), hollow, Vector3(0.075 * side, 0.12, -0.02), Vector3.ZERO, Vector3(0.4, 1.0, 1.0))   # temple hollow
	for i in 7:
		var strand := _capsule(0.004, _rng.randf_range(0.12, 0.25))
		_part(_head, strand, Mats.flat(Color(0.05, 0.05, 0.05), 1.0), Vector3(_rng.randf_range(-0.05, 0.05), 0.12, _rng.randf_range(0.0, 0.09)), Vector3(_rng.randf_range(10, 40), 0, _rng.randf_range(-30, 30)))  # lank hair
	_part(_head, _boxm(Vector3(0.095, 0.05, 0.05)), mouth, Vector3(0, -0.04, -0.085))
	for i in 9:
		var x := lerpf(-0.042, 0.042, i / 8.0)
		var length := 0.07 if (i == 1 or i == 7) else _rng.randf_range(0.03, 0.05)
		_part(_head, _cone(0.006, length), tooth, Vector3(x, -0.06 - length * 0.35, -0.108 + absf(x) * 0.5), Vector3(180, 0, _rng.randf_range(-10, 10)))

	_jaw = _joint(_head, Vector3(0, -0.06, -0.02))
	_part(_jaw, _boxm(Vector3(0.09, 0.03, 0.11)), skin, Vector3(0, -0.035, -0.055))
	_part(_jaw, _boxm(Vector3(0.075, 0.02, 0.08)), mouth, Vector3(0, -0.017, -0.06))
	for i in 8:
		var x := lerpf(-0.036, 0.036, i / 7.0)
		_part(_jaw, _cone(0.005, _rng.randf_range(0.025, 0.045)), tooth, Vector3(x, -0.0, -0.1 + absf(x) * 0.5), Vector3(0, 0, _rng.randf_range(-10, 10)))
	# Blood smeared down the chin.
	for i in 4:
		_part(_jaw, _capsule(0.009, _rng.randf_range(0.07, 0.15)), blood, Vector3(_rng.randf_range(-0.035, 0.035), -0.08, -0.1), Vector3(_rng.randf_range(-10, 10), 0, _rng.randf_range(-10, 10)))

	# Drips falling from the chin.
	var drips := GPUParticles3D.new()
	drips.amount = 5
	drips.lifetime = 1.0
	drips.randomness = 0.6
	drips.visibility_aabb = AABB(Vector3(-1, -3, -1), Vector3(2, 4, 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.025
	pm.gravity = Vector3(0, -9.8, 0)
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.2
	pm.direction = Vector3(0, -1, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	drips.process_material = pm
	var drop := SphereMesh.new()
	drop.radius = 0.008
	drop.height = 0.022
	drop.material = blood
	drips.draw_pass_1 = drop
	drips.position = Vector3(0, -0.1, -0.1)
	_jaw.add_child(drips)


func _process(delta: float) -> void:
	_time += delta
	var hspeed := Vector2(velocity.x, velocity.z).length()
	var k := clampf(hspeed / 3.0, 0.0, 1.6)
	var hunting := state == State.HUNT
	var feeding := hunting and player != null and player.dead
	_gait += delta * (1.5 + hspeed * 1.9)
	var s := sin(_gait)

	# Posture: hunched, lower and further forward when hunting.
	var target_lean := -0.35
	if state == State.SEARCH or state == State.SUSPICIOUS:
		target_lean = -0.5
	if hunting:
		target_lean = -0.75
	if feeding:
		target_lean = -1.15
	_lean = lerpf(_lean, target_lean, clampf(delta * 4.0, 0.0, 1.0))
	_spine.rotation.x = _lean + sin(_time * 1.7) * 0.03
	_pelvis.position.y = 1.0 - absf(s) * 0.05 * k - (0.15 if hunting else 0.0) - (0.35 if feeding else 0.0)

	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		_hips[i].rotation.x = s * sgn * 0.55 * k + (0.3 if hunting else 0.0)
		_knees[i].rotation.x = -(0.15 + 0.75 * k * maxf(0.0, cos(_gait) * sgn)) - (0.3 if hunting else 0.0)
		var arm := -s * sgn * 0.35 * k + 0.3
		var elbow := 0.4
		if hunting:
			arm = 1.15 + s * sgn * 0.45
			elbow = 0.5 + sin(_time * 14.0 + i) * 0.15
		if _attack_anim > 0.0:
			arm = 1.9 * _attack_anim
			elbow = 0.1
		_shoulders[i].rotation.x = lerpf(_shoulders[i].rotation.x, arm, clampf(delta * 10.0, 0.0, 1.0))
		_shoulders[i].rotation.z = sgn * 0.12
		_elbows[i].rotation.x = lerpf(_elbows[i].rotation.x, elbow, clampf(delta * 10.0, 0.0, 1.0))
	_attack_anim = maxf(0.0, _attack_anim - delta * 3.0)

	# Twitchy head: snaps to random angles, sometimes a sharp tilt.
	_twitch_timer -= delta
	if _twitch_timer <= 0.0:
		_twitch_timer = _rng.randf_range(0.25, 2.2) * (0.5 if hunting else 1.0)
		var big := _rng.randf() < 0.2
		_twitch_target = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.7, 0.7) if big else _rng.randf_range(-0.15, 0.15))
	_twitch = _twitch.lerp(_twitch_target, clampf(delta * 22.0, 0.0, 1.0))
	_neck.rotation.x = -_lean * 0.6
	_head.rotation = Vector3(-_lean * 0.3 + _twitch.x, _twitch.y, _twitch.z)

	# Jaw hangs open; wide and shuddering when hunting or growling.
	var open := 0.22 + sin(_time * 2.5) * 0.05
	if _voice.playing:
		open += 0.25 + sin(_time * 30.0) * 0.06
	if hunting:
		open = 0.65 + sin(_time * 26.0) * 0.1
	_jaw.rotation.x = -open

	_update_voice(delta)


func _update_voice(delta: float) -> void:
	_voice_timer -= delta
	if _voice_timer > 0.0:
		return
	match state:
		State.PATROL:
			_say(["growl_1", "growl_2", "growl_3", "clicks_1", "clicks_2"], -3.0)
			_voice_timer = _rng.randf_range(4.0, 9.0)
		State.SUSPICIOUS, State.SEARCH:
			_say(["clicks_1", "clicks_2", "snarl"], 0.0)
			_voice_timer = _rng.randf_range(2.0, 4.0)
		State.HUNT:
			_say(["growl_1", "growl_2", "snarl"], 4.0)
			_voice_timer = _rng.randf_range(1.2, 2.2)


func _say(sounds: Array, db: float) -> void:
	_voice.stream = Sfx.pick(sounds)
	_voice.volume_db = db
	_voice.pitch_scale = _rng.randf_range(0.85, 1.1)
	_voice.play()


# ------------------------------------------------------------------- AI

func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	_attack_cd -= delta
	_update_senses(delta)

	var speed := 0.0
	match state:
		State.PATROL:
			speed = PATROL_SPEED
			if agent.is_navigation_finished():
				speed = 0.0
				_idle_timer -= delta
				if _idle_timer <= 0.0:
					_pick_patrol_point()
		State.SUSPICIOUS:
			_face(last_known, delta)
			_suspicious_timer += delta
			if _suspicious_timer > 2.0 and not seeing:
				_set_state(State.SEARCH)
		State.SEARCH:
			speed = SEARCH_SPEED
			if agent.is_navigation_finished():
				speed = 0.0
				_search_timer -= delta
				_wander_timer -= delta
				if _wander_timer <= 0.0:
					_wander_timer = 2.5
					agent.target_position = _nav_point_near(last_known, 6.0)
				if _search_timer <= 0.0:
					_set_state(State.PATROL)
		State.HUNT:
			speed = HUNT_SPEED
			_repath_timer -= delta
			if _repath_timer <= 0.0:
				_repath_timer = 0.2
				agent.target_position = player.global_position if seeing else last_known
			if player.dead:
				speed = 0.0
				_face(player.global_position, delta)
			elif global_position.distance_to(player.global_position) < ATTACK_RANGE and _attack_cd <= 0.0:
				_attack_cd = 1.2
				_attack_anim = 1.0
				player.take_damage(ATTACK_DAMAGE)
			if _lost_timer > 5.0 and not player.dead:
				_set_state(State.SEARCH)

	_move(speed, delta)


func _update_senses(delta: float) -> void:
	seeing = _can_see_player()
	if seeing:
		var dist := global_position.distance_to(player.global_position)
		var rate := lerpf(2.5, 0.6, clampf(dist / 25.0, 0.0, 1.0))
		awareness = minf(1.0, awareness + rate * delta)
		last_known = player.global_position
		_lost_timer = 0.0
		if awareness >= 1.0 and state != State.HUNT:
			_set_state(State.HUNT)
		elif state == State.PATROL and awareness > 0.25:
			_set_state(State.SUSPICIOUS)
	else:
		_lost_timer += delta
		if state != State.HUNT:
			awareness = maxf(0.0, awareness - 0.2 * delta)


func _can_see_player() -> bool:
	if player.dead or player.is_hidden():
		return false
	var eye_pos := global_position + Vector3.UP * 1.75
	var target := player.eye_position()
	var to_player := target - eye_pos
	var dist := to_player.length()
	var sight_range := 4.0 + 26.0 * player.get_visibility()
	if state == State.HUNT:
		sight_range = maxf(sight_range, 14.0)
	if dist > sight_range:
		return false
	if dist > 2.5:
		var fwd := -global_transform.basis.z
		if fwd.angle_to(to_player.normalized()) > deg_to_rad(FOV_DEG * 0.5):
			return false
	var q := PhysicsRayQueryParameters3D.create(eye_pos, target, 1 | 2)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit["collider"] == player


## Called through the "vampires" group by the player's footsteps.
func hear_noise(pos: Vector3, radius: float) -> void:
	if state == State.HUNT:
		return
	if global_position.distance_to(pos) <= radius:
		last_known = pos
		awareness = maxf(awareness, 0.35)
		_set_state(State.SEARCH)


func _set_state(s: State) -> void:
	if s == state:
		if s == State.SEARCH:
			_search_timer = 8.0
			agent.target_position = last_known
		return
	state = s
	match s:
		State.PATROL:
			_pick_patrol_point()
		State.SUSPICIOUS:
			_suspicious_timer = 0.0
			_voice_timer = 0.0
		State.SEARCH:
			_search_timer = 8.0
			_wander_timer = 0.0
			agent.target_position = last_known
		State.HUNT:
			awareness = 1.0
			_repath_timer = 0.0
			_say(["shriek"], 8.0)
			_voice_timer = 1.6
			started_hunt.emit()


func _move(speed: float, delta: float) -> void:
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	var horiz := Vector3.ZERO
	if speed > 0.0 and not agent.is_navigation_finished():
		var next := agent.get_next_path_position()
		var dir := next - global_position
		dir.y = 0.0
		if dir.length() > 0.05:
			dir = dir.normalized()
			horiz = dir * speed
			_face(global_position + dir, delta)
	velocity.x = move_toward(velocity.x, horiz.x, 25.0 * delta)
	velocity.z = move_toward(velocity.z, horiz.z, 25.0 * delta)
	move_and_slide()


func _face(point: Vector3, delta: float) -> void:
	var d := point - global_position
	d.y = 0.0
	if d.length() < 0.01:
		return
	var yaw := atan2(-d.x, -d.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 8.0, 0.0, 1.0))


func _pick_patrol_point() -> void:
	agent.target_position = _nav_point_near(home, 25.0)
	_idle_timer = _rng.randf_range(1.5, 4.0)


func _nav_point_near(p: Vector3, r: float) -> Vector3:
	var q := p + Vector3(_rng.randf_range(-r, r), 0.0, _rng.randf_range(-r, r))
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, q)
