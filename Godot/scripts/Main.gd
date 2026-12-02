extends Node
## Точка входа и навигация между экранами. Единственное место, которое знает,
## как собраны сцены вместе.

const MENU := preload("res://scenes/ui/MainMenu.tscn")
const BUNKER := preload("res://scenes/bunker/Bunker.tscn")
const TRANSIT := preload("res://scenes/train/TrainTransit.tscn")
const TRAIN_INTERIOR := preload("res://scenes/train/TrainInterior.tscn")
const CITY := preload("res://scenes/city/CityHub.tscn")
const CITY_INTERIOR := preload("res://scenes/city/CityInterior.tscn")
const EXPEDITION := preload("res://scenes/expedition/Expedition.tscn")
const AVATAR := preload("res://scripts/coop/CoopAvatar.gd")
const EOSNET_SCRIPT := preload("res://autoload/EOSNet.gd")

var current: Node = null
var fade: ColorRect
var fade_layer: CanvasLayer
var _route := {}
var _pending_task := ""
var _location_id := ""
var _critic_rows: Array[Dictionary] = []
var _remote_avatar = null
var _net_layer: CanvasLayer
var _net_panel: PanelContainer
var _net_title: Label
var _net_detail: Label
var _net_hide_cd := 0.0
var _net_tween: Tween
var _quitting := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Закрытие окна должно успеть сохранить игру и погасить EOS.
	get_tree().auto_accept_quit = false
	_build_fade()
	_build_fps_overlay()
	_build_net_overlay()
	GameState.is_running = false
	_build_fps_overlay()
	# Кооператив: гость повторяет сцены хоста, оба рисуют силуэт напарника.
	Coop.scene_from_host.connect(_on_remote_scene)
	Coop.travel_requested.connect(_on_guest_travel_request)
	Coop.city_enter_requested.connect(_on_guest_city_enter)
	Coop.city_exit_requested.connect(_on_guest_city_exit)
	Coop.city_train_requested.connect(_on_guest_city_train)
	Coop.city_open_requested.connect(_on_guest_city_open)
	Coop.board_train_requested.connect(_on_guest_board_train)
	Coop.train_exit_requested.connect(_on_guest_train_exit)
	Coop.peer_transform.connect(_on_peer_transform)
	Coop.peer_state_changed.connect(_on_coop_peer_state)
	Coop.guest_scene_requested.connect(_on_guest_scene_request)
	Coop.scene_ready_from_guest.connect(_on_guest_scene_ready)
	Coop.peer_absent.connect(_on_peer_absent)
	Coop.session_ended.connect(_on_session_ended)
	Coop.host_died.connect(_on_host_died)
	EOSNet.peer_joined.connect(_on_coop_peer_joined)
	var args := OS.get_cmdline_user_args()
	if args.has("--eos-test"):
		_run_eos_test()
		return
	if args.has("--eos-rehost-test"):
		_run_eos_rehost_test()
		return
	if args.has("--inventory-test"):
		_run_inventory_test()
		return
	if args.has("--train-test"):
		_run_train_test()
		return
	if args.has("--coop-live-test"):
		_run_coop_live_test()
		return
	if args.has("--coop-host-hold"):
		_run_coop_host_hold()
		return
	if args.has("--coop-guest-live"):
		_run_coop_guest_live(args)
		return
	if args.has("--coop-auto-host"):
		_run_coop_auto_host(args)
		return
	if args.has("--coop-auto-guest"):
		_run_coop_auto_guest(args)
		return
	if args.has("--coop-test"):
		_run_coop_test()
		return
	if args.has("--direct-test"):
		_run_direct_test()
		return
	if args.has("--test"):
		_run_smoke_test()
		return
	if args.has("--expedition-test"):
		_run_expedition_test()
		return
	if args.has("--loop-test"):
		_run_loop_test()
		return
	if args.has("--rig-test"):
		_run_rig_test()
		return
	if args.has("--npc-test"):
		_run_npc_test()
		return
	if args.has("--bunker-test"):
		_run_bunker_test()
		return
	if args.has("--settings-test"):
		_run_settings_test()
		return
	if args.has("--critic-test"):
		_run_critic_test()
		return
	if args.has("--shots"):
		_run_shots()
		return
	if args.has("--train"):
		GameState.start_new_game()
		goto_train()
		return
	if args.has("--city"):
		GameState.start_new_game()
		goto_city()
		return
	if args.has("--city-test"):
		_run_city_test()
		return
	if args.has("--city-shot"):
		_run_city_shot()
		return
	if args.has("--coop-shot"):
		_run_coop_shot()
		return
	if args.has("--bunker") or args.has("--transit") or args.has("--expedition"):
		GameState.start_new_game()
		if args.has("--expedition"):
			_location_id = "sorting_hill" if (not args.has("--rift")) else "rift_edge"
			_route = DataDB.LOCATIONS[_location_id]
			var ex := _switch(EXPEDITION)
			ex.setup(_location_id, _route, "")
			if args.has("--raid"):
				ex._spawn_timer = 9999.0
				ex._spawn_raiders()
				# Для отладочного кадра ставим рейдеров в поле зрения
				var i := 0
				for r in ex._raiders:
					if is_instance_valid(r):
						r.global_position = ex.player.global_position + Vector3(-4.0 + i * 7.0, 0.4, 17.0 + i * 4.0)
						r.set_physics_process(false)
					i += 1
		else:
			goto_bunker()
			if args.has("--transit"):
				await get_tree().create_timer(0.4).timeout
				_on_travel("sorting_hill", "")
		return
	goto_menu()


## Живая проверка ключей EOS: инициализация платформы и анонимный вход.
## Секреты в лог не попадают.
func _run_eos_test() -> void:
	var ok: bool = await EOSNet.ensure_ready()
	if ok:
		print("EOS TEST: PASS user=%s" % _mask_id(EOSNet.my_id))
	else:
		print("EOS TEST: FAIL state=%d error=%s" % [int(EOSNet.state), EOSNet.last_error])
	EOSNet.leave_session("Тест завершён.")
	await EOSNet.shutdown()
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if ok else 1)


## Проверка повторного создания сеанса после выхода: EOS-платформа должна
## переиспользоваться, а не инициализироваться заново с пустыми полями.
func _run_eos_rehost_test() -> void:
	var ready: bool = await EOSNet.ensure_ready()
	var first := false
	var second := false
	if ready:
		first = await EOSNet.host_session("Rehost-1")
		print("EOS REHOST: first=%s code=%s state=%d" % [
			str(first), EOSNet.lobby_code, int(EOSNet.state)])
		EOSNet.leave_session("rehost test")
		await get_tree().create_timer(0.6).timeout
		second = await EOSNet.host_session("Rehost-2")
		print("EOS REHOST: second=%s code=%s state=%d error=%s" % [
			str(second), EOSNet.lobby_code, int(EOSNet.state), EOSNet.last_error])
		EOSNet.leave_session("rehost test done")
	await EOSNet.shutdown()
	print("EOS REHOST TEST: ", "PASS" if ready and first and second else "FAIL")
	get_tree().quit(0 if ready and first and second else 1)


func _mask_id(value: String) -> String:
	if value.length() <= 8:
		return "***"
	return value.substr(0, 4) + "..." + value.substr(value.length() - 4)


## Проверка транспорта кооператива без Epic-ключей: два EOSNet-узла на
## loopback-ENet проходят рукопожатие и обмениваются сообщениями.
var _inv_checks := 0
var _inv_failures := 0


func _inv_check(ok: bool, label: String) -> void:
	_inv_checks += 1
	if not ok:
		_inv_failures += 1
		print("INVENTORY FAIL: ", label)


func _run_coop_shot() -> void:
	var dir := OS.get_environment("SZ_SHOTS")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1600, 900))
		DisplayServer.window_set_position(Vector2i(0, 0))
	GameState.start_new_game()
	goto_menu()
	await get_tree().create_timer(0.7).timeout
	if current != null and current.has_method("_open_coop"):
		current.call("_open_coop")
		await get_tree().create_timer(1.0).timeout
		await _shot(dir, "coop_preview")
	print("COOP SHOTS: %s" % dir)
	get_tree().quit(0)


func _run_city_shot() -> void:
	var dir := OS.get_environment("SZ_SHOTS")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1600, 900))
		DisplayServer.window_set_position(Vector2i(0, 0))
	GameState.start_new_game()
	goto_city()
	await get_tree().create_timer(1.0).timeout
	await _shot(dir, "city_preview")
	var door := _critic_interactable("enter_warehouse")
	if door != null and current != null:
		door.interact(current.get("player"))
		await get_tree().create_timer(0.8).timeout
		await _shot(dir, "city_warehouse_preview")
	print("CITY SHOTS: %s" % dir)
	get_tree().quit(0)


func _run_city_test() -> void:
	var checks := 0
	var fails := 0
	GameState.start_new_game()
	goto_city()
	await get_tree().create_timer(0.7).timeout
	if current == null or current.scene_file_path.find("CityHub") < 0:
		print("CITY TEST: FAIL city scene")
		get_tree().quit(1)
		return
	checks += 1
	var door := _critic_interactable("enter_warehouse")
	if door == null:
		fails += 1
		print("CITY TEST FAIL: warehouse door")
	else:
		door.interact(current.get("player"))
		await get_tree().create_timer(0.7).timeout
		if current == null or current.scene_file_path.find("CityInterior") < 0:
			fails += 1
			print("CITY TEST FAIL: interior")
		else:
			checks += 1
			var loot := _critic_interactable("loot")
			if loot == null:
				fails += 1
				print("CITY TEST FAIL: loot")
			else:
				loot.interact(current.get("player"))
				await get_tree().process_frame
				if int(current.get("_searched")) < 1:
					fails += 1
					print("CITY TEST FAIL: search")
				else:
					checks += 1
			current.emit_signal("exit_requested")
			await get_tree().create_timer(0.6).timeout
			if current == null or current.scene_file_path.find("CityHub") < 0:
				fails += 1
				print("CITY TEST FAIL: back to city")
			else:
				checks += 1
	for kind in ["gas", "bank", "police", "shop", "flat"]:
		_goto_city_interior(kind)
		await get_tree().create_timer(0.4).timeout
		if current == null or current.scene_file_path.find("CityInterior") < 0 \
				or str(current.get("kind")) != kind:
			fails += 1
			print("CITY TEST FAIL: interior " + kind)
		else:
			checks += 1
		if current != null:
			current.emit_signal("exit_requested")
		await get_tree().create_timer(0.35).timeout
	if current != null:
		current.emit_signal("station_requested")
	await get_tree().create_timer(0.5).timeout
	if current == null or current.scene_file_path.find("TrainInterior") < 0:
		fails += 1
		print("CITY TEST FAIL: station to train")
	else:
		checks += 1
	print("CITY TEST: %s checks=%d failed=%d" % [
		"PASS" if fails == 0 else "FAIL", checks, fails])
	get_tree().quit(0 if fails == 0 else 1)


func _run_inventory_test() -> void:
	_inv_checks = 0
	_inv_failures = 0

	GameState.start_new_game()
	_inv_check(ItemDB.has_item("medkit"), "item db loads")
	_inv_check(GameState.stash.has("medkit"), "starter stash")
	GameState.player_state["health"] = 50.0
	var took := GameState.move_to_carry("medkit", 1)
	_inv_check(took == 1, "move medkit to bag")
	_inv_check(GameState.carried_weight() > 0.0, "bag weight")
	_inv_check(GameState.use_item("medkit", true), "use medkit")
	_inv_check(GameState.player_health() >= 89.0, "medkit heals")

	GameState.start_new_game()
	var food_before := float(GameState.resources.get("food", 0.0))
	_inv_check(GameState.plant_plot(0), "plant plot")
	GameState.advance_hours(GameState.FARM_GROW_HOURS)
	_inv_check(str(GameState.farm_plot(0).get("state", "")) == "ready", "crop ready")
	_inv_check(GameState.harvest_plot(0), "harvest")
	_inv_check(float(GameState.resources.get("food", 0.0)) > food_before, "food gained")

	GameState.start_new_game()
	_inv_check(GameState.start_chem_batch(), "chem start")
	GameState.advance_hours(GameState.CHEM_BATCH_HOURS)
	_inv_check(bool(GameState.farm.get("chem_ready", false)), "chem ready")
	_inv_check(GameState.collect_chem_batch(), "chem collect")
	_inv_check(GameState.item_count("stimulant", "stash") == 1, "stimulant stored")
	_inv_check(GameState.sell_stimulant(), "chem sell")

	GameState.start_new_game()
	var hunger_before := float(GameState.pet.get("hunger", 0.0))
	_inv_check(GameState.feed_pet(), "feed pet")
	_inv_check(float(GameState.pet.get("hunger", 100.0)) < hunger_before, "pet hunger down")
	GameState.advance_hours(4)
	_inv_check(["clear", "overcast", "rain", "storm", "fog", "snow"].has(GameState.weather),
		"weather valid")

	GameState.start_new_game()
	var menu = load("res://scenes/ui/InventoryMenu.gd").new()
	menu.mode = "bunker"
	add_child(menu)
	await get_tree().process_frame
	_inv_check(menu._tabs != null and menu._tabs.get_tab_count() == 3, "inventory tabs")
	menu.queue_free()

	print("INVENTORY TEST: %s checks=%d failed=%d" % [
		"PASS" if _inv_failures == 0 else "FAIL", _inv_checks, _inv_failures])
	get_tree().quit(0 if _inv_failures == 0 else 1)


func _run_coop_live_test() -> void:
	GameState.start_new_game()
	var ok: bool = await Coop.host_start()
	if ok and EOSNet.lobby_code != "":
		print("COOP LIVE TEST: PASS code=%s" % EOSNet.lobby_code)
	else:
		print("COOP LIVE TEST: FAIL state=%d error=%s" % [int(EOSNet.state), EOSNet.last_error])
	Coop.end_session("test")
	await EOSNet.shutdown()
	get_tree().quit(0 if ok else 1)


