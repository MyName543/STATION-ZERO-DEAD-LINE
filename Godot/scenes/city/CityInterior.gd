extends Node3D
## Интерьер городского здания. Один скрипт на склад, заправку, банк,
## полицейский участок, магазин и жилой дом: разная планировка и лут.

signal exit_requested

const InventoryMenuScript := preload("res://scenes/ui/InventoryMenu.gd")
const CRATE := preload("res://assets/models/crate.glb")
const BARREL := preload("res://assets/models/barrel.glb")

var kind := "warehouse"
var player: PlayerCharacter
var ui: CanvasLayer
var root: Control
var prompt_panel: PanelContainer
var prompt_label: Label
var toast: Label
var modal_root: Control
var hp_bar: ProgressBar
var ammo_label: Label
var weight_label: Label
var _modal_open := false
var _paused := false
var _inventory_open := false
var _inventory_menu: Control
var _mats := {}
var _searched := 0
var _total := 0
var _ended := false


func _ready() -> void:
	_build_materials()
	_build_room()
	_build_player()
	_build_loot()
	_build_guards()
	_build_ui()
	AudioDirector.set_ambient("hum", -25.0)
	set_process(true)


func _mat(color: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func _build_materials() -> void:
	_mats["floor"] = _mat(Color("#2b2923"), 0.95)
	_mats["wall"] = _mat(Color("#4a4640"), 0.95)
	_mats["ceiling"] = _mat(Color("#24251f"), 0.95)
	_mats["metal"] = _mat(Color("#5b605b"), 0.55, 0.35)
	_mats["wood"] = _mat(Color("#6a4d33"), 0.9)
	_mats["dark"] = _mat(Color("#2f2a23"), 0.95)
	_mats["paper"] = _mat(Color("#c9b98a"), 0.9)
	_mats["green"] = _mat(Color("#4f6b45"), 0.9)
	_mats["red"] = _mat(Color("#7c3a31"), 0.9)
	_mats["lamp"] = _mat(Color("#ffd28a"), 0.3, 0.0)


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = null,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	(parent if parent != null else self).add_child(mi)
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


func _room_size() -> Vector3:
	match kind:
		"warehouse":
			return Vector3(24, 4.2, 16)
		"gas":
			return Vector3(16, 3.4, 11)
		"bank":
			return Vector3(18, 3.8, 12)
		"police":
			return Vector3(18, 3.8, 12)
		"shop":
			return Vector3(13, 3.2, 9)
		_:
			return Vector3(14, 3.2, 10)


func _build_room() -> void:
	var s := _room_size()
	var h := s.y
	_box(Vector3(s.x, 0.2, s.z), Vector3(0, -0.1, 0), _mats["floor"])
	_solid(Vector3(s.x, 0.2, s.z), Vector3(0, -0.1, 0))
	# Стены
	_box(Vector3(0.2, h, s.z), Vector3(-s.x / 2.0, h / 2.0, 0), _mats["wall"])
	_box(Vector3(0.2, h, s.z), Vector3(s.x / 2.0, h / 2.0, 0), _mats["wall"])
	_box(Vector3(s.x, h, 0.2), Vector3(0, h / 2.0, -s.z / 2.0), _mats["wall"])
	_box(Vector3(s.x, h, 0.2), Vector3(0, h / 2.0, s.z / 2.0), _mats["wall"])
	_solid(Vector3(0.2, h, s.z), Vector3(-s.x / 2.0, h / 2.0, 0))
	_solid(Vector3(0.2, h, s.z), Vector3(s.x / 2.0, h / 2.0, 0))
	_solid(Vector3(s.x, h, 0.2), Vector3(0, h / 2.0, -s.z / 2.0))
	_solid(Vector3(s.x, h, 0.2), Vector3(0, h / 2.0, s.z / 2.0))
	# Потолок
	_box(Vector3(s.x, 0.15, s.z), Vector3(0, h, 0), _mats["ceiling"])
	# Полосы на полу
	for i in 5:
		_box(Vector3(0.08, 0.02, s.z - 1.0),
			Vector3(-s.x / 2.0 + 1.0 + i * (s.x - 2.0) / 4.0, 0.02, 0), _mats["dark"])
	# Лампы
	for i in 3:
		var z := -s.z / 2.0 + 2.0 + i * (s.z - 4.0) / 2.0
		_box(Vector3(1.2, 0.08, 0.25), Vector3(0, h - 0.18, z), _mats["lamp"])
		var l := OmniLight3D.new()
		l.light_color = Color("#ffd2a0")
		l.light_energy = 2.4
		l.omni_range = 9.0
		l.position = Vector3(0, h - 0.5, z)
		add_child(l)
	match kind:
		"warehouse":
			_build_warehouse(s)
		"gas":
			_build_gas(s)
		"bank":
			_build_bank(s)
		"police":
			_build_police(s)
		"shop":
			_build_shop(s)
		_:
			_build_flat(s)
	# Выход
	var out := Interactable.new()
	out.position = Vector3(0, 1.0, s.z / 2.0 - 1.0)
	out.prompt = "Выйти на улицу"
	out.radius = 3.0
	out.kind = "exit"
	out.handler = func(_p): exit_requested.emit()
	add_child(out)
	var sign := Label3D.new()
	sign.text = _title().to_upper()
	sign.font_size = 38
	sign.pixel_size = 0.004
	sign.modulate = Color("#e0b34a")
	sign.outline_size = 10
	sign.outline_modulate = Color(0, 0, 0, 0.8)
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.position = Vector3(0, h - 0.8, s.z / 2.0 - 0.3)
	add_child(sign)


func _title() -> String:
	match kind:
		"warehouse":
			return "Склад"
		"gas":
			return "Заправка"
		"bank":
			return "Банк"
		"police":
			return "Полицейский участок"
		"shop":
			return "Магазин"
		"flat":
			return "Квартира"
	return "Здание"


func _build_warehouse(s: Vector3) -> void:
	for i in 6:
		var x := -s.x / 2.0 + 2.0 + (i % 3) * 7.0
		var z := -s.z / 2.0 + 3.0 + int(i / 3.0) * 6.0
		_box(Vector3(2.0, 2.4, 2.0), Vector3(x, 1.2, z), _mats["wood"])
		_box(Vector3(2.1, 0.1, 2.1), Vector3(x, 2.4, z), _mats["dark"])
		_solid(Vector3(2.0, 2.4, 2.0), Vector3(x, 1.2, z))
	_solid(Vector3(s.x - 3.0, 2.0, 0.9), Vector3(0, 1.0, -6.0))
	# Стеллажи вдоль дальней стены, чтобы не перекрывать обзор от входа.
	for z in [-6.0]:
		_box(Vector3(s.x - 4.0, 0.12, 0.8), Vector3(0, 1.3, z), _mats["metal"])
		_box(Vector3(s.x - 4.0, 0.12, 0.8), Vector3(0, 2.0, z), _mats["metal"])
		for i in 7:
			_box(Vector3(0.7, 0.7, 0.7), Vector3(-s.x / 2.0 + 1.2 + i * 2.8, 1.7, z), _mats["wood"])


func _build_gas(s: Vector3) -> void:
	# Прилавок и полки
	_box(Vector3(s.x - 3.0, 1.1, 1.0), Vector3(0, 0.55, 1.0), _mats["wood"])
	_solid(Vector3(s.x - 3.0, 1.1, 1.0), Vector3(0, 0.55, 1.0))
	for i in 4:
		_box(Vector3(0.8, 2.0, 0.8), Vector3(-s.x / 2.0 + 1.5 + i * 1.1, 1.0, -s.z / 2.0 + 1.2), _mats["metal"])
		_box(Vector3(0.6, 0.25, 0.6), Vector3(-s.x / 2.0 + 1.5 + i * 1.1, 2.0, -s.z / 2.0 + 1.2), _mats["red"])
	_box(Vector3(2.2, 0.8, 1.0), Vector3(s.x / 2.0 - 1.8, 0.4, -1.0), _mats["metal"])
	_solid(Vector3(2.2, 0.8, 1.0), Vector3(s.x / 2.0 - 1.8, 0.4, -1.0))


func _build_bank(s: Vector3) -> void:
	_box(Vector3(s.x - 5.0, 1.1, 1.0), Vector3(0, 0.55, -1.0), _mats["wood"])
	_solid(Vector3(s.x - 5.0, 1.1, 1.0), Vector3(0, 0.55, -1.0))
	for i in 3:
		_box(Vector3(0.9, 0.7, 0.4), Vector3(-3.0 + i * 3.0, 1.35, -1.2), _mats["paper"])
	# Хранилище
	_box(Vector3(3.6, 2.8, 2.4), Vector3(s.x / 2.0 - 2.5, 1.4, -s.z / 2.0 + 1.8), _mats["metal"])
	_box(Vector3(0.5, 0.5, 0.5), Vector3(s.x / 2.0 - 2.5, 1.4, -s.z / 2.0 + 3.05), _mats["dark"])
	_solid(Vector3(3.6, 2.8, 2.4), Vector3(s.x / 2.0 - 2.5, 1.4, -s.z / 2.0 + 1.8))


func _build_police(s: Vector3) -> void:
	# Решётки камер
	for i in 2:
		var x := -s.x / 2.0 + 2.5 + i * 4.2
		for j in 5:
			_box(Vector3(0.08, 2.2, 0.08), Vector3(x + j * 0.42, 1.1, -s.z / 2.0 + 2.0), _mats["metal"])
		_box(Vector3(2.4, 2.2, 0.08), Vector3(x + 0.9, 1.1, -s.z / 2.0 + 2.0), _mats["dark"])
	_box(Vector3(2.4, 1.0, 1.0), Vector3(s.x / 2.0 - 2.2, 0.5, 1.5), _mats["wood"])
	_solid(Vector3(2.4, 1.0, 1.0), Vector3(s.x / 2.0 - 2.2, 0.5, 1.5))
	_box(Vector3(0.9, 2.2, 0.9), Vector3(-s.x / 2.0 + 1.5, 1.1, 1.5), _mats["metal"])
	_solid(Vector3(0.9, 2.2, 0.9), Vector3(-s.x / 2.0 + 1.5, 1.1, 1.5))


func _build_shop(s: Vector3) -> void:
	for i in 3:
		_box(Vector3(s.x - 3.0, 0.10, 0.7), Vector3(0, 0.9 + i * 0.7, -2.0), _mats["metal"])
		for j in 6:
			_box(Vector3(0.5, 0.45, 0.45), Vector3(-s.x / 2.0 + 1.4 + j * 1.6, 1.15 + i * 0.7, -2.0), _mats["paper"])
	_box(Vector3(s.x - 4.0, 1.1, 1.0), Vector3(0, 0.55, 1.5), _mats["wood"])
	_solid(Vector3(s.x - 4.0, 1.1, 1.0), Vector3(0, 0.55, 1.5))


func _build_flat(s: Vector3) -> void:
	_box(Vector3(1.6, 0.5, 2.2), Vector3(-s.x / 2.0 + 1.6, 0.25, -1.0), _mats["dark"])
	_box(Vector3(1.5, 0.2, 2.0), Vector3(-s.x / 2.0 + 1.6, 0.58, -1.0), _mats["paper"])
	_box(Vector3(2.2, 1.0, 0.8), Vector3(s.x / 2.0 - 1.5, 0.5, 2.0), _mats["wood"])
	_box(Vector3(0.7, 1.8, 0.7), Vector3(0, 0.9, -s.z / 2.0 + 1.0), _mats["metal"])


func _build_player() -> void:
	var s := _room_size()
	player = PlayerCharacter.new()
	player.position = Vector3(0, 0.1, s.z / 2.0 - 2.2)
	player.rotation.y = 0.0
	add_child(player)
	player.set_combat(true)
	player.apply_equipment(GameState.equipment)
	player.apply_state(GameState.player_state)
	player.interact_pressed.connect(_on_interact)
	player.prompt_changed.connect(_on_prompt)
	player.damaged.connect(func(_a): GameState.player_state["health"] = player.health)
	player.died.connect(_on_player_died)


func _build_loot() -> void:
	var s := _room_size()
	var count := 4
	var table := {
		"materials": [4, 10, 0.8], "food": [2, 6, 0.5],
		"medicine": [1, 3, 0.45], "components": [1, 2, 0.3],
	}
	match kind:
		"warehouse":
			count = 6
		"bank":
			count = 5
			table["crystals"] = [1, 2, 0.35]
		"police":
			count = 5
			table["components"] = [1, 3, 0.6]
			table["materials"] = [3, 8, 0.8]
		"gas":
			count = 4
			table["water"] = [2, 5, 0.5]
		"shop":
			count = 5
			table["food"] = [3, 8, 0.7]
		"flat":
			count = 3
	for i in count:
		var x := -s.x / 2.0 + 2.0 + fmod(float(i) * 3.7, s.x - 4.0)
		var z := -s.z / 2.0 + 2.0 + fmod(float(i) * 2.3, s.z - 4.0)
		var node := Node3D.new()
		node.position = Vector3(x, 0.0, z)
		add_child(node)
		var prop := (CRATE if i % 2 == 0 else BARREL).instantiate()
		prop.position = Vector3(0, 0.0, 0)
		node.add_child(prop)
		var it := Interactable.new()
		it.position = Vector3(0, 0.8, 0)
		it.prompt = "Обыскать"
		it.radius = 2.4
		it.kind = "loot"
		it.handler = func(_p): _search(node, it, table)
		node.add_child(it)
		_total += 1


func _build_guards() -> void:
	var n := 0
	match kind:
		"warehouse":
			n = 2
		"bank", "police":
			n = 2
		"gas", "shop":
			n = 1
	if n == 0:
		return
	var s := _room_size()
	for i in n:
		var raider := Raider.new()
		raider.configure("gunner" if i % 2 == 0 else "thug")
		raider.position = Vector3(-s.x / 2.0 + 3.0 + i * 3.0, 0.2, -s.z / 2.0 + 3.0)
		add_child(raider)
		raider.target = player
		raider.active = true


func _search(node: Node3D, it: Interactable, table: Dictionary) -> void:
	if node.has_meta("searched") or _ended:
		return
	node.set_meta("searched", true)
	_searched += 1
	if Coop.is_client():
		Coop.player_action("city_loot", {"kind": kind})
		it.remove_from_group("interactable")
		it.prompt = ""
		_show_toast("Хозяин обыскал контейнер. Добыча придёт в общий мир.")
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var parts: Array[String] = []
	for id in table:
		var spec: Array = table[id]
		if rng.randf() > float(spec[2] if spec.size() > 2 else 1.0):
			continue
		var amount := rng.randi_range(int(spec[0]), int(spec[1]))
		GameState.add_resource(id, float(amount))
		parts.append("+%d %s" % [amount, str(DataDB.RESOURCES[id]["short"])])
	var special := ItemDB.roll_special({"risk": 2 if kind in ["bank", "police"] else 1})
	if not special.is_empty():
		var got := GameState.carry_add(str(special["id"]), int(special["count"]))
		if got > 0:
			parts.append(ItemDB.item_name(str(special["id"])))
	if parts.is_empty():
		parts.append("пусто")
	it.remove_from_group("interactable")
	it.prompt = ""
	_show_toast("НАЙДЕНО: " + "  ".join(parts))
	AudioDirector.play_3d("pickup", it.global_position, -10.0)
	if _searched >= _total:
		_show_toast("Здание обыскано. Можно уходить.")


func _on_player_died() -> void:
	if _ended:
		return
	_ended = true
	GameState.clear_carry()
	player.set_combat(false)
	player.set_mouse_look(false)
	_show_toast("Вы потеряли рюкзак. Состав вытащит вас.")
	await get_tree().create_timer(2.0).timeout
	exit_requested.emit()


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
	tv.add_child(UITheme.label(_title().to_upper(), 17, UITheme.TEXT))
	tv.add_child(UITheme.dim_label("ОБЫСКАНО %d / %d" % [_searched, _total], 11))
	tv.add_child(UITheme.dim_label("ЗДОРОВЬЕ %d%%" % int(GameState.player_health()), 11))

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
	tw.tween_interval(2.3)
	tw.tween_property(toast, "modulate:a", 0.0, 0.5)


func _open_inventory() -> void:
	if _modal_open or _ended:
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
	if player and not _paused and not _ended:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player.set_mouse_look(true)
		player.set_physics_process(true)


func _unhandled_input(event: InputEvent) -> void:
	if _ended:
		return
	if event.is_action_pressed("inventory") and not _modal_open:
		_open_inventory()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if _modal_open:
			_close_inventory()
		get_viewport().set_input_as_handled()
