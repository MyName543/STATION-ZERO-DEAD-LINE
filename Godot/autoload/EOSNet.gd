extends Node
## EOSNet — транспорт кооператива на Epic Online Services.
## Плагин EOSG даёт лобби EOS с подключением по коду (join-by-ID) и
## EOS P2P-сокет (EOSGMultiplayerPeer) для данных игры. RTC не используется.
## Игрокам не нужен Epic Games Launcher: вход анонимный (Device ID).
## 
## Ключи продукта Epic берутся из data/eos_config.json (в сборке) и
## user://eos_config.json (локальное переопределение). Без них EOS не
## инициализируется — это требование Epic, а не костыль.
##
## Для отладки и headless-тестов есть loopback-режим: тот же API сообщений,
## но канал — ENet на 127.0.0.1. Игрокам он не доступен, только тестам.

signal session_state_changed
signal code_generated(code: String)
signal join_result(ok: bool, reason: String)
signal peer_joined(peer_name: String)
signal peer_left(reason: String)
signal message_received(msg: Dictionary)
signal net_log(text: String)
## Тик главного потока. Нужен, чтобы продолжить корутину после EOS-await
## именно в главном потоке: колбэки SDK приходят из сетевого потока.
signal main_tick

enum S { OFF, NO_CREDS, INITIALIZING, LOGGING_IN, READY, HOSTING, JOINING, CONNECTED, ERROR }

const CONFIG_RES := "res://data/eos_config.json"
const CONFIG_USER := "user://eos_config.json"
const BUCKET := "station-zero-coop"
## P2P режет большие сообщения на куски; заголовок куска занимает 13 байт.
## 500 байт оставляют запас под лимит пакета EOS P2P.
const P2P_CHUNK := 500
const LOOPBACK_PORT := 31255
const HANDSHAKE_RETRY := 0.7
const CODE_ATTR := "STATION_CODE"
const VERSION_ATTR := "STATION_VERSION"
const P2P_ATTR := "STATION_P2P"
const FRIEND_CODE_LEN := 5
const FRIEND_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ"

var state: S = S.OFF
var loopback := false
var _platform_ready := false
var _p2p_queue: Array[PackedByteArray] = []
var _p2p_queue_bytes := 0
var _p2p_queue_logged := false
var _p2p_peer = null
var _p2p_connected := false
var _p2p_wait := 0.0
var _p2p_warned := false
var _p2p_host_id := ""
var _p2p_attempt := 0
var _p2p_relay_forced := false
var _tunnel_active := false
var _tunnel_updating := false
var _tunnel_next := 0.0
var _tunnel_seq := 0
var _tunnel_last_seq := 0
var _tunnel_msgs: Array[Dictionary] = []
const P2P_SOCKET := "stationzero"
const TUNNEL_INTERVAL := 0.8
const TUNNEL_CHUNK := 800
const TUNNEL_PREFIX := "SZ_T"
var last_eos_log := ""
var my_id := ""
var peer_id := ""
var my_name := "Начальник"
var peer_name := ""
var lobby_code := ""
var friend_code := ""
var last_error := ""

var _creds := {}
var _lobby: HLobby
var _enet: ENetConnection
var _enet_peer: ENetPacketPeer
var _chunks := {}          # id -> {total, parts, got}
var _handshake_cd := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.has_environment("SZ_COOP_DEBUG"):
		HLog.log_level = HLog.LogLevel.DEBUG
	configure()
	if HPlatform.has_signal("log_msg"):
		HPlatform.log_msg.connect(_on_platform_log)


# ---------------------------------------------------------------------------
# Ключи продукта
# ---------------------------------------------------------------------------
## Читает ключи продукта. user://eos_config.json перекрывает data/.
## Формат: product_name, product_version, product_id, sandbox_id,
## deployment_id, client_id, client_secret, encryption_key (необязательно).
func configure() -> void:
	_creds = {}
	# В редакторе/экспорте res://data/eos_config.json читается как файл.
	var path := CONFIG_RES
	if not FileAccess.file_exists(path):
		path = ProjectSettings.globalize_path("res://data/eos_config.json")
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			var data = JSON.parse_string(f.get_as_text())
			if typeof(data) == TYPE_DICTIONARY:
				_creds = data
	if FileAccess.file_exists(CONFIG_USER):
		var f2 := FileAccess.open(CONFIG_USER, FileAccess.READ)
		if f2:
			var data2 = JSON.parse_string(f2.get_as_text())
			if typeof(data2) == TYPE_DICTIONARY:
				for k in data2:
					# Пустой пользовательский конфиг не должен затирать
					# рабочие ключи, встроенные в релизный exe.
					var v = data2[k]
					if k in ["product_id", "sandbox_id", "deployment_id",
							"client_id", "client_secret", "encryption_key"] \
							and str(v).strip_edges() == "":
						continue
					_creds[k] = v


func credentials_ok() -> bool:
	# client_secret нужен не всем клиентам Epic: для public client его может
	# не быть. Пустое значение не блокирует запуск, а EOS сам скажет, если
	# политика клиента его требует.
	return missing_credentials().is_empty()


