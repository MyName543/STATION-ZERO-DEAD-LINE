extends Node3D
## Бункер как живое 3D-пространство: игрок ходит от третьего лица,
## доска заданий, ферма, генератор, торговец, жители и состав — объекты в мире.
## Никаких постоянных панелей управления: только подсказки и контекстные окна.

signal travel_requested(location_id: String, task_id: String)
signal board_requested
signal exit_requested

const InventoryMenuScript := preload("res://scenes/ui/InventoryMenu.gd")
const PetScript := preload("res://scripts/pets/Pet.gd")
const AtmosphereScript := preload("res://scripts/world/Atmosphere.gd")

var depot: DepotScene
var player: PlayerCharacter
var pet: Pet
var atmosphere: Atmosphere
var ui: CanvasLayer
var root: Control
var prompt_panel: PanelContainer
var prompt_label: Label
var clock_label: Label
var hint_label: Label
var hp_bar: ProgressBar
var stamina_bar: ProgressBar
var weight_label: Label
var toast: Label
var modal_root: Control

var _modal_open := false
var _paused := false
var _inventory_open := false
var _inventory_menu: Control
var _clock: Timer
var _mats := {}
var _farm_day := -1


func _ready() -> void:
	AudioDirector.set_ambient("hum", -25.0)
	_build_materials()
	_build_world()
	_build_ui()
	_build_clock()
	EventBus.time_changed.connect(_on_time)
	EventBus.weather_changed.connect(_on_weather)
	EventBus.log_added.connect(_on_log)
	_on_time(GameState.day, GameState.hour)
	_refresh_vitals()
	_apply_settings()
	Settings.changed.connect(_on_settings_changed)
	if GameState.flags.has("raid_report"):
		var report := str(GameState.flags["raid_report"])
		GameState.flags.erase("raid_report")
		if report != "":
			await get_tree().create_timer(0.6).timeout
			_show_toast(report)


func _process(_delta: float) -> void:
	_refresh_vitals()


func _build_materials() -> void:
	_mats["wood"] = _mat(Color("#3a2a1a"), 0.9)
	_mats["wood_dark"] = _mat(Color("#241a11"), 0.92)
	_mats["metal"] = _mat(Color("#3b403c"), 0.6, 0.6)
	_mats["paper"] = _mat(Color("#cfc6ae"), 0.95)
	_mats["paper_dark"] = _mat(Color("#a89d82"), 0.95)
	_mats["amber"] = _mat(Color("#d99a34"), 0.5, 0.0, Color("#ff9a22"), 2.4)
	_mats["green"] = _mat(Color("#4e6b32"), 0.85)
	_mats["green_light"] = _mat(Color("#7f9d4a"), 0.8)
	_mats["soil"] = _mat(Color("#241a12"), 1.0)
	_mats["fabric_red"] = _mat(Color("#6b2a20"), 0.95)
	_mats["fabric_teal"] = _mat(Color("#2c5f5c"), 0.95)
	_mats["lamp"] = _mat(Color("#d8e6c8"), 0.3, 0.0, Color("#cfe8b0"), 3.0)


