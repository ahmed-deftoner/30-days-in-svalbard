extends Survivor
class_name Child
## A small, slow survivor who is terrified of light (Day 13 onward).
##
## Moods:
##   HIDING   tucked away where the day put them: crouched, hidden, sobbing now
##            and then. Doesn't move.
##   HELD     holding the player's hand: walks close beside them (hand_side -1 =
##            on the left, 1 = on the right), crouches when they crouch, and
##            crawls into cover with them. The day keeps the torch off meanwhile.
##   WAITING  let go: crouches where it stands, or crawls under the nearest house
##            or truck if one is within WAIT_HIDE_RANGE.
##
## The torch: a LightShy child node watches the player's beam. When it lands on
## the child, the child screams (a scream_radius noise that brings the pack) and
## `screamed` fires with `last_scream` = "light". Panic from a vampire nearby
## also ends in a scream ("panic"); holding their hand calms them.
##
## API: take_hand(side), let_go(), scream(why), is_held(), mood.
## Signals (plus Survivor's died_signal / screamed): hand_taken, hand_lost
## (dragged too far; the hand slipped).
## Order is always HOLD, so the Q group command leaves children alone.

signal hand_taken(child: Child)
signal hand_lost(child: Child)

enum Mood { HIDING, HELD, WAITING }

const KID_SCALE := 0.64
const KID_WALK := 2.8
const KID_RUN := 4.2
const KID_CROUCH := 1.5
const HAND_SLIP := 6.0            # held child further than this lets go
const WAIT_HIDE_RANGE := 7.0      # on let-go, crawl into cover this close

var mood: Mood = Mood.HIDING
var hand_side := -1.0
var hat_color := Color(0.75, 0.15, 0.25)
var scream_radius := 28.0
var scream_sounds: Array = ["day13_scream_1", "day13_scream_2"]
var sob_sound := "day13_sob"
## Sob now and then while hiding (how the player finds them in the dark).
var sobbing := true
var last_scream := ""
var shy: LightShy

var _kzone: Node3D = null
var _kscream_cd := 0.0
var _ksob_t := 3.0
var _kface_yaw := 0.0
var _kslip := 0.0


func _ready() -> void:
	super._ready()
	order = Order.HOLD
	health = 40.0
	panic_rate = 0.3
	for c in get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is CapsuleShape3D:
			var cap := (c as CollisionShape3D).shape as CapsuleShape3D
			cap.radius = 0.22
			cap.height = 1.05
			(c as CollisionShape3D).position.y = 0.525
			break
	agent.height = 1.1
	agent.radius = 0.3
	_voice.unit_size = 9.0
	_voice.max_distance = 80.0
	_kface_yaw = rotation.y
	shy = LightShy.new()
	shy.points = [Vector3(0, 0.45, 0), Vector3(0, 0.9, 0)]
	shy.cooldown = 3.5
	add_child(shy)
	shy.lit_up.connect(_on_lit)
	if mood == Mood.HIDING:
		crouching = true
		_hidden = true


func _build_body() -> void:
	super._build_body()
	_body.scale = Vector3.ONE * KID_SCALE
	_label.position.y = 1.45
	# A bright knitted hat with a bobble, so you can tell them apart in the dark.
	var hat := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.125
	hm.height = 0.16
	hm.is_hemisphere = true
	hat.mesh = hm
	hat.material_override = Mats.flat(hat_color, 0.95)
	hat.position = Vector3(0, 1.93, 0.01)
	_body.add_child(hat)
	var bob := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.05
	bm.height = 0.1
	bob.mesh = bm
	bob.material_override = Mats.flat(hat_color.lightened(0.5), 1.0)
	bob.position = Vector3(0, 2.1, 0.01)
	_body.add_child(bob)


# ------------------------------------------------------------------ API

func is_held() -> bool:
	return mood == Mood.HELD and not dead


func take_hand(side := -1.0) -> void:
	if dead:
		return
	mood = Mood.HELD
	hand_side = side
	_hidden = false
	_kzone = null
	sobbing = false
	calm(0.4)
	hand_taken.emit(self)


