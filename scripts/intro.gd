extends Node3D
## Narrated opening: a slow camera pass over the town while captions set the
## scene, the lights die, something crosses the street, then the title card
## and Day 1. Space / Enter / Esc skips.

const LINES := [
	# [text, seconds on screen]
	["SVALBARD.   78° NORTH.", 4.0],
	["An island closer to the North Pole than to Oslo. A coal town of eleven hundred people, wedged between the mountains and the fjord.", 7.0],
	["Since November the sun has not come up. The locals call it mørketid. The dark time.", 6.5],
	["Every year, on the eighth of March, the first light reaches the steps of the old hospital, and the whole town goes out to meet it.", 7.5],
	["On the sixth of February a storm closed the airport. The phones went the same night.", 6.5],
	["Then the lights went out.", 4.5],
	["Something came in with the dark. It walks like us. It knows every house in town.", 7.0],
	["Thirty days until the sun reaches the steps.", 5.5],
]

# Camera keyframes: [position, look-at, seconds to reach]
const SHOTS := [
	[Vector3(-120, 70, 140), Vector3(0, 0, 0), 0.0],
	[Vector3(-60, 45, 90), Vector3(0, 0, 0), 11.0],
	[Vector3(30, 30, 60), Vector3(0, 0, 0), 13.0],
	[Vector3(14, 9, 40), Vector3(0, 2, 10), 12.0],
	[Vector3(3, 2.2, 22), Vector3(0, 1.6, 0), 10.0],
	[Vector3(1.5, 1.7, 14), Vector3(0, 1.4, -6), 9.0],
]

var _cam: Camera3D
var _caption: Label
var _title: Label
var _skip_hint: Label
var _fade: ColorRect
var _town: Town
var _lights: Array[Light3D] = []
var _ghoul: Vampire
var _done := false
var _look: Vector3 = SHOTS[0][1]


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_build_world()
	_build_ui()
	_run()


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.015, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.45, 0.6)
	env.ambient_light_energy = 0.12
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.03, 0.05, 0.08)
	env.fog_density = 0.008
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.01
	env.glow_enabled = true
	env.glow_intensity = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.7, 0.95)
	moon.light_energy = 0.1
	moon.rotation_degrees = Vector3(-30, 40, 0)
	add_child(moon)

	_town = Town.new()
	add_child(_town)
	_town.build()
	_town.scatter_dressing(21, 6, 2, 0, [Vector3(0, 0, 20)])
	var aurora := Aurora.new()
	aurora.intensity = 0.8
	add_child(aurora)

	# Before the blackout: street lamps and windows lit along Front Street.
	for i in 9:
		var lz := 66.0 - i * 15.0
		var lx := 6.8 if i % 2 == 0 else -6.8
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.62, 0.28)
		l.light_energy = 2.0
		l.omni_range = 14.0
		l.position = Vector3(lx - signf(lx) * 1.0, 5.2, lz)
		add_child(l)
		_lights.append(l)

	_cam = Camera3D.new()
	_cam.fov = 55
	_cam.far = 900
	add_child(_cam)
	_cam.current = true
	_cam.position = SHOTS[0][0]
	_cam.look_at(SHOTS[0][1], Vector3.UP)

	add_child(Ambience.new())
	var snow := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30, 1, 30)
	pm.direction = Vector3(0.3, -1, 0.1)
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3(0.5, -0.5, 0)
	snow.process_material = pm
	snow.amount = 3000
	snow.lifetime = 7.0
	snow.preprocess = 7.0
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.06)
	var sm := StandardMaterial3D.new()
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.albedo_color = Color(0.85, 0.88, 0.95)
	q.material = sm
	snow.draw_pass_1 = q
	snow.visibility_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 40, 80))
	snow.position = Vector3(0, 14, 0)
	_cam.add_child(snow)


