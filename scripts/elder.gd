extends Vampire
class_name Elder
## The Elder: the pack leader, a boss stalker (Day 15 first sighting; Days 29-30).
## Extends Vampire only so it sits in the "vampires" group with the fields the
## shared code reads (awareness, state, hear_noise, spray_hit, pack_alert).
## It has its own body, voice, senses and movement, and doesn't use the pack AI.
##
## How it hunts:
##   - Faster than you in a straight line (top_speed > the 5.8 m/s sprint), but it
##     builds speed slowly, turns slowly at speed and overshoots corners.
##   - Too big for crawlspaces. If you're under a house (inside a HideZone) it
##     can't touch you: it circles the house, stops to peer under, and waits.
##     Slip out the far side while it can't see you, quietly, and it loses you.
##   - Caught in the open = dead (one grab).
##   - Bear spray only makes it flinch (spray_flinch seconds, then immune for
##     spray_immune_time). Set spray_flinch = 0 for "no effect at all".
##   - relentless: when it has lost you for scent_interval seconds it picks up
##     your scent again (roughly where you are) and comes looking.
##
## Scripting API:
##   hold()                         stand still (scripted moments)
##   stare_at(node_or_point)        turn head (and slowly body) toward it; null clears
##   walk_to(pos, speed)            scripted walk; emits `arrived`
##   roar()                         rear up and roar (pitched-down shriek)
##   hunt(prey, with_roar := true)  start the chase
##   catch_scent(pos)               go and search around pos
##   release(home)                  stop hunting, roam around home
##   is_chasing(), mode
## Signals: chase_started, caught(prey), lost_track, sprayed, arrived, circling(zone)

signal chase_started
signal caught(prey: Node3D)
signal lost_track
signal sprayed
signal arrived
signal circling(zone: Area3D)

enum Mode { IDLE, WALK, CHASE, CIRCLE, SEARCH, ROAM, FEED }

# --- Tuning (all public so later days can change them) ------------------------
var top_speed := 6.7          # straight-line chase speed (player sprint is 5.8)
var lunge_bonus := 0.9        # extra speed in the last few metres
var lunge_range := 4.0
var pace_range := 12.0        # inside this it paces the prey instead of sprinting
var close_pace := 1.0         # ...this much faster than the prey is moving
var accel := 2.6              # m/s^2 to build speed: about 2.5 s to full
var brake := 4.5              # m/s^2 shed while turning hard
var turn_slow := 4.5          # rad/s turning when nearly stopped
var turn_fast := 1.45         # rad/s turning at top speed (overshoots corners)
var prowl_speed := 2.3        # circling a house
var search_speed := 3.2
var roam_speed := 1.8
var kill_range := 1.9
var smell_range := 5.0        # knows where you are this close, if not under a house
var sight_base := 8.0         # sight range = sight_base + sight_light * visibility
var sight_light := 30.0
var spray_flinch := 0.7       # 0 = bear spray does nothing at all
var spray_immune_time := 8.0
var relentless := true
var scent_interval := 18.0
var roam_center := Vector3.INF

var mode: Mode = Mode.IDLE

# --- Internals (names kept clear of Vampire's members) ------------------------
var _yaw := 0.0
var _speed := 0.0
var _mode_t := 0.0
var _windup := 0.0
var _lost := 0.0
var _blocked := 0.0
var _walk_target := Vector3.ZERO
var _walk_speed := 2.0
var _look_node: Node3D
var _look_point := Vector3.INF
var _zone: Area3D
var _orbit: Array[Vector3] = []
var _orbit_i := 0
var _orbit_dir := 1
var _orbit_reach := 6.0
var _orbit_t := 0.0
var _gone_t := 0.0
var _peer_t := 0.0
var _next_peer := 8.0
var _reach := 0.0
var _search_left := 0.0
var _scent_t := 0.0
var _spray_immune := 0.0
var _flinch := 0.0
var _roar_t := 0.0
var _kill_cd := 0.0
var _step_acc := 0.0
var _breath_t := 3.0
var _know_t := 0.0

# Rig parts that Vampire doesn't have.
var _model: Node3D
var _ankles: Array[Node3D] = []
var _wrists: Array[Node3D] = []
var _fingers: Array[Node3D] = []
var _steps_sfx: AudioStreamPlayer3D
var _breath_sfx: AudioStreamPlayer3D
var _glow: OmniLight3D


func _ready() -> void:
	add_to_group("vampires")
	add_to_group("elder")
	collision_layer = 4
	collision_mask = 1
	_rng.randomize()
	_yaw = rotation.y
	if home == Vector3.ZERO:
		home = global_position

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 2.7
	col.shape = cap
	col.position.y = 1.35
	add_child(col)

	_build_rig()

	_voice = AudioStreamPlayer3D.new()
	_voice.unit_size = 9.0
	_voice.max_distance = 90.0
	_voice.max_db = 8.0
	_voice.position.y = 2.6
	add_child(_voice)
	_steps_sfx = AudioStreamPlayer3D.new()
	_steps_sfx.unit_size = 7.0
	_steps_sfx.max_distance = 50.0
	add_child(_steps_sfx)
	_breath_sfx = AudioStreamPlayer3D.new()
	_breath_sfx.unit_size = 5.0
	_breath_sfx.max_distance = 30.0
	_breath_sfx.position.y = 2.4
	add_child(_breath_sfx)

	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 1.2
	agent.target_desired_distance = 1.0
	agent.path_height_offset = 0.5
	agent.radius = 0.5
	agent.height = 2.0
	add_child(agent)

	player = get_tree().get_first_node_in_group("player") as Player
	state = State.PATROL


# ===================================================================== API

