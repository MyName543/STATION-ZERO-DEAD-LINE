class_name Expedition
extends Node3D
## Вылазка: отдельная 3D-площадка, игрок от третьего лица, лут в контейнерах,
## рейдеры, обратный отсчёт до отправления состава и эвакуация.
## Результат уходит в Main, состояние меняет только GameState.

signal finished(success: bool, loot: Dictionary, reason: String)

const WAGON := preload("res://assets/models/train/wagon_living.glb")
const LOCO := preload("res://assets/models/train/locomotive.glb")
const CRATE := preload("res://assets/models/crate.glb")
const BARREL := preload("res://assets/models/barrel.glb")
const RAIL := preload("res://assets/models/rail_12m.glb")
const InventoryMenuScript := preload("res://scenes/ui/InventoryMenu.gd")
const PetScript := preload("res://scripts/pets/Pet.gd")
const AtmosphereScript := preload("res://scripts/world/Atmosphere.gd")

const BAG_CAPACITY := 42.0
const RAID_SECONDS := 240.0

var location_id := "depot_yard"
var route: Dictionary = {}
var task_id := ""

var player: PlayerCharacter
var pet: Pet
var atmosphere: Atmosphere
var ui: CanvasLayer
var root: Control
var hp_bar: ProgressBar
var stam_bar: ProgressBar
var ammo_label: Label
var weight_bar: ProgressBar
var weight_label: Label
var timer_label: Label
var distance_label: Label
var threat_label: Label
var squad_label: Label
var prompt_panel: PanelContainer
var prompt_label: Label
var toast: Label
var crosshair: Control
var hit_mark: Label
var hurt_flash: ColorRect
var banner: Label
var overlay: ColorRect
var overlay_title: Label
var overlay_sub: Label
var pause_root: Control

var _mats := {}
var _loot: Dictionary = {}
var _loot_weight := 0.0
var _time_left := RAID_SECONDS
var _spawn_timer := 14.0
var _encounter := 0
var _raiders: Array[Node] = []
var _squad: Array[Node] = []
var _squad_state: Dictionary = {}
var _squad_names: Dictionary = {}
var _containers := 0
var _containers_ready := false
var _searched := 0
var _ended := false
var _paused := false
var _inventory_open := false
var _inventory_menu: Control
var _extract_pos := Vector3.ZERO
var _kills := 0
var _toast_tween: Tween
var _warned_30 := false
var _warned_10 := false


func _ready() -> void:
	set_process(true)


func setup(id: String, r: Dictionary, tid: String) -> void:
	location_id = id
	route = r.duplicate(true)
	task_id = tid
	_build_materials()
	_build_environment()
	_build_ground()
	_build_rails()
	_build_wrecks()
	_build_landmark()
	if _is_rift():
		_build_anomalies()
	_build_extraction()
	_build_containers()
	_build_player()
	_spawn_pet()
	_build_squad()
	_build_ui()
	atmosphere = AtmosphereScript.new()
	add_child(atmosphere)
	_show_banner()
	# Рейдеры приходят не сразу: сначала даём осмотреться
	_spawn_timer = 16.0 if location_id != "rift_edge" else 8.0
	AudioDirector.set_ambient("wind", -25.0)
	Settings.changed.connect(_on_settings_changed)


func _build_materials() -> void:
	_mats["gravel"] = _mat(Color("#23251f"), 1.0)
	_mats["gravel_2"] = _mat(Color("#2d2f29"), 1.0)
	_mats["concrete"] = _mat(Color("#3f3d36"), 0.95)
	_mats["concrete_dark"] = _mat(Color("#302e29"), 0.95)
	_mats["rust"] = _mat(Color("#5a2f1d"), 0.9, 0.25)
	# Меньше металла: на низком солнце сталь уходила в чёрное зеркало.
	_mats["steel"] = _mat(Color("#3a4144"), 0.6, 0.35)
	_mats["wood"] = _mat(Color("#3a2a1a"), 0.9)
	_mats["amber"] = _mat(Color("#d99a34"), 0.4, 0.0, Color("#ff9a22"), 3.0)
	_mats["teal"] = _mat(Color("#2c6360"), 0.4, 0.0, Color("#3fa8a0"), 1.8)
	_mats["crystal"] = _mat(Color("#7a5fc0"), 0.25, 0.0, Color("#8f6cf0"), 3.4)
	_mats["warm"] = _mat(Color("#c98a3c"), 0.5, 0.0, Color("#ffb060"), 2.0)


func _mat(color: Color, rough := 0.9, metal := 0.0, emission := Color(0, 0, 0), energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


# ---------------------------------------------------------------------------
# Мир
# ---------------------------------------------------------------------------
func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#1a2321")
	sky_mat.sky_horizon_color = Color("#2c3733")
	sky_mat.ground_bottom_color = Color("#111514")
	sky_mat.ground_horizon_color = Color("#232b28")
	sky_mat.sun_angle_max = 14.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#6b7872")
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_density = 0.03 if _is_rift() else 0.013
	env.fog_light_color = Color("#241a2a") if _is_rift() else Color("#151b19")
	env.fog_light_energy = 0.55
	env.fog_sky_affect = 0.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	Settings.apply_environment(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -55, 0)
	sun.light_color = Color("#b49ad8") if _is_rift() else Color("#b9c6c2")
	sun.light_energy = 1.25 if _is_rift() else 1.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)

	# Мягкая подсветка фасадов: солнце сзади оставляло стены чёрными,
	# и площадка читалась силуэтом без деталей.
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18, 145, 0)
	fill.light_color = Color("#8fa39b")
	fill.light_energy = 0.6
	fill.shadow_enabled = false
	add_child(fill)


func _build_ground() -> void:
	var g := _mesh_box(self, Vector3(150, 1, 150), Vector3(0, -0.5, 24), _mats["gravel"])
	g.name = "Ground"
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(150, 1, 150)
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 24)
	body.add_child(cs)
	# Пятна битого щебня и бетона
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(location_id)
	for i in 70:
		var p := Vector3(rng.randf_range(-46, 46), 0.012, rng.randf_range(-6, 58))
		var s := Vector3(rng.randf_range(1.2, 5.0), 0.01, rng.randf_range(1.2, 5.0))
		_mesh_box(self, s, p, _mats["gravel_2"] if i % 3 else _mats["concrete_dark"], Vector3(0, rng.randf_range(0, 180), 0))

	# Фонарные столбы — задают глубину и дают ориентиры.
	# Ряд смещён так, чтобы ни один столб не стоял на точке старта (0, 7.5)
	# и не перекрывал камеру в первом кадре.
	for i in 5:
		var x := -24.0 + i * 16.0
		var z := 10.0 + (i % 2) * 9.0
		_mesh_cyl(self, 0.09, 6.2, Vector3(x, 3.1, z), _mats["steel"], Vector3.ZERO, 8)
		_mesh_box(self, Vector3(1.5, 0.12, 0.12), Vector3(x + 0.6, 6.1, z), _mats["steel"])
		_add_cyl_collision(0.16, 6.2, Vector3(x, 3.1, z))
		var lamp := OmniLight3D.new()
		lamp.light_color = Color("#ffb877")
		lamp.light_energy = 3.0
		lamp.omni_range = 16.0
		lamp.omni_attenuation = 1.2
		lamp.position = Vector3(x + 1.2, 6.0, z)
		add_child(lamp)
		_mesh_box(self, Vector3(0.4, 0.18, 0.3), Vector3(x + 1.2, 6.0, z), _mats["warm"])


