extends Node
class_name Ambience
## Procedural audio so the prototype needs no sound files:
## gusting wind, a heartbeat that speeds up with danger, and a shriek
## when a vampire starts hunting. Replace with real recordings later.

const RATE := 22050.0

var danger := 0.0

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _brown := 0.0
var _t := 0.0
var _beat := 0.0
var _scream := 0.0


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.25
	_player.stream = gen
	_player.volume_db = -4.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func scream() -> void:
	_scream = 0.7


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	var dt := 1.0 / RATE
	for i in frames:
		_t += dt
		var white := randf() * 2.0 - 1.0
		_brown = (_brown + 0.02 * white) / 1.02
		var gust := 0.55 + 0.45 * sin(_t * 0.37) * sin(_t * 0.11 + 1.3)
		var s := _brown * 3.5 * gust

		if danger > 0.15:
			var bpm := lerpf(70.0, 140.0, clampf(danger, 0.0, 1.0))
			_beat += bpm / 60.0 * dt
			if _beat >= 1.0:
				_beat -= 1.0
			var env := 0.0
			if _beat < 0.08:
				env = sin(_beat / 0.08 * PI)
			elif _beat > 0.18 and _beat < 0.25:
				env = 0.6 * sin((_beat - 0.18) / 0.07 * PI)
			s += sin(TAU * 48.0 * _t) * env * 0.6 * danger

		if _scream > 0.0:
			_scream -= dt
			var e := clampf(_scream / 0.7, 0.0, 1.0)
			var pitch := 820.0 + 160.0 * sin(_t * 37.0)
			s += (sin(TAU * pitch * _t) * 0.5 + white * 0.5) * e * e * 0.45

		s = clampf(s, -1.0, 1.0)
		_playback.push_frame(Vector2(s, s))
