extends CharacterBody3D
class_name Dog
## The dog companion: Skygge, the last of Henrik's sled dogs (found on Day 11).
## Procedural husky-type mesh and animation, no imported assets.
##
## ---------------------------------------------------------------- API
## Spawn (any day; position before add_child, the player must already exist):
##     var dog := Dog.new()
##     dog.dog_name = str(GameState.flags.get("dog_name", GameState.DOG_NAME))
##     dog.position = spot
##     add_child(dog)
##     dog.set_mode(Dog.Mode.FOLLOW)
## Only spawn her if GameState.flags.has_dog and not flags.dog_dead.
##
## Modes (set_mode):
##   FOLLOW  trots after the player along their footsteps (a breadcrumb trail, so she
##           gets through doorways, under houses and up porch steps; the nav mesh is a
##           fallback). When the player crouches in a hide zone she goes to them and
##           lies flat; is_hidden() is true while she lies inside a hide zone.
##   STAY    sits where she is. Q (the group command) toggles FOLLOW/STAY together with
##           the survivors; with no survivors around Q toggles just her.
##   HOLD    scripted: lies at hold_point (or where she is), ignores Q. Attic days.
##   HIDING  scripted: cowering flat and shaking; never growls. Day 11 under the church.
## set_whimpering(on)   looping 3D whimper (audio/dog_whimper.wav), audible ~70 m.
##
## Early warning, the point of having her:
##   Four times a second she checks every node in group "vampires". If one is within
##   growl_range (20 m) of her and NOT in the player's line of sight (inside the view
##   cone, unobstructed, within 30 m), she growls: a low growl every ~1.8 s, a HUD cue
##   naming the direction, and each growl is a noise event of growl_noise (6 m) via
##   call_group("vampires", "hear_noise", pos, r). So she warns you, and she's a risk.
##   Signals: growl_started, growl_stopped, growled(pos) (once per audible growl).
## Hush: while she growls, the player holds E within HUSH_RANGE to cover her muzzle:
##   no noise, only a muffled sound, and she stops following. After hush_settle seconds
##   (6) of hushing she settles and won't growl again for settle_cooldown seconds (20).
##   Signal settled. hush_prompt_active() is true while the hush prompt owns E, so a day
##   with its own E prompts (calming survivors) can stand aside.
## Prey: in group "prey" while huntable and alive, with the same interface as survivors
##   (dead, is_hidden(), get_visibility(), eye_position(), take_damage()). Vampires hunt
##   and feed on her like a survivor. health 50 = two hits.
##   Death: flags["dog_dead"] = true, a yelp, blood, signal died(dog). Days 12-30 check
##   that flag before spawning her. set_huntable(false) takes her out of "prey".
## Other knobs: growl_enabled, growl_range, growl_noise, show_cue (the HUD line),
##   commands_enabled (Q), active (false = inert: no growls, no cue).

signal died(dog: Dog)
signal growl_started
signal growl_stopped
signal growled(pos: Vector3)
signal settled

enum Mode { FOLLOW, STAY, HOLD, HIDING }

const WALK := 3.3
const RUN := 6.3
const SNEAK := 1.7
const GRAVITY := 18.0
const FOLLOW_GAP := 1.9
const CRUMB_STEP := 0.6
const MAX_CRUMBS := 500
const HUSH_RANGE := 1.7
const STEP_HEIGHT := 0.45
const SEE_RANGE := 30.0
const SEE_HALF_ANGLE := 52.0         # degrees from the camera's forward

var dog_name := "Skygge"
var mode: Mode = Mode.FOLLOW
var hold_point := Vector3.INF
var health := 50.0
var dead := false
var huntable := true
var growl_enabled := true
var growl_range := 20.0
var growl_noise := 6.0
var hush_settle := 6.0
var settle_cooldown := 20.0
var show_cue := true
var commands_enabled := true
var active := true
var whimpering := false
var growling := false
var hushed := false                  # the player's hand is over her muzzle right now
var lying := false                   # true while she's lying flat (hiding with you)

var player: Player
var agent: NavigationAgent3D

