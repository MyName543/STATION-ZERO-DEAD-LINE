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
## Напарник пропал из мира (погиб, ушёл в бункер, отключился).
signal peer_absent

# --- Вылазка: запросы гостя и ответы хоста -------------------------------
signal exp_search_requested(id: int, bag_weight: float)
signal exp_hit_requested(id: int, damage: float)
signal exp_extract_requested
signal exp_leave_requested
signal exp_guest_died
signal exp_enemy_spawn(data: Dictionary)
signal exp_enemy_state(data: Dictionary)
signal exp_enemy_die(id: int)
signal exp_hit_confirm(killed: bool)
signal exp_player_hit(amount: float)
signal exp_time(left: float)
signal exp_end(data: Dictionary)
signal exp_container(data: Dictionary)
signal exp_grant(data: Dictionary)
signal exp_drop_spawn(data: Dictionary)
signal exp_drop_take_requested(id: int, bag_weight: float)
signal exp_drop_grant(data: Dictionary)
signal exp_drop_taken(id: int)

# --- Город: контейнеры и охрана ------------------------------------------
signal city_search_requested(id: int)
signal city_container(data: Dictionary)
signal city_host_drop(data: Dictionary)

# --- Общие переходы -------------------------------------------------------
## Гость сообщил, что его сцена готова принять состояние мира.
signal scene_ready_from_guest(scene_name: String)
## Гость просит только СВОЮ сцену (вернуться в бункер после смерти и т. п.).
signal guest_scene_requested(scene_name: String, payload: Dictionary)
## Хост закончил вылазку/вернулся в общий мир: погибший гость больше не ждёт.
signal wait_over
## Хост погиб, но вылазка продолжается. Гость скрывает его силуэт.
signal host_died

const STATE_INTERVAL := 0.45
const TRANSFORM_INTERVAL := 0.06

var role: Role = Role.OFFLINE
var pending_code := ""
## Гость: пришёл ли хотя бы один полный снимок мира. Main ждёт его перед
## сборкой сцены, иначе бункер строится пустым: без жителей, фермы и ресурсов.
var snapshot_ready := false

var _state_dirty := false
var _state_cd := 0.0
var _tp_cd := 0.0
var _local_player: Node3D = null
var _guest_bag := {}          # хост: рюкзак гостя
var _guest_bag_weight := 0.0
var _guest_personal := {}     # хост: личные ресурсы гостя
## Хост: последняя известная позиция гостя. Нужна охране и проверке эвакуации.
var peer_position := Vector3.ZERO
var peer_alive := true
## Сцена, в которой находится каждая машина. Позиция напарника имеет смысл
## только в одной и той же сцене; иначе силуэт появлялся бы в чужом городе.
var local_scene := ""
var peer_scene := ""
## Гость погиб и ждёт в бункере, пока хост не закончит вылазку. Пока флаг
## включён, поездка/переходы запрещены, но бункерные дела доступны.
var dead_waiting := false
var host_dead := false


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
	send({"t": "tp", "p": [p.x, p.y, p.z], "y": yaw, "s": local_scene})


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
	peer_alive = false
	dead_waiting = false
	GameState.sim_enabled = true
	var ok := await EOSNet.host_session(player_display_name())
	if not ok:
		role = Role.OFFLINE
		GameState.sim_enabled = true
		peer_state_changed.emit()
	return ok


func join_start(code: String) -> bool:
	role = Role.CLIENT
	snapshot_ready = false
	peer_alive = false
	dead_waiting = false
	GameState.sim_enabled = false
	var ok := await EOSNet.join_session(code, player_display_name())
	if not ok:
		role = Role.OFFLINE
		GameState.sim_enabled = true
		peer_state_changed.emit()
	return ok


func host_direct() -> bool:
	role = Role.HOST
	peer_alive = false
	dead_waiting = false
	GameState.sim_enabled = true
	var ok := EOSNet.host_direct(player_display_name())
	if not ok:
		role = Role.OFFLINE
		GameState.sim_enabled = true
		peer_state_changed.emit()
	return ok


func join_direct(code: String) -> bool:
	role = Role.CLIENT
	snapshot_ready = false
	peer_alive = false
	dead_waiting = false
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
	snapshot_ready = false
	peer_alive = false
	dead_waiting = false
	host_dead = false
	local_scene = ""
	peer_scene = ""
	if was != Role.OFFLINE:
		# Гость тоже прощается: хозяин сразу видит, что напарник вышел,
		# а не ждёт таймаута EOS.
		EOSNet.leave_session(reason)
	GameState.sim_enabled = true
	_guest_bag.clear()
	_guest_bag_weight = 0.0
	_guest_personal.clear()
	session_ended.emit(reason)
	peer_state_changed.emit()