func _build_rails() -> void:
	for tz in [-9.0, 0.0, 9.0]:
		for i in 7:
			var r := RAIL.instantiate()
			r.position = Vector3(-42.0 + i * 12.0, 0, tz)
			if location_id == "rift_edge":
				r.rotation_degrees = Vector3(0, 0, sin(i * 1.3 + tz) * 4.0)
			add_child(r)
			# Свежие шпалы и блестящий металл слишком выбивались из ночи.
			_tint_model(r, 0.58)


func _build_wrecks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var spots := [
		[Vector3(-18, 0, -9.0), 3.0, 0.0],
		[Vector3(16, 0, 9.0), -6.0, 180.0],
		[Vector3(30, 0, -9.0), 8.0, 0.0],
		[Vector3(-34, 0, 9.0), -3.0, 180.0],
	]
	if location_id == "sorting_hill":
		spots.append([Vector3(4, 0, 26.0), 12.0, 90.0])
		# Второй вагон стоял вплотную к основанию крана и прорезал его.
		spots.append([Vector3(-18, 0, 36.0), -9.0, 270.0])
	for s in spots:
		var w := WAGON.instantiate()
		w.position = s[0]
		w.rotation_degrees = Vector3(0, s[2], s[1] * 0.25)
		add_child(w)
		# Коллайдер по фактическим габаритам модели. Прежняя коробка
		# 3.2×3.6×13 была повёрнута поперёк вагона на 0°/180°.
		_add_model_collision(w)
		# Ржавые заплаты. Крепим к вагону в локальных координатах, иначе
		# при повороте состава они оставались висеть в воздухе поперёк пути.
		for i in 3:
			var side := -1.0 if i % 2 == 0 else 1.0
			_mesh_box(w, Vector3(rng.randf_range(0.8, 2.2), rng.randf_range(0.4, 1.1), 0.04),
				Vector3(rng.randf_range(-4, 4), rng.randf_range(1.2, 3.0), side * 1.79),
				_mats["rust"], Vector3(0, rng.randf_range(-25, 25), 0))

	# Груды металлолома. Держим их в стороне от центрального прохода:
	# иначе случайная груда вставала прямо перед камерой и закрывала вид.
	for i in 12:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var p := Vector3(side * rng.randf_range(10.0, 40.0), 0.3, rng.randf_range(10.0, 50.0))
		var pile_size := Vector3(rng.randf_range(1.2, 2.6), rng.randf_range(0.3, 0.8), rng.randf_range(1.0, 2.2))
		var pile_rot := Vector3(rng.randf_range(-0.2, 0.2), deg_to_rad(rng.randf_range(0, 180)), deg_to_rad(rng.randf_range(-8, 8)))
		_mesh_box(self, pile_size, p, _mats["rust"], pile_rot)
		_add_box_collision(pile_size, p, pile_rot)


func _build_landmark() -> void:
	# Площадка стоит по центру кадра, а не у левого края: игрок выходит
	# из состава и сразу видит, куда идти.
	match str(route.get("landmark", "warehouse")):
		"crane":
			_build_crane(Vector3(-6, 0, 30))
		"rift":
			_build_rift(Vector3(4, 0, 32))
		"garage":
			_build_garage(Vector3(6, 0, 31))
		"shop":
			_build_shop(Vector3(6, 0, 32))
		"houses":
			_build_houses(Vector3(6, 0, 32))
		"factory":
			_build_factory(Vector3(6, 0, 33))
		_:
			_build_warehouse(Vector3(6, 0, 32))


func _is_rift() -> bool:
	return str(route.get("landmark", "")) == "rift"