## Каких полей не хватает. UI показывает их списком, а не «что-то не так».
func missing_credentials() -> Array[String]:
	var out: Array[String] = []
	for k in ["product_id", "sandbox_id", "deployment_id", "client_id"]:
		if str(_creds.get(k, "")).strip_edges() == "":
			out.append(k)
	return out


func credentials_file_hint() -> String:
	return OS.get_user_data_dir().path_join("eos_config.json")


## Текущие ключи для формы настройки. Копия, чтобы UI не мог испортить кэш.
func config_values() -> Dictionary:
	return _creds.duplicate(true)


## Сохраняет ключи в user://eos_config.json и сразу перечитывает их.
## Секрет не логируется и не уходит в сеть до запуска EOS.
func save_user_config(values: Dictionary) -> bool:
	var out: Dictionary = _creds.duplicate(true)
	out.erase("_comment")
	for k in ["product_id", "sandbox_id", "deployment_id", "client_id",
			"client_secret", "encryption_key"]:
		out[k] = str(values.get(k, out.get(k, ""))).strip_edges()
	out["product_name"] = str(values.get("product_name",
		out.get("product_name", "STATION ZERO: DEAD LINE")))
	out["product_version"] = str(values.get("product_version",
		out.get("product_version", "0.1.7")))
	var f := FileAccess.open(CONFIG_USER, FileAccess.WRITE)
	if f == null:
		last_error = "Не удалось записать %s. Проверьте права на папку." % credentials_file_hint()
		return false
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	configure()
	last_error = ""
	if state != S.CONNECTED and state != S.HOSTING and state != S.JOINING:
		state = S.OFF
	session_state_changed.emit()
	return true


# ---------------------------------------------------------------------------
# Состояние
# ---------------------------------------------------------------------------
func is_session_connected() -> bool:
	return state == S.CONNECTED


func is_hosting() -> bool:
	return loopback or (is_session_connected() and _lobby != null and _lobby.is_owner())


## Короткий код для друга: только заглавные буквы, без похожих I/O.
## Сам код хранится в публичном атрибуте лобби, поэтому его можно найти
## поиском, не показывая 32-символьный EOS lobby_id.
func _make_friend_code() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var code := ""
	for i in FRIEND_CODE_LEN:
		code += FRIEND_ALPHABET[rng.randi_range(0, FRIEND_ALPHABET.length() - 1)]
	return code


func _game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0"))


## Проходит инициализацию EOS и анонимный вход. Возвращает true, когда
## транспорт готов создавать/подключаться к сеансам.
func ensure_ready() -> bool:
	if loopback:
		if state == S.OFF:
			state = S.READY
			session_state_changed.emit()
		return true
	# Платформа и анонимный вход уже живут после выхода из лобби. Не
	# инициализируем EOS повторно: SDK вернёт AlreadyConfigured, и повторное
	# создание сеанса упадёт с ошибкой пустых параметров.
	if _platform_ready and my_id != "":
		state = S.READY
		session_state_changed.emit()
		return true
	if state == S.READY or state == S.HOSTING or state == S.JOINING or state == S.CONNECTED:
		return true
	if not credentials_ok():
		state = S.NO_CREDS
		session_state_changed.emit()
		_log("Ключи EOS не настроены. Положите файл: " + credentials_file_hint())
		return false
	if state == S.INITIALIZING or state == S.LOGGING_IN:
		return false

	state = S.INITIALIZING
	session_state_changed.emit()
	_log("Инициализация Epic Online Services...")

	var creds := HCredentials.new()
	creds.product_name = str(_creds.get("product_name", "STATION ZERO"))
	creds.product_version = str(_creds.get("product_version", "0.1.7"))
	creds.product_id = str(_creds.get("product_id", ""))
	creds.sandbox_id = str(_creds.get("sandbox_id", ""))
	creds.deployment_id = str(_creds.get("deployment_id", ""))
	creds.client_id = str(_creds.get("client_id", ""))
	creds.client_secret = str(_creds.get("client_secret", ""))
	creds.encryption_key = str(_creds.get("encryption_key", ""))

	last_eos_log = ""
	var setup_ok := await HPlatform.setup_eos_async(creds)
	await main_tick
	_platform_ready = setup_ok
	if not setup_ok:
		state = S.ERROR
		last_error = "EOS: платформа не инициализировалась."
		if last_eos_log != "":
			last_error += " " + last_eos_log
		else:
			last_error += " Проверьте, что client_id и client_secret взяты у GameClient, а не у BPT-клиента."
		session_state_changed.emit()
		_log(last_error)
		return false

	state = S.LOGGING_IN
	session_state_changed.emit()
	_log("Вход в Epic Online Services (анонимный Device ID)...")
	var login_ok := await HAuth.login_anonymous_async(my_name)
	await main_tick
	if not login_ok:
		state = S.ERROR
		last_error = "EOS: вход не выполнен."
		if last_eos_log != "":
			last_error += " " + last_eos_log
		else:
			last_error += " Проверьте интернет и политику клиента в Epic Dev Portal."
		session_state_changed.emit()
		_log(last_error)
		return false

	my_id = HAuth.product_user_id
	# Разрешаем EOS relay: если прямой UDP между игроками недоступен,
	# P2P-соединение всё равно установится через инфраструктуру Epic.
	var relay_mode := EOS.P2P.RelayControl.AllowRelays
	if OS.has_environment("SZ_COOP_FORCE_RELAY"):
		relay_mode = EOS.P2P.RelayControl.ForceRelays
	var relay_res := EOS.P2P.P2PInterface.set_relay_control(relay_mode)
	if OS.has_environment("SZ_COOP_DEBUG"):
		print("[EOS] P2P relay control: %s" % EOS.result_str(relay_res))
	state = S.READY
	session_state_changed.emit()
	_log("EOS готов. Ваш ID: %s" % my_id)
	return true