## Хост для проверки настоящего EOS-подключения двумя процессами.
## Код лобби пишется в файл из SZ_COOP_CODE_PATH и живёт до подключения гостя.
func _run_coop_host_hold() -> void:
	GameState.start_new_game()
	var ok: bool = await Coop.host_start()
	var path := OS.get_environment("SZ_COOP_CODE_PATH")
	if path == "":
		path = OS.get_environment("TEMP").path_join("sz_coop_code.txt")
	if ok:
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(EOSNet.lobby_code)
			f.close()
		print("COOP HOST: code=%s file=%s" % [EOSNet.lobby_code, path])
	else:
		print("COOP HOST: FAIL state=%d error=%s" % [int(EOSNet.state), EOSNet.last_error])
		await EOSNet.shutdown()
		get_tree().quit(1)
		return
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		if EOSNet.is_session_connected():
			print("COOP HOST: CONNECTED peer=%s" % EOSNet.peer_name)
			Coop.end_session("test")
			await EOSNet.shutdown()
			get_tree().quit(0)
			return
		await get_tree().create_timer(0.25).timeout
	print("COOP HOST: TIMEOUT")
	Coop.end_session("test")
	await EOSNet.shutdown()
	get_tree().quit(1)


## Гость читает код из SZ_COOP_CODE_PATH и проверяет RTC-подключение.
func _run_coop_guest_live(args: PackedStringArray) -> void:
	var path := OS.get_environment("SZ_COOP_CODE_PATH")
	if path == "":
		path = OS.get_environment("TEMP").path_join("sz_coop_code.txt")
	var code := ""
	var deadline_file := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline_file and code == "":
		if FileAccess.file_exists(path):
			code = FileAccess.get_file_as_string(path).strip_edges()
		if code == "":
			await get_tree().create_timer(0.25).timeout
	if code == "":
		print("COOP GUEST: FAIL no code file")
		get_tree().quit(1)
		return
	GameState.start_new_game()
	var ok: bool = await Coop.join_start(code)
	if not ok:
		print("COOP GUEST: FAIL state=%d error=%s" % [int(EOSNet.state), EOSNet.last_error])
		await EOSNet.shutdown()
		get_tree().quit(1)
		return
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		if EOSNet.is_session_connected():
			print("COOP GUEST: CONNECTED peer=%s" % EOSNet.peer_name)
			Coop.end_session("test")
			await EOSNet.shutdown()
			get_tree().quit(0)
			return
		await get_tree().create_timer(0.25).timeout
	print("COOP GUEST: TIMEOUT state=%d" % int(EOSNet.state))
	Coop.end_session("test")
	await EOSNet.shutdown()
	get_tree().quit(1)


## Автоматический хост для воспроизведения «чёрного экрана» гостя:
## поднимает EOS-сеанс, ждёт подключения, начинает смену и делает скриншоты.
func _run_coop_auto_host(_args: PackedStringArray) -> void:
	_debug_window("SZ HOST", 20)
	print("[COOP] auto host: start host_session")
	var ok: bool = await Coop.host_start()
	print("[COOP] auto host: ok=%s code=%s state=%d" % [
		str(ok), EOSNet.lobby_code, int(EOSNet.state)])
	if not ok:
		print("[COOP] auto host: FAIL ", EOSNet.last_error)
		await EOSNet.shutdown()
		get_tree().quit(1)
		return
	var path := _coop_code_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(EOSNet.lobby_code)
		f.close()
	var wait := 0
	var wait_limit := 0 if _args.has("--join-mid") else 600
	while not EOSNet.is_session_connected() and wait < wait_limit:
		await get_tree().create_timer(0.1).timeout
		wait += 1
	print("[COOP] auto host: connected=%s peer=%s" % [
		str(EOSNet.is_session_connected()), EOSNet.peer_name])
	if Coop.is_host():
		Coop.start_new_game_together()
		goto_bunker()
	if _args.has("--expedition"):
		await get_tree().create_timer(1.5).timeout
		_travel_host("sorting_hill", "")
		await _auto_wait_scene("TrainTransit", 20.0)
		# В обычной игре игрок жмёт «Выйти на путь»; автотест делает это сам.
		if current != null and current.has_signal("arrived"):
			current.emit_signal("arrived")
		await _auto_wait_scene("Expedition", 15.0)
		await get_tree().create_timer(3.0).timeout
		if current != null and current.has_method("debug_search_last"):
			current.call("debug_search_last")
		if _args.has("--raid") and current != null and current.has_method("_spawn_raiders"):
			current.call("_spawn_raiders")
			var i := 0
			for r in current.get("_raiders"):
				if is_instance_valid(r):
					var a := TAU * float(i) / 4.0
					r.global_position = current.get("player").global_position \
						+ Vector3(cos(a) * 9.0, 0.4, sin(a) * 9.0)
				i += 1
			# Один рейдер идёт прямо к гостю: проверяем, что ИИ видит напарника.
			await get_tree().create_timer(2.0).timeout
			var raiders: Array = current.get("_raiders")
			if not raiders.is_empty() and is_instance_valid(raiders[raiders.size() - 1]) \
					and Coop.peer_position.length() > 0.1:
				(raiders[raiders.size() - 1] as Node3D).global_position = Coop.peer_position + Vector3(1.4, 0.4, 0.0)
			await get_tree().create_timer(1.2).timeout
			var avatars := get_tree().get_nodes_in_group("coop_avatar")
			if OS.has_environment("SZ_COOP_DEBUG"):
				var tgt := "none"
				for r in raiders:
					if is_instance_valid(r) and not r.get("_dead") and r.get("target") != null:
						tgt = str((r.get("target") as Node).name)
						break
				print("[TEST] avatars=%d peer=%s raider_target=%s" % [
					avatars.size(), str(Coop.peer_position), tgt])
		if _args.has("--host-death") and current != null:
			var hp = current.get("player")
			if hp != null and is_instance_valid(hp):
				hp.call("take_damage", 500.0)
		await get_tree().create_timer(5.0).timeout
		if _args.has("--loot-drop") and current != null and current.has_method("debug_loot_drops"):
			current.call("debug_loot_drops")
		await _auto_shots("host", 4)
		if current != null and current.has_method("debug_force_extract"):
			current.call("debug_force_extract")
		await get_tree().create_timer(5.0).timeout
		await _auto_shots("host", 2)
	elif _args.has("--city"):
		await get_tree().create_timer(1.5).timeout
		goto_city()
		await _auto_wait_scene("CityHub", 10.0)
		await get_tree().create_timer(1.0).timeout
		_goto_city_interior("warehouse")
		await _auto_wait_scene("CityInterior", 10.0)
		await get_tree().create_timer(2.0).timeout
		if current != null and current.has_method("debug_search_last"):
			current.call("debug_search_last")
		await get_tree().create_timer(4.0).timeout
		await _auto_shots("host", 4)
		if current != null:
			_on_city_exit()
		await _auto_wait_scene("CityHub", 10.0)
		await _auto_shots("host", 2)
	else:
		await _auto_shots("host", 10)
	Coop.end_session("auto test done")
	await EOSNet.shutdown()
	get_tree().quit(0)


## Автоматический гость: читает код, подключается и делает скриншоты сцены.
func _run_coop_auto_guest(_args: PackedStringArray) -> void:
	_debug_window("SZ GUEST", 1320)
	var code := ""
	var deadline_file := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline_file and code == "":
		var path := _coop_code_path()
		if FileAccess.file_exists(path):
			code = FileAccess.get_file_as_string(path).strip_edges()
		if code == "":
			await get_tree().create_timer(0.25).timeout
	if code == "":
		print("[COOP] auto guest: FAIL no code file")
		get_tree().quit(1)
		return
	print("[COOP] auto guest: joining %s" % code)
	var ok: bool = await Coop.join_start(code)
	print("[COOP] auto guest: joined=%s state=%d" % [str(ok), int(EOSNet.state)])
	if not ok:
		print("[COOP] auto guest: FAIL ", EOSNet.last_error)
		await EOSNet.shutdown()
		get_tree().quit(1)
		return
	if _args.has("--expedition"):
		await _auto_wait_scene("Expedition", 30.0)
		await get_tree().create_timer(2.5).timeout
		if current != null and current.has_method("debug_search_first"):
			current.call("debug_search_first")
		if current != null and current.has_method("debug_go_extract"):
			current.call("debug_go_extract")
		if _args.has("--death"):
			await get_tree().create_timer(2.0).timeout
			var p = current.get("player") if current != null else null
			if p != null and is_instance_valid(p):
				p.call("take_damage", 500.0)
			await get_tree().create_timer(3.0).timeout
			await _auto_shots("guest", 3)
			if current != null and current.has_method("_leave_to_bunker"):
				current.call("_leave_to_bunker")
			await _auto_wait_scene("Bunker", 15.0)
			await _auto_shots("guest", 3)
		else:
			if _args.has("--shoot") and current != null and current.has_method("debug_attack_enemy"):
				await get_tree().create_timer(1.0).timeout
				current.call("debug_attack_enemy")
				await get_tree().create_timer(0.5).timeout
				current.call("debug_attack_enemy")
			await _auto_shots("guest", 8)
			await get_tree().create_timer(4.0).timeout
			await _auto_shots("guest", 4)
	elif _args.has("--city"):
		await _auto_wait_scene("CityHub", 15.0)
		await _auto_wait_scene("CityInterior", 15.0)
		await get_tree().create_timer(2.0).timeout
		if current != null and current.has_method("debug_search_first"):
			current.call("debug_search_first")
		await _auto_shots("guest", 6)
		await _auto_wait_scene("CityHub", 10.0)
		await _auto_shots("guest", 2)
	else:
		await _auto_shots("guest", 14)
	Coop.end_session("auto test done")
	await EOSNet.shutdown()
	get_tree().quit(0)


func _coop_code_path() -> String:
	var path := OS.get_environment("SZ_COOP_CODE_PATH")
	if path == "":
		path = OS.get_environment("TEMP").path_join("sz_coop_code.txt")
	return path


## Отладочное окно меньше монитора: два процесса на одной машине не
## перекрывают друг друга и оба реально рисуют кадр.
func _debug_window(title: String, x: int) -> void:
	DisplayServer.window_set_title(title)
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	DisplayServer.window_set_position(Vector2i(x, 40))


func _auto_wait_scene(needle: String, timeout_sec: float) -> void:
	var waited := 0.0
	while waited < timeout_sec:
		var path := "" if current == null else str(current.scene_file_path)
		if path.find(needle) >= 0:
			print("[COOP] auto scene ready: %s after %.1fs" % [needle, waited])
			return
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	print("[COOP] auto scene timeout: %s" % needle)


## Скриншоты текущего мира раз в секунду и короткий лог сцены. Именно это
## покажет, остался ли гость на чёрном экране и какая сцена у него в дереве.
func _auto_shots(role: String, seconds: int) -> void:
	var headless := DisplayServer.get_name() == "headless"
	var dir := OS.get_environment("SZ_SHOT_DIR")
	if dir == "":
		dir = OS.get_environment("TEMP").path_join("sz_coop_shots")
	if not headless:
		DirAccess.make_dir_recursive_absolute(dir)
	for i in seconds:
		await get_tree().create_timer(1.0).timeout
		var path := ""
		if current != null and is_instance_valid(current):
			path = str(current.scene_file_path)
		print("[COOP] %s t=%ds scene=%s path=%s active_game=%s coop=%d conn=%s" % [
			role, i + 1, current.name if current != null else "<null>", path,
			str(GameState.has_active_game()), int(Coop.role),
			str(EOSNet.is_session_connected())])
		if headless:
			continue
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img != null:
			img.save_png(dir.path_join("%s_%02d.png" % [role, i + 1]))
	if not headless:
		print("[COOP] %s shots saved to %s" % [role, dir])


func _run_train_test() -> void:
	var checks := 0
	var fails := 0
	GameState.start_new_game()
	goto_train()
	await get_tree().create_timer(0.5).timeout
	if current == null or current.scene_file_path.find("TrainInterior") < 0:
		print("TRAIN TEST: FAIL scene=%s" % (current.scene_file_path if current else "null"))
		get_tree().quit(1)
		return
	checks += 1
	var player = current.get("player")
	if player == null:
		fails += 1
		print("TRAIN TEST FAIL: player")
	var map := _critic_interactable("map")
	if map == null:
		fails += 1
		print("TRAIN TEST FAIL: map point")
	else:
		map.interact(player)
		await get_tree().process_frame
		if not bool(current.get("_modal_open")):
			fails += 1
			print("TRAIN TEST FAIL: map modal")
		else:
			checks += 1
		current.call("_close_modal")
	await get_tree().process_frame
	var before := float(GameState.train.get("condition", 0.0))
	GameState.spend({"materials": 8})
	GameState.repair_train()
	if float(GameState.train.get("condition", 0.0)) <= before:
		fails += 1
		print("TRAIN TEST FAIL: repair")
	else:
		checks += 1
	current.call("_open_inventory")
	await get_tree().process_frame
	if not bool(current.get("_modal_open")):
		fails += 1
		print("TRAIN TEST FAIL: inventory")
	else:
		checks += 1
	current.call("_close_inventory")
	await get_tree().process_frame
	current.emit_signal("exit_requested")
	await get_tree().create_timer(0.4).timeout
	if current == null or current.scene_file_path.find("Bunker") < 0:
		fails += 1
		print("TRAIN TEST FAIL: exit to bunker")
	else:
		checks += 1
	print("TRAIN TEST: %s checks=%d failed=%d" % [
		"PASS" if fails == 0 else "FAIL", checks, fails])
	get_tree().quit(0 if fails == 0 else 1)


