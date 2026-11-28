extends Node
## Процедурный звук. Все эффекты и атмосферные петли синтезируются на старте,
## поэтому игра не зависит от внешних аудиофайлов и работает офлайн.
## 2D-пул — интерфейс и оружие игрока, 3D-пул — мир и противники.

const RATE := 22050
const VOICES_2D := 10
const VOICES_3D := 12
const AMBIENT_DB := -22.0

var _streams: Dictionary = {}
var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _next_2d := 0
var _next_3d := 0
var _amb: AudioStreamPlayer
var _amb_name := ""
var _amb_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_streams()
	for i in VOICES_2D:
		var p := AudioStreamPlayer.new()
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		p.bus = "SFX"
		add_child(p)
		_pool_2d.append(p)
	for i in VOICES_3D:
		var p3 := AudioStreamPlayer3D.new()
		p3.max_distance = 55.0
		p3.unit_size = 7.0
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.bus = "SFX"
		add_child(p3)
		_pool_3d.append(p3)
	_amb = AudioStreamPlayer.new()
	_amb.process_mode = Node.PROCESS_MODE_ALWAYS
	_amb.bus = "Music"
	_amb.volume_db = -60.0
	add_child(_amb)


func _exit_tree() -> void:
	if _amb_tween:
		_amb_tween.kill()
	for p in _pool_2d:
		p.stop()
		p.stream = null
	for p in _pool_3d:
		p.stop()
		p.stream = null
	if _amb:
		_amb.stop()
		_amb.stream = null
	_streams.clear()


func stop_all() -> void:
	if _amb_tween:
		_amb_tween.kill()
		_amb_tween = null
	for p in _pool_2d:
		p.stop()
		p.stream = null
	for p in _pool_3d:
		p.stop()
		p.stream = null
	if _amb:
		_amb.stop()
		_amb.stream = null
	_amb_name = ""


func play_2d(id: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not _streams.has(id) or _pool_2d.is_empty():
		return
	var p := _pool_2d[_next_2d]
	_next_2d = (_next_2d + 1) % _pool_2d.size()
	p.stream = _streams[id]
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch, 0.5, 2.0)
	p.bus = _bus_for(id)
	p.play()


func play_3d(id: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	if not _streams.has(id) or _pool_3d.is_empty():
		return
	var p := _pool_3d[_next_3d]
	_next_3d = (_next_3d + 1) % _pool_3d.size()
	p.stream = _streams[id]
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch, 0.5, 2.0)
	p.bus = "SFX"
	p.global_position = pos
	p.play()


func _bus_for(id: String) -> String:
	match id:
		"click", "beep", "pickup":
			return "UI"
		"hurt":
			return "Voice"
	return "SFX"


## kind: "" | "hum" | "wind" | "rail"
func set_ambient(kind: String, volume_db := AMBIENT_DB) -> void:
	if kind == _amb_name:
		return
	_amb_name = kind
	if _amb_tween:
		_amb_tween.kill()
	if _amb == null:
		return
	if kind == "":
		_amb_tween = create_tween()
		_amb_tween.tween_property(_amb, "volume_db", -60.0, 0.8)
		_amb_tween.tween_callback(_amb.stop)
		return
	var stream: AudioStreamWAV = _streams.get("amb_" + kind)
	if stream == null:
		return
	_amb.stop()
	_amb.stream = stream
	_amb.volume_db = -60.0
	_amb.play()
	_amb_tween = create_tween()
	_amb_tween.tween_property(_amb, "volume_db", volume_db, 0.9)


# ---------------------------------------------------------------------------
# Синтез
# ---------------------------------------------------------------------------
func _build_streams() -> void:
	_streams["shot"] = _gen_shot()
	_streams["step"] = _gen_step()
	_streams["hit"] = _gen_hit()
	_streams["hurt"] = _gen_hurt()
	_streams["click"] = _gen_click()
	_streams["reload"] = _gen_reload()
	_streams["pickup"] = _gen_pickup()
	_streams["heal"] = _gen_heal()
	_streams["horn"] = _gen_horn()
	_streams["beep"] = _gen_beep()
	_streams["swing"] = _gen_swing()
	_streams["fall"] = _gen_fall()
	_streams["amb_hum"] = _gen_hum()
	_streams["amb_wind"] = _gen_wind()
	_streams["amb_rail"] = _gen_rail()


