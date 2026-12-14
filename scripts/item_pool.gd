extends RefCounted
class_name ItemPool
## Random placement from candidate pools, so replays of a day differ.
##
## A day lists several candidate spots per area (inside a shop, behind it, the
## alley next door...), then asks the pool to choose. All choices come from one
## seeded RandomNumberGenerator: pass a seed to reproduce a layout (tests, a
## fixed tutorial), or leave it at -1 for a fresh layout every play.
##
##     var pool := ItemPool.new()                     # random seed
##     var picks := pool.pick_per_area({
##         "HARDWARE": [Vector3(...), Vector3(...)],
##         "POLICE": [{"pos": Vector3(...), "inside": true}, ...],
##     }, 1)                                          # -> {"HARDWARE": [Vector3], ...}
##     var order := pool.shuffled(["battery", "valve", "lead"])
##     map_marks.append(pool.rough_mark(ItemPool.pos_of(picks["HARDWARE"][0])))
##
## A candidate is a Vector3 or a Dictionary with a "pos" Vector3 (any other keys
## are passed through untouched).

var rng := RandomNumberGenerator.new()
## The seed actually used (log it to reproduce a layout).
var seed_value := 0


func _init(seed_in := -1) -> void:
	seed_value = seed_in if seed_in >= 0 else randi()
	rng.seed = seed_value


## Position of a candidate (Vector3 or {"pos": Vector3}).
static func pos_of(candidate: Variant) -> Vector3:
	if candidate is Vector3:
		return candidate
	if candidate is Dictionary and (candidate as Dictionary).has("pos"):
		return (candidate as Dictionary)["pos"]
	return Vector3.INF


## A shuffled copy of `items` (Fisher-Yates on the pool's RNG).
func shuffled(items: Array) -> Array:
	var out := items.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


## Up to `count` candidates from one list, at least `min_spacing` metres apart
## (ground distance) from each other and from everything in `avoid` (Vector3s).
## Returns fewer if the list can't satisfy the spacing.
func pick(candidates: Array, count := 1, min_spacing := 0.0, avoid: Array = []) -> Array:
	var out: Array = []
	var taken: Array = avoid.duplicate()
	for c in shuffled(candidates):
		if out.size() >= count:
			break
		var p := pos_of(c)
		var ok := true
		if min_spacing > 0.0 and p != Vector3.INF:
			for q in taken:
				var qv: Vector3 = q
				if Vector2(p.x - qv.x, p.z - qv.z).length() < min_spacing:
					ok = false
					break
		if ok:
			out.append(c)
			if p != Vector3.INF:
				taken.append(p)
	return out


## `count` picks from every area: {area_name: [candidates]} -> {area_name: [picks]}.
## Spacing also applies across areas (areas are visited in key order).
func pick_per_area(areas: Dictionary, count := 1, min_spacing := 0.0) -> Dictionary:
	var out := {}
	var chosen: Array = []
	for area in areas:
		var got := pick(areas[area], count, min_spacing, chosen)
		out[area] = got
		for c in got:
			var p := pos_of(c)
			if p != Vector3.INF:
				chosen.append(p)
	return out


## A rough map search area (DayBase.map_marks entry) that still contains `pos`:
## the circle's centre is pushed up to `jitter` metres off the real spot.
func rough_mark(pos: Vector3, radius := 10.0, jitter := 5.0, label := "?") -> Dictionary:
	var j := minf(jitter, radius - 2.0)
	var off := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, maxf(0.0, j))
	return {"pos": Vector2(pos.x, pos.z) + off, "radius": radius, "label": label}
