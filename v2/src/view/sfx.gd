class_name Sfx
extends Node
## Small synthesised sounds, generated once at start-up (no audio files).

const RATE := 22050
var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	_streams["bounce"] = _make(0.14, func(t: float) -> float:
		return sin(TAU * (95.0 - 120.0 * t) * t) * exp(-t * 34.0) * 0.9 + _noise() * exp(-t * 90.0) * 0.25)
	_streams["dribble"] = _streams["bounce"]
	_streams["rim"] = _make(0.35, func(t: float) -> float:
		return (sin(TAU * 510.0 * t) + 0.6 * sin(TAU * 823.0 * t) + 0.4 * sin(TAU * 1290.0 * t)) * exp(-t * 11.0) * 0.4)
	_streams["board"] = _make(0.18, func(t: float) -> float:
		return sin(TAU * 150.0 * t) * exp(-t * 26.0) * 0.8 + _noise() * exp(-t * 60.0) * 0.3)
	_streams["swish"] = _make(0.42, func(t: float) -> float:
		return _noise() * sin(PI * minf(t / 0.42, 1.0)) * exp(-t * 5.0) * 0.6)
	_streams["net"] = _make(0.30, func(t: float) -> float:
		return _noise() * sin(PI * minf(t / 0.30, 1.0)) * exp(-t * 8.0) * 0.45)
	_streams["pass"] = _make(0.07, func(t: float) -> float:
		return _noise() * exp(-t * 60.0) * 0.4)
	_streams["shot"] = _streams["pass"]
	_streams["poke"] = _make(0.08, func(t: float) -> float:
		return sin(TAU * 220.0 * t) * exp(-t * 50.0) * 0.6 + _noise() * exp(-t * 70.0) * 0.4)
	_streams["block"] = _make(0.12, func(t: float) -> float:
		return sin(TAU * 130.0 * t) * exp(-t * 30.0) + _noise() * exp(-t * 45.0) * 0.5)
	_streams["bump"] = _make(0.10, func(t: float) -> float:
		return sin(TAU * 70.0 * t) * exp(-t * 35.0) * 0.8)
	_streams["dunk"] = _make(0.5, func(t: float) -> float:
		return sin(TAU * 85.0 * t) * exp(-t * 14.0) + (sin(TAU * 510.0 * t) + sin(TAU * 790.0 * t)) * exp(-t * 7.0) * 0.3)
	_streams["whistle"] = _make(0.45, func(t: float) -> float:
		return sin(TAU * 2350.0 * t + 6.0 * sin(TAU * 38.0 * t)) * minf(t * 40.0, 1.0) * minf((0.45 - t) * 30.0, 1.0) * 0.35)
	_streams["buzzer"] = _make(1.0, func(t: float) -> float:
		return signf(sin(TAU * 196.0 * t)) * 0.22 * minf((1.0 - t) * 12.0, 1.0))
	_streams["crowd"] = _make(1.6, func(t: float) -> float:
		return _noise() * sin(PI * minf(t / 1.6, 1.0)) * 0.22)
	_streams["green"] = _make(0.55, func(t: float) -> float:
		var n1 := sin(TAU * 1318.5 * t) * exp(-t * 9.0) * (1.0 if t < 0.09 else 0.5)
		var n2 := sin(TAU * 1760.0 * t) * exp(-maxf(t - 0.09, 0.0) * 6.0) * (0.0 if t < 0.09 else 1.0)
		var sh := sin(TAU * 3520.0 * t) * exp(-maxf(t - 0.09, 0.0) * 12.0) * (0.0 if t < 0.09 else 0.25)
		return (n1 + n2 + sh) * 0.32)
	for i in 10:
		var a := AudioStreamPlayer.new()
		add_child(a)
		_players.append(a)


func _noise() -> float:
	return _rng.randf_range(-1.0, 1.0)


func _make(dur: float, f: Callable) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var v: float = clampf(f.call(float(i) / RATE), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w


func play(name: String, vol: float) -> void:
	if not _streams.has(name) or vol <= 0.0:
		return
	var a := _players[_next]
	_next = (_next + 1) % _players.size()
	a.stream = _streams[name]
	a.volume_db = linear_to_db(clampf(vol, 0.05, 1.0)) - 4.0
	a.pitch_scale = _rng.randf_range(0.95, 1.05)
	a.play()