func _run_direct_test() -> void:
	var fails: Array[String] = []
	var host = EOSNET_SCRIPT.new()
	host.name = "DirectTestHost"
	add_child(host)
	var guest = EOSNET_SCRIPT.new()
	guest.name = "DirectTestGuest"
	add_child(guest)
	await get_tree().process_frame
	var host_ok: bool = host.host_direct("Хозяин")
	if not host_ok:
		fails.append("host_direct: " + str(host.last_error))
	var guest_ok: bool = guest.join_direct(host.lobby_code, "Гость")
	if not guest_ok:
		fails.append("join_direct: " + str(guest.last_error))
	var wait := 0
	while (host.state != EOSNet.S.CONNECTED or guest.state != EOSNet.S.CONNECTED) and wait < 120:
		await get_tree().create_timer(0.05).timeout
		wait += 1
	if host.state != EOSNet.S.CONNECTED:
		fails.append("host not connected (%d)" % int(host.state))
	if guest.state != EOSNet.S.CONNECTED:
		fails.append("guest not connected (%d)" % int(guest.state))
	if guest.peer_name != "Хозяин":
		fails.append("host name: " + guest.peer_name)
	if host.peer_name != "Гость":
		fails.append("guest name: " + host.peer_name)
	host.leave_session("test")
	guest.leave_session("test")
	host.queue_free()
	guest.queue_free()
	print("DIRECT TEST: %s %s" % ["PASS" if fails.is_empty() else "FAIL",
		"" if fails.is_empty() else " · ".join(fails)])
	get_tree().quit(0 if fails.is_empty() else 1)


func _run_coop_test() -> void:
	var fails: Array[String] = []
	var host = EOSNET_SCRIPT.new()
	host.name = "CoopTestHost"
	host.loopback = true
	add_child(host)
	var guest = EOSNET_SCRIPT.new()
	guest.name = "CoopTestGuest"
	guest.loopback = true
	add_child(guest)
	await get_tree().process_frame

	var host_ok: bool = await host.host_session("Хозяин")
	if not host_ok:
		fails.append("host_session failed: " + str(host.last_error))
	var guest_ok: bool = await guest.join_session(
		"127.0.0.1:%d" % EOSNet.LOOPBACK_PORT, "Гость")
	if not guest_ok:
		fails.append("join_session failed: " + str(guest.last_error))

	var wait := 0
	while (host.state != EOSNet.S.CONNECTED or guest.state != EOSNet.S.CONNECTED) and wait < 120:
		await get_tree().create_timer(0.05).timeout
		wait += 1
	if host.state != EOSNet.S.CONNECTED:
		fails.append("host not connected (state=%d)" % int(host.state))
	if guest.state != EOSNet.S.CONNECTED:
		fails.append("guest not connected (state=%d)" % int(guest.state))
	if guest.peer_name != "Хозяин":
		fails.append("host name not delivered: '%s'" % guest.peer_name)
	if host.peer_name != "Гость":
		fails.append("guest name not delivered: '%s'" % host.peer_name)

	var got := [false, false]
	guest.message_received.connect(func(m):
		if str(m.get("t", "")) == "ping":
			got[0] = true)
	host.message_received.connect(func(m):
		if str(m.get("t", "")) == "pong":
			got[1] = true)
	host.send({"t": "ping", "n": 7})
	guest.send({"t": "pong", "n": 9})
	await get_tree().create_timer(0.35).timeout
	if not got[0]:
		fails.append("host->guest message lost")
	if not got[1]:
		fails.append("guest->host message lost")

	# Регрессия чёрного экрана: EOS RTC приходит из сетевого потока.
	# Сигналы Godot нельзя emit-ить оттуда; пакет должен пережить переход
	# в главный поток и дойти до message_received.
	var thread_got := [false]
	host.message_received.connect(func(m):
		if str(m.get("t", "")) == "thread_test":
			thread_got[0] = true)
	var thread_packet := JSON.stringify({"t": "thread_test"}).to_utf8_buffer()
	var th := Thread.new()
	th.start(func(): host.call("_on_rtc_data", thread_packet))
	await get_tree().create_timer(0.35).timeout
	th.wait_to_finish()
	if not thread_got[0]:
		fails.append("RTC packet from worker thread was dropped")

	# Регрессия сборки больших снимков: заголовок куска и полезная нагрузка.
	var chunk_got := [false]
	host.message_received.connect(func(m):
		if str(m.get("t", "")) == "chunk_test":
			chunk_got[0] = true)
	var chunk_payload := JSON.stringify({"t": "chunk_test", "n": 12345}).to_utf8_buffer()
	var sb := StreamPeerBuffer.new()
	sb.put_u8(1)
	sb.put_u32(424242)
	sb.put_u32(0)
	sb.put_u32(1)
	sb.put_data(chunk_payload)
	host.call("_handle_chunk", sb.data_array)
	await get_tree().create_timer(0.1).timeout
	if not chunk_got[0]:
		fails.append("chunked RTC packet was not assembled")

	# Силуэт напарника собирается и принимает сетевую цель.
	var holder := Node3D.new()
	add_child(holder)
	var avatar = AVATAR.new()
	holder.add_child(avatar)
	avatar.snap_to(Vector3(1.0, 0.0, 2.0), 0.4)
	avatar.set_target(Vector3(1.5, 0.0, 2.5), 0.8)
	await get_tree().create_timer(0.2).timeout
	if avatar.body == null:
		fails.append("coop avatar body missing")
	if avatar.global_position.distance_to(Vector3(1.5, 0.0, 2.5)) > 0.6:
		fails.append("coop avatar did not follow target")
	avatar.queue_free()
	holder.queue_free()
	await get_tree().process_frame

	# Без ключей EOS обязан честно сказать «нет конфигурации», а не падать.
	if not EOSNet.credentials_ok():
		var eos_ready: bool = await EOSNet.ensure_ready()
		if eos_ready:
			fails.append("EOS initialized without credentials")
		if EOSNet.state != EOSNet.S.NO_CREDS:
			fails.append("EOS state without credentials is not NO_CREDS")

	print("COOP TEST: host_state=%d guest_state=%d peer=%s" % [
		int(host.state), int(guest.state), guest.peer_name])
	print("COOP TEST: ", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  - ", f)
	host.leave_session()
	guest.leave_session()
	await get_tree().create_timer(0.2).timeout
	host.queue_free()
	guest.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if fails.is_empty() else 1)