func let_go() -> void:
	if dead:
		return
	mood = Mood.WAITING
	crouching = true
	_kzone = _nearest_zone(WAIT_HIDE_RANGE)


func scream(why := "panic") -> void:
	if dead or _kscream_cd > 0.0:
		return
	_kscream_cd = 2.5
	last_scream = why
	panic = 0.45
	_voice.stream = Sfx.pick(scream_sounds)
	_voice.pitch_scale = randf_range(0.95, 1.1)
	_voice.volume_db = 4.0
	_voice.play()
	get_tree().call_group("vampires", "hear_noise", global_position, scream_radius)
	screamed.emit(self)


func _on_lit() -> void:
	if dead or is_held():
		return
	scream("light")


# ------------------------------------------------------------------ prey

func get_visibility() -> float:
	if _hidden:
		return 0.0
	return 0.08 if crouching else 0.22


func eye_position() -> Vector3:
	return global_position + Vector3.UP * (0.55 if crouching else 1.0)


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
	_kscream_cd = maxf(0.0, _kscream_cd - delta)
	_update_panic(delta)

	var dp := global_position.distance_to(player.global_position)
	_label.modulate.a = clampf(1.0 - (dp - 2.5) / 2.5, 0.0, 0.8) if mood != Mood.HIDING else 0.0
	_label.outline_modulate.a = _label.modulate.a
	_label.visible = _label.modulate.a > 0.01

	var target := global_position
	var speed := 0.0
	var stop := 0.4
	match mood:
		Mood.HIDING:
			crouching = true
			_hidden = true
			_sob(delta)
		Mood.HELD:
			_kslip = _kslip + delta if dp > HAND_SLIP else 0.0
			if _kslip > 1.0:
				_kslip = 0.0
				let_go()
				hand_lost.emit(self)
			else:
				var right := player.global_transform.basis.x
				var back := player.global_transform.basis.z
				# At your side when close; otherwise straight after you, so the
				# path goes through the same doorways you did.
				target = player.global_position
				if dp < 1.8:
					target += right * hand_side * 0.75 + back * 0.35
				target.y = global_position.y
				crouching = player.crouching
				if player.is_hidden() and dp < 6.0:
					crouching = true
					_hidden = dp < 2.6
				else:
					_hidden = false
				var dt := global_position.distance_to(target)
				speed = KID_RUN if dt > 2.5 else KID_WALK
				if crouching and dt < 2.5:
					speed = KID_CROUCH
				_kface_yaw = player.rotation.y
		Mood.WAITING:
			crouching = true
			if _kzone != null and is_instance_valid(_kzone):
				if _in_zone(_kzone):
					_hidden = true
				else:
					_hidden = false
					target = Vector3(_kzone.global_position.x, global_position.y, _kzone.global_position.z)
					speed = KID_CROUCH + 0.6
					stop = 0.2
			else:
				_hidden = false
			if panic > 0.5:
				_sob(delta)

	var horiz := _kid_steer(target, speed, stop, delta)
	if horiz.length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-horiz.x, -horiz.z), clampf(delta * 8.0, 0.0, 1.0))
	elif mood == Mood.HELD:
		rotation.y = lerp_angle(rotation.y, _kface_yaw, clampf(delta * 4.0, 0.0, 1.0))
	if _unstick_side_t > 0.0:
		_unstick_side_t -= delta
		horiz = _unstick_side * KID_WALK
	velocity.x = move_toward(velocity.x, horiz.x, 20.0 * delta)
	velocity.z = move_toward(velocity.z, horiz.z, 20.0 * delta)
	move_and_slide()
	_unstick(horiz, delta)

	# Light footsteps.
	var hs := Vector2(velocity.x, velocity.z).length()
	if hs > 0.5:
		_noise_timer -= delta
		if _noise_timer <= 0.0:
			_noise_timer = 0.5
			get_tree().call_group("vampires", "hear_noise", global_position, 1.0 if crouching else 3.5)


