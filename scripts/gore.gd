extends RefCounted
class_name Gore
## Grim effects shared by every day. All textures are procedural and cached.
##
##   Gore.splat(parent, pos, size, yaw)            blood on the ground
##   Gore.pool(parent, pos, size, grow_time)       a pool that spreads out
##   Gore.spray(parent, pos, dir, length)          an arc of droplets along dir
##   Gore.wall(parent, pos, normal, size, kind)    hand / smear / claw on a wall
##   Gore.burst(parent, pos, dir, strength)        droplets flying + splats
##   Gore.scatter_grim(town, parent, seed, n, avoid)  random grim set dressing
##
## `parent` should sit at the world origin (the day or the town), so the
## positions given are world positions.

const BLOOD := Color(0.36, 0.01, 0.02)
## Wall blood is brighter: it is lit side-on and sits on dark siding.
const WALL_BLOOD := Color(0.45, 0.02, 0.03)
const DARK := Color(0.05, 0.035, 0.03)

static var _tex := {}


## Cached procedural texture. kind: splat, pool, spray, drag, hand, smear, claw.
static func tex(kind: String, variant := 0) -> Texture2D:
	var key := "%s_%d" % [kind, variant]
	if not _tex.has(key):
		_tex[key] = _make(kind, variant)
	return _tex[key]


# ----------------------------------------------------------------- decals

static func ground(parent: Node, pos: Vector3, size: Vector2, t: Texture2D, yaw := 0.0, tint := Color.WHITE) -> Decal:
	var dc := Decal.new()
	dc.texture_albedo = t
	dc.size = Vector3(size.x, 2.0, size.y)
	dc.position = Vector3(pos.x, pos.y + 0.5, pos.z)
	dc.rotation.y = yaw
	dc.albedo_mix = 0.95
	dc.modulate = tint
	dc.cull_mask = 1
	parent.add_child(dc)
	return dc


## yaw < 0 picks a random turn.
static func splat(parent: Node, pos: Vector3, size := 2.0, yaw := -1.0) -> Decal:
	return ground(parent, pos, Vector2(size, size), tex("splat", randi() % 4), yaw if yaw >= 0.0 else randf() * TAU)


## A pool that spreads out over `grow_time` seconds (0 = full size at once).
static func pool(parent: Node, pos: Vector3, size := 2.4, grow_time := 6.0) -> Decal:
	var dc := ground(parent, pos, Vector2(size, size), tex("pool", randi() % 2), randf() * TAU)
	if grow_time > 0.0 and dc.is_inside_tree():
		dc.size = Vector3(size * 0.15, 2.0, size * 0.15)
		var tw := dc.create_tween()
		tw.tween_property(dc, "size", Vector3(size, 2.0, size), grow_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return dc


## Droplets thrown along `dir` (flattened), starting at pos.
static func spray(parent: Node, pos: Vector3, dir: Vector3, length := 3.0) -> Decal:
	var d := Vector3(dir.x, 0.0, dir.z)
	if d.length() < 0.01:
		d = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	d = d.normalized()
	var yaw := atan2(-d.z, d.x)
	return ground(parent, pos + d * length * 0.5, Vector2(length, length * 0.55), tex("spray", randi() % 3), yaw)


## Decal on a vertical wall. `normal` points out of the wall; the texture's top
## is up. kind: hand, smear, claw, splat.
static func wall(parent: Node, pos: Vector3, normal: Vector3, size: Vector2, kind := "smear", roll := 0.0, tint := Color.WHITE) -> Decal:
	var n := Vector3(normal.x, 0.0, normal.z).normalized()
	var z := Vector3.DOWN
	var x := n.cross(z).normalized()
	var b := Basis(x, n, z)
	if roll != 0.0:
		b = b.rotated(n, roll)
	var dc := Decal.new()
	dc.texture_albedo = tex(kind, randi() % 3)
	dc.size = Vector3(size.x, 0.7, size.y)
	dc.transform = Transform3D(b, pos)
	dc.albedo_mix = 0.95
	dc.modulate = tint
	dc.upper_fade = 0.05
	dc.lower_fade = 0.05
	dc.cull_mask = 1
	parent.add_child(dc)
	return dc


# ----------------------------------------------------------------- bursts

static var _drop_mat: StandardMaterial3D

## Droplets flying out of pos (mostly along dir), then splats on the snow.
static func burst(parent: Node, pos: Vector3, dir := Vector3.ZERO, strength := 1.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.amount = int(30 * strength) + 10
	p.lifetime = 1.1
	p.explosiveness = 0.92
	p.visibility_aabb = AABB(Vector3(-4, -3, -4), Vector3(8, 6, 8))
	var pm := ParticleProcessMaterial.new()
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.UP
	pm.direction = (d + Vector3.UP * 0.6).normalized()
	pm.spread = 38.0
	pm.initial_velocity_min = 1.5 * strength
	pm.initial_velocity_max = 4.5 * strength
	pm.gravity = Vector3(0, -14, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	p.process_material = pm
	var sm := SphereMesh.new()
	sm.radius = 0.025
	sm.height = 0.05
	sm.radial_segments = 6
	sm.rings = 3
	if _drop_mat == null:
		_drop_mat = StandardMaterial3D.new()
		_drop_mat.albedo_color = Color(0.32, 0.0, 0.015)
		_drop_mat.roughness = 0.35
		_drop_mat.metallic_specular = 0.3
	sm.material = _drop_mat
	p.draw_pass_1 = sm
	p.material_override = _drop_mat
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	# Where it lands: the first floor below (snow, a porch, an attic floor).
	var ground_pos := Vector3(pos.x, 0.0, pos.z)
	var w3d := (parent as Node3D).get_world_3d() if parent is Node3D else null
	if w3d:
		var q := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.DOWN * 6.0, 1)
		var hit := w3d.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			ground_pos.y = (hit["position"] as Vector3).y
	var tree := parent.get_tree()
	tree.create_timer(0.3).timeout.connect(func():
		if not is_instance_valid(parent):
			return
		splat(parent, ground_pos + Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3)), randf_range(0.8, 1.4) * strength)
		if dir.length() > 0.01:
			spray(parent, ground_pos, dir, randf_range(1.6, 3.0) * strength))