func hold() -> void:
	_set_mode(Mode.IDLE)


func stare_at(what: Variant) -> void:
	_look_node = null
	_look_point = Vector3.INF
	if what is Node3D:
		_look_node = what
	elif what is Vector3:
		_look_point = what


func walk_to(pos: Vector3, speed := 2.0) -> void:
	_walk_target = _nav_point(pos)
	_walk_speed = speed
	agent.target_position = _walk_target
	_set_mode(Mode.WALK)


func roar() -> void:
	_roar_t = 1.8
	_say_low(["shriek_1", "shriek_2", "shriek_3", "shriek_4"], 10.0, 0.5, 0.58)
	_voice_timer = 3.0


func hunt(prey: Node3D, with_roar := true) -> void:
	target = prey
	if prey:
		last_known = prey.global_position
	_begin_chase(with_roar)
	_know_t = 5.0


func catch_scent(pos: Vector3) -> void:
	if mode == Mode.FEED:
		return
	_to_search(pos)
	_say_low(["growl_1", "growl_3", "snarl_2"], 6.0, 0.45, 0.52)


func release(new_home := Vector3.INF) -> void:
	if new_home != Vector3.INF:
		roam_center = new_home
	relentless = false
	_to_roam(roam_center if roam_center != Vector3.INF else global_position)


func is_chasing() -> bool:
	return mode == Mode.CHASE


# Shared-code hooks --------------------------------------------------------

## Footsteps, sprays, screams. It hears like the pack, but only when it isn't
## already on you.
func hear_noise(pos: Vector3, radius: float) -> void:
	if mode == Mode.IDLE or mode == Mode.WALK or mode == Mode.FEED:
		return
	var dist := global_position.distance_to(pos)
	if dist > radius:
		return
	if mode == Mode.CHASE:
		if _lost > 0.0:
			last_known = pos
		return
	if mode == Mode.CIRCLE and _valid_target() and _zone and _in_zone(_zone, target.global_position):
		return
	last_known = pos
	var nearest := _prey_near(pos, 5.0)
	if nearest != null and (dist <= radius * 0.65 or radius >= 12.0):
		target = nearest
		_begin_chase(false)
	else:
		_to_search(pos)


## The pack's calls don't move it.
func pack_alert(_from: Vector3, _target_pos: Vector3, _caller: Node, _prey: Node3D = null) -> void:
	pass


func spray_hit(_t: float) -> void:
	if spray_flinch <= 0.0 or _spray_immune > 0.0:
		sprayed.emit()
		return
	_spray_immune = spray_immune_time
	_flinch = spray_flinch
	_stun = maxf(_stun, spray_flinch)
	_speed = 0.0
	_say_low(["snarl", "snarl_2"], 8.0, 0.55, 0.62)
	_voice_timer = 2.0
	sprayed.emit()


func stun(t: float) -> void:
	_stun = maxf(_stun, t)


## The crawlspace / truck hide zone whose box contains `pos`, or null.
func shelter_at(pos: Vector3) -> Area3D:
	for z in get_tree().get_nodes_in_group("hide_zones"):
		var a := z as Area3D
		if a != null and a.is_inside_tree() and _in_zone(a, pos):
			return a
	return null


# =================================================================== modes

func _set_mode(m: Mode) -> void:
	mode = m
	_mode_t = 0.0
	match m:
		Mode.IDLE, Mode.WALK:
			state = State.PATROL
			awareness = 0.0
		Mode.CHASE:
			state = State.HUNT
			awareness = 1.0
		Mode.CIRCLE:
			state = State.HUNT
			awareness = 0.85
		Mode.SEARCH:
			state = State.SEARCH
			awareness = 0.55
		Mode.ROAM:
			state = State.PATROL
			awareness = 0.0
		Mode.FEED:
			state = State.HUNT
			awareness = 0.0


func _begin_chase(with_roar: bool) -> void:
	var was := mode
	_know_t = 0.0
	_set_mode(Mode.CHASE)
	_lost = 0.0
	_repath_timer = 0.0
	if with_roar:
		roar()
		_windup = 1.4
	else:
		_windup = 0.25 if was != Mode.CIRCLE else 0.1
		_say_low(["snarl", "snarl_2", "growl_3"], 8.0, 0.5, 0.58)
		_voice_timer = 1.5
	if was != Mode.CHASE:
		started_hunt.emit()
		chase_started.emit()


func _to_search(pos: Vector3) -> void:
	var was := mode
	last_known = pos
	_set_mode(Mode.SEARCH)
	agent.target_position = _nav_point(pos)
	_search_left = 10.0
	_wander_timer = 0.0
	if was == Mode.CHASE or was == Mode.CIRCLE:
		lost_track.emit()


func _to_roam(center: Vector3) -> void:
	roam_center = center
	_set_mode(Mode.ROAM)
	_scent_t = 0.0
	_idle_timer = 0.0
	agent.target_position = _nav_point(center)


func _start_circle(zone: Area3D) -> void:
	_zone = zone
	_set_mode(Mode.CIRCLE)
	_gone_t = 0.0
	_peer_t = 0.0
	_next_peer = _rng.randf_range(5.0, 8.0)
	_orbit_t = 0.0
	_build_orbit(zone)
	# Start at the orbit point nearest to us, going the short way round.
	var best := 0
	var bd := INF
	for i in _orbit.size():
		var d := global_position.distance_to(_orbit[i])
		if d < bd:
			bd = d
			best = i
	_orbit_i = best
	_orbit_dir = 1 if _rng.randf() < 0.5 else -1
	_repath_timer = 0.0
	circling.emit(zone)


