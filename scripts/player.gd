extends CharacterBody3D
class_name Player
## First-person survivor: movement, crouch, sprint, stamina, flashlight
## battery, noise emission and hiding. Builds its own nodes in code.

signal died
signal damaged

const WALK_SPEED := 3.2
const SPRINT_SPEED := 5.8
const CROUCH_SPEED := 1.6
const DEEP_SNOW_FACTOR := 0.8      # off the cleared street
const MOUSE_SENS := 0.0022
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.0
const GRAVITY := 18.0

# Noise radius (metres) emitted every footstep tick.
const NOISE_CROUCH := 2.0
const NOISE_WALK := 7.0
const NOISE_SPRINT := 16.0

var health := 100.0
var stamina := 100.0
var battery := 100.0
var flashlight_on := true
var crouching := false
var sprinting := false
var dead := false
var frozen := false          # set when the day ends
var hide_zones := 0          # incremented by HideZone areas
## Day hooks (Days 6+). Days set these; the defaults change nothing.
var speed_mult := 1.0            # e.g. carrying a heavy jerrycan
var noise_mult := 1.0            # scales every footstep noise radius
var stamina_regen_mult := 1.0    # e.g. painkillers (Day 10)
var can_sprint := true           # false while carrying something heavy

var head: Node3D
var camera: Camera3D
var flashlight: SpotLight3D
var _shape: CapsuleShape3D
var _col: CollisionShape3D
var _noise_timer := 0.0
var _bob_t := 0.0
var _shake := 0.0
var _flicker_t := 0.0
var _steps: AudioStreamPlayer
var _hit_sfx: AudioStreamPlayer