## Заправка/автосалон: навес на столбах, колонки и подсобка.
func _build_garage(pos: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	_mesh_box(g, Vector3(18, 0.3, 14), Vector3(0, 0.15, 0), _mats["concrete_dark"])
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var p := Vector3(sx * 6.5, 2.6, sz * 5.0)
			_mesh_box(g, Vector3(0.28, 5.2, 0.28), p, _mats["steel"])
			_add_cyl_collision(0.18, 5.2, pos + p)
	# Бетонный козырёк вместо стального: сталь на ночном небе была чёрной.
	_mesh_box(g, Vector3(18.4, 0.3, 14.4), Vector3(0, 5.3, 0), _mats["concrete"])
	# Вывеска на козырьке: тёмный навес иначе сливается с небом.
	_mesh_box(g, Vector3(6.0, 0.34, 0.08), Vector3(0, 5.0, -7.15), _mats["amber"])
	# Колонки
	for x in [-3.0, 3.0]:
		_mesh_box(g, Vector3(0.8, 1.6, 0.6), Vector3(x, 0.95, -1.0), _mats["rust"])
		_mesh_box(g, Vector3(0.5, 0.4, 0.3), Vector3(x, 1.85, -1.0), _mats["warm"])
		_add_box_collision(Vector3(0.9, 1.8, 0.7), pos + Vector3(x, 0.9, -1.0), Vector3.ZERO)
	# Подсобка
	_mesh_box(g, Vector3(4.2, 3.0, 3.4), Vector3(6.4, 1.5, -3.6), _mats["concrete"])
	_mesh_box(g, Vector3(1.0, 2.0, 0.12), Vector3(4.6, 1.0, -2.0), _mats["rust"])
	_mesh_box(g, Vector3(1.0, 0.7, 0.06), Vector3(6.6, 1.9, -5.32), _mats["warm"])
	_add_box_collision(Vector3(4.2, 3.0, 3.4), pos + Vector3(6.4, 1.5, -3.6), Vector3.ZERO)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffc68a")
	l.light_energy = 3.0
	l.omni_range = 18.0
	l.position = Vector3(0, 4.4, 0)
	g.add_child(l)
	# Подсветка переднего края: колонки и вывеска не тонут в тени козырька.
	var front := OmniLight3D.new()
	front.light_color = Color("#ffc68a")
	front.light_energy = 1.8
	front.omni_range = 11.0
	front.position = Vector3(0, 4.2, -4.5)
	g.add_child(front)


## Магазин/почта/участок: небольшое здание с проломом вместо двери.
func _build_shop(pos: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	_mesh_box(g, Vector3(12, 0.3, 10), Vector3(0, 0.15, 0), _mats["concrete_dark"])
	# Глухая стена сзади, вход — со стороны подхода игрока (−Z).
	_mesh_box(g, Vector3(12, 4.2, 0.4), Vector3(0, 2.1, 5.0), _mats["concrete"])
	_mesh_box(g, Vector3(0.4, 4.2, 10), Vector3(-6.0, 2.1, 0), _mats["concrete"])
	_mesh_box(g, Vector3(0.4, 4.2, 10), Vector3(6.0, 2.1, 0), _mats["concrete"])
	_mesh_box(g, Vector3(3.2, 4.2, 0.4), Vector3(-4.4, 2.1, -5.0), _mats["concrete"])
	_mesh_box(g, Vector3(3.2, 4.2, 0.4), Vector3(4.4, 2.1, -5.0), _mats["concrete"])
	_mesh_box(g, Vector3(12.4, 0.3, 10.4), Vector3(0, 4.35, 0), _mats["steel"])
	# Витрины и вывеска над проломом.
	for x in [-4.4, 4.4]:
		_mesh_box(g, Vector3(1.5, 1.1, 0.06), Vector3(x, 2.3, -5.22), _mats["warm"])
	_mesh_box(g, Vector3(3.4, 0.34, 0.08), Vector3(0, 3.85, -5.22), _mats["amber"])
	# Стеллажи у задней стены и прилавок у входа.
	for x in [-3.6, 0.0, 3.6]:
		_mesh_box(g, Vector3(2.6, 1.8, 0.6), Vector3(x, 0.9, 3.4), _mats["wood"])
	_mesh_box(g, Vector3(4.0, 1.1, 0.8), Vector3(0, 0.55, -2.6), _mats["wood"])
	_add_box_collision(Vector3(12, 4.2, 0.4), pos + Vector3(0, 2.1, 5.0), Vector3.ZERO)
	_add_box_collision(Vector3(0.4, 4.2, 10), pos + Vector3(-6.0, 2.1, 0), Vector3.ZERO)
	_add_box_collision(Vector3(0.4, 4.2, 10), pos + Vector3(6.0, 2.1, 0), Vector3.ZERO)
	_add_box_collision(Vector3(3.2, 4.2, 0.4), pos + Vector3(-4.4, 2.1, -5.0), Vector3.ZERO)
	_add_box_collision(Vector3(3.2, 4.2, 0.4), pos + Vector3(4.4, 2.1, -5.0), Vector3.ZERO)
	_add_box_collision(Vector3(2.6, 1.8, 0.6), pos + Vector3(-3.6, 0.9, 3.4), Vector3.ZERO)
	_add_box_collision(Vector3(2.6, 1.8, 0.6), pos + Vector3(0.0, 0.9, 3.4), Vector3.ZERO)
	_add_box_collision(Vector3(2.6, 1.8, 0.6), pos + Vector3(3.6, 0.9, 3.4), Vector3.ZERO)
	_add_box_collision(Vector3(4.0, 1.1, 0.8), pos + Vector3(0, 0.55, -2.6), Vector3.ZERO)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffc68a")
	l.light_energy = 2.2
	l.omni_range = 13.0
	l.position = Vector3(0, 3.4, -1.0)
	g.add_child(l)


## Жилой сектор: три коробки домов с крышами и тёплыми окнами.
func _build_houses(pos: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	for i in 3:
		var hx := -9.0 + i * 9.0
		var h := Node3D.new()
		h.position = Vector3(hx, 0, 0)
		g.add_child(h)
		_mesh_box(h, Vector3(6.0, 3.2, 5.0), Vector3(0, 1.6, 0), _mats["concrete"])
		_mesh_box(h, Vector3(6.6, 0.3, 5.6), Vector3(0, 3.35, 0), _mats["rust"])
		# Окна и дверь — на стороне подхода (−Z), иначе игрок видит
		# глухую коробку и не понимает, что дом жилой.
		_mesh_box(h, Vector3(1.0, 1.4, 0.08), Vector3(-1.2, 1.9, -2.52), _mats["warm"])
		_mesh_box(h, Vector3(1.0, 1.4, 0.08), Vector3(1.2, 1.9, -2.52), _mats["warm"])
		_mesh_box(h, Vector3(0.9, 1.9, 0.06), Vector3(0, 0.95, -2.52), _mats["rust"])
		_add_box_collision(Vector3(6.0, 3.2, 5.0), pos + Vector3(hx, 1.6, 0), Vector3.ZERO)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffb877")
	l.light_energy = 2.2
	l.omni_range = 18.0
	l.position = Vector3(0, 3.0, -5.0)
	g.add_child(l)


## Завод/торговый центр: длинный цех с трубами и высокой трубой.
func _build_factory(pos: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	_mesh_box(g, Vector3(20, 0.3, 14), Vector3(0, 0.15, 0), _mats["concrete_dark"])
	# Глухая стена сзади, ворота — со стороны подхода игрока (−Z).
	_mesh_box(g, Vector3(20, 6.0, 0.5), Vector3(0, 3.0, 7.0), _mats["concrete"])
	_mesh_box(g, Vector3(0.5, 6.0, 14), Vector3(-10.0, 3.0, 0), _mats["concrete"])
	_mesh_box(g, Vector3(0.5, 6.0, 14), Vector3(10.0, 3.0, 0), _mats["concrete"])
	_mesh_box(g, Vector3(6.0, 6.0, 0.5), Vector3(-7.0, 3.0, -7.0), _mats["concrete"])
	_mesh_box(g, Vector3(6.0, 6.0, 0.5), Vector3(7.0, 3.0, -7.0), _mats["concrete"])
	_mesh_box(g, Vector3(20.4, 0.4, 14.4), Vector3(0, 6.2, 0), _mats["steel"])
	# Светящиеся окна на фасаде и полоса над воротами.
	for x in [-7.0, 7.0]:
		_mesh_box(g, Vector3(2.2, 1.1, 0.06), Vector3(x, 4.2, -7.27), _mats["warm"])
	_mesh_box(g, Vector3(5.0, 0.4, 0.08), Vector3(0, 5.4, -7.27), _mats["amber"])
	# Труба
	_mesh_cyl(g, 1.1, 9.0, Vector3(7.0, 4.5, 4.0), _mats["rust"], Vector3.ZERO, 12)
	_add_cyl_collision(1.15, 9.0, pos + Vector3(7.0, 4.5, 4.0))
	# Станки
	for x in [-5.0, 0.0, 5.0]:
		_mesh_box(g, Vector3(3.0, 1.4, 1.4), Vector3(x, 0.7, 2.0), _mats["steel"])
		_add_box_collision(Vector3(3.0, 1.4, 1.4), pos + Vector3(x, 0.7, 2.0), Vector3.ZERO)
	_add_box_collision(Vector3(20, 6.0, 0.5), pos + Vector3(0, 3.0, 7.0), Vector3.ZERO)
	_add_box_collision(Vector3(0.5, 6.0, 14), pos + Vector3(-10.0, 3.0, 0), Vector3.ZERO)
	_add_box_collision(Vector3(0.5, 6.0, 14), pos + Vector3(10.0, 3.0, 0), Vector3.ZERO)
	_add_box_collision(Vector3(6.0, 6.0, 0.5), pos + Vector3(-7.0, 3.0, -7.0), Vector3.ZERO)
	_add_box_collision(Vector3(6.0, 6.0, 0.5), pos + Vector3(7.0, 3.0, -7.0), Vector3.ZERO)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffc68a")
	l.light_energy = 2.6
	l.omni_range = 18.0
	l.position = Vector3(0, 5.0, 0)
	g.add_child(l)
	# Свет у ворот: снаружи цех читался тёмным прямоугольником.
	var entry := OmniLight3D.new()
	entry.light_color = Color("#ffc68a")
	entry.light_energy = 2.2
	entry.omni_range = 12.0
	entry.position = Vector3(0, 3.0, -6.0)
	g.add_child(entry)


func _build_warehouse(pos: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	_mesh_box(g, Vector3(16, 0.3, 11), Vector3(0, 0.15, 0), _mats["concrete"])
	# Стены с проломами
	# Глухая стена — сзади, пролом — со стороны подхода игрока (−Z).
	# Светлее, чем раньше: тёмный бетон на фоне ночи читался чёрной дырой.
	_mesh_box(g, Vector3(16, 4.6, 0.5), Vector3(0, 2.3, 5.4), _mats["concrete"])
	_mesh_box(g, Vector3(0.5, 4.6, 11), Vector3(-7.8, 2.3, 0), _mats["concrete"])
	_mesh_box(g, Vector3(5.0, 4.6, 0.5), Vector3(-5.2, 2.3, -5.4), _mats["concrete"])
	_mesh_box(g, Vector3(6.0, 4.6, 0.5), Vector3(4.6, 2.3, -5.4), _mats["concrete"])
	# Балки и обрушенная кровля
	for i in 4:
		_mesh_box(g, Vector3(16.4, 0.3, 0.4), Vector3(0, 4.7, -4.0 + i * 2.8), _mats["steel"])
	_mesh_box(g, Vector3(7.0, 0.22, 5.0), Vector3(1.0, 4.4, 1.0), _mats["rust"], Vector3(0, 8, -6))
	# Внутренний свет
	var l := OmniLight3D.new()
	l.light_color = Color("#ffc68a")
	l.light_energy = 2.4
	l.omni_range = 14.0
	l.position = Vector3(0, 3.4, 0)
	g.add_child(l)
	# Свет у самого пролома: фасад и вход должны читаться с улицы.
	var entry := OmniLight3D.new()
	entry.light_color = Color("#ffc68a")
	entry.light_energy = 2.2
	entry.omni_range = 11.0
	entry.position = Vector3(0, 2.6, -4.7)
	g.add_child(entry)
	var lamp := _mesh_box(g, Vector3(1.0, 0.1, 0.4), Vector3(0, 4.2, 0), _mats["warm"])
	lamp.rotation.z = 0.1
	# Тёплая полоса над проломом: фасад читается в темноте.
	_mesh_box(g, Vector3(4.0, 0.12, 0.08), Vector3(0, 4.1, -5.66), _mats["warm"])
	# Стеллажи и ящики внутри: без них проём выглядел чёрной дырой.
	for x in [-4.6, 0.0, 4.6]:
		_mesh_box(g, Vector3(2.2, 2.2, 0.8), Vector3(x, 1.1, 4.5), _mats["wood"])
		_add_box_collision(Vector3(2.2, 2.2, 0.8), pos + Vector3(x, 1.1, 4.5), Vector3.ZERO)
	for p in [Vector3(-4.2, 0.5, 2.0), Vector3(3.6, 0.5, 1.4), Vector3(-1.0, 0.5, 3.2)]:
		_mesh_box(g, Vector3(1.2, 1.0, 1.1), p, _mats["wood"])
		_add_box_collision(Vector3(1.2, 1.0, 1.1), pos + p, Vector3.ZERO)
	_add_box_collision(Vector3(16, 4.6, 0.5), pos + Vector3(0, 2.3, 5.4), Vector3.ZERO)
	_add_box_collision(Vector3(0.5, 4.6, 11), pos + Vector3(-7.8, 2.3, 0), Vector3.ZERO)
	# Передняя стена с проломом: два простенка. Без коллизий игрок проходит
	# сквозь бетон, хотя рядом стоит лут.
	_add_box_collision(Vector3(5.0, 4.6, 0.5), pos + Vector3(-5.2, 2.3, -5.4), Vector3.ZERO)
	_add_box_collision(Vector3(6.0, 4.6, 0.5), pos + Vector3(4.6, 2.3, -5.4), Vector3.ZERO)


func _build_crane(pos: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	_mesh_box(g, Vector3(6, 0.5, 6), Vector3(0, 0.25, 0), _mats["concrete_dark"])
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_mesh_box(g, Vector3(0.3, 12.0, 0.3), Vector3(sx * 2.4, 6.0, sz * 2.4), _mats["rust"])
	_mesh_box(g, Vector3(6.0, 0.4, 0.4), Vector3(0, 11.8, 2.4), _mats["rust"])
	_mesh_box(g, Vector3(6.0, 0.4, 0.4), Vector3(0, 11.8, -2.4), _mats["rust"])
	_mesh_box(g, Vector3(14.0, 0.6, 0.8), Vector3(4.0, 12.2, 0), _mats["steel"], Vector3(0, 0, -4))
	_mesh_cyl(g, 0.05, 6.0, Vector3(9.5, 9.2, 0), _mats["steel"], Vector3.ZERO, 6)
	_mesh_box(g, Vector3(1.2, 0.8, 0.8), Vector3(9.5, 6.0, 0), _mats["rust"])
	# Кабина крана
	_mesh_box(g, Vector3(2.2, 2.0, 2.0), Vector3(-1.0, 10.6, 0), _mats["steel"])
	_mesh_box(g, Vector3(1.0, 0.8, 1.0), Vector3(-1.0, 10.8, 0), _mats["warm"])
	var l := OmniLight3D.new()
	l.light_color = Color("#ffb060")
	l.light_energy = 2.0
	l.omni_range = 10.0
	l.position = Vector3(-1.0, 10.6, 0)
	g.add_child(l)
	_add_box_collision(Vector3(6, 12, 6), pos + Vector3(0, 6, 0), Vector3.ZERO)


func _build_rift(pos: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	# Наклонённые рельсы, уходящие вверх
	for i in 6:
		var r := RAIL.instantiate()
		r.position = Vector3(-30 + i * 12.0, 0.0, 0)
		r.rotation_degrees = Vector3(0, 0, i * 5.0)
		g.add_child(r)
		_tint_model(r, 0.58)
	# Кристаллы
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	for i in 9:
		var s := rng.randf_range(0.6, 2.0)
		var cpos := Vector3(rng.randf_range(-9, 9), s * 1.2, rng.randf_range(-6, 6))
		var c := _mesh_cyl(g, 0.0, s * 2.6, cpos,
			_mats["crystal"], Vector3(rng.randf_range(-12, 12), rng.randf_range(0, 180), rng.randf_range(-12, 12)), 5)
		c.scale = Vector3(0.7, 1.0, 0.7)
		_add_cyl_collision(s * 0.55, s * 2.6, pos + cpos)
	var l := OmniLight3D.new()
	l.light_color = Color("#a07cf0")
	l.light_energy = 3.0
	l.omni_range = 20.0
	l.position = Vector3(0, 4.0, 0)
	g.add_child(l)
	# Парящие обломки
	for i in 7:
		var p := Vector3(rng.randf_range(-8, 8), rng.randf_range(2.0, 6.0), rng.randf_range(-5, 5))
		var chunk := _mesh_box(g, Vector3(rng.randf_range(0.4, 1.2), rng.randf_range(0.2, 0.6), rng.randf_range(0.4, 1.0)),
			p, _mats["steel"], Vector3(rng.randf_range(0, 360), rng.randf_range(0, 360), rng.randf_range(0, 360)))
		var tw := chunk.create_tween().set_loops()
		tw.tween_property(chunk, "position:y", p.y + 0.5, rng.randf_range(1.6, 3.2)).set_trans(Tween.TRANS_SINE)
		tw.tween_property(chunk, "position:y", p.y, rng.randf_range(1.6, 3.2)).set_trans(Tween.TRANS_SINE)


func _build_anomalies() -> void:
	var spots := [
		{"pos": Vector3(-26, 0, 18), "reward": {"crystals": 3, "data": 1}},
		{"pos": Vector3(27, 0, 16), "reward": {"crystals": 2, "data": 2}},
	]
	for s in spots:
		var a := Anomaly.new()
		a.position = s["pos"]
		a.reward = s["reward"]
		add_child(a)
		a.harvested.connect(_on_anomaly_harvested)
		a.player_entered.connect(func(): _show_toast("АНОМАЛИЯ · НЕ ЗАДЕРЖИВАЙТЕСЬ ВНУТРИ"))


func _on_anomaly_harvested(reward: Dictionary, pos: Vector3) -> void:
	_add_loot(reward)
	AudioDirector.play_3d("heal", pos + Vector3(0, 1.2, 0), -7.0, 1.25)
	_show_toast("АРТЕФАКТ ИЗЪЯТ: " + _format_loot(reward))


func _build_extraction() -> void:
	_extract_pos = Vector3(0, 0, -4.6)
	# Состав стоит на пути z=-9 и вытянут вдоль X (модель 18.2 м в длину).
	# Ось коллайдера обязана совпадать с осью модели, иначе невидимая
	# коробка перекрывает всю зону эвакуации и в состав не попасть.
	var loco := LOCO.instantiate()
	loco.position = Vector3(0, 0.98, -9.0)
	add_child(loco)
	_add_box_collision(Vector3(18.2, 6.0, 3.8), Vector3(0, 3.0, -9.0), Vector3.ZERO)

	# Круг эвакуации
	_mesh_cyl(self, 3.0, 0.04, Vector3(0, 0.03, -4.6), _mats["amber"], Vector3.ZERO, 40)
	_mesh_cyl(self, 2.4, 0.05, Vector3(0, 0.02, -4.6), _mats["gravel"], Vector3.ZERO, 40)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffb060")
	l.light_energy = 3.0
	l.omni_range = 12.0
	l.position = Vector3(0, 1.5, -4.6)
	add_child(l)
	_mesh_box(self, Vector3(0.12, 5.0, 0.12), Vector3(-2.8, 2.5, -4.6), _mats["amber"])
	_add_box_collision(Vector3(0.3, 5.0, 0.3), Vector3(-2.8, 2.5, -4.6), Vector3.ZERO)

	var it := Interactable.new()
	it.position = Vector3(0, 0.8, -4.6)
	it.prompt = "Загрузиться в состав"
	it.radius = 3.4
	it.kind = "extract"
	add_child(it)
	it.handler = func(_p): _try_extract()


func _build_containers() -> void:
	# Ждём физический кадр: коллайдеры площадки должны попасть в пространство,
	# иначе проверка пересечений их не видит.
	await get_tree().physics_frame
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242 + hash(location_id)
	var count := int(route.get("containers", 10 + int(route.get("risk", 1))))
	# Три контейнера рядом со стартом: игрок сразу понимает, что делать
	var near := [Vector3(-4.2, 0, 12.5), Vector3(3.8, 0, 14.5), Vector3(-8.5, 0, 18.0)]
	if _is_rift():
		near = [Vector3(-3.5, 0, 12.0), Vector3(4.5, 0, 15.5), Vector3(-9.0, 0, 19.0)]
	var rng0 := RandomNumberGenerator.new()
	rng0.seed = 99
	var placed: Array[Vector3] = []
	for p0 in near:
		placed.append(p0)
		_spawn_container(p0, rng0)
	_containers = count

	var space := get_world_3d().direct_space_state
	var probe := BoxShape3D.new()
	probe.size = Vector3(1.4, 1.4, 1.4)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.collision_mask = 1
	query.collide_with_areas = false
	query.collide_with_bodies = true

	var spawn := Vector2(0.0, 7.5)
	var guard := 0
	while placed.size() < count and guard < 300:
		guard += 1
		# Двор перед площадкой: контейнеры не попадают внутрь декораций
		# (у домов и цехов сплошные коллайдеры) и не уезжают за спину.
		var p := Vector3(rng.randf_range(-30.0, 30.0), 0, rng.randf_range(5.0, 25.0))
		# Не ставим ящик в игрока и в отряд: раньше бочка могла оказаться
		# прямо в ногах на первом кадре.
		if Vector2(p.x, p.z).distance_to(spawn) < 4.5:
			continue
		var ok := true
		for q in placed:
			if q.distance_to(p) < 5.0:
				ok = false
				break
		if not ok:
			continue
		# Проверка по реальным коллайдерам: стены, столбы, вагоны, кучи.
		# Коробка приподнята над землёй, чтобы не задевать саму площадку.
		query.transform = Transform3D(Basis(), p + Vector3(0, 0.85, 0))
		if not space.intersect_shape(query, 1).is_empty():
			continue
		placed.append(p)
		_spawn_container(p, rng)
	_containers_ready = true


func _spawn_container(p: Vector3, rng: RandomNumberGenerator) -> void:
	var g := Node3D.new()
	g.position = p
	g.rotation.y = rng.randf_range(0, TAU)
	add_child(g)
	if rng.randf() < 0.72:
		var m := CRATE.instantiate()
		g.add_child(m)
		# Габариты ровно по вершинам модели: 1.18 × 0.96 × 1.08.
		_container_body(g, Vector3(1.18, 0.96, 1.08), 0.48)
	else:
		var m2 := BARREL.instantiate()
		g.add_child(m2)
		_container_body(g, Vector3(0.67, 0.97, 0.67), 0.485)
		g.rotation.z = 0.0
	# Метка, чтобы контейнер было видно издалека
	var glow := _mesh_box(g, Vector3(0.06, 0.06, 0.06), Vector3(0, 1.15, 0), _mats["amber"])
	glow.name = "LootMark"

	var it := Interactable.new()
	it.position = Vector3(0, 0.7, 0)
	it.prompt = "Обыскать"
	it.radius = 2.4
	it.kind = "loot"
	g.add_child(it)
	it.handler = func(_pl): _search(g, it, glow)


func _spawn_pet() -> void:
	if not bool(GameState.pet.get("adopted", false)) or not bool(GameState.pet.get("alive", true)):
		return
	pet = PetScript.new()
	add_child(pet)
	pet.set_target(player)
	pet.barked.connect(func(near_enemy: bool):
		if near_enemy:
			_show_toast("%s рычит: рядом рейдеры." % GameState.pet_name()))


func _build_player() -> void:
	player = PlayerCharacter.new()
	player.position = Vector3(0, 0.15, 7.5)
	player.rotation.y = PI
	add_child(player)
	player.set_combat(true)
	player.interact_pressed.connect(_on_interact)
	player.prompt_changed.connect(_on_prompt)
	player.damaged.connect(_on_damaged)
	player.died.connect(_on_player_died)
	player.hit_confirmed.connect(_on_hit)
	player.ammo_changed.connect(_on_ammo)
	player.apply_equipment(GameState.equipment)
	player.apply_state(GameState.player_state)


func _build_squad() -> void:
	var members := GameState.squad_people()
	var i := 0
	for p in members:
		if i >= GameState.MAX_SQUAD:
			break
		var m := SquadMember.new()
		m.setup(p, player, i)
		# По бокам, а не перед игроком: иначе первый кадр и прицел
		# перекрывает спина спутника.
		m.position = player.global_position + Vector3(-2.2 + i * 4.4, 0.2, 0.8)
		m.rotation.y = player.rotation.y
		m.state_changed.connect(_on_squad_state)
		add_child(m)
		_squad.append(m)
		var pid := str(p.get("id", ""))
		_squad_state[pid] = {
			"ratio": 1.0,
			"downed": false,
			"start": float(p.get("health", 100.0)),
		}
		_squad_names[pid] = str(p.get("name", "Спутник"))
		i += 1


func _on_squad_state(person_id: String, ratio: float, is_down: bool) -> void:
	var st: Dictionary = _squad_state.get(person_id, {"ratio": 1.0, "downed": false, "start": 100.0})
	st["ratio"] = ratio
	st["downed"] = is_down
	_squad_state[person_id] = st
	if squad_label != null:
		var alive := 0
		for pid in _squad_state:
			if not bool(_squad_state[pid].get("downed", false)):
				alive += 1
		squad_label.text = "ОТРЯД: %d" % alive
		squad_label.add_theme_color_override("font_color", UITheme.TEAL if alive > 0 else UITheme.RED)
	if is_down:
		_show_toast("%s ВЫБЫЛ. ОСТАЛЬНЫЕ — ДЕРЖАТЬСЯ ВМЕСТЕ." % str(_squad_names.get(person_id, "СПУТНИК")).to_upper())


func _apply_squad_result() -> void:
	var status: Array = []
	for pid in _squad_state:
		var st: Dictionary = _squad_state[pid]
		var hp := 0.0 if bool(st.get("downed", false)) else maxf(1.0, float(st.get("start", 100.0)) * float(st.get("ratio", 1.0)))
		status.append({"id": pid, "health": hp, "downed": bool(st.get("downed", false))})
	GameState.apply_squad_result(status)


func _add_box_collision(size: Vector3, pos: Vector3, rot: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation = rot
	add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)


## Коробка по фактическому AABB модели. Так вагон не «короче» своего меша
## и коллайдер не оказывается повёрнут поперёк, если модель длинная по X.
func _add_model_collision(model: Node3D) -> void:
	var box := _model_aabb(model)
	if box.size == Vector3.ZERO:
		return
	_add_box_collision(box.size, box.get_center(), Vector3.ZERO)


## Приглушает материалы модели, не меняя общий ресурс GLB.
func _tint_model(node: Node, factor: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var copy := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					copy.albedo_color = copy.albedo_color.darkened(1.0 - factor)
					copy.metallic = minf(copy.metallic, 0.4)
					mi.set_surface_override_material(s, copy)
	for c in node.get_children():
		_tint_model(c, factor)


func _model_aabb(node: Node) -> AABB:
	var out := AABB()
	var has := false
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			out = mi.global_transform * mi.get_aabb()
			has = true
	for c in node.get_children():
		var b := _model_aabb(c)
		if b.size == Vector3.ZERO:
			continue
		out = b if not has else out.merge(b)
		has = true
	return out


## Цилиндрический коллайдер для столбов и кристаллов: вертикальный,
## поэтому наклон самого меша не мешает игроку упираться в основание.
func _add_cyl_collision(radius: float, height: float, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	add_child(body)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	cs.shape = cyl
	body.add_child(cs)


## Коллайдер контейнера живёт ВНУТРИ повёрнутой группы, иначе коробка
## не совпадает с ящиком, который стоит под углом.
func _container_body(parent: Node3D, size: Vector3, y: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(0, y, 0)
	parent.add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)


# ---------------------------------------------------------------------------
# Лут
# ---------------------------------------------------------------------------
func _search(node: Node3D, it: Interactable, glow: Node3D) -> void:
	if node.has_meta("searched") or _ended:
		return
	node.set_meta("searched", true)
	_searched += 1
	var roll := _roll_loot()
	_add_loot(roll)
	var special := ItemDB.roll_special(route)
	var found := ""
	if not special.is_empty() and _loot_weight < BAG_CAPACITY - 1.0:
		var item_id := str(special.get("id", ""))
		var got := GameState.carry_add(item_id, int(special.get("count", 1)))
		if got > 0:
			found = ItemDB.item_name(item_id)
		else:
			_show_toast("РЮКЗАК ПОЛОН: %s остался в контейнере." % ItemDB.item_name(item_id))
	AudioDirector.play_3d("pickup", it.global_position, -10.0, randf_range(0.9, 1.1))
	if glow:
		glow.queue_free()
	it.remove_from_group("interactable")
	it.prompt = ""
	var tw := create_tween()
	tw.tween_property(node, "rotation_degrees:z", randf_range(-7.0, 7.0), 0.25)
	_show_toast("НАЙДЕНО: " + _format_loot(roll) + (("  + " + found) if found != "" else ""))


func _roll_loot() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var out := {}
	var table: Dictionary = route.get("loot_table", {})
	if table.is_empty():
		table = {"materials": [2, 6, 1.0]}
	var pet_bonus := GameState.pet_bonus()
	for id in table:
		var spec: Array = table[id]
		var chance := float(spec[2]) if spec.size() > 2 else 1.0
		if rng.randf() <= chance:
			var amount := float(rng.randi_range(int(spec[0]), int(spec[1])))
			out[id] = int(round(amount * (1.0 + pet_bonus)))
	# Даже на бедной точке игрок не должен уходить с пустым рюкзаком.
	if out.is_empty():
		out["materials"] = rng.randi_range(2, 5)
	return out


func _add_loot(roll: Dictionary) -> void:
	var left := BAG_CAPACITY - _loot_weight
	for id in roll:
		var amount := float(roll[id])
		var take := minf(amount, left)
		if take <= 0.0:
			_show_toast("РЮКЗАК ПОЛОН")
			return
		_loot[id] = float(_loot.get(id, 0.0)) + take
		_loot_weight += take
		left -= take
	if left <= 0.0:
		_show_toast("РЮКЗАК ПОЛОН")


func _format_loot(d: Dictionary) -> String:
	var parts: Array[String] = []
	for id in d:
		var info: Dictionary = DataDB.RESOURCES.get(id, {})
		parts.append("+%d %s" % [int(d[id]), str(info.get("short", id))])
	return "  ".join(parts)


# ---------------------------------------------------------------------------
# Бой и рейдеры
# ---------------------------------------------------------------------------
func _on_interact(target: Node) -> void:
	if target is Interactable:
		(target as Interactable).interact(player)


func _on_prompt(text: String) -> void:
	if prompt_panel == null:
		return
	if not Settings.hints_enabled():
		prompt_panel.visible = false
		return
	if text == "" and not _needs_extract_hint():
		prompt_panel.visible = false
		return
	prompt_panel.visible = true
	prompt_label.text = text if text != "" else "Вернитесь к составу и загрузитесь"


func _needs_extract_hint() -> bool:
	return not _ended and _searched >= _containers and player != null \
		and player.global_position.distance_to(_extract_pos) > 3.4


func _on_damaged(_amount: float) -> void:
	GameState.player_state["health"] = float(player.health)
	if hurt_flash == null:
		return
	hurt_flash.color.a = 0.2
	var tw := create_tween()
	tw.tween_property(hurt_flash, "color:a", 0.0, 0.32)


func _on_hit(killed: bool) -> void:
	if hit_mark == null:
		return
	hit_mark.text = "✕" if killed else "·"
	hit_mark.add_theme_color_override("font_color", UITheme.RED if killed else Color("#e8dcae"))
	hit_mark.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_property(hit_mark, "modulate:a", 0.0, 0.35)
	if killed:
		_kills += 1
		_update_threat()


func _on_ammo(mag: int, reserve: int) -> void:
	GameState.player_state["ammo"] = mag
	GameState.player_state["reserve"] = reserve
	if ammo_label:
		ammo_label.text = "%02d / %02d" % [mag, reserve]


func _on_player_died() -> void:
	if _ended:
		return
	_end(false, "death")


func _spawn_raiders() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var risk := int(route.get("risk", 1))
	var n := 1 + risk
	if _is_rift():
		n += 1
	for i in n:
		var kind := "thug"
		if risk >= 2 and i % 3 == 1:
			kind = "gunner"
		if risk >= 3 and i == n - 1:
			kind = "brute"
		var a := rng.randf_range(0, TAU)
		var d := rng.randf_range(26.0, 40.0)
		var p := player.global_position + Vector3(cos(a) * d, 0.0, sin(a) * d)
		p.y = 0.4
		var r := Raider.new()
		r.configure(kind)
		r.position = p
		add_child(r)
		r.hunt(player)
		r.killed.connect(_on_raider_killed)
		_raiders.append(r)
	_update_threat()
	_show_toast("СЛЫШНЫ ШАГИ. РЕЙДЕРЫ РЯДОМ.")


func _on_raider_killed(_pos: Vector3) -> void:
	_update_threat()
	if _kills == 1:
		_show_toast("ПЕРВЫЙ ГОТОВ. НЕ РАССЛАБЛЯТЬСЯ.")


func _update_threat() -> void:
	if threat_label == null:
		return
	var alive := 0
	for r in _raiders:
		if is_instance_valid(r) and r.has_method("take_damage") and not r.get("_dead"):
			alive += 1
	threat_label.text = "УГРОЗА: %d" % alive
	threat_label.add_theme_color_override("font_color", UITheme.RED if alive > 0 else UITheme.DIM)


# ---------------------------------------------------------------------------
# Эвакуация и итог
# ---------------------------------------------------------------------------
func _try_extract() -> void:
	if _ended:
		return
	if player.global_position.distance_to(_extract_pos) > 3.6:
		return
	var success := _loot_weight > 0.0
	_end(success, "extracted" if success else "empty")


func _end(success: bool, reason: String) -> void:
	if _ended:
		return
	_ended = true
	GameState.player_state = player.capture_state()
	_apply_squad_result()
	if success:
		AudioDirector.play_2d("horn", -10.0)
	player.set_combat(false)
	player.set_mouse_look(false)
	player.set_physics_process(false)
	_show_overlay(success, reason)
	await get_tree().create_timer(2.2).timeout
	finished.emit(success, _loot if success else {}, reason)


func _show_banner() -> void:
	if banner == null:
		return
	banner.text = "ВЫЛАЗКА · %s" % str(route.get("name", ""))
	banner.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.5)
	tw.tween_interval(2.6)
	tw.tween_property(banner, "modulate:a", 0.0, 0.8)


# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)

	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	hurt_flash = ColorRect.new()
	hurt_flash.color = Color(0.55, 0.05, 0.03, 0.0)
	hurt_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	hurt_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hurt_flash)

	# Локация
	var top_left := PanelContainer.new()
	top_left.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.74), Color(0.18, 0.20, 0.18, 0.8), 3))
	top_left.position = Vector2(16, 16)
	top_left.custom_minimum_size = Vector2(330, 0)
	root.add_child(top_left)
	var tv := UITheme.vbox(3)
	top_left.add_child(tv)
	tv.add_child(UITheme.label(str(route.get("name", "")), 17, UITheme.TEXT))
	tv.add_child(UITheme.dim_label(str(route.get("subtitle", "")), 11))
	var chips := UITheme.hbox(6)
	chips.add_child(UITheme.chip("РИСК %d/3" % int(route.get("risk", 1)),
		UITheme.RED if int(route.get("risk", 1)) >= 3 else UITheme.AMBER))
	var task := _task_title()
	if task != "":
		var tl := UITheme.dim_label(task, 11)
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chips.add_child(tl)
	tv.add_child(chips)
	tv.add_child(UITheme.dim_label("%s · %.0f°C" % [
		GameState.weather_name(), GameState.temperature], 10))

	# Таймер
	timer_label = UITheme.label("04:00", 30, UITheme.AMBER)
	timer_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	timer_label.position = Vector2(-90, 12)
	timer_label.custom_minimum_size = Vector2(180, 0)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	timer_label.add_theme_constant_override("outline_size", 6)
	root.add_child(timer_label)
	var tcap := UITheme.dim_label("СОСТАВ УЙДЁТ ЧЕРЕЗ", 10)
	tcap.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tcap.position = Vector2(-90, 48)
	tcap.custom_minimum_size = Vector2(180, 0)
	tcap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(tcap)

	# Угроза и дистанция — на подложке, иначе текст теряется на светлом небе.
	var tr_panel := PanelContainer.new()
	tr_panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.55), Color(0.18, 0.20, 0.18, 0.6), 3))
	tr_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_panel.position = Vector2(-272, 16)
	tr_panel.custom_minimum_size = Vector2(256, 0)
	root.add_child(tr_panel)
	var top_right := UITheme.vbox(4)
	top_right.custom_minimum_size = Vector2(240, 0)
	tr_panel.add_child(top_right)
	threat_label = UITheme.label("УГРОЗА: 0", 12, UITheme.DIM)
	threat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_right.add_child(threat_label)
	squad_label = UITheme.dim_label("ОТРЯД: %d" % _squad.size(), 11)
	squad_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_right.add_child(squad_label)
	distance_label = UITheme.dim_label("", 12)
	distance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_right.add_child(distance_label)

	# Здоровье / силы
	var vitals := PanelContainer.new()
	vitals.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.7), Color(0.18, 0.20, 0.18, 0.7), 3))
	vitals.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	vitals.position = Vector2(16, -96)
	vitals.custom_minimum_size = Vector2(262, 78)
	root.add_child(vitals)
	var vv := UITheme.vbox(5)
	vitals.add_child(vv)
	var hrow := UITheme.hbox(8)
	hrow.add_child(UITheme.dim_label("ЗДОРОВЬЕ", 11))
	hrow.add_child(UITheme.spacer())
	vv.add_child(hrow)
	hp_bar = UITheme.bar(100, 100, UITheme.RED, 6)
	vv.add_child(hp_bar)
	var srow := UITheme.hbox(8)
	srow.add_child(UITheme.dim_label("СИЛЫ", 11))
	srow.add_child(UITheme.spacer())
	vv.add_child(srow)
	stam_bar = UITheme.bar(100, 100, UITheme.TEAL, 4)
	vv.add_child(stam_bar)

	# Рюкзак и патроны
	var right := PanelContainer.new()
	right.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.7), Color(0.18, 0.20, 0.18, 0.7), 3))
	right.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	right.position = Vector2(-286, -120)
	right.custom_minimum_size = Vector2(270, 0)
	root.add_child(right)
	var rv := UITheme.vbox(5)
	right.add_child(rv)
	var arow := UITheme.hbox(8)
	arow.add_child(UITheme.dim_label("ПАТРОНЫ", 11))
	arow.add_child(UITheme.spacer())
	ammo_label = UITheme.label("%02d / %02d" % [player.ammo, player.reserve], 16, UITheme.TEXT)
	arow.add_child(ammo_label)
	rv.add_child(arow)
	var brow := UITheme.hbox(8)
	brow.add_child(UITheme.dim_label("РЮКЗАК", 11))
	brow.add_child(UITheme.spacer())
	weight_label = UITheme.label("0 / %d" % int(BAG_CAPACITY), 11, UITheme.DIM)
	brow.add_child(weight_label)
	rv.add_child(brow)
	weight_bar = UITheme.bar(0, BAG_CAPACITY, UITheme.AMBER, 4)
	rv.add_child(weight_bar)

	# Подсказка
	prompt_panel = PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.05, 0.06, 0.05, 0.92), Color(0.35, 0.38, 0.30, 0.9), 4))
	prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_panel.position = Vector2(-190, -132)
	prompt_panel.custom_minimum_size = Vector2(380, 0)
	prompt_panel.visible = false
	root.add_child(prompt_panel)
	var ph := UITheme.hbox(10)
	prompt_panel.add_child(ph)
	ph.add_child(UITheme.chip("E", UITheme.AMBER))
	prompt_label = UITheme.label("", 15, UITheme.TEXT)
	ph.add_child(prompt_label)

	# Перекрестие
	crosshair = Control.new()
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)
	for i in 4:
		var line := ColorRect.new()
		line.color = Color(0.92, 0.88, 0.76, 0.8)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match i:
			0:
				line.position = Vector2(-1, -11)
				line.size = Vector2(2, 6)
			1:
				line.position = Vector2(-1, 5)
				line.size = Vector2(2, 6)
			2:
				line.position = Vector2(-11, -1)
				line.size = Vector2(6, 2)
			3:
				line.position = Vector2(5, -1)
				line.size = Vector2(6, 2)
		crosshair.add_child(line)
	hit_mark = UITheme.label("", 26, UITheme.RED)
	hit_mark.set_anchors_preset(Control.PRESET_CENTER)
	hit_mark.position = Vector2(-8, -14)
	hit_mark.modulate.a = 0.0
	root.add_child(hit_mark)

	toast = UITheme.label("", 14, UITheme.AMBER)
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.position = Vector2(-300, 96)
	toast.custom_minimum_size = Vector2(600, 0)
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	toast.add_theme_constant_override("outline_size", 5)
	toast.modulate.a = 0.0
	root.add_child(toast)

	banner = UITheme.label("", 24, UITheme.TEXT)
	banner.set_anchors_preset(Control.PRESET_CENTER)
	# Выше площадки: баннер не должен закрывать фасад в первый кадр.
	banner.position = Vector2(-400, -310)
	banner.custom_minimum_size = Vector2(800, 0)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	banner.add_theme_constant_override("outline_size", 8)
	root.add_child(banner)

	# Оверлей финала
	overlay = ColorRect.new()
	overlay.color = Color(0.015, 0.018, 0.016, 0.0)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(overlay)
	overlay_title = UITheme.label("", 40, UITheme.AMBER)
	overlay_title.set_anchors_preset(Control.PRESET_CENTER)
	overlay_title.position = Vector2(-400, -64)
	overlay_title.custom_minimum_size = Vector2(800, 0)
	overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_title.modulate.a = 0.0
	root.add_child(overlay_title)
	overlay_sub = UITheme.dim_label("", 15)
	overlay_sub.set_anchors_preset(Control.PRESET_CENTER)
	overlay_sub.position = Vector2(-400, 8)
	overlay_sub.custom_minimum_size = Vector2(800, 0)
	overlay_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_sub.modulate.a = 0.0
	root.add_child(overlay_sub)

	# Пауза
	pause_root = Control.new()
	pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.visible = false
	pause_root.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_root.z_index = 100
	root.add_child(pause_root)
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.011, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_root.add_child(dim)
	var pc := CenterContainer.new()
	pc.set_anchors_preset(Control.PRESET_FULL_RECT)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_root.add_child(pc)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 0)
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color("#101411"), Color("#3b443b"), 5, 1))
	pc.add_child(panel)
	var pv := UITheme.vbox(10)
	panel.add_child(pv)
	pv.add_child(UITheme.label("ПАУЗА", 22, UITheme.TEXT))
	pv.add_child(UITheme.dim_label("Вылазка не останавливает время состава.", 12))
	var resume := UITheme.button("ПРОДОЛЖИТЬ", true, 42)
	resume.pressed.connect(_resume)
	pv.add_child(resume)
	var settings := UITheme.button("НАСТРОЙКИ", false, 38)
	settings.pressed.connect(_open_settings)
	pv.add_child(settings)
	var abort := UITheme.button("ПОКИНУТЬ ВЫЛАЗКУ", false, 38)
	abort.pressed.connect(func():
		_resume()
		_end(false, "abort")
	)
	pv.add_child(abort)


