extends Node3D
## Интерьер городского здания. Один скрипт на склад, заправку, банк,
## полицейский участок, магазин и жилой дом: разная планировка и лут.

signal exit_requested
signal fatal_requested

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
var _host_dead := false
var loot_label: Label

# --- Кооператив -----------------------------------------------------------
var _is_host := false
var _is_client := false
var _net_containers := {}
var _net_next_container := 0
var _enemies := {}
var _net_next_enemy := 1
var _enemy_sync_cd := 0.0
var _death_drops := {}


func _ready() -> void:
	_is_host = Coop.is_host()
	_is_client = Coop.is_client()
	if _is_host:
		Coop.city_search_requested.connect(_on_net_city_search)
		Coop.exp_hit_requested.connect(_on_net_hit)
		Coop.exp_guest_died.connect(_on_guest_died)
	else:
		Coop.city_container.connect(_on_net_container)
		Coop.exp_enemy_spawn.connect(_on_net_enemy_spawn)
		Coop.exp_enemy_state.connect(_on_net_enemy_state)
		Coop.exp_enemy_die.connect(_on_net_enemy_die)
		Coop.exp_hit_confirm.connect(_on_net_hit_confirm)
		Coop.exp_player_hit.connect(_on_net_player_hit)
		Coop.city_host_drop.connect(_on_city_host_drop)
	_build_materials()
	_build_room()
	_build_player()
	_build_loot()
	_build_guards()
	_build_ui()
	AudioDirector.set_ambient("hum", -25.0)
	set_process(true)
	if _is_client:
		Coop.push_bag(GameState.carried_weight(), GameState.carried_items)
		Coop.notify_scene_ready("city_interior")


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
	sign.font = UITheme.label3d_font()
	sign.text = _title().to_upper()
	sign.font_size = 38
	sign.pixel_size = 0.004
	sign.modulate = Color("#e0b34a")
	sign.outline_size = 3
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
	if Coop.is_client():
		player.position.x += 1.4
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
		var cid := _net_next_container
		_net_next_container += 1
		node.set_meta("net_id", cid)
		_net_containers[cid] = node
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
		node.set_meta("interactable", it)
		node.set_meta("table", table)
		_total += 1


func _build_guards() -> void:
	if _is_client:
		return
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
		if _is_host:
			raider.networked = true
			raider.net_id = _net_next_enemy
			_net_next_enemy += 1
			_enemies[raider.net_id] = raider
			raider.killed.connect(_on_raider_killed.bind(raider))
			Coop.send_enemy_spawn({
				"id": raider.net_id, "kind": str(raider.archetype),
				"p": [raider.position.x, raider.position.y, raider.position.z],
				"y": raider.rotation.y, "hp": raider.health,
			})


func _search(node: Node3D, it: Interactable, _table: Dictionary) -> void:
	if node.has_meta("searched"):
		return
	var cid := int(node.get_meta("net_id", -1))
	if _is_client:
		if node.has_meta("pending") or cid < 0:
			return
		node.set_meta("pending", true)
		it.prompt = "Обыскиваю..."
		Coop.request_city_search(cid)
		return
	_host_search(cid, "host")


## Хостская точка правды. В городе лут общий: ресурсы уходят в мир, а
## особые предметы — в общий склад, поэтому гость не считает добычу сам.
func _host_search(cid: int, by: String) -> void:
	var node: Node3D = _net_containers.get(cid, null)
	if node == null or node.has_meta("searched"):
		return
	var it: Interactable = node.get_meta("interactable", null) as Interactable
	var table: Dictionary = node.get_meta("table", {})
	_searched += 1
	_mark_container_searched(cid)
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
		GameState.stash_add(str(special["id"]), int(special["count"]))
		parts.append(ItemDB.item_name(str(special["id"])))
	if parts.is_empty():
		parts.append("пусто")
	var text := "НАЙДЕНО: " + "  ".join(parts)
	_show_toast(text if by == "host" else "НАПАРНИК ОБЫСКАЛ: " + "  ".join(parts))
	if it != null:
		AudioDirector.play_3d("pickup", it.global_position, -10.0)
	EventBus.resources_changed.emit(GameState.resources)
	EventBus.inventory_changed.emit()
	if _is_host:
		Coop.send_city_container({"id": cid, "by": by, "text": text})
	if _searched >= _total:
		_show_toast("Здание обыскано. Можно уходить.")


