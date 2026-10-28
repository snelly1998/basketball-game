extends Node
## Game sounds made in code (no audio files to license): the swish of the net,
## the clank of the rim and glass, and the ball bouncing on the floor.

const RATE := 44100

var _swish: AudioStreamWAV
var _rim: AudioStreamWAV
var _board: AudioStreamWAV
var _bounce: AudioStreamWAV
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_swish = _make_swish(rng)
	_rim = _make_ring([520.0, 1240.0, 1990.0, 3150.0], [1.0, 0.6, 0.35, 0.2], 0.32, 0.6, rng)
	_board = _make_ring([180.0, 410.0, 760.0], [1.0, 0.5, 0.25], 0.12, 0.7, rng)
	_bounce = _make_thump(rng)
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


func swish(clean: bool) -> void:
	_play(_swish, 0.0 if clean else -4.0, 1.0)


func rim(strength: float) -> void:
	_play(_rim, linear_to_db(clampf(strength, 0.15, 1.0)), randf_range(0.96, 1.04))


func board(strength: float) -> void:
	_play(_board, linear_to_db(clampf(strength, 0.15, 1.0)), 1.0)


func bounce(strength: float) -> void:
	_play(_bounce, linear_to_db(clampf(strength, 0.1, 1.0)) - 3.0, randf_range(0.95, 1.05))


func _play(stream: AudioStreamWAV, db: float, pitch: float) -> void:
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()


## The net: a soft "sh" as the ball brushes the cords, then the snap "hk"
## as they whip back. Band-limited noise under two envelopes.
func _make_swish(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(RATE * 0.42)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.55          # low-pass
		lp2 += (lp - lp2) * 0.08
		var hiss := lp - lp2           # band-pass, about 1-6 kHz
		var brush := smoothstep(0.0, 0.03, t) * exp(-maxf(t - 0.03, 0.0) * 9.0)
		var snap := exp(-absf(t - 0.17) * 60.0) * 0.9
		out[i] = hiss * (brush * 0.8 + snap) * 1.6
	return _wav(out)


## A struck metal or glass ring: a few decaying partials and a click.
func _make_ring(freqs: Array, amps: Array, decay: float, click: float, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(RATE * (decay * 3.0))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for k in freqs.size():
			v += sin(TAU * freqs[k] * t) * amps[k] * exp(-t / (decay / (1.0 + k * 0.6)))
		v += rng.randf_range(-1.0, 1.0) * click * exp(-t * 400.0)
		out[i] = v * 0.35
	return _wav(out)


## The ball on hardwood: a low, short thump.
func _make_thump(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(RATE * 0.16)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(150.0, 90.0, minf(t / 0.05, 1.0))
		var v := sin(TAU * f * t) * exp(-t * 32.0)
		v += rng.randf_range(-1.0, 1.0) * 0.25 * exp(-t * 300.0)
		out[i] = v * 0.7
	return _wav(out)


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
