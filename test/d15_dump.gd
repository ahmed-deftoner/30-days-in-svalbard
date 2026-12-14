extends SceneTree
func _init() -> void:
	var t := Town.new()
	root.add_child(t)
	t.build()
	for k in ["HOTEL", "ATTIC HOUSE", "WATER TOWER", "GAS", "SCHOOL", "CHURCH"]:
		var b: Dictionary = t.landmarks[k]
		print(k, " pos=", b["pos"], " yaw=", b.get("yaw"), " door=", b.get("door"), " fp=", b.get("footprint"), " d=", b.get("d"), " w=", b.get("w"), " h=", b.get("h"))
	for b in t.buildings:
		var p: Vector3 = b["pos"]
		if p.x > 15 and absf(p.z - 16) < 30:
			print("bld ", b["street"], " ", p, " fp=", b["footprint"], " store=", b["store"])
	quit()
