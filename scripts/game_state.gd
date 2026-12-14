extends Node
## Autoload "GameState": what carries from one day to the next.
## A day can be started on its own (F1-F5 in debug builds); each day should then
## call ensure_defaults() so it has sensible state to read.

const LAST_DAY := 15

var day := 1
## Names of survivors who are alive and with the group.
var survivors: Array[String] = []
## Free-form story flags, e.g. flags["jonas_joined"] = true.
var flags := {}
var food := 6
var fuel := 2
## Bear spray uses left (each can holds 2).
var spray := 0
const SPRAY_MAX := 6

var _snapshot := {}

## Highest day the player has reached (for the home screen's day select).
var unlocked := 1
## unlock_all: testing switch (Settings menu). Every day can be picked in
## Select day and F1-F10 jump days in game, even in exported builds. It is
## stored in settings.json on this PC only; the save and `unlocked` stay as is.
var settings := {"mouse_sensitivity": 1.0, "volume": 0.8, "fullscreen": true, "unlock_all": false}

const VERSION := "0.4.0"
const SAVE_PATH := "user://save.json"           # offline / guest save
const SETTINGS_PATH := "user://settings.json"
const TITLE_SCENE := "res://scenes/title.tscn"
const INTRO_SCENE := "res://scenes/intro.tscn"


func _ready() -> void:
	_setup_input()
	load_settings()
	apply_settings()
	refresh_unlocked()


func is_day_unlocked(n: int) -> bool:
	return n <= unlocked or bool(settings.get("unlock_all", false))


func refresh_unlocked() -> void:
	var save := read_save()
	unlocked = int(save.get("unlocked", 1)) if not save.is_empty() else 1


# ----------------------------------------------------------------- saves

## Each signed-in player has their own local copy; guests share save.json.
func save_path() -> String:
	if Cloud.signed_in_now():
		return "user://save_%s.json" % Cloud.username
	return SAVE_PATH


func has_save() -> bool:
	return FileAccess.file_exists(save_path())


func read_save() -> Dictionary:
	if not has_save():
		return {}
	var f := FileAccess.open(save_path(), FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	return data if data is Dictionary else {}


## Saves "resume at the start of day n with this state".
func save_progress(resume_day: int) -> void:
	unlocked = maxi(unlocked, resume_day)
	var data := {"day": resume_day, "unlocked": unlocked, "survivors": survivors, "flags": flags, "food": food, "fuel": fuel, "spray": spray,
		"version": VERSION, "saved_at": Time.get_datetime_string_from_system(true)}
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	Cloud.push_save(data)


## After signing in: the cloud copy wins if it is further along than this PC's copy.
func sync_from_cloud() -> void:
	var cloud := await Cloud.pull_save()
	var local := read_save()
	var best := local
	if not cloud.is_empty() and int(cloud.get("unlocked", 1)) >= int(local.get("unlocked", 0)):
		best = cloud
		FileAccess.open(save_path(), FileAccess.WRITE).store_string(JSON.stringify(cloud))
	elif not local.is_empty():
		Cloud.push_save(local)
	unlocked = int(best.get("unlocked", 1)) if not best.is_empty() else 1


func continue_game() -> void:
	var data := read_save()
	if data.is_empty():
		new_game()
		return
	survivors.assign(data.get("survivors", []))
	flags = data.get("flags", {})
	food = int(data.get("food", 6))
	fuel = int(data.get("fuel", 2))
	spray = int(data.get("spray", 0))
	goto_day(clampi(int(data.get("day", 1)), 1, LAST_DAY))


## Fresh start: the narrated intro, then Day 1.
func new_game() -> void:
	survivors.clear()
	flags.clear()
	food = 6
	fuel = 2
	spray = 0
	day = 1
	get_tree().paused = false
	get_tree().change_scene_to_file(INTRO_SCENE)


func goto_title() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(TITLE_SCENE)


# -------------------------------------------------------------- settings

func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var data = JSON.parse_string(FileAccess.open(SETTINGS_PATH, FileAccess.READ).get_as_text())
	if data is Dictionary:
		for k in data:
			settings[k] = data[k]


func save_settings() -> void:
	FileAccess.open(SETTINGS_PATH, FileAccess.WRITE).store_string(JSON.stringify(settings))


func apply_settings() -> void:
	var vol: float = settings["volume"]
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(vol, 0.0001)))
	if DisplayServer.get_name() != "headless":
		var fs: bool = settings["fullscreen"]
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fs else DisplayServer.WINDOW_MODE_WINDOWED)


## Called by DayBase when a day starts, so a retry restores this state.
func begin_day(n: int) -> void:
	day = n
	_snapshot = {"survivors": survivors.duplicate(), "flags": flags.duplicate(true), "food": food, "fuel": fuel, "spray": spray}
	save_progress(n)


