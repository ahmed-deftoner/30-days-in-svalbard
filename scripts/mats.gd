extends RefCounted
class_name Mats
## Shared procedural materials, so the prototype needs no texture files.

const SIDING_SHADER := """
shader_type spatial;
uniform vec3 base_color : source_color = vec3(0.3, 0.2, 0.15);
uniform float board_height = 0.2;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec2 p = abs(wnrm.x) > 0.5 ? wpos.zy : (abs(wnrm.z) > 0.5 ? wpos.xy : wpos.xz);
	float f = fract(wpos.y / board_height);
	float groove = smoothstep(0.0, 0.07, f) * (1.0 - 0.6 * smoothstep(0.9, 1.0, f));
	if (abs(wnrm.y) > 0.5) { groove = 1.0; }
	float g = texture(noise_tex, p * 0.08).r;
	float streak = texture(noise_tex, vec2(p.x * 0.9, p.y * 0.04)).r;
	float grime = (1.0 - smoothstep(1.2, 2.6, wpos.y)) * 0.35;
	vec3 c = base_color * (0.55 + 0.45 * groove) * (0.7 + 0.6 * g) * (0.8 + 0.4 * streak);
	ALBEDO = c * (1.0 - grime);
	ROUGHNESS = 0.9;
}
"""

const SNOW_SHADER := """
shader_type spatial;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(0.8, 0.84, 0.92);
uniform float tracks = 0.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = texture(noise_tex, wpos.xz * 0.03).r;
	float n2 = texture(noise_tex, wpos.xz * 0.45).r;
	vec3 c = tint * (0.82 + 0.3 * n);
	if (tracks > 0.5) {
		float tx = abs(wpos.x);
		float rut = (1.0 - smoothstep(0.0, 0.35, abs(tx - 1.7))) + (1.0 - smoothstep(0.0, 0.35, abs(tx - 4.2)));
		c *= 1.0 - 0.28 * rut * (0.6 + 0.4 * n2);
	}
	ALBEDO = c;
	ROUGHNESS = 0.72 - 0.35 * step(0.86, n2);
	SPECULAR = 0.5;
}
"""

const COAT_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 color : source_color = vec3(0.035, 0.032, 0.035);
uniform float half_height = 0.675;
varying vec3 lpos;
void vertex() { lpos = VERTEX; }
void fragment() {
	float a = atan(lpos.x, lpos.z) / 6.2831 + 0.5;
	float n = texture(noise_tex, vec2(a * 3.0, 0.3)).r;
	float n2 = texture(noise_tex, vec2(a * 9.0, 0.7)).r;
	float h = (lpos.y + half_height) / (2.0 * half_height);
	// Ragged hem.
	if (h < 0.1 + n * 0.35 + n2 * 0.15) { discard; }
	// Hanging open at the front, wider towards the hem.
	if (lpos.z < 0.0 && abs(lpos.x) < 0.06 + 0.16 * (1.0 - h)) { discard; }
	// Moth holes and tears.
	float hole = texture(noise_tex, vec2(a * 6.0, h * 2.0)).r;
	if (hole > 0.8) { discard; }
	ALBEDO = color * (0.6 + 0.8 * n2);
	ROUGHNESS = 0.95;
}
"""

static var _noise: NoiseTexture2D
static var _cache := {}


static func noise() -> NoiseTexture2D:
	if _noise == null:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.02
		fn.fractal_octaves = 4
		_noise = NoiseTexture2D.new()
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.generate_mipmaps = true
		_noise.noise = fn
	return _noise


static func _shader_mat(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("noise_tex", noise())
	return m


static func siding(color: Color) -> ShaderMaterial:
	var key := "siding|%s" % color
	if not _cache.has(key):
		var m := _shader_mat(SIDING_SHADER)
		m.set_shader_parameter("base_color", color)
		_cache[key] = m
	return _cache[key]


static func snow(tracks := false, tint := Color(0.8, 0.84, 0.92)) -> ShaderMaterial:
	var key := "snow|%s|%s" % [tracks, tint]
	if not _cache.has(key):
		var m := _shader_mat(SNOW_SHADER)
		m.set_shader_parameter("tracks", 1.0 if tracks else 0.0)
		m.set_shader_parameter("tint", tint)
		_cache[key] = m
	return _cache[key]


static func coat() -> ShaderMaterial:
	if not _cache.has("coat"):
		_cache["coat"] = _shader_mat(COAT_SHADER)
	return _cache["coat"]


static func flat(color: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var key := "flat|%s|%s|%s" % [color, rough, metal]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		m.metallic = metal
		_cache[key] = m
	return _cache[key]


static func glow(color: Color, energy: float) -> StandardMaterial3D:
	var key := "glow|%s|%s" % [color, energy]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = energy
		_cache[key] = m
	return _cache[key]


static func skin() -> StandardMaterial3D:
	if not _cache.has("skin"):
		# Low-contrast mottling: corpse-pale with faint grey-blue bruising.
		var fn := FastNoiseLite.new()
		fn.frequency = 0.05
		fn.fractal_octaves = 3
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.62, 0.66, 0.74))
		ramp.set_color(1, Color(1.0, 0.98, 0.96))
		var tex := NoiseTexture2D.new()
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		tex.noise = fn
		tex.color_ramp = ramp
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.42, 0.43, 0.45)
		m.albedo_texture = tex
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(3, 3, 3)
		m.roughness = 0.45
		m.rim_enabled = true
		m.rim = 0.35
		m.rim_tint = 0.2
		_cache["skin"] = m
	return _cache["skin"]


static func blood() -> StandardMaterial3D:
	if not _cache.has("blood"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.2, 0.0, 0.006)
		m.roughness = 0.12
		m.metallic_specular = 0.8
		_cache["blood"] = m
	return _cache["blood"]
