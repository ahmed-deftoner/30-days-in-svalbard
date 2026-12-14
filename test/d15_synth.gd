extends SceneTree
## Writes audio/elder_breath.wav: a slow, wet, very low inhale + rattling exhale.
func _init() -> void:
	var rate := 22050
	var dur := 2.8
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var lp := 0.0
	var lp2 := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf_range(-1.0, 1.0)
		# Inhale 0.1-1.1 s: thin and rising. Exhale 1.3-2.7 s: deep, rattling.
		var inh := 0.0
		if t > 0.1 and t < 1.1:
			inh = sin(PI * (t - 0.1) / 1.0) * 0.35
		var exh := 0.0
		if t > 1.3 and t < 2.7:
			exh = pow(sin(PI * (t - 1.3) / 1.4), 0.7)
		var k_in := 0.25
		var k_ex := 0.06
		lp += (noise - lp) * (k_in if inh > 0.0 else k_ex)
		lp2 += (lp - lp2) * 0.08
		var rattle := 0.55 + 0.45 * sin(TAU * 17.0 * t + sin(TAU * 3.0 * t) * 2.0)
		ph += TAU * (46.0 + 6.0 * sin(TAU * 0.7 * t)) / rate
		var growl := sin(ph) * 0.5 + sin(ph * 2.03) * 0.25
		var s := (lp - lp2 * 0.5) * inh * 1.4 + (lp2 * 3.2 + growl * 0.55) * exh * rattle
		s = clampf(s * 0.8, -1.0, 1.0)
		var v := int(s * 32000.0)
		data.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	print("save: ", w.save_to_wav("res://audio/elder_breath.wav"))
	quit()