func _mat(color: Color, rough := 0.8, metal := 0.0, emission := Color(0, 0, 0), energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _build_world() -> void:
	depot = DepotScene.new()
	depot.gameplay = true
	add_child(depot)
	atmosphere = AtmosphereScript.new()
	atmosphere.indoor = true
	add_child(atmosphere)

	_build_collision()
	_build_train_collision()
	_build_extra_lights()

	player = PlayerCharacter.new()
	player.position = Vector3(17.5, 0.05, 11.2)
	if Coop.is_client():
		player.position.x += 2.0
	player.rotation.y = deg_to_rad(106)
	add_child(player)
	player.apply_equipment(GameState.equipment)
	player.apply_state(GameState.player_state)
	if Coop.is_client() and OS.has_environment("SZ_COOP_DEBUG"):
		print("[COOP] bunker player health=%.0f state=%s" % [
			player.health, str(GameState.player_state)])
	player.interact_pressed.connect(_on_interact)
	player.prompt_changed.connect(_on_prompt)
	_spawn_pet()

	_build_board()
	_build_farm()
	_build_generator()
	_build_stall()
	_build_train_point()
	_build_workbench()
	_build_table()
	_build_lab()
	_build_pet_corner()
	_build_locker()
	_build_radio()
	_build_water()
	_build_medbay()
	_build_npcs()


func _spawn_pet() -> void:
	if not bool(GameState.pet.get("adopted", false)) or not bool(GameState.pet.get("alive", true)):
		return
	pet = PetScript.new()
	add_child(pet)
	pet.global_position = player.global_position + Vector3(2.0, 0, 1.4)
	pet.set_target(player)
	pet.barked.connect(_on_pet_bark)


func _on_pet_bark(near_enemy: bool) -> void:
	if near_enemy:
		_show_toast("%s рычит: рядом чужие." % GameState.pet_name())
		AudioDirector.play_2d("click", -22.0, 0.7)


func _build_pet_corner() -> void:
	var g := Node3D.new()
	g.position = Vector3(16.0, 0, -14.0)
	add_child(g)
	# Лежанка
	_mesh_box(g, Vector3(2.2, 0.18, 1.5), Vector3(0, 0.12, 0), _mats["fabric_red"])
	_mesh_box(g, Vector3(1.9, 0.10, 1.2), Vector3(0, 0.24, 0), _mats["paper_dark"])
	# Будка
	_mesh_box(g, Vector3(1.6, 1.2, 1.6), Vector3(-1.9, 0.6, -0.2), _mats["wood"])
	_mesh_box(g, Vector3(1.8, 0.14, 1.8), Vector3(-1.9, 1.26, -0.2), _mats["wood_dark"])
	_mesh_box(g, Vector3(0.7, 0.6, 0.06), Vector3(-1.9, 0.42, 0.6), _mats["wood_dark"])
	# Миски
	_mesh_cyl(g, 0.24, 0.10, Vector3(1.0, 0.10, 0.4), _mats["metal"])
	_mesh_cyl(g, 0.24, 0.10, Vector3(1.45, 0.10, 0.4), _mats["metal"])
	var warm := OmniLight3D.new()
	warm.light_color = Color("#ffc483")
	warm.light_energy = 1.8
	warm.omni_range = 8.0
	warm.position = Vector3(0, 2.2, 0.4)
	g.add_child(warm)
	_label3d(g, "ПИТОМЕЦ", Vector3(0, 1.55, 1.1), 36, Color("#d99a34"))
	var it := _interactable(g, Vector3(0, 0.9, 0.8), "Питомец %s" % GameState.pet_name(), 2.8, "pet")
	it.handler = func(_p): _open_pet()


func _build_lab() -> void:
	var g := Node3D.new()
	g.position = Vector3(-22.0, 0, -8.0)
	add_child(g)
	_mesh_box(g, Vector3(2.8, 0.10, 1.4), Vector3(0, 1.0, 0), _mats["metal"])
	for dx in [-1.2, 1.2]:
		_mesh_box(g, Vector3(0.10, 1.0, 0.10), Vector3(dx, 0.5, 0), _mats["metal"])
	# Колбы и трубки
	for i in 3:
		_mesh_cyl(g, 0.12, 0.36, Vector3(-0.8 + i * 0.8, 1.26, 0.1),
			_mats["green_light"] if i % 2 == 0 else _mats["amber"])
	_mesh_box(g, Vector3(1.1, 0.08, 0.5), Vector3(0.0, 1.54, 0), _mats["paper_dark"])
	var chem_light := OmniLight3D.new()
	chem_light.light_color = Color("#c08ad9")
	chem_light.light_energy = 2.0
	chem_light.omni_range = 7.0
	chem_light.position = Vector3(0, 2.1, 0.2)
	g.add_child(chem_light)
	_label3d(g, "ЛАБОРАТОРИЯ", Vector3(0, 2.0, 1.0), 34, Color("#c06ad9"))
	var it := _interactable(g, Vector3(0, 1.1, 0.8), "Химический стол", 2.8, "lab")
	it.handler = func(_p): _open_lab()
	_solid(Vector3(3.0, 1.2, 1.5), Vector3(-22.0, 0.6, -8.0))


func _build_locker() -> void:
	var g := Node3D.new()
	g.position = Vector3(24.0, 0, 2.0)
	add_child(g)
	_mesh_box(g, Vector3(1.2, 2.0, 0.7), Vector3(0, 1.0, 0), _mats["metal"])
	for i in 3:
		_mesh_box(g, Vector3(1.0, 0.04, 0.02), Vector3(0, 1.5 - i * 0.45, 0.36), _mats["wood_dark"])
	_label3d(g, "СКЛАД", Vector3(0, 2.25, 0.4), 30, Color("#a9c07a"))
	var it := _interactable(g, Vector3(0, 1.1, 0.6), "Открыть склад", 2.6, "locker")
	it.handler = func(_p): _open_inventory()
	_solid(Vector3(1.2, 2.0, 0.7), Vector3(24.0, 1.0, 2.0))


func _build_radio() -> void:
	var g := Node3D.new()
	g.position = Vector3(-13.0, 0, -12.0)
	add_child(g)
	_mesh_box(g, Vector3(1.8, 0.9, 0.9), Vector3(0, 0.45, 0), _mats["metal"])
	_mesh_box(g, Vector3(1.6, 0.08, 0.7), Vector3(0, 0.95, 0), _mats["wood_dark"])
	_mesh_box(g, Vector3(0.8, 0.45, 0.08), Vector3(0, 1.2, 0.3), _mats["paper_dark"])
	for i in 3:
		_mesh_cyl(g, 0.06, 0.10, Vector3(-0.5 + i * 0.5, 1.08, 0.0), _mats["amber"])
	_mesh_cyl(g, 0.025, 1.6, Vector3(0.7, 1.9, 0.0), _mats["metal"])
	_label3d(g, "РАДИО", Vector3(0, 2.55, 0.3), 32, Color("#d99a34"))
	var it := _interactable(g, Vector3(0, 1.0, 0.7), "Включить радио", 2.6, "radio")
	it.handler = func(_p): _open_radio()
	_solid(Vector3(1.9, 1.0, 1.0), Vector3(-13.0, 0.5, -12.0))


func _build_water() -> void:
	var g := Node3D.new()
	g.position = Vector3(-24.0, 0, 4.0)
	add_child(g)
	for i in 2:
		_mesh_cyl(g, 0.75, 2.0, Vector3(-1.0 + i * 2.0, 1.0, 0), _mats["metal"])
		_mesh_cyl(g, 0.82, 0.12, Vector3(-1.0 + i * 2.0, 2.0, 0), _mats["wood_dark"])
	_mesh_box(g, Vector3(2.2, 0.12, 0.12), Vector3(0, 1.8, 0.8), _mats["metal"])
	_mesh_box(g, Vector3(0.08, 1.0, 0.08), Vector3(-2.0, 1.5, 0.8), _mats["metal"])
	var cool := OmniLight3D.new()
	cool.light_color = Color("#8fd9d0")
	cool.light_energy = 1.4
	cool.omni_range = 7.0
	cool.position = Vector3(0, 2.4, 0.4)
	g.add_child(cool)
	_label3d(g, "ВОДА", Vector3(0, 2.8, 0.4), 32, Color("#4b9b97"))
	var it := _interactable(g, Vector3(0, 1.1, 0.9), "Осмотреть водоочиститель", 3.0, "water")
	it.handler = func(_p): _open_module("water")
	_solid(Vector3(3.4, 2.1, 1.8), Vector3(-24.0, 1.05, 4.0))


func _build_medbay() -> void:
	var g := Node3D.new()
	g.position = Vector3(-24.0, 0, -2.0)
	add_child(g)
	_mesh_box(g, Vector3(1.2, 0.55, 2.1), Vector3(0, 0.28, 0), _mats["metal"])
	_mesh_box(g, Vector3(1.0, 0.12, 1.9), Vector3(0, 0.58, 0), _mats["paper"])
	_mesh_box(g, Vector3(0.6, 0.7, 0.8), Vector3(1.5, 0.35, -0.4), _mats["wood_dark"])
	_mesh_box(g, Vector3(0.5, 0.25, 0.06), Vector3(-0.8, 1.6, 0.8), _mats["paper"])
	_mesh_box(g, Vector3(0.12, 0.5, 0.06), Vector3(-0.8, 1.6, 0.8), _mats["fabric_red"])
	var med_light := OmniLight3D.new()
	med_light.light_color = Color("#ffd0b0")
	med_light.light_energy = 1.3
	med_light.omni_range = 6.0
	med_light.position = Vector3(0, 2.0, 0.3)
	g.add_child(med_light)
	_label3d(g, "МЕДОТСЕК", Vector3(0, 2.1, 0.8), 32, Color("#b44b3a"))
	var it := _interactable(g, Vector3(0, 1.0, 0.9), "Осмотреть медотсек", 2.8, "medbay")
	it.handler = func(_p): _open_module("medbay")
	_solid(Vector3(2.4, 0.7, 2.1), Vector3(-24.0, 0.35, -2.0))


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(110, 1.0, 90)
	floor_shape.shape = floor_box
	floor_shape.position = Vector3(0, -0.5, 0)
	body.add_child(floor_shape)
	# Невидимые границы зала — совпадают с видимыми стенами депо,
	# иначе игрок проходит сквозь бетон и упирается в невидимую плоскость.
	var walls := [
		[Vector3(60, 12, 0.7), Vector3(0, 6, -17.0)],
		[Vector3(0.6, 12, 40), Vector3(-29.0, 6, 0)],
		[Vector3(0.6, 12, 40), Vector3(29.0, 6, 0)],
		[Vector3(60, 12, 1), Vector3(0, 6, 24.0)],
	]
	for w in walls:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = w[0]
		cs.shape = bs
		cs.position = w[1]
		body.add_child(cs)


func _build_train_collision() -> void:
	# Состав: локомотив (18.2 м) + два вагона по 12.4 м. Коробка обязана
	# накрывать весь состав, иначе задний вагон — декорация, сквозь которую ходят.
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(44.0, 5.0, 3.8)
	cs.shape = bs
	cs.position = Vector3(-12.4, 2.5, 0)
	body.add_child(cs)


## Твёрдый объём декора: доска, грядки, прилавок. Без этого игрок
## проходит сквозь мебель, хотя она выглядит как препятствие.
func _solid(size: Vector3, pos: Vector3, rot_deg := Vector3.ZERO) -> StaticBody3D:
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


func _build_extra_lights() -> void:
	var spots := [
		[Vector3(20.0, 5.0, 8.0), 1.8, 11.0],
		[Vector3(9.0, 5.2, 4.0), 1.4, 10.0],
		[Vector3(-3.0, 5.2, 5.0), 1.3, 10.0],
		[Vector3(-8.5, 4.6, -10.0), 1.5, 8.0],
		[Vector3(14.0, 4.4, -6.0), 1.2, 8.0],
		[Vector3(22.0, 4.8, 15.0), 1.5, 12.0],
		[Vector3(4.0, 4.8, 17.0), 1.2, 11.0],
		[Vector3(-22.0, 4.6, 10.0), 1.3, 12.0],
		[Vector3(-26.0, 4.6, -6.0), 1.1, 12.0],
		# Передние ворота: раньше эта сторона зала была чёрной.
		[Vector3(0.0, 6.0, 20.0), 1.5, 14.0],
		[Vector3(-20.0, 5.4, 21.0), 1.1, 12.0],
	]
	for s in spots:
		var l := OmniLight3D.new()
		l.light_color = Color("#ffb877")
		l.light_energy = s[1]
		l.omni_range = s[2]
		l.omni_attenuation = 1.3
		l.position = s[0]
		l.shadow_enabled = false
		add_child(l)
		# Видимый патрон лампы
		var bulb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.09
		sm.height = 0.18
		bulb.mesh = sm
		bulb.material_override = _mats["amber"]
		bulb.position = s[0]
		add_child(bulb)


# ---------------------------------------------------------------------------
# Доска заданий
# ---------------------------------------------------------------------------
func _build_board() -> void:
	var g := Node3D.new()
	g.position = Vector3(-8.5, 0, -14.2)
	add_child(g)

	_mesh_box(g, Vector3(3.6, 2.6, 0.14), Vector3(0, 2.35, 0), _mats["wood_dark"])
	_mesh_box(g, Vector3(3.2, 2.2, 0.06), Vector3(0, 2.35, 0.09), _mats["paper_dark"])
	# Рама
	for dx in [-1.85, 1.85]:
		_mesh_box(g, Vector3(0.14, 2.8, 0.18), Vector3(dx, 2.35, 0.02), _mats["wood"])
	for dz in [1.15, -1.15]:
		_mesh_box(g, Vector3(3.9, 0.14, 0.18), Vector3(0, 2.35 + dz, 0.02), _mats["wood"])
	# Ножки
	for dx in [-1.6, 1.6]:
		_mesh_box(g, Vector3(0.16, 1.1, 0.16), Vector3(dx, 0.55, 0), _mats["wood_dark"])
	# Листы с контрактами
	var papers := [Vector3(-0.95, 2.75, 0.13), Vector3(0.15, 2.85, 0.14), Vector3(1.0, 2.65, 0.13)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for i in papers.size():
		var p := _mesh_box(g, Vector3(0.78, 1.02, 0.01), papers[i], _mats["paper"],
			Vector3(0, 0, rng.randf_range(-2.5, 2.5)))
		for j in 5:
			_mesh_box(g, Vector3(0.58, 0.012, 0.002),
				papers[i] + Vector3(0, 0.35 - j * 0.13, 0.009), _mats["paper_dark"],
				Vector3(0, 0, p.rotation.z))
		# Кнопка-крепление
		_mesh_cyl(g, 0.035, 0.03, papers[i] + Vector3(0, 0.42, 0.02),
			_mats["amber"], Vector3(deg_to_rad(90), 0, 0))
	# Заголовок
	var lbl := _label3d(g, "ЗАДАНИЯ", Vector3(0, 3.9, 0.2), 72, Color("#d99a34"))
	lbl.outline_size = 3
	# Лампа над доской
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("#ffbf78")
	lamp.light_energy = 2.5
	lamp.omni_range = 6.0
	lamp.position = Vector3(0, 3.9, 0.8)
	g.add_child(lamp)

	var it := _interactable(g, Vector3(0, 2.0, 0.4), "Прочитать доску заданий", 3.2, "board")
	it.handler = func(_p): _open_board()
	_solid(Vector3(3.9, 2.8, 0.32), Vector3(-8.5, 1.4, -14.2))


# ---------------------------------------------------------------------------
# Ферма
# ---------------------------------------------------------------------------
func _build_farm() -> void:
	var g := Node3D.new()
	g.position = Vector3(11.0, 0, -8.2)
	add_child(g)
	_mesh_box(g, Vector3(8.2, 0.08, 3.4), Vector3(0, 0.04, 0), _mats["metal"])
	for i in 3:
		var x := -2.6 + i * 2.6
		_mesh_box(g, Vector3(2.3, 0.55, 1.5), Vector3(x, 0.30, 0), _mats["wood"])
		_mesh_box(g, Vector3(2.1, 0.10, 1.3), Vector3(x, 0.58, 0), _mats["soil"])
		# Грядки: стебли и листья
		for j in 6:
			var px := x - 0.85 + (j % 3) * 0.55
			var pz := -0.42 + int(j / 3.0) * 0.8
			_mesh_cyl(g, 0.018, 0.34, Vector3(px, 0.78, pz), _mats["green"], Vector3.ZERO, 6)
			var leaf := _mesh_sphere(g, 0.11, Vector3(px, 0.92, pz), _mats["green_light"])
			leaf.scale = Vector3(1.2, 0.45, 1.0)
	# Лампы
	for i in 2:
		var x2 := -2.0 + i * 3.8
		_mesh_box(g, Vector3(2.6, 0.06, 0.22), Vector3(x2, 2.55, 0), _mats["lamp"])
		_mesh_box(g, Vector3(0.08, 1.4, 0.08), Vector3(x2, 3.2, 0), _mats["metal"])
		var l := OmniLight3D.new()
		l.light_color = Color("#cfe8a8")
		l.light_energy = 2.2
		l.omni_range = 7.0
		l.position = Vector3(x2, 2.3, 0)
		g.add_child(l)
	# Табличка
	_label3d(g, "ФЕРМА", Vector3(0, 2.0, 1.9), 46, Color("#a9c07a"))
	var it := _interactable(g, Vector3(0, 1.0, 1.2), "Осмотреть ферму", 3.4, "farm")
	it.handler = func(_p): _open_farm()
	# Грядки — низкие, но через них не пройти: это рабочая зона.
	_solid(Vector3(8.2, 0.62, 3.4), Vector3(11.0, 0.31, -8.2))


# ---------------------------------------------------------------------------
# Генератор
# ---------------------------------------------------------------------------
func _build_generator() -> void:
	var it := _interactable(self, Vector3(-14.5, 1.0, -5.6), "Осмотреть генератор", 3.0, "generator")
	it.handler = func(_p): _open_generator()
	var l := Label3D.new()
	l.font = UITheme.label3d_font()
	l.text = "ГЕНЕРАТОР"
	l.font_size = 44
	l.pixel_size = 0.007
	l.modulate = Color("#d99a34")
	l.outline_size = 3
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.position = Vector3(-14.5, 2.6, -6.2)
	add_child(l)


# ---------------------------------------------------------------------------
# Ларёк торговца
# ---------------------------------------------------------------------------
func _build_stall() -> void:
	var g := Node3D.new()
	g.position = Vector3(17.0, 0, -2.5)
	add_child(g)
	_mesh_box(g, Vector3(3.4, 1.0, 1.2), Vector3(0, 0.5, 0), _mats["wood"])
	_mesh_box(g, Vector3(3.6, 0.10, 1.4), Vector3(0, 1.05, 0), _mats["metal"])
	for dx in [-1.6, 1.6]:
		_mesh_box(g, Vector3(0.1, 2.4, 0.1), Vector3(dx, 1.2, -0.5), _mats["wood_dark"])
	# Навес в полоску
	for i in 5:
		_mesh_box(g, Vector3(0.7, 0.06, 2.0), Vector3(-1.4 + i * 0.7, 2.45, 0),
			_mats["fabric_red"] if i % 2 == 0 else _mats["paper"], Vector3(deg_to_rad(-8), 0, 0))
	# Товар
	_mesh_box(g, Vector3(0.5, 0.3, 0.5), Vector3(-1.0, 1.25, 0.2), _mats["wood"])
	_mesh_cyl(g, 0.16, 0.24, Vector3(0.2, 1.2, 0.15), _mats["metal"])
	_mesh_box(g, Vector3(0.3, 0.24, 0.24), Vector3(1.0, 1.22, 0.1), _mats["paper"])
	_label3d(g, "ОБМЕН", Vector3(0, 2.9, 0), 48, Color("#d99a34"))
	var trader := NpcBody.new()
	trader.role = "trader"
	trader.variant = 1
	trader.activity = "work"
	trader.position = Vector3(0, 0, -1.3)
	trader.rotation.y = PI
	g.add_child(trader)
	_label3d(g, "ТОРГОВЕЦ · ДЕМЬЯН", Vector3(0, 2.62, -1.3), 30, Color("#c9b98a"))

	var it := _interactable(g, Vector3(0, 1.0, 1.3), "Поговорить с торговцем", 3.0, "trader")
	it.handler = func(_p): _open_trade()
	# Прилавок
	_solid(Vector3(3.6, 1.1, 1.4), Vector3(17.0, 0.55, -2.5))


# ---------------------------------------------------------------------------
# Состав
# ---------------------------------------------------------------------------
func _build_train_point() -> void:
	var it := _interactable(self, Vector3(4.5, 1.0, 2.5), "Сесть в состав «Гвоздь»", 3.4, "train")
	it.handler = func(_p): _open_travel()
	var l := Label3D.new()
	l.font = UITheme.label3d_font()
	l.text = "«ГВОЗДЬ»"
	l.font_size = 48
	l.pixel_size = 0.008
	l.modulate = Color("#e0b34a")
	l.outline_size = 3
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = Vector3(4.5, 2.3, 2.6)
	add_child(l)
	_build_crew()


## Экипаж состава стоит у вагонов: машинист проверяет локомотив, стрелок
## держит низкую готовность. Это живые роли, а не таблички в меню.
func _build_crew() -> void:
	var driver := NpcBody.new()
	driver.role = "crew"
	driver.variant = 1
	driver.activity = "work"
	driver.position = Vector3(-3.4, 0, 2.65)
	driver.rotation.y = deg_to_rad(-90)
	add_child(driver)
	_label3d(self, "МАШИНИСТ · ГУРВИЧ", Vector3(-3.4, 2.25, 2.65), 30, Color("#c9b98a"))

	var gunner := NpcBody.new()
	gunner.role = "guard"
	gunner.variant = 3
	gunner.activity = "idle"
	gunner.weapon_override = "rifle"
	gunner.position = Vector3(-14.2, 0, 2.65)
	gunner.rotation.y = deg_to_rad(90)
	add_child(gunner)
	_label3d(self, "СТРЕЛОК · ВЕРЕС", Vector3(-14.2, 2.25, 2.65), 30, Color("#c9b98a"))


# ---------------------------------------------------------------------------
# Рабочее место механика и стол для разговоров
# ---------------------------------------------------------------------------
func _build_workbench() -> void:
	var g := Node3D.new()
	g.position = Vector3(-2.0, 0, 8.2)
	add_child(g)
	_mesh_box(g, Vector3(2.0, 0.10, 0.9), Vector3(0, 0.92, 0), _mats["wood"])
	for dx in [-0.86, 0.86]:
		for dz in [-0.36, 0.36]:
			_mesh_box(g, Vector3(0.08, 0.9, 0.08), Vector3(dx, 0.45, dz), _mats["metal"])
	# Инструменты на столе: тиски, банка, ветошь.
	_mesh_box(g, Vector3(0.30, 0.12, 0.18), Vector3(-0.45, 1.03, 0.12), _mats["metal"])
	_mesh_cyl(g, 0.055, 0.18, Vector3(0.34, 1.06, 0.02), _mats["metal"], Vector3.ZERO, 8)
	_mesh_box(g, Vector3(0.26, 0.05, 0.20), Vector3(0.62, 0.99, -0.16), _mats["fabric_red"])
	# Лампа над верстаком
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("#ffcf8a")
	lamp.light_energy = 1.8
	lamp.omni_range = 4.0
	lamp.position = Vector3(0, 2.2, 0)
	g.add_child(lamp)
	_solid(Vector3(2.0, 1.0, 0.9), Vector3(-2.0, 0.5, 8.2))
	var it := _interactable(g, Vector3(0, 1.0, 0.35), "Осмотреть оружие", 2.4, "armory")
	it.handler = func(_p): _open_armory()


func _build_table() -> void:
	var g := Node3D.new()
	g.position = Vector3(4.3, 0, 10.5)
	add_child(g)
	_mesh_box(g, Vector3(1.0, 0.08, 0.8), Vector3(0, 0.78, 0), _mats["wood"])
	for dx in [-0.42, 0.42]:
		for dz in [-0.32, 0.32]:
			_mesh_box(g, Vector3(0.07, 0.78, 0.07), Vector3(dx, 0.39, dz), _mats["wood_dark"])
	# Две кружки: люди не просто стоят рядом, они делят стол.
	_mesh_cyl(g, 0.065, 0.12, Vector3(-0.22, 0.88, 0.10), _mats["metal"], Vector3.ZERO, 8)
	_mesh_cyl(g, 0.065, 0.12, Vector3(0.20, 0.88, -0.12), _mats["metal"], Vector3.ZERO, 8)
	_solid(Vector3(1.0, 0.86, 0.8), Vector3(4.3, 0.43, 10.5))


# ---------------------------------------------------------------------------
# Жители
# ---------------------------------------------------------------------------
func _build_npcs() -> void:
	# Каждый житель стоит там, где его роль читается: механик у верстака,
	# фермер у грядок, медик и охранник — за столом, инженер спит на койке.
	var layout := {
		"mechanic": [Vector3(-2.0, 0, 9.45), 0.0, "work"],
		"guard": [Vector3(5.25, 0, 10.5), 90.0, "rest"],
		"medic": [Vector3(3.35, 0, 10.5), -90.0, "talk"],
		"farmer": [Vector3(11.0, 0, -6.15), 0.0, "work"],
	}
	var cot := Vector3(22.0, 0.0, -12.0)
	_mesh_box(self, Vector3(0.9, 0.10, 2.1), cot + Vector3(0, 0.42, 0), _mats["metal"])
	_mesh_box(self, Vector3(0.82, 0.14, 2.0), cot + Vector3(0, 0.50, 0), _mats["fabric_teal"])
	_mesh_box(self, Vector3(0.8, 0.10, 0.42), cot + Vector3(0, 0.60, 0.72), _mats["paper"])
	_mesh_box(self, Vector3(0.9, 0.14, 0.9), cot + Vector3(0, 0.60, -0.42), _mats["fabric_red"])
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_mesh_cyl(self, 0.035, 0.42, cot + Vector3(sx * 0.38, 0.21, sz * 0.9),
				_mats["metal"])
	_solid(Vector3(0.95, 0.62, 2.15), cot + Vector3(0, 0.31, 0))

	for i in GameState.people.size():
		var p: Dictionary = GameState.people[i]
		var role := str(p["role"])
		var n := NpcBody.new()
		n.role = role
		n.variant = i + 1
		n.weapon_override = "none"
		if role == "engineer":
			n.activity = "sleep"
			n.position = cot + Vector3(0, 0.57, -0.95)
			n.rotation.x = PI * 0.5
			add_child(n)
			_label3d(self, "СПИТ · %s" % str(p["name"]), cot + Vector3(0, 1.15, 0), 28,
				Color("#8f9a86"))
			continue
		if not layout.has(role):
			continue
		var s: Array = layout[role]
		n.activity = str(s[2])
		n.position = s[0]
		n.rotation.y = deg_to_rad(float(s[1]))
		add_child(n)
		var tag := Label3D.new()
		tag.font = UITheme.label3d_font()
		tag.text = "%s · %s" % [p["name"], DataDB.get_role_name(p["role"])]
		tag.font_size = 30
		# 0.005 давал ~10 px на дистанции разговора — имя не читалось.
		tag.pixel_size = 0.010
		tag.modulate = Color("#cfc6ae")
		tag.outline_size = 3
		tag.outline_modulate = Color(0, 0, 0, 0.85)
		# Механик, охранник и медик стоят близко друг к другу. Их подписи на
		# одной высоте накладывались и читались как мыльное пятно, поэтому
		# разводим их по трём ярусам: охранник выше всех, медик ниже всех.
		var lift := 0.0
		if role == "guard":
			lift = 0.9
		elif role == "mechanic":
			lift = 0.45
		tag.position = Vector3(0, 2.05 + lift, 0)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		n.add_child(tag)
		var it := _interactable(n, Vector3(0, 1.1, 0.35), "Поговорить: " + str(p["name"]), 2.6, "npc")
		it.handler = func(_pl): _open_npc(i)


# ---------------------------------------------------------------------------
# Общие помощники геометрии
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


func _mesh_sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _label3d(parent: Node3D, text: String, pos: Vector3, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.font = UITheme.label3d_font()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.006
	l.modulate = color
	l.outline_size = 3
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	parent.add_child(l)
	return l


func _interactable(parent: Node3D, pos: Vector3, prompt: String, radius: float, kind: String) -> Interactable:
	var it := Interactable.new()
	it.position = pos
	it.prompt = prompt
	it.radius = radius
	it.kind = kind
	parent.add_child(it)
	return it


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

	# Время — компактно, в углу
	var time_panel := PanelContainer.new()
	time_panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.72), Color(0.18, 0.20, 0.18, 0.8), 3))
	time_panel.position = Vector2(16, 16)
	time_panel.custom_minimum_size = Vector2(270, 0)
	root.add_child(time_panel)
	var tv := UITheme.vbox(0)
	time_panel.add_child(tv)
	clock_label = UITheme.label("СУТКИ 1 · 07:00", 17, UITheme.TEXT)
	tv.add_child(clock_label)
	tv.add_child(UITheme.dim_label("БУНКЕР-ДЕПО «УГОЛЬНАЯ»", 11))

	# Подсказка управления — на подложке: над светлым потолком текст иначе не читается.
	var hint_panel := PanelContainer.new()
	hint_panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.03, 0.04, 0.035, 0.86), Color(0.24, 0.27, 0.24, 0.9), 3))
	# Якорь top-right сам по себе растит панель вверх и обрезает текст о край
	# экрана. Поэтому задаём прямоугольник смещениями, а не position.
	hint_panel.anchor_left = 1.0
	hint_panel.anchor_right = 1.0
	hint_panel.offset_left = -436.0
	hint_panel.offset_top = 14.0
	hint_panel.offset_right = -16.0
	hint_panel.offset_bottom = 56.0
	hint_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(hint_panel)
	hint_label = UITheme.label("WASD  ·  SHIFT бег  ·  E действие  ·  I инвентарь  ·  ESC пауза", 12, UITheme.TEXT)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_label.modulate.a = 0.92
	hint_panel.add_child(hint_label)

	# Здоровье и силы
	var vitals := PanelContainer.new()
	vitals.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.66), Color(0.18, 0.20, 0.18, 0.7), 3))
	vitals.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	vitals.position = Vector2(16, -92)
	vitals.custom_minimum_size = Vector2(250, 92)
	root.add_child(vitals)
	var vv := UITheme.vbox(4)
	vitals.add_child(vv)
	var hh := UITheme.hbox(8)
	hh.add_child(UITheme.dim_label("ЗДОРОВЬЕ", 11))
	hh.add_child(UITheme.spacer())
	var hp_text := UITheme.label("100", 11, UITheme.TEXT)
	hh.add_child(hp_text)
	vv.add_child(hh)
	hp_bar = UITheme.bar(100, 100, UITheme.RED, 5)
	vv.add_child(hp_bar)
	var sh := UITheme.hbox(8)
	sh.add_child(UITheme.dim_label("СИЛЫ", 11))
	sh.add_child(UITheme.spacer())
	vv.add_child(sh)
	stamina_bar = UITheme.bar(100, 100, UITheme.TEAL, 4)
	vv.add_child(stamina_bar)
	weight_label = UITheme.dim_label("РЮКЗАК 0 / 42 кг", 10)
	vv.add_child(weight_label)

	# Подсказка взаимодействия
	prompt_panel = PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.05, 0.06, 0.05, 0.92), Color(0.35, 0.38, 0.30, 0.9), 4))
	prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_panel.position = Vector2(-170, -150)
	prompt_panel.custom_minimum_size = Vector2(340, 0)
	prompt_panel.visible = false
	root.add_child(prompt_panel)
	var ph := UITheme.hbox(10)
	prompt_panel.add_child(ph)
	ph.add_child(UITheme.chip("E", UITheme.AMBER))
	prompt_label = UITheme.label("", 15, UITheme.TEXT)
	ph.add_child(prompt_label)

	toast = UITheme.label("", 14, UITheme.AMBER)
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.position = Vector2(-260, 96)
	toast.custom_minimum_size = Vector2(520, 0)
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.modulate.a = 0.0
	root.add_child(toast)

	modal_root = Control.new()
	modal_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(modal_root)