# ---------------------------------------------------------------------------
# Сеанс
# ---------------------------------------------------------------------------
## Хост: создаёт лобби EOS (или слушает ENet в loopback) и показывает код.
func host_session(display_name: String) -> bool:
	my_name = display_name
	if not await ensure_ready():
		return false
	_reset_session()
	if loopback:
		_enet = ENetConnection.new()
		var err := _enet.create_host_bound("*", LOOPBACK_PORT, 2)
		if err != OK:
			last_error = "Не удалось открыть локальный порт %d." % LOOPBACK_PORT
			state = S.ERROR
			session_state_changed.emit()
			return false
		my_id = "host"
		lobby_code = "127.0.0.1:%d" % LOOPBACK_PORT
		state = S.HOSTING
		code_generated.emit(lobby_code)
		_log("Локальный сеанс: %s" % lobby_code)
		return true

	var opts := EOS.Lobby.CreateLobbyOptions.new()
	opts.bucket_id = BUCKET
	opts.max_lobby_members = 2
	opts.enable_rtc_room = false
	opts.enable_join_by_id = true
	opts.allow_invites = false
	# Join-by-ID — единственный способ войти по коду. InviteOnly оставлял
	# друга за дверью, если он не получил нативное приглашение.
	opts.permission_level = EOS.Lobby.LobbyPermissionLevel.PublicAdvertised
	opts.presence_enabled = false
	var lobby: HLobby = null
	# Разные политики лобби: иногда PublicAdvertised закрыт политикой
	# продукта, а JoinViaPresence/InviteOnly разрешены.
	for permission in [EOS.Lobby.LobbyPermissionLevel.PublicAdvertised,
			EOS.Lobby.LobbyPermissionLevel.JoinViaPresence,
			EOS.Lobby.LobbyPermissionLevel.InviteOnly]:
		opts.permission_level = permission
		lobby = await HLobbies.create_lobby_async(opts)
		await main_tick
		if lobby != null and lobby.is_valid():
			break
	if lobby == null or not lobby.is_valid():
		last_error = "EOS: не удалось создать лобби (AccessDenied). Проверьте Client Policy продукта."
		state = S.ERROR
		session_state_changed.emit()
		_log(last_error)
		return false
	_lobby = lobby
	_lobby.kicked_from_lobby.connect(_on_lobby_kicked)
	_lobby.lobby_updated.connect(_on_lobby_updated)
	my_id = HAuth.product_user_id
	# Сначала поднимаем P2P-сервер, потом публикуем код. Иначе гость может
	# найти лобби раньше, чем хост готов принимать P2P-подключение.
	if not _start_p2p_host():
		last_error = "EOS P2P: не удалось открыть сокет."
		state = S.ERROR
		session_state_changed.emit()
		_log(last_error)
		_reset_session()
		state = S.ERROR
		return false
	# Публичный короткий код, по которому гость найдёт лобби поиском.
	friend_code = _make_friend_code()
	_lobby.add_attribute(CODE_ATTR, friend_code, EOS.Lobby.LobbyAttributeVisibility.Public)
	_lobby.add_attribute(VERSION_ATTR, _game_version(), EOS.Lobby.LobbyAttributeVisibility.Public)
	_lobby.add_attribute(P2P_ATTR, "1", EOS.Lobby.LobbyAttributeVisibility.Public)
	if not await _lobby.update_async():
		_log("Не удалось опубликовать короткий код. Оставлен полный ID лобби.")
		friend_code = ""
	await main_tick
	lobby_code = friend_code if friend_code != "" else lobby.lobby_id
	state = S.HOSTING
	code_generated.emit(lobby_code)
	_log("Сеанс создан. Код: %s" % lobby_code)
	if OS.has_environment("SZ_COOP_FORCE_TUNNEL"):
		_activate_tunnel("принудительный тест")
	return true


