extends CanvasLayer
class_name ChoiceMenu
## Modal choice panel for story decisions (first used by Day 8; Days 29+ reuse it).
##
## Usage:
##     var menu := ChoiceMenu.open(self, "Ingrid is turning. What do you do?", [
##         "Do it yourself.",
##         {"id": "shed", "label": "Lock them in the shed.", "detail": "Out through the yard."},
##         {"id": "wait", "label": "Not yet.", "disabled": false},
##     ], "BEFORE MIDNIGHT")
##     var picked: int = await menu.chosen          # or menu.chosen.connect(_on_choice)
##     # menu.last_id holds the picked option's id ("0", "shed", "wait", ...)
##
## open(parent, prompt, options, title := "", pause_world := true) -> ChoiceMenu
##   parent       any node in the scene; the menu adds itself under it.
##   prompt       body text (wraps; a few short paragraphs read best).
##   options      1-4 entries. Each is a String (the label; id = its index as a
##                String) or a Dictionary:
##                  "label"    String   button text (required)
##                  "id"       String   returned in last_id / the signal
##                  "detail"   String   small grey line under the button
##                  "disabled" bool     shown greyed out, can't be picked
##   title        big heading above the prompt ("" hides it).
##   pause_world  true: pauses the SceneTree while open (the clock stops).
##                false: the world keeps running; only the player is frozen.
##
## Signal chosen(index: int, id: String) fires once, after the menu has closed,
## unpaused/unfrozen what it paused/froze and recaptured the mouse.
## Picking: number keys 1-4 (top row or keypad), mouse click, or arrow keys +
## Enter/Space on the focused button. There is no cancel: if a choice can be
## put off, offer it as an option ("Not yet").
## Esc still opens the HUD pause menu; this panel hides underneath it and comes
## back (and re-pauses) when the player resumes.
## The look matches GameHud's pause menu: dimmed screen, pale title, plain buttons.

signal chosen(index: int, id: String)

const MAX_OPTIONS := 4

var prompt := ""
var title := ""
var options: Array = []
var pause_world := true
var last_index := -1
var last_id := ""

var _root: Control
var _buttons: Array[Button] = []
var _ids: Array[String] = []
var _enabled: Array[bool] = []
var _was_paused := false
var _froze: Player = null
var _done := false


static func open(parent: Node, prompt_text: String, opts: Array, title_text := "", pause := true) -> ChoiceMenu:
	var m := ChoiceMenu.new()
	m.prompt = prompt_text
	m.options = opts
	m.title = title_text
	m.pause_world = pause
	parent.add_child(m)
	return m


func _ready() -> void:
	layer = 11                                  # above the HUD (10)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_was_paused = get_tree().paused
	if pause_world:
		get_tree().paused = true
	else:
		var p := get_tree().get_first_node_in_group("player") as Player
		if p and not p.frozen:
			p.frozen = true
			_froze = p
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(620, 0)
	col.add_theme_constant_override("separation", 12)
	center.add_child(col)
	if title != "":
		var t := _text(title, 34, Color(0.85, 0.87, 0.92))
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(t)
	var body := _text(prompt, 18, Color(0.82, 0.82, 0.8))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(620, 0)
	col.add_child(body)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	col.add_child(gap)

	for i in mini(options.size(), MAX_OPTIONS):
		var o: Variant = options[i]
		var label := ""
		var id := str(i)
		var detail := ""
		var enabled := true
		if o is Dictionary:
			var od: Dictionary = o
			label = str(od.get("label", "?"))
			id = str(od.get("id", id))
			detail = str(od.get("detail", ""))
			enabled = not bool(od.get("disabled", false))
		else:
			label = str(o)
		var b := Button.new()
		b.text = "%d    %s" % [i + 1, label]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(620, 46)
		b.add_theme_font_size_override("font_size", 20)
		b.focus_mode = Control.FOCUS_ALL
		b.disabled = not enabled
		var idx := i
		b.pressed.connect(func(): _pick(idx))
		col.add_child(b)
		if detail != "":
			var dl := _text(detail, 15, Color(0.55, 0.6, 0.7))
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			dl.custom_minimum_size = Vector2(620, 0)
			col.add_child(dl)
		_buttons.append(b)
		_ids.append(id)
		_enabled.append(enabled)
	var keys := _text("Press 1-%d or click" % _buttons.size(), 15, Color(0.95, 0.85, 0.6, 0.8))
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(keys)
	for b in _buttons:
		if not b.disabled:
			b.grab_focus.call_deferred()
			break


func _text(t: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _input(event: InputEvent) -> void:
	if _done or not _root.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		var n := -1
		if k >= KEY_1 and k <= KEY_4:
			n = k - KEY_1
		elif k >= KEY_KP_1 and k <= KEY_KP_4:
			n = k - KEY_KP_1
		if n >= 0 and n < _buttons.size():
			get_viewport().set_input_as_handled()
			_pick(n)


## Pick an option from code (tests, timeouts). Ignored if disabled or already picked.
func pick(index: int) -> void:
	_pick(index)


func _pick(index: int) -> void:
	if _done or index < 0 or index >= _buttons.size() or not _enabled[index]:
		return
	_done = true
	last_index = index
	last_id = _ids[index]
	if pause_world:
		get_tree().paused = _was_paused
	if _froze and is_instance_valid(_froze):
		_froze.frozen = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	queue_free()
	chosen.emit(index, last_id)


func _process(_delta: float) -> void:
	if _done:
		return
	# Hide under the HUD pause menu; when it resumes (and unpauses), take over again.
	var hud := get_tree().get_first_node_in_group("hud")
	var pm: Variant = hud.get("_pause_menu") if hud else null
	var under_pause := pm is Control and (pm as Control).visible
	_root.visible = not under_pause
	if not under_pause:
		if pause_world and not get_tree().paused:
			get_tree().paused = true
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