# ------------------------------------------------------------- dressing

## Random grim set dressing around `town`: handprints and claw marks on doors,
## smears down walls, drag trails into crawlspaces, dropped torches still on,
## lost boots and hats, and spray-and-pool "feeding sites". Call from a day's
## setup (before the navmesh bake; nothing here collides).
static func scatter_grim(town: Town, parent: Node, seed_value: int, count: int, avoid: Array) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	var houses: Array = town.buildings.filter(func(b): return (b as Dictionary).has("d") and (b["root"] as Node3D).is_inside_tree())
	if houses.is_empty():
		return
	var torches := 0
	for i in count:
		var roll := r.randf()
		var b: Dictionary = houses[r.randi() % houses.size()]
		if _near_any(b["pos"], avoid, 6.0):
			continue
		if roll < 0.22:
			_door_marks(parent, b, r)
		elif roll < 0.40:
			_wall_smear(parent, b, r)
		elif roll < 0.58:
			_drag_trail(parent, b, r)
		elif roll < 0.70 and torches < 3:
			var p := town._random_spot(r, avoid, 1.5, true)
			if p != Vector3.INF:
				_dropped_torch(parent, p, r)
				torches += 1
		elif roll < 0.85:
			var p := town._random_spot(r, avoid, 1.5, true)
			if p != Vector3.INF:
				_belongings(parent, p, r)
		else:
			var p := town._random_spot(r, avoid, 2.0, true)
			if p != Vector3.INF:
				_feeding_site(parent, p, r)


static func _near_any(p: Vector3, pts: Array, dist: float) -> bool:
	for a in pts:
		var v: Vector3 = a
		if Vector2(p.x - v.x, p.z - v.z).length() < dist:
			return true
	return false


## World position and outward normal of a point on a house wall.
## side: 0 front (door side, -X), 1 back (+X), 2 / 3 the long sides (-Z / +Z).
## `along` is -0.5..0.5 of the wall's length, `y` is world height.
static func _wall_point(b: Dictionary, side: int, along: float, y: float, out := 0.0) -> Array:
	var root: Node3D = b["root"]
	var d: float = b["d"]
	var w: float = b["w"]
	var front := -d / 2.0 - (0.25 if String(b.get("store", "")) != "" else 0.0)
	var local: Vector3
	var n: Vector3
	match side:
		0:
			local = Vector3(front - out, y, along * w)
			n = Vector3(-1, 0, 0)
		1:
			local = Vector3(d / 2.0 + out, y, along * w)
			n = Vector3(1, 0, 0)
		2:
			local = Vector3(along * d, y, -w / 2.0 - out)
			n = Vector3(0, 0, -1)
		_:
			local = Vector3(along * d, y, w / 2.0 + out)
			n = Vector3(0, 0, 1)
	return [root.to_global(local), (root.global_transform.basis * n).normalized()]