func _wav(samples: PackedFloat32Array, looped := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v := clampf(samples[i], -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	if looped:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = samples.size()
	return s


func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(RATE * seconds))
	return b


func _gen_shot() -> AudioStreamWAV:
	var b := _buf(0.30)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	var low := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var env := exp(-t * 20.0)
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.18)
		var thump := sin(TAU * (86.0 - t * 110.0) * t) * exp(-t * 10.0)
		var crack := noise * env * 0.5 + low * env * 0.55
		b[i] = tanh(crack + thump * 0.6)
	return _wav(b)


func _gen_step() -> AudioStreamWAV:
	var b := _buf(0.14)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1201
	var low := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var env := exp(-t * 34.0)
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.08)
		var thud := sin(TAU * 74.0 * t) * exp(-t * 28.0)
		b[i] = tanh(low * env * 1.8 + thud * 0.5)
	return _wav(b)


func _gen_hit() -> AudioStreamWAV:
	var b := _buf(0.22)
	var rng := RandomNumberGenerator.new()
	rng.seed = 902
	for i in b.size():
		var t := float(i) / RATE
		var env := exp(-t * 17.0)
		var thud := sin(TAU * (130.0 - t * 70.0) * t) * env
		var slap := rng.randf_range(-1.0, 1.0) * exp(-t * 45.0) * 0.4
		b[i] = tanh(thud * 0.8 + slap)
	return _wav(b)


func _gen_hurt() -> AudioStreamWAV:
	var b := _buf(0.42)
	var rng := RandomNumberGenerator.new()
	rng.seed = 441
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var f := lerpf(190.0, 92.0, minf(1.0, t * 2.6))
		phase += TAU * f / RATE
		var env := sin(PI * minf(1.0, t / 0.42)) * exp(-t * 3.2)
		var voice := sin(phase) * 0.55 + sin(phase * 2.0) * 0.2
		var breath := rng.randf_range(-1.0, 1.0) * 0.18
		b[i] = tanh((voice + breath) * env)
	return _wav(b)


func _gen_click() -> AudioStreamWAV:
	var b := _buf(0.07)
	for i in b.size():
		var t := float(i) / RATE
		var env := exp(-t * 70.0)
		b[i] = (sin(TAU * 1750.0 * t) * 0.5 + sin(TAU * 920.0 * t) * 0.3) * env
	return _wav(b)


func _gen_reload() -> AudioStreamWAV:
	var b := _buf(0.62)
	var rng := RandomNumberGenerator.new()
	rng.seed = 312
	for i in b.size():
		var t := float(i) / RATE
		var v := 0.0
		# два щелчка: магазин и затвор
		for at in [0.02, 0.30]:
			var d: float = t - float(at)
			if d >= 0.0 and d < 0.09:
				v += sin(TAU * 1500.0 * d) * exp(-d * 65.0) * 0.55
				v += rng.randf_range(-1.0, 1.0) * exp(-d * 80.0) * 0.35
		# короткий металлический звон
		if t > 0.30:
			v += sin(TAU * 2400.0 * (t - 0.30)) * exp(-(t - 0.30) * 18.0) * 0.08
		b[i] = tanh(v)
	return _wav(b)


func _gen_pickup() -> AudioStreamWAV:
	var b := _buf(0.22)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var f := lerpf(520.0, 1080.0, minf(1.0, t / 0.18))
		phase += TAU * f / RATE
		var env := sin(PI * minf(1.0, t / 0.22))
		b[i] = sin(phase) * env * 0.32
	return _wav(b)


func _gen_heal() -> AudioStreamWAV:
	var b := _buf(0.55)
	for i in b.size():
		var t := float(i) / RATE
		var env := exp(-t * 4.5) * minf(1.0, t * 24.0)
		var v := sin(TAU * 523.25 * t) * 0.3 + sin(TAU * 783.99 * t + 0.5) * 0.22
		b[i] = v * env
	return _wav(b)