func _build_ui() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		bar.custom_minimum_size = Vector2(0, 110)
		if not top:
			bar.offset_top = -110
		ui.add_child(bar)
	_caption = Label.new()
	_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 0)
	_caption.offset_top = -190
	_caption.offset_bottom = -120
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_font_size_override("font_size", 26)
	_caption.add_theme_color_override("font_color", Color(0.86, 0.88, 0.92))
	_caption.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_caption.add_theme_constant_override("shadow_offset_y", 2)
	_caption.offset_left = 220
	_caption.offset_right = -220
	ui.add_child(_caption)
	_title = Label.new()
	_title.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Georgia", "Palatino Linotype", "Times New Roman", "DejaVu Serif", "serif"])
	_title.add_theme_font_override("font", font)
	_title.add_theme_font_size_override("font_size", 84)
	_title.add_theme_color_override("font_color", Color(0.88, 0.9, 0.95))
	_title.add_theme_color_override("font_shadow_color", Color(0.45, 0.02, 0.02, 0.9))
	_title.add_theme_constant_override("shadow_offset_y", 5)
	_title.text = "GHOULS OF SVALBARD"
	_title.modulate.a = 0.0
	ui.add_child(_title)
	_skip_hint = Label.new()
	_skip_hint.text = "SPACE to skip"
	_skip_hint.add_theme_font_size_override("font_size", 14)
	_skip_hint.add_theme_color_override("font_color", Color(0.5, 0.52, 0.58))
	_skip_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 40)
	ui.add_child(_skip_hint)
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_fade)


func _run() -> void:
	var t := create_tween()
	t.tween_property(_fade, "color:a", 0.0, 2.5)
	_camera_path()
	await get_tree().create_timer(1.5).timeout
	for i in LINES.size():
		if _done:
			return
		if i == 5:
			_blackout()
		if i == 6:
			_ghoul_crosses()
		await _show_line(LINES[i][0], LINES[i][1])
	if _done:
		return
	_end()


func _camera_path() -> void:
	var t := create_tween()
	for i in range(1, SHOTS.size()):
		var dur: float = SHOTS[i][2]
		t.tween_property(_cam, "position", SHOTS[i][0], dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		t.parallel().tween_property(self, "_look", SHOTS[i][1], dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _process(_delta: float) -> void:
	_cam.look_at(_look, Vector3.UP)


func _show_line(text: String, seconds: float) -> void:
	_caption.text = text
	_caption.visible_ratio = 0.0
	_caption.modulate.a = 1.0
	var t := create_tween()
	t.tween_property(_caption, "visible_ratio", 1.0, minf(seconds * 0.45, text.length() * 0.035))
	await get_tree().create_timer(seconds - 0.8).timeout
	var f := create_tween()
	f.tween_property(_caption, "modulate:a", 0.0, 0.7)
	await f.finished


## The lights die street by street, south to north... except it's the other way.
func _blackout() -> void:
	for i in range(_lights.size() - 1, -1, -1):
		var l := _lights[i]
		var t := create_tween()
		t.tween_interval(0.25 * (_lights.size() - i))
		t.tween_property(l, "light_energy", 3.0, 0.05)
		t.tween_property(l, "light_energy", 0.0, 0.15)
	var hum := AudioStreamPlayer.new()
	hum.stream = Sfx.get_stream("day01_generator")
	hum.pitch_scale = 0.6
	hum.volume_db = -6
	add_child(hum)
	hum.play()
	var ht := create_tween()
	ht.tween_property(hum, "pitch_scale", 0.2, 2.0)
	ht.parallel().tween_property(hum, "volume_db", -40.0, 2.0)


## A figure crosses the far end of the street, stops, and turns its head.
func _ghoul_crosses() -> void:
	_ghoul = Vampire.new()
	_ghoul.position = Vector3(-7, 0, -8)
	add_child(_ghoul)
	_ghoul.set_physics_process(false)
	_ghoul.rotation.y = -PI / 2.0
	var t := create_tween()
	t.tween_method(func(x: float):
		_ghoul.position.x = x
		_ghoul.velocity = Vector3(1.6, 0, 0), -7.0, 0.0, 4.0)
	t.tween_callback(func():
		_ghoul.velocity = Vector3.ZERO
		_ghoul.rotation.y = 0.0
		_ghoul._say(["shriek"], 0.0))
	t.tween_interval(1.2)
	t.tween_method(func(x: float):
		_ghoul.position.x = x
		_ghoul.velocity = Vector3(3.0, 0, 0), 0.0, 9.0, 3.0)


func _end() -> void:
	_caption.text = ""
	var t := create_tween()
	t.tween_property(_title, "modulate:a", 1.0, 2.0)
	t.tween_interval(2.5)
	t.tween_property(_fade, "color:a", 1.0, 1.5)
	await t.finished
	_go()


func _go() -> void:
	if _done:
		return
	_done = true
	GameState.goto_day(1)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("begin") or event.is_action_pressed("pause") or event.is_action_pressed("interact"):
		_go()