## Bloody handprints sliding down the door, sometimes with claw gouges.
static func _door_marks(parent: Node, b: Dictionary, r: RandomNumberGenerator) -> void:
	var w: float = b["w"]
	var dz: float = b.get("dz", 0.0)
	var fy := Town.FLOOR_Y
	var hands := r.randi_range(2, 4)
	for i in hands:
		var along := (dz + r.randf_range(-0.55, 0.55)) / w
		var wp := _wall_point(b, 0, along, fy + r.randf_range(0.7, 1.6))
		wall(parent, wp[0], wp[1], Vector2(0.32, 0.5) * r.randf_range(0.9, 1.2), "hand", r.randf_range(-0.35, 0.35))
	if r.randf() < 0.6:
		var wp := _wall_point(b, 0, (dz + r.randf_range(-0.2, 0.2)) / w, fy + r.randf_range(0.9, 1.5))
		wall(parent, wp[0], wp[1], Vector2(0.6, 0.8), "claw", r.randf_range(-0.4, 0.4))
	if r.randf() < 0.5:
		var porch: Vector3 = b.get("porch", Vector3.INF)
		if porch != Vector3.INF:
			var front: Vector3 = (b["root"] as Node3D).global_transform.basis.x * -1.0
			splat(parent, Vector3(porch.x, 0.0, porch.z) + front * 2.4, r.randf_range(1.2, 2.2))


## A long smear down a wall, as if someone slid down it.
static func _wall_smear(parent: Node, b: Dictionary, r: RandomNumberGenerator) -> void:
	var side := r.randi() % 4
	var h: float = b.get("h", 3.5)
	var y := Town.FLOOR_Y + r.randf_range(0.8, minf(2.2, h - 0.6))
	var wp := _wall_point(b, side, r.randf_range(-0.35, 0.35), y)
	var s := r.randf_range(0.7, 1.3)
	wall(parent, wp[0], wp[1], Vector2(0.9, 1.6) * s, "smear", r.randf_range(-0.15, 0.15))
	if r.randf() < 0.5:
		wall(parent, (wp[0] as Vector3) + Vector3(0, 0.3, 0) + (wp[1] as Vector3).cross(Vector3.UP) * r.randf_range(-0.6, 0.6), wp[1], Vector2(0.3, 0.46), "hand", r.randf_range(-0.4, 0.4))
	# What ran down to the snow.
	var foot: Vector3 = (wp[0] as Vector3) + (wp[1] as Vector3) * 0.8
	splat(parent, Vector3(foot.x, 0.0, foot.z), r.randf_range(0.9, 1.6))


## Something dragged across the snow and under a house.
static func _drag_trail(parent: Node, b: Dictionary, r: RandomNumberGenerator) -> void:
	var side := 1 + r.randi() % 3
	var wp := _wall_point(b, side, r.randf_range(-0.3, 0.3), 0.0)
	var edge: Vector3 = wp[0]
	var n: Vector3 = wp[1]
	n = n.rotated(Vector3.UP, r.randf_range(-0.5, 0.5))
	var length := r.randf_range(4.0, 8.0)
	# Ends ~1 m in under the floor.
	var start := edge + n * length
	var end := edge - n * 1.0
	var mid := (start + end) / 2.0
	var yaw := atan2(-n.z, n.x)
	ground(parent, Vector3(mid.x, 0.0, mid.z), Vector2(length + 1.0, 0.9), tex("drag", r.randi() % 2), yaw)
	splat(parent, Vector3(start.x, 0.0, start.z), r.randf_range(1.4, 2.4))
	if r.randf() < 0.5:
		_boot(parent, Vector3(start.x, 0.0, start.z) + n * r.randf_range(0.4, 1.2), r)


static func _feeding_site(parent: Node, p: Vector3, r: RandomNumberGenerator) -> void:
	pool(parent, p, r.randf_range(2.0, 3.2), 0.0)
	for i in r.randi_range(2, 3):
		var a := r.randf() * TAU
		spray(parent, p, Vector3(cos(a), 0, sin(a)), r.randf_range(2.0, 3.6))
	if r.randf() < 0.6:
		_hat(parent, p + Vector3(r.randf_range(-2, 2), 0, r.randf_range(-2, 2)), r)


