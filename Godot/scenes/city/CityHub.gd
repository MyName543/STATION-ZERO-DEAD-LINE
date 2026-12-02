extends Node3D
## Городской район: один большой хаб вместо набора отдельных площадок.
## Улицы, склады, заправка, банк, участок и жилые дома — с входимыми интерьерами.

signal interior_requested(kind: String)
signal station_requested
signal exit_requested

const InventoryMenuScript := preload("res://scenes/ui/InventoryMenu.gd")
const PetScript := preload("res://scripts/pets/Pet.gd")
const AtmosphereScript := preload("res://scripts/world/Atmosphere.gd")
const LOCO := preload("res://assets/models/train/locomotive.glb")

var player: PlayerCharacter
var pet: Pet
var atmosphere: Atmosphere
var ui: CanvasLayer
var root: Control
var prompt_panel: PanelContainer
var prompt_label: Label
var toast: Label
var modal_root: Control
var clock_label: Label
var hp_bar: ProgressBar
var _modal_open := false
var _paused := false
var _inventory_open := false
var _inventory_menu: Control
var _clock: Timer
var _mats := {}


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	AudioDirector.set_ambient("wind", -24.0)
	_build_materials()
	_build_environment()
	_build_ground()
	_build_roads()
	_build_skyline()
	_build_buildings()
	_build_street_props()
	_build_player()
	_spawn_pet()
	_build_station()
	_build_ui()
	atmosphere = AtmosphereScript.new()
	add_child(atmosphere)
	EventBus.time_changed.connect(_on_time)
	EventBus.weather_changed.connect(_on_weather)
	_clock = Timer.new()
	_clock.wait_time = GameState.HOUR_SECONDS
	_clock.autostart = true
	_clock.timeout.connect(func():
		if not _modal_open:
			GameState.advance_hours(1))
	add_child(_clock)
	_on_time(GameState.day, GameState.hour)