func _run_smoke_test() -> void:
	var fails: Array[String] = []
	GameState.start_new_game()
	if GameState.people.size() != 5:
		fails.append("people != 5")
	if GameState.modules.size() != 8:
		fails.append("modules != 8")
	var food0: float = float(GameState.resources["food"])
	GameState.advance_hours(24)
	if GameState.day != 2:
		fails.append("day != 2 after 24h (day=%d, hour=%d)" % [GameState.day, GameState.hour])
	if GameState.resources["food"] == food0:
		fails.append("food unchanged after 24h")
	GameState.player_state = {"health": 61.0, "ammo": 7, "reserve": 133}
	GameState.stash["medkit"] = 3
	GameState.farm["plots"][0]["state"] = "ready"
	GameState.pet["hunger"] = 77.0
	GameState.weather = "rain"
	if not SaveSystem.save_game(true):
		fails.append("save failed")
	var before: float = float(GameState.resources["materials"])
	GameState.resources["materials"] = 0.0
	GameState.player_state = {"health": 100.0, "ammo": 24, "reserve": 72}
	if not SaveSystem.load_game():
		fails.append("load failed")
	if not is_equal_approx(float(GameState.resources["materials"]), before):
		fails.append("load restored wrong materials: %.3f != %.3f" % [float(GameState.resources["materials"]), before])
	if not is_equal_approx(GameState.player_health(), 61.0):
		fails.append("player health not restored: %.1f" % GameState.player_health())
	if int(GameState.player_state.get("ammo", -1)) != 7 or int(GameState.player_state.get("reserve", -1)) != 133:
		fails.append("player ammo not restored: %s" % str(GameState.player_state))
	if GameState.item_count("medkit", "stash") != 3:
		fails.append("stash not restored")
	if str(GameState.farm.get("plots", [{}])[0].get("state", "")) != "ready":
		fails.append("farm not restored")
	if not is_equal_approx(float(GameState.pet.get("hunger", 0.0)), 77.0):
		fails.append("pet not restored")
	if GameState.weather != "rain":
		fails.append("weather not restored")
	GameState.player_state["reserve"] = 220
	var add1 := GameState.add_player_ammo(24)
	var add2 := GameState.add_player_ammo(24)
	if add1 != 20 or add2 != 0:
		fails.append("ammo cap broken: +%d then +%d" % [add1, add2])
	GameState.player_state["health"] = 50.0
	if not is_equal_approx(GameState.heal_player(45.0), 45.0) or not is_equal_approx(GameState.player_health(), 95.0):
		fails.append("player heal broken: %.1f" % GameState.player_health())
	if not GameState.upgrade_module("generator"):
		fails.append("upgrade failed")
	if int(GameState.modules["generator"]["level"]) != int(DataDB.START_MODULES["generator"]) + 1:
		fails.append("generator level not incremented")
	var mats_before: float = float(GameState.resources.get("materials", 0))
	GameState.apply_raid_result(true, {"materials": 10}, "", "extracted")
	if float(GameState.resources.get("materials", 0)) != mats_before + 10.0:
		fails.append("raid loot not applied")
	if str(GameState.flags.get("raid_report", "")) == "":
		fails.append("raid report missing")

	# Контент подключён: все локации из JSON живут в DataDB, у каждой есть
	# маршрут, число контейнеров, тип площадки и лут-таблица.
	var content_errors := ContentPlan.validate()
	for e in content_errors:
		fails.append("content plan: " + e)
	if ContentPlan.locations().size() != 10:
		fails.append("content locations != 10 (%d)" % ContentPlan.locations().size())
	if ContentPlan.melee_weapons().size() != 7:
		fails.append("content melee != 7 (%d)" % ContentPlan.melee_weapons().size())
	if ContentPlan.firearms()["weapons"].size() != 16:
		fails.append("content firearms != 16 (%d)" % ContentPlan.firearms()["weapons"].size())
	for loc in ContentPlan.locations():
		var lid := str(loc.get("id", ""))
		if not DataDB.LOCATIONS.has(lid):
			fails.append("location not playable: " + lid)
			continue
		var route: Dictionary = DataDB.LOCATIONS[lid]
		for key in ["name", "subtitle", "risk", "containers", "landmark", "loot_table"]:
			if not route.has(key):
				fails.append("location %s missing %s" % [lid, key])
		for res in route.get("loot_table", {}):
			if not DataDB.RESOURCES.has(res):
				fails.append("location %s has unknown loot: %s" % [lid, res])
	if DataDB.MELEE_WEAPONS.size() != 7:
		fails.append("DataDB melee != 7 (%d)" % DataDB.MELEE_WEAPONS.size())
	if DataDB.FIREARMS.size() != 16:
		fails.append("DataDB firearms != 16 (%d)" % DataDB.FIREARMS.size())
	for cat in DataDB.FIREARM_CATEGORIES:
		if DataDB.firearms_in_category(str(cat.get("id", ""))).is_empty():
			fails.append("empty firearm category: " + str(cat.get("id", "")))

	# Брендинг: свой загрузочный экран и иконка вместо Godot
	if not bool(ProjectSettings.get_setting("application/boot_splash/show_image", false)):
		fails.append("boot splash disabled")
	var splash_path := str(ProjectSettings.get_setting("application/boot_splash/image", ""))
	if splash_path == "" or not FileAccess.file_exists(splash_path):
		fails.append("boot splash image missing: " + splash_path)
	var icon_path := str(ProjectSettings.get_setting("application/config/icon", ""))
	if icon_path == "" or not FileAccess.file_exists(icon_path):
		fails.append("app icon missing: " + icon_path)
	# Файл ключей EOS должен попадать в PCK, иначе в собранной игре
	# кооператив молча останется без конфигурации.
	if not FileAccess.file_exists("res://data/eos_config.json"):
		fails.append("eos_config.json missing from build")

	print("SMOKE TEST: ", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  - ", f)
	SaveSystem.delete_save()
	AudioDirector.stop_all()
	# Даём аудиопотоку отпустить playback: одного кадра не хватало.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fails.is_empty() else 1)


func _run_settings_test() -> void:
	var fails: Array[String] = []
	var backup := "user://settings_test_backup.cfg"
	var had_file := FileAccess.file_exists(Settings.PATH)
	if had_file:
		DirAccess.copy_absolute(
			ProjectSettings.globalize_path(Settings.PATH),
			ProjectSettings.globalize_path(backup))

	# Шины звука созданы до AudioDirector
	for bus in ["Music", "SFX", "Voice", "UI"]:
		if AudioServer.get_bus_index(bus) < 0:
			fails.append("bus missing: " + bus)

	# Все действия ввода зарегистрированы
	for action in Settings.DEFAULT_BINDINGS:
		if not InputMap.has_action(action):
			fails.append("action missing: " + action)
	if InputMap.action_get_events("move_forward").is_empty():
		fails.append("move_forward has no events")
	if InputMap.action_get_events("fire").is_empty():
		fails.append("fire has no events")

	# Экран и разрешения: родное разрешение, список режимов, своё значение.
	var native := Settings.screen_size()
	var resolutions := Settings.available_resolutions()
	if resolutions.is_empty():
		fails.append("available_resolutions empty")
	if not resolutions.has(native):
		fails.append("native resolution missing from list")
	for r in Settings.windows_display_modes():
		if not resolutions.has(r):
			fails.append("Windows mode missing from list: %s" % str(r))
	if Settings.parse_resolution("1920x1080") != Vector2i(1920, 1080):
		fails.append("parse_resolution x failed")
	if Settings.parse_resolution("1920×1080") != Vector2i(1920, 1080):
		fails.append("parse_resolution × failed")
	if Settings.parse_resolution("не число") != Vector2i.ZERO:
		fails.append("parse_resolution accepted garbage")
	var clamped := Settings.set_resolution(Vector2i(1280, 720))
	if clamped != Vector2i(1280, 720) \
			or Settings.get_string("graphics", "resolution") != "1280x720":
		fails.append("set_resolution failed: %s" % str(clamped))
	if Settings.set_resolution(Vector2i(99999, 99999)) != Settings.MAX_RESOLUTION:
		fails.append("set_resolution did not clamp to MAX_RESOLUTION")
	# Эксклюзивный полный экран не должен обрезать режим до текущего рабочего
	# стола: 1728×1080 — реальный режим монитора при рабочем столе 1440×1080.
	if Settings.set_resolution(Vector2i(1728, 1080)) != Vector2i(1728, 1080):
		fails.append("set_resolution rejected a larger monitor mode")
	if Settings.clamp_resolution(Vector2i(1728, 1080), true) != Settings.screen_usable_size():
		fails.append("windowed resolution is not clamped to usable desktop")
	Settings.set_resolution(Vector2i(1280, 720))

	# UI-шрифт должен быть растровым: MSDF на мелких кеглях даёт рвань
	# и мыло, а oversampling сам перерисовывает глифы под масштаб окна.
	var font := load("res://assets/fonts/Inter.ttf") as FontFile
	if font == null:
		fails.append("Inter font missing")
	elif font.multichannel_signed_distance_field:
		fails.append("font MSDF enabled")
	elif not font.generate_mipmaps:
		fails.append("font mipmaps disabled")
	elif int(font.hinting) != 1:
		fails.append("font hinting is not light")
	elif int(font.subpixel_positioning) != 1:
		fails.append("font subpixel positioning is not auto")

	# Для Label3D отдельный MSDF-шрифт: он остаётся чётким на любом удалении.
	var font3d := load("res://assets/fonts/Inter3D.ttf") as FontFile
	if font3d == null:
		fails.append("Inter3D font missing")
	elif not font3d.multichannel_signed_distance_field:
		fails.append("3D font MSDF disabled")
	elif int(font3d.msdf_pixel_range) < 8:
		fails.append("3D font pixel range too small for outlines")
	elif not font3d.generate_mipmaps:
		fails.append("3D font mipmaps disabled")

	# Проект не должен снова включать мыльные настройки.
	if not bool(ProjectSettings.get_setting("display/window/dpi/allow_hidpi", false)):
		fails.append("HiDPI disabled in project")
	if bool(ProjectSettings.get_setting(
			"gui/theme/default_font_multichannel_signed_distance_field", false)):
		fails.append("project MSDF default enabled")
	if not bool(ProjectSettings.get_setting(
			"gui/theme/default_font_generate_mipmaps", false)):
		fails.append("project font mipmaps disabled")
	if int(ProjectSettings.get_setting("gui/theme/default_font_hinting", 0)) != 3:
		fails.append("project font hinting is not light")
	if int(ProjectSettings.get_setting(
			"gui/theme/default_font_subpixel_positioning", 0)) != 4:
		fails.append("project font subpixel positioning is not auto")
	if not bool(ProjectSettings.get_setting(
			"gui/fonts/dynamic_fonts/use_oversampling", false)):
		fails.append("font oversampling disabled for canvas_items")

	# Миграция старых профилей: FXAA/TAA -> MSAA 2x, чтобы текст был резким.
	var aa_was := Settings.get_int("graphics", "antialiasing")
	Settings._data["graphics"]["antialiasing"] = 4
	Settings._migrate(2)
	if Settings.get_int("graphics", "antialiasing") != 2:
		fails.append("TAA migration did not switch to MSAA 2x")
	Settings._data["graphics"]["antialiasing"] = 1
	Settings._migrate(2)
	if Settings.get_int("graphics", "antialiasing") != 2:
		fails.append("FXAA migration did not switch to MSAA 2x")
	Settings._data["graphics"]["antialiasing"] = aa_was

	# Список режимов: без дублей, по убыванию ширины/высоты, в пределах монитора.
	var seen_res := {}
	var prev_w := 1 << 30
	var prev_h := 1 << 30
	for r in resolutions:
		var key := Settings.resolution_key(r)
		if seen_res.has(key):
			fails.append("duplicate resolution: " + key)
		seen_res[key] = true
		if r.x > prev_w or (r.x == prev_w and r.y > prev_h):
			fails.append("resolution list not sorted: " + key)
		prev_w = r.x
		prev_h = r.y
	if Settings.screen_info_text().is_empty():
		fails.append("screen info text empty")

	# Значение сохраняется и перечитывается с диска
	Settings.set_value("graphics", "fps_limit", 120)
	Settings.set_value("audio", "master", 0.55)
	Settings.set_value("accessibility", "colorblind", 2)
	Settings.save()
	Settings.set_value("graphics", "fps_limit", 30, false)
	Settings.set_value("audio", "master", 1.0, false)
	Settings.set_value("accessibility", "colorblind", 0, false)
	Settings._load()
	if Settings.get_int("graphics", "fps_limit") != 120:
		fails.append("fps_limit not persisted: %d" % Settings.get_int("graphics", "fps_limit"))
	if absf(Settings.get_float("audio", "master") - 0.55) > 0.001:
		fails.append("master volume not persisted: %.3f" % Settings.get_float("audio", "master"))
	if Settings.get_int("accessibility", "colorblind") != 2:
		fails.append("colorblind not persisted: %d" % Settings.get_int("accessibility", "colorblind"))
	if Settings.get_string("graphics", "resolution") != "1280x720":
		fails.append("resolution not persisted: " + Settings.get_string("graphics", "resolution"))

	# Громкость реально доходит до шины
	Settings.apply_all()
	var master_idx := AudioServer.get_bus_index("Master")
	if absf(AudioServer.get_bus_volume_db(master_idx) - linear_to_db(0.55)) > 0.05:
		fails.append("master bus volume not applied")

	# Переназначение клавиши и снятие конфликта
	var jump := InputEventKey.new()
	jump.physical_keycode = KEY_Q
	Settings.set_binding("jump", jump)
	if Settings.binding_text("jump") != "Q":
		fails.append("binding text wrong: " + Settings.binding_text("jump"))
	var wasd := InputEventKey.new()
	wasd.physical_keycode = KEY_W
	var conflicts := Settings.set_binding("jump", wasd)
	if not conflicts.has("move_forward"):
		fails.append("conflict with move_forward not reported: %s" % str(conflicts))
	if Settings.binding_text("move_forward") == "W":
		fails.append("conflict key was not removed from move_forward")
	if Settings.binding_text("jump") != "W":
		fails.append("jump not rebound to W")
	if not InputMap.action_get_events("jump").is_empty():
		# Проверяем, что в InputMap реально W, а не старая клавиша
		var ok := false
		for e in InputMap.action_get_events("jump"):
			if e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_W:
				ok = true
		if not ok:
			fails.append("InputMap jump not updated")

	# Сброс к умолчаниям
	Settings.reset_defaults()
	if Settings.binding_text("jump") != "Space":
		fails.append("reset bindings wrong: " + Settings.binding_text("jump"))
	if Settings.get_int("graphics", "fps_limit") != 0:
		fails.append("reset graphics wrong")
	if Settings.get_int("graphics", "antialiasing") != 2:
		fails.append("default antialiasing is not MSAA 2x: %d" %
			Settings.get_int("graphics", "antialiasing"))
	if Settings.get_int("graphics", "window_mode") != 2:
		fails.append("default window mode is not borderless: %d" %
			Settings.get_int("graphics", "window_mode"))
	if not Settings.autosave_enabled() or not Settings.hints_enabled():
		fails.append("reset gameplay wrong")

	# Меню настроек реально собирается: 5 вкладок и все контролы
	var menu := SettingsMenu.new()
	add_child(menu)
	await get_tree().process_frame
	if menu._tabs == null:
		fails.append("settings menu tabs missing")
	elif menu._tabs.get_tab_count() != 5:
		fails.append("settings menu tabs=%d" % menu._tabs.get_tab_count())
	else:
		var titles: Array[String] = []
		for i in menu._tabs.get_tab_count():
			titles.append(menu._tabs.get_tab_title(i))
		for t in ["ГРАФИКА", "ЗВУК", "УПРАВЛЕНИЕ", "ГЕЙМПЛЕЙ", "ДОСТУПНОСТЬ"]:
			if not titles.has(t):
				fails.append("settings tab missing: " + t)
	if menu._resolution_option == null or menu._resolution_option.item_count == 0:
		fails.append("settings resolution list missing")
	if menu._custom_resolution == null:
		fails.append("settings custom resolution field missing")
	menu.queue_free()
	await get_tree().process_frame

	# Восстановление пользовательского файла
	if had_file:
		DirAccess.copy_absolute(
			ProjectSettings.globalize_path(backup),
			ProjectSettings.globalize_path(Settings.PATH))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
		Settings._load()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
		Settings.reset_defaults()
	Settings.apply_all()

	print("SETTINGS TEST: ", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  - ", f)
	AudioDirector.stop_all()
	# Даём аудиопотоку отпустить playback: одного кадра не хватало.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fails.is_empty() else 1)


func _run_expedition_test() -> void:
	GameState.start_new_game()
	_location_id = "sorting_hill"
	_route = DataDB.LOCATIONS[_location_id]
	var ex := _switch(EXPEDITION)
	ex.setup(_location_id, _route, "")
	# Контейнеры расставляются после физического кадра: проверяем, что они
	# успели появиться, а не считаем пустую сцену.
	var wait := 0
	while not bool(ex.get("_containers_ready")) and wait < 180:
		await get_tree().physics_frame
		wait += 1
	await get_tree().process_frame

	var fails: Array[String] = []
	if not bool(ex.get("_containers_ready")):
		fails.append("containers placement timed out")
	var containers := 0
	var nearest := 999.0
	for it in get_tree().get_nodes_in_group("interactable"):
		if str(it.get("kind")) == "loot" and ex.is_ancestor_of(it):
			containers += 1
			var d := Vector2(it.global_position.x, it.global_position.z).distance_to(Vector2(0, 7.5))
			nearest = minf(nearest, d)
			it.interact(null)
	if nearest < 4.0:
		fails.append("container spawned on player: %.2f m" % nearest)

	# Коллайдер вагона должен совпадать с габаритами модели, а не быть
	# повёрнутой поперёк коробкой. Проверяем размеры коробки напрямую.
	var wagon_box_ok := false
	for c in ex.get_children():
		if not (c is StaticBody3D):
			continue
		for s in c.get_children():
			if s is CollisionShape3D and s.shape is BoxShape3D:
				var sz: Vector3 = (s.shape as BoxShape3D).size
				if sz.z > 11.0 and sz.z < 14.0 and sz.x > 2.5 and sz.x < 4.5:
					wagon_box_ok = true
	if not wagon_box_ok:
		fails.append("wreck collider does not match visual size")
	print("EXPEDITION TEST: containers=%d bag=%.0f kinds=%d" % [containers, ex._loot_weight, ex._loot.size()])
	if containers != 12:
		fails.append("containers != 12 (%d)" % containers)
	if ex._loot_weight <= 0.0 or ex._loot_weight > 42.0:
		fails.append("bag weight out of range: %.0f" % ex._loot_weight)
	if ex._loot.size() < 3:
		fails.append("loot kinds < 3 (%d)" % ex._loot.size())

	# Проверяем выстрел по рейдеру в упор
	var RaiderScript = load("res://scripts/expedition/Raider.gd")
	var r = RaiderScript.new()
	r.position = ex.player.global_position + Vector3(0, 0, -3)
	ex.add_child(r)
	await get_tree().physics_frame
	r.take_damage(34.0)
	r.take_damage(34.0)
	r.take_damage(34.0)
	var killed: bool = bool(r.get("_dead"))
	print("EXPEDITION TEST: raider_dead=%s" % str(killed))
	if not killed:
		fails.append("raider survived three hits")

	# Стрелок: проверяем архетип и то, что его цикл стрельбы не ломает сцену.
	var gunner = RaiderScript.new()
	gunner.configure("gunner")
	gunner.position = ex.player.global_position + Vector3(0, 0.4, -14)
	ex.add_child(gunner)
	gunner.hunt(ex.player)
	await get_tree().create_timer(0.7).timeout
	print("EXPEDITION TEST: gunner ranged=%s health=%.0f" % [
		str(gunner.get("_ranged")), float(gunner.health)])
	if not bool(gunner.get("_ranged")):
		fails.append("gunner is not ranged")
	if float(gunner.health) <= 0.0:
		fails.append("gunner health <= 0")

	# Аномалии: две зоны, артефакт изымается и уходит в лут.
	ex._build_anomalies()
	await get_tree().process_frame
	var anomalies := get_tree().get_nodes_in_group("anomaly")
	var harvested := false
	if not anomalies.is_empty():
		var a = anomalies[0]
		a.harvest()
		harvested = not bool(a.active)
	print("EXPEDITION TEST: anomalies=%d harvested=%s" % [anomalies.size(), str(harvested)])
	if anomalies.size() < 2:
		fails.append("anomalies < 2 (%d)" % anomalies.size())
	if not harvested:
		fails.append("anomaly not harvested")

	ex.player.global_position = ex._extract_pos + Vector3(0, 0.1, 0)
	ex._try_extract()
	await get_tree().create_timer(2.6).timeout
	print("EXPEDITION TEST: ended=%s loot=%s" % [str(ex._ended), str(ex._loot)])
	if not ex._ended:
		fails.append("expedition did not end")
	if ex._loot.is_empty():
		fails.append("extraction loot is empty")

	# Все маршруты DataDB должны собираться и давать лут, а не падать
	# на незнакомом типе площадки.
	for id in DataDB.LOCATIONS:
		var probe := EXPEDITION.instantiate()
		add_child(probe)
		probe.setup(str(id), DataDB.LOCATIONS[id], "")
		var probe_wait := 0
		while not bool(probe.get("_containers_ready")) and probe_wait < 180:
			await get_tree().physics_frame
			probe_wait += 1
		await get_tree().process_frame
		var probe_containers := 0
		for it in get_tree().get_nodes_in_group("interactable"):
			if str(it.get("kind")) == "loot" and probe.is_ancestor_of(it):
				probe_containers += 1
		var roll: Dictionary = probe._roll_loot()
		if probe_containers != int(DataDB.LOCATIONS[id].get("containers", 0)):
			fails.append("containers mismatch %s: %d" % [str(id), probe_containers])
		if roll.is_empty():
			fails.append("empty loot roll: " + str(id))
		probe.queue_free()
		await get_tree().process_frame

	print("EXPEDITION TEST: ", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  - ", f)
	AudioDirector.stop_all()
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fails.is_empty() else 1)


func _run_rig_test() -> void:
	GameState.start_new_game()
	goto_bunker()
	await get_tree().create_timer(0.25).timeout
	var fail: Array[String] = []
	var p: PlayerCharacter = (current as Node).get("player")
	if p == null:
		print("RIG TEST: FAIL (no player)")
		get_tree().quit(1)
		return

	p.set_combat(true)
	await get_tree().physics_frame
	await get_tree().physics_frame

	# 1. Тело не вращается — крутится только силуэт.
	if absf(p.rotation.y) > 0.001:
		fail.append("body rotates: %.3f" % p.rotation.y)

	# 2. Камера не зависит от поворота силуэта.
	var cam_before := p.cam.global_transform.basis
	p.visual.rotation.y += 1.1
	await get_tree().physics_frame
	var cam_after := p.cam.global_transform.basis
	if not cam_before.is_equal_approx(cam_after):
		fail.append("camera inherited visual rotation")
	p.visual.rotation.y -= 1.1

	# 3. Мышь крутит pivot, а не тело.
	var yaw_before := p.pivot.rotation.y
	var ev := InputEventMouseMotion.new()
	ev.relative = Vector2(120, -40)
	p._unhandled_input(ev)
	if absf(p.pivot.rotation.y - yaw_before) < 0.05:
		fail.append("mouse does not rotate pivot (dy=%.4f)" % (p.pivot.rotation.y - yaw_before))
	if absf(p.rotation.y) > 0.001:
		fail.append("mouse rotated body: %.3f" % p.rotation.y)

	# 4. Вертикаль применяется и после затухания отдачи.
	p._recoil = 0.0
	p._pitch = -0.4
	await get_tree().physics_frame
	if absf(p.arm.rotation.x - p._pitch) > 0.02:
		fail.append("pitch not applied: arm=%.3f pitch=%.3f" % [p.arm.rotation.x, p._pitch])

	# 4б. Вертикаль: мышь вверх/вниз крутит камеру, углы зажаты, крена нет.
	var up := InputEventMouseMotion.new()
	up.relative = Vector2(0, -4000)
	p._unhandled_input(up)
	await get_tree().physics_frame
	if absf(p._pitch - p.PITCH_MAX) > 0.001:
		fail.append("pitch up not clamped: %.3f" % p._pitch)
	if absf(p.arm.rotation.x - p.PITCH_MAX) > 0.02:
		fail.append("pitch up not applied: arm=%.3f" % p.arm.rotation.x)
	# В крайнем верхнем положении камера уходит вниз к полу: пружина обязана
	# укоротиться, иначе игрок смотрит из-под земли.
	if p.cam.global_position.y < 0.05:
		fail.append("camera under floor looking up: y=%.2f" % p.cam.global_position.y)
	print("RIG TEST: pitch up cam y=%.2f arm=%.2f" % [p.cam.global_position.y, p.arm.rotation.x])
	var down := InputEventMouseMotion.new()
	down.relative = Vector2(0, 4000)
	p._unhandled_input(down)
	await get_tree().physics_frame
	if absf(p._pitch - p.PITCH_MIN) > 0.001:
		fail.append("pitch down not clamped: %.3f" % p._pitch)
	if absf(p.arm.rotation.x - p.PITCH_MIN) > 0.02:
		fail.append("pitch down not applied: arm=%.3f" % p.arm.rotation.x)
	var cb := p.cam.global_transform.basis
	if absf(cb.x.y) > 0.02:
		fail.append("camera has roll: right.y=%.3f" % cb.x.y)
	if cb.y.y < 0.3:
		fail.append("camera flipped: up.y=%.3f" % cb.y.y)
	print("RIG TEST: pitch up=%.2f down=%.2f cam y=%.2f roll=%.3f" % [
		p.PITCH_MAX, p.PITCH_MIN, p.cam.global_position.y, cb.x.y])
	# Камера в крайнем нижнем положении не должна уходить под пол.
	if p.cam.global_position.y < 0.05:
		fail.append("camera under floor: y=%.2f" % p.cam.global_position.y)

	# 5. Кисти на оружии: IK доводит предплечья до точек хвата.
	if p._fore_r and p._hand_r:
		var hand := p._hand_r.global_position
		var fore_end := p._fore_r.global_transform * Vector3(0, -0.42, 0)
		var miss := hand.distance_to(fore_end)
		print("RIG TEST: right hand gap=%.3f m" % miss)
		if miss > 0.10:
			fail.append("right hand off weapon by %.3f m" % miss)
	if p._fore_l and p._gun:
		var support := p._gun.global_transform * Vector3(0, -0.005, -0.22)
		var fore_l_end := p._fore_l.global_transform * Vector3(0, -0.42, 0)
		var miss2 := support.distance_to(fore_l_end)
		print("RIG TEST: left hand gap=%.3f m" % miss2)
		if miss2 > 0.13:
			fail.append("left hand off foregrip by %.3f m" % miss2)

	# 6. Оружие внутри модели и видимо в бою.
	if p._gun and not p._gun.is_visible_in_tree():
		fail.append("weapon not visible in combat")

	# 6б. Локти выведены наружу: руки не проходят сквозь корпус.
	# Считаем в пространстве модели, иначе поворот силуэта мешает замерам.
	var inv := p.model.global_transform.affine_inverse()
	var el_r: Vector3 = inv * p._fore_r.global_position
	var el_l: Vector3 = inv * p._fore_l.global_position
	print("RIG TEST: elbowR model x=%.2f y=%.2f z=%.2f | elbowL x=%.2f y=%.2f z=%.2f" % [
		el_r.x, el_r.y, el_r.z, el_l.x, el_l.y, el_l.z])
	# Правый локоть опущен вниз, а не торчит в сторону.
	if el_r.y > 1.30:
		fail.append("right elbow too high: y=%.2f" % el_r.y)
	# Левый локоть либо снаружи корпуса, либо перед грудью — не внутри.
	if el_l.x > -0.14 and el_l.z > -0.20:
		fail.append("left elbow inside chest: x=%.2f z=%.2f" % [el_l.x, el_l.z])

	# 6в. Удар прикладом: кисть не отрывается от оружия в замахе.
	p.melee()
	var melee_gap := 0.0
	for i in 26:
		await get_tree().physics_frame
		if p._melee_left > 0.0 and p._fore_r and p._hand_r:
			var fend := p._fore_r.global_transform * Vector3(0, -0.42, 0)
			melee_gap = maxf(melee_gap, p._hand_r.global_position.distance_to(fend))
	print("RIG TEST: melee max hand gap=%.3f m" % melee_gap)
	if melee_gap > 0.14:
		fail.append("hand detached during melee: %.3f m" % melee_gap)

	# 6г. Присед уменьшает капсулу, подъём возвращает полный рост.
	p._crouch = true
	for i in 20:
		await get_tree().physics_frame
	if p._cap.height > 1.50:
		fail.append("crouch capsule not lowered: %.2f" % p._cap.height)
	p._crouch = false
	for i in 24:
		await get_tree().physics_frame
	if p._cap.height < 1.68:
		fail.append("stand capsule not restored: %.2f" % p._cap.height)
	print("RIG TEST: capsule crouch=1.42 stand=%.2f" % p._cap.height)

	# 7. Пол держит: игрок не проваливается сквозь него.
	p.global_position = Vector3(0.0, 1.2, 6.0)
	p.velocity = Vector3.ZERO
	for i in 30:
		await get_tree().physics_frame
	if p.global_position.y < -0.2:
		fail.append("player fell through floor: y=%.2f" % p.global_position.y)
	print("RIG TEST: floor y=%.2f" % p.global_position.y)

	# 8. Стена не пропускает: упираемся в заднюю стену депо.
	p.global_position = Vector3(0.0, 0.3, -14.0)
	p.velocity = Vector3.ZERO
	for i in 45:
		p.velocity.z = -6.0
		await get_tree().physics_frame
	if p.global_position.z < -16.5:
		fail.append("player passed through wall: z=%.2f" % p.global_position.z)
	print("RIG TEST: wall stop z=%.2f" % p.global_position.z)

	# 9. Ящик на складе — препятствие, а не декорация.
	p.global_position = Vector3(4.5, 0.3, 13.6)
	p.velocity = Vector3.ZERO
	for i in 45:
		p.velocity.z = -6.0
		await get_tree().physics_frame
	if p.global_position.z < 11.0:
		fail.append("player walked through crates: z=%.2f" % p.global_position.z)
	print("RIG TEST: crate stop z=%.2f" % p.global_position.z)

	print("RIG TEST: ", "PASS" if fail.is_empty() else "FAIL")
	for f in fail:
		print("  - ", f)
	AudioDirector.stop_all()
	# Даём аудиопотоку отпустить playback: одного кадра не хватало.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fail.is_empty() else 1)


func _run_npc_test() -> void:
	var fail: Array[String] = []
	var holder := Node3D.new()
	add_child(holder)

	var roles := [
		"survivor", "guard", "medic", "mechanic", "farmer", "engineer",
		"trader", "child", "crew", "raider_thug", "raider_gunner", "raider_brute",
	]
	var armed := {
		"guard": true, "mechanic": true, "engineer": true,
		"raider_thug": true, "raider_gunner": true, "raider_brute": true,
	}
	var joints := [
		"SM_Survivor_Torso", "SM_Survivor_Head",
		"SM_Survivor_ArmL", "SM_Survivor_ArmR",
		"SM_Survivor_ForearmL", "SM_Survivor_ForearmR",
		"SM_Survivor_LegL", "SM_Survivor_LegR",
		"SM_Survivor_ShinL", "SM_Survivor_ShinR",
	]
	var signatures := {}
	var bodies: Array[NpcBody] = []

	for i in roles.size():
		var role: String = roles[i]
		var b := NpcBody.new()
		b.role = role
		b.variant = i % 5
		b.position = Vector3(i * 2.2, 0, 0)
		holder.add_child(b)
		bodies.append(b)

		if b.model == null:
			fail.append("%s: model missing" % role)
			continue
		for j in joints:
			if b.model.find_child(j, true, false) == null:
				fail.append("%s: joint %s missing" % [role, j])
		if b._torso == null or b._head == null:
			fail.append("%s: rig not resolved" % role)
		if b.gun == null and bool(armed.get(role, false)):
			fail.append("%s: weapon missing" % role)
		if b.gun != null and not bool(armed.get(role, false)):
			fail.append("%s: unexpected weapon" % role)

		var sig := ""
		var meshes := 0
		for mi in b._mesh_instances(b.model):
			meshes += 1
			var mat := mi.get_surface_override_material(0)
			if mat is StandardMaterial3D:
				sig += (mat as StandardMaterial3D).albedo_color.to_html()
		signatures[sig] = true
		if meshes < 10:
			fail.append("%s: too few meshes (%d)" % [role, meshes])

	if signatures.size() < 8:
		fail.append("appearance variants collapsed: %d unique" % signatures.size())
	if bodies.size() < 10:
		fail.append("not all roles spawned")

	# Анимации: ходьба, прицел, выстрел, перезарядка и удар не должны
	# разваливать риг. Проверяем конечность координат и наличие оружия в руке.
	for b in bodies:
		b.motion_speed = 3.2
		b.combat = b.gun != null
		b.aiming = true
		b.play_shoot()
		b.play_reload(0.6)
		b.play_melee(0.5)
	for i in 8:
		await get_tree().process_frame
	for b in bodies:
		if b.hand_r != null and not b.hand_r.global_position.is_finite():
			fail.append("%s: hand position is not finite" % b.role)
		if b.gun != null:
			var mz := b.muzzle_position()
			if not mz.is_finite():
				fail.append("%s: muzzle position is not finite" % b.role)
			if b.global_position.distance_to(mz) > 3.0:
				fail.append("%s: muzzle detached (%.2f m)" % [b.role, b.global_position.distance_to(mz)])
		if b._torso != null and not b._torso.global_position.is_finite():
			fail.append("%s: torso position is not finite" % b.role)

	# Масштаб ролей: ребёнок заметно меньше, громила — крупнее.
	var child := bodies[roles.find("child")]
	var brute := bodies[roles.find("raider_brute")]
	if child.body_scale > 0.80:
		fail.append("child scale too big: %.2f" % child.body_scale)
	if brute.body_scale < 1.10:
		fail.append("brute scale too small: %.2f" % brute.body_scale)

	print("NPC TEST: roles=%d unique=%d" % [bodies.size(), signatures.size()])
	print("NPC TEST: child=%.2f brute=%.2f" % [child.body_scale, brute.body_scale])
	print("NPC TEST: ", "PASS" if fail.is_empty() else "FAIL")
	for f in fail:
		print("  - ", f)
	AudioDirector.stop_all()
	# Даём аудиопотоку отпустить playback: одного кадра не хватало.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fail.is_empty() else 1)


func _count_labels(n: Node) -> int:
	var c := 1 if n is Label3D else 0
	for ch in n.get_children():
		c += _count_labels(ch)
	return c


func _run_bunker_test() -> void:
	GameState.start_new_game()
	goto_bunker()
	await get_tree().create_timer(0.45).timeout
	var fail: Array[String] = []
	var bunker := current
	var npcs: Array[NpcBody] = []
	for n in get_tree().get_nodes_in_group("npc"):
		if n is NpcBody and bunker != null and bunker.is_ancestor_of(n):
			npcs.append(n)

	if npcs.size() < 7:
		fail.append("bunker npcs: %d < 7" % npcs.size())
	var roles := {}
	var acts := {}
	var sigs := {}
	for b in npcs:
		roles[b.role] = true
		acts[b.activity] = true
		if b.model == null or b._torso == null or b._head == null:
			fail.append("%s: rig not built" % b.role)
			continue
		var sig := ""
		for mi in b._mesh_instances(b.model):
			var mat := mi.get_surface_override_material(0)
			if mat is StandardMaterial3D:
				sig += (mat as StandardMaterial3D).albedo_color.to_html()
		sigs[sig] = true
		if not b.global_position.is_finite():
			fail.append("%s: position not finite" % b.role)
		if b.global_position.y < -0.1:
			fail.append("%s: below floor y=%.2f" % [b.role, b.global_position.y])

	for r in ["trader", "crew", "guard", "mechanic", "medic", "farmer"]:
		if not roles.has(r):
			fail.append("bunker role missing: %s" % r)
	for a in ["work", "rest", "talk", "sleep"]:
		if not acts.has(a):
			fail.append("bunker activity missing: %s" % a)
	if sigs.size() < 5:
		fail.append("bunker npcs look identical: %d unique" % sigs.size())

	var labels := _count_labels(bunker)
	if labels < 7:
		fail.append("bunker labels: %d < 7" % labels)
	var talks := 0
	for it in get_tree().get_nodes_in_group("interactable"):
		if str(it.get("kind")) == "npc" and bunker != null and bunker.is_ancestor_of(it):
			talks += 1
	if talks < 3:
		fail.append("bunker npc interactables: %d < 3" % talks)
	if bunker.get("player") == null:
		fail.append("bunker player missing")

	print("BUNKER TEST: npcs=%d roles=%d unique=%d labels=%d talk=%d" % [
		npcs.size(), roles.size(), sigs.size(), labels, talks])
	print("BUNKER TEST: ", "PASS" if fail.is_empty() else "FAIL")
	for f in fail:
		print("  - ", f)
	AudioDirector.stop_all()
	# Даём аудиопотоку отпустить playback: одного кадра не хватало,
	# и на выходе оставались два объекта AudioStream*.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fail.is_empty() else 1)


# ---------------------------------------------------------------------------
# Снимки для визуального критика. Запуск:
#   godot --path Godot -- --shots
# Папка задаётся переменной SZ_SHOTS, иначе user://shots.
# ---------------------------------------------------------------------------
func _run_shots() -> void:
	var dir := OS.get_environment("SZ_SHOTS")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	# Визуальный критик сравнивает кадры между сборками, поэтому снимаем
	# их в одинаковом окне, а не в полноэкранном режиме из настроек.
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1600, 900))
		DisplayServer.window_set_position(Vector2i(0, 0))
	GameState.start_new_game()

	goto_menu()
	await get_tree().create_timer(0.9).timeout
	await _shot(dir, "01_menu")

	if current != null and current.has_method("_open_coop"):
		current.call("_open_coop")
		await get_tree().create_timer(0.45).timeout
		await _shot(dir, "01b_coop")
		if current.has_method("_close_coop"):
			current.call("_close_coop")
		await get_tree().create_timer(0.2).timeout

	if current != null and current.has_method("_open_settings"):
		current.call("_open_settings")
		await get_tree().create_timer(0.5).timeout
		await _shot(dir, "02_settings")

	goto_bunker()
	await get_tree().create_timer(1.1).timeout
	await _shot(dir, "03_bunker")

	goto_train()
	await get_tree().create_timer(0.8).timeout
	await _shot(dir, "03e_train")
	if current != null and current.has_method("_open_map"):
		current.call("_open_map")
		await get_tree().create_timer(0.3).timeout
		await _shot(dir, "03f_train_map")
		current.call("_close_modal")
		await get_tree().create_timer(0.2).timeout
	goto_city()
	await get_tree().create_timer(0.9).timeout
	await _shot(dir, "03g_city")
	var city_door := _critic_interactable("enter_warehouse")
	if city_door != null and current != null:
		city_door.interact(current.get("player"))
		await get_tree().create_timer(0.8).timeout
		await _shot(dir, "03h_city_warehouse")
		if current != null:
			current.emit_signal("exit_requested")
		await get_tree().create_timer(0.5).timeout
	goto_bunker()
	await get_tree().create_timer(0.8).timeout

	# Оружейный шкаф: каталог из 23 единиц должен читаться, а не обрезаться.
	var armory := _critic_interactable("armory")
	if armory != null and current != null:
		armory.interact(current.get("player"))
		await get_tree().create_timer(0.35).timeout
		await _shot(dir, "03b_armory")
		if current.has_method("_close_modal"):
			current.call("_close_modal")
		await get_tree().create_timer(0.2).timeout

	if current != null and current.has_method("_open_inventory"):
		current.call("_open_inventory")
		await get_tree().create_timer(0.3).timeout
		await _shot(dir, "03c_inventory")
		if current.has_method("_close_inventory"):
			current.call("_close_inventory")
		await get_tree().create_timer(0.2).timeout

	for kind in ["farm", "lab", "pet"]:
		var point := _critic_interactable(kind)
		if point != null and current != null:
			point.interact(current.get("player"))
			await get_tree().create_timer(0.3).timeout
			await _shot(dir, "03d_" + kind)
			if current.has_method("_close_modal"):
				current.call("_close_modal")
			await get_tree().create_timer(0.2).timeout

	if current != null and current.has_method("_toggle_pause"):
		current.call("_toggle_pause")
		await get_tree().create_timer(0.35).timeout
		await _shot(dir, "04_bunker_pause")
		current.call("_toggle_pause")

	_on_travel("depot_yard", "")
	await get_tree().create_timer(2.2).timeout
	await _shot(dir, "05_transit")

	if current != null and current.has_method("_do_arrive"):
		current.call("_do_arrive")
		await get_tree().create_timer(0.35).timeout
		await _shot(dir, "06_transit_arrived")
		current.emit_signal("arrived")
	await get_tree().create_timer(1.1).timeout
	await _shot(dir, "07_expedition")

	Input.action_press("aim")
	await get_tree().create_timer(0.7).timeout
	await _shot(dir, "08_expedition_aim")
	Input.action_release("aim")

	# Все площадки: базовые маршруты и 10 локаций из locations.json.
	var shot_locations: Array[String] = ["depot_yard", "sorting_hill", "rift_edge"]
	for loc in ContentPlan.locations():
		var lid := str(loc.get("id", ""))
		if lid != "" and not shot_locations.has(lid):
			shot_locations.append(lid)
	for loc in shot_locations:
		_on_travel(loc, "")
		await get_tree().create_timer(0.8).timeout
		if current != null and current.has_method("_do_arrive"):
			current.call("_do_arrive")
		await get_tree().create_timer(0.35).timeout
		if current != null:
			current.emit_signal("arrived")
		await get_tree().create_timer(1.0).timeout
		await _shot(dir, "10_" + loc)

	if current != null and current.has_method("_toggle_pause"):
		current.call("_toggle_pause")
		await get_tree().create_timer(0.35).timeout
		await _shot(dir, "09_expedition_pause")

	print("SHOTS: %s" % dir)
	AudioDirector.stop_all()
	# Даём аудиопотоку отпустить playback: одного кадра не хватало.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0)


