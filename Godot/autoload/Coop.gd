extends Node
## Coop — игровой уровень кооператива поверх EOSNet.
##
## Модель: хост авторитетен. У него живёт GameState и симуляция; гость
## получает снимки состояния и шлёт запросы действий. Личное у каждого своё:
## здоровье, боезапас и рюкзак вылазки — на своей машине. Общее: бункер,
## склад, жители, задания, состав, рейдеры и время.
##
## Один бункер на двоих, как в Remnant: мир общий, припасы каждого — свои.

enum Role { OFFLINE, HOST, CLIENT }

signal session_ended(reason: String)
signal peer_state_changed
## Гость: хост прислал смену сцены. Main подписывается и строит ту же сцену.
signal scene_from_host(scene_name: String, payload: Variant)
signal city_enter_requested(kind: String)
signal city_exit_requested
signal city_train_requested
signal city_open_requested
signal board_train_requested
signal train_exit_requested
## Гость просит выезд; хост принимает контракт и ведёт состав.
signal travel_requested(location_id: String, task_id: String)
## Позиция напарника в текущем мире. Main рисует по ней удалённый силуэт.
signal peer_transform(pos: Vector3, yaw: float)

const STATE_INTERVAL := 0.45
const TRANSFORM_INTERVAL := 0.06

var role: Role = Role.OFFLINE
var pending_code := ""

var _state_dirty := false
var _state_cd := 0.0
var _tp_cd := 0.0
var _local_player: Node3D = null
var _guest_bag := {}          # хост: рюкзак гостя
var _guest_bag_weight := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Изменения состояния бункера — повод отправить снимок гостю.
	EventBus.resources_changed.connect(func(_r): _state_dirty = true)
	EventBus.modules_changed.connect(func(): _state_dirty = true)
	EventBus.people_changed.connect(func(): _state_dirty = true)
	EventBus.time_changed.connect(func(_d, _h): _state_dirty = true)
	EventBus.task_board_changed.connect(func(): _state_dirty = true)
	EventBus.inventory_changed.connect(func(): _state_dirty = true)
	EventBus.farm_changed.connect(func(): _state_dirty = true)
	EventBus.pet_changed.connect(func(): _state_dirty = true)
	EventBus.weather_changed.connect(func(_w, _t): _state_dirty = true)
	EventBus.log_added.connect(_on_host_log)
	EOSNet.peer_joined.connect(_on_peer_joined)
	EOSNet.peer_left.connect(_on_peer_left)
	EOSNet.message_received.connect(_on_message)


func _process(delta: float) -> void:
	if role == Role.HOST and EOSNet.is_session_connected():
		_state_cd -= delta
		if _state_dirty and _state_cd <= 0.0:
			_state_cd = STATE_INTERVAL
			_state_dirty = false
			send_state()
	# Силуэт напарника двигается и без изменения мира: позиция идёт отдельно
	# и чаще снимков бункера.
	if role != Role.OFFLINE and EOSNet.is_session_connected() \
			and _local_player != null and is_instance_valid(_local_player):
		_tp_cd -= delta
		if _tp_cd <= 0.0:
			_tp_cd = TRANSFORM_INTERVAL
			_send_transform()


## Main передаёт сюда героя текущей сцены. В перегоне героя нет — null.
func bind_player(node: Node3D) -> void:
	_local_player = node


func _send_transform() -> void:
	if _local_player == null or not is_instance_valid(_local_player):
		return
	var p := _local_player.global_position
	var yaw := 0.0
	var visual = _local_player.get("visual")
	if visual is Node3D:
		yaw = (visual as Node3D).rotation.y
	else:
		yaw = _local_player.rotation.y
	send({"t": "tp", "p": [p.x, p.y, p.z], "y": yaw})


func active() -> bool:
	return role != Role.OFFLINE


func is_host() -> bool:
	return role == Role.HOST


func is_client() -> bool:
	return role == Role.CLIENT


func can_simulate() -> bool:
	return role != Role.CLIENT


func can_save() -> bool:
	return role != Role.CLIENT


func player_display_name() -> String:
	return str(Settings.get_value("network", "player_name")).strip_edges()


# ---------------------------------------------------------------------------
# Сеанс
# ---------------------------------------------------------------------------
func host_start() -> bool:
	role = Role.HOST
	GameState.sim_enabled = true
	var ok := await EOSNet.host_session(player_display_name())
	if not ok:
		role = Role.OFFLINE
		GameState.sim_enabled = true
		peer_state_changed.emit()
	return ok


func join_start(code: String) -> bool:
	role = Role.CLIENT
	GameState.sim_enabled = false
	var ok := await EOSNet.join_session(code, player_display_name())
	if not ok:
		role = Role.OFFLINE
		GameState.sim_enabled = true
		peer_state_changed.emit()
	return ok


func host_direct() -> bool:
	role = Role.HOST
	GameState.sim_enabled = true
	var ok := EOSNet.host_direct(player_display_name())
	if not ok:
		role = Role.OFFLINE
		GameState.sim_enabled = true
		peer_state_changed.emit()
	return ok


