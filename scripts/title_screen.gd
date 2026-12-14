extends Node3D
## Home screen: the town from above under the northern lights, slowly circling,
## with Continue / New game / Select day / Settings / Quit.

const TITLE := "GHOULS OF SVALBARD"
const TAGLINE := "78° north.  Thirty days until the sun comes back."

var _cam: Camera3D
var _angle := 0.6
var _ui: CanvasLayer
var _main_menu: VBoxContainer
var _days_menu: VBoxContainer
var _settings_menu: VBoxContainer
var _shriek: AudioStreamPlayer
var _shriek_t := 9.0
var _title_font: SystemFont
var _col: VBoxContainer
var _login: VBoxContainer
var _user_edit: LineEdit
var _pass_edit: LineEdit
var _status: Label
var _account: Label
var _busy := false


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_world()
	_build_ui()
	_start_flow()


## Online: restore last session or show the login. Offline: straight to the menu.
func _start_flow() -> void:
	if not Cloud.enabled():
		_account.text = "Offline mode: progress saves on this PC"
		_show_menus()
		return
	if Cloud.signed_in_now():
		_on_signed_in()
		return
	_status.text = "Connecting..."
	_login.visible = true
	_set_login_enabled(false)
	if await Cloud.restore_session():
		await _on_signed_in()
	else:
		_status.text = ""
		_set_login_enabled(true)
		_user_edit.grab_focus()


func _on_signed_in() -> void:
	_status.text = "Loading your save..."
	await GameState.sync_from_cloud()
	_login.visible = false
	_account.text = "Signed in as %s" % Cloud.username
	_show_menus()


func _show_menus() -> void:
	_rebuild_main_menu()
	_rebuild_days_menu()
	_show(_main_menu)


func _set_login_enabled(on: bool) -> void:
	for c in _login.find_children("*", "BaseButton", true, false):
		(c as BaseButton).disabled = not on
	_user_edit.editable = on
	_pass_edit.editable = on


func _do_login(create: bool) -> void:
	if _busy:
		return
	_busy = true
	_set_login_enabled(false)
	_status.add_theme_color_override("font_color", Color(0.7, 0.75, 0.82))
	_status.text = "Creating account..." if create else "Signing in..."
	var r: Dictionary
	if create:
		r = await Cloud.sign_up(_user_edit.text, _pass_edit.text)
	else:
		r = await Cloud.sign_in(_user_edit.text, _pass_edit.text)
	_busy = false
	if r["ok"]:
		_pass_edit.text = ""
		await _on_signed_in()
	else:
		_status.add_theme_color_override("font_color", Color(0.95, 0.45, 0.4))
		_status.text = r["error"]
		_set_login_enabled(true)


func _play_offline() -> void:
	_login.visible = false
	_account.text = "Playing offline: progress saves on this PC"
	GameState.refresh_unlocked()
	_show_menus()


func _sign_out() -> void:
	Cloud.sign_out()
	GameState.refresh_unlocked()
	for m in [_main_menu, _days_menu, _settings_menu]:
		m.visible = false
	_account.text = ""
	_status.text = ""
	_login.visible = true
	_set_login_enabled(true)
	_user_edit.grab_focus()


# ------------------------------------------------------------------ world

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
	env.fog_density = 0.006
	env.glow_enabled = true
	env.glow_intensity = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.7, 0.95)
	moon.light_energy = 0.12
	moon.rotation_degrees = Vector3(-30, 40, 0)
	add_child(moon)

	var town := Town.new()
	add_child(town)
	town.build()
	town.scatter_dressing(7, 8, 4, 0, [])
	var aurora := Aurora.new()
	aurora.intensity = 1.0
	add_child(aurora)

	_cam = Camera3D.new()
	_cam.fov = 60
	_cam.far = 900
	add_child(_cam)
	_cam.current = true

	var amb := Ambience.new()
	add_child(amb)
	_shriek = AudioStreamPlayer.new()
	_shriek.volume_db = -16.0
	add_child(_shriek)


func _process(delta: float) -> void:
	_angle += delta * 0.025
	_cam.position = Vector3(cos(_angle) * 85.0, 34.0, sin(_angle) * 85.0 - 5.0)
	_cam.look_at(Vector3(0, 4, -5), Vector3.UP)
	_shriek_t -= delta
	if _shriek_t <= 0.0:
		_shriek_t = randf_range(14.0, 28.0)
		_shriek.stream = Sfx.get_stream("shriek")
		_shriek.pitch_scale = randf_range(0.8, 1.0)
		_shriek.play()