func _mat(color: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func _build_materials() -> void:
	_mats["asphalt"] = _mat(Color("#262a28"), 0.86)
	_mats["sidewalk"] = _mat(Color("#55544b"), 0.95)
	_mats["wall"] = _mat(Color("#4b4840"), 0.95)
	_mats["brick"] = _mat(Color("#6b4034"), 0.95)
	_mats["concrete"] = _mat(Color("#6a6b62"), 0.95)
	_mats["metal"] = _mat(Color("#575d59"), 0.55, 0.35)
	_mats["dark"] = _mat(Color("#24251f"), 0.95)
	_mats["wood"] = _mat(Color("#6b5137"), 0.9)
	_mats["glass"] = _mat(Color("#5f858c"), 0.2, 0.1)
	_mats["lamp"] = _mat(Color("#ffd28a"), 0.25)
	_mats["red"] = _mat(Color("#8a3d32"), 0.7)
	_mats["green"] = _mat(Color("#4c6b45"), 0.9)
	_mats["paper"] = _mat(Color("#c9b98a"), 0.9)


func _box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO,
		parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	(parent if parent != null else self).add_child(mi)
	return mi


func _cyl(radius: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _solid(size: Vector3, pos: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	b.position = pos
	add_child(b)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)


func _label(text: String, pos: Vector3, size := 30, color := Color("#e0b34a")) -> void:
	var l := Label3D.new()
	l.font = UITheme.label3d_font()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.006
	l.modulate = color
	l.outline_size = 3
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(l)


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("#1a2321")
	sky.sky_horizon_color = Color("#2c3733")
	sky.ground_bottom_color = Color("#111514")
	sky.ground_horizon_color = Color("#232b28")
	var sky_res := Sky.new()
	sky_res.sky_material = sky
	env.sky = sky_res
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#76847c")
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("#1b211f")
	env.fog_density = 0.012
	env.fog_sky_affect = 0.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	Settings.apply_environment(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -55, 0)
	sun.light_color = Color("#c9c3a8")
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18, 145, 0)
	fill.light_color = Color("#8fa39b")
	fill.light_energy = 0.5
	fill.shadow_enabled = false
	add_child(fill)


func _build_ground() -> void:
	_box(Vector3(150, 0.2, 130), Vector3(0, -0.1, 0), _mats["asphalt"])
	_solid(Vector3(150, 0.2, 130), Vector3(0, -0.1, 0))
	# Газоны и бордюры в кварталах
	for x in [-48, -16, 16, 48]:
		for z in [-40, -18, 18, 40]:
			_box(Vector3(14, 0.3, 6), Vector3(x, 0.05, z), _mats["green"])
	# Тротуары вдоль главных улиц
	_box(Vector3(120, 0.25, 2.4), Vector3(0, 0.05, -7.0), _mats["sidewalk"])
	_box(Vector3(120, 0.25, 2.4), Vector3(0, 0.05, 7.0), _mats["sidewalk"])
	_box(Vector3(2.4, 0.25, 110), Vector3(-7.0, 0.05, 0), _mats["sidewalk"])
	_box(Vector3(2.4, 0.25, 110), Vector3(7.0, 0.05, 0), _mats["sidewalk"])


func _build_roads() -> void:
	# Разметка главных улиц
	for x in range(-58, 59, 6):
		_box(Vector3(2.2, 0.02, 0.16), Vector3(x, 0.13, -3.2), _mats["paper"])
		_box(Vector3(2.2, 0.02, 0.16), Vector3(x, 0.13, 3.2), _mats["paper"])
	for z in range(-50, 51, 6):
		_box(Vector3(0.16, 0.02, 2.2), Vector3(-3.2, 0.13, z), _mats["paper"])
		_box(Vector3(0.16, 0.02, 2.2), Vector3(3.2, 0.13, z), _mats["paper"])
	# Перекрёсток
	for i in 6:
		_box(Vector3(6.4, 0.03, 0.22), Vector3(0, 0.14, -4.6 + i * 1.7), _mats["paper"])


func _build_skyline() -> void:
	# Дальние силуэты: дешёвые коробки за игровой зоной, чтобы район
	# не заканчивался пустым горизонтом.
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for i in 22:
		var side := i % 4
		var x := 0.0
		var z := 0.0
		match side:
			0:
				x = rng.randf_range(-70, 70)
				z = -58.0 - rng.randf_range(0, 30)
			1:
				x = rng.randf_range(-70, 70)
				z = 58.0 + rng.randf_range(0, 30)
			2:
				x = -58.0 - rng.randf_range(0, 30)
				z = rng.randf_range(-55, 55)
			_:
				x = 58.0 + rng.randf_range(0, 30)
				z = rng.randf_range(-55, 55)
		var h := rng.randf_range(8, 30)
		var mat: Material = _mats["dark"] if i % 3 == 0 else _mats["wall"]
		_box(Vector3(rng.randf_range(8, 18), h, rng.randf_range(8, 18)),
			Vector3(x, h / 2.0, z), mat)
	# Рухнувшая эстакада на севере
	for i in 5:
		_box(Vector3(10, 0.8, 3.2), Vector3(-24 + i * 12, 7.0 - i * 0.4, -50),
			_mats["concrete"], Vector3(0, 0, 6 - i * 2))
		_cyl(0.45, 7.0, Vector3(-24 + i * 12, 3.5, -50), _mats["concrete"])


func _build_buildings() -> void:
	_building("warehouse", "СКЛАД «СЕВЕРНЫЙ»", Vector3(-32, 0, -26), Vector3(22, 10, 16), _mats["concrete"])
	_building("gas", "ЗАПРАВКА", Vector3(28, 0, -26), Vector3(18, 6, 14), _mats["paper"])
	_building("bank", "БАНК", Vector3(-32, 0, 24), Vector3(20, 9, 13), _mats["brick"])
	_building("police", "ПОЛИЦИЯ", Vector3(30, 0, 24), Vector3(18, 8, 13), _mats["concrete"])
	_building("shop", "МАГАЗИН", Vector3(-9, 0, -42), Vector3(14, 5, 10), _mats["wood"])
	_building("flat", "ЖИЛОЙ ДОМ", Vector3(11, 0, 42), Vector3(16, 12, 12), _mats["brick"])


func _building(kind: String, title: String, pos: Vector3, size: Vector3, mat: Material) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	_box(size, Vector3(0, size.y / 2.0, 0), mat, Vector3.ZERO, g)
	_solid(size, pos + Vector3(0, size.y / 2.0, 0))
	# Крыша и парапет
	_box(Vector3(size.x + 0.6, 0.35, size.z + 0.6), Vector3(0, size.y + 0.15, 0), _mats["dark"], Vector3.ZERO, g)
	_box(Vector3(size.x, 0.16, size.z), Vector3(0, size.y + 0.35, 0), _mats["metal"], Vector3.ZERO, g)
	# Окна по фасаду
	var front_z := size.z / 2.0 + 0.05
	for i in 4:
		var wx := -size.x / 2.0 + 2.0 + i * (size.x - 4.0) / 3.0
		for row in int(size.y / 2.4):
			_box(Vector3(1.2, 0.8, 0.08), Vector3(wx, 2.0 + row * 2.1, front_z),
				_mats["glass"], Vector3.ZERO, g)
	# Дверь
	_box(Vector3(2.2, 2.6, 0.16), Vector3(0, 1.3, front_z), _mats["dark"], Vector3.ZERO, g)
	_box(Vector3(1.8, 2.3, 0.05), Vector3(0, 1.15, front_z + 0.08), _mats["wood"], Vector3.ZERO, g)
	# Навес/вывеска
	_box(Vector3(4.4, 1.1, 0.3), Vector3(0, 3.1, front_z + 0.25), _mats["dark"], Vector3.ZERO, g)
	_label(title, pos + Vector3(0, 3.2, size.z / 2.0 + 0.9), 26)
	# Вход
	var it := Interactable.new()
	it.position = pos + Vector3(0, 1.1, size.z / 2.0 + 0.7)
	it.prompt = "Войти: " + title.to_lower()
	it.radius = 3.1
	it.kind = "enter_" + kind
	it.handler = func(_p): interior_requested.emit(kind)
	add_child(it)
	# Мусор и бочки у входа
	for i in 3:
		var prop := Node3D.new()
		prop.position = pos + Vector3(-2.5 + i * 2.4, 0, size.z / 2.0 + 2.0)
		add_child(prop)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.4, 0.5, 0.4)
		mi.mesh = bm
		mi.material_override = _mats["dark"] if i % 2 == 0 else _mats["red"]
		mi.position.y = 0.25
		prop.add_child(mi)