func _refresh_vitals() -> void:
	if hp_bar == null:
		return
	hp_bar.value = GameState.player_health()
	stamina_bar.value = player.stamina if player else 100.0
	if weight_label != null:
		weight_label.text = "РЮКЗАК %.1f / %.0f кг" % [
			GameState.carried_weight(), GameState.BAG_CAPACITY]


func _build_clock() -> void:
	_clock = Timer.new()
	_clock.wait_time = GameState.HOUR_SECONDS
	_clock.autostart = true
	_clock.timeout.connect(func():
		if _modal_open or _paused:
			return
		GameState.advance_hours(1)
	)
	add_child(_clock)


func _on_time(d: int, h: int) -> void:
	if clock_label == null:
		return
	clock_label.text = "СУТКИ %d · %02d:00 · %s" % [d, h, GameState.weather_name()]


func _on_weather(_weather: String, _temperature: float) -> void:
	_on_time(GameState.day, GameState.hour)


func _on_log(text: String, kind: String) -> void:
	if kind == "hint" or kind == "system":
		return
	_show_toast(text)


func _on_prompt(text: String) -> void:
	if prompt_panel == null:
		return
	prompt_panel.visible = text != "" and Settings.hints_enabled()
	prompt_label.text = text


func _on_interact(target: Node) -> void:
	if target is Interactable:
		(target as Interactable).interact(player)