var _crumbs: Array[Vector3] = []
var _goal := Vector3.INF
var _think_t := 0.0
var _sense_t := 0.0
var _growl_t := 0.0
var _hush_t := 0.0
var _settle_t := 0.0
var _in_zone := false
var _zone_t := 0.0
var _threat: Node3D
var _stuck_t := 0.0
var _side := Vector3.ZERO
var _side_t := 0.0
var _nav_t := 0.0
var _far_t := 0.0
var _idle_t := 0.0
var _prompt_on := false

# Rig.
var _model: Node3D
var _torso: Node3D
var _neck: Node3D
var _head: Node3D
var _jaw: Node3D
var _tail: Node3D
var _tail_segs: Array[Node3D] = []
var _ears: Array[Node3D] = []
var _hips: Array[Node3D] = []        # FL, FR, BL, BR
var _knees: Array[Node3D] = []
var _gait := 0.0
var _time := 0.0
var _sit := 0.0
var _lie := 0.0
var _look := 0.0
var _look_t := 0.0

var _voice: AudioStreamPlayer3D
var _whine: AudioStreamPlayer3D
var _label: Label3D
var _cue_layer: CanvasLayer
var _cue: Label

const LEG_PHASE := [0.0, PI, PI, 0.0]          # trot: diagonal pairs together


func _ready() -> void:
	add_to_group("dogs")
	if huntable:
		add_to_group("prey")
	collision_layer = 8                         # same as survivors: vampires can see her
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.24
	cap.height = 0.72
	col.shape = cap
	col.position.y = 0.36
	add_child(col)
	_build_rig()

	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.8
	agent.target_desired_distance = 1.0
	agent.path_height_offset = 0.4
	agent.radius = 0.3
	agent.height = 0.8
	add_child(agent)

	_voice = AudioStreamPlayer3D.new()
	_voice.unit_size = 4.0
	_voice.max_distance = 40.0
	_voice.position = Vector3(0, 0.6, -0.5)
	add_child(_voice)
	_whine = AudioStreamPlayer3D.new()
	_whine.unit_size = 7.0
	_whine.max_distance = 75.0
	_whine.volume_db = 4.0
	_whine.position = Vector3(0, 0.5, -0.5)
	var ws := Sfx.get_stream("dog_whimper")
	if ws is AudioStreamWAV:
		var w := ws as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	_whine.stream = ws
	add_child(_whine)

	_label = Label3D.new()
	_label.text = dog_name
	_label.font_size = 22
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.modulate = Color(0.8, 0.85, 0.9, 0.0)
	_label.position.y = 1.05
	_label.no_depth_test = true
	add_child(_label)

	if show_cue:
		_cue_layer = CanvasLayer.new()
		_cue_layer.layer = 10
		add_child(_cue_layer)
		_cue = Label.new()
		_cue.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 32)
		_cue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_cue.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_cue.offset_top += 70.0
		_cue.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cue.add_theme_font_size_override("font_size", 18)
		_cue.add_theme_color_override("font_color", Color(1.0, 0.62, 0.38))
		_cue.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
		_cue.add_theme_constant_override("shadow_offset_x", 2)
		_cue.add_theme_constant_override("shadow_offset_y", 2)
		_cue_layer.add_child(_cue)

	player = get_tree().get_first_node_in_group("player") as Player
	if whimpering:
		_whine.play()


# ------------------------------------------------------------------ API

func set_mode(m: Mode) -> void:
	mode = m
	_goal = Vector3.INF
	if m == Mode.FOLLOW:
		_crumbs.clear()
	if m == Mode.HIDING and growling:
		_stop_growl()


func set_whimpering(on: bool) -> void:
	whimpering = on
	if _whine == null:
		return
	if on and not dead:
		if not _whine.playing:
			_whine.play()
	else:
		_whine.stop()


func set_huntable(on: bool) -> void:
	huntable = on
	if on and not dead:
		add_to_group("prey")
	else:
		remove_from_group("prey")


func hush_prompt_active() -> bool:
	return _prompt_on


## True if the player is close enough to hush her (whether or not she's growling).
func player_near(r := HUSH_RANGE) -> bool:
	return player != null and global_position.distance_to(player.global_position) <= r


# ---------------------------------------------------------- prey interface

func is_hidden() -> bool:
	return not dead and _in_zone and (lying or mode == Mode.HIDING)


func get_visibility() -> float:
	if dead or is_hidden():
		return 0.0
	if lying or mode == Mode.HIDING or mode == Mode.HOLD:
		return 0.07
	if _sit > 0.5:
		return 0.11
	return 0.18


