extends CharacterBody3D
class_name Vampire
## Pack hunter. Hunts anything in group "prey" (the player and survivors).
## Senses: sight (range scales with the prey's light),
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
const PROXIMITY := 3.5            # senses you this close, any direction
const PACK_RADIUS := 30.0         # others within this range join a hunt

var state: State = State.PATROL
var awareness := 0.0          # 0..1, at 1 the hunt starts
var home := Vector3.ZERO
var seeing := false
var last_known := Vector3.ZERO

var agent: NavigationAgent3D
var player: Player
## Who it is after: the player or a survivor (anything in group "prey" with
## dead, is_hidden(), get_visibility(), eye_position(), take_damage()).
var target: Node3D
var _feed_timer := 0.0
var _stun := 0.0
var _slow := 0.0          # bear spray: choking, slowed, can't attack
var _hunt_t := 0.0        # seconds since this hunt started (head start ramp)
var _rng := RandomNumberGenerator.new()
var _lost_timer := 0.0
var _search_timer := 0.0
var _wander_timer := 0.0
var _suspicious_timer := 0.0
var _idle_timer := 0.0
var _repath_timer := 0.0
var _attack_cd := 0.0
var _attack_anim := 0.0
var _look_timer := 0.0
var _look_yaw := 0.0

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
	agent.path_desired_distance = 1.0
	agent.target_desired_distance = 1.0
	agent.path_height_offset = 0.5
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


## Outfits: what each turned townsperson was wearing.
const OUTFITS := [
	{"coat": Color(0.05, 0.05, 0.06), "coat_len": 1.15, "tatter": 0.5, "shirt": Color(0.5, 0.48, 0.44), "pants": Color(0.07, 0.07, 0.08), "fur": false},
	{"coat": Color(0.2, 0.23, 0.13), "coat_len": 0.78, "tatter": 0.15, "shirt": Color(0.32, 0.09, 0.07), "pants": Color(0.12, 0.14, 0.2), "fur": true},
	{"coat": Color(0.4, 0.07, 0.05), "coat_len": 0.78, "tatter": 0.15, "shirt": Color(0.14, 0.14, 0.16), "pants": Color(0.14, 0.14, 0.15), "fur": true},
	{"coat": null, "coat_len": 0.0, "tatter": 0.0, "shirt": Color(0.26, 0.28, 0.32), "pants": Color(0.12, 0.14, 0.2), "fur": false},
	{"coat": null, "coat_len": 0.0, "tatter": 0.0, "shirt": Color(0.42, 0.24, 0.08), "pants": Color(0.42, 0.24, 0.08), "fur": false},
	{"coat": Color(0.05, 0.06, 0.1), "coat_len": 0.72, "tatter": 0.0, "shirt": Color(0.6, 0.6, 0.58), "pants": Color(0.05, 0.06, 0.1), "fur": false},
]