# ---------------------------------------------------------------------------
# Контекстные окна
# ---------------------------------------------------------------------------
func _open_modal(title: String, size: Vector2) -> VBoxContainer:
	_close_modal()
	_modal_open = true
	# Мышь обязана быть видимой и свободной: иначе курсор «прилипает» к центру
	# и кнопки в окне физически невозможно нажать.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if player:
		player.set_mouse_look(false)
		player.set_physics_process(false)
	modal_root.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_root.process_mode = Node.PROCESS_MODE_ALWAYS
	modal_root.z_index = 100

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.011, 0.66)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = size
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#101411"), Color("#3b443b"), 5, 1))
	center.add_child(panel)

	var outer := UITheme.vbox(8)
	panel.add_child(outer)
	var head := UITheme.hbox(10)
	head.add_child(UITheme.label(title, 19, UITheme.TEXT))
	head.add_child(UITheme.spacer())
	var close := UITheme.small_button("ЗАКРЫТЬ  ✕")
	close.pressed.connect(_close_modal)
	head.add_child(close)
	outer.add_child(head)
	outer.add_child(UITheme.separator())

	var body := UITheme.vbox(10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	return body


func _close_modal() -> void:
	_modal_open = false
	for c in modal_root.get_children():
		modal_root.remove_child(c)
		c.queue_free()
	modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if player and not _paused:
		player.set_physics_process(true)
		player.set_mouse_look(true)


func _open_board() -> void:
	var body := _open_modal("ДОСКА ЗАДАНИЙ", Vector2(700, 540))
	body.add_child(UITheme.dim_label(
		"Контракты бункера. Выезд занимает время состава и несёт риск.", 13))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var list := UITheme.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	if GameState.tasks.is_empty():
		list.add_child(UITheme.dim_label("Новых листов нет. Смена ещё не закончилась.", 14))
	for t in GameState.tasks:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#161a17"), Color("#2f362f"), 3))
		var v := UITheme.vbox(5)
		card.add_child(v)
		var h := UITheme.hbox(10)
		h.add_child(UITheme.label(t["title"], 16, UITheme.TEXT))
		h.add_child(UITheme.spacer())
		var risk := int(t["risk"])
		h.add_child(UITheme.chip("РИСК %d/3" % risk,
			UITheme.RED if risk >= 3 else (UITheme.AMBER if risk == 2 else UITheme.TEAL)))
		v.add_child(h)
		v.add_child(UITheme.dim_label(str(t["giver"]), 12))
		var desc := UITheme.label(t["desc"], 12, Color("#c4bdac"))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(desc)
		var row := UITheme.hbox(8)
		for res in t["reward"]:
			row.add_child(UITheme.label("+%s %s" % [str(t["reward"][res]),
				DataDB.RESOURCES[res]["short"]], 12, DataDB.RESOURCES[res]["color"]))
		row.add_child(UITheme.spacer())
		var task_id: String = str(t["id"])
		var dest: String = str(t.get("location", "depot_yard"))
		var b := UITheme.button("ВЫЕХАТЬ", true, 34)
		b.pressed.connect(func():
			# Гость не принимает контракт у себя: это делает хост, а сцена
			# и снимок мира приходят обратно по сети.
			if not Coop.is_client():
				GameState.accept_task(task_id)
			_close_modal()
			travel_requested.emit(dest, task_id)
		)
		row.add_child(b)
		v.add_child(row)
		list.add_child(card)


func _open_armory() -> void:
	var body := _open_modal("ОРУЖЕЙНЫЙ ШКАФ", Vector2(660, 480))
	body.add_child(UITheme.dim_label(
		"Подготовленные образцы. Выдача — после ремонта мастерской.", 13))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var list := UITheme.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	list.add_child(UITheme.label("ОГНЕСТРЕЛЬНОЕ", 15, UITheme.AMBER))
	for cat in DataDB.FIREARM_CATEGORIES:
		var names: Array[String] = []
		for w in DataDB.firearms_in_category(str(cat.get("id", ""))):
			names.append(str(w.get("name", "")))
		if names.is_empty():
			continue
		var row := UITheme.vbox(2)
		row.add_child(UITheme.dim_label(str(cat.get("name", "")), 11))
		var txt := UITheme.label(", ".join(names), 13, UITheme.TEXT)
		txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(txt)
		list.add_child(row)

	list.add_child(UITheme.separator())
	list.add_child(UITheme.label("БЛИЖНИЙ БОЙ", 15, UITheme.AMBER))
	var melee: Array[String] = []
	for w in DataDB.MELEE_WEAPONS:
		melee.append(str(w.get("name", "")))
	var mtxt := UITheme.label(", ".join(melee), 13, UITheme.TEXT)
	mtxt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(mtxt)


func _open_farm() -> void:
	var body := _open_modal("ФЕРМА", Vector2(720, 560))
	body.add_child(UITheme.dim_label(
		"Гидропоника под лампами. Семена и вода — из рюкзака и склада.", 13))
	body.add_child(UITheme.label("Вода: %.0f  ·  Семена: %d" % [
		float(GameState.resources.get("water", 0)),
		GameState.item_count("seeds", "stash")], 12, UITheme.DIM))
	body.add_child(UITheme.separator())
	for i in 3:
		var plot: Dictionary = GameState.farm_plot(i)
		var state := str(plot.get("state", "empty"))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#161a17"), Color("#2f362f"), 3))
		var row := UITheme.hbox(10)
		card.add_child(row)
		var v := UITheme.vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UITheme.label("ГРЯДКА %d" % (i + 1), 14, UITheme.TEXT))
		var status := "пусто"
		if state == "growing":
			status = "растёт · %d / %d ч" % [int(plot.get("growth", 0.0)), GameState.FARM_GROW_HOURS]
		elif state == "ready":
			status = "урожай поспел"
		v.add_child(UITheme.dim_label(status, 11))
		if state == "growing":
			v.add_child(UITheme.bar(float(plot.get("growth", 0.0)),
				GameState.FARM_GROW_HOURS, UITheme.GREEN, 4))
		row.add_child(v)
		if state == "empty":
			var plant := UITheme.button("ПОСЕЯТЬ", true, 36)
			plant.custom_minimum_size = Vector2(150, 36)
			plant.disabled = GameState.item_count("seeds", "stash") < 1 \
				or float(GameState.resources.get("water", 0)) < 2.0
			plant.pressed.connect(func():
				if Coop.is_client():
					Coop.player_action("plant", {"plot": i})
					_show_toast("Запрос отправлен хозяину сеанса.")
				else:
					GameState.plant_plot(i)
				_open_farm())
			row.add_child(plant)
		elif state == "ready":
			var harvest := UITheme.button("СОБРАТЬ", true, 36)
			harvest.custom_minimum_size = Vector2(150, 36)
			harvest.pressed.connect(func():
				if Coop.is_client():
					Coop.player_action("harvest", {"plot": i})
				else:
					GameState.harvest_plot(i)
				_open_farm())
			row.add_child(harvest)
		body.add_child(card)