func eye_position() -> Vector3:
	return global_position + Vector3.UP * (0.35 if lying else 0.7)


func take_damage(amount: float) -> void:
	if dead:
		return
	health -= amount
	_voice.stream = Sfx.get_stream("dog_yelp")
	_voice.volume_db = 4.0
	_voice.pitch_scale = randf_range(0.95, 1.1)
	_voice.play()
	if health <= 0.0:
		_die()


func _die() -> void:
	dead = true
	hushed = false
	if growling:
		_stop_growl()
	remove_from_group("prey")
	set_whimpering(false)
	_label.visible = false
	if _cue:
		_cue.text = ""
	GameState.flags["dog_dead"] = true
	var at := global_position
	var host := get_parent()
	Gore.burst(host, at + Vector3(0, 0.5, 0), Vector3.ZERO, 1.0)
	Gore.pool(host, at, randf_range(1.4, 1.9), 8.0)
	var t := create_tween()
	t.tween_property(_model, "rotation:z", deg_to_rad(88.0), 0.45).set_trans(Tween.TRANS_QUAD)
	t.parallel().tween_property(_model, "position:y", 0.05, 0.45)
	died.emit(self)


# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("command") or not commands_enabled or dead:
		return
	if mode != Mode.FOLLOW and mode != Mode.STAY:
		return
	if player == null or player.dead or player.frozen or get_tree().paused:
		return
	# After the player has toggled the survivors, so we can match them.
	_apply_command.call_deferred()


func _apply_command() -> void:
	var group := get_tree().get_nodes_in_group("survivors").filter(func(s): return not s.dead and s.order != Survivor.Order.HOLD)
	var text := ""
	if group.is_empty():
		set_mode(Mode.STAY if mode == Mode.FOLLOW else Mode.FOLLOW)
		text = "%s: STAY" % dog_name if mode == Mode.STAY else "%s: HEEL" % dog_name
	else:
		var waiting: bool = group.any(func(s): return s.order == Survivor.Order.WAIT)
		set_mode(Mode.STAY if waiting else Mode.FOLLOW)
		text = "Group: WAIT here  ·  %s: STAY" % dog_name if waiting else "Group: FOLLOW me  ·  %s: HEEL" % dog_name
	get_tree().call_group("hud", "show_hint", text, 2.0)


# ------------------------------------------------------------- movement

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Player
	if dead or player == null:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	_record_crumbs()
	var want := Vector3.ZERO
	lying = false
	match mode:
		Mode.FOLLOW:
			want = _follow(delta)
		Mode.HOLD:
			lying = true
			if hold_point != Vector3.INF:
				var to := hold_point - global_position
				to.y = 0.0
				if to.length() > 0.4:
					want = to.normalized() * WALK
					lying = false
		Mode.HIDING:
			lying = true
		Mode.STAY:
			pass
	if hushed:
		want = Vector3.ZERO
	if _side_t > 0.0:
		_side_t -= delta
		want = _side * WALK
	velocity.x = move_toward(velocity.x, want.x, 22.0 * delta)
	velocity.z = move_toward(velocity.z, want.z, 22.0 * delta)
	move_and_slide()
	_unstick(want, delta)

	# Face where she's going, the threat she's growling at, or the player.
	var face := Vector3.INF
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	if hv.length() > 0.4:
		face = global_position + hv
	elif growling and _threat != null and is_instance_valid(_threat):
		face = _threat.global_position
	elif mode == Mode.FOLLOW or mode == Mode.STAY:
		face = player.global_position
	if face != Vector3.INF:
		var d := face - global_position
		d.y = 0.0
		if d.length() > 0.05:
			rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), clampf(delta * (8.0 if hv.length() > 0.4 else 3.0), 0.0, 1.0))


func _record_crumbs() -> void:
	if not player.is_on_floor():
		return
	var p := player.global_position
	if _crumbs.is_empty() or _crumbs[_crumbs.size() - 1].distance_to(p) > CRUMB_STEP:
		_crumbs.append(p)
		if _crumbs.size() > MAX_CRUMBS:
			_crumbs.remove_at(0)