func _valid_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Player
	_mode_t += delta
	_kill_cd = maxf(0.0, _kill_cd - delta)
	_spray_immune = maxf(0.0, _spray_immune - delta)
	_flinch = maxf(0.0, _flinch - delta)
	_roar_t = maxf(0.0, _roar_t - delta)
	_reach = maxf(0.0, _reach - delta)
	if _stun > 0.0:
		_stun -= delta
		_speed = 0.0
		_drive(0.0, false, delta)
		return

	var want := 0.0
	match mode:
		Mode.IDLE:
			want = 0.0
		Mode.WALK:
			want = _walk_speed
			if global_position.distance_to(_walk_target) < 1.3 or (_mode_t > 1.0 and agent.is_navigation_finished()):
				_set_mode(Mode.IDLE)
				want = 0.0
				arrived.emit()
		Mode.CHASE:
			want = _do_chase(delta)
		Mode.CIRCLE:
			want = _do_circle(delta)
		Mode.SEARCH:
			want = _do_search(delta)
		Mode.ROAM:
			want = _do_roam(delta)
		Mode.FEED:
			want = 0.0
	_drive(want, want > 0.0, delta)


func _do_chase(delta: float) -> float:
	if not _valid_target():
		if target != null and is_instance_valid(target) and target.dead:
			_set_mode(Mode.FEED)
		else:
			_to_search(last_known)
		return 0.0
	var tp := target.global_position
	var dist := global_position.distance_to(tp)
	var shelter := shelter_at(tp)
	var sees := _sees(target)
	if sees or _mode_t < _know_t or (dist < smell_range and shelter == null):
		last_known = tp
		_lost = 0.0
	else:
		_lost += delta
	# Gone under a house: if it saw that (or is close), it knows where you are.
	if shelter != null and (_lost < 2.5 or dist < 10.0):
		_start_circle(shelter)
		return prowl_speed
	if shelter == null and dist < kill_range and _kill_cd <= 0.0 and _faces(tp, 80.0) and _clear_line(target):
		_kill(target)
		return 0.0
	_repath_timer -= delta
	if _repath_timer <= 0.0:
		_repath_timer = 0.2
		agent.target_position = tp if _lost < 0.6 else _nav_point(last_known)
	if _lost > 1.0 and global_position.distance_to(last_known) < 2.2:
		_to_search(last_known)
		return 0.0
	if _lost > 6.0:
		_to_search(last_known)
		return 0.0
	_voice_tick(delta, ["growl_1", "growl_3", "growl_4", "snarl", "snarl_2"], 7.0, 1.4, 2.6)
	if _mode_t < _windup:
		return 0.0
	if dist < lunge_range and _lost == 0.0:
		return top_speed + lunge_bonus
	# Close behind you it lopes just faster than you can go, savouring it;
	# further out it runs flat out to close the gap.
	if dist < pace_range and _lost == 0.0:
		return minf(top_speed, maxf(_prey_speed(target), 2.2) + close_pace)
	return top_speed


## How fast the prey is moving (or, for the player, could move right now).
func _prey_speed(p: Node3D) -> float:
	var v := Vector2.ZERO
	if p is CharacterBody3D:
		var cv := (p as CharacterBody3D).velocity
		v = Vector2(cv.x, cv.z)
	return v.length()


func _do_circle(delta: float) -> float:
	if _zone == null or not is_instance_valid(_zone):
		_to_search(last_known)
		return 0.0
	var inside := _valid_target() and _in_zone(_zone, target.global_position)
	if inside:
		last_known = target.global_position
		_gone_t = 0.0
	else:
		_gone_t += delta
		if _valid_target():
			if _sees(target):
				_begin_chase(false)
				return 0.0
			var d := global_position.distance_to(target.global_position)
			if d < smell_range * 0.7 and shelter_at(target.global_position) == null:
				_begin_chase(false)
				return 0.0
		if _gone_t > 7.0:
			_to_search(last_known)
			return 0.0
	_voice_tick(delta, ["clicks_1", "clicks_2", "growl_2", "growl_4"], 2.0, 2.5, 4.5)
	# Now and then it stops and peers under, reaching in if you're close.
	if _peer_t > 0.0:
		_peer_t -= delta
		if inside and _reach <= 0.0 and global_position.distance_to(target.global_position) < 3.2 and _rng.randf() < delta * 1.5:
			_reach = 1.1
			_say_low(["snarl", "snarl_2"], 7.0, 0.55, 0.6)
		return 0.0
	_next_peer -= delta
	if _next_peer <= 0.0 and inside:
		_next_peer = _rng.randf_range(9.0, 14.0)
		_peer_t = _rng.randf_range(3.0, 5.0)
		_breathe(true)
		return 0.0
	if _orbit.is_empty():
		return 0.0
	var p := _orbit[_orbit_i]
	_orbit_t += delta
	var reached := Vector2(p.x - global_position.x, p.z - global_position.z).length() < 1.5
	# Can't get there (blocked, or nowhere to stand): skip to the next point.
	if reached or _orbit_t > 5.0 or (_mode_t > 1.0 and _repath_timer < 0.3 and agent.is_navigation_finished()):
		_orbit_t = 0.0
		_orbit_i = posmod(_orbit_i + _orbit_dir, _orbit.size())
		p = _orbit[_orbit_i]
		_repath_timer = 0.0
	_repath_timer -= delta
	if _repath_timer <= 0.0:
		_repath_timer = 0.4
		agent.target_position = p
	# Still some way off: close in fast, then slow to a prowl.
	if global_position.distance_to(_zone.global_position) > _orbit_reach + 5.0:
		return top_speed * 0.75
	return prowl_speed


