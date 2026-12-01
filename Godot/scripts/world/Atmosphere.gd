class_name Atmosphere
extends Node3D
## Живое небо: солнце/луна, туман, дождь, снег и гроза. Работает поверх
## готового WorldEnvironment, не заменяет его.

var _env: Environment
var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _rain: CPUParticles3D
var _snow: CPUParticles3D
var _player: Node3D
var follow_node: Node3D

var _base_sun_energy := 1.0
var _base_ambient := 1.0
var _base_fog := 0.01
var _base_fog_color := Color("#1d2421")
var _base_sky_top := Color("#1a2321")
var _base_sky_horizon := Color("#2c3733")
var indoor := false


func _ready() -> void:
	call_deferred("_setup")


func _setup() -> void:
	var root := get_parent()
	if root == null:
		return
	var env_nodes := root.find_children("*", "WorldEnvironment", true, false)
	if not env_nodes.is_empty():
		var we := env_nodes[0] as WorldEnvironment
		_env = we.environment
	if _env != null:
		_base_ambient = _env.ambient_light_energy
		_base_fog = _env.fog_density
		_base_fog_color = _env.fog_light_color
		if _env.sky != null and _env.sky.sky_material is ProceduralSkyMaterial:
			var sky := _env.sky.sky_material as ProceduralSkyMaterial
			_base_sky_top = sky.sky_top_color
			_base_sky_horizon = sky.sky_horizon_color

	var lights := root.find_children("*", "DirectionalLight3D", true, false)
	for node in lights:
		var light := node as DirectionalLight3D
		if light.shadow_enabled:
			_sun = light
			break
	if _sun == null and not lights.is_empty():
		_sun = lights[0] as DirectionalLight3D
	if _sun != null:
		_base_sun_energy = _sun.light_energy

	_moon = DirectionalLight3D.new()
	_moon.light_color = Color("#7f9bc4")
	_moon.light_energy = 0.0
	_moon.shadow_enabled = false
	add_child(_moon)

	_build_particles()
	_player = root.get("player") as Node3D
	if _player == null:
		_player = follow_node
	EventBus.time_changed.connect(_on_time)
	EventBus.weather_changed.connect(_on_weather)
	_apply()


func _build_particles() -> void:
	_rain = _make_particles(Color(0.62, 0.72, 0.82, 0.55), 0.035, 0.5, 18.0, 16.0)
	_rain.amount = 420
	_rain.lifetime = 1.2
	_rain.initial_velocity_min = 16.0
	_rain.initial_velocity_max = 22.0
	_rain.scale_amount_min = 0.04
	_rain.scale_amount_max = 0.08
	add_child(_rain)

	_snow = _make_particles(Color(0.92, 0.95, 0.98, 0.8), 0.06, 0.06, 2.0, 3.5)
	_snow.amount = 320
	_snow.lifetime = 4.0
	_snow.initial_velocity_min = 1.5
	_snow.initial_velocity_max = 3.0
	_snow.scale_amount_min = 0.04
	_snow.scale_amount_max = 0.09
	add_child(_snow)


func _make_particles(color: Color, sx: float, sy: float, vmin: float, vmax: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 300
	p.lifetime = 2.0
	p.preprocess = 1.0
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(22, 2, 22)
	p.direction = Vector3(0, -1, 0)
	p.spread = 4.0
	p.gravity = Vector3(0, -18, 0)
	p.initial_velocity_min = vmin
	p.initial_velocity_max = vmax
	p.color = color
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(sx, sy)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.no_depth_test = false
	quad.material = mat
	p.mesh = quad
	return p


func _process(_delta: float) -> void:
	if _rain == null or _snow == null:
		return
	if _player == null or not is_instance_valid(_player):
		var root := get_parent()
		if root != null:
			_player = root.get("player") as Node3D
		if _player == null:
			_player = follow_node
	if _player != null:
		_rain.global_position = _player.global_position + Vector3(0, 9, 0)
		_snow.global_position = _player.global_position + Vector3(0, 9, 0)


func _on_time(_day: int, _hour: int) -> void:
	_apply()


func _on_weather(_weather: String, _temperature: float) -> void:
	_apply()


func _apply() -> void:
	if _sun == null:
		return
	var t := clampf((float(GameState.hour) - 4.0) / 18.0, 0.0, 1.0)
	var daylight := clampf(sin(t * PI) * 1.35, 0.0, 1.0)
	_sun.rotation_degrees = Vector3(
		-58.0 + 72.0 * sin(t * PI),
		-28.0 + 56.0 * t,
		0.0)
	_moon.rotation_degrees = _sun.rotation_degrees + Vector3(0, 180, 0)

	var w := GameState.weather
	var light_k := 1.0
	var fog_k := 1.0
	var rain := false
	var snow := false
	match w:
		"overcast":
			light_k = 0.62
			fog_k = 1.4
		"rain":
			light_k = 0.40
			fog_k = 2.1
			rain = true
		"storm":
			light_k = 0.28
			fog_k = 2.8
			rain = true
		"fog":
			light_k = 0.55
			fog_k = 4.2
		"snow":
			light_k = 0.72
			fog_k = 2.0
			snow = true
	_sun.light_energy = _base_sun_energy * (0.18 + 0.82 * daylight) * light_k
	_moon.light_energy = 0.20 * (1.0 - daylight)
	_rain.emitting = rain and not indoor
	_snow.emitting = snow and not indoor

	if _env != null:
		_env.ambient_light_energy = _base_ambient * (0.35 + 0.65 * daylight) * (0.55 + 0.45 * light_k)
		_env.fog_density = _base_fog * fog_k
		_env.fog_light_color = _base_fog_color.lerp(Color("#30383a"), 0.35 if daylight < 0.3 else 0.0)
		if _env.sky != null and _env.sky.sky_material is ProceduralSkyMaterial:
			var sky := _env.sky.sky_material as ProceduralSkyMaterial
			sky.sky_top_color = Color("#080d14").lerp(Color("#4f6f78"), daylight)
			sky.sky_horizon_color = Color("#121a21").lerp(Color("#9eb2b0"), daylight)
		if _env.background_mode == Environment.BG_COLOR and not indoor:
			_env.background_color = Color("#05070a").lerp(Color("#3c4b4d"), daylight)