## Navmesh first; where the navmesh ends (under a house, under a truck) walk
## straight for the last few metres. Children fit where adults don't.
func _kid_steer(target: Vector3, speed: float, stop: float, delta: float) -> Vector3:
	var to := target - global_position
	to.y = 0.0
	if speed <= 0.0 or to.length() <= stop:
		return Vector3.ZERO
	_repath -= delta
	if _repath <= 0.0:
		_repath = 0.3
		agent.target_position = target
	var dir := Vector3.ZERO
	if not agent.is_navigation_finished():
		dir = agent.get_next_path_position() - global_position
	elif to.length() < 5.0 and _clear_line(target):
		dir = to
	dir.y = 0.0
	if dir.length() < 0.05:
		return Vector3.ZERO
	return dir.normalized() * speed


func _sob(delta: float) -> void:
	if not sobbing:
		return
	_ksob_t -= delta
	if _ksob_t > 0.0:
		return
	_ksob_t = randf_range(5.5, 10.0)
	if _voice.playing:
		return
	_voice.stream = Sfx.get_stream(sob_sound)
	_voice.pitch_scale = randf_range(1.0, 1.15)
	_voice.volume_db = -6.0
	_voice.play()


func _nearest_zone(max_d: float) -> Node3D:
	var best: Node3D = null
	var best_d := max_d
	for z in get_tree().get_nodes_in_group("hide_zones"):
		var zn := z as Node3D
		var p := zn.global_position
		var d := Vector2(p.x - global_position.x, p.z - global_position.z).length()
		if d < best_d:
			best_d = d
			best = zn
	return best


func _in_zone(zone: Node3D) -> bool:
	var local := zone.global_transform.affine_inverse() * global_position
	for c in zone.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			var half := ((c as CollisionShape3D).shape as BoxShape3D).size * 0.5 - Vector3(0.15, 0, 0.15)
			var lp := local - (c as CollisionShape3D).position
			return absf(lp.x) < half.x and absf(lp.z) < half.z
	return Vector2(local.x, local.z).length() < 1.0


## Children panic faster, and calm down while someone holds their hand.
func _update_panic(delta: float) -> void:
	var threat := false
	for v in get_tree().get_nodes_in_group("vampires"):
		var vv := v as Vampire
		if vv == null:
			continue
		var d := global_position.distance_to(vv.global_position)
		if d < 7.0 or (vv.state == Vampire.State.HUNT and d < 14.0):
			threat = true
			break
	var rate := panic_rate
	if is_held():
		rate *= 0.3
	if _hidden:
		rate *= 0.32
	if threat:
		panic += delta * rate
	else:
		panic = maxf(0.0, panic - delta * (0.25 if is_held() else 0.08))
	if panic >= 1.0:
		scream("panic")


func _process(delta: float) -> void:
	if dead:
		return
	var hs := Vector2(velocity.x, velocity.z).length()
	_gait += delta * hs * 2.8
	var k := clampf(hs / 2.6, 0.0, 1.5)
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		_hips[i].rotation.x = sin(_gait) * sgn * 0.5 * k + (1.0 if crouching else 0.0)
		_knees[i].rotation.x = -(0.05 + 0.7 * k * maxf(0.0, cos(_gait) * sgn)) - (1.4 if crouching else 0.0)
		_shoulders[i].rotation.x = -sin(_gait) * sgn * 0.35 * k
		_shoulders[i].rotation.z = 0.0
	# The hand toward the player reaches up for theirs.
	if mood == Mood.HELD:
		var arm := 1 if hand_side < 0.0 else 0
		_shoulders[arm].rotation.x = -0.55
		_shoulders[arm].rotation.z = 0.35 if arm == 1 else -0.35
	elif mood == Mood.HIDING or (mood == Mood.WAITING and _hidden):
		# Hugging their knees.
		_shoulders[0].rotation.x = -0.75
		_shoulders[0].rotation.z = 0.55
		_shoulders[1].rotation.x = -0.75
		_shoulders[1].rotation.z = -0.55
	_body.position.y = -0.45 * KID_SCALE if crouching else 0.0


## Nothing solid between us and `target` at knee height (pilings don't count
## as a wall: a child ducks between them).
func _clear_line(target: Vector3) -> bool:
	var from := global_position + Vector3.UP * 0.5
	var to := Vector3(target.x, from.y, target.z)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()
