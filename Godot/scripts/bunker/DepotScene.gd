class_name DepotScene
extends Node3D
## Процедурная сцена депо-бункера: зал, пути, состав, свет, туман.
## Модели берутся из Blender-экспорта; архитектура собирается из модульных
## элементов, чтобы сцену можно было расширять без пересборки.

const LOCO := preload("res://assets/models/train/locomotive.glb")
const WAGON := preload("res://assets/models/train/wagon_living.glb")
const RAIL := preload("res://assets/models/rail_12m.glb")
const GENERATOR := preload("res://assets/models/generator_module.glb")
const CRATE := preload("res://assets/models/crate.glb")
const BARREL := preload("res://assets/models/barrel.glb")
const CONSOLE := preload("res://assets/models/console.glb")

var yaw := 12.0
var pitch := -8.0
var dist := 34.0
var target := Vector3(-4.0, 3.2, 0)
var cam: Camera3D
var _dragging := false
var _idle_time := 0.0
var _auto_orbit := true

var _mats := {}
var _loco: Node3D
var gameplay := false


func _ready() -> void:
	_build_materials()
	_build_environment()
	_build_ground()
	_build_tracks()
	_build_structure()
	_build_props()
	_build_loco()
	_build_lights()
	if not gameplay:
		_build_camera()
	set_process(true)


func _process(delta: float) -> void:
	if gameplay:
		return
	if _auto_orbit and not _dragging:
		_idle_time += delta
		if _idle_time > 4.0:
			yaw += delta * 1.6
	_update_camera()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			_idle_time = 0.0
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = clampf(dist - 2.2, 16.0, 60.0)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = clampf(dist + 2.2, 16.0, 60.0)
	elif event is InputEventMouseMotion and _dragging:
		yaw -= event.relative.x * 0.25
		pitch = clampf(pitch - event.relative.y * 0.18, -70.0, -4.0)
		_idle_time = 0.0


func _update_camera() -> void:
	if cam == null:
		return
	var ry := deg_to_rad(yaw)
	var rp := deg_to_rad(pitch)
	var offset := Vector3(
		cos(rp) * sin(ry) * dist,
		-sin(rp) * dist,
		cos(rp) * cos(ry) * dist
	)
	cam.position = target + offset
	cam.look_at(target, Vector3.UP)


# ---------------------------------------------------------------------------
# Материалы
# ---------------------------------------------------------------------------
func _build_materials() -> void:
	_mats["concrete"] = _mat(Color("#5b584e"), 0.92, 0.0)
	_mats["concrete_dark"] = _mat(Color("#37362f"), 0.95, 0.0)
	_mats["asphalt"] = _mat(Color("#26282a"), 0.88, 0.05)
	_mats["steel"] = _mat(Color("#3a3d3a"), 0.55, 0.85)
	_mats["steel_dark"] = _mat(Color("#1b1d1c"), 0.62, 0.8)
	_mats["rust"] = _mat(Color("#5a2e1c"), 0.86, 0.35)
	_mats["paint"] = _mat(Color("#3a3d2a"), 0.8, 0.2)
	_mats["amber"] = _mat(Color("#d8892a"), 0.4, 0.0, Color("#ff8a1e"), 3.0)
	_mats["teal"] = _mat(Color("#2e6f70"), 0.5, 0.1, Color("#2e8f8a"), 1.2)
	_mats["warm"] = _mat(Color("#ffc47a"), 0.4, 0.0, Color("#ffb35c"), 2.6)
	_mats["glass"] = _mat(Color("#0b1112"), 0.1, 0.3)