func _do_search(delta: float) -> float:
	if _valid_target():
		if _sees(target):
			_begin_chase(false)
			return 0.0
		var d := global_position.distance_to(target.global_position)
		var sh := shelter_at(target.global_position)
		if sh != null and d < 4.5:
			_start_circle(sh)     # it smells you under there
			return 0.0
		if sh == null and d < smell_range:
			_begin_chase(false)
			return 0.0
	_voice_tick(delta, ["clicks_1", "clicks_2", "growl_2"], 3.0, 2.5, 4.5)
	if agent.is_navigation_finished():
		_search_left -= delta
		_wander_timer -= delta
		if _wander_timer <= 0.0:
			_wander_timer = 2.5
			agent.target_position = _nav_near(last_known, 7.0)
		if _search_left <= 0.0:
			_to_roam(last_known)
		return 0.0
	return search_speed


func _do_roam(delta: float) -> float:
	if _valid_target():
		if _sees(target):
			_begin_chase(false)
			return 0.0
		if global_position.distance_to(target.global_position) < smell_range * 0.6 and shelter_at(target.global_position) == null:
			_begin_chase(false)
			return 0.0
		_scent_t += delta
		if relentless and _scent_t > scent_interval:
			_scent_t = 0.0
			var off := Vector3(_rng.randf_range(-9, 9), 0, _rng.randf_range(-9, 9))
			catch_scent(target.global_position + off)
			return 0.0
	_breath_t -= delta
	if _breath_t <= 0.0:
		_breathe(false)
	if agent.is_navigation_finished():
		_idle_timer -= delta
		if _idle_timer <= 0.0:
			_idle_timer = _rng.randf_range(2.0, 5.0)
			var c := roam_center if roam_center != Vector3.INF else home
			agent.target_position = _nav_near(c, 18.0)
		return 0.0
	return roam_speed


# =================================================================== senses

func _sees(p: Node3D) -> bool:
	if p == null or p.dead or p.is_hidden():
		return false
	var eye_pos := global_position + Vector3.UP * 2.4
	var aim: Vector3 = p.eye_position()
	var to_p := aim - eye_pos
	var dist := to_p.length()
	var sight: float = sight_base + sight_light * float(p.get_visibility())
	if mode == Mode.CHASE:
		sight = maxf(sight, 30.0)
	if dist > sight:
		return false
	if dist > 3.0 and mode != Mode.CHASE:
		var fwd := -global_transform.basis.z
		if fwd.angle_to(to_p.normalized()) > deg_to_rad(80.0):
			return false
	var q := PhysicsRayQueryParameters3D.create(eye_pos, aim, 1 | 2 | 8)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit["collider"] == p


func _clear_line(p: Node3D) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.4, p.global_position + Vector3.UP * 0.9, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _faces(point: Vector3, max_deg: float) -> bool:
	var d := point - global_position
	d.y = 0.0
	if d.length() < 0.6:
		return true
	var want := atan2(-d.x, -d.z)
	return absf(angle_difference(_yaw, want)) < deg_to_rad(max_deg)


func _in_zone(zone: Area3D, pos: Vector3) -> bool:
	var box: BoxShape3D = null
	var at := Transform3D.IDENTITY
	for c in zone.get_children():
		var cs := c as CollisionShape3D
		if cs != null and cs.shape is BoxShape3D:
			box = cs.shape as BoxShape3D
			at = cs.transform
			break
	if box == null:
		return false
	var local := (zone.global_transform * at).affine_inverse() * pos
	var half := box.size / 2.0
	return absf(local.x) <= half.x - 0.05 and absf(local.z) <= half.z - 0.05 and local.y > -half.y - 0.7 and local.y < half.y + 0.3


func _prey_near(pos: Vector3, r: float) -> Node3D:
	var best: Node3D = null
	var bd := r
	for p in get_tree().get_nodes_in_group("prey"):
		var n := p as Node3D
		if n == null or n.dead or n.is_hidden():
			continue
		var d := n.global_position.distance_to(pos)
		if d < bd:
			bd = d
			best = n
	return best


func _build_orbit(zone: Area3D) -> void:
	_orbit.clear()
	var box: BoxShape3D = null
	for c in zone.get_children():
		var cs := c as CollisionShape3D
		if cs != null and cs.shape is BoxShape3D:
			box = cs.shape as BoxShape3D
			break
	if box == null:
		return
	var hx := box.size.x / 2.0 + 1.9
	var hz := box.size.z / 2.0 + 1.9
	_orbit_reach = Vector2(hx, hz).length()
	var pts := [Vector2(-hx, -hz), Vector2(0, -hz), Vector2(hx, -hz), Vector2(hx, 0),
			Vector2(hx, hz), Vector2(0, hz), Vector2(-hx, hz), Vector2(-hx, 0)]
	for p in pts:
		var v: Vector2 = p
		# Push out until the nearest navmesh is on the ground (not a roof).
		for push: float in [1.0, 1.5, 2.2]:
			var g := zone.global_transform * Vector3(v.x * push if absf(v.x) > 0.01 else v.x, 0.0, v.y * push if absf(v.y) > 0.01 else v.y)
			var q := _nav_point(Vector3(g.x, 0.0, g.z))
			if q.y < 0.6 and Vector2(q.x - g.x, q.z - g.z).length() < 2.5:
				_orbit.append(q)
				break
	if _orbit.is_empty():
		_orbit.append(_nav_point(zone.global_position + Vector3(0, -0.55, 0)))


func _nav_point(p: Vector3) -> Vector3:
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, p)


func _nav_near(p: Vector3, r: float) -> Vector3:
	return _nav_point(p + Vector3(_rng.randf_range(-r, r), 0.0, _rng.randf_range(-r, r)))