func join_direct(code: String) -> bool:
	role = Role.CLIENT
	GameState.sim_enabled = false
	var ok := EOSNet.join_direct(code, player_display_name())
	if not ok:
		role = Role.OFFLINE
		GameState.sim_enabled = true
		peer_state_changed.emit()
	return ok


func start_new_game_together() -> void:
	# Только хост. Гость просто получает сцену и снимок.
	GameState.start_new_game()
	send_state()


func end_session(reason: String) -> void:
	if role == Role.OFFLINE:
		return
	var was := role
	# Сначала снимаем роль: leave_session() синхронно шлёт peer_left, и
	# обработчик не должен зайти в end_session повторно.
	role = Role.OFFLINE
	_local_player = null
	if was != Role.OFFLINE:
		# Гость тоже прощается: хозяин сразу видит, что напарник вышел,
		# а не ждёт таймаута EOS.
		EOSNet.leave_session(reason)
	GameState.sim_enabled = true
	_guest_bag.clear()
	_guest_bag_weight = 0.0
	session_ended.emit(reason)
	peer_state_changed.emit()


func _on_peer_joined(_name: String) -> void:
	# Хост сразу отдаёт гостю текущий мир (если игра уже идёт).
	if role == Role.HOST:
		_state_dirty = true
	peer_state_changed.emit()


func _on_peer_left(reason: String) -> void:
	if role == Role.OFFLINE:
		return
	if role == Role.HOST:
		_guest_bag.clear()
		_guest_bag_weight = 0.0
		GameState.add_log("Напарник покинул сеанс.", "warn")
	elif role == Role.CLIENT:
		# Гость остаётся с последним миром и продолжает в одиночку.
		GameState.sim_enabled = true
	end_session(reason)


# ---------------------------------------------------------------------------
# Каналы
# ---------------------------------------------------------------------------
func send(msg: Dictionary) -> void:
	EOSNet.send(msg)


func _on_host_log(text: String, kind: String) -> void:
	if role != Role.HOST or not EOSNet.is_session_connected():
		return
	# Дублируем важные строки в журнал гостя: тосты бункера у него свои.
	if kind == "warn" or kind == "good" or kind == "bad":
		send({"t": "toast", "text": text, "kind": kind})


# ---------------------------------------------------------------------------
# Действия игрока (бункер)
# ---------------------------------------------------------------------------
## Единая точка для всех мутаций бункера. Офлайн/хост — сразу; гость шлёт
## запрос хозяину и обновится его снимком. Возвращает эффекты для ЛИЧНОГО
## состояния (применяются локально) или пустой словарь, если ждали ответ.
func player_action(kind: String, data := {}) -> Dictionary:
	if not is_client():
		return _exec_action(kind, data)
	send({"t": "action", "k": kind, "d": data})
	return {}


## Запрос выезда (гость). Хост принимает контракт и ведёт состав.
func request_travel(location_id: String, task_id: String) -> void:
	if not is_client():
		return
	send({"t": "travel", "loc": location_id, "task": task_id})