func _mat(color: Color, rough: float, metal: float, emission := Color(0, 0, 0), e_strength := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if e_strength > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = e_strength
	return m


# ---------------------------------------------------------------------------
# Окружение
# ---------------------------------------------------------------------------
func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0b0e0e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#46514c")
	env.ambient_light_energy = 1.25
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.08
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.12
	env.fog_enabled = true
	env.fog_light_color = Color("#1d2421")
	env.fog_light_energy = 0.55
	env.fog_density = 0.011
	env.fog_sky_affect = 0.2
	env.ssao_enabled = false
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	Settings.apply_environment(we)


func _build_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(110, 90)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = _mats["asphalt"]
	mi.position = Vector3(0, -0.02, 0)
	add_child(mi)

	# Мокрые/тёмные пятна, чтобы пол не был плоским
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in range(26):
		var spot := PlaneMesh.new()
		spot.size = Vector2(rng.randf_range(1.5, 6.0), rng.randf_range(1.0, 4.0))
		var m := MeshInstance3D.new()
		m.mesh = spot
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.045, 0.05, 0.048, 1)
		mat.roughness = 0.45
		mat.metallic = 0.25
		m.material_override = mat
		m.position = Vector3(rng.randf_range(-38, 38), 0.005, rng.randf_range(-28, 28))
		add_child(m)

	# Лужи с отражением света (упрощённо — светлее и глаже)
	for i in range(7):
		var puddle := PlaneMesh.new()
		puddle.size = Vector2(rng.randf_range(1.4, 3.8), rng.randf_range(0.8, 2.2))
		var m2 := MeshInstance3D.new()
		m2.mesh = puddle
		var mat2 := StandardMaterial3D.new()
		mat2.albedo_color = Color(0.06, 0.075, 0.078, 1)
		mat2.roughness = 0.08
		mat2.metallic = 0.6
		m2.material_override = mat2
		m2.position = Vector3(rng.randf_range(-24, 24), 0.006, rng.randf_range(-16, 16))
		add_child(m2)


func _build_tracks() -> void:
	for track_z in [0.0, -7.4, 7.4]:
		for i in range(5):
			var rail := RAIL.instantiate()
			rail.position = Vector3(-24.0 + i * 12.0, 0.0, track_z)
			add_child(rail)
		# Тупиковый упор в конце
		var stop := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 1.1, 2.0)
		stop.mesh = bm
		stop.material_override = _mats["rust"]
		stop.position = Vector3(36.2, 0.55, track_z)
		add_child(stop)