func _build_rig() -> void:
	var skin := Mats.skin()
	var hair := Mats.flat(Color(0.012, 0.012, 0.016), 0.6)
	var eye := Mats.eye()
	var shadow := Mats.flat(Color(0.2, 0.22, 0.3), 0.7)
	var lips := Mats.flat(Color(0.24, 0.26, 0.34), 0.45)
	var mouth := Mats.flat(Color(0.08, 0.0, 0.01), 0.3)
	var tooth := Mats.flat(Color(0.86, 0.84, 0.78), 0.25)
	var blood := Mats.blood()
	var outfit: Dictionary = OUTFITS[_rng.randi() % OUTFITS.size()]
	var shirt := Mats.flat(outfit["shirt"], 0.85)
	var pants := Mats.flat(outfit["pants"], 0.9)
	var boots := Mats.flat(Color(0.05, 0.04, 0.035), 0.55)
	var has_coat: bool = outfit["coat"] != null
	var sleeve: Material = Mats.flat(outfit["coat"], 0.85) if has_coat else shirt
	var long_hair := _rng.randf() < 0.45

	var model := _joint(self, Vector3.ZERO)
	_pelvis = _joint(model, Vector3(0, 0.95, 0))
	_part(_pelvis, _capsule(0.13, 0.36), pants, Vector3.ZERO, Vector3(0, 0, 90))

	# Legs in trousers, heavy boots.
	for side in [-1.0, 1.0]:
		var hip := _joint(_pelvis, Vector3(0.1 * side, 0, 0))
		_part(hip, _capsule(0.075, 0.52), pants, Vector3(0, -0.24, 0))
		var knee := _joint(hip, Vector3(0, -0.47, 0))
		_part(knee, _capsule(0.062, 0.5), pants, Vector3(0, -0.23, 0))
		_part(knee, _boxm(Vector3(0.11, 0.1, 0.27)), boots, Vector3(0, -0.45, -0.045))
		_hips.append(hip)
		_knees.append(knee)

	# Torso: shirt, blood soaked down the front, coat over it.
	_spine = _joint(_pelvis, Vector3(0, 0.05, 0))
	_part(_spine, _capsule(0.17, 0.7), shirt, Vector3(0, 0.33, 0), Vector3.ZERO, Vector3(1.05, 1.0, 0.72))
	for i in 3:
		_part(_spine, _boxm(Vector3(_rng.randf_range(0.06, 0.13), _rng.randf_range(0.1, 0.3), 0.012)), blood, Vector3(_rng.randf_range(-0.06, 0.06), _rng.randf_range(0.3, 0.52), -0.124))
	if has_coat:
		var length: float = outfit["coat_len"]
		var coat_mesh := CylinderMesh.new()
		coat_mesh.top_radius = 0.19
		coat_mesh.bottom_radius = 0.34 if length > 1.0 else 0.27
		coat_mesh.height = length
		coat_mesh.cap_top = false
		coat_mesh.cap_bottom = false
		coat_mesh.radial_segments = 20
		coat_mesh.rings = 6
		_part(_spine, coat_mesh, Mats.coat(outfit["coat"], outfit["tatter"], length / 2.0, true), Vector3(0, 0.64 - length / 2.0, 0.01))
		if outfit["fur"]:
			var collar := TorusMesh.new()
			collar.inner_radius = 0.08
			collar.outer_radius = 0.13
			_part(_spine, collar, Mats.flat(Color(0.2, 0.17, 0.13), 1.0), Vector3(0, 0.66, 0.01))

	# Arms in sleeves, pale hands with bloodied fingers.
	for side in [-1.0, 1.0]:
		var sh := _joint(_spine, Vector3(0.21 * side, 0.6, 0))
		_part(sh, _sphere(0.07), sleeve, Vector3.ZERO)
		_part(sh, _capsule(0.058, 0.5), sleeve, Vector3(0, -0.23, 0))
		var el := _joint(sh, Vector3(0, -0.46, 0))
		_part(el, _capsule(0.05, 0.46), sleeve, Vector3(0, -0.21, 0))
		var hand := _joint(el, Vector3(0, -0.46, 0))
		_part(hand, _boxm(Vector3(0.04, 0.1, 0.085)), skin, Vector3(0, -0.04, 0))
		for f in 4:
			_part(hand, _capsule(0.009, 0.1), skin, Vector3(0, -0.12, -0.03 + f * 0.02), Vector3(_rng.randf_range(-15, 5), 0, 0))
		_part(hand, _sphere(0.03), blood, Vector3(0, -0.07, 0), Vector3.ZERO, Vector3(1.4, 1.6, 1.4))
		_shoulders.append(sh)
		_elbows.append(el)

	# Neck and head.
	_neck = _joint(_spine, Vector3(0, 0.67, -0.01))
	_part(_neck, _capsule(0.05, 0.18), skin, Vector3(0, 0.07, 0))
	_head = _joint(_neck, Vector3(0, 0.15, 0))
	_head.scale = Vector3(1.18, 1.18, 1.18)
	_part(_head, _sphere(0.105), skin, Vector3(0, 0.09, 0), Vector3.ZERO, Vector3(0.88, 1.12, 1.0))
	for side in [-1.0, 1.0]:
		_part(_head, _boxm(Vector3(0.012, 0.04, 0.025)), skin, Vector3(0.093 * side, 0.09, 0.0))   # ear
		# Slanted almond eyes, black and wet, outer corners up.
		_part(_head, _sphere(0.022), eye, Vector3(0.037 * side, 0.104, -0.09), Vector3(0, 0, 16.0 * side), Vector3(1.7, 0.66, 0.65))
		_part(_head, _boxm(Vector3(0.04, 0.008, 0.01)), shadow, Vector3(0.037 * side, 0.088, -0.094), Vector3(0, 0, 10.0 * side))    # dark under-eye
		_part(_head, _boxm(Vector3(0.04, 0.009, 0.012)), hair, Vector3(0.036 * side, 0.127, -0.098), Vector3(0, 0, -16.0 * side))   # brow, angled down
	_part(_head, _boxm(Vector3(0.022, 0.045, 0.03)), skin, Vector3(0, 0.07, -0.107), Vector3(-8, 0, 0))   # nose
	_part(_head, _boxm(Vector3(0.062, 0.011, 0.02)), lips, Vector3(0, 0.03, -0.1))
	_part(_head, _boxm(Vector3(0.06, 0.03, 0.05)), mouth, Vector3(0, 0.012, -0.082))
	# Jet-black hair: a cap, plus long strands or a messy crop.
	_part(_head, _sphere(0.113), hair, Vector3(0, 0.135, 0.014), Vector3(-8, 0, 0), Vector3(0.92, 0.82, 1.04))
	for i in 6:
		var fx := lerpf(-0.07, 0.07, i / 5.0)
		_part(_head, _capsule(0.014, _rng.randf_range(0.07, 0.11)), hair, Vector3(fx, 0.155, -0.075), Vector3(_rng.randf_range(-35, -20), 0, _rng.randf_range(-15, 15)))
	var strands := 14 if long_hair else 9
	for i in strands:
		var a := lerpf(-1.9, 1.9, i / float(strands - 1))
		var length := _rng.randf_range(0.28, 0.42) if long_hair else _rng.randf_range(0.06, 0.1)
		var px := sin(a) * 0.09
		var pz := cos(a) * 0.07 + 0.01
		_part(_head, _capsule(0.016, length), hair, Vector3(px, 0.13 - length * 0.42, pz), Vector3(_rng.randf_range(-6, 12), 0, -rad_to_deg(a) * 0.12))
	# Rows of small pointed teeth, upper and lower.
	for row in 2:
		for i in 7:
			var x := lerpf(-0.026, 0.026, i / 6.0)
			_part(_head, _cone(0.0045, 0.02), tooth, Vector3(x, 0.017, -0.1 + row * 0.012 + absf(x) * 0.4), Vector3(180, 0, 0))

	_jaw = _joint(_head, Vector3(0, 0.02, -0.02))
	_part(_jaw, _boxm(Vector3(0.085, 0.035, 0.09)), skin, Vector3(0, -0.028, -0.05))
	_part(_jaw, _boxm(Vector3(0.058, 0.01, 0.06)), mouth, Vector3(0, -0.008, -0.06))
	_part(_jaw, _boxm(Vector3(0.06, 0.01, 0.018)), lips, Vector3(0, -0.01, -0.093))
	for row in 2:
		for i in 6:
			var x := lerpf(-0.022, 0.022, i / 5.0)
			_part(_jaw, _cone(0.004, 0.017), tooth, Vector3(x, -0.0, -0.088 + row * 0.012 + absf(x) * 0.4))
	# Blood around the mouth and down the chin.
	for i in 5:
		_part(_jaw, _capsule(0.007, _rng.randf_range(0.04, 0.11)), blood, Vector3(_rng.randf_range(-0.035, 0.035), -0.05, -0.095), Vector3(_rng.randf_range(-10, 10), 0, _rng.randf_range(-12, 12)))
	_part(_head, _capsule(0.006, 0.05), blood, Vector3(0.03, 0.02, -0.098), Vector3(0, 0, 70))

	# Drips falling from the chin.
	var drips := GPUParticles3D.new()
	drips.amount = 4
	drips.lifetime = 1.0
	drips.randomness = 0.6
	drips.visibility_aabb = AABB(Vector3(-1, -3, -1), Vector3(2, 4, 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.02
	pm.gravity = Vector3(0, -9.8, 0)
	pm.initial_velocity_max = 0.2
	pm.direction = Vector3(0, -1, 0)
	drips.process_material = pm
	var drop := SphereMesh.new()
	drop.radius = 0.007
	drop.height = 0.02
	drop.material = blood
	drips.draw_pass_1 = drop
	drips.position = Vector3(0, -0.07, -0.09)
	_jaw.add_child(drips)

	# Fade out the many small parts at a distance (cheap LOD).
	for mi in find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visibility_range_end = 55.0


func _process(delta: float) -> void:
	_time += delta
	var hspeed := Vector2(velocity.x, velocity.z).length()
	var k := clampf(hspeed / 3.0, 0.0, 1.8)
	var hunting := state == State.HUNT
	var feeding: bool = hunting and target != null and target.dead
	_gait += delta * (1.2 + hspeed * 1.9)
	var s := sin(_gait)

	# Posture: nearly upright when calm, low and forward when hunting.
	var target_lean := -0.12
	if state == State.SEARCH or state == State.SUSPICIOUS:
		target_lean = -0.22
	if hunting:
		target_lean = -0.5
	if feeding:
		target_lean = -1.1
	_lean = lerpf(_lean, target_lean, clampf(delta * 4.0, 0.0, 1.0))
	_spine.rotation.x = _lean + sin(_time * 1.5) * 0.02
	_pelvis.position.y = 0.95 - absf(s) * 0.04 * k - (0.08 if hunting else 0.0) - (0.35 if feeding else 0.0)

	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		_hips[i].rotation.x = s * sgn * 0.5 * k + (0.2 if hunting else 0.0)
		_knees[i].rotation.x = -(0.05 + 0.8 * k * maxf(0.0, cos(_gait) * sgn)) - (0.2 if hunting else 0.0)
		var arm := -s * sgn * 0.3 * k + 0.05
		var elbow := 0.15 + 0.25 * k
		if hunting:
			arm = 0.95 + s * sgn * 0.35
			elbow = 0.35 + sin(_time * 12.0 + i) * 0.12
		if _attack_anim > 0.0:
			arm = 1.7 * _attack_anim
			elbow = 0.1
		_shoulders[i].rotation.x = lerpf(_shoulders[i].rotation.x, arm, clampf(delta * 10.0, 0.0, 1.0))
		_shoulders[i].rotation.z = sgn * 0.08
		_elbows[i].rotation.x = lerpf(_elbows[i].rotation.x, elbow, clampf(delta * 10.0, 0.0, 1.0))
	_attack_anim = maxf(0.0, _attack_anim - delta * 3.0)

	# Mostly still head with the odd sudden jerk.
	_twitch_timer -= delta
	if _twitch_timer <= 0.0:
		_twitch_timer = _rng.randf_range(0.8, 3.5) * (0.5 if hunting else 1.0)
		var jerk := _rng.randf() < 0.25
		_twitch_target = Vector3(_rng.randf_range(-0.15, 0.15), _rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.45, 0.45) if jerk else _rng.randf_range(-0.06, 0.06))
	_twitch = _twitch.lerp(_twitch_target, clampf(delta * 18.0, 0.0, 1.0))
	_neck.rotation.x = -_lean * 0.75
	_head.rotation = Vector3(-_lean * 0.25 + _twitch.x, _twitch.y, _twitch.z)

	# Lips pull back over the teeth when growling, hunting or biting.
	var open := 0.04
	if _voice.playing:
		open = 0.3 + sin(_time * 30.0) * 0.05
	if hunting:
		open = 0.5 + sin(_time * 22.0) * 0.08
	if _attack_anim > 0.0:
		open = 0.7
	_jaw.rotation.x = -open

	_update_voice(delta)


func _update_voice(delta: float) -> void:
	_voice_timer -= delta
	if _voice_timer > 0.0:
		return
	match state:
		State.PATROL:
			_say(["growl_1", "growl_2", "growl_3", "growl_4", "clicks_1", "clicks_2"], -3.0)
			_voice_timer = _rng.randf_range(4.0, 9.0)
		State.SUSPICIOUS, State.SEARCH:
			_say(["clicks_1", "clicks_2", "snarl", "snarl_2", "growl_2"], 0.0)
			_voice_timer = _rng.randf_range(2.0, 4.0)
		State.HUNT:
			_say(["growl_1", "growl_3", "growl_4", "snarl", "snarl_2"], 4.0)
			_voice_timer = _rng.randf_range(1.2, 2.2)


func _say(sounds: Array, db: float) -> void:
	_voice.stream = Sfx.pick(sounds)
	_voice.volume_db = db
	_voice.pitch_scale = _rng.randf_range(0.85, 1.1)
	_voice.play()


# ------------------------------------------------------------------- AI

## Freeze for t seconds (scripted moments, UV lamp later).
func stun(t: float) -> void:
	_stun = maxf(_stun, t)


## Caught in a bear-spray cloud: a short recoil, then t seconds choking and slowed.
func spray_hit(t: float) -> void:
	var fresh := _slow <= 0.0
	_slow = maxf(_slow, t)
	stun(0.7)
	if fresh:
		_say(["snarl", "snarl_2", "growl_1", "growl_3"], 2.0)
		_voice_timer = 2.0


func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	if _stun > 0.0:
		_stun -= delta
		velocity = Vector3.ZERO
		return
	_attack_cd -= delta
	_slow = maxf(0.0, _slow - delta)
	_hunt_t += delta
	_update_senses(delta)

	var speed := 0.0
	match state:
		State.PATROL:
			speed = PATROL_SPEED
			if agent.is_navigation_finished():
				speed = 0.0
				_idle_timer -= delta
				_look_timer -= delta
				if _look_timer <= 0.0:
					_look_timer = _rng.randf_range(0.8, 2.0)
					_look_yaw = rotation.y + _rng.randf_range(-2.2, 2.2)
				rotation.y = lerp_angle(rotation.y, _look_yaw, clampf(delta * 3.0, 0.0, 1.0))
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
			# Head start: the shriek roots it for a moment, then it builds up to full
			# speed, so a sprinting player stays ahead for about 3 seconds.
			speed = HUNT_SPEED * clampf(remap(_hunt_t, 0.4, 3.2, 0.55, 1.0), 0.0, 1.0) if _hunt_t > 0.4 else 0.0
			if target == null or not is_instance_valid(target):
				_set_state(State.SEARCH)
			elif target.dead:
				# Feed on a fallen survivor for a while; stay on the player for good.
				speed = 0.0
				_face(target.global_position, delta)
				if target != player:
					_feed_timer += delta
					if _feed_timer > 8.0:
						_feed_timer = 0.0
						target = null
						_set_state(State.PATROL)
			else:
				_repath_timer -= delta
				if _repath_timer <= 0.0:
					_repath_timer = 0.2
					agent.target_position = target.global_position if seeing else last_known
				var dist := global_position.distance_to(target.global_position)
				if dist < 3.0:
					_face(target.global_position, delta)
				if dist < ATTACK_RANGE and _attack_cd <= 0.0 and _slow <= 0.0:
					_attack_cd = 1.2
					_attack_anim = 1.0
					target.take_damage(ATTACK_DAMAGE)
				if _lost_timer > 5.0:
					_set_state(State.SEARCH)

	if _slow > 0.0:
		speed *= 0.3
	_move(speed, delta)


func _update_senses(delta: float) -> void:
	# Close range first: anything alive within reach, any direction.
	if state != State.HUNT:
		for p in get_tree().get_nodes_in_group("prey"):
			if _senses_close(p):
				target = p
				last_known = p.global_position
				_set_state(State.HUNT)
				return
	# Sight: keep the current target if still visible, otherwise the nearest seen.
	var best: Node3D = null
	var best_d := INF
	for p in get_tree().get_nodes_in_group("prey"):
		if _can_see(p):
			var d := global_position.distance_to(p.global_position)
			if p == target:
				d *= 0.5
			if d < best_d:
				best_d = d
				best = p
	if state == State.HUNT and target != null and is_instance_valid(target) and not target.dead:
		seeing = _can_see(target)
		if not seeing and best != null:
			target = best
			seeing = true
	else:
		if best != null:
			target = best
		seeing = best != null
	if seeing:
		var dist := global_position.distance_to(target.global_position)
		var rate := lerpf(6.0, 0.8, clampf(dist / 25.0, 0.0, 1.0))
		awareness = minf(1.0, awareness + rate * delta)
		last_known = target.global_position
		_lost_timer = 0.0
		if awareness >= 1.0 and state != State.HUNT:
			_set_state(State.HUNT)
		elif state == State.PATROL and awareness > 0.25:
			_set_state(State.SUSPICIOUS)
	else:
		_lost_timer += delta
		if state != State.HUNT:
			awareness = maxf(0.0, awareness - 0.2 * delta)


func _can_see(p: Node3D) -> bool:
	if p.dead or p.is_hidden():
		return false
	var eye_pos := global_position + Vector3.UP * 1.75
	var aim: Vector3 = p.eye_position()
	var to_p := aim - eye_pos
	var dist := to_p.length()
	var sight_range: float = 4.0 + 26.0 * p.get_visibility()
	if state == State.HUNT and p == target:
		sight_range = maxf(sight_range, 14.0)
	if dist > sight_range:
		return false
	if dist > 2.5:
		var fwd := -global_transform.basis.z
		if fwd.angle_to(to_p.normalized()) > deg_to_rad(FOV_DEG * 0.5):
			return false
	var q := PhysicsRayQueryParameters3D.create(eye_pos, aim, 1 | 2 | 8)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit["collider"] == p


## Within arm's reach: it can smell and hear you, whichever way it faces.
func _senses_close(p: Node3D) -> bool:
	if p.dead or p.is_hidden():
		return false
	var from := global_position + Vector3.UP * 1.2
	var to := p.global_position + Vector3.UP * 0.8
	if from.distance_to(to) > PROXIMITY:
		return false
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Called through the "vampires" group by footsteps, screams and other noise.
func hear_noise(pos: Vector3, radius: float) -> void:
	if state == State.HUNT:
		return
	var dist := global_position.distance_to(pos)
	if dist > radius:
		return
	last_known = pos
	if dist <= maxf(radius * 0.5, PROXIMITY):
		# Heard right beside it: go for whoever is closest to the sound.
		var nearest: Node3D = null
		var nd := 4.0
		for p in get_tree().get_nodes_in_group("prey"):
			var d := (p as Node3D).global_position.distance_to(pos)
			if d < nd and not p.is_hidden():
				nd = d
				nearest = p
		if nearest != null:
			target = nearest
			_set_state(State.HUNT)
			return
	awareness = maxf(awareness, 0.4)
	_set_state(State.SEARCH)


## Another vampire started hunting nearby.
func pack_alert(from: Vector3, target_pos: Vector3, caller: Node, prey: Node3D = null) -> void:
	if caller == self or state == State.HUNT or player == null or player.dead:
		return
	var dist := global_position.distance_to(from)
	if dist > PACK_RADIUS:
		return
	last_known = target_pos
	if dist < 18.0 and prey != null:
		target = prey
		_set_state(State.HUNT, false)
	else:
		awareness = maxf(awareness, 0.6)
		_set_state(State.SEARCH)


func _set_state(s: State, loud := true) -> void:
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
			_hunt_t = 0.0
			_repath_timer = 0.0
			_lost_timer = 0.0
			_face_instantly(last_known)
			if loud:
				_say(["shriek_1", "shriek_2", "shriek_3", "shriek_4"], 6.0)
				_voice_timer = 1.6
				get_tree().call_group("vampires", "pack_alert", global_position, last_known, self, target)
			else:
				_say(["snarl", "snarl_2", "growl_3"], 4.0)
				_voice_timer = 1.0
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


func _face_instantly(point: Vector3) -> void:
	var d := point - global_position
	d.y = 0.0
	if d.length() > 0.01:
		rotation.y = atan2(-d.x, -d.z)


func _face(point: Vector3, delta: float) -> void:
	var d := point - global_position
	d.y = 0.0
	if d.length() < 0.01:
		return
	var yaw := atan2(-d.x, -d.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 8.0, 0.0, 1.0))


func _pick_patrol_point() -> void:
	agent.target_position = _nav_point_near(home, 25.0)
	_idle_timer = _rng.randf_range(2.0, 5.0)


func _nav_point_near(p: Vector3, r: float) -> Vector3:
	var q := p + Vector3(_rng.randf_range(-r, r), 0.0, _rng.randf_range(-r, r))
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, q)