func restore_snapshot() -> void:
	if _snapshot.is_empty():
		return
	survivors.assign(_snapshot["survivors"])
	flags = (_snapshot["flags"] as Dictionary).duplicate(true)
	food = _snapshot["food"]
	fuel = _snapshot["fuel"]
	spray = int(_snapshot.get("spray", 0))


## Fill in plausible state when a day is launched directly for testing.
func ensure_defaults(for_day: int) -> void:
	if for_day >= 2 and not flags.has("spray_found"):
		flags["spray_found"] = true
		spray = maxi(spray, 2)
	if for_day >= 4 and survivors.is_empty():
		survivors.assign(["Marit", "Henrik", "Ingrid", "Ruiz"])
	if for_day >= 5 and not flags.has("jonas_joined"):
		flags["jonas_joined"] = true
		if not survivors.has("Jonas"):
			survivors.append("Jonas")
	# Days 6-10: what a player jumping straight in is assumed to have done.
	if for_day >= 6 and not flags.has("attic_safehouse"):
		flags["attic_safehouse"] = true
	if for_day >= 7 and not flags.has("fuel_run"):
		flags["fuel_run"] = true
		fuel = maxi(fuel, 3)
	if for_day >= 8 and not flags.has("radio_static"):
		flags["radio_static"] = true
	if for_day >= 9 and not flags.has("bitten_choice"):
		# Day 8 default: Ingrid was bitten and locked in the shed.
		flags["bitten_name"] = "Ingrid"
		flags["bitten_choice"] = "shed"
		survivors.erase("Ingrid")
	if for_day >= 10 and not flags.has("school_reached"):
		flags["school_reached"] = true
	# Days 11-15.
	if for_day >= 11 and not flags.has("pharmacy_raided"):
		flags["pharmacy_raided"] = true
		flags["antibiotics"] = true
		flags["bandages"] = true
	if for_day >= 12 and not flags.has("has_dog"):
		flags["has_dog"] = true
		flags["dog_name"] = DOG_NAME
	if for_day >= 13 and not flags.has("long_night_survived"):
		flags["long_night_survived"] = true
	if for_day >= 14 and not flags.has("kids_found"):
		flags["kids_found"] = true
		for k in KIDS:
			if not survivors.has(k):
				survivors.append(k)
	if for_day >= 15 and not flags.has("east_lane_burned"):
		flags["east_lane_burned"] = true
		flags["haugens_rescued"] = true
		for h in HAUGENS:
			if not survivors.has(h):
				survivors.append(h)


## Cast introduced in Days 11-15 (original names; see HANDOFF §9 / §15).
const DOG_NAME := "Skygge"                 # the last sled dog (Day 11)
const KIDS := ["Nora", "Sander"]           # the doc's Nell and Sam (Day 13)
const HAUGENS := ["Tor Haugen", "Liv Haugen"]   # the doc's Kowalski family (Day 14)


## Supplies run down between days (Act II onward). DayBase.complete_day calls
## this for days >= 6: one food per 3 mouths (you included), one fuel per day.
## Running out sets flags["hungry"] / flags["cold"], and DayBase then starts the
## next day with 15 less health for each.
func daily_upkeep() -> void:
	var mouths := survivors.size() + 1
	if flags.get("has_dog", false) and not flags.get("dog_dead", false):
		mouths += 1    # the dog eats too
	food = maxi(0, food - ceili(mouths / 3.0))
	fuel = maxi(0, fuel - 1)
	flags["hungry"] = food <= 0
	flags["cold"] = fuel <= 0


func day_scene(n: int) -> String:
	return "res://scenes/day_%02d.tscn" % n


func goto_day(n: int) -> void:
	if n > LAST_DAY or not ResourceLoader.exists(day_scene(n)):
		return
	day = n
	get_tree().paused = false
	get_tree().change_scene_to_file(day_scene(n))


func retry_day() -> void:
	restore_snapshot()
	get_tree().paused = false
	get_tree().reload_current_scene()


## Debug: start any day fresh.
func start_fresh(n: int) -> void:
	survivors.clear()
	flags.clear()
	food = 6
	fuel = 2
	spray = 0
	ensure_defaults(n)
	goto_day(n)


func _setup_input() -> void:
	var map := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"sprint": [KEY_SHIFT], "crouch": [KEY_CTRL, KEY_C], "flashlight": [KEY_F],
		"interact": [KEY_E], "restart": [KEY_R], "pause": [KEY_ESCAPE],
		"map": [KEY_M, KEY_TAB], "begin": [KEY_SPACE, KEY_ENTER], "command": [KEY_Q], "breath": [KEY_V], "spray": [KEY_X],
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for key in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
		if action == "spray":
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_RIGHT
			InputMap.action_add_event(action, mb)