func _ready() -> void:
	add_to_group("player")
	add_to_group("prey")
	collision_layer = 2
	collision_mask = 1

	_col = CollisionShape3D.new()
	_shape = CapsuleShape3D.new()
	_shape.radius = 0.35
	_shape.height = STAND_HEIGHT
	_col.shape = _shape
	_col.position.y = STAND_HEIGHT / 2.0
	add_child(_col)

	head = Node3D.new()
	head.position.y = STAND_HEIGHT - 0.18
	add_child(head)

	camera = Camera3D.new()
	camera.fov = 75.0
	camera.near = 0.05
	camera.current = true
	head.add_child(camera)

	flashlight = SpotLight3D.new()
	flashlight.spot_range = 28.0
	flashlight.spot_angle = 24.0
	flashlight.spot_angle_attenuation = 1.6
	flashlight.light_energy = 5.0
	flashlight.light_color = Color(1.0, 0.92, 0.78)
	flashlight.light_volumetric_fog_energy = 1.5
	flashlight.shadow_enabled = true
	flashlight.position = Vector3(0.18, -0.15, 0.0)
	camera.add_child(flashlight)

	_steps = AudioStreamPlayer.new()
	add_child(_steps)
	_hit_sfx = AudioStreamPlayer.new()
	_hit_sfx.stream = Sfx.get_stream("hit")
	add_child(_hit_sfx)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if dead or frozen or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		var mm := event as InputEventMouseMotion
		var sens: float = MOUSE_SENS * float(GameState.settings.get("mouse_sensitivity", 1.0))
		rotate_y(-mm.relative.x * sens)
		head.rotate_x(-mm.relative.y * sens)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))
	elif event is InputEventMouseButton and event.is_pressed() and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event.is_action_pressed("spray") and not dead and not frozen and not get_tree().paused:
		_use_spray()
	elif event.is_action_pressed("command") and not dead and not frozen:
		_command_group()
	elif event.is_action_pressed("flashlight") and not dead:
		if battery > 0.0:
			flashlight_on = not flashlight_on


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0

	if dead or frozen:
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
		move_and_slide()
		return

	# Crouch (stay down if something is above us).
	var want_crouch := Input.is_action_pressed("crouch")
	if not want_crouch and crouching and _blocked_above():
		want_crouch = true
	crouching = want_crouch
	var target_h := CROUCH_HEIGHT if crouching else STAND_HEIGHT
	_shape.height = move_toward(_shape.height, target_h, delta * 5.0)
	_col.position.y = _shape.height / 2.0
	head.position.y = _shape.height - 0.18

	# Movement.
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var moving := input.length() > 0.1
	var dir := (transform.basis * Vector3(input.x, 0.0, input.y)).normalized()
	sprinting = can_sprint and Input.is_action_pressed("sprint") and moving and not crouching and stamina > 5.0
	var speed := WALK_SPEED
	if crouching:
		speed = CROUCH_SPEED
	elif sprinting:
		speed = SPRINT_SPEED
	if absf(global_position.x) > 7.0:
		speed *= DEEP_SNOW_FACTOR
	speed *= speed_mult
	var accel := 10.0 if is_on_floor() else 2.0
	velocity.x = lerpf(velocity.x, dir.x * speed, clampf(accel * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, dir.z * speed, clampf(accel * delta, 0.0, 1.0))
	move_and_slide()
	if moving and is_on_floor() and is_on_wall():
		_try_step_up(dir)

	# Stamina.
	if sprinting:
		stamina = maxf(0.0, stamina - 22.0 * delta)
	else:
		stamina = minf(100.0, stamina + 12.0 * stamina_regen_mult * delta)

	# Battery.
	if flashlight_on:
		battery = maxf(0.0, battery - 0.4 * delta)
		if battery <= 0.0:
			flashlight_on = false
	_update_flashlight(delta)

	# Noise: one event per footstep tick while moving.
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horizontal_speed > 0.5:
		_noise_timer -= delta
		if _noise_timer <= 0.0:
			var radius := NOISE_WALK
			_noise_timer = 0.5
			_steps.volume_db = -9.0
			if crouching:
				radius = NOISE_CROUCH
				_noise_timer = 0.7
				_steps.volume_db = -18.0
			elif sprinting:
				radius = NOISE_SPRINT
				_noise_timer = 0.32
				_steps.volume_db = -3.0
			_steps.stream = Sfx.pick(["step_1", "step_2", "step_3", "step_4"])
			_steps.pitch_scale = randf_range(0.85, 1.15)
			_steps.play()
			get_tree().call_group("vampires", "hear_noise", global_position, radius * noise_mult)
	else:
		_noise_timer = 0.0

	# Head bob and shake.
	if horizontal_speed > 0.5:
		_bob_t += delta * horizontal_speed * 2.2
	camera.position.y = sin(_bob_t) * 0.035 * clampf(horizontal_speed / 3.0, 0.0, 1.5)
	_shake = maxf(0.0, _shake - delta * 1.5)
	camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.08
	camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.08


func _update_flashlight(delta: float) -> void:
	flashlight.visible = flashlight_on
	if not flashlight_on:
		return
	if battery < 15.0:
		_flicker_t -= delta
		if _flicker_t <= 0.0:
			_flicker_t = randf_range(0.04, 0.3)
			flashlight.light_energy = 5.0 if randf() > 0.35 else randf_range(0.2, 1.5)
	else:
		flashlight.light_energy = 5.0


## Climb steps up to STEP_HEIGHT (porch stairs are 0.4 m).
const STEP_HEIGHT := 0.45

func _try_step_up(dir: Vector3) -> void:
	var up := Vector3.UP * STEP_HEIGHT
	var fwd := dir * 0.25
	if test_move(global_transform, up):
		return
	var raised := global_transform.translated(up)
	if test_move(raised, fwd):
		return
	global_position += up + fwd
	apply_floor_snap()


## Q: tell every survivor to wait here, or to follow again.
func _command_group() -> void:
	var group := get_tree().get_nodes_in_group("survivors").filter(func(s): return not s.dead and s.order != Survivor.Order.HOLD)
	if group.is_empty():
		return
	var any_following := group.any(func(s): return s.order == Survivor.Order.FOLLOW)
	for s in group:
		(s as Survivor).set_order(Survivor.Order.WAIT if any_following else Survivor.Order.FOLLOW)
	get_tree().call_group("hud", "show_hint", "Group: WAIT here" if any_following else "Group: FOLLOW me", 2.0)


func _blocked_above() -> bool:
	var from := global_position + Vector3.UP * 0.9
	var to := global_position + Vector3.UP * (STAND_HEIGHT + 0.05)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


var _spray_cd := 0.0

func _use_spray() -> void:
	if Time.get_ticks_msec() / 1000.0 < _spray_cd:
		return
	if GameState.spray <= 0:
		get_tree().call_group("hud", "show_hint", "Out of bear spray.", 2.0)
		return
	_spray_cd = Time.get_ticks_msec() / 1000.0 + 1.0
	GameState.spray -= 1
	var fwd := -camera.global_transform.basis.z
	var cloud := SprayCloud.new()
	get_parent().add_child(cloud)
	cloud.global_position = camera.global_position + fwd * 0.6 + Vector3.DOWN * 0.15
	cloud.launch(fwd)
	get_tree().call_group("vampires", "hear_noise", global_position, 6.0)


func is_hidden() -> bool:
	return hide_zones > 0 and crouching


## 0 = invisible, 1 = lit up. Vampires scale their sight range by this.
func get_visibility() -> float:
	if is_hidden():
		return 0.0
	var v := 0.3
	if crouching:
		v = 0.15
	if sprinting:
		v = maxf(v, 0.5)
	if flashlight_on:
		v = 1.0
	return v


func eye_position() -> Vector3:
	return global_position + Vector3.UP * head.position.y


func take_damage(amount: float) -> void:
	if dead:
		return
	health = maxf(0.0, health - amount)
	_shake = 1.0
	_hit_sfx.play()
	damaged.emit()
	if health <= 0.0:
		dead = true
		flashlight_on = false
		flashlight.visible = false
		# Fall to the ground.
		var t := create_tween()
		t.tween_property(head, "position:y", 0.3, 0.6)
		t.parallel().tween_property(head, "rotation:z", deg_to_rad(70.0), 0.6)
		died.emit()