func _build_structure() -> void:
	var wall_z := -17.0
	for i in range(9):
		var x := -28.0 + i * 8.0
		if abs(x) < 8.0:
			continue
		_box(Vector3(8.0, 10.5, 0.7), Vector3(x, 5.25, wall_z), _mats["concrete"], Vector3.ZERO, true)
	# Проём ворот
	_box(Vector3(3.2, 3.2, 0.8), Vector3(-12.0, 1.6, wall_z), _mats["concrete_dark"], Vector3.ZERO, true)
	_box(Vector3(3.2, 3.2, 0.8), Vector3(12.0, 1.6, wall_z), _mats["concrete_dark"], Vector3.ZERO, true)
	# Боковые стены
	for side_v in [-1.0, 1.0]:
		var side: float = side_v
		var sx := side * 29.0
		for i in range(7):
			var z := -16.0 + i * 5.4
			_box(Vector3(0.6, 10.5, 5.4), Vector3(sx, 5.25, z), _mats["concrete"], Vector3.ZERO, true)
		# Панели и ржавые накладки
		for i in range(6):
			var z2 := -15.0 + i * 6.0
			_box(Vector3(0.12, 2.0, 3.6), Vector3(sx - side * 0.38, 6.2, z2), _mats["steel_dark"])
			_box(Vector3(0.14, 0.6, 1.6), Vector3(sx - side * 0.40, 4.6, z2 - 0.8), _mats["rust"])

	# Передняя стена (z=+24). Коллайдер тут был, а видимой стены нет:
	# игрок видел чёрную пустоту и упирался в невидимую плоскость.
	for i in range(8):
		var fx := -28.0 + i * 8.0
		_box(Vector3(8.0, 10.5, 0.7), Vector3(fx, 5.25, 24.0), _mats["concrete"])
	# Закрытые ворота по центру
	_box(Vector3(8.0, 8.0, 0.9), Vector3(0, 4.0, 23.8), _mats["steel_dark"])
	for gx in [-2.6, 2.6]:
		_box(Vector3(0.18, 8.0, 0.12), Vector3(gx, 4.0, 23.3), _mats["steel"])
	_box(Vector3(5.6, 0.18, 0.14), Vector3(0, 7.2, 23.3), _mats["amber"])
	# Колонны и фермы
	for i in range(6):
		var x := -25.0 + i * 10.0
		for side_v in [-1.0, 1.0]:
			var side: float = side_v
			_box(Vector3(0.55, 11.0, 0.55), Vector3(x, 5.5, side * 13.5), _mats["steel_dark"], Vector3.ZERO, true)
			_box(Vector3(0.8, 0.25, 0.8), Vector3(x, 0.12, side * 13.5), _mats["steel"], Vector3.ZERO, true)
		# Поперечная ферма
		_box(Vector3(0.28, 0.55, 27.0), Vector3(x, 10.7, 0.0), _mats["steel_dark"])
		_box(Vector3(0.18, 0.28, 27.0), Vector3(x, 9.9, 0.0), _mats["steel"])
		for j in range(5):
			var z := -10.0 + j * 5.0
			_box(Vector3(0.12, 1.0, 0.12), Vector3(x, 10.35, z), _mats["steel"])
	# Продольные балки
	for side_v in [-1.0, 1.0]:
		var side: float = side_v
		_box(Vector3(52.0, 0.4, 0.4), Vector3(0, 10.7, side * 13.5), _mats["steel_dark"])
	# Частичная кровля
	for i in range(5):
		var x := -24.0 + i * 12.0
		if i % 2 == 1:
			_box(Vector3(11.8, 0.12, 26.5), Vector3(x, 11.0, 0), _mats["steel_dark"])
	# Световые фонари в крыше
	for i in range(4):
		var x := -18.0 + i * 12.0
		_box(Vector3(4.2, 0.06, 8.0), Vector3(x, 10.85, 2.0),
			_mat(Color("#8aa0a0"), 0.5, 0.1, Color("#b9d0c8"), 1.6))

	# Окна жилого сектора в задней стене
	for i in range(4):
		var x := -20.0 + i * 12.0
		if x > -8 and x < 8:
			continue
		_box(Vector3(2.0, 1.2, 0.08), Vector3(x, 5.6, wall_z + 0.40), _mats["glass"])
		_box(Vector3(2.2, 1.4, 0.05), Vector3(x, 5.6, wall_z + 0.36), _mats["steel_dark"])
		_box(Vector3(2.0, 1.2, 0.06), Vector3(x, 5.6, wall_z + 0.38), _mats["warm"])
		_box(Vector3(2.6, 0.18, 0.3), Vector3(x, 4.85, wall_z + 0.5), _mats["steel_dark"])

	# Катwalk вдоль правой стены
	for i in range(5):
		var z := -12.0 + i * 6.0
		_box(Vector3(2.4, 0.12, 6.0), Vector3(26.5, 5.2, z), _mats["steel_dark"], Vector3.ZERO, true)
		_box(Vector3(0.06, 0.9, 6.0), Vector3(27.6, 5.75, z), _mats["steel"], Vector3.ZERO, true)
		_box(Vector3(2.4, 0.06, 0.06), Vector3(26.5, 6.1, z - 3.0), _mats["steel"])

	# Диспетчерская будка в углу
	_box(Vector3(4.6, 3.6, 3.6), Vector3(-25.0, 8.8, -11.0), _mats["concrete"], Vector3.ZERO, true)
	_box(Vector3(4.9, 0.25, 3.9), Vector3(-25.0, 10.7, -11.0), _mats["steel_dark"])
	for dx in [-1.2, 1.2]:
		_box(Vector3(1.0, 1.1, 0.08), Vector3(-25.0 + dx, 9.3, -9.16), _mats["warm"])
	# Маяк
	_box(Vector3(0.5, 0.9, 0.5), Vector3(-25.0, 11.3, -11.0), _mats["steel_dark"])
	var beacon := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.24
	sm.height = 0.48
	beacon.mesh = sm
	beacon.material_override = _mats["amber"]
	beacon.position = Vector3(-25.0, 11.9, -11.0)
	add_child(beacon)

	# Вывеска депо на задней стене
	var sign := Label3D.new()
	sign.font = UITheme.label3d_font()
	sign.text = "УГОЛЬНАЯ  ·  ДЕПО 07"
	sign.font_size = 96
	sign.pixel_size = 0.012
	sign.modulate = Color("#d99a34")
	sign.outline_modulate = Color(0.05, 0.04, 0.03, 0.9)
	sign.outline_size = 4
	sign.position = Vector3(0.0, 8.2, wall_z + 0.45)
	sign.rotation_degrees = Vector3(0, 0, 0)
	add_child(sign)

	var sign2 := Label3D.new()
	sign2.font = UITheme.label3d_font()
	sign2.text = "STATION ZERO"
	sign2.font_size = 64
	sign2.pixel_size = 0.012
	sign2.modulate = Color("#9aa39a")
	sign2.outline_modulate = Color(0.04, 0.04, 0.035, 0.9)
	sign2.outline_size = 3
	sign2.position = Vector3(0.0, 7.0, wall_z + 0.45)
	add_child(sign2)

	# Разметка безопасности у путей
	for i in range(6):
		var x := -22.0 + i * 8.0
		_box(Vector3(2.6, 0.012, 0.18), Vector3(x, 0.02, 3.6), _mats["amber"])
		_box(Vector3(2.6, 0.012, 0.18), Vector3(x, 0.02, -3.6), _mats["amber"])