func _task_title() -> String:
	for t in GameState.tasks:
		if str(t["id"]) == task_id:
			return str(t["title"])
	return ""


func _show_toast(text: String) -> void:
	if toast == null:
		return
	toast.text = text
	if _toast_tween and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	toast.modulate.a = 0.0
	_toast_tween.tween_property(toast, "modulate:a", 1.0, 0.14)
	_toast_tween.tween_interval(2.0)
	_toast_tween.tween_property(toast, "modulate:a", 0.0, 0.5)


func _show_overlay(success: bool, reason: String) -> void:
	overlay_title.text = "ЭВАКУАЦИЯ" if success else "ВЫЛАЗКА ПРОВАЛЕНА"
	overlay_title.add_theme_color_override("font_color", UITheme.AMBER if success else UITheme.RED)
	match reason:
		"death":
			overlay_sub.text = "Вас нашли свои. Лут потерян, время ушло."
		"empty":
			overlay_sub.text = "Состав ушёл пустым. Контракт не закрыт."
		"abort":
			overlay_sub.text = "Вы покинули площадку до погрузки."
		"timeout":
			overlay_sub.text = "Состав ушёл без вас. Придётся возвращаться пешком."
		_:
			overlay_sub.text = "Груз в вагоне: " + _format_loot(_loot)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(overlay, "color:a", 0.72, 0.4)
	tw.tween_property(overlay_title, "modulate:a", 1.0, 0.5)
	tw.tween_property(overlay_sub, "modulate:a", 1.0, 0.7)