static func _belongings(parent: Node, p: Vector3, r: RandomNumberGenerator) -> void:
	match r.randi() % 3:
		0:
			_boot(parent, p, r)
			if r.randf() < 0.5:
				_hat(parent, p + Vector3(r.randf_range(-1.5, 1.5), 0, r.randf_range(-1.5, 1.5)), r)
		1:
			_sled(parent, p, r)
		_:
			_hat(parent, p, r)
	if r.randf() < 0.7:
		splat(parent, p + Vector3(r.randf_range(-0.6, 0.6), 0, r.randf_range(-0.6, 0.6)), r.randf_range(0.7, 1.4))


static func _mesh_box(parent: Node, size: Vector3, pos: Vector3, mat: Material, yaw := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = yaw
	mi.visibility_range_end = 45.0
	parent.add_child(mi)
	return mi


static func _boot(parent: Node, p: Vector3, r: RandomNumberGenerator) -> void:
	var root := Node3D.new()
	root.position = p
	root.rotation = Vector3(0, r.randf() * TAU, PI / 2.0 if r.randf() < 0.6 else 0.0)
	root.position.y = 0.09 if absf(root.rotation.z) > 0.1 else 0.0
	parent.add_child(root)
	var leather := Mats.flat(Color(0.1, 0.07, 0.05), 0.7)
	_mesh_box(root, Vector3(0.28, 0.1, 0.11), Vector3(0.05, 0.05, 0), leather)
	_mesh_box(root, Vector3(0.11, 0.26, 0.11), Vector3(-0.04, 0.18, 0), leather)
	_mesh_box(root, Vector3(0.13, 0.05, 0.13), Vector3(-0.04, 0.31, 0), Mats.flat(Color(0.6, 0.58, 0.55), 0.9))


static func _hat(parent: Node, p: Vector3, r: RandomNumberGenerator) -> void:
	var colors := [Color(0.55, 0.08, 0.06), Color(0.1, 0.25, 0.45), Color(0.5, 0.45, 0.1), Color(0.15, 0.15, 0.15)]
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.12
	sm.is_hemisphere = true
	mi.mesh = sm
	mi.material_override = Mats.flat(colors[r.randi() % colors.size()], 0.9)
	mi.position = p + Vector3(0, 0.01, 0)
	mi.rotation = Vector3(r.randf_range(-0.4, 0.4), r.randf() * TAU, r.randf_range(-0.4, 0.4))
	mi.visibility_range_end = 40.0
	parent.add_child(mi)
	var pom := MeshInstance3D.new()
	var ps := SphereMesh.new()
	ps.radius = 0.04
	ps.height = 0.08
	pom.mesh = ps
	pom.material_override = Mats.flat(Color(0.8, 0.8, 0.78), 0.9)
	pom.position = Vector3(0, 0.12, 0)
	mi.add_child(pom)


## A child's sled on its side.
static func _sled(parent: Node, p: Vector3, r: RandomNumberGenerator) -> void:
	var root := Node3D.new()
	root.position = p + Vector3(0, 0.02, 0)
	root.rotation = Vector3(0, r.randf() * TAU, 0.25)
	parent.add_child(root)
	_mesh_box(root, Vector3(0.9, 0.04, 0.42), Vector3(0, 0.18, 0), Mats.flat(Color(0.55, 0.1, 0.07), 0.5))
	var metal := Mats.flat(Color(0.3, 0.3, 0.32), 0.4, 0.6)
	for sz in [-0.18, 0.18]:
		_mesh_box(root, Vector3(1.0, 0.03, 0.03), Vector3(0.02, 0.04, sz), metal)
		for sx in [-0.3, 0.3]:
			_mesh_box(root, Vector3(0.03, 0.14, 0.03), Vector3(sx, 0.11, sz), metal)


## A torch dropped in the snow, still on, its beam along the ground. Flickers.
static func _dropped_torch(parent: Node, p: Vector3, r: RandomNumberGenerator) -> void:
	var root := Node3D.new()
	root.position = p
	root.rotation.y = r.randf() * TAU
	parent.add_child(root)
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.045
	cm.height = 0.26
	body.mesh = cm
	body.material_override = Mats.flat(Color(0.12, 0.12, 0.13), 0.5, 0.4)
	body.rotation.x = -PI / 2.0
	body.position = Vector3(0, 0.05, 0)
	root.add_child(body)
	var lens := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.05
	lm.bottom_radius = 0.05
	lm.height = 0.02
	lens.mesh = lm
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.92, 0.75)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.9, 0.7)
	glow.emission_energy_multiplier = 3.0
	lens.material_override = glow
	lens.rotation.x = -PI / 2.0
	lens.position = Vector3(0, 0.05, -0.14)
	root.add_child(lens)
	var spot := _DyingTorch.new()
	spot.position = Vector3(0, 0.08, -0.16)
	spot.rotation.x = deg_to_rad(-4.0)
	spot.spot_range = 9.0
	spot.spot_angle = 22.0
	spot.light_color = Color(1.0, 0.9, 0.72)
	spot.light_volumetric_fog_energy = 2.0
	spot.base_energy = r.randf_range(1.6, 2.6)
	spot.lens = glow
	root.add_child(spot)
	splat(parent, p + root.transform.basis.z * 0.6, r.randf_range(0.8, 1.3))


