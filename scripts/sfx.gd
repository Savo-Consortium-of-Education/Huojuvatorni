extends RefCounted
## Proseduraaliset ääniefektit.
##
## Kaikki äänet syntetisoidaan koodissa, joten projekti ei tarvitse
## äänitiedostoja. Game-autoload kutsuu build_all()-funktiota taustasäikeessä.

const RATE := 22050


static func build_all() -> Dictionary:
	return {
		"knock": knock(),
		"click": click(),
		"hover": hover(),
		"pop": pop(),
		"tick": tick(),
		"start": start(),
		"win": win(),
		"lose": lose(),
	}


## Puinen kopsahdus: muutama nopeasti vaimeneva resonanssi ja lyhyt kohinaisku.
static func knock() -> AudioStreamWAV:
	var buf := _buffer(0.18)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lp := 0.0
	for i in buf.size():
		var t := float(i) / RATE
		var v := sin(TAU * 410.0 * t) * exp(-t * 38.0) * 0.32
		v += sin(TAU * 860.0 * t + 0.4) * exp(-t * 55.0) * 0.42
		v += sin(TAU * 1720.0 * t + 1.3) * exp(-t * 90.0) * 0.22
		v += sin(TAU * 2930.0 * t + 0.2) * exp(-t * 140.0) * 0.12
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.45)
		v += lp * exp(-t * 320.0) * 0.55
		buf[i] = v * minf(1.0, t * 3000.0) * 0.9
	return _make(buf)


static func click() -> AudioStreamWAV:
	var buf := _buffer(0.07)
	for i in buf.size():
		var t := float(i) / RATE
		var v := sin(TAU * 1250.0 * t) * exp(-t * 90.0) * 0.5
		v += sin(TAU * 2500.0 * t) * exp(-t * 160.0) * 0.2
		buf[i] = v * minf(1.0, t * 4000.0)
	return _make(buf)


static func hover() -> AudioStreamWAV:
	var buf := _buffer(0.045)
	for i in buf.size():
		var t := float(i) / RATE
		buf[i] = sin(TAU * 1900.0 * t) * exp(-t * 140.0) * 0.22 * minf(1.0, t * 4000.0)
	return _make(buf)


## Palikka irti: nouseva "plop" ja kirkas kilahdus perään.
static func pop() -> AudioStreamWAV:
	var buf := _buffer(0.55)
	var phase := 0.0
	for i in buf.size():
		var t := float(i) / RATE
		var f := 420.0 + 680.0 * minf(1.0, t / 0.09)
		phase += TAU * f / RATE
		var v := sin(phase) * exp(-t * 18.0) * 0.45
		if t > 0.06:
			var bt := t - 0.06
			v += (sin(TAU * 1568.0 * bt) * 0.25 + sin(TAU * 2352.0 * bt) * 0.1) * exp(-bt * 7.0) * minf(1.0, bt * 800.0)
		buf[i] = v * minf(1.0, t * 2000.0)
	return _make(buf)


static func tick() -> AudioStreamWAV:
	var buf := _buffer(0.14)
	for i in buf.size():
		var t := float(i) / RATE
		var v := sin(TAU * 980.0 * t) * 0.4 + sin(TAU * 1960.0 * t) * 0.15
		buf[i] = v * exp(-t * 35.0) * minf(1.0, t * 3000.0)
	return _make(buf)


static func start() -> AudioStreamWAV:
	var buf := _buffer(1.0)
	buf = _add_bell(buf, 0.0, 783.99, 0.3, 7.0)
	buf = _add_bell(buf, 0.12, 1046.5, 0.32, 5.0)
	return _make(_normalize(buf, 0.7))


## Voitto: nouseva arpeggio kellomaisilla äänillä ja loppusointu.
static func win() -> AudioStreamWAV:
	var buf := _buffer(2.2)
	var notes := [523.25, 659.25, 783.99, 1046.5]
	for n in notes.size():
		buf = _add_bell(buf, n * 0.13, notes[n], 0.3, 3.0 if n == notes.size() - 1 else 6.0)
	for f in [523.25, 659.25, 783.99]:
		buf = _add_bell(buf, 0.52, f, 0.14, 2.4)
	return _make(_normalize(buf, 0.85))


## Häviö: laskeva "voi ei" -melodia ja matala jyrinä.
static func lose() -> AudioStreamWAV:
	var buf := _buffer(1.8)
	var notes := [392.0, 329.63, 261.63, 196.0]
	for n in notes.size():
		buf = _add_tone(buf, n * 0.2, notes[n], 0.3, 3.0 if n == notes.size() - 1 else 6.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var lp := 0.0
	for i in buf.size():
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.05)
		buf[i] += lp * 1.1 * exp(-t * 2.2) * minf(1.0, t * 25.0)
	return _make(_normalize(buf, 0.8))


# --- Apufunktiot -------------------------------------------------------------

static func _buffer(seconds: float) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * seconds))
	return buf


static func _add_bell(buf: PackedFloat32Array, start_time: float, freq: float, amp: float, decay: float) -> PackedFloat32Array:
	var s0 := int(start_time * RATE)
	for i in range(s0, buf.size()):
		var t := float(i - s0) / RATE
		var env := exp(-t * decay) * minf(1.0, t * 800.0)
		if t > 0.1 and env < 0.0005:
			break
		var v := sin(TAU * freq * t)
		v += 0.35 * sin(TAU * freq * 2.0 * t) * exp(-t * 4.0)
		v += 0.12 * sin(TAU * freq * 3.01 * t) * exp(-t * 8.0)
		buf[i] += v * amp * env
	return buf


static func _add_tone(buf: PackedFloat32Array, start_time: float, freq: float, amp: float, decay: float) -> PackedFloat32Array:
	var s0 := int(start_time * RATE)
	var phase := 0.0
	for i in range(s0, buf.size()):
		var t := float(i - s0) / RATE
		var env := exp(-t * decay) * minf(1.0, t * 300.0)
		if t > 0.1 and env < 0.0005:
			break
		var f := freq * (1.0 - 0.04 * minf(t, 1.0)) * (1.0 + 0.006 * sin(TAU * 5.5 * t))
		phase += TAU * f / RATE
		var v := sin(phase) + 0.3 * sin(phase * 2.0) + 0.1 * sin(phase * 3.0)
		buf[i] += v * amp * env
	return buf


static func _normalize(buf: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0
	for v in buf:
		m = maxf(m, absf(v))
	if m > 0.0:
		var k := peak / m
		for i in buf.size():
			buf[i] *= k
	return buf


static func _make(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	return stream
