extends Node
func _ready() -> void:
	var day: Node = (load("res://scenes/day_15.tscn") as PackedScene).instantiate()
	add_child(day)
	await get_tree().create_timer(0.5).timeout
	var zones: Array = []
	for z in get_tree().get_nodes_in_group("hide_zones"):
		var a := z as Area3D
		var sz := Vector3.ONE
		for c in a.get_children():
			if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
				sz = ((c as CollisionShape3D).shape as BoxShape3D).size
		zones.append([a.global_transform, sz])
	var map: RID = day.get_world_3d().navigation_map
	var lines := ""
	var z := -6.0
	while z <= 46.0:
		var row := "%4d " % int(z)
		var x := -40.0
		while x <= 60.0:
			var ch := " "
			var pt := Vector3(x, 0.3, z)
			var cp := NavigationServer3D.map_get_closest_point(map, pt)
			if Vector2(cp.x - x, cp.z - z).length() < 0.6:
				ch = "."
			else:
				ch = "#"
			for zz in zones:
				var tr: Transform3D = zz[0]
				var s: Vector3 = zz[1]
				var l := tr.affine_inverse() * Vector3(x, 0.55, z)
				if absf(l.x) <= s.x / 2.0 and absf(l.z) <= s.z / 2.0:
					ch = "H"
			for st in Town.STREETS:
				var r: Rect2 = st["rect"]
				if r.has_point(Vector2(x, z)) and ch == ".":
					ch = "-"
			if Vector2(x - 54, z - 16).length() < 1.5: ch = "T"
			if Vector2(x + 30.4, z - 20.1).length() < 1.5: ch = "A"
			row += ch
			x += 1.0
		lines += row + "\n"
		z += 2.0
	print(lines)
	get_tree().quit()