func _shot(dir: String, name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := dir.path_join(name + ".png")
	var err := img.save_png(path)
	if err != OK:
		printerr("SHOT FAILED: %s (%d)" % [path, err])
	else:
		print("SHOT: %s" % path)


# ---------------------------------------------------------------------------
# Критик-агент: автоматический проход по ключевым сценам без правок игры.
# Пишет человекочитаемый отчёт, а не сырой лог.
# ---------------------------------------------------------------------------
func _critic(ok: bool, section: String, name: String, detail := "", priority := "средний") -> void:
	_critic_rows.append({
		"section": section, "name": name, "ok": ok,
		"detail": detail, "priority": priority,
	})


func _critic_hold(key: int, frames: int) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = key
	down.keycode = key
	down.pressed = true
	Input.parse_input_event(down)
	for i in frames:
		await get_tree().physics_frame
	var up := InputEventKey.new()
	up.physical_keycode = key
	up.keycode = key
	up.pressed = false
	Input.parse_input_event(up)


func _find_buttons(n: Node) -> Array[Button]:
	var out: Array[Button] = []
	if n is Button:
		out.append(n as Button)
	for c in n.get_children():
		out.append_array(_find_buttons(c))
	return out


func _critic_interactable(kind: String) -> Interactable:
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Interactable and str((n as Interactable).kind) == kind:
			return n as Interactable
	return null


func _run_critic_test() -> void:
	_critic_rows.clear()
	var t0 := Time.get_ticks_msec()
	GameState.start_new_game()

	# --- Меню ---------------------------------------------------------------
	goto_menu()
	await get_tree().create_timer(0.35).timeout
	_critic(current != null and current.scene_file_path.find("MainMenu") >= 0,
		"Меню", "Главное меню загружается", "", "критический")
	var new_btn: Button = null
	if current != null:
		for b in _find_buttons(current):
			if b.text.begins_with("НАЧАТЬ"):
				new_btn = b
				break
	_critic(new_btn != null, "Меню", "Кнопка новой смены доступна", "", "критический")
	if new_btn != null:
		new_btn.pressed.emit()
	else:
		GameState.start_new_game()
		goto_bunker()
	await get_tree().create_timer(0.55).timeout
	_critic(current != null and current.scene_file_path.find("Bunker") >= 0,
		"Меню", "Старт новой смены ведёт в бункер", "", "критический")

	# --- Бункер -------------------------------------------------------------
	var bunker := current
	var player: PlayerCharacter = null
	if bunker != null:
		player = bunker.get("player") as PlayerCharacter
	_critic(player != null, "Бункер", "Игрок создан", "", "критический")
	if player != null:
		var p0 := player.global_position
		await _critic_hold(KEY_W, 24)
		var moved := p0.distance_to(player.global_position)
		_critic(moved > 0.35, "Бункер", "Игрок идёт по миру", "%.2f м" % moved)
		_critic(player.is_on_floor(), "Бункер", "Игрок стоит на полу",
			"y=%.2f" % player.global_position.y)
		# Камера не должна наследовать поворот силуэта.
		var cam_basis := player.cam.global_transform.basis
		player.visual.rotation.y += 0.9
		await get_tree().physics_frame
		_critic(cam_basis.is_equal_approx(player.cam.global_transform.basis),
			"Бункер", "Камера независима от силуэта")
		player.visual.rotation.y -= 0.9

	var npcs := get_tree().get_nodes_in_group("npc")
	_critic(npcs.size() >= 7, "Бункер", "Жители и экипаж в мире", "%d NPC" % npcs.size())
	var armed := 0
	for n in npcs:
		if n is NpcBody and (n as NpcBody).is_armed():
			armed += 1
	_critic(armed >= 1, "Бункер", "У экипажа есть оружие", "%d вооружены" % armed)

	if bunker != null and player != null:
		for kind in ["board", "farm", "generator", "trader", "npc", "train", "armory"]:
			var it := _critic_interactable(kind)
			if it == null:
				_critic(false, "Бункер", "Объект «%s» найден" % kind)
				continue
			it.interact(player)
			await get_tree().create_timer(0.08).timeout
			var opened := bool(bunker.get("_modal_open"))
			_critic(opened, "Бункер", "Окно «%s» открывается" % kind)
			bunker.call("_close_modal")
			await get_tree().create_timer(0.06).timeout
			_critic(not bool(bunker.get("_modal_open")),
				"Бункер", "Окно «%s» закрывается" % kind)
		_critic(bool(player.get("_mouse_look")), "Бункер", "После окна управление возвращается")

		bunker.call("_toggle_pause")
		await get_tree().create_timer(0.08).timeout
		_critic(bool(bunker.get("_paused")), "Бункер", "Пауза открывается")
		bunker.call("_toggle_pause")
		await get_tree().create_timer(0.08).timeout
		_critic(not bool(bunker.get("_paused")), "Бункер", "Пауза снимается")

		# Стена депо останавливает игрока. Разворачиваем камеру на стену,
		# иначе W уводит в сторону и проверка ничего не доказывает.
		player.pivot.rotation.y = 0.0
		player.set("_yaw", 0.0)
		player.global_position = Vector3(0.0, 0.3, -14.0)
		player.velocity = Vector3.ZERO
		await get_tree().physics_frame
		await _critic_hold(KEY_W, 42)
		var z_wall: float = player.global_position.z
		_critic(z_wall < -15.5 and z_wall > -16.65, "Бункер", "Стена не пропускает",
			"z=%.2f" % z_wall)

	# --- Поезд --------------------------------------------------------------
	_on_travel("depot_yard", "")
	await get_tree().create_timer(0.5).timeout
	_critic(current != null and current.scene_file_path.find("TrainTransit") >= 0,
		"Поезд", "Посадка в состав", "", "критический")
	var transit := current
	if transit != null:
		var d0 := float(transit.get("_distance"))
		await get_tree().create_timer(0.5).timeout
		var d1 := float(transit.get("_distance"))
		_critic(d1 > d0 + 0.4, "Поезд", "Состав набирает ход", "%.1f м" % (d1 - d0))
		transit.call("_do_arrive")
		_critic(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE,
			"Поезд", "Курсор виден после прибытия", "", "критический")
		transit.emit_signal("arrived")
		await get_tree().create_timer(0.9).timeout

	# --- Вылазка: стрельба, лут, смерть -------------------------------------
	var ex := current as Expedition
	_critic(ex != null, "Вылазка", "Прибытие открывает локацию", "", "критический")
	if ex != null and ex.player != null:
		_critic(ex._containers >= 10, "Вылазка", "Контейнеры расставлены",
			"%d" % ex._containers)
		ex.call("_spawn_raiders")
		await get_tree().create_timer(0.25).timeout
		var raiders := get_tree().get_nodes_in_group("raider")
		_critic(raiders.size() > 0, "Вылазка", "Рейдеры выходят на маршрут",
			"%d" % raiders.size())

		var ammo0: int = ex.player.ammo
		var fired: bool = ex.player.try_shoot()
		await get_tree().physics_frame
		_critic(fired and ex.player.ammo == ammo0 - 1, "Вылазка",
			"Выстрел расходует патрон", "%d → %d" % [ammo0, ex.player.ammo])

		ex.player.ammo = 1
		ex.player.reserve = 30
		ex.player.reload()
		await get_tree().create_timer(1.55).timeout
		_critic(ex.player.ammo == 24 and ex.player.reserve == 7, "Вылазка",
			"Перезарядка меняет магазин", "%d / %d" % [ex.player.ammo, ex.player.reserve])

		ex.player.melee()
		_critic(ex.player._melee_left > 0.0, "Вылазка", "Удар прикладом запускается")
		await get_tree().create_timer(0.65).timeout

		var weight0: float = ex._loot_weight
		var looted := 0
		for it in get_tree().get_nodes_in_group("interactable"):
			if it is Interactable and str((it as Interactable).kind) == "loot":
				(it as Interactable).interact(ex.player)
				looted += 1
				if looted >= 3:
					break
		await get_tree().create_timer(0.1).timeout
		_critic(ex._loot_weight > weight0, "Вылазка", "Лут попадает в сумку",
			"%.1f кг" % ex._loot_weight)

		ex.player.set("_invuln", 0.0)
		ex.player.take_damage(999.0)
		await get_tree().create_timer(2.75).timeout
		_critic(current != null and current.scene_file_path.find("Bunker") >= 0,
			"Вылазка", "Смерть возвращает в бункер", "", "критический")
	else:
		_critic(false, "Вылазка", "Игрок вылазки создан", "", "критический")

	# --- Вылазка: эвакуация с добычей --------------------------------------
	_on_travel("sorting_hill", "")
	await get_tree().create_timer(0.45).timeout
	if current != null and current.scene_file_path.find("TrainTransit") >= 0:
		current.call("_do_arrive")
		current.emit_signal("arrived")
		await get_tree().create_timer(0.9).timeout
	ex = current as Expedition
	_critic(ex != null, "Вылазка", "Повторный выезд работает", "", "критический")
	if ex != null and ex.player != null:
		var mats0: float = float(GameState.resources.get("materials", 0))
		var looted2 := 0
		for it in get_tree().get_nodes_in_group("interactable"):
			if it is Interactable and str((it as Interactable).kind) == "loot":
				(it as Interactable).interact(ex.player)
				looted2 += 1
				if looted2 >= 4:
					break
		await get_tree().create_timer(0.1).timeout
		_critic(ex._loot_weight > 0.0, "Вылазка", "Сумка не пуста перед эвакуацией")
		ex.player.global_position = ex._extract_pos + Vector3(0, 0.2, 0)
		ex.player.velocity = Vector3.ZERO
		await get_tree().physics_frame
		ex.call("_try_extract")
		_critic(bool(ex.get("_ended")), "Вылазка", "Эвакуация запускается")
		await get_tree().create_timer(2.75).timeout
		_critic(current != null and current.scene_file_path.find("Bunker") >= 0,
			"Вылазка", "Эвакуация возвращает в бункер", "", "критический")
		var mats1: float = float(GameState.resources.get("materials", 0))
		_critic(mats1 > mats0, "Вылазка", "Добыча зачислена в бункер",
			"%.0f → %.0f" % [mats0, mats1])
	else:
		_critic(false, "Вылазка", "Повторная вылазка не открылась", "", "критический")

	_critic_write_report()
	var fails := 0
	for row in _critic_rows:
		if not bool(row["ok"]):
			fails += 1
	var ms := Time.get_ticks_msec() - t0
	print("CRITIC TEST: %s checks=%d failed=%d time=%.1fs" % [
		"PASS" if fails == 0 else "FAIL", _critic_rows.size(), fails, ms / 1000.0])
	AudioDirector.stop_all()
	# Даём аудиопотоку отпустить playback: одного кадра не хватало.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fails == 0 else 1)


func _critic_write_report() -> void:
	var fails := 0
	var sections: Array[String] = []
	var grouped := {}
	for row in _critic_rows:
		var sec := str(row["section"])
		if not grouped.has(sec):
			grouped[sec] = []
			sections.append(sec)
		(grouped[sec] as Array).append(row)
		if not bool(row["ok"]):
			fails += 1

	var version := str(ProjectSettings.get_setting("application/config/version", "0.1.2"))
	var lines: Array[String] = []
	lines.append("# STATION ZERO: DEAD LINE — отчёт критика")
	lines.append("")
	lines.append("Дата: %s" % Time.get_datetime_string_from_system())
	lines.append("Версия: %s" % version)
	lines.append("Движок: Godot %s, headless" % str(Engine.get_version_info().get("string", "")))
	lines.append("")
	lines.append("## Итог")
	lines.append("")
	lines.append("- Проверок: **%d**" % _critic_rows.size())
	lines.append("- Провалено: **%d**" % fails)
	lines.append("- Статус: **%s**" % ("PASS" if fails == 0 else "FAIL"))
	lines.append("")
	for sec in sections:
		lines.append("## %s" % sec)
		lines.append("")
		for row in grouped[sec]:
			var ok := bool(row["ok"])
			var mark := "x" if ok else " "
			var line := "- [%s] %s" % [mark, str(row["name"])]
			if not ok:
				line += " — *%s*" % str(row["priority"])
			var detail := str(row["detail"])
			if detail != "":
				line += " (%s)" % detail
			lines.append(line)
		lines.append("")

	var path := OS.get_environment("SZ_REPORT")
	if path == "":
		path = ProjectSettings.globalize_path("user://critic_report.md")
	var dir := path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("CRITIC REPORT: cannot write %s" % path)
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("CRITIC REPORT: %s" % path)


func _run_loop_test() -> void:
	GameState.start_new_game()
	goto_bunker()
	await get_tree().create_timer(0.3).timeout
	var fail: Array[String] = []

	_on_travel("depot_yard", "")
	await get_tree().create_timer(0.3).timeout
	if not (current is Node) or current.scene_file_path.find("TrainTransit") < 0:
		fail.append("transit not loaded")

	current._do_arrive()
	current.arrived.emit()
	await get_tree().create_timer(0.6).timeout
	if current == null or current.scene_file_path.find("Expedition") < 0:
		fail.append("expedition not loaded")
	var ex: Expedition = (current if (current is Expedition) else null)
	var loot_before: float = float(GameState.resources.get("materials", 0))
	if ex:
		for it in get_tree().get_nodes_in_group("interactable"):
			if str(it.get("kind")) == "loot":
				it.interact(null)
		ex.player.global_position = ex._extract_pos
		ex._try_extract()
	await get_tree().create_timer(3.2).timeout
	if current == null or current.scene_file_path.find("Bunker") < 0:
		fail.append("bunker not restored")
	if float(GameState.resources.get("materials", 0)) <= loot_before:
		fail.append("materials did not grow after extraction")
	print("LOOP TEST: ", "PASS" if fail.is_empty() else "FAIL")
	for f in fail:
		print("  - ", f)
	AudioDirector.stop_all()
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if fail.is_empty() else 1)