## Гость: подключается по коду сеанса.
func join_session(code: String, display_name: String) -> bool:
	my_name = display_name
	var clean := code.strip_edges()
	if clean == "":
		join_result.emit(false, "Введите код сеанса.")
		return false
	if not await ensure_ready():
		join_result.emit(false, last_error)
		return false
	_reset_session()

	if loopback or clean.begins_with("127.0.0.1"):
		var port := LOOPBACK_PORT
		if clean.contains(":"):
			port = clean.get_slice(":", 1).to_int()
			if port <= 0:
				port = LOOPBACK_PORT
		_enet = ENetConnection.new()
		_enet.create_host()
		if my_id == "":
			my_id = "guest"
		_enet_peer = _enet.connect_to_host("127.0.0.1", port, 1)
		if _enet_peer == null:
			join_result.emit(false, "Не удалось подключиться к %s." % clean)
			return false
		state = S.JOINING
		_handshake_cd = 0.0
		session_state_changed.emit()
		_log("Подключение к %s..." % clean)
		return true

	clean = clean.to_upper()
	var lobby: HLobby = null
	if clean.length() == 32 and clean.is_valid_hex_number():
		lobby = await HLobbies.join_by_id_async(clean)
		await main_tick
	else:
		# Короткий код ищем в публичном атрибуте лобби. Поиск EOS может
		# отставать на пару секунд после создания сеанса.
		for _attempt in 16:
			var found = await HLobbies.search_by_attribute_async({
				"key": CODE_ATTR,
				"value": clean,
			})
			await main_tick
			if found != null and found.size() > 0:
				lobby = await HLobbies.join_async(found[0])
				await main_tick
				if lobby != null and lobby.is_valid():
					break
			await get_tree().create_timer(0.35).timeout
	if lobby == null or not lobby.is_valid():
		join_result.emit(false, "EOS: лобби с кодом %s не найдено. Проверьте код и что хост запустил сеанс." % clean)
		state = S.ERROR
		session_state_changed.emit()
		return false
	_lobby = lobby
	_lobby.kicked_from_lobby.connect(_on_lobby_kicked)
	_lobby.lobby_updated.connect(_on_lobby_updated)
	my_id = HAuth.product_user_id
	lobby_code = clean
	var host_version := ""
	var attr: Variant = _lobby.get_attribute(VERSION_ATTR)
	if typeof(attr) == TYPE_DICTIONARY and not (attr as Dictionary).is_empty():
		host_version = str((attr as Dictionary).get("value", ""))
	var my_version := _game_version()
	if host_version == "":
		last_error = "Хост не сообщил версию P2P. Похоже, у хоста старая сборка. Обновите игру у обоих игроков."
		join_result.emit(false, last_error)
		state = S.ERROR
		session_state_changed.emit()
		_log(last_error)
		_lobby.leave_async()
		_lobby = null
		return false
	if host_version != my_version:
		last_error = "Версии не совпадают: хост %s, гость %s. Обновите игру у обоих игроков." % [
			host_version, my_version]
		join_result.emit(false, last_error)
		state = S.ERROR
		session_state_changed.emit()
		_log(last_error)
		_lobby.leave_async()
		_lobby = null
		return false
	var p2p_attr: Variant = _lobby.get_attribute(P2P_ATTR)
	if typeof(p2p_attr) != TYPE_DICTIONARY or str((p2p_attr as Dictionary).get("value", "")) != "1":
		last_error = "Хост ещё не открыл EOS P2P-канал. Подождите пару секунд и попробуйте снова."
		join_result.emit(false, last_error)
		state = S.ERROR
		session_state_changed.emit()
		_log(last_error)
		_lobby.leave_async()
		_lobby = null
		return false
	var host_id := str(_lobby.owner_product_user_id)
	if host_id == "":
		for m in _lobby.members:
			if str(m.product_user_id) != my_id:
				host_id = str(m.product_user_id)
				break
	_p2p_host_id = host_id
	_p2p_attempt = 0
	state = S.JOINING
	session_state_changed.emit()
	if OS.has_environment("SZ_COOP_FORCE_TUNNEL"):
		_activate_tunnel("принудительный тест")
	else:
		if not _start_p2p_client(host_id):
			join_result.emit(false, "EOS P2P: не удалось подключиться к хосту.")
			state = S.ERROR
			session_state_changed.emit()
			return false
	_log("Подключено к лобби. Устанавливаю EOS P2P-канал...")
	_handshake_cd = 0.0
	return true


func _send_hello() -> void:
	send({"t": "hello", "name": my_name, "id": my_id})


func _force_p2p_relay() -> void:
	if _p2p_relay_forced:
		return
	_p2p_relay_forced = true
	var res := EOS.P2P.P2PInterface.set_relay_control(EOS.P2P.RelayControl.ForceRelays)
	_log("EOS P2P: пробую relay-серверы (%s)..." % EOS.result_str(res))


