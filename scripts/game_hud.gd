extends CanvasLayer
class_name GameHud
## Minimal HUD: day title, objective, status, threat readout,
## interaction prompt, hints, end-of-day message, vignette,
## the start-of-day briefing and the in-game map (M).

signal briefing_closed

const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform float damage = 0.0;
uniform float danger = 0.0;
void fragment() {
	vec2 uv = UV - vec2(0.5);
	float edge = smoothstep(0.25, 0.75, length(uv) * 1.15);
	float red = clamp(damage + danger * 0.35, 0.0, 1.0);
	vec3 col = mix(vec3(0.0), vec3(0.45, 0.0, 0.02), red);
	float a = clamp(edge * (0.8 + 0.2 * danger) + damage * 0.3, 0.0, 1.0);
	COLOR = vec4(col, a);
}
"""

## Full-screen grade under the HUD text: film grain always; colour split and
## desaturation as health drops or danger rises; blood splattered across the
## lens when hit, which drips and fades.
const POST_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float hurt = 0.0;
uniform float danger = 0.0;
uniform float blood = 0.0;
uniform float age = 0.0;
uniform vec4 splats[6];
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float split = 0.0015 + 0.006 * hurt + 0.003 * danger;
	vec3 col;
	col.r = texture(screen_tex, uv + c * split).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - c * split).b;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(lum) * vec3(1.08, 0.94, 0.92), clamp(0.12 + hurt * 0.75, 0.0, 0.95));
	// Low health: the world pulses darker at the edges with the heartbeat.
	float pulse = hurt * (0.5 + 0.5 * sin(TIME * (5.0 + 4.0 * hurt)));
	col *= 1.0 - pulse * 0.35 * smoothstep(0.2, 0.75, length(c));
	float g = hash(uv * vec2(1931.0, 1087.0) + fract(TIME * 7.13) * vec2(97.0, 41.0)) - 0.5;
	col += g * (0.04 + 0.05 * hurt);
	// Blood on the lens.
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float b = 0.0;
	for (int i = 0; i < 6; i++) {
		vec4 s = splats[i];
		if (s.z <= 0.0) { continue; }
		vec2 d = uv - s.xy;
		d.x *= aspect;
		float ang = atan(d.y, d.x);
		float rad = s.z * (0.7 + 0.45 * vnoise(vec2(ang * 2.5 + s.w * 17.0, s.w * 3.0)));
		float blob = smoothstep(rad, rad * 0.8, length(d));
		// Drips run down (screen y grows downward) as the splat ages.
		float lane = d.x / s.z * 5.0 + s.w * 31.0;
		float lane_id = floor(lane);
		float in_lane = step(abs(fract(lane) - 0.5), 0.16 + 0.08 * hash(vec2(lane_id, s.w)));
		float len = hash(vec2(lane_id, s.w + 1.0)) * s.z * 3.0 * clamp(age * 0.6, 0.0, 1.0);
		float drip = (d.y > 0.0 && d.y < len && abs(d.x) < s.z * 0.8) ? in_lane : 0.0;
		vec2 cell = floor(d / (s.z * 0.22));
		float h = hash(cell + s.w);
		vec2 jit = vec2(hash(cell + s.w + 3.1), hash(cell + s.w + 7.7)) - 0.5;
		vec2 cc = (cell + 0.5 + jit * 0.7) * (s.z * 0.22);
		float drop = (h > 0.82 && length(d) < s.z * 2.4) ? smoothstep(s.z * 0.07, s.z * 0.035, length(d - cc)) : 0.0;
		b = max(b, max(blob, max(drip, drop)));
	}
	b *= blood;
	vec3 blood_col = vec3(0.3, 0.0, 0.015) * (0.55 + 0.45 * vnoise(uv * 60.0));
	col = mix(col, blood_col, b * 0.88);
	COLOR = vec4(col, 1.0);
}
"""

var _post_mat: ShaderMaterial
var _blood := 0.0
var _blood_age := 0.0
var _health := 100.0
var _vignette_mat: ShaderMaterial
var _title: Label
var _objective: Label
var _status: Label
var _threat: Label
var _prompt: Label
var _hint: Label
var _big: Label
var _meter: Label
var _hint_time := 0.0
var _damage := 0.0
var _danger := 0.0
var _briefing: Control
var _begin_label: Label
var _blink := 0.0
var _map_overlay: Control
var _pause_menu: Control