func _build_street_props() -> void:
	# Фонари вдоль улиц
	for x in [-45, -25, -10, 10, 25, 45]:
		for z in [-9.0, 9.0]:
			_cyl(0.08, 7.0, Vector3(x, 3.5, z), _mats["metal"])
			_box(Vector3(1.4, 0.12, 0.25), Vector3(x + 0.6, 6.9, z), _mats["metal"])
			var lamp := OmniLight3D.new()
			lamp.light_color = Color("#ffcf8a")
			lamp.light_energy = 2.2
			lamp.omni_range = 12.0
			lamp.position = Vector3(x + 1.2, 6.6, z)
			add_child(lamp)
	# Брошенные машины
	for data in [
		[Vector3(-15, 0, 3.8), Color("#5b4a3a")],
		[Vector3(20, 0, -4.0), Color("#4a5a58")],
		[Vector3(0, 0, 15.0), Color("#6b3d34")],
	]:
		var car := Node3D.new()
		car.position = data[0]
		add_child(car)
		_box(Vector3(3.6, 0.8, 1.7), Vector3(0, 0.7, 0), _mat(data[1], 0.8), Vector3.ZERO, car)
		_box(Vector3(1.6, 0.55, 1.5), Vector3(-0.1, 1.35, 0), _mats["glass"], Vector3.ZERO, car)
		for sx in [-1.2, 1.2]:
			for sz in [-0.8, 0.8]:
				var wheel := MeshInstance3D.new()
				var wm := CylinderMesh.new()
				wm.top_radius = 0.32
				wm.bottom_radius = 0.32
				wm.height = 0.25
				wheel.mesh = wm
				wheel.material_override = _mats["dark"]
				wheel.position = Vector3(sx, 0.35, sz)
				wheel.rotation_degrees.x = 90
				car.add_child(wheel)
	# Заборы и мешки
	for x in range(-55, 56, 5):
		_box(Vector3(4.2, 0.12, 0.12), Vector3(x, 1.2, -48.0), _mats["metal"])
		_box(Vector3(0.12, 1.2, 0.12), Vector3(x, 0.6, -48.0), _mats["metal"])