## Резервный EOS-канал через атрибуты лобби. Медленный (~1 обновление/с),
## но работает там, где P2P/TURN заблокированы, и не требует IP-адресов.
func _activate_tunnel(reason: String) -> void:
	if _tunnel_active or _lobby == null or not _lobby.is_valid():
		return
	_tunnel_active = true
	_p2p_wait = 0.0
	_p2p_warned = false
	if _p2p_peer != null:
		_p2p_peer.close()
		_p2p_peer = null
	_p2p_connected = false
	_tunnel_msgs.clear()
	_tunnel_next = 0.0
	_tunnel_seq = 0
	_tunnel_last_seq = 0
	_log("EOS P2P недоступен (%s). Включён резервный EOS-канал через лобби; он медленнее." % reason)
	if state == S.JOINING:
		_send_hello()


func _tunnel_peer_id() -> String:
	if _lobby == null or not _lobby.is_valid():
		return ""
	for m in _lobby.members:
		if str(m.product_user_id) != my_id:
			return str(m.product_user_id)
	return ""


func _tunnel_key(msg: Dictionary) -> String:
	match str(msg.get("t", "")):
		"tp":
			return "tp"
		"state":
			return "state"
		"scene":
			return "scene"
		"bag":
			return "bag"
		"exp_time":
			return "exp_time"
		"exp_enemy_state":
			return "exp_enemy_state:%s" % str(msg.get("id", ""))
		_:
			return ""


func _tunnel_enqueue(msg: Dictionary) -> void:
	var key := _tunnel_key(msg)
	if key != "":
		for i in range(_tunnel_msgs.size() - 1, -1, -1):
			if _tunnel_key(_tunnel_msgs[i]) == key:
				_tunnel_msgs.remove_at(i)
				break
	_tunnel_msgs.append(msg)
	while _tunnel_msgs.size() > 64:
		_tunnel_msgs.pop_front()


func _tunnel_flush() -> void:
	if not _tunnel_active or _tunnel_updating or _lobby == null or not _lobby.is_valid():
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < _tunnel_next:
		return
	if _tunnel_msgs.is_empty():
		return
	_tunnel_next = now + TUNNEL_INTERVAL
	var payload := JSON.stringify({"seq": _tunnel_seq + 1, "msgs": _tunnel_msgs})
	_tunnel_seq += 1
	_tunnel_msgs.clear()
	var total := maxi(1, ceili(payload.length() / float(TUNNEL_CHUNK)))
	for i in total:
		var start := i * TUNNEL_CHUNK
		var part := payload.substr(start, TUNNEL_CHUNK)
		_lobby.add_current_member_attribute("%s%d" % [TUNNEL_PREFIX, i], part,
			EOS.Lobby.LobbyAttributeVisibility.Public)
	_lobby.add_current_member_attribute(TUNNEL_PREFIX + "M",
		"%d|%d" % [_tunnel_seq, total], EOS.Lobby.LobbyAttributeVisibility.Public)
	_tunnel_updating = true
	var ok: bool = await _lobby.update_async()
	_tunnel_updating = false
	if not ok:
		_log("EOS-лобби-канал: не удалось отправить пакет.")


func _tunnel_receive() -> void:
	if not _tunnel_active or _lobby == null or not _lobby.is_valid():
		return
	var peer := _tunnel_peer_id()
	if peer == "":
		return
	var member = _lobby.get_member_by_product_user_id(peer)
	if member == null:
		return
	var manifest := ""
	for attr in member.attributes:
		if str(attr.get("key", "")) == TUNNEL_PREFIX + "M":
			manifest = str(attr.get("value", ""))
			break
	if manifest == "":
		return
	var bits := manifest.split("|")
	if bits.size() != 2:
		return
	var seq := int(bits[0])
	var total := int(bits[1])
	if seq <= _tunnel_last_seq or total <= 0 or total > 64:
		return
	var payload := ""
	for i in total:
		var want := "%s%d" % [TUNNEL_PREFIX, i]
		var found := ""
		for attr in member.attributes:
			if str(attr.get("key", "")) == want:
				found = str(attr.get("value", ""))
				break
		if found == "":
			return
		payload += found
	var data = JSON.parse_string(payload)
	if typeof(data) != TYPE_DICTIONARY:
		return
	_tunnel_last_seq = seq
	for m in data.get("msgs", []):
		if typeof(m) == TYPE_DICTIONARY:
			_route(m)


func _start_p2p_host() -> bool:
	_p2p_peer = EOSGMultiplayerPeer.new()
	_p2p_peer.set_is_polling(false)
	_p2p_peer.set_auto_accept_connection_requests(true)
	_p2p_peer.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	_p2p_peer.peer_connected.connect(_on_p2p_peer_connected)
	_p2p_peer.peer_disconnected.connect(_on_p2p_peer_disconnected)
	var err: int = _p2p_peer.create_server(P2P_SOCKET)
	if err != OK:
		_log("EOS P2P: create_server error %d" % err)
		_p2p_peer = null
		return false
	_p2p_peer.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	_log("EOS P2P: сервер открыт (mode=%d)." % int(_p2p_peer.get_transfer_mode()))
	return true


