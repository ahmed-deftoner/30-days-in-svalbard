extends Node3D
class_name Blaze
## Big fires: flames, smoke plumes, embers, a breathing FireLight, crackle and
## roar. Reusable (Day 14 house fires; Days 27-28 "Burn It Down" / "Ash").
##
##   Blaze.house(info)                 a whole town house on fire (Town.buildings info);
##                                     flames out of the front windows and door, the
##                                     roof ridge, a tall smoke plume, embers, one light.
##   var b := Blaze.new(); parent.add_child(b); b.position = ...
##   b.add_flames(local_pos, size)     any extra fire (a burning truck, a doorway)
##   b.add_plume(local_pos, width)     smoke column (visual only)
##   b.add_embers(local_pos, size)     rising sparks
##   b.add_light(local_pos, energy, range, shadow)
##   b.add_sound(local_pos)            crackle + low roar
##   b.extinguish()                    fade out and free
##
## Gameplay ("firelight exposes you"): every Blaze has a glare_radius around its
## own position (flat, XZ). While the player stands inside one, is not in smoke
## (SmokeZone) and not hidden, vampires with a clear line of sight within
## GLARE_SIGHT metres notice them as if their torch were on, through the public
## Vampire API (awareness, hear_noise). Blaze.player_lit() reports it for the HUD.
## Smoke beats fire: inside a SmokeZone you are never lit.
##
## Performance: one light per house (shadows only where asked), ~6-9 particle
## emitters per house, a FogVolume plume. Keep it to a handful of houses.

const GLARE_SIGHT := 30.0       # metres a vampire can pick you out in firelight
const GLARE_RATE := 0.5         # awareness gain relative to plain sight with a torch
const TICK := 0.1

## Firelight exposure radius around this node (0 = no glare).
var glare_radius := 0.0
## Where the light comes from (local points). Firelight only exposes you if one
## of them has a clear line to you; empty = the node itself. Walls cast shade.
var glare_points: Array[Vector3] = []

static var _all: Array = []
static var _lit := false
var _tick := 0.0
var _search_ping := {}
var _lights: Array[FireLight] = []
var _sounds: Array[AudioStreamPlayer3D] = []


# ------------------------------------------------------------ static API

## True while the player is standing in firelight (updated 10x a second).
static func player_lit() -> bool:
	return _lit


## True if a point is inside any active Blaze's glare.
static func glare_at(pos: Vector3) -> bool:
	for b in _all:
		var bz := b as Blaze
		if bz == null or not is_instance_valid(bz) or bz.glare_radius <= 0.0:
			continue
		var c := bz.global_position
		if Vector2(pos.x - c.x, pos.z - c.z).length() >= bz.glare_radius:
			continue
		if bz.glare_points.is_empty():
			return true
		var space := bz.get_world_3d().direct_space_state
		for lp in bz.glare_points:
			var q := PhysicsRayQueryParameters3D.create(bz.to_global(lp), pos + Vector3.UP * 1.2, 1)
			if space.intersect_ray(q).is_empty():
				return true
	return false