func _build_props() -> void:
	# Генераторный блок
	var gen := GENERATOR.instantiate()
	gen.position = Vector3(-14.5, 0, -8.5)
	gen.rotation_degrees.y = 28
	add_child(gen)
	_add_collider(Vector3(2.5, 2.27, 2.1), Vector3(-14.5, 1.135, -8.5), Vector3(0, 28, 0))

	# Пульт диспетчера у стены
	var con := CONSOLE.instantiate()
	con.position = Vector3(-9.5, 0, -13.5)
	con.rotation_degrees.y = 8
	add_child(con)
	_add_collider(Vector3(1.6, 1.5, 0.72), Vector3(-9.5, 0.95, -13.5), Vector3(0, 8, 0))

	# Склад у стены: ящики и бочки
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in range(5):
		for j in range(2 + (i % 2)):
			var c := CRATE.instantiate()
			c.position = Vector3(16.5 + i * 1.25, 0.9 * j, -13.2 + (i % 2) * 1.0)
			c.rotation_degrees.y = rng.randf_range(-8, 8)
			add_child(c)
			_add_collider(Vector3(1.18, 0.96, 1.08), c.position + Vector3(0, 0.48, 0),
				Vector3(0, c.rotation_degrees.y, 0))
	for i in range(7):
		var b := BARREL.instantiate()
		b.position = Vector3(12.0 + i * 0.85, 0, -10.6)
		b.rotation_degrees.y = rng.randf_range(0, 360)
		add_child(b)
		_add_cylinder_collider(0.34, 0.97, b.position)
	for i in range(3):
		var c2 := CRATE.instantiate()
		c2.position = Vector3(4.5 + i * 1.3, 0, 10.5)
		c2.rotation_degrees.y = rng.randf_range(-15, 15)
		add_child(c2)
		_add_collider(Vector3(1.18, 0.96, 1.08), c2.position + Vector3(0, 0.48, 0),
			Vector3(0, c2.rotation_degrees.y, 0))
	# Бочки у генератора
	for i in range(3):
		var b2 := BARREL.instantiate()
		b2.position = Vector3(-16.5 - i * 0.8, 0, -6.4 + i * 0.3)
		add_child(b2)
		_add_cylinder_collider(0.34, 0.97, b2.position)