class _DyingTorch extends SpotLight3D:
	var base_energy := 2.0
	var lens: StandardMaterial3D
	var _t := 0.0
	var _dead := 0.0

	func _process(delta: float) -> void:
		_t -= delta
		_dead -= delta
		if _dead > 0.0:
			light_energy = 0.0
		elif _t <= 0.0:
			_t = randf_range(0.03, 0.25)
			light_energy = base_energy * (1.0 if randf() > 0.25 else randf_range(0.0, 0.5))
			if randf() < 0.015:
				_dead = randf_range(0.5, 2.5)
		if lens:
			lens.emission_energy_multiplier = 3.0 * light_energy / base_energy


# --------------------------------------------------------------- textures

static func _make(kind: String, v: int) -> Texture2D:
	var r := RandomNumberGenerator.new()
	r.seed = hash(kind) + v * 7919
	var img: Image
	match kind:
		"splat":
			img = _img(256)
			var c := Vector2(128, 128)
			_dab(img, c, r.randf_range(26, 40), 0.95, BLOOD)
			for i in 55:
				var a := r.randf() * TAU
				var dist := pow(r.randf(), 1.4) * 112.0
				var p := c + Vector2(cos(a), sin(a)) * dist
				_dab(img, p, r.randf_range(1.5, 20.0) * (1.0 - dist / 140.0), r.randf_range(0.6, 0.95), BLOOD)
		"pool":
			img = _img(256)
			var c := Vector2(128, 128)
			for i in 14:
				_dab(img, c + Vector2(r.randf_range(-40, 40), r.randf_range(-40, 40)), r.randf_range(30, 58), 0.97, BLOOD.darkened(0.25))
			for i in 30:
				var a := r.randf() * TAU
				_dab(img, c + Vector2(cos(a), sin(a)) * r.randf_range(90, 120), r.randf_range(2, 7), 0.8, BLOOD)
		"spray":
			# Droplets thrown along +X from the left edge, thinning out.
			img = _img(256, 140)
			for i in 140:
				var t := pow(r.randf(), 0.8)
				var x := 8.0 + t * 240.0
				var y := 70.0 + r.randfn(0.0, 10.0 + t * 26.0)
				var rad := lerpf(9.0, 1.2, t) * r.randf_range(0.5, 1.2)
				_dab(img, Vector2(x, y), rad, r.randf_range(0.7, 0.95), BLOOD)
				if rad > 3.0 and r.randf() < 0.5:
					_dab(img, Vector2(x + rad * 1.3, y), rad * 0.55, 0.8, BLOOD)
		"drag":
			# A smeared band along +X with streaks and the odd handprint-like blot.
			img = _img(512, 96)
			for i in 900:
				var x := r.randf_range(4, 508)
				var fade := 0.45 + 0.55 * absf(sin(x * 0.011 + v))
				var y := 48.0 + r.randfn(0.0, 11.0)
				_dab(img, Vector2(x, y), r.randf_range(1.5, 4.5), r.randf_range(0.35, 0.8) * fade, BLOOD)
			for i in 6:
				_dab(img, Vector2(r.randf_range(30, 480), 48.0 + r.randf_range(-10, 10)), r.randf_range(8, 15), 0.85, BLOOD)
		"hand":
			img = _img(128)
			var palm := Vector2(64, 82)
			_ellipse(img, palm, Vector2(19, 23), 0.85, WALL_BLOOD, r)
			var angles := [-0.32, -0.1, 0.1, 0.3]
			var lens := [34.0, 40.0, 38.0, 30.0]
			for i in 4:
				var a: float = angles[i] + r.randf_range(-0.05, 0.05)
				var base := palm + Vector2(sin(a) * 15.0, -20.0)
				var dir := Vector2(sin(a), -cos(a))
				_stroke(img, base, base + dir * (lens[i] as float), 5.5, 0.85, WALL_BLOOD, r)
			var tb := palm + Vector2(-16, -2)
			_stroke(img, tb, tb + Vector2(-20, -16), 6.0, 0.85, WALL_BLOOD, r)
			# Slid down: drips from the bottom of the palm.
			for i in r.randi_range(2, 4):
				var x := palm.x + r.randf_range(-15, 15)
				_stroke(img, Vector2(x, palm.y + 14), Vector2(x, palm.y + 14 + r.randf_range(10, 26)), r.randf_range(1.5, 3.0), 0.8, WALL_BLOOD, r)
		"smear":
			# A broad stroke dragged down the wall, with long drips.
			img = _img(256)
			var x := 128.0 + r.randf_range(-20, 20)
			var y := 20.0
			while y < 170.0:
				x += r.randf_range(-3.0, 3.0)
				var wdt := lerpf(36.0, 18.0, y / 170.0)
				for k in 5:
					_dab(img, Vector2(x + r.randf_range(-wdt, wdt) * 0.6, y), r.randf_range(4, 9), r.randf_range(0.45, 0.85), WALL_BLOOD)
				y += 3.0
			for i in r.randi_range(4, 8):
				var dx := x + r.randf_range(-22, 22)
				var dy := r.randf_range(90, 160)
				_stroke(img, Vector2(dx, dy), Vector2(dx + r.randf_range(-2, 2), dy + r.randf_range(30, 90)), r.randf_range(1.5, 3.5), 0.85, WALL_BLOOD, r)
		"claw":
			# Four gouges, dark wood showing, blood in the bottom of some.
			img = _img(128)
			var start := Vector2(28 + r.randf_range(-6, 6), 14)
			for i in 4:
				var a := start + Vector2(i * 15.0, r.randf_range(-4, 4))
				var b := a + Vector2(r.randf_range(14, 26), r.randf_range(80, 100))
				var mid := (a + b) / 2.0 + Vector2(r.randf_range(-6, 6), 0)
				_stroke(img, a, mid, 2.6, 0.95, DARK, r)
				_stroke(img, mid, b, 2.0, 0.95, DARK.lerp(BLOOD, 0.6 if r.randf() < 0.6 else 0.0), r)
		_:
			img = _img(8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _img(wdt: int, hgt := -1) -> Image:
	var img := Image.create(wdt, hgt if hgt > 0 else wdt, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


## Soft-edged filled circle, max-blended into the alpha.
static func _dab(img: Image, p: Vector2, rad: float, a: float, col: Color) -> void:
	if rad <= 0.2:
		return
	var w := img.get_width()
	var h := img.get_height()
	for y in range(maxi(0, int(p.y - rad)), mini(h, int(p.y + rad) + 1)):
		for x in range(maxi(0, int(p.x - rad)), mini(w, int(p.x + rad) + 1)):
			var dd := Vector2(x, y).distance_to(p)
			if dd <= rad:
				var e := clampf((rad - dd) / 1.5, 0.0, 1.0) * a
				var prev := img.get_pixel(x, y)
				if e > prev.a:
					img.set_pixel(x, y, Color(col.r, col.g, col.b, e))


static func _ellipse(img: Image, c: Vector2, rad: Vector2, a: float, col: Color, r: RandomNumberGenerator) -> void:
	for y in range(maxi(0, int(c.y - rad.y)), mini(img.get_height(), int(c.y + rad.y) + 1)):
		for x in range(maxi(0, int(c.x - rad.x)), mini(img.get_width(), int(c.x + rad.x) + 1)):
			var q := Vector2((x - c.x) / rad.x, (y - c.y) / rad.y)
			if q.length() <= 1.0:
				# Skin texture: patchy print.
				var e := a * r.randf_range(0.55, 1.0)
				img.set_pixel(x, y, Color(col.r, col.g, col.b, e))


static func _stroke(img: Image, a: Vector2, b: Vector2, rad: float, alpha: float, col: Color, r: RandomNumberGenerator) -> void:
	var n := int(a.distance_to(b) / maxf(1.0, rad * 0.5)) + 1
	for i in n + 1:
		var t := float(i) / float(n)
		_dab(img, a.lerp(b, t), rad * r.randf_range(0.8, 1.1), alpha * r.randf_range(0.75, 1.0), col)