func _resume() -> void:
	_paused = false
	pause_root.visible = false
	player.set_mouse_look(true)
	player.set_physics_process(true)


func _open_settings() -> void:
	var menu := SettingsMenu.new()
	pause_root.add_child(menu)


func _on_settings_changed(section: String, _key: String, _value: Variant) -> void:
	if (section == "gameplay" or section == "all") and not Settings.hints_enabled():
		if prompt_panel != null:
			prompt_panel.visible = false


func _toggle_pause() -> void:
	if player == null:
		return
	_paused = not _paused
	pause_root.visible = _paused
	# В паузе мышь обязана быть видимой, иначе кнопки не нажать.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _paused else Input.MOUSE_MODE_CAPTURED
	player.set_mouse_look(not _paused)
	player.set_physics_process(not _paused)


func _open_inventory() -> void:
	if _ended or _inventory_open:
		return
	_inventory_open = true
	_paused = true
	pause_root.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if player:
		player.set_mouse_look(false)
		player.set_physics_process(false)
	_inventory_menu = InventoryMenuScript.new()
	_inventory_menu.mode = "expedition"
	_inventory_menu.closed.connect(_close_inventory)
	ui.add_child(_inventory_menu)


func _close_inventory() -> void:
	_inventory_open = false
	_paused = false
	if _inventory_menu != null and is_instance_valid(_inventory_menu):
		_inventory_menu.queue_free()
	_inventory_menu = null
	if not _ended and player:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player.set_mouse_look(true)
		player.set_physics_process(true)