# =================================================================== motion

## Momentum steering: it can only turn so fast, and speed comes and goes slowly,
## so it runs wide of corners and needs a run-up after every stop.
func _drive(want: float, follow_path: bool, delta: float) -> void:
	var want_yaw := _yaw
	var have_dir := false
	if follow_path and not agent.is_navigation_finished():
		var nxt := agent.get_next_path_position()
		var d := nxt - global_position
		d.y = 0.0
		if d.length() > 0.05:
			want_yaw = atan2(-d.x, -d.z)
			have_dir = true
	if not have_dir:
		var lp := _look_target()
		if lp != Vector3.INF and mode != Mode.CHASE:
			var d2 := lp - global_position
			d2.y = 0.0
			if d2.length() > 0.3:
				want_yaw = atan2(-d2.x, -d2.z)
		elif mode == Mode.CIRCLE and _valid_target():
			var d3 := target.global_position - global_position
			want_yaw = atan2(-d3.x, -d3.z)
		elif mode == Mode.CHASE and _valid_target() and _mode_t < _windup:
			var d4 := target.global_position - global_position
			want_yaw = atan2(-d4.x, -d4.z)
	var k := clampf(_speed / top_speed, 0.0, 1.0)
	var rate := lerpf(turn_slow, turn_fast, k)
	if not have_dir:
		rate = minf(rate, 2.2)
	var diff := angle_difference(_yaw, want_yaw)
	_yaw += clampf(diff, -rate * delta, rate * delta)
	var target_speed := 0.0
	if have_dir:
		target_speed = want * clampf((cos(diff) + 0.25) / 1.25, 0.0, 1.0)
	if target_speed > _speed:
		_speed = minf(target_speed, _speed + accel * delta)
	else:
		_speed = maxf(target_speed, _speed - brake * delta)
	rotation.y = _yaw
	var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	velocity.x = fwd.x * _speed
	velocity.z = fwd.z * _speed
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	# Ran into something: lose the momentum.
	var rv := get_real_velocity()
	var real := Vector2(rv.x, rv.z).length()
	if _speed > 1.2 and real < _speed * 0.35:
		_blocked += delta
		if _blocked > 0.2:
			_speed = real
	else:
		_blocked = 0.0
	_footsteps(real, delta)


func _look_target() -> Vector3:
	if _look_node != null and is_instance_valid(_look_node):
		if _look_node is Player:
			return (_look_node as Player).eye_position()
		return _look_node.global_position
	return _look_point


func _kill(p: Node3D) -> void:
	_kill_cd = 2.0
	_attack_anim = 1.0
	var at := p.global_position
	var dir := at - global_position
	dir.y = 0.0
	p.take_damage(9999.0)
	_say_low(["shriek_1", "shriek_3"], 10.0, 0.6, 0.66)
	var parent := get_parent()
	Gore.burst(parent, at + Vector3(0, 1.3, 0), dir, 2.4)
	Gore.spray(parent, at, dir, 4.5)
	Gore.pool(parent, at, 3.4, 9.0)
	_set_mode(Mode.FEED)
	_look_node = p
	caught.emit(p)


# ==================================================================== sound

func _say_low(sounds: Array, db: float, lo: float, hi: float) -> void:
	_voice.stream = Sfx.pick(sounds)
	_voice.volume_db = db
	_voice.pitch_scale = _rng.randf_range(lo, hi)
	_voice.play()


func _voice_tick(delta: float, sounds: Array, db: float, lo: float, hi: float) -> void:
	_voice_timer -= delta
	if _voice_timer <= 0.0:
		_voice_timer = _rng.randf_range(lo, hi)
		_say_low(sounds, db, 0.46, 0.58)


func _breathe(loud: bool) -> void:
	_breath_t = _rng.randf_range(4.0, 7.0)
	if ResourceLoader.exists("res://audio/elder_breath.wav"):
		_breath_sfx.stream = Sfx.get_stream("elder_breath")
		_breath_sfx.pitch_scale = _rng.randf_range(0.9, 1.08)
	else:
		_breath_sfx.stream = Sfx.pick(["growl_2", "growl_4"])
		_breath_sfx.pitch_scale = _rng.randf_range(0.42, 0.5)
	_breath_sfx.volume_db = 4.0 if loud else -2.0
	_breath_sfx.play()


func _footsteps(real_speed: float, delta: float) -> void:
	if real_speed < 0.4:
		return
	_step_acc += real_speed * delta
	var stride := 1.7 if real_speed < 4.0 else 2.4
	if _step_acc >= stride:
		_step_acc = 0.0
		_steps_sfx.stream = Sfx.pick(["step_1", "step_2", "step_3", "step_4"])
		_steps_sfx.pitch_scale = _rng.randf_range(0.38, 0.48)
		_steps_sfx.volume_db = 4.0 if real_speed > 4.0 else 0.0
		_steps_sfx.play()


# ====================================================================== rig
# Original design: ash-grey and far too tall, a narrow waist under a broad
# ribbed chest, backward-bending legs that walk on long toes, arms that hang to
# its knees with fingers like tent pegs, a long bald skull on a long neck,
# four small milky eyes, white hair in thin wisps, and a torn hide mantle older
# than the town. When it runs it drops onto its arms.

func _elder_skin() -> StandardMaterial3D:
	var fn := FastNoiseLite.new()
	fn.frequency = 0.07
	fn.fractal_octaves = 4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.55, 0.56))
	ramp.set_color(1, Color(1.0, 1.0, 1.0))
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = fn
	tex.color_ramp = ramp
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.31, 0.34)
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(4, 4, 4)
	m.roughness = 0.8
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.3
	return m


