extends DayBase
## Day 1 - Last Light: find the 3 fuses dumped around town, restart the power.
## Optional: the dead sled dogs at the kennel yard by the station (sets
## GameState.flags["saw_kennels"]).

const FUSES_NEEDED := 3
const SHRIEK_RADIUS := 40.0
const ENDING_TIME := 3.0

var fuses_found := 0
var _ending := false
var _breaker: Interactable

# Kennel yard (optional task).
var _yard := Rect2()
var _yard_mark := {}
var _yard_entered := false
var _clue: Interactable
var _kennel: Node3D


func _init() -> void:
	day_number = 1
	day_title = "LAST LIGHT"
	map_legend = "fuses dumped around here"
	subtitle = "6 February. Thirty days until the sun reaches the old hospital steps."
	briefing = """An hour after the storm closed the airport, the whole town went dark. The phones are dead, the radio is static, and somebody pulled the main fuses out of the breaker box at the power station.

Old Henrik swears he saw a stranger dumping something in the alleys between the houses. I've circled the spots on the map.

YOUR TASK
•  Find the 3 fuses (red circles on the map).
•  Fit them into the breaker box at the POWER STATION, north end of Front Street.
•  Optional: Henrik's sled dogs went quiet in the kennel yard by the station (!).

They are fast, and they are everywhere. If one gets close it will know you're there. Keep your torch low, keep your steps quiet, and if you're seen, get under a house or a truck, crouch, and stay down.

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  X spray  ·  M map"""


func setup_day() -> void:
	# Day 1 starts the game: wipe anything carried over.
	GameState.survivors.clear()
	GameState.flags.clear()
	GameState.food = 6
	GameState.fuel = 2
	GameState.ensure_defaults(day_number)

	var rng := RandomNumberGenerator.new()
	rng.seed = 30
	var picks: Array[Vector3] = town.alleys.duplicate()
	for i in range(picks.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := picks[i]
		picks[i] = picks[j]
		picks[j] = tmp
	var chosen: Array[Vector3] = []
	for p in picks:
		var ok := p.z < 55.0 and p.z > -55.0 and absf(p.x) < 58.0
		for c in chosen:
			if c.distance_to(p) < 35.0:
				ok = false
		if ok:
			chosen.append(p)
		if chosen.size() >= FUSES_NEEDED:
			break
	for p in chosen:
		var f := add_glow_pickup(p, "E  -  take the fuse")
		f.interacted.connect(_on_fuse_taken)
		var off := Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4))
		var mark := {"pos": Vector2(p.x, p.z) + off, "radius": 9.0, "label": "?"}
		map_marks.append(mark)
		f.set_meta("mark", mark)

	var station: Dictionary = town.landmarks["POWER STATION"]
	_breaker = add_interactable(station["breaker"], "E  -  fit the fuses into the breaker box", 1.8)
	_breaker.interacted.connect(_on_goal_used)

	_build_kennels()


func after_setup() -> void:
	_update_objective()


func day_process(_delta: float) -> void:
	if not _yard_entered and _yard.size.x > 0.0:
		var p := Vector2(player.global_position.x, player.global_position.z)
		if _yard.grow(0.5).has_point(p):
			_yard_entered = true
			hint("Henrik's dogs. All of them, still on their chains.", 4.0)


func _update_objective() -> void:
	if fuses_found < FUSES_NEEDED:
		objective("Find the fuses dumped around town (%d/%d)" % [fuses_found, FUSES_NEEDED])
	else:
		objective("Get to the power station at the north end of Front Street")


func _on_fuse_taken(source: Interactable) -> void:
	fuses_found += 1
	if source.has_meta("mark"):
		map_marks.erase(source.get_meta("mark"))
	source.queue_free()
	hint("Fuse %d of %d" % [fuses_found, FUSES_NEEDED], 2.5)
	_update_objective()


# ------------------------------------------------------------ the ending