func _build_fade() -> void:
	fade_layer = CanvasLayer.new()
	fade_layer.layer = 200
	add_child(fade_layer)
	fade = ColorRect.new()
	fade.color = Color(0.02, 0.02, 0.02, 1.0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(fade)


var _fps_label: Label
var _fps_accum := 0.0
var _fps_frames := 0


func _build_fps_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 190
	add_child(layer)
	_fps_label = Label.new()
	_fps_label.visible = false
	_fps_label.position = Vector2(12, 8)
	_fps_label.add_theme_font_size_override("font_size", 13)
	_fps_label.add_theme_color_override("font_color", Color("#8fbf9f"))
	_fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_fps_label.add_theme_constant_override("outline_size", 2)
	layer.add_child(_fps_label)


## Глобальный статус сети поверх любой сцены: подключение, приход напарника,
## завершение сеанса. Он не блокирует мышь и не мешает HUD.
func _build_net_overlay() -> void:
	_net_layer = CanvasLayer.new()
	_net_layer.layer = 210
	add_child(_net_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_net_layer.add_child(root)
	_net_panel = PanelContainer.new()
	_net_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_net_panel.position = Vector2(-220, 76)
	_net_panel.custom_minimum_size = Vector2(440, 0)
	_net_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_net_panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.03, 0.04, 0.035, 0.92), Color(0.28, 0.32, 0.28, 0.95), 4, 1))
	_net_panel.visible = false
	root.add_child(_net_panel)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 16)
	pad.add_theme_constant_override("margin_right", 16)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	_net_panel.add_child(pad)
	var v := UITheme.vbox(2)
	pad.add_child(v)
	_net_title = UITheme.label("", 15, UITheme.AMBER)
	_net_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_net_title)
	_net_detail = UITheme.dim_label("", 11)
	_net_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_net_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_net_detail)