func _mark_container_searched(cid: int) -> void:
	var node: Node3D = _net_containers.get(cid, null)
	if node == null or node.has_meta("searched"):
		return
	node.set_meta("searched", true)
	node.set_meta("pending", false)
	var it = node.get_meta("interactable", null)
	if it is Interactable:
		(it as Interactable).remove_from_group("interactable")
		(it as Interactable).prompt = ""
	_refresh_loot_label()


func _refresh_loot_label() -> void:
	if loot_label != null:
		loot_label.text = "ОБЫСКАНО %d / %d" % [_searched, _total]


func debug_search_first() -> int:
	for cid in _net_containers:
		var node: Node3D = _net_containers[cid]
		if node == null or node.has_meta("searched") or node.has_meta("pending"):
			continue
		var it = node.get_meta("interactable", null)
		if it is Interactable:
			_search(node, it as Interactable, node.get_meta("table", {}))
			return int(cid)
	return -1


func debug_search_last() -> int:
	var keys: Array = _net_containers.keys()
	keys.reverse()
	for cid in keys:
		var node: Node3D = _net_containers[cid]
		if node == null or node.has_meta("searched") or node.has_meta("pending"):
			continue
		var it = node.get_meta("interactable", null)
		if it is Interactable:
			_search(node, it as Interactable, node.get_meta("table", {}))
			return int(cid)
	return -1


# ---------------------------------------------------------------------------
# Сеть города
# ---------------------------------------------------------------------------
func _on_net_city_search(id: int) -> void:
	if _is_host and Coop.peer_alive:
		_host_search(id, "guest")


func _on_net_container(d: Dictionary) -> void:
	if not _is_client:
		return
	var cid := int(d.get("id", -1))
	var node: Node3D = _net_containers.get(cid, null)
	if node == null or node.has_meta("searched"):
		return
	_mark_container_searched(cid)
	_searched += 1
	_refresh_loot_label()
	if str(d.get("by", "")) == "sync":
		return
	var text := str(d.get("text", ""))
	if str(d.get("by", "")) == "host":
		_show_toast("НАПАРНИК ОБЫСКАЛ КОНТЕЙНЕР.")
	else:
		_show_toast(text)
	AudioDirector.play_3d("pickup", node.global_position, -12.0)


func _on_net_enemy_spawn(d: Dictionary) -> void:
	if not _is_client or _ended:
		return
	var id := int(d.get("id", -1))
	if id < 0 or _enemies.has(id):
		return
	var p: Array = d.get("p", [0, 0, 0])
	var r := Raider.new()
	r.configure(str(d.get("kind", "thug")))
	r.proxy = true
	r.networked = true
	r.net_id = id
	r.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	r.rotation.y = float(d.get("y", 0.0))
	r.health = float(d.get("hp", 70.0))
	add_child(r)
	_enemies[id] = r


func _on_net_enemy_state(d: Dictionary) -> void:
	if not _is_client:
		return
	var list: Array = d.get("list", [])
	for entry in list:
		if not (entry is Array) or (entry as Array).size() < 6:
			continue
		var id := int(entry[0])
		var r = _enemies.get(id, null)
		if r != null and is_instance_valid(r):
			r.set_network_state(Vector3(float(entry[1]), float(entry[2]), float(entry[3])),
				float(entry[4]), float(entry[5]))


func _on_net_enemy_die(id: int) -> void:
	var r = _enemies.get(id, null)
	_enemies.erase(id)
	if r != null and is_instance_valid(r):
		r.die_remote()


func _on_net_hit(id: int, damage: float) -> void:
	if not _is_host:
		return
	var r = _enemies.get(id, null)
	if r == null or not is_instance_valid(r):
		return
	var avatars := get_tree().get_nodes_in_group("coop_avatar")
	if not avatars.is_empty() and avatars[0] is Node3D:
		r.target = avatars[0]
		r.active = true
	var killed: bool = r.take_damage(damage)
	Coop.send_hit_confirm(killed)


func _on_net_hit_confirm(killed: bool) -> void:
	if _is_client and killed:
		AudioDirector.play_2d("hit", -6.0)


func _on_net_player_hit(amount: float) -> void:
	if _is_client and player != null and not _ended:
		player.take_damage(amount)


func _on_raider_killed(_pos: Vector3, r: Node) -> void:
	if _is_host and r != null:
		Coop.send_enemy_die(int(r.get("net_id")))
		_enemies.erase(int(r.get("net_id")))


func _on_guest_died() -> void:
	_show_toast("НАПАРНИК ПОГИБ. ЕГО РЮКЗАК ОСТАЛСЯ ЗДЕСЬ.")
	var items: Dictionary = Coop.guest_bag().duplicate(true)
	if not items.is_empty():
		_create_death_drop(Coop.peer_position, items)
	if _host_dead:
		await get_tree().create_timer(2.5).timeout
		fatal_requested.emit()