func _follow(delta: float) -> Vector3:
	var to_p := player.global_position - global_position
	to_p.y = 0.0
	var dp := to_p.length()
	var hiding := player.is_hidden()
	var gap := 0.9 if hiding else FOLLOW_GAP
	if dp <= gap:
		lying = hiding
		_far_t = 0.0
		_goal = Vector3.INF
		return Vector3.ZERO
	_think_t -= delta
	if _think_t <= 0.0 or _goal == Vector3.INF:
		_think_t = 0.2
		_goal = _pick_goal()
	_catch_up(dp, delta)
	var dir := _goal - global_position
	dir.y = 0.0
	if dir.length() < 0.35:
		_think_t = 0.0
		if not _crumbs.is_empty() and _crumbs[0].distance_to(_goal) < 0.01:
			_crumbs.remove_at(0)
		return Vector3.ZERO
	var speed := WALK
	if dp > 7.0 or player.sprinting:
		speed = RUN
	elif player.crouching and dp < 8.0:
		speed = SNEAK
	if hiding:
		speed = maxf(speed, WALK)
	return dir.normalized() * speed


## Straight to the player if there's a clear line, otherwise the newest footstep
## she can see, otherwise the oldest one, otherwise the nav mesh.
func _pick_goal() -> Vector3:
	var p := player.global_position
	if _nav_t <= 0.0 and _clear(global_position, p):
		_crumbs.clear()
		return p
	while _crumbs.size() > 1 and _crumbs[0].distance_to(global_position) < 0.5:
		_crumbs.remove_at(0)
	if not _crumbs.is_empty() and _nav_t <= 0.0:
		var n := _crumbs.size()
		var checks := 0
		var i := n - 1
		while i >= 0 and checks < 16:
			if _clear(global_position, _crumbs[i]):
				if i > 0:
					_crumbs = _crumbs.slice(i)
				return _crumbs[0]
			checks += 1
			i -= maxi(1, int(n / 24.0))
		return _crumbs[0]
	agent.target_position = p
	var next := agent.get_next_path_position()
	if next.distance_to(global_position) < 0.2:
		return p
	return next


func _clear(a: Vector3, b: Vector3) -> bool:
	var from := a + Vector3.UP * 0.4
	var to := b + Vector3.UP * 0.4
	if absf(a.y - b.y) > 0.6:
		return false
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Far behind and making no progress for a while: come round a corner out of sight.
func _catch_up(dp: float, delta: float) -> void:
	if dp < 30.0:
		_far_t = 0.0
		return
	_far_t += delta
	if _far_t < 6.0:
		return
	_far_t = 0.0
	for i in range(_crumbs.size() - 1, -1, -1):
		var c := _crumbs[i]
		var dc := c.distance_to(player.global_position)
		if dc > 5.0 and dc < 12.0 and not _in_view(c + Vector3.UP * 0.4):
			global_position = c + Vector3.UP * 0.1
			velocity = Vector3.ZERO
			_crumbs = _crumbs.slice(i)
			return


func _unstick(want: Vector3, delta: float) -> void:
	var moving := Vector2(velocity.x, velocity.z).length() > 0.3
	if want.length() < 0.5 or moving:
		_stuck_t = 0.0
		return
	_stuck_t += delta
	if _stuck_t < 0.3:
		return
	_stuck_t = 0.0
	var dir := want.normalized()
	var up := Vector3.UP * STEP_HEIGHT
	if not test_move(global_transform, up) and not test_move(global_transform.translated(up), dir * 0.3):
		global_position += up + dir * 0.3
		return
	var side := Vector3(-dir.z, 0.0, dir.x) * (1.0 if randf() < 0.5 else -1.0)
	_side = (side + dir * 0.3).normalized()
	_side_t = 0.5
	_nav_t = 2.0                 # the straight line is lying to us; use the nav mesh a bit
	_goal = Vector3.INF


# ------------------------------------------------------- senses and voice

func _process(delta: float) -> void:
	_time += delta
	_nav_t = maxf(0.0, _nav_t - delta)
	if player != null and not dead:
		var dp := global_position.distance_to(player.global_position)
		_label.modulate.a = clampf(1.0 - (dp - 3.0) / 3.0, 0.0, 0.7)
	if not dead:
		_zone_t -= delta
		if _zone_t <= 0.0:
			_zone_t = 0.25
			_in_zone = _inside_hide_zone()
		_update_growl(delta)
		_update_hush(delta)
	_animate(delta)