func _ready() -> void:
	add_to_group("hud")
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS

	var post := ColorRect.new()
	post.set_anchors_preset(Control.PRESET_FULL_RECT)
	post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var psh := Shader.new()
	psh.code = POST_SHADER
	_post_mat = ShaderMaterial.new()
	_post_mat.shader = psh
	post.material = _post_mat
	add_child(post)

	var vignette := ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = VIGNETTE_SHADER
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = sh
	vignette.material = _vignette_mat
	add_child(vignette)

	_title = _label(24, Color(0.72, 0.78, 0.92), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP)
	_objective = _label(17, Color(0.85, 0.85, 0.85), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP)
	_objective.offset_top += 38.0
	_status = _label(15, Color(0.7, 0.72, 0.76), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_BOTTOM)
	_threat = _label(20, Color(0.8, 0.8, 0.8), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_TOP)
	_prompt = _label(18, Color(0.95, 0.9, 0.75), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	_prompt.offset_top += 140.0
	_hint = _label(16, Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_BOTTOM)
	_big = _label(40, Color(0.92, 0.9, 0.88), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	_meter = _label(16, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP)
	_meter.offset_top += 66.0

	var dot := _label(14, Color(1, 1, 1, 0.35), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	dot.text = "+"


func _label(size: int, color: Color, h: HorizontalAlignment, v: VerticalAlignment) -> Label:
	var l := Label.new()
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 32)
	l.horizontal_alignment = h
	l.vertical_alignment = v
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	add_child(l)
	return l


func set_title(t: String) -> void:
	_title.text = t


func set_objective(t: String) -> void:
	_objective.text = "> " + t


func set_prompt(t: String, progress := -1.0) -> void:
	if progress >= 0.0 and t != "":
		var n := int(round(clampf(progress, 0.0, 1.0) * 20.0))
		t += "\n[" + "#".repeat(n) + "-".repeat(20 - n) + "]"
	_prompt.text = t


## A labelled bar under the objective (e.g. "GROUP NOISE"). value 0..1; label "" hides it.
func set_meter(label: String, value: float) -> void:
	if label == "":
		_meter.text = ""
		return
	var n := int(round(clampf(value, 0.0, 1.0) * 20.0))
	_meter.text = "%s  %s" % [label, "|".repeat(n) + ".".repeat(20 - n)]
	_meter.modulate = Color(1.0, 1.0 - value * 0.8, 1.0 - value * 0.8)


func show_hint(t: String, seconds: float) -> void:
	_hint.text = t
	_hint_time = seconds
	_hint.modulate.a = 1.0


func show_message(big: String, small: String) -> void:
	_big.text = big + "\n\n" + small
	_prompt.text = ""
	if _map_overlay:
		_map_overlay.visible = false


func _text_label(t: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Full-screen briefing with the task on the left and the town map on the right.
## The game stays paused until the player presses Space/Enter/E.
func show_briefing(title: String, subtitle: String, body: String, features: Array, marks: Array, player: Node3D, world: Rect2, legend := "places to go") -> void:
	# In-game map overlay (toggled with M).
	_map_overlay = Control.new()
	_map_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_overlay.visible = false
	add_child(_map_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_overlay.add_child(dim)
	var big_map := TownMap.new()
	big_map.set_anchors_preset(Control.PRESET_FULL_RECT)
	big_map.features = features
	big_map.marks = marks
	big_map.player = player
	big_map.world = world
	big_map.legend = legend
	big_map.title = "TOWN MAP   (M to close)"
	_map_overlay.add_child(big_map)

	_briefing = Control.new()
	_briefing.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_briefing)
	var bg := ColorRect.new()
	bg.color = Color(0.008, 0.01, 0.018, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_briefing.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_briefing.add_child(center)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 50)
	center.add_child(row)

	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(520, 0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 16)
	row.add_child(col)
	col.add_child(_text_label(title, 42, Color(0.85, 0.87, 0.92)))
	col.add_child(_text_label(subtitle, 18, Color(0.55, 0.6, 0.7)))
	var b := _text_label(body, 18, Color(0.82, 0.82, 0.8))
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(520, 0)
	col.add_child(b)
	_begin_label = _text_label("Press SPACE to begin", 22, Color(0.95, 0.85, 0.6))
	col.add_child(_begin_label)

	var m := TownMap.new()
	m.custom_minimum_size = Vector2(620, 820)
	m.features = features
	m.marks = marks
	m.player = player
	m.world = world
	m.legend = legend
	row.add_child(m)


func _menu_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 46)
	b.add_theme_font_size_override("font_size", 20)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(cb)
	return b


func _build_pause_menu() -> void:
	_pause_menu = Control.new()
	_pause_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_menu.visible = false
	add_child(_pause_menu)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	center.add_child(col)
	var t := _text_label("PAUSED", 34, Color(0.85, 0.87, 0.92))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	col.add_child(_menu_button("Resume", func(): set_paused_menu(false)))
	col.add_child(_menu_button("Restart this day", func(): GameState.retry_day()))
	col.add_child(_menu_button("Main menu", func(): GameState.goto_title()))
	col.add_child(_menu_button("Quit to desktop", func(): get_tree().quit()))


func set_paused_menu(on: bool) -> void:
	if _pause_menu == null:
		_build_pause_menu()
	_pause_menu.visible = on
	get_tree().paused = on
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED
	if on:
		(_pause_menu.find_children("*", "Button", true, false)[0] as Button).grab_focus()


func close_briefing() -> void:
	if _briefing:
		_briefing.queue_free()
		_briefing = null
		briefing_closed.emit()


func damage_flash() -> void:
	_damage = 1.0
	blood_splatter(randi_range(2, 4), 1.0)


## Blood across the lens: `count` splats near the screen edges (up to 6).
func blood_splatter(count := 3, amount := 1.0) -> void:
	var splats := PackedVector4Array()
	for i in 6:
		if i >= count:
			splats.append(Vector4(0, 0, 0, 0))
			continue
		# Mostly around the edges, where it doesn't hide everything.
		var edge := randi() % 4
		var p := Vector2(randf(), randf())
		match edge:
			0: p.x = randf_range(0.0, 0.2)
			1: p.x = randf_range(0.8, 1.0)
			2: p.y = randf_range(0.0, 0.25)
			_: p.y = randf_range(0.7, 0.95)
		splats.append(Vector4(p.x, p.y, randf_range(0.04, 0.1), randf() * 10.0))
	_post_mat.set_shader_parameter("splats", splats)
	_blood = clampf(amount, 0.0, 1.0)
	_blood_age = 0.0


func on_spotted() -> void:
	show_hint("It's seen you. RUN.", 2.0)


func update_status(health: float, stamina: float, battery: float, torch_on: bool, awareness: float, hidden: bool) -> void:
	_health = health
	var torch := "ON" if torch_on else "OFF"
	_status.text = "HEALTH   %s\nSTAMINA  %s\nTORCH    %d%%  %s" % [_bar(health), _bar(stamina), int(battery), torch]
	if GameState.spray > 0 or GameState.flags.has("spray_found"):
		_status.text += "\nSPRAY    %d  [X]" % GameState.spray
	_danger = awareness
	if hidden:
		_threat.text = "HIDDEN"
		_threat.modulate = Color(0.6, 0.75, 1.0, 0.9)
	elif awareness >= 1.0:
		_threat.text = "HUNTED"
		_threat.modulate = Color(1.0, 0.15, 0.1, 1.0)
	elif awareness > 0.3:
		_threat.text = "SEARCHING"
		_threat.modulate = Color(1.0, 0.55, 0.2, 0.9)
	elif awareness > 0.02:
		_threat.text = "NOTICED"
		_threat.modulate = Color(1.0, 0.85, 0.5, 0.4 + awareness)
	else:
		_threat.text = ""


func _bar(v: float) -> String:
	var n := int(round(v / 10.0))
	return "|".repeat(n) + ".".repeat(10 - n)


func _process(delta: float) -> void:
	if _briefing:
		_blink += delta
		_begin_label.modulate.a = 0.55 + 0.45 * sin(_blink * 3.0)
		if Input.is_action_just_pressed("begin") or Input.is_action_just_pressed("interact"):
			close_briefing()
	elif Input.is_action_just_pressed("pause") and _big.text == "":
		set_paused_menu(not (_pause_menu != null and _pause_menu.visible))
	elif _map_overlay and Input.is_action_just_pressed("map") and _big.text == "" and not get_tree().paused:
		_map_overlay.visible = not _map_overlay.visible
	if _hint_time > 0.0:
		_hint_time -= delta
		if _hint_time < 1.0:
			_hint.modulate.a = maxf(0.0, _hint_time)
	_damage = maxf(0.0, _damage - delta * 1.5)
	_blood_age += delta
	if _blood_age > 2.5:
		_blood = maxf(0.0, _blood - delta * 0.3)
	_post_mat.set_shader_parameter("blood", _blood)
	_post_mat.set_shader_parameter("age", _blood_age)
	_post_mat.set_shader_parameter("hurt", clampf((60.0 - _health) / 60.0, 0.0, 1.0))
	_post_mat.set_shader_parameter("danger", _danger)
	_vignette_mat.set_shader_parameter("damage", _damage)
	_vignette_mat.set_shader_parameter("danger", _danger)
