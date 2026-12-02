extends Node3D
## Внутренности бронепоезда «Гвоздь»: живой хаб между бункером и вылазками.
## Карта, верстак, койка, склад и выход — физические объекты в вагоне.

signal travel_requested(location_id: String, task_id: String)
signal city_requested
signal exit_requested

const InventoryMenuScript := preload("res://scenes/ui/InventoryMenu.gd")

var player: PlayerCharacter
var ui: CanvasLayer
var root: Control
var prompt_panel: PanelContainer
var prompt_label: Label
var toast: Label
var modal_root: Control
var clock_label: Label
var _modal_open := false
var _paused := false
var _inventory_open := false
var _inventory_menu: Control
var _mats := {}


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	AudioDirector.set_ambient("rail", -22.0)
	_build_materials()
	_build_wagon()
	_build_player()
	_build_crew()
	_build_points()
	_build_ui()
	EventBus.time_changed.connect(_on_time)
	EventBus.weather_changed.connect(_on_weather)
	_on_time(GameState.day, GameState.hour)


func _build_materials() -> void:
	_mats["floor"] = _mat(Color("#3b352b"), 0.85)
	_mats["wall"] = _mat(Color("#4b4a3e"), 0.9)
	_mats["metal"] = _mat(Color("#5c625c"), 0.55, 0.35)
	_mats["wood"] = _mat(Color("#6b5137"), 0.9)
	_mats["wood_dark"] = _mat(Color("#3f3023"), 0.9)
	_mats["lamp"] = _mat(Color("#ffd28a"), 0.2, 0.0, Color("#ffb35a"), 2.2)
	_mats["fabric"] = _mat(Color("#6f3d32"), 0.95)
	_mats["paper"] = _mat(Color("#c9b98a"), 0.95)
	_mats["window"] = _mat(Color("#7fa9b2"), 0.15, 0.1, Color("#6f9aa8"), 0.55)


