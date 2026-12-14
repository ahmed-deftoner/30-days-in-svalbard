extends RefCounted
class_name Burned
## East Lane after the Day 14 fires: the houses the pack burned stay charred
## shells for the rest of the month.
##
##   Burned.houses(town)          the East Lane houses that burn on Day 14
##                                (also used by Day 14 to set them alight)
##   Burned.apply(town)           turn them into shells. DayBase calls this right
##                                after town.build() when flags.east_lane_burned
##                                is set (Day 15 onward). Skipped on Day 14 itself.
##   Burned.remove_hide_zones(info)   no crawlspace hiding under that house
##
## A shell: no roof (a few charred rafters fallen in), broken black walls of
## uneven height, burned-out windows, rubble packed around the pilings so
## nobody can crawl under it ("no hiding there"), soot on the snow, and a few
## smouldering embers with thin smoke. Each info gets info["burned"] = true.

## East Lane, between the Ice Road and Elm Street.
const Z_RANGE := Vector2(-20.0, 26.0)

const CHAR_SHADER := """
shader_type spatial;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(0.06, 0.05, 0.044);
uniform float ember = 0.0;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec2 p = abs(wnrm.x) > 0.5 ? wpos.zy : (abs(wnrm.z) > 0.5 ? wpos.xy : wpos.xz);
	float n = texture(noise_tex, p * 0.35).r;
	float n2 = texture(noise_tex, p * 1.9 + vec2(3.1, 7.7)).r;
	float cracks = 1.0 - smoothstep(0.0, 0.05, abs(n2 - 0.5));
	vec3 c = tint * (0.55 + 0.9 * n);
	c = mix(c, vec3(0.12, 0.115, 0.11), smoothstep(0.62, 0.78, n) * 0.6);
	c *= 1.0 - cracks * 0.5;
	ALBEDO = c;
	ROUGHNESS = 0.97;
	float low = 1.0 - smoothstep(0.4, 2.0, wpos.y);
	float pulse = 0.6 + 0.4 * sin(TIME * 1.3 + n * 23.0);
	EMISSION = vec3(1.0, 0.3, 0.05) * cracks * ember * low * pulse * 3.0;
}
"""

static var _mats := {}
static var _soot: ImageTexture


static func houses(town: Town) -> Array:
	var out: Array = []
	for b in town.buildings:
		var p: Vector3 = b["pos"]
		if b.get("street", "") == "EAST LANE" and b.get("store", "") == "" and p.z > Z_RANGE.x and p.z < Z_RANGE.y:
			out.append(b)
	return out


static func apply(town: Town) -> void:
	# Day 14 is the night they burn: replaying it shows them on fire, not as shells.
	var day := town.get_parent() as DayBase
	if day != null and day.day_number == 14:
		return
	var r := RandomNumberGenerator.new()
	r.seed = 1414
	var lights := 0
	for info in houses(town):
		_char_house(town, info, r, lights < 3)
		lights += 1


static func remove_hide_zones(info: Dictionary) -> void:
	var root: Node3D = info["root"]
	for c in root.get_children():
		if c is HideZone:
			root.remove_child(c)
			c.queue_free()


## Charred material: "black" walls, "brown" timbers, "ash", or "ember" (glowing cracks).
static func mat(kind: String) -> Material:
	if not _mats.has(kind):
		var sh := Shader.new()
		sh.code = CHAR_SHADER
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("noise_tex", Mats.noise())
		match kind:
			"brown":
				m.set_shader_parameter("tint", Color(0.075, 0.05, 0.035))
			"ash":
				m.set_shader_parameter("tint", Color(0.14, 0.135, 0.13))
			"ember":
				m.set_shader_parameter("tint", Color(0.05, 0.04, 0.035))
				m.set_shader_parameter("ember", 1.0)
		_mats[kind] = m
	return _mats[kind]


# ---------------------------------------------------------------- internals

