extends Survivor
class_name Day08Bitten
## Day 8: the scratched survivor who is turning.
## The day sets `turn` (0 = just scratched, 1 = midnight). While `fits_on`, they
## have fits: they stop dead, shake, and moan, and the moan is a noise event that
## grows from a whisper to a shout as `turn` rises. Late fits make them lurch.
## steady() (the player holding them, E) cuts a fit short and buys some quiet.
## `huddled` keeps them crouched in the attic corner.

signal fit_started(who: Day08Bitten)

const FIT_GAP := Vector2(26.0, 7.0)          # seconds between fits at turn 0 / 1
const FIT_LEN := Vector2(1.0, 3.2)
const FIT_NOISE := Vector2(4.0, 18.0)        # noise radius at turn 0 / 1

var turn := 0.0
var fits_on := false
var huddled := false
var in_fit := false

var _b_next_fit := 12.0
var _b_fit_left := 0.0
var _b_lurch := Vector3.ZERO
var _b_shake_t := 0.0
var _b_voice: AudioStreamPlayer3D


func _ready() -> void:
	super._ready()
	_b_voice = AudioStreamPlayer3D.new()
	_b_voice.unit_size = 7.0
	_b_voice.max_distance = 40.0
	_b_voice.position.y = 1.5
	add_child(_b_voice)
	_b_next_fit = randf_range(8.0, 14.0)


## The player holds them still: ends a fit and pushes the next one back.
func steady(extra := 8.0) -> void:
	_b_fit_left = minf(_b_fit_left, 0.3)
	_b_next_fit = maxf(_b_next_fit, extra)
	calm(0.6)


func _physics_process(delta: float) -> void:
	if dead or player == null:
		super._physics_process(delta)
		return
	if fits_on:
		_b_next_fit -= delta
		if _b_next_fit <= 0.0 and _b_fit_left <= 0.0:
			_start_fit()
	if _b_fit_left > 0.0:
		_b_fit_left -= delta
		in_fit = _b_fit_left > 0.0
		if not is_on_floor():
			velocity.y -= GRAVITY * delta
		else:
			velocity.y = 0.0
		velocity.x = move_toward(velocity.x, _b_lurch.x, 10.0 * delta)
		velocity.z = move_toward(velocity.z, _b_lurch.z, 10.0 * delta)
		move_and_slide()
		return
	in_fit = false
	super._physics_process(delta)


func _start_fit() -> void:
	var t := clampf(turn, 0.0, 1.0)
	_b_fit_left = lerpf(FIT_LEN.x, FIT_LEN.y, t) * randf_range(0.8, 1.2)
	_b_next_fit = lerpf(FIT_GAP.x, FIT_GAP.y, t) * randf_range(0.7, 1.3)
	in_fit = true
	_b_lurch = Vector3.ZERO
	if t > 0.45 and not huddled:
		var a := randf() * TAU
		_b_lurch = Vector3(cos(a), 0.0, sin(a)) * lerpf(0.6, 1.6, t)
	if t < 0.55:
		_b_voice.stream = Sfx.get_stream("day05_gasp")
		_b_voice.pitch_scale = randf_range(0.55, 0.7)
		_b_voice.volume_db = lerpf(-8.0, 0.0, t)
	else:
		_b_voice.stream = Sfx.pick(["snarl", "snarl_2", "growl_2"])
		_b_voice.pitch_scale = randf_range(1.15, 1.35)
		_b_voice.volume_db = lerpf(-2.0, 4.0, t)
	_b_voice.play()
	get_tree().call_group("vampires", "hear_noise", global_position, lerpf(FIT_NOISE.x, FIT_NOISE.y, t))
	fit_started.emit(self)


func _process(delta: float) -> void:
	if huddled and not dead:
		crouching = true
	super._process(delta)
	if dead:
		return
	if in_fit:
		_b_shake_t += delta
		_body.rotation.z = sin(_b_shake_t * 38.0) * 0.07 * (0.5 + turn)
		_body.rotation.x = -0.25 - absf(sin(_b_shake_t * 5.0)) * 0.2
	else:
		_body.rotation.z = lerpf(_body.rotation.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
		_body.rotation.x = lerpf(_body.rotation.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