func _day_running() -> bool:
	if not active or player == null or player.dead or get_tree().paused:
		return false
	var day := get_tree().current_scene
	return not (day != null and day.get("day_over") == true)


func _update_growl(delta: float) -> void:
	_settle_t = maxf(0.0, _settle_t - delta)
	var running := _day_running()
	_sense_t -= delta
	if _sense_t <= 0.0:
		_sense_t = 0.25
		_threat = null
		if running and growl_enabled and mode != Mode.HIDING and _settle_t <= 0.0:
			_threat = _unseen_threat()
		if _threat != null and not growling:
			growling = true
			_growl_t = 0.0
			growl_started.emit()
		elif _threat == null and growling:
			_stop_growl()
	if not growling:
		return
	_growl_t -= delta
	if _growl_t <= 0.0:
		_growl_t = randf_range(1.6, 2.2)
		_voice.stream = Sfx.get_stream("dog_growl")
		_voice.pitch_scale = randf_range(0.9, 1.05)
		_voice.volume_db = -16.0 if hushed else 2.0
		_voice.play()
		if not hushed:
			growled.emit(global_position)
			get_tree().call_group("vampires", "hear_noise", global_position, growl_noise)
	if _cue:
		var dir_text := _direction_text(_threat)
		var pulse := 0.75 + 0.25 * sin(_time * 6.0)
		_cue.modulate = Color(1, 1, 1, pulse)
		if hushed:
			_cue.text = "%s is shaking under your hand  -  something close %s" % [dog_name, dir_text]
		else:
			var how := "  ·  hold E by her to hush her" if not player_near() else ""
			_cue.text = "%s GROWLS  -  something close you can't see, %s%s" % [dog_name.to_upper(), dir_text, how]


func _stop_growl() -> void:
	growling = false
	_threat = null
	if _cue:
		_cue.text = ""
	growl_stopped.emit()


## Nearest vampire within growl_range that the player can't see.
func _unseen_threat() -> Node3D:
	var best: Node3D = null
	var best_d := growl_range
	for v in get_tree().get_nodes_in_group("vampires"):
		var n := v as Node3D
		if n == null or not n.is_inside_tree() or not n.visible:
			continue
		var d := global_position.distance_to(n.global_position)
		if d > best_d:
			continue
		if _player_sees(n):
			continue
		best_d = d
		best = n
	return best


func _player_sees(n: Node3D) -> bool:
	var aim := n.global_position + Vector3.UP * 1.3
	if not _in_view(aim):
		return false
	var eye := player.eye_position()
	if eye.distance_to(aim) > SEE_RANGE:
		return false
	var q := PhysicsRayQueryParameters3D.create(eye, aim, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _in_view(p: Vector3) -> bool:
	if player.camera == null:
		return false
	var eye := player.eye_position()
	var fwd := -player.camera.global_transform.basis.z
	var to := p - eye
	if to.length() < 0.01:
		return true
	return fwd.angle_to(to.normalized()) <= deg_to_rad(SEE_HALF_ANGLE)


func _direction_text(n: Node3D) -> String:
	if n == null or not is_instance_valid(n) or player.camera == null:
		return "nearby"
	var fwd := -player.camera.global_transform.basis.z
	fwd.y = 0.0
	var to := n.global_position - player.global_position
	to.y = 0.0
	if fwd.length() < 0.01 or to.length() < 0.01:
		return "nearby"
	var a := rad_to_deg(fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP))
	if absf(a) < 45.0:
		return "ahead"
	if absf(a) > 135.0:
		return "behind you"
	return "to your left" if a > 0.0 else "to your right"


func _update_hush(delta: float) -> void:
	var was := hushed
	var near := growling and _day_running() and player_near() and not _other_prompt()
	_prompt_on = near
	hushed = near and Input.is_action_pressed("interact")
	if near:
		var prog := _hush_t / hush_settle if hushed else -1.0
		get_tree().call_group("hud", "set_prompt", "E (hold)  -  hush %s" % dog_name, prog)
	if hushed:
		_hush_t += delta
		if _hush_t >= hush_settle:
			_hush_t = 0.0
			_settle_t = settle_cooldown
			hushed = false
			_stop_growl()
			get_tree().call_group("hud", "show_hint", "%s presses her muzzle into your glove and goes still." % dog_name, 3.0)
			settled.emit()
	else:
		_hush_t = maxf(0.0, _hush_t - delta * 0.5)
	if was and not hushed and _voice.playing and _voice.stream == Sfx.get_stream("dog_growl"):
		_voice.volume_db = 2.0


