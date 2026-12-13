extends Node
## Autoload "GameState": what carries from one day to the next.
## A day can be started on its own (F1-F5 in debug builds); each day should then
## call ensure_defaults() so it has sensible state to read.

const LAST_DAY := 5

var day := 1
## Names of survivors who are alive and with the group.
var survivors: Array[String] = []
## Free-form story flags, e.g. flags["jonah_joined"] = true.
var flags := {}
var food := 6
var fuel := 2

var _snapshot := {}


## Called by DayBase when a day starts, so a retry restores this state.
func begin_day(n: int) -> void:
	day = n
	_snapshot = {"survivors": survivors.duplicate(), "flags": flags.duplicate(true), "food": food, "fuel": fuel}


func restore_snapshot() -> void:
	if _snapshot.is_empty():
		return
	survivors.assign(_snapshot["survivors"])
	flags = (_snapshot["flags"] as Dictionary).duplicate(true)
	food = _snapshot["food"]
	fuel = _snapshot["fuel"]


## Fill in plausible state when a day is launched directly for testing.
func ensure_defaults(for_day: int) -> void:
	if for_day >= 4 and survivors.is_empty():
		survivors.assign(["Marta", "Henley", "Ana", "Ruiz"])
	if for_day >= 5 and not flags.has("jonah_joined"):
		flags["jonah_joined"] = true
		if not survivors.has("Jonah"):
			survivors.append("Jonah")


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
	ensure_defaults(n)
	goto_day(n)
