extends Node3D
class_name Aurora
## Northern lights: a few huge curtain ribbons far away and high up, drawn
## additively and ignoring fog so they show over the town.
## intensity 0..1 (title screen ~1, a clear night in-game ~0.35).

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 color_a : source_color = vec3(0.1, 0.95, 0.55);
uniform vec3 color_b : source_color = vec3(0.45, 0.2, 0.85);
uniform float intensity = 1.0;
uniform float speed = 0.02;
uniform float offset = 0.0;
void fragment() {
	float t = TIME * speed + offset;
	// Vertical rays drifting sideways, folded by slow noise.
	float fold = texture(noise_tex, vec2(UV.x * 0.6 + t * 0.5, 0.3)).r;
	float rays = texture(noise_tex, vec2(UV.x * 7.0 + fold * 1.5 + t, UV.y * 0.15)).r;
	rays = pow(smoothstep(0.35, 0.85, rays), 1.6);
	// Bright lower hem, fading upward and at the ribbon's ends.
	float v = 1.0 - UV.y;
	float hem = smoothstep(0.0, 0.08, v) * pow(1.0 - v, 1.6);
	float ends = smoothstep(0.0, 0.15, UV.x) * smoothstep(1.0, 0.85, UV.x);
	vec3 col = mix(color_a, color_b, smoothstep(0.35, 1.0, v));
	ALBEDO = col * rays * hem * ends * intensity * 1.6;
}
"""

var intensity := 1.0


func _ready() -> void:
	var sh := Shader.new()
	sh.code = SHADER
	var ribbons := [
		[Vector3(-60, 70, -230), 0.15, 420.0, 90.0],
		[Vector3(90, 85, -200), -0.45, 360.0, 80.0],
		[Vector3(-160, 80, -60), 1.2, 320.0, 70.0],
		[Vector3(40, 95, -280), 0.05, 480.0, 110.0],
	]
	var i := 0
	for r in ribbons:
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("noise_tex", Mats.noise())
		m.set_shader_parameter("intensity", intensity * (1.0 - i * 0.15))
		m.set_shader_parameter("offset", i * 3.7)
		m.set_shader_parameter("speed", 0.015 + i * 0.006)
		var q := QuadMesh.new()
		q.size = Vector2(r[2], r[3])
		q.subdivide_width = 1
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = r[0]
		mi.rotation.y = r[1]
		mi.rotation.x = -0.25
		add_child(mi)
		i += 1