func _build_player() -> void:
	player = PlayerCharacter.new()
	player.position = Vector3(0, 0.1, 34.0)
	if Coop.is_client():
		player.position.x += 2.2
	player.rotation.y = 0.0
	add_child(player)
	player.set_combat(true)
	player.apply_equipment(GameState.equipment)
	player.apply_state(GameState.player_state)
	player.interact_pressed.connect(_on_interact)
	player.prompt_changed.connect(_on_prompt)
	player.damaged.connect(func(_a): GameState.player_state["health"] = player.health)


func _spawn_pet() -> void:
	if not bool(GameState.pet.get("adopted", false)) or not bool(GameState.pet.get("alive", true)):
		return
	pet = PetScript.new()
	add_child(pet)
	pet.set_target(player)
	pet.barked.connect(func(near_enemy: bool):
		if near_enemy:
			_show_toast("%s рычит: рядом чужие." % GameState.pet_name()))


func _build_station() -> void:
	var g := Node3D.new()
	g.position = Vector3(0, 0, 54)
	add_child(g)
	_box(Vector3(34, 0.3, 6), Vector3(0, 0.15, 0), _mats["concrete"], Vector3.ZERO, g)
	for x in [-14, 14]:
		_cyl(0.09, 4.0, Vector3(x, 2.0, 0), _mats["metal"])
		_box(Vector3(6, 0.15, 0.3), Vector3(x, 4.0, 0), _mats["metal"])
	_label("ВОКЗАЛ «УГОЛЬНАЯ»", Vector3(0, 3.7, 1.5), 28)
	# Локомотив на путях
	var loco := LOCO.instantiate()
	loco.position = Vector3(-6, 0.0, 4.5)
	loco.rotation.y = deg_to_rad(-90)
	g.add_child(loco)
	var it := Interactable.new()
	it.position = Vector3(0, 1.0, 50.0)
	it.prompt = "Сесть в состав «Гвоздь»"
	it.radius = 4.0
	it.kind = "station"
	it.handler = func(_p): station_requested.emit()
	add_child(it)