func _on_goal_used(_source: Interactable) -> void:
	if _ending:
		return
	if fuses_found < FUSES_NEEDED:
		hint("The breaker box needs %d fuses. You have %d." % [FUSES_NEEDED, fuses_found], 3.0)
		return
	_ending = true
	_breaker.enabled = false
	objective("The power is back")
	hint("The breakers bite. Somewhere inside, the generator turns over.", ENDING_TIME)
	_power_on()
	_rouse_vampires()
	get_tree().create_timer(ENDING_TIME).timeout.connect(_finish)


func _finish() -> void:
	if day_over or player.dead:
		return
	GameState.flags["day1_done"] = true
	complete_day("The generator coughs to life. 29 days until the sun returns.")


func _power_on() -> void:
	var warm := Color(1.0, 0.85, 0.6)
	var lamp := Color(1.0, 0.6, 0.25)
	var lights: Array[OmniLight3D] = [
		add_light(Vector3(0, 8, -60), warm, 0.0, 30.0),
		add_light(Vector3(-8, 6.2, -63.8), warm, 0.0, 12.0),
		add_light(Vector3(9, 6.2, -63.8), warm, 0.0, 12.0),
		# Front Street's last lamp before the station.
		add_light(Vector3(5.8, 5.2, -54), lamp, 0.0, 13.0),
	]
	var targets := [3.0, 1.6, 1.6, 1.6]
	var glow := Mats.glow(warm, 2.5)
	for p in [Vector3(-8, 6.5, -64.7), Vector3(9, 6.5, -64.7)]:
		add_box(Vector3(0.8, 0.12, 0.6), p, glow, false)
	add_box(Vector3(0.4, 0.06, 0.25), Vector3(5.8, 5.31, -54), Mats.glow(lamp, 2.0), false)
	# Stutter on one after another, then hold.
	for i in lights.size():
		var l := lights[i]
		var e: float = targets[i]
		var tw := create_tween()
		tw.tween_interval(0.25 * i)
		tw.tween_property(l, "light_energy", e, 0.08)
		tw.tween_property(l, "light_energy", e * 0.1, 0.1)
		tw.tween_property(l, "light_energy", e * 0.8, 0.12)
		tw.tween_property(l, "light_energy", e * 0.3, 0.15)
		tw.tween_property(l, "light_energy", e, 0.4)

	var hum := AudioStreamPlayer3D.new()
	var stream := Sfx.get_stream("day01_generator")
	if stream is AudioStreamWAV:
		var w := stream as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	hum.stream = stream
	hum.unit_size = 14.0
	hum.max_distance = 90.0
	hum.volume_db = -30.0
	hum.position = Vector3(0, 2.0, -67)
	add_child(hum)
	hum.play()
	create_tween().tween_property(hum, "volume_db", 2.0, 1.5)


## Every vampire stops dead (so the last seconds are safe); the ones near the
## station shriek and turn toward the light.
func _rouse_vampires() -> void:
	var station := Vector3(0, 0, -64)
	var shriek := Sfx.get_stream("shriek")
	for n in vampires():
		var v := n as Vampire
		v.set_physics_process(false)
		v.velocity = Vector3.ZERO
		if v.global_position.distance_to(station) > SHRIEK_RADIUS:
			continue
		var d := station - v.global_position
		var yaw := atan2(-d.x, -d.z)
		var from := v.rotation.y
		var delay := randf_range(0.1, 0.9)
		var tw := v.create_tween()
		tw.tween_interval(delay)
		tw.tween_method(func(t: float): v.rotation.y = lerp_angle(from, yaw, t), 0.0, 1.0, 0.35)
		var voice := AudioStreamPlayer3D.new()
		voice.stream = shriek
		voice.volume_db = 8.0
		voice.unit_size = 10.0
		voice.pitch_scale = randf_range(0.85, 1.1)
		voice.position = Vector3(0, 1.6, 0)
		v.add_child(voice)
		get_tree().create_timer(delay).timeout.connect(voice.play)


# -------------------------------------------------------- the kennel yard

## Nearest free 10 x 8 m lot to the station door.
func _find_yard_rect() -> Rect2:
	var size := Vector2(10, 8)
	var door: Vector3 = town.landmarks["POWER STATION"]["door"]
	var best := Rect2()
	var best_d := INF
	var x := 22.0
	while x <= 54.0:
		var z := -88.0
		while z <= -44.0:
			var r := Rect2(Vector2(x, z), size)
			if town._fits(r, 1.0):
				var d := r.get_center().distance_to(Vector2(door.x, door.z))
				if d < best_d:
					best_d = d
					best = r
			z += 1.0
		x += 1.0
	return best


