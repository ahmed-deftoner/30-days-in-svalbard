extends Node
## Throwaway driver for Day 15. Usage: --  <scenario>
var day: Node
var t := 0.0
var phase := 0
var scen := "ladder"
var log_t := 0.0
var mark := 0.0
var shot_dir := "C:/Users/OTS/AppData/Local/Temp/claude/s/836656454838/scratchpad/"

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		scen = args[0]
	day = (load("res://scenes/day_15.tscn") as PackedScene).instantiate()
	add_child(day)
	print("SCEN ", scen)

func p() -> Player:
	return day.player

func feet() -> float:
	return p().global_position.y

func release_all() -> void:
	for a in ["move_forward", "move_back", "interact", "crouch", "sprint", "move_left", "move_right"]:
		Input.action_release(a)

func face(pos: Vector3) -> void:
	var to: Vector3 = pos - p().global_position
	p().rotation.y = atan2(-to.x, -to.z)

func place(pos: Vector3) -> void:
	p().global_position = pos
	p().velocity = Vector3.ZERO

func start_chase_setup() -> void:
	# Jump straight to the end of the reveal: elder spawned, player at the ladder foot.
	day._on_reached_top()
	day._on_binoculars(null)
	day._t = 30.0
	day._beat = 2
	day._process_looking()   # spawns the elder
	day._t = 99.0
	day._process_looking()
	day._go(day.Step.DESCEND)
	var el: Elder = day.elder
	el.global_position = NavigationServer3D.map_get_closest_point(day.get_world_3d().navigation_map, day.lurk_spot)
	el.hold()

func _process(delta: float) -> void:
	t += delta
	if day.hud == null:
		return
	if t < 1.0:
		return
	if get_tree().paused and phase == 0:
		day.hud.close_briefing()
		phase = 1
		mark = t
		return
	match scen:
		"ladder": _ladder()
		"standstill": _standstill()
		"hide": _hide()
		"run": _run()
		"complete": _complete()
		"shot": _shot()

func done(msg: String) -> void:
	print("RESULT ", scen, ": ", msg)
	release_all()
	get_tree().quit()

# ------------------------------------------------------------------ ladder
func _ladder() -> void:
	var l: Ladder = day.ladder
	match phase:
		1:
			place(l.global_position + Vector3(-1.5, 0.1, 0))
			face(l.global_position + Vector3(5, 0, 0))
			Input.action_press("move_forward")
			phase = 2
			mark = t
		2:
			if t - log_t > 1.0:
				log_t = t
				print("  t=%.1f feet=%.2f climbing=%s pos=%s step=%d" % [t - mark, feet(), l.climbing, p().global_position, day.step])
			if feet() > 12.9 and p().is_on_floor() and not l.climbing:
				print("  TOP reached in %.1fs at %s, step=%d" % [t - mark, p().global_position, day.step])
				release_all()
				phase = 3
				mark = t
			elif t - mark > 20.0:
				done("FAIL could not climb, feet=%.2f" % feet())
		3:
			if t - mark > 1.0:
				# Walk west off the deck through the railing gap, then hold S.
				face(l.global_position + Vector3(-5, 13, 0))
				Input.action_press("move_forward")
				phase = 4
				mark = t
		4:
			if l.climbing:
				release_all()
				Input.action_press("move_back")
				print("  caught on ladder at feet=%.2f" % feet())
				phase = 5
				mark = t
			elif t - mark > 5.0:
				done("FAIL did not grab ladder walking off, feet=%.2f pos=%s" % [feet(), p().global_position])
		5:
			if t - log_t > 1.0:
				log_t = t
				print("  down t=%.1f feet=%.2f climbing=%s" % [t - mark, feet(), l.climbing])
			if feet() < 0.2 and p().is_on_floor() and not l.climbing:
				done("OK down in %.1fs, pos=%s" % [t - mark, p().global_position])
			elif t - mark > 15.0:
				done("FAIL stuck descending feet=%.2f" % feet())

# -------------------------------------------------------------- standstill
func _standstill() -> void:
	match phase:
		1:
			start_chase_setup()
			place(day.ladder.global_position + Vector3(-1.5, 0.1, 0))
			phase = 2
			mark = t
		2:
			var el: Elder = day.elder
			if t - log_t > 1.0:
				log_t = t
				print("  t=%.1f step=%d mode=%d dist=%.1f speed=%.2f" % [t - mark, day.step, el.mode, el.global_position.distance_to(p().global_position), el._speed])
			if p().dead:
				done("OK caught after %.1fs, day_over=%s" % [t - mark, day.day_over])
			elif t - mark > 30.0:
				done("FAIL still alive after 30s")