func _build_rig() -> void:
	var skin := _elder_skin()
	var dark := Mats.flat(Color(0.13, 0.12, 0.13), 0.6)
	var vein := Mats.flat(Color(0.09, 0.07, 0.1), 0.5)
	var claw := Mats.flat(Color(0.02, 0.02, 0.02), 0.15, 0.3)
	var tooth := Mats.flat(Color(0.7, 0.66, 0.55), 0.3)
	var mouth := Mats.flat(Color(0.06, 0.0, 0.01), 0.3)
	var hair := Mats.flat(Color(0.72, 0.72, 0.7), 0.8)
	var eye := Mats.glow(Color(0.82, 0.88, 0.8), 3.2)
	var blood := Mats.blood()

	_model = _joint(self, Vector3.ZERO)
	_pelvis = _joint(_model, Vector3(0, 1.62, 0))
	_part(_pelvis, _capsule(0.15, 0.44), skin, Vector3.ZERO, Vector3(0, 0, 90))
	# Strips of old hide hanging from the hips.
	var hide_mat := Mats.flat(Color(0.1, 0.08, 0.06), 0.95)
	for i in 7:
		var a := lerpf(-2.6, 2.6, i / 6.0)
		_part(_pelvis, _boxm(Vector3(0.09, _rng.randf_range(0.35, 0.6), 0.015)), hide_mat, Vector3(sin(a) * 0.17, -0.2, cos(a) * 0.13), Vector3(cos(a) * 8.0, rad_to_deg(a), 0))
	# Hunched shoulders: a hump of muscle high on the back.

	# Legs: thigh forward, shin back, long foot up on its toes.
	for side in [-1.0, 1.0]:
		var hip := _joint(_pelvis, Vector3(0.17 * side, -0.02, 0))
		_part(hip, _capsule(0.11, 0.82), skin, Vector3(0, -0.36, 0))
		_part(hip, _capsule(0.012, 0.5), vein, Vector3(0.05 * side, -0.35, -0.06), Vector3(0, 0, 8 * side))
		var knee := _joint(hip, Vector3(0, -0.74, 0))
		_part(knee, _sphere(0.07), skin, Vector3.ZERO)
		_part(knee, _capsule(0.075, 0.84), skin, Vector3(0, -0.38, 0))
		var ankle := _joint(knee, Vector3(0, -0.78, 0))
		_part(ankle, _capsule(0.055, 0.52), skin, Vector3(0, -0.22, 0))
		for t in 3:
			var toe := _joint(ankle, Vector3((t - 1) * 0.04, -0.45, -0.02))
			_part(toe, _capsule(0.016, 0.16), skin, Vector3(0, -0.02, -0.07), Vector3(-80, (t - 1) * 15.0, 0))
			_part(toe, _cone(0.014, 0.08), claw, Vector3(0, -0.03, -0.17), Vector3(-90, 0, 0))
		_hips.append(hip)
		_knees.append(knee)
		_ankles.append(ankle)

	# Torso: narrow waist, broad ribbed chest, bony ridge down the back.
	_spine = _joint(_pelvis, Vector3(0, 0.05, 0))
	_part(_spine, _capsule(0.13, 0.7), skin, Vector3(0, 0.36, 0), Vector3.ZERO, Vector3(1.0, 1.0, 0.8))
	_part(_spine, _capsule(0.28, 0.7), skin, Vector3(0, 0.82, 0), Vector3.ZERO, Vector3(1.25, 1.0, 0.72))
	_part(_spine, _sphere(0.26), skin, Vector3(0, 0.95, 0.12), Vector3.ZERO, Vector3(1.35, 0.8, 0.9))
	for i in 6:
		var y := 0.6 + i * 0.075
		var w := 0.36 - absf(i - 2.5) * 0.03
		_part(_spine, _capsule(0.014, w), skin, Vector3(0, y, -0.17), Vector3(0, 0, 90), Vector3(1, 1, 1))
		_part(_spine, _boxm(Vector3(w * 0.85, 0.018, 0.01)), dark, Vector3(0, y - 0.035, -0.166))
	for i in 7:
		var sp := _part(_spine, _cone(0.035, 0.12 + (0.06 if i in [3, 4] else 0.0)), Mats.flat(Color(0.6, 0.58, 0.52), 0.5), Vector3(0, 0.25 + i * 0.13, 0.17), Vector3(70, 0, 0))
		sp.visibility_range_end = 60.0
	for i in 4:
		_part(_spine, _capsule(0.01, _rng.randf_range(0.25, 0.45)), vein, Vector3(_rng.randf_range(-0.15, 0.15), _rng.randf_range(0.3, 0.9), -0.15), Vector3(0, 0, _rng.randf_range(-30, 30)))
	# Old blood down the chest.
	for i in 3:
		_part(_spine, _boxm(Vector3(_rng.randf_range(0.05, 0.1), _rng.randf_range(0.2, 0.4), 0.01)), blood, Vector3(_rng.randf_range(-0.1, 0.1), _rng.randf_range(0.6, 0.85), -0.185))
	# Torn hide mantle over the shoulders, open at the front.
	var mantle := CylinderMesh.new()
	mantle.top_radius = 0.38
	mantle.bottom_radius = 0.62
	mantle.height = 1.35
	mantle.cap_top = false
	mantle.cap_bottom = false
	mantle.radial_segments = 20
	mantle.rings = 6
	_part(_spine, mantle, Mats.coat(Color(0.11, 0.09, 0.07), 1.0, 0.675, true), Vector3(0, 0.5, 0.07))

	# Arms: far too long, hanging to its knees.
	for side in [-1.0, 1.0]:
		var sh := _joint(_spine, Vector3(0.36 * side, 1.0, 0))
		_part(sh, _sphere(0.09), skin, Vector3.ZERO)
		_part(sh, _capsule(0.068, 0.84), skin, Vector3(0, -0.37, 0))
		_part(sh, _capsule(0.01, 0.5), vein, Vector3(0.03 * side, -0.4, -0.045), Vector3(0, 0, 6))
		var el := _joint(sh, Vector3(0, -0.76, 0))
		_part(el, _sphere(0.055), skin, Vector3.ZERO)
		_part(el, _capsule(0.055, 0.78), skin, Vector3(0, -0.35, 0))
		var wr := _joint(el, Vector3(0, -0.72, 0))
		_part(wr, _boxm(Vector3(0.05, 0.15, 0.11)), skin, Vector3(0, -0.06, 0))
		for f in 4:
			var fj := _joint(wr, Vector3(0, -0.13, -0.045 + f * 0.03))
			_part(fj, _capsule(0.012, 0.3), skin, Vector3(0, -0.14, 0))
			_part(fj, _cone(0.012, 0.13), claw, Vector3(0, -0.34, 0), Vector3(180, 0, 0))
			_fingers.append(fj)
		_part(wr, _sphere(0.04), blood, Vector3(0, -0.12, 0), Vector3.ZERO, Vector3(1.3, 2.0, 1.3))
		_shoulders.append(sh)
		_elbows.append(el)
		_wrists.append(wr)

	# Long neck, long bald skull, cocked to one side.
	_neck = _joint(_spine, Vector3(0, 1.1, -0.04))
	_part(_neck, _capsule(0.055, 0.5), skin, Vector3(0, 0.22, 0))
	for i in 4:
		_part(_neck, _sphere(0.03), skin, Vector3(0, 0.06 + i * 0.11, 0.045))
	_head = _joint(_neck, Vector3(0, 0.46, 0))
	_part(_head, _sphere(0.125), skin, Vector3(0, 0.08, 0.1), Vector3(-15, 0, 0), Vector3(0.82, 0.85, 1.75))
	_part(_head, _sphere(0.1), skin, Vector3(0, 0.03, -0.07), Vector3.ZERO, Vector3(0.9, 1.0, 1.0))
	for side in [-1.0, 1.0]:
		_part(_head, _boxm(Vector3(0.03, 0.04, 0.12)), skin, Vector3(0.08 * side, 0.0, -0.06), Vector3(0, -12 * side, 0))   # cheekbone
		_part(_head, _boxm(Vector3(0.05, 0.05, 0.02)), dark, Vector3(0.042 * side, 0.06, -0.155))   # sunken sockets
		_part(_head, _sphere(0.014), eye, Vector3(0.045 * side, 0.068, -0.165))
		_part(_head, _sphere(0.009), eye, Vector3(0.028 * side, 0.03, -0.17))
		_part(_head, _boxm(Vector3(0.006, 0.03, 0.01)), dark, Vector3(0.012 * side, 0.0, -0.17))     # nose slits
	# Thin white hair from the back of the skull.
	for i in 9:
		var a := lerpf(-1.2, 1.2, i / 8.0)
		var length := _rng.randf_range(0.35, 0.7)
		_part(_head, _capsule(0.007, length), hair, Vector3(sin(a) * 0.08, 0.05 - length * 0.4, 0.2 + cos(a) * 0.03), Vector3(_rng.randf_range(10, 25), 0, -rad_to_deg(a) * 0.15))
	# Upper teeth: long, uneven, all the way back.
	for i in 9:
		var x := lerpf(-0.06, 0.06, i / 8.0)
		_part(_head, _cone(0.007, _rng.randf_range(0.03, 0.06)), tooth, Vector3(x, -0.04, -0.15 + absf(x) * 0.9), Vector3(180, 0, 0))
	_part(_head, _boxm(Vector3(0.12, 0.03, 0.12)), mouth, Vector3(0, -0.035, -0.1))
	_jaw = _joint(_head, Vector3(0, -0.04, -0.01))
	_part(_jaw, _boxm(Vector3(0.12, 0.035, 0.18)), skin, Vector3(0, -0.035, -0.08))
	_part(_jaw, _boxm(Vector3(0.1, 0.01, 0.15)), mouth, Vector3(0, -0.015, -0.08))
	for i in 8:
		var x := lerpf(-0.05, 0.05, i / 7.0)
		_part(_jaw, _cone(0.006, _rng.randf_range(0.025, 0.045)), tooth, Vector3(x, 0.0, -0.155 + absf(x) * 0.9))
	for i in 3:
		_part(_jaw, _capsule(0.007, _rng.randf_range(0.06, 0.14)), blood, Vector3(_rng.randf_range(-0.04, 0.04), -0.07, -0.16), Vector3(_rng.randf_range(-10, 10), 0, _rng.randf_range(-12, 12)))

	# A faint cold sheen so its shape reads in the dark.
	_glow = OmniLight3D.new()
	_glow.light_color = Color(0.7, 0.8, 0.95)
	_glow.light_energy = 0.25
	_glow.omni_range = 3.2
	_glow.position = Vector3(0, 3.4, -0.6)
	_glow.shadow_enabled = false
	_glow.light_volumetric_fog_energy = 0.0
	add_child(_glow)

	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.visibility_range_end == 0.0:
			m.visibility_range_end = 90.0