func _on_message(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"action":
			if role == Role.HOST:
				var effects := _exec_action(str(msg.get("k", "")), msg.get("d", {}))
				if not effects.is_empty():
					send({"t": "act_reply", "k": str(msg.get("k", "")), "e": effects})
				_state_dirty = true
		"act_reply":
			if role == Role.CLIENT:
				apply_personal_effects(msg.get("e", {}))
		"state":
			if role == Role.CLIENT:
				var d: Dictionary = msg.get("d", {})
				GameState.apply_snapshot(d)
		"scene":
			if role == Role.CLIENT:
				scene_from_host.emit(str(msg.get("name", "")), msg.get("payload", {}))
		"travel":
			if role == Role.HOST:
				var loc := str(msg.get("loc", ""))
				var task := str(msg.get("task", ""))
				if DataDB.LOCATIONS.has(loc):
					if task != "":
						GameState.accept_task(task)
					travel_requested.emit(loc, task)
		"toast":
			if role == Role.CLIENT:
				EventBus.log_added.emit(str(msg.get("text", "")), str(msg.get("kind", "info")))
		"bag":
			if role == Role.HOST:
				_guest_bag = msg.get("kinds", {}).duplicate(true)
				_guest_bag_weight = float(msg.get("w", 0.0))
		"tp":
			if role != Role.OFFLINE:
				var p = msg.get("p", [])
				if p is Array and (p as Array).size() >= 3:
					var pos := Vector3(float(p[0]), float(p[1]), float(p[2]))
					peer_transform.emit(pos, float(msg.get("y", 0.0)))
		"hello":
			# Отвечает EOSNet; хосту нужен снимок сразу после рукопожатия.
			if role == Role.HOST:
				_state_dirty = true
		_:
			pass


# ---------------------------------------------------------------------------
# Рюкзак гостя
# ---------------------------------------------------------------------------
func guest_bag() -> Dictionary:
	return _guest_bag


func guest_bag_weight() -> float:
	return _guest_bag_weight


func guest_present() -> bool:
	return role == Role.HOST and EOSNet.is_session_connected()


## Полный снимок мира гостю. Вызывает хост сам и по сменам сцены.
func send_state() -> void:
	send({"t": "state", "d": GameState.snapshot_dict()})


## Гость сообщает свой рюкзак хосту (вызов из вылазки).
func push_bag(weight: float, kinds: Dictionary) -> void:
	if is_client():
		send({"t": "bag", "w": weight, "kinds": kinds})


## Хост сообщает гостю, какую сцену строить. payload — location/task.
func send_scene(scene_name: String, payload := {}) -> void:
	if not is_host():
		return
	if not EOSNet.is_session_connected():
		return
	send({"t": "scene", "name": scene_name, "payload": payload})


# ---------------------------------------------------------------------------
# Исполнение действий (хост/офлайн). Возвращает личные эффекты.
# ---------------------------------------------------------------------------
func _exec_action(kind: String, data: Variant) -> Dictionary:
	match kind:
		"farm":
			GameState.add_resources({"food": 8})
			GameState.add_log("С фермы собран урожай: +8 еды.", "good")
			return {}
		"generator":
			if GameState.spend({"materials": 5}):
				GameState.add_resource("energy", 12)
				GameState.add_log("Генератор заправлен: +12 энергии.", "good")
			return {}
		"trade_medicine":
			if GameState.spend({"materials": 12}):
				GameState.add_resource("medicine", 4)
				GameState.add_log("Обмен с торговцем: +4 медикамента.", "good")
			return {}
		"trade_ammo":
			if GameState.spend({"materials": 10}):
				var got := GameState.add_player_ammo(24)
				GameState.add_log("Закупка патронов: +%d в резерв." % got, "good")
				return {"ammo_add": got}
			return {}
		"trade_heal":
			if GameState.spend({"medicine": 2}):
				var healed := GameState.heal_player(45.0)
				GameState.add_log("Перевязка в лазарете: +%d здоровья." % int(healed), "good")
				return {"heal": healed}
			return {}
		"npc_heal":
			GameState.heal_person(str(data.get("pid", "")))
			return {}
		"plant":
			GameState.plant_plot(int(data.get("plot", 0)))
			return {}
		"harvest":
			GameState.harvest_plot(int(data.get("plot", 0)))
			return {}
		"chem_start":
			GameState.start_chem_batch()
			return {}
		"chem_collect":
			GameState.collect_chem_batch()
			return {}
		"chem_sell":
			GameState.sell_stimulant()
			return {}
		"pet_feed":
			GameState.feed_pet()
			return {}
		"assign":
			GameState.assign_person(str(data.get("pid", "")), str(data.get("module", "")))
			return {}
		"module_upgrade":
			GameState.upgrade_module(str(data.get("id", "")))
			return {}
		"module_water":
			GameState.add_resource("energy", -2.0)
			GameState.add_resource("water", 8.0)
			return {}
		"module_heal":
			if GameState.spend({"medicine": 2}):
				GameState.heal_player(45.0)
			return {}
		"city_enter":
			city_enter_requested.emit(str(data.get("kind", "warehouse")))
			return {}
		"city_exit":
			city_exit_requested.emit()
			return {}
		"city_train":
			city_train_requested.emit()
			return {}
		"city_open":
			city_open_requested.emit()
			return {}
		"board_train":
			board_train_requested.emit()
			return {}
		"train_exit":
			train_exit_requested.emit()
			return {}
		"city_loot":
			GameState.city_loot(str(data.get("kind", "warehouse")))
			return {"city_loot": true}
		"stash_take":
			var item := str(data.get("id", ""))
			if GameState.stash_remove(item, 1):
				return {"item": item}
			return {}
		"stash_store":
			var stored := str(data.get("id", ""))
			GameState.stash_add(stored, 1)
			return {}
		"train_repair":
			GameState.repair_train()
			return {}
		"train_fuel":
			GameState.fuel_train()
			return {}
		"rest":
			GameState.advance_hours(4)
			GameState.player_state["health"] = minf(100.0, GameState.player_health() + 25.0)
			return {}
		"cook":
			if float(GameState.resources.get("food", 0)) >= 2.0:
				GameState.add_resource("food", -2.0)
				GameState.add_resource("water", -1.0)
				GameState.add_resource("medicine", 0.4)
			return {}
	return {}


## Личные эффекты применяет та машина, которой они адресованы.
func apply_personal_effects(effects: Variant) -> void:
	if typeof(effects) != TYPE_DICTIONARY:
		return
	var e: Dictionary = effects
	if e.has("ammo_add"):
		GameState.add_player_ammo(int(e["ammo_add"]))
	if e.has("heal"):
		GameState.heal_player(float(e["heal"]))
	if e.has("item"):
		GameState.carry_add(str(e["item"]), 1)