func _start_p2p_client(host_id: String) -> bool:
	if host_id.strip_edges() == "":
		_log("EOS P2P: не известен Product User ID хоста.")
		return false
	if _p2p_peer != null:
		if _p2p_peer.peer_connected.is_connected(_on_p2p_peer_connected):
			_p2p_peer.peer_connected.disconnect(_on_p2p_peer_connected)
		if _p2p_peer.peer_disconnected.is_connected(_on_p2p_peer_disconnected):
			_p2p_peer.peer_disconnected.disconnect(_on_p2p_peer_disconnected)
		_p2p_peer.close()
		_p2p_peer = null
	_p2p_connected = false
	_p2p_wait = 0.0
	_p2p_warned = false
	_p2p_host_id = host_id
	_p2p_peer = EOSGMultiplayerPeer.new()
	_p2p_peer.set_is_polling(false)
	_p2p_peer.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	_p2p_peer.peer_connected.connect(_on_p2p_peer_connected)
	_p2p_peer.peer_disconnected.connect(_on_p2p_peer_disconnected)
	var err: int = _p2p_peer.create_client(P2P_SOCKET, host_id)
	if err != OK:
		_log("EOS P2P: create_client error %d" % err)
		_p2p_peer = null
		return false
	_p2p_peer.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	_log("EOS P2P: клиент подключается к %s (mode=%d)..." % [
		host_id, int(_p2p_peer.get_transfer_mode())])
	return true


func _on_p2p_peer_connected(peer_id: int) -> void:
	_p2p_connected = true
	_p2p_wait = 0.0
	_p2p_warned = false
	_log("EOS P2P: соединение установлено (peer %d)." % peer_id)
	_flush_p2p_queue()
	if state == S.JOINING:
		_send_hello()


func _on_p2p_peer_disconnected(peer_id: int) -> void:
	_log("EOS P2P: peer %d отключился." % peer_id)
	_p2p_connected = false
	if state == S.CONNECTED:
		var was := is_session_connected()
		_reset_session()
		state = S.OFF
		session_state_changed.emit()
		if was:
			peer_left.emit("Напарник отключился.")


func _poll_p2p() -> void:
	if _p2p_peer == null:
		return
	var peer = _p2p_peer
	peer.poll()
	var count: int = peer.get_available_packet_count()
	while count > 0 and _p2p_peer == peer:
		var packet: PackedByteArray = peer.get_packet()
		if packet.size() > 0 and packet[0] == 1:
			_handle_chunk(packet)
		else:
			_deliver(packet)
		count -= 1
	if _p2p_peer != peer:
		return
	if not _p2p_connected \
			and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and state == S.JOINING:
		_p2p_connected = true
		_flush_p2p_queue()
		_send_hello()


func shutdown() -> void:
	# EOS SDK держит собственные потоки, поэтому без shutdown процесс
	# остаётся в памяти после закрытия окна. `release()` роняет процесс,
	# а `PlatformInterface.shutdown()` завершает платформу штатно.
	leave_session("")
	if not _platform_ready:
		return
	await get_tree().create_timer(0.45).timeout
	if _platform_ready:
		var res: int = int(EOS.Platform.PlatformInterface.shutdown())
		_platform_ready = false
		state = S.OFF
		session_state_changed.emit()
		if res != 0:
			print("EOSNET: platform shutdown result=%d" % res)


func leave_session(reason := "") -> void:
	if state == S.OFF:
		return
	var was_connected := is_session_connected()
	if was_connected:
		send({"t": "bye", "reason": reason})
	_reset_session()
	state = S.OFF
	session_state_changed.emit()
	if was_connected:
		peer_left.emit(reason)


func _reset_session() -> void:
	_chunks.clear()
	_p2p_queue.clear()
	_p2p_queue_bytes = 0
	_p2p_queue_logged = false
	if _p2p_peer != null:
		_p2p_peer.close()
		_p2p_peer = null
	_p2p_connected = false
	_p2p_wait = 0.0
	_p2p_warned = false
	_p2p_host_id = ""
	_p2p_attempt = 0
	_p2p_relay_forced = false
	peer_name = ""
	peer_id = ""
	lobby_code = ""
	friend_code = ""
	_enet_peer = null
	if _enet != null:
		_enet = null
	if _lobby != null:
		if _lobby.kicked_from_lobby.is_connected(_on_lobby_kicked):
			_lobby.kicked_from_lobby.disconnect(_on_lobby_kicked)
		if _lobby.lobby_updated.is_connected(_on_lobby_updated):
			_lobby.lobby_updated.disconnect(_on_lobby_updated)
		if _lobby.is_valid():
			if _lobby.is_owner():
				var opts := EOS.Lobby.DestroyLobbyOptions.new()
				opts.lobby_id = _lobby.lobby_id
				EOS.Lobby.LobbyInterface.destroy_lobby(opts)
			else:
				# Гость обязан выйти из лобби, иначе в комнате остаётся
				# призрак и повторный вход может не пустить.
				_lobby.leave_async()
		_lobby = null