# -------------------------------------------------------------------- hide
var zone_pos := Vector3.ZERO
func _hide() -> void:
	var el: Elder = day.elder
	match phase:
		1:
			start_chase_setup()
			place(day.ladder.global_position + Vector3(-1.5, 0.1, 0))
			phase = 2
			mark = t
		2:
			# Find the pump house hide zone, crawl under it once the chase starts.
			if day.step == day.Step.CHASE:
				for z in get_tree().get_nodes_in_group("hide_zones"):
					var a := z as Area3D
					if a.global_position.distance_to(p().global_position) < 12.0:
						zone_pos = a.global_position
				print("  zone at ", zone_pos)
				Input.action_press("crouch")
				place(Vector3(zone_pos.x, 0.1, zone_pos.z))
				phase = 3
				mark = t
		3:
			if t - log_t > 1.0:
				log_t = t
				print("  t=%.1f mode=%d dist=%.1f hidden=%s zones=%d hp=%.0f" % [t - mark, el.mode, el.global_position.distance_to(p().global_position), p().is_hidden(), p().hide_zones, p().health])
			if p().dead:
				done("FAIL died under the house at %.1fs" % (t - mark))
			elif t - mark > 40.0:
				done("OK alive under the house after 40s, mode=%d" % el.mode)

# ---------------------------------------------------------------- complete
func _complete() -> void:
	match phase:
		1:
			start_chase_setup()
			place(day.ladder.global_position + Vector3(-1.5, 0.1, 0))
			phase = 2
			mark = t
		2:
			if day.step == day.Step.CHASE:
				var porch: Vector3 = day.attic["porch"]
				place(porch + Vector3(0, 0.2, 0))
				phase = 3
				mark = t
		3:
			if t - mark > 0.5:
				day.home_it.interacted.emit(day.home_it)
				phase = 4
		4:
			done("day_over=%s elder_seen=%s den=%s saved_day=%d" % [day.day_over, GameState.flags.get("elder_seen"), GameState.flags.get("den_spotted"), GameState.day])

# --------------------------------------------------------------- run (bot)
var route: Array = []
var ri := 0
var hide_until := 0.0
var bot
func _run() -> void:
	match phase:
		1:
			start_chase_setup()
			place(day.ladder.global_position + Vector3(-1.5, 0.1, 0))
			phase = 2
		2:
			if day.step == day.Step.CHASE:
				bot = load("res://test/d15_bot.gd").new()
				bot.day = day
				phase = 3
				mark = t
		3:
			var r: String = bot.step(get_process_delta_time(), t - mark)
			if r != "":
				done(r)
			elif t - mark > 240.0:
				done("TIMEOUT")

# ------------------------------------------------------------------ shots
func snap(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(shot_dir + "d15_" + name + ".png")
	print("  shot ", name)

func _shot() -> void:
	var el: Elder = day.elder
	match phase:
		1:
			place(day.ladder.global_position + Vector3(-12, 0.1, 10))
			face(day.tower + Vector3(0, 0, 0))
			p().head.rotation.x = 0.45
			phase = 2
			mark = t
		2:
			if t - mark > 2.0:
				snap("tower")
				day._on_reached_top()
				var bp: Vector3 = day.binoc_it.global_position
				var out: Vector3 = (bp - day.tower)
				out.y = 0.0
				place(Vector3(bp.x, 13.1, bp.z) - out.normalized() * 0.7)
				face(day.hotel["pos"])
				p().head.rotation.x = -0.15
				phase = 3
				mark = t
		3:
			if t - mark > 1.5:
				snap("deck")
				day._on_binoculars(null)
				phase = 4
				mark = t
		4:
			if t - mark > 4.0 and t - mark < 4.1:
				snap("binoculars")
			if day.step == day.Step.REVEAL and t - mark > 13.5:
				snap("reveal")
				phase = 5
				mark = t
		5:
			if t - mark > 4.0:
				snap("reveal_roar")
				# Close-up on the ground.
				day._go(day.Step.TOP)
				var g := NavigationServer3D.map_get_closest_point(day.get_world_3d().navigation_map, Vector3(30, 0, 30))
				el.global_position = g
				el.hold()
				el.stare_at(p())
				place(g + Vector3(0, 0.1, -5.5))
				face(g + Vector3(0, 0, 0))
				el._yaw = atan2(0.0, 1.0)
				el.rotation.y = el._yaw
				p().head.rotation.x = 0.12
				p().flashlight_on = true
				phase = 6
				mark = t
		6:
			if t - mark > 2.5:
				snap("elder_front")
				el.stare_at(null)
				place(el.global_position + Vector3(5.0, 0.1, -1.0))
				face(el.global_position + Vector3(0, 1.4, 0))
				p().head.rotation.x = 0.1
				phase = 7
				mark = t
		7:
			if t - mark > 1.5:
				snap("elder_side")
				el.set_physics_process(false)
				el.mode = Elder.Mode.CHASE
				el.velocity = Vector3(0, 0, 6.0)
				phase = 8
				mark = t
		8:
			if t - mark > 1.3:
				snap("elder_gallop")
				done("shots taken")