func _show_net_notice(title: String, detail: String, seconds := 3.0,
		color := UITheme.AMBER) -> void:
	if _net_panel == null:
		return
	_net_title.text = title
	_net_title.add_theme_color_override("font_color", color)
	_net_detail.text = detail
	_net_panel.visible = true
	_net_panel.modulate.a = 0.0
	if _net_tween != null and _net_tween.is_valid():
		_net_tween.kill()
	_net_tween = create_tween()
	_net_tween.tween_property(_net_panel, "modulate:a", 1.0, 0.16)
	_net_tween.tween_interval(seconds)
	_net_tween.tween_property(_net_panel, "modulate:a", 0.0, 0.45)
	_net_tween.tween_callback(func(): _net_panel.visible = false)


func _on_session_ended(reason: String) -> void:
	var text := reason.strip_edges()
	if text == "":
		text = "Связь с напарником потеряна."
	_show_net_notice("СЕАНС ЗАВЕРШЁН", text + "\nМожно продолжать в одиночку.",
		5.0, UITheme.RED)


func _process(delta: float) -> void:
	if _fps_label == null:
		return
	_fps_accum += delta
	_fps_frames += 1
	if _fps_accum >= 0.5:
		var fps := _fps_frames / _fps_accum
		_fps_label.text = "FPS %d · draw %d" % [int(fps), RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)]
		_fps_accum = 0.0
		_fps_frames = 0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F1:
		if _fps_label:
			_fps_label.visible = not _fps_label.visible


func _switch(scene: PackedScene) -> Node:
	_clear_remote_avatar()
	if current:
		current.queue_free()
		current = null
	var inst := scene.instantiate()
	add_child(inst)
	current = inst
	Coop.local_scene = _scene_tag(str(inst.scene_file_path))
	fade.color.a = 1.0
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 0.0, 0.45)
	return inst


func _switch_with(scene: PackedScene, setup: Callable) -> Node:
	_clear_remote_avatar()
	if current:
		current.queue_free()
		current = null
	var inst := scene.instantiate()
	setup.call(inst)
	add_child(inst)
	current = inst
	Coop.local_scene = _scene_tag(str(inst.scene_file_path))
	fade.color.a = 1.0
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 0.0, 0.45)
	return inst


func _scene_tag(path: String) -> String:
	if path.find("Bunker") >= 0:
		return "bunker"
	if path.find("TrainInterior") >= 0:
		return "train"
	if path.find("TrainTransit") >= 0:
		return "transit"
	if path.find("CityInterior") >= 0:
		return "city_interior"
	if path.find("CityHub") >= 0:
		return "city"
	if path.find("Expedition") >= 0:
		return "expedition"
	if path.find("MainMenu") >= 0:
		return "menu"
	return ""


func goto_menu() -> void:
	GameState.is_running = false
	var m := _switch(MENU)
	m.new_game_requested.connect(_on_new_game)
	m.continue_requested.connect(_on_continue)
	m.quit_requested.connect(_on_quit)
	Coop.bind_player(null)
	_broadcast_scene("menu", {}, false)


func _on_new_game() -> void:
	if Coop.is_client():
		# Смену задаёт хозяин: гость получит его бункер и снимок мира.
		return
	if Coop.is_host():
		Coop.start_new_game_together()
	else:
		GameState.start_new_game()
	goto_bunker()


func _on_continue() -> void:
	if Coop.is_client():
		return
	if SaveSystem.load_game():
		if Coop.is_host():
			Coop.send_state()
		goto_bunker()


func _on_quit() -> void:
	if _quitting:
		return
	_quitting = true
	if GameState.has_active_game():
		SaveSystem.save_game(true)
	await EOSNet.shutdown()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_quit()


func goto_bunker() -> void:
	if Coop.is_host():
		Coop.send_wait_over()
	var b := _switch(BUNKER)
	b.travel_requested.connect(_on_travel)
	b.board_requested.connect(_on_board_request)
	b.exit_requested.connect(goto_menu)
	Coop.bind_player(b.get("player") as Node3D)
	Coop.notify_scene_ready("bunker")
	_broadcast_scene("bunker", {})


func goto_train() -> void:
	if Coop.is_client():
		return
	if Coop.is_host():
		Coop.send_wait_over()
	var t := _switch(TRAIN_INTERIOR)
	t.travel_requested.connect(_on_travel)
	t.city_requested.connect(goto_city)
	t.exit_requested.connect(_on_train_exit)
	Coop.bind_player(t.get("player") as Node3D)
	_broadcast_scene("train", {})


func goto_city() -> void:
	if Coop.is_client():
		return
	if Coop.is_host():
		Coop.send_wait_over()
	var c := _switch(CITY)
	c.interior_requested.connect(_on_city_interior)
	c.station_requested.connect(_on_city_station)
	c.exit_requested.connect(_on_city_station)
	Coop.bind_player(c.get("player") as Node3D)
	_broadcast_scene("city", {})


func _on_city_interior(kind: String) -> void:
	if Coop.is_client():
		if not _guest_can_act():
			return
		Coop.player_action("city_enter", {"kind": kind})
		return
	_goto_city_interior(kind)


func _goto_city_interior(kind: String) -> void:
	var i := _switch_with(CITY_INTERIOR, func(node): node.kind = kind)
	i.exit_requested.connect(_on_city_exit)
	i.fatal_requested.connect(goto_bunker)
	Coop.bind_player(i.get("player") as Node3D)
	_broadcast_scene("city_interior", {"kind": kind})


func _on_city_exit() -> void:
	if Coop.is_client():
		if not _guest_can_act():
			return
		# Выходим вместе, как в Remnant: сцену меняет хост, гость следует.
		Coop.player_action("city_exit")
		return
	goto_city()


func _on_city_station() -> void:
	if Coop.is_client():
		if not _guest_can_act():
			return
		Coop.player_action("city_train")
		return
	goto_train()


## Гость в другой сцене, чем хост: нельзя тянуть хозяина из вылазки в вагон
## или менять его интерьер. Лучше честно сказать «подожди».
func _guest_can_act() -> bool:
	if not Coop.is_client():
		return true
	if not Coop.dead_waiting:
		return true
	_show_net_notice("ЖДИТЕ НАПАРНИКА",
		"Вы погибли и вернулись в бункер. Поездка станет доступна, когда живой игрок закончит вылазку.",
		3.0, UITheme.AMBER)
	return false