# --------------------------------------------------------------------- UI

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	add_child(_ui)
	_title_font = SystemFont.new()
	_title_font.font_names = PackedStringArray(["Georgia", "Palatino Linotype", "Times New Roman", "DejaVu Serif", "serif"])

	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	float left = smoothstep(0.65, 0.0, UV.x);
	float v = smoothstep(0.3, 0.9, length(UV - vec2(0.5)) * 1.2);
	COLOR = vec4(0.0, 0.0, 0.02, clamp(left * 0.85 + v * 0.6, 0.0, 0.95));
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	shade.material = m
	_ui.add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 110)
	margin.add_theme_constant_override("margin_top", 120)
	margin.add_theme_constant_override("margin_bottom", 80)
	_ui.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	var title := Label.new()
	title.text = TITLE
	title.add_theme_font_override("font", _title_font)
	title.add_theme_font_size_override("font_size", 76)
	title.add_theme_color_override("font_color", Color(0.86, 0.9, 0.95))
	title.add_theme_color_override("font_shadow_color", Color(0.4, 0.02, 0.02, 0.8))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 4)
	col.add_child(title)
	var tag := Label.new()
	tag.text = TAGLINE
	tag.add_theme_font_size_override("font_size", 20)
	tag.add_theme_color_override("font_color", Color(0.55, 0.65, 0.75))
	col.add_child(tag)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 50)
	col.add_child(spacer)

	_col = col
	_build_login(col)

	_main_menu = VBoxContainer.new()
	_main_menu.add_theme_constant_override("separation", 6)
	_main_menu.visible = false
	col.add_child(_main_menu)

	_days_menu = VBoxContainer.new()
	_days_menu.add_theme_constant_override("separation", 6)
	_days_menu.visible = false
	col.add_child(_days_menu)

	_settings_menu = VBoxContainer.new()
	_settings_menu.add_theme_constant_override("separation", 10)
	_settings_menu.visible = false
	col.add_child(_settings_menu)
	_settings_menu.add_child(_slider("Mouse sensitivity", "mouse_sensitivity", 0.3, 2.5))
	_settings_menu.add_child(_slider("Volume", "volume", 0.0, 1.0))
	var fs := CheckButton.new()
	fs.text = "Fullscreen"
	fs.button_pressed = GameState.settings["fullscreen"]
	fs.add_theme_font_size_override("font_size", 20)
	fs.toggled.connect(func(on): GameState.settings["fullscreen"] = on; GameState.apply_settings(); GameState.save_settings())
	_settings_menu.add_child(fs)
	var ua := CheckButton.new()
	ua.text = "Unlock all days (testing)"
	ua.button_pressed = bool(GameState.settings.get("unlock_all", false))
	ua.add_theme_font_size_override("font_size", 20)
	ua.toggled.connect(func(on): GameState.settings["unlock_all"] = on; GameState.save_settings(); _rebuild_days_menu())
	_settings_menu.add_child(ua)
	_settings_menu.add_child(_button("Back", func(): _show(_main_menu)))

	var foot := Label.new()
	foot.text = "WASD move  ·  Shift sprint  ·  Ctrl crouch  ·  F torch  ·  E use  ·  Q group  ·  M map  ·  Esc menu"
	foot.add_theme_font_size_override("font_size", 14)
	foot.add_theme_color_override("font_color", Color(0.45, 0.5, 0.58))
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 30)
	foot.offset_left = 110
	_ui.add_child(foot)

	_account = Label.new()
	_account.add_theme_font_size_override("font_size", 16)
	_account.add_theme_color_override("font_color", Color(0.55, 0.62, 0.7))
	_account.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 30)
	_account.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_ui.add_child(_account)
	var ver := Label.new()
	ver.text = "v" + GameState.VERSION
	ver.add_theme_font_size_override("font_size", 14)
	ver.add_theme_color_override("font_color", Color(0.4, 0.44, 0.5))
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 30)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ui.add_child(ver)