# ---------------------------------------------------------------------------
# Отправка
# ---------------------------------------------------------------------------
## Один словарь-сообщение. P2P-канал надёжный.
func send(msg: Dictionary) -> void:
	if not is_session_connected() and state != S.HOSTING and state != S.JOINING:
		return
	if _tunnel_active:
		_tunnel_enqueue(msg)
		return
	var bytes := JSON.stringify(msg).to_utf8_buffer()
	_send_raw(bytes)


func _send_raw(bytes: PackedByteArray) -> void:
	if loopback or _lobby == null:
		if _enet_peer != null:
			# В Godot 4 ENetPacketPeer.put_packet принимает только пакет:
			# канал и надёжность задаются самим peer/соединением.
			_enet_peer.put_packet(bytes)
		return
	if bytes.size() <= P2P_CHUNK:
		_p2p_send(bytes)
		return
	# Куски для больших сообщений: [byte 1][u32 id][u32 part][u32 total][data]
	var id := randi()
	var total := ceili(bytes.size() / float(P2P_CHUNK))
	for i in total:
		var buf := StreamPeerBuffer.new()
		buf.put_u8(1)
		buf.put_u32(id)
		buf.put_u32(i)
		buf.put_u32(total)
		buf.put_data(bytes.slice(i * P2P_CHUNK, mini(bytes.size(), (i + 1) * P2P_CHUNK)))
		_p2p_send(buf.data_array)


func _p2p_send(bytes: PackedByteArray) -> void:
	if _p2p_peer == null:
		return
	if _p2p_connected \
			and _p2p_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		if _p2p_peer.get_active_mode() == EOS.P2P.Mode.Server:
			_p2p_peer.set_target_peer(0)
		else:
			_p2p_peer.set_target_peer(1)
		if _p2p_peer.put_packet(bytes) == OK:
			return
	# Канал P2P ещё поднимается. Не теряем hello/welcome и первый снимок:
	# держим пакеты в очереди и отправим, когда соединение откроется.
	if _p2p_queue_bytes == 0:
		_p2p_queue_logged = false
	if _p2p_queue_bytes + bytes.size() > 8_000_000:
		_p2p_queue.clear()
		_p2p_queue_bytes = 0
		_log("EOS P2P: очередь переполнена, ждём канал.")
	_p2p_queue.append(bytes)
	_p2p_queue_bytes += bytes.size()
	if not _p2p_queue_logged:
		_p2p_queue_logged = true
		_log("EOS P2P: канал ещё не готов, сообщения ждут.")


func _flush_p2p_queue() -> void:
	if _p2p_queue.is_empty() or _p2p_peer == null or not _p2p_connected:
		return
	while not _p2p_queue.is_empty():
		var bytes: PackedByteArray = _p2p_queue[0]
		if _p2p_peer.get_active_mode() == EOS.P2P.Mode.Server:
			_p2p_peer.set_target_peer(0)
		else:
			_p2p_peer.set_target_peer(1)
		if _p2p_peer.put_packet(bytes) != OK:
			return
		_p2p_queue.pop_front()
		_p2p_queue_bytes = maxi(0, _p2p_queue_bytes - bytes.size())
	if _p2p_queue_bytes == 0:
		_p2p_queue_logged = false
		_log("EOS P2P: канал готов, очередь отправлена.")


# ---------------------------------------------------------------------------
# Приём
# ---------------------------------------------------------------------------
func _handle_chunk(bytes: PackedByteArray) -> void:
	if bytes.size() <= 13:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = bytes
	buf.seek(1)
	var id := buf.get_u32()
	var part := buf.get_u32()
	var total := buf.get_u32()
	if total <= 0 or total > 4096 or part >= total:
		return
	var payload: PackedByteArray = bytes.slice(13)
	if not _chunks.has(id):
		_chunks[id] = {"total": total, "parts": {}, "got": 0, "t": Time.get_ticks_msec()}
	var c: Dictionary = _chunks[id]
	if typeof(c["parts"]) != TYPE_DICTIONARY:
		return
	if not (c["parts"] as Dictionary).has(part):
		(c["parts"] as Dictionary)[part] = payload
		c["got"] = int(c["got"]) + 1
	if int(c["got"]) >= int(c["total"]):
		var full := PackedByteArray()
		for i in int(c["total"]):
			full.append_array((c["parts"] as Dictionary)[i])
		_chunks.erase(id)
		_deliver(full)


func _deliver(bytes: PackedByteArray) -> void:
	var text := bytes.get_string_from_utf8()
	var msg = JSON.parse_string(text)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	_route(msg)