## A whole house burning. `info` is a Town building dictionary (root, d, w, h,
## dz, store). The Blaze is parented to the house root, in its local frame
## (facade faces -X). light/shadow: whether this fire gets a FireLight and
## whether that light casts shadows (keep shadows to one or two fires).
static func house(info: Dictionary, light := true, shadow := false, intensity := 1.0) -> Blaze:
	var root: Node3D = info["root"]
	var d: float = info["d"]
	var w: float = info["w"]
	var h: float = info["h"]
	var dz: float = info.get("dz", 0.0)
	var store: String = info.get("store", "")
	var fy := Town.FLOOR_Y
	var fx := -d / 2.0 - (0.25 if store != "" else 0.0)
	var b := Blaze.new()
	b.name = "Blaze"
	root.add_child(b)
	b.glare_radius = maxf(d, w) / 2.0 + 8.0

	# Flames licking out of the front windows (same layout as Town._house).
	var rows := [fy + 1.45]
	if h > 4.6:
		rows.append(fy + 3.6)
	var count := maxi(1, int(w / 2.8))
	for y in rows:
		for i in count:
			var wz := -w / 2.0 + (i + 0.5) * w / count
			if y < fy + 2.0 and absf(wz - dz) < 1.3:
				continue
			b.add_flames(Vector3(fx - 0.25, y + 0.1, wz), Vector3(0.2, 0.5, 0.7), int(16 * intensity), 1.0, Vector3(-0.45, 1.0, 0.0))
	# The front door is a sheet of fire.
	b.add_flames(Vector3(fx - 0.3, fy + 1.1, dz), Vector3(0.2, 1.4, 0.9), int(22 * intensity), 1.15, Vector3(-0.35, 1.0, 0.0))
	# Through the roof, along the ridge.
	var top := fy + h + (0.9 if store == "" else 0.3)
	b.add_flames(Vector3(0.0, top, 0.0), Vector3(d * 0.55, 0.8, w * 0.7), int(54 * intensity), 2.1, Vector3.UP)
	# Back eaves.
	b.add_flames(Vector3(d / 2.0 + 0.2, fy + h - 0.25, 0.0), Vector3(0.3, 0.4, w * 0.8), int(18 * intensity), 1.2, Vector3(0.4, 1.0, 0.0))
	b.add_embers(Vector3(0.0, top + 0.5, 0.0), Vector3(d * 0.6, 1.0, w * 0.6), int(36 * intensity))
	b.add_plume(Vector3(0.0, top + 1.6, 0.0), maxf(d, w) * 0.5)
	if light:
		b.add_light(Vector3(fx - 3.0, fy + 2.4, dz * 0.5), 3.4 * intensity, 20.0, shadow)
	b.glare_points = [Vector3(fx - 3.0, fy + 2.4, dz * 0.5), Vector3(0.0, top + 0.8, 0.0)]
	b.add_sound(Vector3(fx, fy + 1.5, 0.0))
	return b


# ------------------------------------------------------------ building blocks

## Flames from a box of the given size (local position, local "up" direction).
func add_flames(local_pos: Vector3, size: Vector3, amount := 24, flame_scale := 1.0, dir := Vector3.UP) -> GPUParticles3D:
	var p := Blaze.make_flames(size, maxi(4, amount), flame_scale, dir)
	p.position = local_pos
	add_child(p)
	return p


func add_plume(local_pos: Vector3, width := 4.0) -> void:
	var p := Blaze.make_plume(width)
	p.position = local_pos
	add_child(p)
	# A lit volume above the fire, so the glow climbs into the smoke.
	var fog := FogVolume.new()
	fog.size = Vector3(width * 1.6, 9.0, width * 1.6)
	fog.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	var fm := FogMaterial.new()
	fm.density = 0.35
	fm.albedo = Color(0.32, 0.3, 0.28)
	fm.height_falloff = 0.15
	fog.material = fm
	fog.position = local_pos + Vector3(0, 3.5, 0)
	add_child(fog)


func add_embers(local_pos: Vector3, size: Vector3, amount := 30) -> GPUParticles3D:
	var p := Blaze.make_embers(size, maxi(4, amount))
	p.position = local_pos
	add_child(p)
	return p


func add_light(local_pos: Vector3, energy := 3.0, light_range := 16.0, shadow := false) -> FireLight:
	var l := FireLight.new()
	l.light_color = Color(1.0, 0.5, 0.18)
	l.base_energy = energy
	l.omni_range = light_range
	l.omni_attenuation = 1.4
	l.light_volumetric_fog_energy = 1.2
	l.shadow_enabled = shadow
	l.position = local_pos
	add_child(l)
	_lights.append(l)
	return l


func add_sound(local_pos: Vector3, volume_db := 0.0) -> void:
	for pair in [["fire_crackle", 6.0, 40.0, 1.0], ["fire_roar", 9.0, 55.0, 0.0]]:
		var snd := AudioStreamPlayer3D.new()
		snd.stream = Blaze.looped(pair[0])
		snd.unit_size = pair[1]
		snd.max_distance = pair[2]
		snd.volume_db = volume_db + pair[3]
		snd.pitch_scale = randf_range(0.85, 1.05)
		snd.autoplay = true
		snd.position = local_pos
		add_child(snd)
		_sounds.append(snd)