# ================================================================= animate

func _process(delta: float) -> void:
	_time += delta
	var rv := Vector2(velocity.x, velocity.z).length()
	var k := clampf(rv / 2.5, 0.0, 1.6)
	var gallop := clampf((rv - 3.2) / 2.0, 0.0, 1.0)
	_gait += delta * (0.9 + rv * (1.25 if gallop < 0.5 else 0.95))
	var s := sin(_gait)
	var c := cos(_gait)

	# Posture.
	var lean := -0.28
	match mode:
		Mode.IDLE:
			lean = -0.32
		Mode.CIRCLE:
			lean = -0.6
		Mode.SEARCH:
			lean = -0.45
		Mode.CHASE:
			lean = lerpf(-0.55, -1.12, gallop)
		Mode.FEED:
			lean = -1.25
	if _peer_t > 0.0:
		lean = -1.05
	if _roar_t > 0.0:
		lean = 0.18
	if _flinch > 0.0:
		lean = 0.35
	_lean = lerpf(_lean, lean, clampf(delta * 3.5, 0.0, 1.0))
	_spine.rotation.x = _lean + sin(_time * 0.9) * 0.025
	var crouch := 0.0
	if _peer_t > 0.0 or mode == Mode.FEED:
		crouch = 0.45
	_pelvis.position.y = lerpf(_pelvis.position.y, 1.62 - crouch - absf(s) * 0.05 * k - gallop * 0.22, clampf(delta * 6.0, 0.0, 1.0))

	# Legs.
	for i in 2:
		var sg := 1.0 if i == 0 else -1.0
		var swing := s * sg
		_hips[i].rotation.x = 0.45 + swing * 0.55 * minf(k, 1.0) + gallop * 0.35 + crouch * 0.9
		_knees[i].rotation.x = -1.2 - maxf(0.0, c * sg) * 0.55 * minf(k, 1.0) - crouch * 0.7
		_ankles[i].rotation.x = 0.85 + swing * 0.2 * minf(k, 1.0) + crouch * 0.3
		_hips[i].rotation.z = sg * 0.06

	# Arms: hanging and twitching; front legs when it runs; up when it roars.
	for i in 2:
		var sg := 1.0 if i == 0 else -1.0
		var arm := 0.08 - s * sg * 0.18 * minf(k, 1.0) - _lean * 0.25
		var elbow := 0.18 + sin(_time * 1.3 + i) * 0.04
		var side := sg * 0.2
		if gallop > 0.0:
			arm = lerpf(arm, -_lean + 0.15 + sin(_gait + PI * 0.5 + (0.0 if i == 0 else 0.6)) * 0.85, gallop)
			elbow = lerpf(elbow, 0.15, gallop)
		if _roar_t > 0.0:
			arm = 0.9
			side = sg * 1.1
			elbow = 0.6
		if _flinch > 0.0:
			arm = 2.4
			elbow = 1.8
			side = sg * 0.3
		if _peer_t > 0.0:
			arm = 0.9 - _lean * 0.6
		if _reach > 0.0 and i == 0:
			arm = 1.5 - _lean
			elbow = 0.0
		if _attack_anim > 0.0:
			arm = 2.0 * _attack_anim - _lean
			elbow = 0.1
		_shoulders[i].rotation.x = lerpf(_shoulders[i].rotation.x, arm, clampf(delta * 8.0, 0.0, 1.0))
		_shoulders[i].rotation.z = lerpf(_shoulders[i].rotation.z, side, clampf(delta * 6.0, 0.0, 1.0))
		_elbows[i].rotation.x = lerpf(_elbows[i].rotation.x, elbow, clampf(delta * 8.0, 0.0, 1.0))
		_wrists[i].rotation.x = 0.2 if gallop < 0.5 else -0.6
	for f in _fingers.size():
		_fingers[f].rotation.x = 0.25 + sin(_time * 3.0 + f * 1.7) * 0.12
	_attack_anim = maxf(0.0, _attack_anim - delta * 1.5)

	# Head: cocked to one side, jerks now and then, tracks what it stares at.
	_twitch_timer -= delta
	if _twitch_timer <= 0.0:
		_twitch_timer = _rng.randf_range(0.6, 2.8)
		var jerk := _rng.randf() < 0.3
		_twitch_target = Vector3(_rng.randf_range(-0.1, 0.1), _rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.6, 0.6) if jerk else 0.32)
	_twitch = _twitch.lerp(_twitch_target, clampf(delta * 14.0, 0.0, 1.0))
	var look_yaw := _twitch.y
	var look_pitch := _twitch.x
	var lp := _look_target()
	if lp == Vector3.INF and _valid_target() and mode in [Mode.CIRCLE, Mode.CHASE, Mode.FEED]:
		lp = target.global_position + Vector3.UP * 0.8
	if lp != Vector3.INF:
		var to := global_transform.basis.inverse() * (lp - _head.global_position)
		look_yaw = clampf(atan2(-to.x, -to.z), -1.3, 1.3)
		look_pitch = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.0, 1.2)
	if _roar_t > 0.0:
		look_pitch = 0.6
	_neck.rotation.x = -_lean * 0.85 + look_pitch * 0.45
	_neck.rotation.y = look_yaw * 0.4
	_head.rotation = Vector3(look_pitch * 0.55, look_yaw * 0.6, _twitch.z)

	# Jaw hangs open; wide when it roars or kills.
	var open := 0.12 + sin(_time * 0.7) * 0.03
	if _voice.playing:
		open = 0.45 + sin(_time * 26.0) * 0.06
	if mode == Mode.CHASE:
		open = maxf(open, 0.35)
	if _roar_t > 0.0 or _attack_anim > 0.0:
		open = 0.9
	_jaw.rotation.x = lerpf(_jaw.rotation.x, -open, clampf(delta * 12.0, 0.0, 1.0))