func _build_login(col: VBoxContainer) -> void:
	_login = VBoxContainer.new()
	_login.add_theme_constant_override("separation", 10)
	_login.visible = false
	# Keep the form at its 380 px minimum instead of stretching across the screen.
	_login.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(_login)
	var head := Label.new()
	head.text = "Sign in to keep your progress"
	head.add_theme_font_size_override("font_size", 20)
	head.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82))
	_login.add_child(head)
	_user_edit = _field("Username", false)
	_pass_edit = _field("Password", true)
	_user_edit.text_submitted.connect(func(_t): _pass_edit.grab_focus())
	_pass_edit.text_submitted.connect(func(_t): _do_login(false))
	_login.add_child(_user_edit)
	_login.add_child(_pass_edit)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 16)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(380, 0)
	_login.add_child(_status)
	_login.add_child(_button("Sign in", func(): _do_login(false)))
	_login.add_child(_button("Create account", func(): _do_login(true)))
	_login.add_child(_button("Play offline", func(): _play_offline()))


func _field(placeholder: String, secret: bool) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(380, 42)
	e.add_theme_font_size_override("font_size", 20)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.04, 0.07, 0.85)
	box.border_width_bottom = 2
	box.border_color = Color(0.4, 0.45, 0.55)
	box.content_margin_left = 12
	e.add_theme_stylebox_override("normal", box)
	var focus := box.duplicate() as StyleBoxFlat
	focus.border_color = Color(0.75, 0.1, 0.08)
	e.add_theme_stylebox_override("focus", focus)
	return e


func _rebuild_main_menu() -> void:
	for c in _main_menu.get_children():
		c.queue_free()
	if GameState.has_save():
		var save := GameState.read_save()
		_main_menu.add_child(_button("Continue  -  Day %d" % int(save.get("day", 1)), func(): GameState.continue_game()))
	_main_menu.add_child(_button("New game", func(): GameState.new_game()))
	_main_menu.add_child(_button("Select day", func(): _show(_days_menu)))
	_main_menu.add_child(_button("Settings", func(): _show(_settings_menu)))
	if Cloud.signed_in_now():
		_main_menu.add_child(_button("Sign out", func(): _sign_out()))
	_main_menu.add_child(_button("Quit", func(): get_tree().quit()))


func _rebuild_days_menu() -> void:
	for c in _days_menu.get_children():
		c.queue_free()
	var titles := ["Last Light", "The Stranger", "The Diner", "Boarded Up", "Hush", "Cold", "Dead Air", "Bitten", "Bait", "Pharmacy", "The Last Dog", "The Long Night", "Lost Children", "Smoke", "The Elder"]
	# Columns of 10 so 30 days still fit on a 1080p screen.
	var grid := GridContainer.new()
	grid.columns = ceili(GameState.LAST_DAY / 10.0)
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 2)
	_days_menu.add_child(grid)
	var rows := mini(10, GameState.LAST_DAY)
	# Fill column by column: day 1-10 in the first, 11-20 in the second...
	for row in rows:
		for col in grid.columns:
			var n := col * 10 + row + 1
			if n > GameState.LAST_DAY:
				grid.add_child(Control.new())
				continue
			var open := GameState.is_day_unlocked(n)
			var label: String = "Day %d  -  %s" % [n, titles[n - 1] if n - 1 < titles.size() else "?"] if open else "Day %d  -  locked" % n
			var b := _button(label, func(): GameState.start_fresh(n))
			b.disabled = not open and not OS.is_debug_build()
			grid.add_child(b)
	_days_menu.add_child(_button("Back", func(): _show(_main_menu)))


func _show(menu: Control) -> void:
	for m in [_main_menu, _days_menu, _settings_menu]:
		m.visible = m == menu
	for c in menu.get_children():
		if c is Button and not (c as Button).disabled and not c.is_queued_for_deletion():
			(c as Button).grab_focus.call_deferred()
			break


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(380, 44)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.88))
	b.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.88))
	b.add_theme_color_override("font_disabled_color", Color(0.35, 0.37, 0.4))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.content_margin_left = 16
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(0.35, 0.03, 0.03, 0.45)
	hover.border_width_left = 4
	hover.border_color = Color(0.75, 0.1, 0.08)
	hover.content_margin_left = 16
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("focus", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("disabled", normal)
	b.pressed.connect(cb)
	return b


func _slider(label: String, key: String, lo: float, hi: float) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(220, 0)
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82))
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = float(GameState.settings[key])
	s.custom_minimum_size = Vector2(220, 30)
	s.value_changed.connect(func(v): GameState.settings[key] = v; GameState.apply_settings(); GameState.save_settings())
	row.add_child(s)
	return row