func _mat(color: Color, rough := 0.9, metal := 0.0,
		emission := Color(0, 0, 0), energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _mesh(parent: Node3D, size: Vector3, pos: Vector3, mat: Material,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _solid(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)


func _build_wagon() -> void:
	# Пол и потолок
	_mesh(self, Vector3(4.2, 0.16, 24), Vector3(0, -0.08, 0), _mats["floor"])
	_mesh(self, Vector3(4.2, 0.12, 24), Vector3(0, 2.75, 0), _mats["metal"])
	_solid(Vector3(4.2, 0.2, 24), Vector3(0, -0.1, 0))
	# Стены
	for x in [-2.1, 2.1]:
		_mesh(self, Vector3(0.12, 2.8, 24), Vector3(x, 1.4, 0), _mats["wall"])
		_solid(Vector3(0.12, 2.8, 24), Vector3(x, 1.4, 0))
	# Торцы
	for z in [-12.0, 12.0]:
		_mesh(self, Vector3(4.2, 2.8, 0.12), Vector3(0, 1.4, z), _mats["wall"])
		_solid(Vector3(4.2, 2.8, 0.12), Vector3(0, 1.4, z))
	# Окна и лампы
	for z in [-7.0, -2.0, 3.0, 8.0]:
		for x in [-2.12, 2.12]:
			_mesh(self, Vector3(0.05, 0.9, 1.4), Vector3(x, 1.6, z), _mats["lamp"])
		var light := OmniLight3D.new()
		light.light_color = Color("#ffbd78")
		light.light_energy = 1.3
		light.omni_range = 7.0
		light.position = Vector3(0, 2.45, z)
		add_child(light)
	# Скамьи
	for z in [-5.0, -1.0, 4.0, 8.0]:
		_mesh(self, Vector3(1.2, 0.18, 1.4), Vector3(-1.35, 0.5, z), _mats["fabric"])
		_mesh(self, Vector3(0.14, 0.5, 1.4), Vector3(-1.95, 0.25, z), _mats["wood_dark"])
	# Верстак
	_mesh(self, Vector3(2.2, 0.10, 1.2), Vector3(1.0, 0.95, -2.0), _mats["metal"])
	for dx in [-0.95, 0.95]:
		_mesh(self, Vector3(0.10, 0.95, 0.10), Vector3(1.0 + dx, 0.48, -2.0), _mats["metal"])
	# Койка
	_mesh(self, Vector3(1.1, 0.18, 2.0), Vector3(-1.35, 0.55, 5.5), _mats["wood_dark"])
	_mesh(self, Vector3(1.0, 0.12, 1.85), Vector3(-1.35, 0.68, 5.5), _mats["fabric"])
	# Стол с картой
	_mesh(self, Vector3(2.4, 0.10, 1.5), Vector3(0.6, 0.98, 1.2), _mats["wood"])
	for dx in [-1.0, 1.0]:
		for dz in [-0.6, 0.6]:
			_mesh(self, Vector3(0.08, 0.98, 0.08), Vector3(0.6 + dx, 0.49, 1.2 + dz), _mats["wood_dark"])
	_mesh(self, Vector3(2.0, 0.02, 1.2), Vector3(0.6, 1.04, 1.2), _mats["paper"])
	# Печка
	_cyl(self, 0.35, 1.2, Vector3(1.6, 0.6, 9.0), _mats["metal"])
	_mesh(self, Vector3(0.7, 0.08, 0.7), Vector3(1.6, 1.2, 9.0), _mats["wood_dark"])
	var fire := OmniLight3D.new()
	fire.light_color = Color("#ff8b45")
	fire.light_energy = 1.4
	fire.omni_range = 4.0
	fire.position = Vector3(1.6, 1.0, 9.0)
	add_child(fire)

	# Окна: холодный свет снаружи контрастирует с тёплыми лампами вагона.
	for z in [-7.0, -2.0, 3.0, 8.0]:
		for x in [-2.08, 2.08]:
			_mesh(self, Vector3(0.04, 0.16, 1.5), Vector3(x, 2.08, z), _mats["metal"])
			_mesh(self, Vector3(0.04, 0.16, 1.5), Vector3(x, 1.12, z), _mats["metal"])
			_mesh(self, Vector3(0.05, 0.82, 0.12), Vector3(x, 1.6, z - 0.75), _mats["metal"])
			_mesh(self, Vector3(0.05, 0.82, 0.12), Vector3(x, 1.6, z + 0.75), _mats["metal"])
			# Стекло
			_mesh(self, Vector3(0.02, 0.74, 1.42), Vector3(x, 1.6, z), _mats["window"])
	# Панели и заклёпки вдоль стен
	for z in range(-10, 11, 3):
		for x in [-2.04, 2.04]:
			_mesh(self, Vector3(0.03, 1.6, 2.6), Vector3(x, 0.9, z), _mats["wall"])
			for dz in [-1.0, 0.0, 1.0]:
				_cyl(self, 0.025, 0.04, Vector3(x + (0.02 if x < 0 else -0.02), 0.25, z + dz), _mats["metal"])
	# Потолочные плафоны
	for z in [-9.0, -4.0, 1.0, 6.0]:
		_mesh(self, Vector3(0.8, 0.08, 0.24), Vector3(0, 2.66, z), _mats["lamp"])
		_mesh(self, Vector3(0.12, 0.18, 0.12), Vector3(0, 2.56, z), _mats["metal"])
	# Багажные полки
	for x in [-1.95, 1.95]:
		_mesh(self, Vector3(0.18, 0.06, 14.0), Vector3(x, 2.18, 0), _mats["wood_dark"])
	# Ящики и чемодан у койки
	_mesh(self, Vector3(0.8, 0.55, 0.55), Vector3(0.2, 0.28, 6.4), _mats["wood"])
	_mesh(self, Vector3(0.7, 0.45, 0.5), Vector3(0.2, 0.22, 7.2), _mats["wood_dark"])
	_mesh(self, Vector3(0.9, 0.15, 0.6), Vector3(-0.2, 0.08, 6.8), _mats["fabric"])


func _build_player() -> void:
	player = PlayerCharacter.new()
	player.position = Vector3(0, 0.1, 9.8)
	if Coop.is_client():
		player.position.x += 1.2
	player.rotation.y = PI
	add_child(player)
	player.set_combat(false)
	player.apply_equipment(GameState.equipment)
	player.apply_state(GameState.player_state)
	player.interact_pressed.connect(_on_interact)
	player.prompt_changed.connect(_on_prompt)


func _build_crew() -> void:
	var driver := NpcBody.new()
	driver.role = "crew"
	driver.variant = 2
	driver.activity = "work"
	driver.position = Vector3(0.9, 0, -5.0)
	driver.rotation.y = PI
	add_child(driver)
	_label("МАШИНИСТ · ГУРВИЧ", Vector3(0.9, 2.15, -5.0))

	var gunner := NpcBody.new()
	gunner.role = "guard"
	gunner.variant = 1
	gunner.weapon_override = "rifle"
	gunner.activity = "idle"
	gunner.position = Vector3(-1.2, 0, 2.4)
	gunner.rotation.y = 0.0
	add_child(gunner)
	_label("СТРЕЛОК · ВЕРЕС", Vector3(-1.2, 2.15, 2.4))


func _label(text: String, pos: Vector3) -> void:
	var l := Label3D.new()
	l.font = UITheme.label3d_font()
	l.text = text
	l.font_size = 30
	l.pixel_size = 0.003
	l.modulate = Color("#d8c39a")
	l.outline_size = 3
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(l)


func _point(pos: Vector3, prompt: String, radius: float, kind: String,
		handler: Callable) -> void:
	var it := Interactable.new()
	it.position = pos
	it.prompt = prompt
	it.radius = radius
	it.kind = kind
	it.handler = handler
	add_child(it)


func _build_points() -> void:
	_point(Vector3(0.6, 1.2, 1.2), "Открыть карту маршрутов", 3.0, "map",
		func(_p): _open_map())
	_point(Vector3(1.0, 1.1, -2.0), "Верстак состава", 2.5, "workbench",
		func(_p): _open_workbench())
	_point(Vector3(-1.35, 1.0, 5.5), "Лечь отдохнуть", 2.5, "bunk",
		func(_p): _rest())
	_point(Vector3(-1.8, 1.0, -10.0), "Выход к бункеру", 2.5, "door",
		func(_p): exit_requested.emit())
	_point(Vector3(1.7, 1.0, 9.0), "Печь", 2.0, "stove",
		func(_p): _cook())
	_point(Vector3(-1.0, 1.0, 0.0), "Склад состава", 2.4, "locker",
		func(_p): _open_inventory())
	_label("КАРТА", Vector3(0.6, 1.9, 1.2))
	_label("ВЕРСТАК", Vector3(1.0, 1.8, -2.0))
	_label("КОЙКА", Vector3(-1.35, 1.6, 5.5))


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
	top.custom_minimum_size = Vector2(300, 0)
	root.add_child(top)
	var tv := UITheme.vbox(2)
	top.add_child(tv)
	clock_label = UITheme.label("", 16, UITheme.TEXT)
	tv.add_child(clock_label)
	tv.add_child(UITheme.dim_label("БРОНЕПОЕЗД «%s»" % str(GameState.train.get("name", "Гвоздь")).to_upper(), 11))
	tv.add_child(UITheme.dim_label("СОСТОЯНИЕ %d%%  ·  ТОПЛИВО %d%%" % [
		int(GameState.train.get("condition", 0)), int(GameState.train.get("fuel", 0))], 11))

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
	panel.position = Vector2(0, 0)
	modal_root.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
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


func _show_toast(text: String) -> void:
	if toast == null:
		return
	toast.text = text
	toast.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(toast, "modulate:a", 0.0, 0.5)


func _open_map() -> void:
	var body := _open_modal("КАРТА ЖЕЛЕЗНОЙ ДОРОГИ", Vector2(700, 620))
	body.add_child(UITheme.dim_label(
		"Маршрут выбирается здесь. Поезд довезёт до точки, дальше — пешком.", 13))
	var city := UITheme.button("ЦЕНТРАЛЬНЫЙ РАЙОН · ГОРОД", true, 40)
	city.pressed.connect(func():
		city_requested.emit()
		_close_modal())
	body.add_child(city)
	var condition := float(GameState.train.get("condition", 0))
	body.add_child(UITheme.label("Состояние состава: %d%%" % int(condition), 13,
		UITheme.RED if condition < 35.0 else UITheme.AMBER if condition < 70.0 else UITheme.GREEN))
	body.add_child(UITheme.separator())
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 390)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	var list := UITheme.vbox(5)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var locs := DataDB.LOCATIONS.keys()
	locs.sort()
	for id in locs:
		var loc: Dictionary = DataDB.LOCATIONS[id]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#161a17"), Color("#2f362f"), 3))
		var row := UITheme.hbox(10)
		card.add_child(row)
		var v := UITheme.vbox(1)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UITheme.label(str(loc.get("name", id)), 14, UITheme.TEXT))
		v.add_child(UITheme.dim_label(str(loc.get("subtitle", "")), 10))
		row.add_child(v)
		row.add_child(UITheme.chip("РИСК %d" % int(loc.get("risk", 1)), UITheme.AMBER))
		var go := UITheme.button("ЕХАТЬ", true, 34)
		go.custom_minimum_size = Vector2(100, 34)
		go.disabled = condition < 20.0
		go.pressed.connect(func():
			travel_requested.emit(str(id), "")
			_close_modal())
		row.add_child(go)
		list.add_child(card)