func _kbox(size: Vector3, pos: Vector3, mat: Material, collide := false, parent: Node = null) -> Node3D:
	var b := add_box(size, pos, mat, collide, parent if parent else _kennel)
	for c in b.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visibility_range_end = 60.0
	return b


func _build_kennels() -> void:
	_yard = _find_yard_rect()
	if _yard.size.x <= 0.0:
		push_warning("Day 1: no room for the kennel yard")
		return
	town._taken.append(_yard)
	_kennel = Node3D.new()
	_kennel.name = "KennelYard"
	add_child(_kennel)
	var r := _yard
	var c := r.get_center()
	var wood := Mats.flat(Color(0.2, 0.15, 0.1), 0.95)
	var dark_wood := Mats.flat(Color(0.13, 0.1, 0.07), 0.95)
	var snow := Mats.snow()

	# Low fence with a gate gap on the west side (toward the station).
	var fh := 0.9
	var gap_z := c.y
	var sides := [
		[Vector2(r.position.x, r.position.y), Vector2(r.end.x, r.position.y)],
		[Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y)],
		[Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y)],
		[Vector2(r.position.x, r.position.y), Vector2(r.position.x, gap_z - 1.4)],
		[Vector2(r.position.x, gap_z + 1.4), Vector2(r.position.x, r.end.y)],
	]
	for s in sides:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var mid := (a + b) / 2.0
		var length := a.distance_to(b)
		var along_x := absf(b.x - a.x) > absf(b.y - a.y)
		var rail := Vector3(length, 0.12, 0.08) if along_x else Vector3(0.08, 0.12, length)
		# Invisible solid body for the whole fence height, two visible rails.
		var body := _kbox(Vector3(rail.x, fh, rail.z), Vector3(mid.x, fh / 2.0, mid.y), wood, true)
		for ch in body.get_children():
			if ch is MeshInstance3D:
				ch.visible = false
		_kbox(rail, Vector3(mid.x, 0.35, mid.y), wood)
		_kbox(rail, Vector3(mid.x, 0.8, mid.y), wood)
		var n := maxi(1, int(length / 2.0))
		for i in n + 1:
			var p := a.lerp(b, float(i) / n)
			_kbox(Vector3(0.14, fh + 0.15, 0.14), Vector3(p.x, (fh + 0.15) / 2.0, p.y), dark_wood)

	# Three dog houses along the east fence, each dog at the end of its chain.
	var dog_mat := Mats.flat(Color(0.05, 0.045, 0.045), 0.95)
	var chain_mat := Mats.flat(Color(0.3, 0.3, 0.32), 0.4, 0.8)
	var tex := [town._make_blood_texture(11, false), town._make_blood_texture(12, true)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 3:
		var house := Vector3(r.end.x - 1.1, 0, r.position.y + r.size.y * (0.2 + 0.3 * i))
		_kbox(Vector3(1.0, 0.8, 1.1), house + Vector3(0, 0.4, 0), dark_wood, true)
		_kbox(Vector3(1.2, 0.1, 1.3), house + Vector3(0, 0.85, 0), wood)
		_kbox(Vector3(1.1, 0.08, 1.2), house + Vector3(0, 0.94, 0), snow)
		_kbox(Vector3(0.02, 0.45, 0.4), house + Vector3(-0.51, 0.28, 0), Mats.flat(Color(0.01, 0.01, 0.01)))
		var dog := Node3D.new()
		dog.position = house + Vector3(-rng.randf_range(1.6, 2.4), 0, rng.randf_range(-0.6, 0.6))
		dog.rotation.y = rng.randf_range(0, TAU)
		_kennel.add_child(dog)
		_kbox(Vector3(0.85, 0.28, 0.36), Vector3(0, 0.14, 0), dog_mat, false, dog)
		_kbox(Vector3(0.26, 0.2, 0.22), Vector3(0.52, 0.1, 0.06), dog_mat, false, dog)
		_kbox(Vector3(0.3, 0.06, 0.06), Vector3(-0.55, 0.04, -0.04), dog_mat, false, dog)
		town._wire(_kennel, house + Vector3(-0.6, 0.12, 0), dog.position + Vector3(0, 0.12, 0), chain_mat)
		var dc := Decal.new()
		var idx := 1 if i == 1 else 0
		dc.texture_albedo = tex[idx]
		dc.size = Vector3(2.2, 2.0, 2.2 * (0.45 if idx == 1 else 1.0))
		dc.position = dog.position + Vector3(0, 0.5, 0)
		dc.rotation.y = rng.randf() * TAU
		dc.albedo_mix = 0.95
		dc.distance_fade_enabled = true
		dc.distance_fade_begin = 40.0
		dc.distance_fade_length = 10.0
		_kennel.add_child(dc)

	# The clue: a torn work glove by the gate, boot prints leading off.
	var glove_pos := Vector3(r.position.x + 1.6, 0.0, gap_z + 0.8)
	var glove := Node3D.new()
	glove.position = glove_pos
	glove.rotation.y = 0.6
	_kennel.add_child(glove)
	var leather := Mats.flat(Color(0.42, 0.34, 0.22), 0.9)
	_kbox(Vector3(0.24, 0.05, 0.13), Vector3(0, 0.03, 0), leather, false, glove)
	_kbox(Vector3(0.1, 0.04, 0.03), Vector3(0.15, 0.03, 0.04), leather, false, glove)
	var ink := Mats.flat(Color(0.3, 0.02, 0.02), 0.8)
	_kbox(Vector3(0.1, 0.01, 0.015), Vector3(-0.06, 0.06, 0), ink, false, glove).rotation.y = 0.8
	_kbox(Vector3(0.1, 0.01, 0.015), Vector3(-0.06, 0.06, 0), ink, false, glove).rotation.y = -0.8
	_kbox(Vector3(0.015, 0.01, 0.1), Vector3(-0.06, 0.06, 0), ink, false, glove)
	_clue = add_interactable(glove_pos + Vector3(0, 0.4, 0), "E  -  look at the torn glove", 1.6)
	_clue.interacted.connect(_on_clue)

	var gas: Vector3 = town.landmarks["GAS"]["pos"]
	var start := Vector3(r.position.x - 0.5, 0, gap_z)
	var to_gas := gas - start
	to_gas.y = 0.0
	var trail_len := minf(14.0, to_gas.length() - 6.0)
	if trail_len > 3.0:
		var dir := to_gas.normalized()
		var prints := Decal.new()
		prints.texture_albedo = _make_prints_texture()
		prints.size = Vector3(0.9, 2.0, trail_len)
		prints.position = start + dir * (trail_len / 2.0) + Vector3(0, 0.5, 0)
		prints.rotation.y = atan2(dir.x, dir.z)
		prints.albedo_mix = 0.8
		prints.distance_fade_enabled = true
		prints.distance_fade_begin = 35.0
		prints.distance_fade_length = 10.0
		_kennel.add_child(prints)

	_yard_mark = {"pos": c, "radius": 6.0, "label": "!"}
	map_marks.append(_yard_mark)


## Boot prints in a narrow strip (long axis = texture V).
func _make_prints_texture() -> ImageTexture:
	var w := 32
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var col := Color(0.06, 0.07, 0.1, 0.75)
	var y := 8
	var left := true
	while y < h - 8:
		var cx := 10 if left else 22
		for py in range(y - 7, y + 8):
			for px in range(cx - 4, cx + 5):
				var dx := (px - cx) / 4.0
				var dy := (py - y) / 7.0
				if dx * dx + dy * dy <= 1.0:
					img.set_pixel(px, py, col)
		y += 19
		left = not left
	return ImageTexture.create_from_image(img)


func _on_clue(_source: Interactable) -> void:
	if GameState.flags.get("saw_kennels", false):
		return
	GameState.flags["saw_kennels"] = true
	_clue.enabled = false
	map_marks.erase(_yard_mark)
	hint("Journal: a torn work glove, a mark burned into the cuff. Boot prints head for the gas station.", 7.0)