func _on_peer_joined(_name: String) -> void:
	# Хост сразу отдаёт гостю текущий мир (если игра уже идёт).
	peer_alive = true
	if role == Role.HOST:
		_state_dirty = true
	peer_state_changed.emit()


func _on_peer_left(reason: String) -> void:
	if role == Role.OFFLINE:
		return
	if role == Role.HOST:
		_guest_bag.clear()
		_guest_bag_weight = 0.0
		_guest_personal.clear()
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
				GameState.apply_snapshot(d, not snapshot_ready)
				snapshot_ready = true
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
				var pl = msg.get("pl", {})
				_guest_personal = pl.duplicate(true) if typeof(pl) == TYPE_DICTIONARY else {}
		"tp":
			if role != Role.OFFLINE:
				var p = msg.get("p", [])
				if p is Array and (p as Array).size() >= 3:
					var pos := Vector3(float(p[0]), float(p[1]), float(p[2]))
					peer_position = pos
					peer_scene = str(msg.get("s", ""))
					peer_transform.emit(pos, float(msg.get("y", 0.0)))
		"hello":
			# Отвечает EOSNet; хосту нужен снимок сразу после рукопожатия.
			if role == Role.HOST:
				_state_dirty = true
		# --- Вылазка -----------------------------------------------------
		"exp_search":
			if role == Role.HOST:
				exp_search_requested.emit(int(msg.get("id", -1)), float(msg.get("w", 0.0)))
		"exp_hit":
			if role == Role.HOST:
				exp_hit_requested.emit(int(msg.get("id", -1)), float(msg.get("d", 0.0)))
		"exp_extract":
			if role == Role.HOST:
				exp_extract_requested.emit()
		"exp_dead":
			if role == Role.HOST:
				peer_alive = false
				peer_absent.emit()
				exp_guest_died.emit()
		"exp_leave":
			if role == Role.HOST:
				peer_alive = false
				peer_absent.emit()
				exp_leave_requested.emit()
		"exp_enemy_spawn":
			if role == Role.CLIENT:
				exp_enemy_spawn.emit(msg.get("d", {}))
		"exp_enemy_state":
			if role == Role.CLIENT:
				exp_enemy_state.emit(msg.get("d", {}))
		"exp_enemy_die":
			if role == Role.CLIENT:
				exp_enemy_die.emit(int(msg.get("id", -1)))
		"exp_hit_confirm":
			if role == Role.CLIENT:
				exp_hit_confirm.emit(bool(msg.get("k", false)))
		"exp_player_hit":
			if role == Role.CLIENT:
				exp_player_hit.emit(float(msg.get("a", 0.0)))
		"exp_time":
			if role == Role.CLIENT:
				exp_time.emit(float(msg.get("left", 0.0)))
		"exp_end":
			if role == Role.CLIENT:
				exp_end.emit(msg.get("d", {}))
		"exp_container":
			if role == Role.CLIENT:
				exp_container.emit(msg.get("d", {}))
		"exp_grant":
			if role == Role.CLIENT:
				exp_grant.emit(msg.get("d", {}))
		"exp_drop_spawn":
			if role == Role.CLIENT:
				exp_drop_spawn.emit(msg.get("d", {}))
		"exp_drop_take":
			if role == Role.HOST:
				exp_drop_take_requested.emit(int(msg.get("id", -1)), float(msg.get("w", 0.0)))
		"exp_drop_grant":
			if role == Role.CLIENT:
				exp_drop_grant.emit(msg.get("d", {}))
		"exp_drop_taken":
			if role == Role.CLIENT:
				exp_drop_taken.emit(int(msg.get("id", -1)))
		"city_search":
			if role == Role.HOST:
				city_search_requested.emit(int(msg.get("id", -1)))
		"city_container":
			if role == Role.CLIENT:
				city_container.emit(msg.get("d", {}))
		"city_host_drop":
			if role == Role.CLIENT:
				city_host_drop.emit(msg.get("d", {}))
		"scene_ready":
			if role == Role.HOST:
				peer_alive = true
				peer_state_changed.emit()
				scene_ready_from_guest.emit(str(msg.get("name", "")))
		"guest_scene":
			if role == Role.HOST:
				var sp = msg.get("payload", {})
				if typeof(sp) != TYPE_DICTIONARY:
					sp = {}
				guest_scene_requested.emit(str(msg.get("name", "")), sp)
		"wait_over":
			if role == Role.CLIENT:
				dead_waiting = false
				host_dead = false
				wait_over.emit()
		"exp_host_died":
			if role == Role.CLIENT:
				host_dead = true
				host_died.emit()
		_:
			pass


