extends Area3D
class_name HideZone
## Crouching inside this area hides the player (under trucks, etc).


func _ready() -> void:
	add_to_group("hide_zones")
	collision_layer = 0
	collision_mask = 2
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	var p := body as Player
	if p:
		p.hide_zones += 1


func _on_body_exited(body: Node3D) -> void:
	var p := body as Player
	if p:
		p.hide_zones = maxi(0, p.hide_zones - 1)
