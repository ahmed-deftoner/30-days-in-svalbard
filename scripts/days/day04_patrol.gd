extends Node
class_name Day04Patrol
## Walks one vampire around a fixed loop of waypoints while it is on PATROL.
## Once it notices something it behaves normally (suspicious, search, hunt);
## when it gives up and returns to PATROL it heads back to its route.
## Only reads/writes the vampire's agent target and idle timer, so vampire.gd
## stays untouched.

var vamp: Vampire
var points: Array[Vector3] = []
var dwell: Array[float] = []
var index := 0
var _wait := 0.0


func setup(v: Vampire, route: Array, pauses: Array) -> void:
	vamp = v
	var map := v.get_world_3d().navigation_map
	for i in route.size():
		points.append(NavigationServer3D.map_get_closest_point(map, route[i]))
		dwell.append(float(pauses[i % pauses.size()]))
	index = 0
	vamp.agent.target_position = points[0]


func _physics_process(delta: float) -> void:
	if vamp == null or not is_instance_valid(vamp):
		queue_free()
		return
	if points.is_empty() or vamp.state != Vampire.State.PATROL:
		_wait = 0.0
		return
	# Keep the vampire's own wander logic from picking a random point.
	vamp._idle_timer = 99.0
	var goal := points[index]
	if vamp.agent.target_position.distance_to(goal) > 1.0:
		# Just came back from a search: resume the nearest leg of the route.
		index = _nearest_index()
		vamp.agent.target_position = points[index]
		_wait = 0.0
		return
	if vamp.agent.is_navigation_finished():
		_wait += delta
		if _wait >= dwell[index]:
			_wait = 0.0
			index = (index + 1) % points.size()
			vamp.agent.target_position = points[index]


func _nearest_index() -> int:
	var best := 0
	var best_d := INF
	for i in points.size():
		var d := points[i].distance_to(vamp.global_position)
		if d < best_d:
			best_d = d
			best = i
	return best