static func _char_house(town: Town, info: Dictionary, r: RandomNumberGenerator, with_light: bool) -> void:
	if info.get("burned", false):
		return
	info["burned"] = true
	var root: Node3D = info["root"]
	var d: float = info["d"]
	var w: float = info["w"]
	var h: float = info["h"]
	var dz: float = info.get("dz", 0.0)
	var fy := Town.FLOOR_Y
	remove_hide_zones(info)
	# Roof, its snow and any window glow lights are gone; the solid body is
	# replaced by broken walls.
	for c in root.get_children():
		var mi := c as MeshInstance3D
		if (mi != null and mi.mesh is PrismMesh) or c is OmniLight3D:
			root.remove_child(c)
			c.queue_free()
	for key in ["body"]:
		var n: Node = info.get(key)
		if n != null and is_instance_valid(n):
			n.get_parent().remove_child(n)
			n.queue_free()
	info.erase("body")
	# Everything left (pilings, rim, trim, windows, porch) goes black.
	var snow := Mats.snow()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.material_override == snow:
			m.material_override = mat("ash")
		else:
			m.material_override = mat("brown") if r.randf() < 0.25 else mat("black")

	var black := mat("black")
	var brown := mat("brown")
	var t := 0.18
	# Broken walls: segments of uneven height; the front keeps its doorway.
	var seg := 1.3
	for side in 4:
		var length := w if side < 2 else d
		var n := maxi(2, int(ceil(length / seg)))
		var sl := length / n
		for i in n:
			var along := -length / 2.0 + (i + 0.5) * sl
			var hh := h * r.randf_range(0.35, 1.0)
			if r.randf() < 0.15:
				hh = h * r.randf_range(0.1, 0.3)
			var size: Vector3
			var pos: Vector3
			match side:
				0:   # front (-X), with the doorway
					if absf(along - dz) < 0.9:
						town._box_m(root, Vector3(t, 0.6, sl), Vector3(-d / 2.0 + t / 2.0, fy + h * 0.75, along), brown, false)
						continue
					size = Vector3(t, hh, sl)
					pos = Vector3(-d / 2.0 + t / 2.0, fy + hh / 2.0, along)
				1:   # back (+X)
					size = Vector3(t, hh, sl)
					pos = Vector3(d / 2.0 - t / 2.0, fy + hh / 2.0, along)
				2:
					size = Vector3(sl, hh, t)
					pos = Vector3(along, fy + hh / 2.0, -w / 2.0 + t / 2.0)
				_:
					size = Vector3(sl, hh, t)
					pos = Vector3(along, fy + hh / 2.0, w / 2.0 - t / 2.0)
			town._box_m(root, size, pos, black, true)
	# Floor (charred, with collision so nobody walks under it from inside).
	town._box_m(root, Vector3(d - 0.1, 0.25, w - 0.1), Vector3(0, fy + 0.12, 0), brown, true)
	# The roof fell in: rafters leaning from the wall tops, a slab of roof, ash heaps.
	for i in r.randi_range(4, 6):
		var lx := r.randf_range(-d * 0.35, d * 0.35)
		var lz := r.randf_range(-w * 0.4, w * 0.4)
		var length := r.randf_range(2.5, 4.5)
		var beam := town._box_m(root, Vector3(0.2, 0.2, length), Vector3(lx, fy + 0.25 + length * 0.25, lz), brown, false)
		beam.rotation = Vector3(r.randf_range(0.3, 0.7) * (1.0 if r.randf() < 0.5 else -1.0), r.randf() * TAU, r.randf_range(-0.2, 0.2))
	var slab := town._box_m(root, Vector3(d * 0.5, 0.15, w * 0.45), Vector3(r.randf_range(-0.8, 0.8), fy + 1.1, r.randf_range(-w * 0.15, w * 0.15)), black, false)
	slab.rotation = Vector3(r.randf_range(-0.35, 0.35), 0.0, r.randf_range(0.35, 0.55))
	for i in r.randi_range(3, 5):
		var heap := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 10
		sm.rings = 5
		heap.mesh = sm
		heap.material_override = mat("ash") if r.randf() < 0.5 else mat("ember")
		heap.position = Vector3(r.randf_range(-d * 0.35, d * 0.35), fy + 0.25, r.randf_range(-w * 0.35, w * 0.35))
		heap.scale = Vector3(r.randf_range(0.8, 1.6), r.randf_range(0.25, 0.5), r.randf_range(0.8, 1.6))
		root.add_child(heap)
	# Rubble packed between the pilings: no way under, no hiding there.
	for side in 4:
		var length := w if side < 2 else d
		var n := maxi(2, int(ceil(length / 1.5)))
		for i in n:
			var along := -length / 2.0 + (i + 0.5) * length / n
			var hh := r.randf_range(0.8, 1.2)
			var size := Vector3(0.6, hh, length / n + 0.1) if side < 2 else Vector3(length / n + 0.1, hh, 0.6)
			var x := (-d / 2.0 if side == 0 else d / 2.0) if side < 2 else along
			var z := along if side < 2 else (-w / 2.0 if side == 2 else w / 2.0)
			var b := town._box_m(root, size, Vector3(x, hh / 2.0, z), brown if r.randf() < 0.5 else black, true)
			b.rotation.y = r.randf_range(-0.12, 0.12)
			b.rotation.z = r.randf_range(-0.1, 0.1)
	# Soot on the snow around the house.
	var dc := Decal.new()
	dc.texture_albedo = _soot_texture()
	dc.size = Vector3(d + 7.0, 3.0, w + 7.0)
	dc.position = Vector3(0, 0.5, 0)
	dc.albedo_mix = 0.9
	dc.cull_mask = 1
	root.add_child(dc)
	# Still smouldering: a few sparks, a thread of smoke, a weak red glow.
	var embers := Blaze.make_embers(Vector3(d * 0.6, 0.3, w * 0.6), 6, 0.4)
	embers.position = Vector3(0, fy + 0.6, 0)
	root.add_child(embers)
	var wisp := Blaze.make_plume(1.6, 6)
	wisp.position = Vector3(r.randf_range(-1.0, 1.0), fy + 1.0, r.randf_range(-1.0, 1.0))
	root.add_child(wisp)
	if with_light:
		var l := FireLight.new()
		l.light_color = Color(1.0, 0.32, 0.08)
		l.base_energy = 0.9
		l.omni_range = 7.0
		l.position = Vector3(0, fy + 0.9, 0)
		root.add_child(l)


static func _soot_texture() -> ImageTexture:
	if _soot != null:
		return _soot
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var fn := FastNoiseLite.new()
	fn.seed = 14
	fn.frequency = 0.05
	var c := Vector2(size / 2.0, size / 2.0)
	for y in size:
		for x in size:
			var p := Vector2(x, y)
			var q := (p - c) / (size / 2.0)
			var edge := maxf(absf(q.x), absf(q.y))
			var a := clampf((1.0 - edge) * 2.2, 0.0, 1.0) * clampf(0.55 + fn.get_noise_2d(x, y) * 0.9, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.03, 0.028, 0.026, a * 0.9))
	_soot = ImageTexture.create_from_image(img)
	return _soot