func _build_loco() -> void:
	# У локомотива origin в центре колёс (радиус 0.66), у вагонов — на уровне
	# головки рельса. Без поправки локомотив тонет в пол на пол-колеса.
	_loco = LOCO.instantiate()
	_loco.position = Vector3(0, 0.99, 0)
	add_child(_loco)
	# Состав: локомотив и два жилых вагона
	for i in range(2):
		var w := WAGON.instantiate()
		w.position = Vector3(-15.2 - i * 12.9, 0.33, 0)
		add_child(w)
	# Тёплый свет из кабины
	var light := OmniLight3D.new()
	light.light_color = Color("#ffb066")
	light.light_energy = 1.6
	light.omni_range = 7.0
	light.position = Vector3(-5.4, 3.6, 0.0)
	add_child(light)


func _build_lights() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58, -28, 0)
	sun.light_color = Color("#ffd8a8")
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)

	# Мягкая заливка, чтобы бетон читался в тенях
	var fill := OmniLight3D.new()
	fill.light_color = Color("#8fa7b0")
	fill.light_energy = 3.4
	fill.omni_range = 50.0
	fill.omni_attenuation = 1.0
	fill.position = Vector3(0, 9.5, 12.0)
	add_child(fill)
	var fill2 := OmniLight3D.new()
	fill2.light_color = Color("#c9a37a")
	fill2.light_energy = 2.4
	fill2.omni_range = 36.0
	fill2.omni_attenuation = 1.1
	fill2.position = Vector3(-20.0, 6.0, 8.0)
	add_child(fill2)

	# Подвесные лампы
	var lamp_x := [-17.0, -6.0, 5.0, 16.0, 24.0]
	for i in range(lamp_x.size()):
		var x: float = lamp_x[i]
		var z := 4.0 if i % 2 == 0 else -4.0
		var lamp := Node3D.new()
		lamp.position = Vector3(x, 0, z)
		add_child(lamp)
		# кабель
		var cable := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.018
		cyl.bottom_radius = 0.018
		cyl.height = 2.6
		cable.mesh = cyl
		cable.material_override = _mats["steel_dark"]
		cable.position = Vector3(x, 9.4, z)
		add_child(cable)
		var shade := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.08
		cone.bottom_radius = 0.45
		cone.height = 0.4
		shade.mesh = cone
		shade.material_override = _mats["steel_dark"]
		shade.position = Vector3(x, 8.0, z)
		add_child(shade)
		var bulb := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.09
		sph.height = 0.18
		bulb.mesh = sph
		bulb.material_override = _mats["warm"]
		bulb.position = Vector3(x, 7.85, z)
		add_child(bulb)
		var omni := OmniLight3D.new()
		omni.light_color = Color("#ffb877")
		omni.light_energy = 2.2
		omni.omni_range = 11.0
		omni.omni_attenuation = 1.4
		omni.position = Vector3(x, 7.7, z)
		add_child(omni)

	# Тёплые окна сзади
	var back_glow := OmniLight3D.new()
	back_glow.light_color = Color("#ff9d55")
	back_glow.light_energy = 3.0
	back_glow.omni_range = 14.0
	back_glow.position = Vector3(-19.0, 5.6, -15.5)
	add_child(back_glow)


func _build_camera() -> void:
	cam = Camera3D.new()
	cam.fov = 52.0
	cam.near = 0.1
	cam.far = 140.0
	add_child(cam)
	cam.current = true
	_update_camera()


func _box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO, collide := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	add_child(mi)
	if collide:
		_add_collider(size, pos, rot)
	return mi


## Статичная коробка столкновений. Слой 1 (мир), маска 0: её видят все,
## она никого не ищет. Живёт отдельным телом, чтобы не мешать мешам.
func _add_collider(size: Vector3, pos: Vector3, rot_deg := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation_degrees = rot_deg
	add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	return body


## Цилиндрический коллайдер для бочек — иначе углы «цепляют» игрока.
func _add_cylinder_collider(radius: float, height: float, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos + Vector3(0, height * 0.5, 0)
	add_child(body)
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = radius
	cy.height = height
	cs.shape = cy
	body.add_child(cs)
	return body