# ---------------------------------------------------------------------------
# Рюкзак гостя
# ---------------------------------------------------------------------------
func guest_bag() -> Dictionary:
	return _guest_bag


func guest_bag_weight() -> float:
	return _guest_bag_weight


func guest_personal() -> Dictionary:
	return _guest_personal


func clear_guest_bag() -> void:
	_guest_bag.clear()
	_guest_bag_weight = 0.0
	_guest_personal.clear()


func guest_present() -> bool:
	return role == Role.HOST and EOSNet.is_session_connected()


## Полный снимок мира гостю. Вызывает хост сам и по сменам сцены.
func send_state() -> void:
	send({"t": "state", "d": GameState.snapshot_dict()})


## Гость сообщает свой рюкзак хосту (вызов из вылазки).
func push_bag(weight: float, kinds: Dictionary) -> void:
	if is_client():
		send({"t": "bag", "w": weight, "kinds": kinds,
			"pl": GameState.personal_loot.duplicate(true)})


# ---------------------------------------------------------------------------
# Вылазка: сообщения
# ---------------------------------------------------------------------------
func request_container_search(id: int, bag_weight: float) -> void:
	if is_client():
		send({"t": "exp_search", "id": id, "w": bag_weight})


func request_enemy_hit(id: int, damage: float) -> void:
	if is_client():
		send({"t": "exp_hit", "id": id, "d": damage})


func request_extract() -> void:
	if is_client():
		send({"t": "exp_extract"})


func report_death() -> void:
	if is_client():
		send({"t": "exp_dead"})
		dead_waiting = true
	peer_alive = false


## Гость уходит из вылазки в бункер, не закрывая сеанс. Груз остаётся
## на площадке; хозяин продолжает вылазку.
func request_leave_raid() -> void:
	if is_client():
		send({"t": "exp_leave"})
	peer_alive = false


## Гость просит только свою сцену: бункер после смерти или город после
## провала. Хост остаётся там, где был, и продолжает вести мир.
func request_scene(scene_name: String, payload := {}) -> void:
	if is_client():
		send({"t": "guest_scene", "name": scene_name, "payload": payload})


func notify_peer(text: String, kind := "info") -> void:
	if is_host() and EOSNet.is_session_connected():
		send({"t": "toast", "text": text, "kind": kind})


func send_enemy_spawn(data: Dictionary) -> void:
	if is_host():
		send({"t": "exp_enemy_spawn", "d": data})


func send_enemy_state(data: Dictionary) -> void:
	if is_host():
		send({"t": "exp_enemy_state", "d": data})


func send_enemy_die(id: int) -> void:
	if is_host():
		send({"t": "exp_enemy_die", "id": id})


func send_hit_confirm(killed: bool) -> void:
	if is_host():
		send({"t": "exp_hit_confirm", "k": killed})


func send_container(data: Dictionary) -> void:
	if is_host():
		send({"t": "exp_container", "d": data})


func send_grant(data: Dictionary) -> void:
	if is_host():
		send({"t": "exp_grant", "d": data})


func send_drop_spawn(data: Dictionary) -> void:
	if is_host():
		send({"t": "exp_drop_spawn", "d": data})


func request_drop_take(id: int, bag_weight: float) -> void:
	if is_client():
		send({"t": "exp_drop_take", "id": id, "w": bag_weight})


func send_drop_grant(data: Dictionary) -> void:
	if is_host():
		send({"t": "exp_drop_grant", "d": data})


func send_drop_taken(id: int) -> void:
	if is_host():
		send({"t": "exp_drop_taken", "id": id})


func send_time(left: float) -> void:
	if is_host():
		send({"t": "exp_time", "left": left})


func send_end(data: Dictionary) -> void:
	if is_host():
		send({"t": "exp_end", "d": data})


func send_city_container(data: Dictionary) -> void:
	if is_host():
		send({"t": "city_container", "d": data})


func send_city_host_drop(data: Dictionary) -> void:
	if is_host():
		send({"t": "city_host_drop", "d": data})


func request_city_search(id: int) -> void:
	if is_client():
		send({"t": "city_search", "id": id})


func notify_scene_ready(scene_name: String) -> void:
	if is_client():
		send({"t": "scene_ready", "name": scene_name})


func send_wait_over() -> void:
	if is_host() and EOSNet.is_session_connected():
		send({"t": "wait_over"})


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
		"unload_loot":
			var moved: Dictionary = data.get("loot", {})
			if not moved.is_empty():
				GameState.add_resources(moved)
				var parts: Array[String] = []
				for id in moved:
					parts.append("+%d %s" % [int(moved[id]),
						str(DataDB.RESOURCES.get(id, {}).get("short", id))])
				GameState.add_log("На общий склад: " + "  ".join(parts), "good")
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