func _open_workbench() -> void:
	var body := _open_modal("ВЕРСТАК СОСТАВА", Vector2(600, 440))
	body.add_child(UITheme.dim_label(
		"Ремонт и доливка. Состав — это дом, оружие и единственный путь домой.", 13))
	body.add_child(UITheme.separator())
	body.add_child(UITheme.label("Состояние: %d%%" % int(GameState.train.get("condition", 0)), 16, UITheme.TEXT))
	body.add_child(UITheme.bar(float(GameState.train.get("condition", 0)), 100,
		UITheme.RED if float(GameState.train.get("condition", 0)) < 40 else UITheme.AMBER, 6))
	body.add_child(UITheme.label("Топливо: %d%%" % int(GameState.train.get("fuel", 0)), 14, UITheme.DIM))
	body.add_child(UITheme.spacer())
	var repair := UITheme.button("РЕМОНТ · 8 МАТЕРИАЛОВ", true, 38)
	repair.disabled = float(GameState.resources.get("materials", 0)) < 8.0
	repair.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("train_repair")
		else:
			GameState.repair_train()
		_open_workbench())
	body.add_child(repair)
	var fuel := UITheme.button("ДОЛИТЬ · 5 МАТЕРИАЛОВ", false, 38)
	fuel.disabled = float(GameState.resources.get("materials", 0)) < 5.0
	fuel.pressed.connect(func():
		if Coop.is_client():
			Coop.player_action("train_fuel")
		else:
			GameState.fuel_train()
		_open_workbench())
	body.add_child(fuel)


func _rest() -> void:
	if Coop.is_client():
		Coop.player_action("rest")
		_show_toast("Отдых согласован с хозяином.")
	else:
		GameState.advance_hours(4)
		GameState.player_state["health"] = minf(100.0, GameState.player_health() + 25.0)
		player.health = GameState.player_state["health"]
		_show_toast("Отдых 4 часа. Здоровье восстановлено.")
	_close_modal()


func _cook() -> void:
	if float(GameState.resources.get("food", 0)) < 2.0:
		_show_toast("Нечего готовить.")
		return
	if Coop.is_client():
		Coop.player_action("cook")
	else:
		GameState.add_resource("food", -2.0)
		GameState.add_resource("water", -1.0)
		GameState.add_resource("medicine", 0.4)
		GameState.player_state["health"] = minf(100.0, GameState.player_health() + 8.0)
	_show_toast("Горячий ужин. Люди сыты, morale растёт.")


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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory") and not _modal_open:
		_open_inventory()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if _modal_open:
			_close_modal()
		else:
			_paused = not _paused
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _paused else Input.MOUSE_MODE_CAPTURED
			if player:
				player.set_mouse_look(not _paused)
				player.set_physics_process(not _paused)
		get_viewport().set_input_as_handled()