func _open_lab() -> void:
	var body := _open_modal("ХИМИЧЕСКАЯ ЛАБОРАТОРИЯ", Vector2(680, 560))
	body.add_child(UITheme.dim_label(
		"Подпольная химия. Товар дорогой, но патруль умеет считать дым из трубы.", 13))
	var heat := int(GameState.farm.get("heat", 0))
	body.add_child(UITheme.label("ВНИМАНИЕ ПАТРУЛЯ: %d / 100" % heat, 13,
		UITheme.RED if heat >= 70 else UITheme.AMBER if heat >= 35 else UITheme.DIM))
	body.add_child(UITheme.bar(heat, 100, UITheme.RED if heat >= 70 else UITheme.AMBER, 5))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("Основа: %d  ·  Стимулятор: %d  ·  Компоненты: %.0f" % [
		GameState.item_count("chem_base", "stash"),
		GameState.item_count("stimulant", "stash"),
		float(GameState.resources.get("components", 0))], 12, UITheme.DIM))
	var active := bool(GameState.farm.get("chem_active", false))
	var ready := bool(GameState.farm.get("chem_ready", false))
	if active:
		body.add_child(UITheme.label("Партия идёт: %d / %d ч" % [
			int(GameState.farm.get("chem_progress", 0.0)), GameState.CHEM_BATCH_HOURS],
			14, UITheme.AMBER))
		body.add_child(UITheme.bar(float(GameState.farm.get("chem_progress", 0.0)),
			GameState.CHEM_BATCH_HOURS, UITheme.AMBER, 5))
	elif ready:
		body.add_child(UITheme.label("Партия готова к сбору.", 14, UITheme.GREEN))
	else:
		body.add_child(UITheme.dim_label("Стол чист. Нужны основа и компоненты.", 12))
	body.add_child(UITheme.spacer())
	var row := UITheme.hbox(8)
	var start := UITheme.button("ЗАПУСТИТЬ ПАРТИЮ", true, 38)
	start.disabled = active or ready \
		or GameState.item_count("chem_base", "stash") < 2 \
		or float(GameState.resources.get("components", 0)) < 1.0
	start.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("chem_start")
		else:
			GameState.start_chem_batch()
		_open_lab())
	row.add_child(start)
	var collect := UITheme.button("СОБРАТЬ", false, 38)
	collect.disabled = not ready
	collect.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("chem_collect")
		else:
			GameState.collect_chem_batch()
		_open_lab())
	row.add_child(collect)
	var sell := UITheme.button("ПРОДАТЬ ЗА 40", false, 38)
	sell.disabled = GameState.item_count("stimulant", "stash") < 1
	sell.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("chem_sell")
		else:
			GameState.sell_stimulant()
		_open_lab())
	row.add_child(sell)
	body.add_child(row)


