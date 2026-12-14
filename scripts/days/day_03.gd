extends DayBase
## Day 3 - The Diner: cross an overrun Front Street to the diner, board its three
## front windows, then keep the group silent while the pack walks past.
## Optional: bring Per and Sunniva (hiding nearby) along.

const HOLD_TIME := 180.0          # seconds the pack takes to pass
const BOARD_TIME := 3.0           # hold E per window
const HAMMER_NOISE := 10.0
const PACK_SIZE := 5
const WARN_AT := 0.7
const SCREAM_NOISE := 0.3
const PULL_IN_RANGE := 25.0       # followers this close get in before the door is barred

enum Phase { APPROACH, BOARD, HOLD, DONE }

var phase := Phase.APPROACH
var diner: Dictionary
var droot: Node3D
var dd := 0.0
var dw := 0.0
var ft := 1.5
var windows: Array = []           # {wz, it, inner, outer, face, planks, last}
var boarded := 0
var marit: Survivor
var ruiz: Survivor
var hidden_folk: Array = []       # {name, pos, s, it, mark, rescued, inside, spot}
var calmers := {}                 # Survivor -> Interactable
var noise := 0.0
var hold_left := HOLD_TIME
var pack: Array = []
var runners: Array = []

var _clock := 0.0
var _burst_a := false
var _burst_b := false
var _next_shriek := 7.0
var _warned := false
var _hint_cd := 0.0
var _pack_times: Array = []
var _pack_spawned := 0
var _diner_light: OmniLight3D
var _barrel_lights: Array = []
var _dip := 0.0
var _hammer: AudioStreamPlayer3D
var _hammer_t := 0.0
var _distant: AudioStreamPlayer3D
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	day_number = 3
	day_title = "THE DINER"
	subtitle = "8 February. They aren't hunting one at a time anymore."
	briefing = """The pack stopped hiding tonight. Front Street is theirs: shrieks between the houses, shapes running in the dark, doors hanging open.

Marit and Ruiz are holed up in the diner. Thick walls, one door, three big front windows. Get there.

YOUR TASK
•  Reach the DINER on Front Street (circled on the map).
•  Board up its 3 front windows. Hammering is loud. Be quick.
•  Keep everyone silent while the pack walks past.

Optional: two neighbours never made it home. Per is crouched by a truck on Front Street, Sunniva is on a porch behind the diner (! on the map). E brings them along.

Inside, every sound counts. Stay still, keep the torch off near the windows, and calm anyone who starts to break (E).

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  Q group  ·  X spray  ·  M map"""
	# Patrols kept off the diner's doorstep; the scripted runners do the scaring.
	vampire_spawns = [
		Vector3(20, 0, 44), Vector3(-26, 0, 46), Vector3(-41, 0, 6), Vector3(40, 0, -12),
		Vector3(-22, 0, -36), Vector3(18, 0, -46), Vector3(0, 0, -58), Vector3(30, 0, 10),
	]


# ------------------------------------------------------------------ setup

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	_rng.seed = 303
	diner = town.landmarks["DINER"]
	var police: Dictionary = town.landmarks["POLICE"]
	player_start = (police["door"] as Vector3) + Vector3(0, 0.1, 0)
	player_yaw = 0.0
	droot = town.make_enterable(diner)
	dd = diner["d"]
	dw = diner["w"]
	ft = diner.get("floor_top", Town.FLOOR_Y + 0.3)
	_furnish()
	_build_windows()
	_dress_town()
	_plan_hidden_folk()
	var dp: Vector3 = diner["pos"]
	map_marks.append({"pos": Vector2(dp.x, dp.z), "radius": 8.0, "label": "DINER"})


func after_setup() -> void:
	marit = _spawn_holder("Marit", Vector3(-2.9, ft + 0.05, -(dw / 2.0 - 1.7)), 1)
	ruiz = _spawn_holder("Ruiz", Vector3(-2.9, ft + 0.05, dw / 2.0 - 1.7), 0)
	for f in hidden_folk:
		var s := spawn_survivor(f["name"], f["pos"], f["outfit"])
		s.set_order(Survivor.Order.HOLD)
		s.hold_point = f["pos"]
		s.remove_from_group("prey")       # tucked away; nothing finds them until you do
		s.died_signal.connect(_on_survivor_died)
		f["s"] = s
		var it := add_interactable(f["pos"] + Vector3(0, 0.9, 0), "E  -  \"Come on. Stay right behind me.\"", 1.8)
		it.interacted.connect(_on_rescue.bind(f))
		f["it"] = it
	_hammer = AudioStreamPlayer3D.new()
	_hammer.stream = Sfx.get_stream("hit")
	_hammer.unit_size = 4.0
	add_child(_hammer)
	_distant = AudioStreamPlayer3D.new()
	_distant.stream = Sfx.get_stream("shriek")
	_distant.unit_size = 14.0
	_distant.max_distance = 140.0
	_distant.volume_db = -2.0
	add_child(_distant)
	hud.set_meter("", 0.0)
	_update_objective()