## Another E prompt (an Interactable the player is standing in) wins over hushing.
func _other_prompt() -> bool:
	for it in get_tree().get_nodes_in_group("interactables"):
		var i := it as Interactable
		if i != null and i.player_inside and i.enabled:
			return true
	return false


func _inside_hide_zone() -> bool:
	var p := global_position + Vector3.UP * 0.3
	for z in get_tree().get_nodes_in_group("hide_zones"):
		var area := z as Area3D
		if area == null:
			continue
		for c in area.get_children():
			var cs := c as CollisionShape3D
			if cs == null or not (cs.shape is BoxShape3D):
				continue
			var local := cs.global_transform.affine_inverse() * p
			var half := (cs.shape as BoxShape3D).size / 2.0
			if absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z:
				return true
	return false


# ------------------------------------------------------------------- rig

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
	mi.visibility_range_end = 55.0
	parent.add_child(mi)
	return mi


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = maxf(h, r * 2.0)
	m.radial_segments = 12
	m.rings = 4
	return m


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 14
	m.rings = 7
	return m


func _cone(r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = 0.0
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 4
	m.rings = 1
	return m


func _boxm(s: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = s
	return m


## A dark husky-type sled dog facing -Z: charcoal back, pale mask, chest and legs,
## tail curled over the back, a frayed red harness still on.
func _build_rig() -> void:
	var dark := Mats.flat(Color(0.075, 0.07, 0.068), 0.95)
	var mid := Mats.flat(Color(0.2, 0.19, 0.18), 0.95)
	var pale := Mats.flat(Color(0.56, 0.54, 0.5), 0.95)
	var black := Mats.flat(Color(0.01, 0.01, 0.01), 0.35)
	var mouth := Mats.flat(Color(0.25, 0.05, 0.06), 0.5)
	var tooth := Mats.flat(Color(0.85, 0.82, 0.74), 0.3)
	var harness := Mats.flat(Color(0.42, 0.07, 0.05), 0.85)
	var eye := Mats.glow(Color(0.55, 0.75, 0.45), 0.5)     # torchlight eyeshine

	_model = _joint(self, Vector3.ZERO)
	# Torso pivots at the hips, so sitting tips the front up.
	_torso = _joint(_model, Vector3(0, 0.47, 0.27))
	_part(_torso, _capsule(0.165, 0.78), dark, Vector3(0, 0.05, -0.27), Vector3(90, 0, 0), Vector3(0.95, 1.0, 1.0))
	_part(_torso, _capsule(0.12, 0.5), pale, Vector3(0, -0.045, -0.3), Vector3(90, 0, 0), Vector3(0.9, 1.0, 0.8))
	_part(_torso, _sphere(0.18), dark, Vector3(0, 0.05, -0.52), Vector3.ZERO, Vector3(0.95, 1.08, 1.0))
	_part(_torso, _sphere(0.13), pale, Vector3(0, -0.02, -0.63), Vector3.ZERO, Vector3(0.95, 1.1, 0.8))
	_part(_torso, _sphere(0.155), dark, Vector3(0, 0.06, -0.02), Vector3.ZERO, Vector3(1.0, 0.95, 1.1))
	# Hackles: a darker ridge of fur along the spine.
	for i in 5:
		_part(_torso, _boxm(Vector3(0.06, 0.05, 0.12)), black, Vector3(0, 0.215 - absf(i - 2) * 0.006, -0.12 - i * 0.1), Vector3(-8, 0, 0))
	# The harness: a band round the chest, a strap along the back, a torn trace.
	var band := TorusMesh.new()
	band.inner_radius = 0.165
	band.outer_radius = 0.2
	band.rings = 16
	band.ring_segments = 6
	_part(_torso, band, harness, Vector3(0, 0.04, -0.44), Vector3(90, 0, 0), Vector3(1.0, 1.0, 1.12))
	_part(_torso, _boxm(Vector3(0.05, 0.02, 0.42)), harness, Vector3(0, 0.215, -0.22))
	_part(_torso, _boxm(Vector3(0.035, 0.015, 0.26)), harness, Vector3(0.04, 0.13, 0.2), Vector3(-50, 10, 0))

	# Neck and head.
	_neck = _joint(_torso, Vector3(0, 0.12, -0.6))
	_part(_neck, _capsule(0.095, 0.3), dark, Vector3(0, 0.08, -0.05), Vector3(-35, 0, 0))
	_part(_neck, _sphere(0.1), pale, Vector3(0, 0.0, -0.1), Vector3.ZERO, Vector3(0.9, 1.1, 0.8))
	_head = _joint(_neck, Vector3(0, 0.21, -0.12))
	_part(_head, _sphere(0.105), dark, Vector3.ZERO, Vector3.ZERO, Vector3(0.96, 0.88, 1.08))
	_part(_head, _sphere(0.08), pale, Vector3(0, -0.035, -0.06), Vector3.ZERO, Vector3(1.15, 0.8, 1.0))
	_part(_head, _capsule(0.047, 0.17), mid, Vector3(0, -0.035, -0.15), Vector3(90, 0, 0))
	_part(_head, _capsule(0.04, 0.14), pale, Vector3(0, -0.05, -0.155), Vector3(90, 0, 0))
	_part(_head, _sphere(0.023), black, Vector3(0, -0.015, -0.238))
	for side in [-1.0, 1.0]:
		_part(_head, _sphere(0.017), eye, Vector3(0.045 * side, 0.025, -0.088))
		_part(_head, _sphere(0.014), pale, Vector3(0.04 * side, 0.058, -0.08))     # brow spot
		var ear := _joint(_head, Vector3(0.055 * side, 0.075, 0.01))
		_part(ear, _cone(0.038, 0.1), dark, Vector3(0, 0.045, 0), Vector3(0, 45, 10.0 * side))
		_part(ear, _cone(0.022, 0.07), mid, Vector3(0, 0.035, -0.012), Vector3(0, 45, 10.0 * side))
		_ears.append(ear)
	_jaw = _joint(_head, Vector3(0, -0.07, -0.08))
	_part(_jaw, _boxm(Vector3(0.055, 0.022, 0.13)), pale, Vector3(0, -0.005, -0.07))
	_part(_jaw, _boxm(Vector3(0.045, 0.006, 0.11)), mouth, Vector3(0, 0.008, -0.07))
	for side in [-1.0, 1.0]:
		_part(_jaw, _cone(0.006, 0.025), tooth, Vector3(0.018 * side, 0.02, -0.125))
		_part(_head, _cone(0.006, 0.025), tooth, Vector3(0.019 * side, -0.075, -0.2), Vector3(180, 0, 0))

	# Tail, curled up over the back.
	_tail = _joint(_torso, Vector3(0, 0.12, 0.07))
	var seg := _tail
	for i in 4:
		var j := _joint(seg, Vector3(0, 0.09 if i > 0 else 0.0, 0))
		j.rotation.x = deg_to_rad(40.0 if i == 0 else -45.0)
		_part(j, _capsule(0.05 - i * 0.006, 0.14), dark if i < 3 else pale, Vector3(0, 0.05, 0))
		seg = j
		if i > 0:
			_tail_segs.append(j)

	# Legs: FL, FR on the torso; BL, BR on the model at the hips.
	for i in 4:
		var front := i < 2
		var side := -1.0 if i % 2 == 0 else 1.0
		var parent: Node3D = _torso if front else _model
		var pos := Vector3(0.095 * side, 0.0, -0.53) if front else Vector3(0.095 * side, 0.47, 0.27)
		var hip := _joint(parent, pos)
		_part(hip, _capsule(0.055 if front else 0.068, 0.28), dark if not front else mid, Vector3(0, -0.11, 0))
		var knee := _joint(hip, Vector3(0, -0.23, 0))
		_part(knee, _capsule(0.034, 0.25), pale, Vector3(0, -0.11, 0))
		_part(knee, _boxm(Vector3(0.07, 0.035, 0.09)), pale, Vector3(0, -0.225, -0.02))
		_hips.append(hip)
		_knees.append(knee)


func _animate(delta: float) -> void:
	if dead:
		return
	var hs := Vector2(velocity.x, velocity.z).length()
	var k := clampf(hs / 3.0, 0.0, 1.6)
	_gait += delta * (2.5 + hs * 3.4)
	if hs < 0.2:
		_idle_t += delta
	else:
		_idle_t = 0.0

	var sit_target := 0.0
	var lie_target := 0.0
	if lying or mode == Mode.HIDING or (mode == Mode.HOLD and hs < 0.2):
		lie_target = 1.0
	elif mode == Mode.STAY or (hs < 0.2 and _idle_t > 1.5) or hushed:
		sit_target = 1.0
	_sit = lerpf(_sit, sit_target, clampf(delta * 5.0, 0.0, 1.0))
	_lie = lerpf(_lie, lie_target, clampf(delta * 4.0, 0.0, 1.0))

	_model.position.y = -0.24 * _sit * (1.0 - _lie) - 0.3 * _lie + absf(sin(_gait)) * 0.025 * k
	_torso.rotation.x = 0.52 * _sit * (1.0 - _lie)
	_torso.scale = Vector3.ONE * (1.0 + sin(_time * (5.0 if growling else 2.2)) * 0.012)

	for i in 4:
		var front := i < 2
		var s := sin(_gait + LEG_PHASE[i])
		var lift := maxf(0.0, -cos(_gait + LEG_PHASE[i])) * k
		var hip := s * 0.55 * k
		var knee := -lift * 0.75 if front else lift * 0.6 - 0.15
		if front:
			hip += -0.52 * _sit * (1.0 - _lie)
			hip = lerpf(hip, 1.45, _lie)
			knee = lerpf(knee, -0.25, _lie)
		else:
			hip += 0.12
			hip = lerpf(hip, 1.3, maxf(_sit, _lie))
			knee = lerpf(knee, -2.35, maxf(_sit, _lie))
		_hips[i].rotation.x = hip
		_knees[i].rotation.x = knee

	# Head: looks about, low when growling, flat on the paws when hiding.
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = randf_range(1.0, 3.0)
		_look = randf_range(-0.5, 0.5)
	var neck_x := 0.0
	var head_y := _look * (1.0 - k * 0.5)
	var jaw := 0.04 + (0.06 * absf(sin(_time * 9.0)) if hs > 3.0 else 0.0)     # panting when running
	var ears := 0.0
	var tail_x := 0.0
	var tail_wag := sin(_time * 11.0) * 0.35 if (mode == Mode.FOLLOW and hs < 1.0 and player_near(4.0)) else sin(_time * 2.0) * 0.08
	if growling:
		neck_x = -0.3
		head_y = 0.0
		jaw = 0.07 + (0.0 if hushed else 0.12 + sin(_time * 40.0) * 0.03)
		ears = 0.55
		tail_wag = 0.0
	if _lie > 0.5:
		neck_x = lerpf(neck_x, -0.55, _lie)
	if mode == Mode.HIDING:
		neck_x = -0.75
		head_y = sin(_time * 0.7) * 0.15
		ears = 0.9
		tail_x = 1.5
		tail_wag = 0.0
		# Shaking, and lips back if you get close.
		_model.position.x = sin(_time * 47.0) * 0.004
		if player and global_position.distance_to(player.global_position) < 2.6:
			jaw = 0.14 + sin(_time * 30.0) * 0.02
			neck_x = -0.45
			head_y = 0.0
	else:
		_model.position.x = 0.0
	_neck.rotation.x = lerpf(_neck.rotation.x, neck_x, clampf(delta * 6.0, 0.0, 1.0))
	_head.rotation.y = lerpf(_head.rotation.y, head_y, clampf(delta * 4.0, 0.0, 1.0))
	_jaw.rotation.x = lerpf(_jaw.rotation.x, -jaw, clampf(delta * 12.0, 0.0, 1.0))
	for e in _ears:
		e.rotation.x = lerpf(e.rotation.x, ears, clampf(delta * 8.0, 0.0, 1.0))
	_tail.rotation.x = lerpf(_tail.rotation.x, tail_x, clampf(delta * 5.0, 0.0, 1.0))
	_tail.rotation.z = tail_wag
	var droop := 1.0 if mode == Mode.HIDING else (0.5 if _lie > 0.5 else 0.0)
	for sj in _tail_segs:
		sj.rotation.x = lerpf(sj.rotation.x, lerpf(deg_to_rad(-45.0), 0.12, droop), clampf(delta * 4.0, 0.0, 1.0))