func _open_pet() -> void:
	var body := _open_modal("ПИТОМЕЦ · %s" % GameState.pet_name(), Vector2(560, 420))
	body.add_child(UITheme.dim_label(
		"Собака ходит рядом, чует опасность и поднимает мораль. Корм — в рюкзаке.", 13))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("Сытость: %d%%   ·   Привязанность: %d%%" % [
		int(100.0 - float(GameState.pet.get("hunger", 0.0))),
		int(GameState.pet.get("loyalty", 0.0))], 15, UITheme.TEXT))
	body.add_child(UITheme.bar(100.0 - float(GameState.pet.get("hunger", 0.0)),
		100, UITheme.GREEN, 5))
	body.add_child(UITheme.bar(float(GameState.pet.get("loyalty", 0.0)),
		100, UITheme.AMBER, 5))
	body.add_child(UITheme.dim_label("Корм: %d" % (
		GameState.item_count("pet_food", "stash") + GameState.item_count("pet_food", "carry")), 12))
	body.add_child(UITheme.spacer())
	var row := UITheme.hbox(8)
	row.add_child(UITheme.spacer())
	var feed := UITheme.button("НАКОРМИТЬ", true, 38)
	feed.disabled = GameState.item_count("pet_food", "stash") <= 0 \
		and GameState.item_count("pet_food", "carry") <= 0
	feed.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("pet_feed")
		else:
			GameState.feed_pet()
		_open_pet())
	row.add_child(feed)
	body.add_child(row)