func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.78), Color(0.2, 0.22, 0.19, 0.8), 3))
	top.position = Vector2(16, 16)
	top.custom_minimum_size = Vector2(320, 0)
	root.add_child(top)
	var tv := UITheme.vbox(2)
	top.add_child(tv)
	clock_label = UITheme.label("", 16, UITheme.TEXT)
	tv.add_child(clock_label)
	tv.add_child(UITheme.dim_label("ЦЕНТРАЛЬНЫЙ РАЙОН · СЕКТОР 07", 11))
	tv.add_child(UITheme.label("НЕ ВСЕ ДВЕРИ ОТКРЫТЫ", 11, UITheme.RED))

	var hint := PanelContainer.new()
	hint.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.03, 0.04, 0.035, 0.86), Color(0.24, 0.27, 0.24, 0.9), 3))
	hint.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hint.position = Vector2(-430, 14)
	hint.custom_minimum_size = Vector2(414, 0)
	root.add_child(hint)
	var hl := UITheme.label("WASD  ·  E войти  ·  I инвентарь  ·  ESC пауза", 11, UITheme.TEXT)
	hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.add_child(hl)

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

	var vitals := PanelContainer.new()
	vitals.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.04, 0.05, 0.045, 0.66), Color(0.18, 0.20, 0.18, 0.7), 3))
	vitals.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	vitals.position = Vector2(16, -92)
	vitals.custom_minimum_size = Vector2(250, 74)
	root.add_child(vitals)
	var vv := UITheme.vbox(4)
	vitals.add_child(vv)
	vv.add_child(UITheme.dim_label("ЗДОРОВЬЕ", 11))
	hp_bar = UITheme.bar(100, 100, UITheme.RED, 5)
	vv.add_child(hp_bar)
	vv.add_child(UITheme.dim_label("СИЛЫ", 11))
	vv.add_child(UITheme.bar(100, 100, UITheme.TEAL, 4))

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


func _process(_delta: float) -> void:
	if hp_bar != null and player != null:
		hp_bar.value = player.health


func _on_time(day: int, hour: int) -> void:
	if clock_label != null:
		clock_label.text = "СУТКИ %d · %02d:00 · %s" % [day, hour, GameState.weather_name()]


func _on_weather(_w: String, _t: float) -> void:
	_on_time(GameState.day, GameState.hour)


func _on_prompt(text: String) -> void:
	if prompt_panel != null:
		prompt_panel.visible = text != "" and Settings.hints_enabled()
		prompt_label.text = text


func _on_interact(target: Node) -> void:
	if target is Interactable:
		(target as Interactable).interact(player)


func _show_toast(text: String) -> void:
	if toast == null:
		return
	toast.text = text
	toast.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(2.2)
	tw.tween_property(toast, "modulate:a", 0.0, 0.5)


func _open_modal(title: String, size: Vector2) -> VBoxContainer:
	_close_modal()
	_modal_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if player:
		player.set_mouse_look(false)
		player.set_physics_process(false)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#0e1310"), Color("#3c463b"), 5, 1))
	panel.custom_minimum_size = size
	modal_root.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)
	var body := UITheme.vbox(8)
	margin.add_child(body)
	var head := UITheme.hbox(10)
	head.add_child(UITheme.label(title, 22, UITheme.TEXT))
	head.add_child(UITheme.spacer())
	var close := UITheme.small_button("ЗАКРЫТЬ")
	close.pressed.connect(_close_modal)
	head.add_child(close)
	body.add_child(head)
	body.add_child(UITheme.separator())
	panel.set_deferred("position", (Vector2(get_viewport().get_visible_rect().size) - size) * 0.5)
	return body


func _close_modal() -> void:
	_modal_open = false
	for c in modal_root.get_children():
		c.queue_free()
	if not _paused and player:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player.set_mouse_look(true)
		player.set_physics_process(true)


func _open_inventory() -> void:
	if _modal_open:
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
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player.set_mouse_look(true)
		player.set_physics_process(true)


func _toggle_pause() -> void:
	if _paused:
		_paused = false
		_close_modal()
		return
	_paused = true
	var body := _open_modal("ПАУЗА", Vector2(420, 300))
	var resume := UITheme.button("ПРОДОЛЖИТЬ", true, 40)
	resume.pressed.connect(_toggle_pause)
	body.add_child(resume)
	var settings := UITheme.button("НАСТРОЙКИ", false, 36)
	settings.pressed.connect(func(): body.add_child(SettingsMenu.new()))
	body.add_child(settings)
	var exit := UITheme.button("К СОСТАВУ", false, 36)
	exit.pressed.connect(func(): station_requested.emit())
	body.add_child(exit)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory") and not _modal_open:
		_open_inventory()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if _inventory_open:
			_close_inventory()
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()
