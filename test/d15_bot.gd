extends RefCounted
## Bot that tries to get home like a careful player: torch off, runs along the
## navmesh path, dives under the nearest house when the Elder closes in, waits
## until it's on the far side, crawls out the other way, sneaks until clear.
var day: Node
var mode := "run"
var path := PackedVector3Array()
var pi := 0
var repath := 0.0
var zone: Area3D
var exit_pt := Vector3.ZERO
var hides := 0
var wait_t := 0.0
var min_d := 999.0
var log_t := 0.0
var last_pos := Vector3.ZERO
var stuck_t := 0.0
var side_t := 0.0

func p() -> Player:
	return day.player

func _zone_size(z: Area3D) -> Vector3:
	for c in z.get_children():
		var cs := c as CollisionShape3D
		if cs and cs.shape is BoxShape3D:
			return (cs.shape as BoxShape3D).size
	return Vector3.ONE

func face(pos: Vector3) -> void:
	var to: Vector3 = pos - p().global_position
	if Vector2(to.x, to.z).length() > 0.05:
		p().rotation.y = atan2(-to.x, -to.z)

func step(delta: float, t: float) -> String:
	var el: Elder = day.elder
	var me := p().global_position
	p().flashlight_on = false
	var home: Vector3 = day.attic["porch"]
	if Vector2(me.x - home.x, me.z - home.z).length() < 2.3:
		day.home_it.interacted.emit(day.home_it)
		return "OK home after %.1fs, hides=%d, closest=%.1f" % [t, hides, min_d]
	if p().dead:
		return "FAIL caught at %s after %.1fs, hides=%d, mode=%s" % [me, t, hides, mode]
	var d_el := el.global_position.distance_to(me)
	min_d = minf(min_d, d_el)
	if t - log_t > 2.0:
		log_t = t
		print("   t=%.0f bot=%s pos=(%.0f,%.0f) el_mode=%d el=(%.0f,%.0f) d=%.1f stam=%.0f" % [t, mode, me.x, me.z, el.mode, el.global_position.x, el.global_position.z, d_el, p().stamina])
	# Unstick: if barely moving while trying to, strafe for a moment.
	if mode in ["run", "walk", "dive", "sneak"]:
		stuck_t = stuck_t + delta if me.distance_to(last_pos) < 0.6 * delta else 0.0
	last_pos = me
	if stuck_t > 0.5:
		side_t = 0.6
		stuck_t = 0.0
	if side_t > 0.0:
		side_t -= delta
		Input.action_press("move_left")
	else:
		Input.action_release("move_left")
	var map: RID = day.get_world_3d().navigation_map
	match mode:
		"run", "walk", "sneak":
			repath -= delta
			if repath <= 0.0 or pi >= path.size():
				repath = 1.0
				path = NavigationServer3D.map_get_path(map, NavigationServer3D.map_get_closest_point(map, me), NavigationServer3D.map_get_closest_point(map, home), true)
				pi = 1
			while pi < path.size() and Vector2(path[pi].x - me.x, path[pi].z - me.z).length() < 0.8:
				pi += 1
			var goal := home if pi >= path.size() else path[pi]
			face(goal)
			Input.action_press("move_forward")
			if mode == "sneak":
				Input.action_press("crouch")
				if d_el > 12.0 or el.mode != Elder.Mode.CIRCLE:
					mode = "walk"
			if mode == "walk":
				Input.action_release("crouch")
				if d_el > 20.0 or (el.mode != Elder.Mode.CIRCLE and el.mode != Elder.Mode.CHASE):
					mode = "run"
			if mode == "run" and p().stamina > 12.0:
				Input.action_press("sprint")
			else:
				Input.action_release("sprint")
			if el.mode == Elder.Mode.CHASE and d_el < 16.0:
				var best: Area3D = null
				var bd := 13.0
				for z in day.get_tree().get_nodes_in_group("hide_zones"):
					var a := z as Area3D
					var dz := Vector2(a.global_position.x - me.x, a.global_position.z - me.z).length()
					var away := (a.global_position - me).normalized().dot((el.global_position - me).normalized())
					if dz < bd and (away < 0.3 or dz < 4.0):
						bd = dz
						best = a
				if best:
					zone = best
					mode = "dive"
					hides += 1
		"dive":
			face(zone.global_position)
			Input.action_press("move_forward")
			Input.action_press("sprint")
			var c := zone.global_position
			var zs := _zone_size(zone)
			if p().hide_zones > 0 or Vector2(c.x - me.x, c.z - me.z).length() < maxf(zs.x, zs.z) / 2.0 + 1.6:
				Input.action_press("crouch")
			if Vector2(c.x - me.x, c.z - me.z).length() < 1.2:
				release()
				Input.action_press("crouch")
				mode = "hidden"
				wait_t = 0.0
		"hidden":
			wait_t += delta
			var c := zone.global_position
			var to_home := Vector3(home.x - c.x, 0, home.z - c.z).normalized()
			var to_el := Vector3(el.global_position.x - c.x, 0, el.global_position.z - c.z).normalized()
			var far_side := to_home.dot(to_el) < -0.1
			var gone: bool = el.mode == Elder.Mode.SEARCH or el.mode == Elder.Mode.ROAM
			if p().stamina > 70.0 and wait_t > 2.0 and ((el.mode == Elder.Mode.CIRCLE and far_side and d_el > 6.0) or (gone and d_el > 12.0)):
				var sz := _zone_size(zone) / 2.0
				var best_side := Vector3.ZERO
				var best_s := -INF
				for sd in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
					var wd: Vector3 = zone.global_transform.basis * sd
					var s: float = wd.dot(to_home) - 1.5 * wd.dot(to_el)
					if s > best_s:
						best_s = s
						best_side = sd
				var ext: float = (sz.x if best_side.x != 0.0 else sz.z) + 1.0
				exit_pt = zone.global_transform * (best_side * ext)
				mode = "exit"
		"exit":
			face(exit_pt)
			Input.action_press("move_forward")
			Input.action_release("crouch")
			if p().hide_zones == 0 and not p().crouching:
				mode = "sneak"
				repath = 0.0
			elif p().hide_zones == 0:
				mode = "sneak"
	return ""

func release() -> void:
	for a in ["move_forward", "move_back", "crouch", "sprint", "move_left"]:
		Input.action_release(a)