func _gen_horn() -> AudioStreamWAV:
	var b := _buf(1.7)
	var phase_a := 0.0
	var phase_b := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var env := minf(1.0, t * 5.0) * minf(1.0, (1.7 - t) * 2.4)
		phase_a += TAU * (92.0 + sin(t * 5.0) * 1.5) / RATE
		phase_b += TAU * (138.0 + sin(t * 5.0 + 1.0) * 2.0) / RATE
		var v := sin(phase_a) * 0.5 + sin(phase_b) * 0.3 + sin(phase_b * 2.0) * 0.08
		b[i] = tanh(v * env * 1.1)
	return _wav(b)


func _gen_beep() -> AudioStreamWAV:
	var b := _buf(0.14)
	for i in b.size():
		var t := float(i) / RATE
		var env := minf(1.0, t * 40.0) * exp(-t * 16.0)
		b[i] = sin(TAU * 880.0 * t) * env * 0.45
	return _wav(b)


func _gen_swing() -> AudioStreamWAV:
	var b := _buf(0.24)
	var rng := RandomNumberGenerator.new()
	rng.seed = 551
	var low := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var env := sin(PI * minf(1.0, t / 0.24))
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.06)
		b[i] = low * env * 0.9
	return _wav(b)


func _gen_fall() -> AudioStreamWAV:
	var b := _buf(0.38)
	var rng := RandomNumberGenerator.new()
	rng.seed = 808
	for i in b.size():
		var t := float(i) / RATE
		var env := exp(-t * 8.0)
		var thud := sin(TAU * 62.0 * t) * env
		var dust := rng.randf_range(-1.0, 1.0) * exp(-t * 24.0) * 0.25
		b[i] = tanh(thud * 0.8 + dust)
	return _wav(b)


func _gen_hum() -> AudioStreamWAV:
	var dur := 3.0
	var b := _buf(dur)
	var n := b.size()
	for i in n:
		var t := float(i) / RATE
		var v := sin(TAU * 50.0 * t) * 0.5
		v += sin(TAU * 100.0 * t + 0.7) * 0.25
		v += sin(TAU * 150.0 * t + 1.9) * 0.12
		var lfo := 0.78 + 0.22 * sin(TAU * (1.0 / dur) * t)
		b[i] = v * lfo * 0.16
	return _wav(b, true)


func _gen_wind() -> AudioStreamWAV:
	var dur := 5.0
	var b := _buf(dur)
	var base := 1.0 / dur
	var rng := RandomNumberGenerator.new()
	rng.seed = 6001
	var mults: Array[float] = [180.0, 231.0, 289.0, 355.0, 431.0, 519.0, 620.0,
		736.0, 868.0, 1013.0, 1180.0, 1370.0, 1590.0, 1840.0]
	var phases: Array[float] = []
	for k in mults.size():
		phases.append(rng.randf_range(0.0, TAU))
	for i in b.size():
		var t := float(i) / RATE
		var v := 0.0
		for k in mults.size():
			var f: float = float(mults[k]) * base
			v += sin(TAU * f * t + float(phases[k])) / float(k + 2)
		var lfo := 0.62 + 0.38 * sin(TAU * base * 2.0 * t + 0.8)
		b[i] = v * lfo * 0.19
	return _wav(b, true)


func _gen_rail() -> AudioStreamWAV:
	var dur := 4.0
	var b := _buf(dur)
	var beat := 0.8
	for i in b.size():
		var t := float(i) / RATE
		var rumble := sin(TAU * 55.0 * t) * 0.18 + sin(TAU * 110.0 * t + 0.4) * 0.08
		var local := fmod(t, beat)
		var clack := 0.0
		if local < 0.13:
			clack = sin(TAU * 760.0 * local) * exp(-local * 42.0) * 0.16
			clack += sin(TAU * 390.0 * local) * exp(-local * 24.0) * 0.14
		var lfo := 0.75 + 0.25 * sin(TAU * (1.0 / dur) * t)
		b[i] = (rumble + clack) * lfo
	return _wav(b, true)