func _unhandled_input(event: InputEvent) -> void:
	if _ended:
		return
	if event.is_action_pressed("inventory") and not _paused:
		_open_inventory()
		get_viewport().set_input_as_handled()
		return
	if _inventory_open:
		return
	if event.is_action_pressed("pause"):
		_toggle_pause()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Кадр
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	if _ended or player == null:
		return
	if not _paused:
		_time_left = maxf(0.0, _time_left - delta)
		_spawn_timer -= delta
		if _time_left <= 30.0 and not _warned_30:
			_warned_30 = true
			AudioDirector.play_2d("beep", -12.0)
			_show_toast("30 СЕКУНД ДО ОТПРАВЛЕНИЯ")
		if _time_left <= 10.0 and not _warned_10:
			_warned_10 = true
			AudioDirector.play_2d("beep", -7.0, 1.22)
			_show_toast("СОСТАВ УХОДИТ. БЕГОМ!")
		if _spawn_timer <= 0.0 and _raiders.size() < 6:
			_spawn_raiders()
			_spawn_timer = 42.0
		if _time_left <= 0.0:
			_end(false, "timeout")
			return

	timer_label.text = "%02d:%02d" % [int(_time_left) / 60, int(_time_left) % 60]
	timer_label.add_theme_color_override("font_color",
		UITheme.RED if _time_left < 40.0 else UITheme.AMBER)

	hp_bar.value = player.health
	stam_bar.value = player.stamina
	var total_weight := _loot_weight + GameState.carried_weight()
	weight_bar.value = total_weight
	weight_label.text = "%d / %d" % [int(total_weight), int(BAG_CAPACITY)]
	weight_label.add_theme_color_override("font_color",
		UITheme.AMBER if total_weight >= BAG_CAPACITY - 0.5 else UITheme.DIM)

	var dist := player.global_position.distance_to(_extract_pos)
	distance_label.text = "ДО СОСТАВА: %d м" % int(dist)
	if dist <= 3.4:
		distance_label.text = "ВЫ В ЗОНЕ ЭВАКУАЦИИ · E"

	# Перекрестие проявляется в прицеле: в обычной ходьбе оно не мешает.
	var want_alpha := 1.0 if player.is_aiming() else 0.34
	crosshair.modulate.a = lerpf(crosshair.modulate.a, want_alpha, 1.0 - exp(-12.0 * delta))


# ---------------------------------------------------------------------------
# Геометрия
# ---------------------------------------------------------------------------
func _mesh_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _mesh_cyl(parent: Node3D, radius: float, height: float, pos: Vector3,
		mat: Material, rot := Vector3.ZERO, verts := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = verts
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

