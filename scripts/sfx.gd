extends Node
## Combat sounds synthesised in code at startup (no audio files yet):
##   whoosh — the pipe cutting air        thud  — pipe into a body
##   crack  — head hit / kill             grunt — an infected getting hit
##   stomp  — the finisher                 shove — a push
## Each sound has a few variants; play() picks one and varies the pitch so
## repeated hits never sound identical.

const RATE := 22050
const VARIANTS := 3

var _bank := {}       # name -> [AudioStreamWAV]
var _pool: Array = [] # AudioStreamPlayer3D
var _next := 0

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for v in VARIANTS:
		_add("whoosh", _whoosh(rng))
		_add("thud", _thud(rng))
		_add("crack", _crack(rng))
		_add("grunt", _grunt(rng))
		_add("stomp", _stomp(rng))
		_add("shove", _shove(rng))
	for i in 16:
		var p := AudioStreamPlayer3D.new()
		p.max_distance = 60.0
		p.unit_size = 6.0
		add_child(p)
		_pool.append(p)

func _add(name: String, samples: PackedFloat32Array) -> void:
	if not _bank.has(name):
		_bank[name] = []
	_bank[name].append(_to_wav(samples))

func play(name: String, at: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	if not _bank.has(name):
		return
	var p: AudioStreamPlayer3D = _pool[_next]
	_next = (_next + 1) % _pool.size()
	var list: Array = _bank[name]
	p.stream = list[randi() % list.size()]
	p.global_position = at
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.92, 1.08)
	p.play()

# ---------------------------------------------------------------- synthesis
func _to_wav(s: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(s.size() * 2)
	for i in s.size():
		var v := int(clampf(s[i], -1.0, 1.0) * 32000.0)
		bytes.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w

static func _env(t: float, attack: float, decay: float) -> float:
	if t < attack:
		return t / attack
	return exp(-(t - attack) / decay)

## Air whoosh: band-passed noise whose centre sweeps up then down.
func _whoosh(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.2)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var bp := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf_range(-1, 1)
		var f := 0.04 + 0.22 * sin(PI * t / 0.2)     # filter coefficient sweeps
		lp += f * (x - lp)
		bp += f * (lp - bp)
		out[i] = (lp - bp) * 2.6 * sin(PI * t / 0.2)
	return out

## Heavy thud: a falling low sine plus a short low-passed noise burst.
func _thud(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.22)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	var f0 := rng.randf_range(80, 100)
	for i in n:
		var t := float(i) / RATE
		ph += TAU * lerpf(f0, 42.0, minf(t / 0.12, 1.0)) / RATE
		lp += 0.18 * (rng.randf_range(-1, 1) - lp)
		out[i] = (sin(ph) * 0.9 * _env(t, 0.002, 0.07) + lp * 1.4 * _env(t, 0.001, 0.025))
	return out

## Crack: a sharp click, a bright noise snap and a short low thump underneath.
func _crack(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.2)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var hp_prev := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf_range(-1, 1)
		hp = 0.7 * (hp + x - hp_prev)
		hp_prev = x
		ph += TAU * lerpf(140.0, 55.0, minf(t / 0.08, 1.0)) / RATE
		out[i] = hp * 1.3 * _env(t, 0.0005, 0.018) + sin(ph) * 0.8 * _env(t, 0.001, 0.05)
	return out

## Grunt: a buzzy low voice (saw wave) through a moving formant filter.
func _grunt(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * rng.randf_range(0.22, 0.32))
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	var lp2 := 0.0
	var f0 := rng.randf_range(85, 120)
	var dur := float(n) / RATE
	for i in n:
		var t := float(i) / RATE
		var f := f0 * (1.0 - 0.25 * t / dur) * (1.0 + 0.04 * sin(TAU * 7.0 * t))
		ph = fmod(ph + f / RATE, 1.0)
		var saw := ph * 2.0 - 1.0 + rng.randf_range(-0.25, 0.25)
		lp += 0.12 * (saw - lp)
		lp2 += 0.3 * (lp - lp2)
		out[i] = lp2 * 1.6 * _env(t, 0.02, dur * 0.45)
	return out

## Stomp: a deep body hit with a wet crunch on top.
func _stomp(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _thud(rng)
	var b := _crack(rng)
	var n := maxi(a.size(), b.size())
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var va: float = a[i] if i < a.size() else 0.0
		var vb: float = b[i] if i < b.size() else 0.0
		out[i] = va * 1.1 + vb * 0.6
	return out

## Shove: a soft cloth-and-body thump.
func _shove(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.16)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += 0.08 * (rng.randf_range(-1, 1) - lp)
		out[i] = lp * 3.0 * _env(t, 0.004, 0.04)
	return out