func _route(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"hello":
			# Гость представился. Хост отвечает и открывает сеанс.
			peer_id = str(msg.get("id", ""))
			peer_name = str(msg.get("name", "Напарник"))
			if state == S.HOSTING:
				state = S.CONNECTED
				send({"t": "welcome", "name": my_name})
				session_state_changed.emit()
				peer_joined.emit(peer_name)
			elif state == S.CONNECTED:
				# Повторный hello: первый welcome мог потеряться в P2P.
				send({"t": "welcome", "name": my_name})
			join_result.emit(true, "")
		"welcome":
			peer_name = str(msg.get("name", "Хозяин"))
			if state == S.JOINING or state == S.HOSTING:
				state = S.CONNECTED
				session_state_changed.emit()
				peer_joined.emit(peer_name)
		"bye":
			var why := str(msg.get("reason", "Напарник покинул сеанс."))
			var was := is_session_connected()
			_reset_session()
			state = S.OFF
			session_state_changed.emit()
			if was:
				peer_left.emit(why)
		_:
			message_received.emit(msg)


# ---------------------------------------------------------------------------
# Loopback ENet (только тесты)
# ---------------------------------------------------------------------------
func _on_platform_log(msg: EOS.Logging.LogMessage) -> void:
	# Оставляем последнюю ошибку SDK, чтобы окно кооператива объясняло
	# причину, а не только «проверьте ключи».
	if OS.has_environment("SZ_COOP_DEBUG"):
		print("[EOSLOG] %s: %s" % [str(msg.category), str(msg.message)])
	if int(msg.level) <= int(EOS.Logging.LogLevel.Error):
		last_eos_log = "%s: %s" % [str(msg.category), str(msg.message)]


func _process(delta: float) -> void:
	# Всегда главный поток. Корутины EOS ждут этот сигнал, чтобы не трогать
	# SceneTree и сигналы из сетевого потока SDK.
	main_tick.emit()
	if not loopback:
		_poll_p2p()
		_flush_p2p_queue()
		_tunnel_flush()
		if not _p2p_connected and _p2p_peer != null:
			var waiting := state == S.JOINING \
				or (state == S.HOSTING and _lobby != null and _lobby.is_valid() \
					and _lobby.members.size() >= 2)
			if waiting:
				_p2p_wait += delta
				# Гостю даём несколько попыток: ICE иногда не поднимается с
				# первого раза, особенно после смены сети.
				if state == S.JOINING and _p2p_attempt < 2 and _p2p_wait >= 8.0:
					_p2p_attempt += 1
					_p2p_wait = 0.0
					_force_p2p_relay()
					_log("EOS P2P: повторная попытка %d/3..." % (_p2p_attempt + 1))
					_start_p2p_client(_p2p_host_id)
				elif state == S.HOSTING and _p2p_wait >= 8.0:
					_force_p2p_relay()
				if _p2p_wait >= 12.0 and not _tunnel_active:
					_activate_tunnel("P2P не ответил")
				elif _p2p_wait >= 20.0 and not _p2p_warned and not _tunnel_active:
					_p2p_warned = true
					last_error = "EOS P2P не установил канал за 20 секунд. " \
						+ "Проверьте сеть и пересоздайте сеанс."
					_log(last_error)
			else:
				_p2p_wait = 0.0
	# Пока гость не получил welcome, повторяем hello: первый пакет мог уйти
	# раньше, чем P2P-канал успел открыться.
	if state == S.JOINING:
		_handshake_cd -= delta
		if _handshake_cd <= 0.0:
			_handshake_cd = HANDSHAKE_RETRY
			if loopback or _p2p_connected:
				_send_hello()
	if _enet == null:
		return
	var host := _enet
	# В Godot 4 service() отдаёт ОДНО событие из четырёх полей, а не список.
	# Выгребаем очередь до EVENT_NONE.
	for _i in 64:
		var ev: Array = host.service(0)
		if ev.is_empty():
			break
		var kind: int = int(ev[0])
		if kind == ENetConnection.EVENT_NONE:
			break
		match kind:
			ENetConnection.EVENT_CONNECT:
				_enet_peer = ev[1]
				if state == S.JOINING:
					if my_id == "":
						my_id = "guest"
					_send_hello()
			ENetConnection.EVENT_DISCONNECT:
				var why := "Напарник отключился."
				if _enet_peer == ev[1] or ev[1] == null:
					_enet_peer = null
					var was := is_session_connected()
					_reset_session()
					state = S.OFF
					session_state_changed.emit()
					if was:
						peer_left.emit(why)
					break
			ENetConnection.EVENT_RECEIVE:
				var packet_peer: ENetPacketPeer = ev[1]
				_enet_peer = packet_peer
				var packet: PackedByteArray = packet_peer.get_packet()
				_deliver(packet)
		if _enet == null:
			break


# ---------------------------------------------------------------------------
# EOS-события лобби
# ---------------------------------------------------------------------------
func _on_lobby_updated() -> void:
	_tunnel_receive()
	if _lobby != null and state == S.HOSTING:
		# Гость мог войти в лобби раньше, чем прислал hello: ждём hello.
		if _lobby.members.size() >= 2:
			for m in _lobby.members:
				if m.product_user_id != my_id:
					peer_id = m.product_user_id


func _on_lobby_kicked() -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		call_deferred("_on_lobby_kicked")
		return
	var was := is_session_connected()
	_reset_session()
	state = S.OFF
	session_state_changed.emit()
	if was:
		peer_left.emit("Сеанс закрыт хозяином.")


func _log(text: String) -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		call_deferred("_log", text)
		return
	print("EOSNET: ", text)
	net_log.emit(text)