## Burn down: flames and light fade over `seconds`, then the node is freed.
func extinguish(seconds := 4.0) -> void:
	glare_radius = 0.0
	for c in find_children("*", "GPUParticles3D", true, false):
		(c as GPUParticles3D).emitting = false
	var t := create_tween().set_parallel(true)
	for l in _lights:
		t.tween_property(l, "base_energy", 0.0, seconds)
	for s in _sounds:
		t.tween_property(s, "volume_db", -40.0, seconds)
	t.chain().tween_callback(queue_free)


# ------------------------------------------------------------ particle recipes
# Flames: soft round sprites, alpha-blended (not additive) with an HDR tint, so
# overlapping flames stay orange and glow a little instead of blowing out white.

static func make_flames(size: Vector3, amount := 24, flame_scale := 1.0, dir := Vector3.UP) -> GPUParticles3D:
	var flames := GPUParticles3D.new()
	flames.amount = amount
	flames.lifetime = 0.8
	flames.randomness = 0.3
	flames.visibility_aabb = AABB(-size / 2.0 - Vector3(2, 1, 2), size + Vector3(4, 6, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = size / 2.0
	pm.direction = dir.normalized()
	pm.spread = 14.0
	pm.initial_velocity_min = 0.5 * flame_scale
	pm.initial_velocity_max = 1.2 * flame_scale
	pm.gravity = Vector3(0, 0.9, 0)
	pm.scale_min = 0.7
	pm.scale_max = 1.25
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 1.6
	pm.color_ramp = Blaze.ramp([0.0, 0.08, 0.4, 1.0], [Color(1.0, 0.68, 0.28, 0.0), Color(1.0, 0.62, 0.22, 0.8), Color(0.9, 0.3, 0.06, 0.6), Color(0.25, 0.06, 0.03, 0.0)])
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.55))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1, 0.15))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	flames.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.5, 0.85) * flame_scale
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	fm.albedo_color = Color(1.45, 1.3, 1.2)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.vertex_color_use_as_albedo = true
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_texture = Town._soft_dot()
	q.material = fm
	flames.draw_pass_1 = q
	return flames


## A tall dark column of smoke rising and leaning with the wind.
static func make_plume(width := 4.0, amount := 22) -> GPUParticles3D:
	var smoke := GPUParticles3D.new()
	smoke.amount = amount
	smoke.lifetime = 9.0
	smoke.preprocess = 9.0
	smoke.visibility_aabb = AABB(Vector3(-25, -3, -25), Vector3(50, 45, 50))
	var sp := ParticleProcessMaterial.new()
	sp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sp.emission_box_extents = Vector3(width * 0.4, 0.5, width * 0.4)
	sp.direction = Vector3(0, 1, 0)
	sp.spread = 10.0
	sp.initial_velocity_min = 1.4
	sp.initial_velocity_max = 2.4
	sp.gravity = Vector3(0.45, 0.15, 0.1)
	sp.damping_min = 0.05
	sp.damping_max = 0.15
	sp.scale_min = width * 0.7
	sp.scale_max = width * 1.2
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(1, 1.6))
	var sct := CurveTexture.new()
	sct.curve = sc
	sp.scale_curve = sct
	sp.color_ramp = Blaze.ramp([0.0, 0.08, 0.35, 1.0], [Color(0.2, 0.09, 0.04, 0.0), Color(0.16, 0.08, 0.04, 0.6), Color(0.06, 0.055, 0.05, 0.55), Color(0.04, 0.04, 0.045, 0.0)])
	smoke.process_material = sp
	var sq := QuadMesh.new()
	sq.size = Vector2(1.0, 1.0)
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = Town._soft_dot()
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sq.material = sm
	smoke.draw_pass_1 = sq
	return smoke