func _create_death_drop(pos: Vector3, items: Dictionary) -> void:
	var node := Node3D.new()
	node.position = Vector3(pos.x, 0.0, pos.z)
	add_child(node)
	var prop := CRATE.instantiate()
	node.add_child(prop)
	var it := Interactable.new()
	it.position = Vector3(0, 0.8, 0)
	it.prompt = "Подобрать рюкзак напарника"
	it.radius = 2.4
	it.kind = "loot"
	it.handler = func(_p): _loot_death_drop(node, items)
	node.add_child(it)
	_death_drops[node] = items


func _loot_death_drop(node: Node3D, items: Dictionary) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parts: Array[String] = []
	for id in items:
		var n := int(items[id])
		if n <= 0:
			continue
		GameState.carry_add(str(id), n)
		parts.append("%s ×%d" % [ItemDB.item_name(str(id)), n])
	_death_drops.erase(node)
	node.queue_free()
	EventBus.inventory_changed.emit()
	_show_toast("ПОДОБРАНО: " + ("  ".join(parts) if not parts.is_empty() else "пусто"))


func _on_city_host_drop(d: Dictionary) -> void:
	var items = d.get("items", {})
	if typeof(items) != TYPE_DICTIONARY or (items as Dictionary).is_empty():
		return
	var p: Array = d.get("p", [0, 0, 0])
	_create_death_drop(Vector3(float(p[0]), 0.0, float(p[2])), items)


func _on_player_died() -> void:
	if _ended:
		return
	_ended = true
	var dropped: Dictionary = {}
	if _is_host and Coop.peer_alive:
		dropped = GameState.carried_items.duplicate(true)
		if not dropped.is_empty():
			Coop.send_city_host_drop({
				"items": dropped,
				"p": [player.global_position.x, 0.0, player.global_position.z],
			})
	GameState.clear_carry()
	player.set_combat(false)
	player.set_mouse_look(false)
	player.set_physics_process(false)
	if _is_client:
		# Гость выбывает в бункер, хозяин продолжает обыск здания.
		Coop.report_death()
		GameState.player_state["health"] = 100.0
		_show_toast("Вы потеряли рюкзак. Вас вытащат в бункер.")
		await get_tree().create_timer(2.2).timeout
		Coop.request_scene("bunker", {})
		return
	_show_toast("Вы потеряли рюкзак. Состав вытащит вас.")
	GameState.player_state["health"] = 100.0
	if Coop.is_host() and Coop.peer_alive:
		# Хозяин погиб, но напарник жив: не обрываем город, ждём его.
		_host_dead = true
		_show_toast("ВЫ ПОГИБЛИ. НАПАРНИК ПРОДОЛЖАЕТ.")
		return
	await get_tree().create_timer(2.0).timeout
	fatal_requested.emit()


## Гость построил интерьер: досылаем уже обысканные контейнеры и живую охрану.
func coop_sync_to_peer() -> void:
	if not _is_host:
		return
	if OS.has_environment("SZ_COOP_DEBUG"):
		print("[CITY] sync: containers=%d enemies=%d" % [
			_net_containers.size(), _enemies.size()])
	for cid in _net_containers:
		var node: Node3D = _net_containers[cid]
		if node != null and node.has_meta("searched"):
			Coop.send_city_container({"id": int(cid), "by": "sync"})
	for eid in _enemies:
		var r = _enemies[eid]
		if r != null and is_instance_valid(r) and not r.get("_dead"):
			Coop.send_enemy_spawn({
				"id": int(eid), "kind": str(r.archetype),
				"p": [r.position.x, r.position.y, r.position.z],
				"y": r.rotation.y, "hp": float(r.health),
			})


func _process(delta: float) -> void:
	if not _is_host:
		return
	_enemy_sync_cd -= delta
	if _enemy_sync_cd > 0.0:
		return
	_enemy_sync_cd = 0.12
	var list: Array = []
	for eid in _enemies:
		var r = _enemies[eid]
		if r != null and is_instance_valid(r) and not r.get("_dead"):
			list.append([int(eid), r.position.x, r.position.y, r.position.z,
				r.rotation.y, float(r.health)])
	if not list.is_empty():
		Coop.send_enemy_state({"list": list})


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
	loot_label = UITheme.dim_label("ОБЫСКАНО %d / %d" % [_searched, _total], 11)
	tv.add_child(loot_label)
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