func on_day_started() -> void:
	_clock = 0.0
	hint("Front Street is overrun. Stay off the middle of the road.", 5.0)


func _spawn_holder(n: String, local: Vector3, outfit: int) -> Survivor:
	var p := droot.to_global(local)
	var s := spawn_survivor(n, p, outfit)
	s.set_order(Survivor.Order.HOLD)
	s.hold_point = p
	s.screamed.connect(_on_screamed)
	s.died_signal.connect(_on_survivor_died)
	if not GameState.survivors.has(n):
		GameState.survivors.append(n)
	return s


## Counter, stools, booths, jukebox, coffee urn and one warm light.
func _furnish() -> void:
	var wood := Mats.flat(Color(0.3, 0.2, 0.13), 0.8)
	var top := Mats.flat(Color(0.62, 0.6, 0.55), 0.35)
	var chrome := Mats.flat(Color(0.6, 0.6, 0.62), 0.25, 0.85)
	var vinyl := Mats.flat(Color(0.42, 0.08, 0.07), 0.55)
	var dark := Mats.flat(Color(0.08, 0.07, 0.06), 0.9)
	_clear_doorway()
	# Floor and counter.
	town._box_m(droot, Vector3(dd - 0.4, 0.01, dw - 0.4), Vector3(0, ft + 0.005, 0), Mats.flat(Color(0.36, 0.34, 0.3), 0.6), false, 40.0)
	var cz := -0.7
	town._box_m(droot, Vector3(0.7, 1.05, 5.4), Vector3(1.3, ft + 0.525, cz), wood, true)
	town._box_m(droot, Vector3(0.85, 0.06, 5.6), Vector3(1.28, ft + 1.08, cz), top, false, 40.0)
	town._box_m(droot, Vector3(0.04, 0.08, 5.4), Vector3(0.93, ft + 0.95, cz), chrome, false, 30.0)
	# Stools.
	for z in [-2.8, -1.6, -0.4, 0.8]:
		_cyl(droot, 0.04, 0.68, Vector3(0.45, ft + 0.34, z), chrome)
		_cyl(droot, 0.2, 0.09, Vector3(0.45, ft + 0.72, z), vinyl)
	# Back shelf with jars and tins.
	for y in [1.3, 1.85]:
		town._box_m(droot, Vector3(0.32, 0.05, 4.4), Vector3(dd / 2.0 - 0.35, ft + y, cz), wood, false, 35.0)
		for i in 7:
			var c := Color(0.5, 0.42, 0.3) if i % 2 == 0 else Color(0.35, 0.38, 0.32)
			town._box_m(droot, Vector3(0.14, 0.2, 0.14), Vector3(dd / 2.0 - 0.35, ft + y + 0.125, cz - 1.9 + i * 0.62), Mats.flat(c, 0.6), false, 25.0)
	# Coffee urn on the counter, red pilot light still on.
	_cyl(droot, 0.15, 0.46, Vector3(1.3, ft + 1.34, -3.0), chrome)
	_cyl(droot, 0.17, 0.04, Vector3(1.3, ft + 1.59, -3.0), dark)
	town._box_m(droot, Vector3(0.03, 0.03, 0.03), Vector3(1.14, ft + 1.25, -3.0), Mats.glow(Color(1.0, 0.1, 0.05), 3.0), false, 25.0)
	# Hammer and a stack of planks by the door.
	town._box_m(droot, Vector3(0.3, 0.04, 0.05), Vector3(1.2, ft + 1.13, -1.6), dark, false, 20.0)
	for i in 4:
		town._box_m(droot, Vector3(0.22, 0.05, 2.3), Vector3(-1.3 + i * 0.03, ft + 0.03 + i * 0.05, 1.6), Mats.flat(Color(0.33, 0.25, 0.16), 0.9), false, 30.0)
	# Booths by the front windows, one on each side.
	for s in [-1.0, 1.0]:
		var bz: float = s * (dw / 2.0 - 0.75)
		town._box_m(droot, Vector3(0.9, 0.06, 0.95), Vector3(-2.9, ft + 0.76, bz), top, true)
		_cyl(droot, 0.05, 0.73, Vector3(-2.9, ft + 0.37, bz), chrome)
		for bx in [-3.75, -2.05]:
			var back_x: float = bx + (-0.25 if bx < -2.9 else 0.25)
			town._box_m(droot, Vector3(0.5, 0.45, 1.1), Vector3(bx, ft + 0.225, bz), vinyl, true)
			town._box_m(droot, Vector3(0.12, 0.65, 1.1), Vector3(back_x, ft + 0.75, bz), vinyl, true)
	# Jukebox.
	var jz := dw / 2.0 - 0.5
	town._box_m(droot, Vector3(0.6, 1.45, 0.75), Vector3(0.2, ft + 0.725, jz), Mats.flat(Color(0.25, 0.1, 0.06), 0.4), true)
	town._box_m(droot, Vector3(0.62, 0.08, 0.6), Vector3(0.2, ft + 1.2, jz), Mats.glow(Color(1.0, 0.55, 0.2), 1.4), false, 40.0)
	town._box_m(droot, Vector3(0.62, 0.4, 0.06), Vector3(0.2, ft + 0.75, jz - 0.3), Mats.glow(Color(0.9, 0.2, 0.15), 0.9), false, 40.0)
	town._box_m(droot, Vector3(0.62, 0.4, 0.06), Vector3(0.2, ft + 0.75, jz + 0.3), Mats.glow(Color(0.9, 0.2, 0.15), 0.9), false, 40.0)
	# One warm bulb over the counter.
	var bulb := town._box_m(droot, Vector3(0.12, 0.12, 0.12), Vector3(0.4, ft + 2.45, -0.6), Mats.glow(Color(1.0, 0.7, 0.4), 2.5), false, 40.0)
	(bulb.get_child(0) as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_diner_light = add_light(droot.to_global(Vector3(0.4, ft + 2.3, -0.6)), Color(1.0, 0.62, 0.32), 1.3, 9.0, false)
	_diner_light.shadow_enabled = true


## make_enterable() leaves the door-frame trim panel standing in the doorway.
func _clear_doorway() -> void:
	for c in droot.get_children():
		if c is StaticBody3D or c.get_child_count() == 0:
			continue
		var mi := c.get_child(0) as MeshInstance3D
		if mi and mi.mesh is BoxMesh and (mi.mesh as BoxMesh).size.is_equal_approx(Vector3(0.1, 2.25, 1.15)):
			c.visible = false


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.visibility_range_end = 30.0
	parent.add_child(mi)


## Same lower-row window slots the storefront facade uses (Town._house).
func _window_slots() -> Array:
	var dz: float = diner["dz"]
	var count := maxi(1, int(dw / 2.8))
	var out: Array = []
	for i in count:
		var wz := -dw / 2.0 + (i + 0.5) * dw / count
		if absf(wz - dz) >= 1.3:
			out.append(wz)
	# Should be exactly three for the diner; pad or trim just in case.
	var tries := 0
	while out.size() < 3 and tries < 10:
		tries += 1
		var cand := lerpf(-dw / 2.0 + 1.2, dw / 2.0 - 1.2, _rng.randf())
		var ok := absf(cand - dz) > 1.8
		for o in out:
			if absf(cand - o) < 2.2:
				ok = false
		if ok:
			out.append(cand)
	out.sort()
	while out.size() > 3:
		out.remove_at(out.size() - 1)
	return out


func _build_windows() -> void:
	var dz: float = diner["dz"]
	var wy := Town.FLOOR_Y + 1.45
	var glass := Mats.glow(Color(0.1, 0.14, 0.24), 0.35)
	var trim := Mats.flat(Color(0.5, 0.48, 0.42), 0.8)
	for wz in _window_slots():
		var lo: float = wz - 1.1
		var hi: float = wz + 1.1
		# Keep clear of the doorway.
		if dz < wz:
			lo = maxf(lo, dz + 0.68)
		else:
			hi = minf(hi, dz - 0.68)
		var mid := (lo + hi) / 2.0
		var span := hi - lo
		town._box_m(droot, Vector3(0.03, 1.08, span - 0.2), Vector3(-dd / 2.0 + 0.165, wy, mid), glass, false, 45.0)
		town._box_m(droot, Vector3(0.1, 0.06, span), Vector3(-dd / 2.0 + 0.2, wy - 0.57, mid), trim, false, 35.0)
		town._box_m(droot, Vector3(0.06, 0.06, span), Vector3(-dd / 2.0 + 0.18, wy + 0.57, mid), trim, false, 35.0)
		var it := add_interactable(droot.to_global(Vector3(-dd / 2.0 + 1.0, ft + 0.9, mid)), "Hold E  -  nail boards over the window", 1.1, BOARD_TIME)
		it.hold_noise = HAMMER_NOISE
		it.enabled = false
		var w := {
			"wz": mid, "span": span, "it": it, "planks": [], "last": 0.0,
			"inner": droot.to_global(Vector3(-dd / 2.0 + 0.6, ft, mid)),
			"outer": droot.to_global(Vector3(-dd / 2.0 - 1.25, 0.0, mid)),
			"face": droot.to_global(Vector3(-dd / 2.0, 0.0, mid)),
		}
		it.interacted.connect(_on_window_boarded.bind(w))
		windows.append(w)


func _nail_planks(w: Dictionary) -> void:
	var board := Mats.flat(Color(0.33, 0.25, 0.16), 0.9)
	var x := -dd / 2.0 + 0.2
	var wy := Town.FLOOR_Y + 1.45
	var len: float = w["span"] + 0.1
	for i in 3:
		var p := town._box_m(droot, Vector3(0.05, 0.2, len), Vector3(x + i * 0.005, wy - 0.38 + i * 0.38, w["wz"]), board, false, 40.0)
		p.rotation.x = (i - 1) * 0.03
		w["planks"].append(p)
	var diag := town._box_m(droot, Vector3(0.05, 0.18, len * 1.05), Vector3(x + 0.05, wy, w["wz"]), board, false, 40.0)
	diag.rotation.x = 0.42 if int(w["wz"] * 10.0) % 2 == 0 else -0.42
	w["planks"].append(diag)


## Burning barrels, fresh blood, the look of a town being overrun.
func _dress_town() -> void:
	for p in [Vector3(5.4, 0, 41.0), Vector3(-5.3, 0, 27.6)]:
		town._cylinder(self, 0.32, 0.95, p + Vector3(0, 0.475, 0), Color(0.18, 0.12, 0.08))
		town._box_m(self, Vector3(0.42, 0.05, 0.42), p + Vector3(0, 0.97, 0), Mats.glow(Color(1.0, 0.28, 0.04), 2.2), false, 60.0)
		var l := add_light(p + Vector3(0, 1.5, 0), Color(1.0, 0.48, 0.18), 1.8, 9.0, false)
		_barrel_lights.append(l)
	var tex := [town._make_blood_texture(31, false), town._make_blood_texture(32, true), town._make_blood_texture(33, false)]
	var spots := [
		[Vector3(-1.5, 0, 66.0), 3.0, 0], [Vector3(2.0, 0, 46.0), 6.5, 1], [Vector3(-3.5, 0, 35.0), 2.5, 2],
		[Vector3(1.0, 0, 26.0), 5.0, 1], [Vector3(-5.0, 0, 21.5), 2.2, 0], [Vector3(4.5, 0, 58.0), 2.8, 2],
	]
	for s in spots:
		var dc := Decal.new()
		var idx: int = s[2]
		var sz: float = s[1]
		dc.texture_albedo = tex[idx]
		dc.size = Vector3(sz, 2.0, sz * (0.45 if idx == 1 else 1.0))
		dc.position = (s[0] as Vector3) + Vector3(0, 0.5, 0)
		dc.rotation.y = _rng.randf() * TAU
		dc.albedo_mix = 0.95
		add_child(dc)


## Per by the truck up Front Street; Sunniva on the porch of the nearest house.
func _plan_hidden_folk() -> void:
	var dpos: Vector3 = diner["pos"]
	var per := Vector3(6.1, 0.05, 51.0)
	var house: Dictionary = {}
	var best := INF
	for b in town.buildings:
		if b["store"] != "" or b == diner:
			continue
		var d := (b["pos"] as Vector3).distance_to(dpos)
		if d < best:
			best = d
			house = b
	var sunniva := (house["porch"] as Vector3) + Vector3(0, 0.08, 0) if not house.is_empty() else Vector3(-5.0, 0.05, 6.0)
	var spots := [Vector3(3.2, ft + 0.05, -2.6), Vector3(3.2, ft + 0.05, 1.2)]
	var data := [["Per", per, 2], ["Sunniva", sunniva, 3]]
	for i in data.size():
		var mark := {"pos": Vector2(data[i][1].x, data[i][1].z), "radius": 4.0, "label": "!"}
		map_marks.append(mark)
		hidden_folk.append({"name": data[i][0], "pos": data[i][1], "outfit": data[i][2], "s": null, "it": null,
			"mark": mark, "rescued": false, "inside": false, "spot": droot.to_global(spots[i])})


# -------------------------------------------------------------- objectives

func _pending_rescues() -> int:
	var n := 0
	for f in hidden_folk:
		if not f["rescued"] and f["s"] != null and not f["s"].dead:
			n += 1
	return n


func _update_objective() -> void:
	var extra := "   (optional: people hiding at !)" if _pending_rescues() > 0 else ""
	match phase:
		Phase.APPROACH:
			objective("Get to the diner on Front Street" + extra)
		Phase.BOARD:
			objective("Board up the diner's front windows (%d/3)" % boarded + extra)
		Phase.HOLD:
			var t := maxi(0, int(ceil(hold_left)))
			objective("Keep everyone quiet until the pack passes   %d:%02d" % [t / 60, t % 60])


func _on_rescue(_src: Interactable, f: Dictionary) -> void:
	if f["rescued"] or phase == Phase.HOLD or phase == Phase.DONE:
		return
	var s: Survivor = f["s"]
	if s == null or s.dead:
		return
	f["rescued"] = true
	s.add_to_group("prey")
	s.crouching = false
	s.set_order(Survivor.Order.FOLLOW)
	if not GameState.survivors.has(s.survivor_name):
		GameState.survivors.append(s.survivor_name)
	map_marks.erase(f["mark"])
	(f["it"] as Interactable).queue_free()
	f["it"] = null
	hint("%s follows you. Get them into the diner." % s.survivor_name, 3.5)
	_update_objective()


func _on_survivor_died(s: Survivor) -> void:
	hint("%s is gone." % s.survivor_name, 3.0)
	for f in hidden_folk:
		if f["s"] == s:
			map_marks.erase(f["mark"])
			if f["it"] != null:
				(f["it"] as Interactable).queue_free()
				f["it"] = null
	_update_objective()


# ------------------------------------------------------------------- frame

func day_process(delta: float) -> void:
	_clock += delta
	_hint_cd -= delta
	_flicker(delta)
	_drive_runners(delta)
	_tend_hidden_folk()
	_bring_followers_in()
	match phase:
		Phase.APPROACH:
			_tick_dread(delta)
			if _is_inside(player):
				_enter_diner()
		Phase.BOARD:
			_tick_dread(delta)
			_tick_hammer(delta)
		Phase.HOLD:
			_tick_hold(delta)


func _is_inside(n: Node3D) -> bool:
	var l := droot.to_local(n.global_position)
	return absf(l.x) < dd / 2.0 and absf(l.z) < dw / 2.0 and l.y > Town.FLOOR_Y - 0.1


func _flicker(delta: float) -> void:
	_dip -= delta
	if _dip <= 0.0 and _rng.randf() < delta * 0.25:
		_dip = _rng.randf_range(0.05, 0.18)
	var t := _clock
	var e := 1.3 * (0.88 + 0.12 * sin(t * 11.0) * sin(t * 6.7))
	_diner_light.light_energy = e * (0.3 if _dip > 0.0 else 1.0)
	for i in _barrel_lights.size():
		(_barrel_lights[i] as OmniLight3D).light_energy = 1.8 * (0.75 + 0.25 * sin(t * (9.0 + i * 2.3)) * sin(t * (4.1 + i)))


## Distant shrieks and runners while the street is being overrun.
func _tick_dread(_delta: float) -> void:
	if not _burst_a and _clock > 3.0:
		_burst_a = true
		for i in 2:
			var start := Vector3(58.0 + i * 7.0, 0.02, 30.0 - i * 0.8)
			var r := _spawn_puppet(start, [{"p": Vector3(-60.0, 0.02, 31.0 + i * 0.6)}], 6.6, true)
			runners.append(r)
			if i == 0:
				r.shriek()
	if not _burst_b and phase == Phase.APPROACH and player.global_position.z < 52.0 and player.global_position.z > 32.0:
		_burst_b = true
		var r := _spawn_puppet(Vector3(-60.0, 0.02, 31.5), [{"p": Vector3(60.0, 0.02, 29.5)}], 6.6, true)
		runners.append(r)
		r.shriek()
		hint("Something's tearing down Elm Street. Get off the road. Get low.", 4.5)
	if _clock > _next_shriek:
		_next_shriek = _clock + _rng.randf_range(9.0, 20.0)
		var a := _rng.randf() * TAU
		var p := player.global_position + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(38.0, 60.0)
		p.x = clampf(p.x, Town.WORLD.position.x + 2.0, Town.WORLD.end.x - 2.0)
		p.z = clampf(p.z, Town.WORLD.position.y + 2.0, Town.WORLD.end.y - 2.0)
		_distant.global_position = p + Vector3(0, 2, 0)
		_distant.pitch_scale = _rng.randf_range(0.8, 1.1)
		_distant.play()
		if _rng.randf() < 0.4:
			# Something out there found someone; the nearest of them go to look.
			get_tree().call_group("vampires", "hear_noise", p, 24.0)


func _spawn_puppet(pos: Vector3, route: Array, speed: float, run := false) -> Day03Puppet:
	var v := Day03Puppet.new()
	v.position = pos
	v.home = route[route.size() - 1]["p"] if not route.is_empty() else pos
	v.route = route
	v.speed = speed
	if run:
		v.moving_state = Vampire.State.HUNT
	add_child(v)
	v.started_hunt.connect(_on_vampire_hunt)
	return v


func _drive_runners(delta: float) -> void:
	for i in range(runners.size() - 1, -1, -1):
		var r = runners[i]
		if not is_instance_valid(r):
			runners.remove_at(i)
			continue
		var v := r as Day03Puppet
		if not v.puppet:
			runners.remove_at(i)
			continue
		# They will notice you if you're right in their way.
		var to := player.global_position - v.global_position
		to.y = 0.0
		var d := to.length()
		if not player.dead and not player.is_hidden() and (d < 4.5 or (d < 12.0 and player.flashlight_on and not player.crouching)):
			v.wake(player)
			runners.remove_at(i)
			continue
		if not v.drive(delta):
			v.queue_free()
			runners.remove_at(i)


func _tend_hidden_folk() -> void:
	for f in hidden_folk:
		var s: Survivor = f["s"]
		if s == null or not is_instance_valid(s) or s.dead or f["rescued"]:
			continue
		s.crouching = true
		s.calm(1.0)


## Followers who reach the diner steps while you're inside slip in after you.
func _bring_followers_in() -> void:
	if phase == Phase.HOLD or phase == Phase.DONE:
		return
	var door: Vector3 = diner["door"]
	var player_in := _is_inside(player)
	for f in hidden_folk:
		var s: Survivor = f["s"]
		if not f["rescued"] or f["inside"] or s == null or not is_instance_valid(s) or s.dead:
			continue
		if player_in and s.global_position.distance_to(door) < 7.0:
			_put_inside(f)
			hint("%s slips in behind you." % s.survivor_name, 2.5)


func _put_inside(f: Dictionary) -> void:
	var s: Survivor = f["s"]
	f["inside"] = true
	s.global_position = f["spot"]
	s.velocity = Vector3.ZERO
	s.set_order(Survivor.Order.HOLD)
	s.hold_point = f["spot"]
	if not s.screamed.is_connected(_on_screamed):
		s.screamed.connect(_on_screamed)


func _enter_diner() -> void:
	phase = Phase.BOARD
	for w in windows:
		(w["it"] as Interactable).enabled = true
	map_marks.clear()
	for f in hidden_folk:
		if not f["rescued"] and f["s"] != null and not f["s"].dead:
			map_marks.append(f["mark"])
	hint("Marit: \"Hammer's on the counter. Do the windows, and do them fast.\"", 5.0)
	_update_objective()


func _tick_hammer(delta: float) -> void:
	_hammer_t -= delta
	for w in windows:
		var it: Interactable = w["it"]
		if it.enabled and it.progress > w["last"] and _hammer_t <= 0.0:
			_hammer_t = 0.32
			_hammer.global_position = w["inner"] + Vector3(0, 1.0, 0)
			_hammer.pitch_scale = _rng.randf_range(1.3, 1.7)
			_hammer.play()
		w["last"] = it.progress


func _on_window_boarded(it: Interactable, w: Dictionary) -> void:
	if not it.enabled or phase != Phase.BOARD:
		return
	it.enabled = false
	_nail_planks(w)
	boarded += 1
	if boarded < windows.size():
		if boarded == windows.size() - 1 and _pending_rescues() > 0:
			hint("One left. Once it's up, Marit bars the door. Nobody else gets in.", 5.0)
		else:
			hint("Window %d of %d." % [boarded, windows.size()], 2.5)
		_update_objective()
	else:
		_start_hold()


# -------------------------------------------------------------------- hold

func _start_hold() -> void:
	phase = Phase.HOLD
	hold_left = HOLD_TIME
	noise = 0.0
	# Close the door.
	town._box_m(droot, Vector3(0.1, 2.1, 1.25), Vector3(-dd / 2.0 + 0.22, ft + 1.05, diner["dz"]), Mats.flat(Color(0.13, 0.1, 0.08), 0.9), true)
	town._box_m(droot, Vector3(0.12, 0.12, 1.6), Vector3(-dd / 2.0 + 0.32, ft + 1.1, diner["dz"]), Mats.flat(Color(0.25, 0.18, 0.1), 0.9), false, 30.0)
	# Anyone with you gets in; anyone too far out is on their own.
	var door: Vector3 = diner["door"]
	for f in hidden_folk:
		var s: Survivor = f["s"]
		if s == null or not is_instance_valid(s) or s.dead:
			continue
		if f["it"] != null:
			(f["it"] as Interactable).enabled = false
		if f["rescued"] and not f["inside"]:
			if s.global_position.distance_to(door) < PULL_IN_RANGE:
				_put_inside(f)
			else:
				GameState.survivors.erase(s.survivor_name)
				s.queue_free()
				f["s"] = null
				hint("%s was too far behind. The door is barred." % f["name"], 4.0)
	map_marks.clear()
	# The scattered patrols join the pack; nothing hunts loose tonight.
	for v in vampires():
		if not (v is Day03Puppet) or (v as Day03Puppet).puppet == false:
			v.queue_free()
	for r in runners:
		if is_instance_valid(r):
			r.queue_free()
	runners.clear()
	_pack_times.clear()
	for k in PACK_SIZE:
		_pack_times.append(2.0 + k * maxf(0.0, HOLD_TIME - 75.0) / float(PACK_SIZE - 1))
	_pack_spawned = 0
	for s in _inside_survivors():
		_add_calmer(s)
	hud.set_meter("GROUP NOISE", 0.0)
	hint("Marit bars the door. They're coming. Stay still, torch off, keep them calm (E).", 6.0)
	_update_objective()


func _inside_survivors() -> Array:
	return alive_survivors().filter(func(s): return is_instance_valid(s) and _is_inside(s))


func _add_calmer(s: Survivor) -> void:
	if calmers.has(s):
		return
	var it := add_interactable(s.global_position + Vector3(0, 0.9, 0), "E  -  calm %s (whisper)" % s.survivor_name, 1.6)
	it.enabled = false
	it.interacted.connect(_on_calm.bind(s))
	calmers[s] = it


func _on_calm(_it: Interactable, s: Survivor) -> void:
	if s.dead or phase != Phase.HOLD:
		return
	s.calm(0.6)
	hint("\"Look at me. Breathe. They can't get in.\"", 2.0)


func _on_screamed(s: Survivor) -> void:
	if phase != Phase.HOLD or not _is_inside(s):
		return
	noise = minf(1.0, noise + SCREAM_NOISE)
	hint("%s cried out!" % s.survivor_name, 2.5)
	if noise >= 1.0:
		_break_in()


func _pack_route(k: int) -> Array:
	# Windows in the order the pack meets them, walking south down Front Street.
	var order := windows.duplicate()
	order.sort_custom(func(a, b): return a["outer"].z < b["outer"].z)
	var picks: Array = [[0, 2], [1], [0, 1], [2], [1, 2]][k % 5]
	var dz: float = (diner["pos"] as Vector3).z
	var lane_x := -2.0 + _rng.randf_range(-0.6, 0.6)
	var route: Array = []
	for idx in picks:
		if idx >= order.size():
			continue
		var w: Dictionary = order[idx]
		var o: Vector3 = w["outer"]
		route.append({"p": Vector3(lane_x, 0.02, o.z - 2.0)})
		route.append({"p": Vector3(o.x, 0.02, o.z), "dwell": _rng.randf_range(3.5, 5.0), "face": w["face"]})
		route.append({"p": Vector3(lane_x, 0.02, o.z + 2.0)})
	route.append({"p": Vector3(lane_x + 1.0, 0.02, minf(dz + 58.0, Town.WORLD.end.y - 4.0))})
	return route


func _tick_hold(delta: float) -> void:
	hold_left -= delta
	var elapsed := HOLD_TIME - hold_left
	while _pack_spawned < _pack_times.size() and elapsed >= _pack_times[_pack_spawned]:
		var dz: float = (diner["pos"] as Vector3).z
		var v := _spawn_puppet(Vector3(-1.5, 0.02, dz - 45.0), _pack_route(_pack_spawned), 1.35)
		pack.append(v)
		_pack_spawned += 1

	# Noise sources.
	var src := false
	var hs := Vector2(player.velocity.x, player.velocity.z).length()
	if hs > 0.5:
		src = true
		if player.sprinting:
			noise += 0.16 * delta
		elif player.crouching:
			noise += 0.015 * delta
		else:
			noise += 0.05 * delta
	if player.flashlight_on and _near_window(player.global_position, 3.0):
		src = true
		noise += 0.06 * delta
	if not src:
		noise -= 0.025 * delta
	noise = clampf(noise, 0.0, 1.0)

	# The pack.
	for i in range(pack.size() - 1, -1, -1):
		var v = pack[i]
		if not is_instance_valid(v):
			pack.remove_at(i)
			continue
		var p := v as Day03Puppet
		if p.puppet and not p.drive(delta) and p.finished:
			p.queue_free()
			pack.remove_at(i)
			continue
		p.awareness = noise * (0.95 if p.dwelling else 0.35)

	# Somehow outside: the pack is no longer pretending.
	if not _is_inside(player):
		for v in pack:
			if is_instance_valid(v) and (v as Day03Puppet).puppet and v.global_position.distance_to(player.global_position) < 20.0:
				(v as Day03Puppet).wake(player)

	# Survivors.
	for s in calmers:
		var it: Interactable = calmers[s]
		if not is_instance_valid(s) or s.dead:
			it.enabled = false
			continue
		it.global_position = s.global_position + Vector3(0, 0.9, 0)
		it.enabled = s.panic > 0.15
		if s.panic > 0.35 and _hint_cd <= 0.0:
			_hint_cd = 4.0
			hint("%s is starting to panic. Get to them (E)." % s.survivor_name, 3.0)

	if noise >= WARN_AT and not _warned:
		_warned = true
		hint("They've stopped outside. Nobody move.", 4.0)
	elif noise < WARN_AT - 0.15:
		_warned = false
	hud.set_meter("GROUP NOISE", noise)
	_update_objective()

	if noise >= 0.999:
		_break_in()
	elif hold_left <= 0.0:
		_finish()


func _near_window(p: Vector3, r: float) -> bool:
	for w in windows:
		var q: Vector3 = w["inner"]
		if Vector2(p.x - q.x, p.z - q.z).length() < r:
			return true
	return false


func _break_in() -> void:
	phase = Phase.DONE
	hud.set_meter("GROUP NOISE", 1.0)
	# The window nearest the pack gives.
	var best: Dictionary = windows[0]
	var bd := INF
	for w in windows:
		for v in pack:
			if is_instance_valid(v):
				var d: float = (v as Node3D).global_position.distance_to(w["outer"])
				if d < bd:
					bd = d
					best = w
	for pl in best["planks"]:
		(pl as Node3D).visible = false
	_hammer.global_position = best["inner"] + Vector3(0, 1.0, 0)
	_hammer.pitch_scale = 0.6
	_hammer.volume_db = 8.0
	_hammer.play()
	for v in pack:
		if is_instance_valid(v):
			(v as Day03Puppet).shriek()
	hud.on_spotted()
	hint("Glass. Wood. Claws.", 2.0)
	get_tree().create_timer(1.4).timeout.connect(func(): fail_day("They heard you."))


func _finish() -> void:
	phase = Phase.DONE
	hud.set_meter("", 0.0)
	var names: Array[String] = []
	for s in _inside_survivors():
		names.append((s as Survivor).survivor_name)
	var count := names.size()
	for n in ["Ingrid", "Henrik"]:
		if not names.has(n):
			names.append(n)
	GameState.survivors.assign(names)
	GameState.flags["diner_survivors"] = count
	complete_day("The pack moves on. %d made it through in the diner; Ingrid and Henrik turn up an hour later." % count)
