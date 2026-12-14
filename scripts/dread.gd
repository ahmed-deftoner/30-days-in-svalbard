extends Node3D
class_name Dread
## Atmosphere only: every so often something terrible happens somewhere else
## in town. A scream cut short, a shriek answered by another, a scrape, a
## body hitting the snow. Played in 3D 35-60 m from the player so it has a
## direction, but it never makes noise the vampires react to.
##
## DayBase adds one on every outdoor day. Set `enabled = false` or change
## `interval` from a day script.

var enabled := true
var interval := Vector2(40.0, 95.0)     # seconds between events
var player: Node3D

var _timer := 0.0
var _players: Array[AudioStreamPlayer3D] = []

const EVENTS := [
	["day09_scream_1", "hit"],          # a scream, then cut off
	["day09_scream_2"],
	["day09_scream_3", "growl"],
	["shriek", "shriek"],               # one calls, another answers
	["shriek"],
	["day05_scrape"],
	["snarl", "hit"],
	["growl", "day09_scream_1"],
]


func _ready() -> void:
	_timer = randf_range(18.0, 35.0)
	for i in 2:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 14.0
		p.max_distance = 120.0
		p.attenuation_filter_cutoff_hz = 2400.0   # far away = muffled
		p.attenuation_filter_db = -18.0
		p.bus = "Master"
		add_child(p)
		_players.append(p)


func _process(delta: float) -> void:
	if not enabled or player == null or not is_instance_valid(player):
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = randf_range(interval.x, interval.y)
	_play_event()


func _play_event() -> void:
	var ev: Array = EVENTS[randi() % EVENTS.size()]
	var a := randf() * TAU
	var base := player.global_position + Vector3(cos(a), 0.0, sin(a)) * randf_range(35.0, 60.0)
	var delay := 0.0
	for i in ev.size():
		var snd: String = ev[i]
		var stream := Sfx.get_stream(snd if snd != "growl" else "growl_%d" % (randi() % 4 + 1))
		if stream == null:
			continue
		# The answer to a shriek comes from somewhere else.
		var pos := base
		if i > 0 and snd == "shriek":
			var b := a + randf_range(0.8, 2.2)
			pos = player.global_position + Vector3(cos(b), 0.0, sin(b)) * randf_range(40.0, 65.0)
		# A hit plays on the previous voice's player, so it cuts that voice off.
		var slot := i - 1 if (snd == "hit" and i > 0) else i
		var p := _players[slot % _players.size()]
		var vol := -4.0 if snd.begins_with("day09") else (-8.0 if snd == "hit" else -2.0)
		get_tree().create_timer(delay, false).timeout.connect(_play_at.bind(p, stream, pos, vol))
		delay += randf_range(0.6, 1.4) if snd != "day09_scream_1" else 1.1


func _play_at(p: AudioStreamPlayer3D, stream: AudioStream, pos: Vector3, vol: float) -> void:
	if not is_instance_valid(p):
		return
	p.global_position = pos + Vector3(0, 2.0, 0)
	p.stream = stream
	p.volume_db = vol
	p.pitch_scale = randf_range(0.85, 1.05)
	p.play()