## Sparks drifting up and away.
static func make_embers(size: Vector3, amount := 30, rise := 1.0) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = amount
	e.lifetime = 3.2
	e.randomness = 0.5
	e.visibility_aabb = AABB(Vector3(-12, -2, -12), Vector3(24, 24, 24))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = size / 2.0
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 35.0
	pm.initial_velocity_min = 1.0 * rise
	pm.initial_velocity_max = 3.2 * rise
	pm.gravity = Vector3(0.5, 0.4 * rise, 0.2)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.6
	pm.turbulence_noise_scale = 2.5
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.color_ramp = Blaze.ramp([0.0, 0.6, 1.0], [Color(0.95, 0.55, 0.15, 1.0), Color(0.85, 0.25, 0.05, 0.9), Color(0.4, 0.05, 0.0, 0.0)])
	e.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = Town._soft_dot()
	q.material = m
	e.draw_pass_1 = q
	return e


## Colour-over-life ramp from explicit offsets and colours. (Building a Gradient
## with add_point() and then set_color(1, ...) recolours the middle point, not
## the end, and leaves the default white end stop: that is what turns fire white.)
static func ramp(offsets: Array, colors: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	var gt := GradientTexture1D.new()
	gt.gradient = g
	return gt


static var _loops := {}

## A looping copy of a sound from audio/ (cached).
static func looped(sound: String) -> AudioStreamWAV:
	if not _loops.has(sound):
		var st := (Sfx.get_stream(sound) as AudioStreamWAV).duplicate() as AudioStreamWAV
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_begin = 0
		st.loop_end = int(st.get_length() * st.mix_rate)
		_loops[sound] = st
	return _loops[sound]


# ------------------------------------------------------------ firelight exposure

func _enter_tree() -> void:
	_all.append(self)


func _exit_tree() -> void:
	_all.erase(self)
	if _all.is_empty():
		_lit = false


func _physics_process(delta: float) -> void:
	# One Blaze (the first registered) runs the exposure check for all of them.
	if _all.is_empty() or _all[0] != self:
		return
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	var p := get_tree().get_first_node_in_group("player") as Player
	if p == null or p.dead or p.frozen:
		_lit = false
		return
	_lit = not p.is_hidden() and not SmokeZone.in_smoke(p) and Blaze.glare_at(p.global_position)
	if _lit:
		_expose(p, TICK)


## Vampires that can see the player in firelight become aware of them as if
## the torch were on, then search or hunt through their public API.
func _expose(p: Player, dt: float) -> void:
	var space := get_world_3d().direct_space_state
	var aim := p.eye_position()
	var now := Time.get_ticks_msec()
	for node in get_tree().get_nodes_in_group("vampires"):
		var v := node as Vampire
		if v == null or v.state == Vampire.State.HUNT:
			continue
		var eye := v.global_position + Vector3.UP * 1.75
		var to_p := aim - eye
		var dist := to_p.length()
		if dist > GLARE_SIGHT:
			continue
		if dist > 2.5 and (-v.global_transform.basis.z).angle_to(to_p.normalized()) > deg_to_rad(Vampire.FOV_DEG * 0.5):
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, aim, 1 | 2 | 8)
		q.exclude = [v.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit["collider"] != p:
			continue
		var rate := lerpf(6.0, 0.8, clampf(dist / 25.0, 0.0, 1.0)) * GLARE_RATE
		v.awareness = minf(1.0, v.awareness + rate * dt)
		v.last_known = p.global_position
		if v.awareness >= 1.0:
			# "Heard right beside it" makes it hunt whoever stands at that spot.
			v.hear_noise(p.global_position, dist * 2.0 + 1.0)
		elif v.awareness > 0.3:
			var last: int = _search_ping.get(v.get_instance_id(), 0)
			if v.state == Vampire.State.PATROL or v.state == Vampire.State.SUSPICIOUS or now - last > 1000:
				_search_ping[v.get_instance_id()] = now
				v.hear_noise(p.global_position, dist + 0.5)
