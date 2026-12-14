extends RefCounted
class_name Sfx
## Tiny sound bank: loads res://audio/<name>.wav once and caches it.

static var _cache := {}


static func get_stream(sound: String) -> AudioStream:
	# "shriek" means any of the recorded shrieks.
	if sound == "shriek":
		sound = "shriek_%d" % (randi() % 4 + 1)
	if not _cache.has(sound):
		_cache[sound] = load("res://audio/%s.wav" % sound)
	return _cache[sound]


static func pick(sounds: Array) -> AudioStream:
	return get_stream(sounds[randi() % sounds.size()])