func _open_module(module_id: String) -> void:
	if not GameState.modules.has(module_id):
		return
	var def: Dictionary = DataDB.MODULES[module_id]
	var m: Dictionary = GameState.modules[module_id]
	var body := _open_modal(str(def["name"]).to_upper(), Vector2(620, 480))
	body.add_child(UITheme.dim_label(
		"Модуль бункера: уровень, состояние и люди. Без работников мощность падает.", 13))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("УРОВЕНЬ %d / %d   ·   СОСТОЯНИЕ %d%%" % [
		int(m["level"]), int(def["max_level"]), int(float(m["condition"]) * 100.0)],
		16, UITheme.TEXT))
	body.add_child(UITheme.bar(float(m["condition"]) * 100.0, 100,
		UITheme.RED if float(m["condition"]) < 0.35 else UITheme.AMBER, 5))
	body.add_child(UITheme.dim_label("Работники: %d / %d" % [
		m["workers"].size(), int(def.get("worker_slots", 0))], 12))
	var prod := ""
	for res in def.get("prod", {}):
		prod += "+%s %s  " % [str(def["prod"][res]), str(DataDB.RESOURCES[res]["short"])]
	for res in def.get("consume", {}):
		prod += "−%s %s  " % [str(def["consume"][res]), str(DataDB.RESOURCES[res]["short"])]
	body.add_child(UITheme.label(prod.strip_edges(), 13, UITheme.DIM))
	body.add_child(UITheme.spacer())
	var upgrade := UITheme.button("УЛУЧШИТЬ ДО %d" % (int(m["level"]) + 1), true, 38)
	var cost := DataDB.module_upgrade_cost(module_id, int(m["level"]))
	var cost_text: Array[String] = []
	for res in cost:
		cost_text.append("%d %s" % [int(cost[res]), str(DataDB.RESOURCES[res]["short"])])
	upgrade.text = "УЛУЧШИТЬ  ·  " + ", ".join(cost_text)
	upgrade.disabled = int(m["level"]) >= int(def["max_level"]) or not GameState.can_afford(cost)
	upgrade.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("module_upgrade", {"id": module_id})
		else:
			GameState.upgrade_module(module_id)
		_open_module(module_id))
	body.add_child(upgrade)
	if module_id == "water":
		var purify := UITheme.button("ОЧИСТИТЬ ПАРТИЮ · 2 ЭНЕРГИИ", false, 38)
		purify.disabled = float(GameState.resources.get("energy", 0)) < 2.0
		purify.pressed.connect(func():
			if Coop.is_client():
				Coop.player_action("module_water")
			else:
				GameState.add_resource("energy", -2.0)
				GameState.add_resource("water", 8.0)
			_open_module(module_id))
		body.add_child(purify)
	if module_id == "medbay":
		var heal := UITheme.button("ЛЕЧИТЬ НАЧАЛЬНИКА · 2 МЕДИКАМЕНТА", true, 38)
		heal.disabled = GameState.player_health() >= 99.5 \
			or float(GameState.resources.get("medicine", 0)) < 2.0
		heal.pressed.connect(func():
			if Coop.is_client():
				Coop.player_action("module_heal")
			else:
				GameState.spend({"medicine": 2})
				GameState.heal_player(45.0)
			_open_module(module_id))
		body.add_child(heal)


func _open_radio() -> void:
	var body := _open_modal("РАДИОСТАНЦИЯ «УГОЛЬНАЯ»", Vector2(620, 500))
	body.add_child(UITheme.dim_label(
		"Эфир ловит обрывки чужих передач. Погода, патрули, составы — всё связано.", 13))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("ПОГОДА: %s · %.0f°C" % [
		GameState.weather_name(), GameState.temperature], 16, UITheme.AMBER))
	body.add_child(UITheme.dim_label(
		"Видимость: %d%%   ·   Ночь: %s" % [
			int(GameState.weather_visibility() * 100.0),
			"да" if GameState.weather_is_night() else "нет"], 12))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("СОСТАВ: %d%%  ·  топливо %d%%" % [
		int(GameState.train.get("condition", 0)),
		int(GameState.train.get("fuel", 0))], 14, UITheme.TEXT))
	body.add_child(UITheme.label("ПАТРУЛЬ: %d / 100   ·   питомец: %s" % [
		int(GameState.farm.get("heat", 0)), GameState.pet_name()], 13,
		UITheme.RED if int(GameState.farm.get("heat", 0)) >= 70 else UITheme.DIM))
	body.add_child(UITheme.spacer())
	var row := UITheme.hbox(8)
	row.add_child(UITheme.spacer())
	var listen := UITheme.button("СЛУШАТЬ ЭФИР", true, 38)
	listen.pressed.connect(func():
		var lines := [
			"«...на северном переезде чисто. Пока чисто...»",
			"«...состав с углём ушёл к узлу. Кто видел — отзовитесь...»",
			"«...не суйтесь в разлом после дождя. Слышите? Не суйтесь...»",
			"«...патруль ищет дым. Если варите — гасите трубу...»",
			"«...Ржавый? Если это ты, хозяин, — мы держим ворота...»",
		]
		GameState.add_log(lines[randi() % lines.size()], "hint")
		_show_toast("Эфир шумит, но слова разобрать можно.")
		_open_radio())
	row.add_child(listen)
	body.add_child(row)


func _open_inventory() -> void:
	if _modal_open or _paused:
		return
	_modal_open = true
	_inventory_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if player:
		player.set_mouse_look(false)
		player.set_physics_process(false)
	_inventory_menu = InventoryMenuScript.new()
	_inventory_menu.mode = "bunker"
	_inventory_menu.closed.connect(_close_inventory)
	ui.add_child(_inventory_menu)


func _close_inventory() -> void:
	_inventory_open = false
	_modal_open = false
	if _inventory_menu != null and is_instance_valid(_inventory_menu):
		_inventory_menu.queue_free()
	_inventory_menu = null
	if player and not _paused:
		player.set_mouse_look(true)
		player.set_physics_process(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _open_generator() -> void:
	var body := _open_modal("ГЕНЕРАТОР", Vector2(560, 360))
	body.add_child(UITheme.dim_label(
		"Дизельный модуль. Держит свет и насосы, пока есть топливо.", 13))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("Энергия в сети: %.0f" % float(GameState.resources.get("energy", 0)),
		17, UITheme.AMBER))
	body.add_child(UITheme.label("Материалы на складе: %.0f" % float(GameState.resources.get("materials", 0)),
		13, UITheme.DIM))
	body.add_child(UITheme.spacer())
	var row := UITheme.hbox(10)
	row.add_child(UITheme.label("Долить топливо: 5 материалов → +12 энергии", 13, UITheme.TEXT))
	row.add_child(UITheme.spacer())
	var b := UITheme.button("ЗАПРАВИТЬ", true, 38)
	b.disabled = float(GameState.resources.get("materials", 0)) < 5.0
	b.pressed.connect(func():
		var as_guest := Coop.is_client()
		Coop.player_action("generator")
		if not as_guest:
			_show_toast("+12 энергии")
		else:
			_show_toast("Запрос отправлен хозяину сеанса.")
		_close_modal()
	)
	row.add_child(b)
	body.add_child(row)


func _open_trade() -> void:
	var body := _open_modal("ТОРГОВЕЦ", Vector2(620, 600))
	body.add_child(UITheme.dim_label(
		"«Медикаменты есть. Материалы беру. Патроны — по знакомству. Торопись».", 14))
	body.add_child(UITheme.separator())

	# Обмен на медикаменты
	body.add_child(UITheme.label("12 материалов → 4 медикамента", 15, UITheme.TEXT))
	body.add_child(UITheme.label("Материалы: %.0f   ·   Медикаменты: %.0f" % [
		float(GameState.resources.get("materials", 0)),
		float(GameState.resources.get("medicine", 0))], 12, UITheme.DIM))
	var row := UITheme.hbox(10)
	row.add_child(UITheme.spacer())
	var b := UITheme.button("ОБМЕНЯТЬ", true, 38)
	b.disabled = float(GameState.resources.get("materials", 0)) < 12.0
	b.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("trade_medicine")
			_show_toast("Запрос отправлен хозяину сеанса.")
			_close_modal()
		else:
			Coop.player_action("trade_medicine")
			_open_trade()
	)
	row.add_child(b)
	body.add_child(row)

	body.add_child(UITheme.separator())

	# Патроны
	body.add_child(UITheme.label("10 материалов → 24 патрона в резерв", 15, UITheme.TEXT))
	body.add_child(UITheme.label("Резерв: %d / %d" % [
		int(GameState.player_state.get("reserve", 0)), GameState.PLAYER_MAX_RESERVE], 12, UITheme.DIM))
	var arow := UITheme.hbox(10)
	arow.add_child(UITheme.spacer())
	var ab := UITheme.button("КУПИТЬ ПАТРОНЫ", false, 38)
	ab.disabled = float(GameState.resources.get("materials", 0)) < 10.0 \
		or int(GameState.player_state.get("reserve", 0)) > GameState.PLAYER_MAX_RESERVE - 24
	ab.pressed.connect(func():
		Coop.player_action("trade_ammo")
		if Coop.is_client():
			_show_toast("Запрос отправлен хозяину сеанса.")
			_close_modal()
		else:
			if player:
				player.apply_state(GameState.player_state)
			_open_trade()
	)
	arow.add_child(ab)
	body.add_child(arow)

	body.add_child(UITheme.separator())

	# Лечение начальника
	body.add_child(UITheme.label("2 медикамента → +45 здоровья", 15, UITheme.TEXT))
	body.add_child(UITheme.label("Здоровье: %d%%" % int(GameState.player_health()), 12, UITheme.DIM))
	var hrow := UITheme.hbox(10)
	hrow.add_child(UITheme.spacer())
	var hb := UITheme.button("ЛЕЧИТЬСЯ", true, 38)
	hb.disabled = GameState.player_health() >= 99.5 \
		or float(GameState.resources.get("medicine", 0)) < 2.0
	hb.pressed.connect(func():
		Coop.player_action("trade_heal")
		if Coop.is_client():
			_show_toast("Запрос отправлен хозяину сеанса.")
			_close_modal()
		else:
			if player:
				player.apply_state(GameState.player_state)
			_open_trade()
	)
	hrow.add_child(hb)
	body.add_child(hrow)