func _on_travel(location_id: String, task_id: String) -> void:
	# Гость не строит сцену сам: он просит хозяина, а сцену получит пакетом.
	if Coop.is_client():
		if not _guest_can_act():
			return
		Coop.request_travel(location_id, task_id)
		return
	_travel_host(location_id, task_id)


func _travel_host(location_id: String, task_id: String) -> void:
	if float(GameState.train.get("condition", 0.0)) < 20.0:
		GameState.add_log("Состав не готов к выходу: сначала ремонт.", "warn")
		goto_bunker()
		return
	GameState.train["fuel"] = maxf(0.0, float(GameState.train.get("fuel", 70.0)) - 4.0)
	_location_id = location_id
	_route = DataDB.LOCATIONS.get(location_id, {})
	_pending_task = task_id
	var t := _switch(TRANSIT)
	t.setup(_route, _pending_task)
	t.arrived.connect(_on_arrived)
	t.cancelled.connect(goto_bunker)
	Coop.bind_player(null)
	_broadcast_scene("transit", {"loc": location_id, "task": task_id})


func _on_arrived() -> void:
	# Прибытие = вылазка. Игрок выходит из состава и работает в мире.
	# Гость ждёт «expedition» от хоста: его локальный таймер не решает.
	if Coop.is_client():
		return
	var e := _switch(EXPEDITION)
	e.setup(_location_id, _route, _pending_task)
	e.finished.connect(_on_expedition_finished)
	Coop.bind_player(e.player)
	_broadcast_scene("expedition", {
		"loc": _location_id,
		"task": _pending_task,
	})


func _on_expedition_finished(success: bool, loot: Dictionary, reason: String) -> void:
	# Гость не считает награду и не закрывает сеанс: хозяин уже всё посчитал,
	# а сцена бункера придёт от него. Небольшая пауза страхует от гонки сцены.
	if Coop.is_client():
		await get_tree().create_timer(3.6).timeout
		if current != null and str(current.scene_file_path).find("Expedition") >= 0:
			goto_bunker()
		return
	var guest_loot := {}
	if current != null and current.has_method("guest_loot_snapshot"):
		guest_loot = current.call("guest_loot_snapshot")
	var host_was_dead := current != null and bool(current.get("_host_dead"))
	# Для контракта смотрим добычу обоих, но применяем только свою.
	var objective_total := loot.duplicate(true)
	for id in guest_loot:
		objective_total[id] = float(objective_total.get(id, 0.0)) + float(guest_loot[id])
	var objective_met := GameState.is_objective_met(_pending_task, objective_total)
	if Coop.active():
		if OS.has_environment("SZ_COOP_DEBUG"):
			print("[COOP] raid finish host_loot=%s guest_loot_separate=%s" % [
				str(loot), str(guest_loot)])
		if success:
			# Личный груз: ни хост, ни его рюкзак не переходят в общий склад.
			GameState.apply_raid_result(success, loot, _pending_task, reason, objective_met, true)
		else:
			GameState.clear_carry()
			GameState.apply_raid_result(false, {}, _pending_task, reason, objective_met)
			GameState.player_state["health"] = 100.0
		Coop.clear_guest_bag()
		if host_was_dead or reason == "death":
			GameState.player_state["health"] = 100.0
	else:
		if success:
			GameState.commit_carry()
		else:
			GameState.clear_carry()
		GameState.apply_raid_result(success, loot, _pending_task, reason, objective_met)
	_pending_task = ""
	_location_id = ""
	goto_bunker()


# ---------------------------------------------------------------------------
# Кооператив: сцены и силуэт напарника
# ---------------------------------------------------------------------------
func _broadcast_scene(scene_name: String, payload: Dictionary, with_state := true) -> void:
	if not Coop.is_host() or not EOSNet.is_session_connected():
		return
	print("[COOP] host -> scene=%s payload=%s" % [scene_name, str(payload)])
	# Сначала мир, потом сцена: гость строит бункер уже с жителями и
	# ресурсами, а не пустую декорацию, которую потом нечем заполнить.
	if with_state:
		Coop.send_state()
	Coop.send_scene(scene_name, payload)


func _send_current_scene() -> void:
	if not Coop.is_host() or current == null:
		return
	var path := current.scene_file_path
	if path.find("Bunker") >= 0:
		_broadcast_scene("bunker", {})
	elif path.find("TrainInterior") >= 0:
		_broadcast_scene("train", {})
	elif path.find("TrainTransit") >= 0:
		_broadcast_scene("transit", {"loc": _location_id, "task": _pending_task})
	elif path.find("CityInterior") >= 0:
		_broadcast_scene("city_interior", {"kind": str(current.get("kind"))})
	elif path.find("CityHub") >= 0:
		_broadcast_scene("city", {})
	elif path.find("Expedition") >= 0:
		_broadcast_scene("expedition", {"loc": _location_id, "task": _pending_task})
	elif path.find("MainMenu") >= 0:
		_broadcast_scene("menu", {}, false)


func _on_coop_peer_joined(_name: String) -> void:
	# EOSNet уже перевёл сеанс в CONNECTED, но сцена могла быть построена
	# до рукопожатия. Отдаём гостю актуальную сцену и снимок мира.
	print("[COOP] peer joined name=%s host=%s current=%s" % [
		_name, str(Coop.is_host()),
		current.scene_file_path if current != null else "<null>"])
	if Coop.is_host():
		_show_net_notice("НАПАРНИК В СЕТИ", "%s подключился к сеансу." % _name, 3.0,
			UITheme.GREEN)
		if GameState.has_active_game():
			GameState.add_log("%s подключился к сеансу." % _name, "good")
		_send_current_scene.call_deferred()


func _on_guest_travel_request(location_id: String, task_id: String) -> void:
	if not Coop.is_host():
		return
	# Гость мог остаться в вагоне, пока хозяин уже в вылазке. Смену сцены
	# принимаем только из подходящей сцены, иначе хост потеряет свой мир.
	if current == null or str(current.scene_file_path).find("TrainInterior") < 0:
		Coop.notify_peer("Хозяин уже не в вагоне.", "warn")
		return
	_travel_host(location_id, task_id)


func _on_guest_city_enter(kind: String) -> void:
	if Coop.is_host() and current != null \
			and str(current.scene_file_path).find("CityHub") >= 0:
		_goto_city_interior(kind)


func _on_guest_city_exit() -> void:
	if Coop.is_host() and current != null \
			and str(current.scene_file_path).find("CityInterior") >= 0:
		goto_city()


func _on_guest_city_train() -> void:
	if not Coop.is_host() or current == null:
		return
	var path := str(current.scene_file_path)
	if path.find("CityHub") >= 0 or path.find("CityInterior") >= 0:
		goto_train()


func _on_guest_city_open() -> void:
	if Coop.is_host() and current != null \
			and str(current.scene_file_path).find("TrainInterior") >= 0:
		goto_city()


func _on_board_request() -> void:
	if Coop.is_client():
		if not _guest_can_act():
			return
		Coop.player_action("board_train")
		return
	goto_train()


func _on_train_exit() -> void:
	if Coop.is_client():
		if not _guest_can_act():
			return
		Coop.player_action("train_exit")
		return
	goto_bunker()


func _on_guest_board_train() -> void:
	if Coop.is_host() and current != null \
			and str(current.scene_file_path).find("Bunker") >= 0:
		goto_train()


func _on_guest_train_exit() -> void:
	if Coop.is_host() and current != null \
			and str(current.scene_file_path).find("TrainInterior") >= 0:
		goto_bunker()


## Гость просит только свою сцену. Хост остаётся на месте: например, гость
## погиб в городе и возвращается на улицу, пока хозяин ещё обыскивает здание.
func _on_guest_scene_request(scene_name: String, payload: Dictionary) -> void:
	if not Coop.is_host():
		return
	if scene_name not in ["bunker", "city"]:
		return
	print("[COOP] host sends guest-only scene=%s" % scene_name)
	Coop.send_state()
	Coop.send_scene(scene_name, payload)


## Гость построил сцену и готов принять состояние объектов (контейнеры, враги).
func _on_guest_scene_ready(scene_name: String) -> void:
	if not Coop.is_host() or current == null:
		return
	if scene_name == "expedition" \
			and str(current.scene_file_path).find("Expedition") >= 0 \
			and current.has_method("coop_sync_to_peer"):
		current.call_deferred("coop_sync_to_peer")
	elif scene_name == "city_interior" \
			and str(current.scene_file_path).find("CityInterior") >= 0 \
			and current.has_method("coop_sync_to_peer"):
		current.call_deferred("coop_sync_to_peer")


func _on_peer_absent() -> void:
	if _remote_avatar != null and is_instance_valid(_remote_avatar):
		_remote_avatar.set_down(true)


func _on_host_died() -> void:
	_clear_remote_avatar()


func _on_train_city() -> void:
	if Coop.is_client():
		if not _guest_can_act():
			return
		Coop.player_action("city_open")
		return
	goto_city()


func _on_coop_peer_state() -> void:
	if not EOSNet.is_session_connected():
		_clear_remote_avatar()


func _on_remote_scene(scene_name: String, payload: Variant) -> void:
	if not Coop.is_client():
		return
	print("[COOP] guest <- scene=%s payload=%s" % [scene_name, str(payload)])
	# Повторная та же сцена (хост вернулся из вылазки, а гость уже в бункере)
	# не должна пересоздавать мир: пропадают камера, мышь и лишний кадр.
	if scene_name in ["menu", "bunker", "train", "city"] and Coop.local_scene == scene_name:
		print("[COOP] guest scene already active: %s" % scene_name)
		return
	var d: Dictionary = payload if typeof(payload) == TYPE_DICTIONARY else {}
	# Мир приходит отдельным, иногда большим сообщением. Сцену строим только
	# после снимка, иначе бункер/город рождаются пустыми и уже не наполнятся.
	if scene_name != "menu" and scene_name != "transit":
		await _wait_for_snapshot()
	match scene_name:
		"menu":
			goto_menu()
		"bunker":
			goto_bunker()
		"train":
			_apply_train()
		"city":
			_apply_city()
		"city_interior":
			_apply_city_interior(str(d.get("kind", "warehouse")))
		"transit":
			_apply_transit(d)
		"expedition":
			_apply_expedition(d)


func _apply_city() -> void:
	var c := _switch(CITY)
	c.interior_requested.connect(_on_city_interior)
	c.station_requested.connect(_on_city_station)
	c.exit_requested.connect(_on_city_station)
	Coop.bind_player(c.get("player") as Node3D)
	Coop.notify_scene_ready("city")


func _apply_city_interior(kind: String) -> void:
	var i := _switch_with(CITY_INTERIOR, func(node): node.kind = kind)
	i.exit_requested.connect(_on_city_exit)
	i.fatal_requested.connect(goto_bunker)
	Coop.bind_player(i.get("player") as Node3D)


func _apply_train() -> void:
	var t := _switch(TRAIN_INTERIOR)
	t.travel_requested.connect(_on_travel)
	t.city_requested.connect(_on_train_city)
	t.exit_requested.connect(_on_train_exit)
	Coop.bind_player(t.get("player") as Node3D)
	Coop.notify_scene_ready("train")


func _apply_transit(d: Dictionary) -> void:
	_location_id = str(d.get("loc", "depot_yard"))
	_route = DataDB.LOCATIONS.get(_location_id, {})
	_pending_task = str(d.get("task", ""))
	var t := _switch(TRANSIT)
	t.setup(_route, _pending_task)
	t.arrived.connect(_on_arrived)
	t.cancelled.connect(goto_bunker)
	Coop.bind_player(null)


func _apply_expedition(d: Dictionary) -> void:
	_location_id = str(d.get("loc", "depot_yard"))
	_route = DataDB.LOCATIONS.get(_location_id, {})
	_pending_task = str(d.get("task", ""))
	var e := _switch(EXPEDITION)
	e.setup(_location_id, _route, _pending_task)
	e.finished.connect(_on_expedition_finished)
	Coop.bind_player(e.player)


## Гость ждёт снимок мира, потому что сцена и состояние — разные сообщения.
## 3 с хватает даже на большой снимок бункера; иначе строим что есть.
func _wait_for_snapshot() -> void:
	if Coop.snapshot_ready:
		return
	var waited := 0.0
	while Coop.is_client() and not Coop.snapshot_ready and waited < 3.0:
		await get_tree().create_timer(0.05).timeout
		waited += 0.05
	print("[COOP] guest snapshot_ready=%s waited=%.2fs" % [
		str(Coop.snapshot_ready), waited])


func _on_peer_transform(pos: Vector3, yaw: float) -> void:
	if not EOSNet.is_session_connected() or not _is_world_scene():
		return
	if Coop.host_dead and Coop.is_client():
		_clear_remote_avatar()
		return
	# Напарник может быть в другой сцене (вернулся в бункер, пока хозяин
	# ещё в вылазке). В чужой системе координат силуэт рисовать нельзя.
	if Coop.peer_scene != "" and Coop.local_scene != "" \
			and Coop.peer_scene != Coop.local_scene:
		_clear_remote_avatar()
		return
	if _remote_avatar == null or not is_instance_valid(_remote_avatar):
		_remote_avatar = AVATAR.new()
		_remote_avatar.set_partner_name(EOSNet.peer_name)
		current.add_child(_remote_avatar)
		_remote_avatar.snap_to(pos, yaw)
	else:
		if Coop.peer_alive and _remote_avatar.has_method("is_down") \
				and _remote_avatar.call("is_down"):
			_remote_avatar.call("set_down", false)
		_remote_avatar.set_target(pos, yaw)


func _is_world_scene() -> bool:
	if current == null:
		return false
	var path := current.scene_file_path
	return path.find("Bunker") >= 0 or path.find("Expedition") >= 0 \
		or path.find("TrainInterior") >= 0 or path.find("City") >= 0


func _clear_remote_avatar() -> void:
	if _remote_avatar != null and is_instance_valid(_remote_avatar):
		_remote_avatar.queue_free()
	_remote_avatar = null