func _open_npc(index: int) -> void:
	if index >= GameState.people.size():
		return
	var p: Dictionary = GameState.people[index]
	var body := _open_modal(str(p["name"]), Vector2(600, 420))
	body.add_child(UITheme.chip(DataDB.get_role_name(p["role"]), UITheme.TEAL))
	body.add_child(UITheme.dim_label(p.get("bio", ""), 13))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("Здоровье: %d%%   ·   Мораль: %d%%" % [
		int(p["health"]), int(p["morale"])], 14, UITheme.TEXT))
	var line := "Работаю. Пока есть свет — есть смысл."
	match str(p["role"]):
		"mechanic": line = "Генератор держится. Но ему нужны руки и топливо."
		"guard": line = "Ворота заперты. Я проверял дважды."
		"medic": line = "Медикаментов мало. Береги себя, начальник."
		"farmer": line = "Грядки дадут урожай к вечеру. Если вода не уйдёт."
		"engineer": line = "Я нашла схему старого узла. Кажется, он ещё жив."
	body.add_child(UITheme.label("«%s»" % line, 15, Color("#cfc6ae")))
	body.add_child(UITheme.separator())
	var assign_row := UITheme.hbox(8)
	assign_row.add_child(UITheme.dim_label("РАБОТА", 11))
	var picker := OptionButton.new()
	picker.add_item("Без дела")
	var module_ids: Array[String] = []
	for mid in DataDB.MODULES:
		var def: Dictionary = DataDB.MODULES[mid]
		if int(def.get("worker_slots", 0)) <= 0:
			continue
		module_ids.append(str(mid))
		picker.add_item("%s  (%d/%d)" % [
			str(def["name"]), GameState.modules[mid]["workers"].size(),
			int(def["worker_slots"])])
	var current_module := str(p.get("module", ""))
	var selected := 0
	for i in module_ids.size():
		if module_ids[i] == current_module:
			selected = i + 1
	picker.selected = selected
	picker.item_selected.connect(func(index: int):
		var target := "" if index == 0 else module_ids[index - 1]
		if Coop.is_client():
			Coop.player_action("assign", {"pid": str(p["id"]), "module": target})
			_show_toast("Запрос отправлен хозяину сеанса.")
		else:
			GameState.assign_person(str(p["id"]), target)
			_open_npc(index))
	assign_row.add_child(picker)
	body.add_child(assign_row)
	body.add_child(UITheme.spacer())
	var row := UITheme.hbox(8)
	row.add_child(UITheme.label("Назначение: %s" % (
		"без дела" if str(p["module"]) == "" else DataDB.get_module_name(str(p["module"]))),
		12, UITheme.DIM))
	row.add_child(UITheme.spacer())
	var heal := UITheme.button("ЛЕЧИТЬ · 2 МЕД", false, 34)
	heal.disabled = float(p["health"]) >= 99.5 or float(GameState.resources.get("medicine", 0)) < 2.0
	heal.pressed.connect(func():
		GameState.heal_person(p["id"])
		_open_npc(index)
	)
	row.add_child(heal)
	body.add_child(row)


func _open_travel() -> void:
	var body := _open_modal("БРОНЕПОЕЗД «ГВОЗДЬ»", Vector2(700, 520))
	body.add_child(UITheme.dim_label(
		"Состав готов к выходу. Выберите точку и помните: лут теряется только со смертью.", 13))
	var board := UITheme.button("ВОЙТИ В СОСТАВ", true, 38)
	board.pressed.connect(func():
		_close_modal()
		board_requested.emit())
	body.add_child(board)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var list := UITheme.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for id in DataDB.LOCATIONS:
		var loc: Dictionary = DataDB.LOCATIONS[id]
		# Копии в локальные переменные: лямбда ниже должна захватить
		# значение ЭТОЙ итерации, иначе все кнопки уедут в последнюю точку.
		var loc_id: String = str(id)
		var loc_risk := int(loc["risk"])
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#161a17"), Color("#2f362f"), 3))
		var h := UITheme.hbox(12)
		card.add_child(h)
		var v := UITheme.vbox(3)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UITheme.label(loc["name"], 16, UITheme.TEXT))
		v.add_child(UITheme.dim_label(loc["subtitle"], 12))
		var d := UITheme.label(loc["desc"], 12, Color("#c4bdac"))
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
		h.add_child(v)
		var side := UITheme.vbox(5)
		side.custom_minimum_size = Vector2(130, 0)
		side.add_child(UITheme.chip("РИСК %d/3" % loc_risk,
			UITheme.RED if loc_risk >= 3 else UITheme.AMBER))
		var b := UITheme.button("ЕХАТЬ", true, 36)
		b.pressed.connect(func():
			_close_modal()
			travel_requested.emit(loc_id, "")
		)
		side.add_child(b)
		h.add_child(side)
		list.add_child(card)


# ---------------------------------------------------------------------------
# Пауза
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory") and not _modal_open and not _paused:
		_open_inventory()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if _inventory_open:
			_inventory_open = false
		if _modal_open:
			# В паузе ESC снимает паузу целиком: иначе окно исчезнет,
			# а игрок останется замороженным с захваченной мышью.
			if _paused:
				_toggle_pause()
			else:
				_close_modal()
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()


func _toggle_pause() -> void:
	if _paused:
		_paused = false
		_close_modal()
		player.set_physics_process(true)
		player.set_mouse_look(true)
		return
	_paused = true
	var body := _open_modal("ПАУЗА", Vector2(420, 330))
	player.set_physics_process(false)
	player.set_mouse_look(false)
	body.add_child(UITheme.dim_label("Бункер ждёт. Время остановлено.", 13))
	body.add_child(UITheme.spacer())
	var resume := UITheme.button("ПРОДОЛЖИТЬ", true, 44)
	resume.pressed.connect(func():
		_paused = false
		_close_modal()
		player.set_physics_process(true)
		player.set_mouse_look(true)
	)
	body.add_child(resume)
	var save := UITheme.button("СОХРАНИТЬ", false, 38)
	save.pressed.connect(func():
		SaveSystem.save_game(false)
		_show_toast("Сохранено")
	)
	body.add_child(save)
	var settings := UITheme.button("НАСТРОЙКИ", false, 38)
	settings.pressed.connect(_open_settings)
	body.add_child(settings)
	var menu := UITheme.button("В ГЛАВНОЕ МЕНЮ", false, 38)
	menu.pressed.connect(func():
		SaveSystem.save_game(true)
		exit_requested.emit()
	)
	body.add_child(menu)


func _show_toast(text: String) -> void:
	if toast == null:
		return
	toast.text = text
	var tw := create_tween()
	toast.modulate.a = 0.0
	tw.tween_property(toast, "modulate:a", 1.0, 0.15)
	tw.tween_interval(2.4)
	tw.tween_property(toast, "modulate:a", 0.0, 0.5)


func _open_settings() -> void:
	var menu := SettingsMenu.new()
	ui.add_child(menu)


func _apply_settings() -> void:
	if hint_label != null:
		hint_label.visible = Settings.hints_enabled()
	if prompt_panel != null and not Settings.hints_enabled():
		prompt_panel.visible = false


func _on_settings_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "gameplay" or section == "all":
		_apply_settings()
