extends Node
## Игровое состояние и симуляция бункера.
## Всё, что можно сохранить, живёт здесь и сериализуется в SaveSystem.

const SAVE_VERSION := 4
const MAX_SQUAD := 3
const SQUAD_MIN_HEALTH := 25.0
const PLAYER_MAG := 24
const PLAYER_MAX_RESERVE := 240
const BAG_CAPACITY := 42.0
const START_CARRY := {"medkit": 1, "food_pack": 1, "water_can": 1}
const FARM_GROW_HOURS := 6
const CHEM_BATCH_HOURS := 6

var day: int = 1
var hour: int = 7
var resources: Dictionary = {}
var modules: Dictionary = {}          # id -> {level:int, workers:Array[String], condition:float}
var people: Array = []                # [{id,name,role,skill,health,morale,module,bio}]
var squad: Array = []                 # id людей, которые идут с игроком в вылазку
var tasks: Array = []                 # активные задания
var completed_tasks: Array = []
var train: Dictionary = {}
var log_lines: Array = []
var flags: Dictionary = {}
var difficulty: int = 1
var player_state: Dictionary = {"health": 100.0, "ammo": 24, "reserve": 72}
## Инвентарь: склад общий, рюкзак и снаряжение — личные.
var stash: Dictionary = {}
var carried_items: Dictionary = {}
var equipment: Dictionary = {"weapon": "weapon_rifle", "armor": ""}
var weather := "clear"
var temperature := 14.0
var pet: Dictionary = {}
var farm: Dictionary = {}
## Личные припасы из вылазок. Не входят в общий мир: игрок сам решает,
## когда переложить их на общий склад. У гостя и хоста свои.
var personal_loot: Dictionary = {}

var is_running := false
## Гость кооператива не считает симуляцию: мир приходит снимками от хоста.
var sim_enabled := true
var autosave_accum := 0.0
const AUTOSAVE_INTERVAL := 180.0     # реальных секунд
const HOUR_SECONDS := 14.0           # реальных секунд на игровой час


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)


func _process(delta: float) -> void:
	if not is_running:
		return
	if not GameState.has_active_game():
		return
	if not sim_enabled:
		return
	# Autoload Settings может быть уже выгружен при выходе: не шумим ошибками.
	if not is_inside_tree() or get_node_or_null("/root/Settings") == null:
		return
	if not Settings.autosave_enabled():
		return
	autosave_accum += delta
	if autosave_accum >= AUTOSAVE_INTERVAL:
		autosave_accum = 0.0
		SaveSystem.save_game(true)


func has_active_game() -> bool:
	return not resources.is_empty() and not people.is_empty()


# ---------------------------------------------------------------------------
# Новая игра
# ---------------------------------------------------------------------------
func start_new_game() -> void:
	day = 1
	hour = 7
	resources = {
		"food": 38, "water": 46, "energy": 55, "materials": 90,
		"medicine": 8, "crystals": 0, "components": 6, "data": 0,
	}
	modules = {}
	for id in DataDB.START_MODULES:
		modules[id] = {
			"level": int(DataDB.START_MODULES[id]),
			"workers": [],
			"condition": 1.0,
		}
	people = []
	var i := 0
	for p in DataDB.START_PEOPLE:
		var pid := "p_%d" % i
		people.append({
			"id": pid, "name": p["name"], "role": p["role"], "skill": p["skill"],
			"health": 100.0, "morale": 70.0, "module": "", "bio": p["bio"],
		})
		i += 1
	tasks = []
	completed_tasks = []
	train = {"condition": 92.0, "fuel": 70.0, "name": "«Гвоздь»"}
	flags = {"act": 1, "prestige": 0, "raids_done": 0}
	player_state = {"health": 100.0, "ammo": 24, "reserve": 72}
	log_lines = []
	difficulty = 1
	stash = {
		"medkit": 1, "food_pack": 2, "water_can": 1, "ammo_box": 1,
		"pet_food": 2, "seeds": 3, "chem_base": 2, "scrap": 1,
	}
	carried_items = START_CARRY.duplicate()
	personal_loot = {}
	equipment = {"weapon": "weapon_rifle", "armor": ""}
	weather = "clear"
	temperature = 14.0
	pet = {
		"name": "Ржавый", "species": "dog", "adopted": true,
		"hunger": 45.0, "loyalty": 65.0, "alive": true,
	}
	farm = {
		"plots": [
			{"state": "empty", "growth": 0.0},
			{"state": "empty", "growth": 0.0},
			{"state": "empty", "growth": 0.0},
		],
		"chem_progress": 0.0,
		"chem_active": false,
		"chem_ready": false,
		"heat": 0,
	}

	# штатная расстановка
	for p in people:
		var target: String = DataDB.START_ASSIGN.get(p["name"], "")
		if target != "":
			assign_person(p["id"], target, false)

	squad = _default_squad_ids()
	_generate_tasks(true)
	_emit_all()
	add_log("Смена принята. Бункер-депо «Угольная» на связи.", "system")
	add_log("Проверьте производство и отправьте состав за припасами.", "hint")
	is_running = true


func _emit_all() -> void:
	EventBus.resources_changed.emit(resources)
	EventBus.modules_changed.emit()
	EventBus.people_changed.emit()
	EventBus.time_changed.emit(day, hour)
	EventBus.task_board_changed.emit()
	EventBus.weather_changed.emit(weather, temperature)
	EventBus.inventory_changed.emit()
	EventBus.pet_changed.emit()
	EventBus.farm_changed.emit()


# ---------------------------------------------------------------------------
# Время и симуляция
# ---------------------------------------------------------------------------
func advance_hours(n: int) -> void:
	if not has_active_game():
		return
	# Гость получает время и события снимками от хоста. Своя симуляция
	# разъехалась бы с миром хозяина.
	if not sim_enabled:
		return
	for i in n:
		_tick_hour()


func _tick_hour() -> void:
	hour += 1
	if hour >= 24:
		hour = 0
		day += 1
		_night_report()

	var delta := _simulate_hour()
	_tick_weather()
	_tick_farm()
	_tick_pet()
	_maybe_event()
	# Начальник отлёживается в бункере: здоровье медленно восстанавливается само.
	player_state["health"] = minf(100.0, float(player_state.get("health", 100.0)) + 2.0)
	autosave_accum = 0.0
	EventBus.time_changed.emit(day, hour)
	EventBus.resources_changed.emit(resources)
	EventBus.weather_changed.emit(weather, temperature)
	if delta != "":
		EventBus.log_added.emit(delta, "warn")


func _simulate_hour() -> String:
	var warnings: Array[String] = []
	var produced := {}
	var consumed := {}

	# Работники: эффективность зависит от навыка, здоровья и морали.
	for id in modules:
		var m: Dictionary = modules[id]
		var def: Dictionary = DataDB.MODULES[id]
		var workers: Array = m["workers"]
		var slots: int = int(def.get("worker_slots", 0))
		var eff := 0.0
		if slots > 0 and workers.size() > 0:
			for pid in workers:
				var p: Variant = get_person(pid)
				if p == null:
					continue
				eff += (0.55 + 0.12 * float(p["skill"])) \
					* (0.5 + 0.5 * float(p["health"]) / 100.0) \
					* (0.55 + 0.45 * float(p["morale"]) / 100.0)
			eff /= float(max(1, slots))
		# Модуль без работников даёт 35% мощности, но не выше 1.0.
		var factor := eff if eff > 0.0 else 0.35

		# Производство
		for res in def.get("prod", {}):
			var amount: float = float(def["prod"][res]) * float(m["level"]) * factor
			produced[res] = produced.get(res, 0.0) + amount
		# Потребление
		for res in def.get("consume", {}):
			var amount: float = float(def["consume"][res]) * float(m["level"])
			consumed[res] = consumed.get(res, 0.0) + amount

	# Люди едят и пьют.
	var alive := 0
	for p in people:
		if float(p["health"]) <= 0.0:
			continue
		alive += 1
		consumed["food"] = consumed.get("food", 0.0) + 0.17
		consumed["water"] = consumed.get("water", 0.0) + 0.22

	# Баланс
	for res in produced:
		add_resource(res, produced[res])
	for res in consumed:
		add_resource(res, -consumed[res])

	# Голод и жажда бьют по людям, а не только по цифрам.
	if resources["food"] <= 0.5 or resources["water"] <= 0.5:
		for p in people:
			p["morale"] = max(0.0, float(p["morale"]) - 2.5)
			p["health"] = max(0.0, float(p["health"]) - 1.5)
		if resources["food"] <= 0.5:
			warnings.append("Еда на исходе.")
		if resources["water"] <= 0.5:
			warnings.append("Вода на исходе.")
		EventBus.people_changed.emit()
	elif resources["energy"] <= 2.0:
		warnings.append("Энергии не хватает: часть модулей работает вполсилы.")

	# Мораль медленно восстанавливается при достатке.
	if resources["food"] > 6.0 and resources["water"] > 6.0:
		for p in people:
			p["morale"] = min(100.0, float(p["morale"]) + 0.35)
		EventBus.people_changed.emit()

	# Износ поезда и модулей
	var wear := 0.015
	if weather == "storm":
		wear += 0.10
	elif weather == "snow":
		wear += 0.03
	train["condition"] = maxf(0.0, float(train.get("condition", 100.0)) - wear)
	for id in modules:
		modules[id]["condition"] = max(0.0, float(modules[id]["condition"]) - 0.002)
	EventBus.modules_changed.emit()

	if warnings.size() > 0:
		return " · ".join(warnings)
	return ""


func _night_report() -> void:
	add_log("Сутки %d. Бункер жив, смена продолжается." % day, "system")
	_generate_tasks(false)


func _maybe_event() -> void:
	# Высокое внимание патруля — не только цифра: облава забирает товар
	# и материалы, а люди теряют веру в начальника.
	if int(farm.get("heat", 0)) >= 70 and randi() % 3 == 0:
		var lost := minf(float(resources.get("materials", 0.0)), 18.0)
		add_resource("materials", -lost)
		if _count_in(stash, "stimulant") > 0:
			_put(stash, "stimulant", -1)
		farm["heat"] = maxi(0, int(farm["heat"]) - 45)
		for p in people:
			p["morale"] = maxf(0.0, float(p["morale"]) - 3.0)
		EventBus.inventory_changed.emit()
		EventBus.people_changed.emit()
		add_log("Облава патруля: изъято %.0f материалов и товар. Свет в лаборатории погас." % lost, "warn")
		return
	if randi() % 11 != 0:
		return
	var roll := randi() % 5
	match roll:
		0:
			add_log("Разведка слышала гул со стороны сортировочной. Пока тихо.", "hint")
		1:
			add_log("Караванщик предлагает обмен: 10 материалов за 4 медикамента.", "hint")
		2:
			add_log("Ночью кто-то пытался снять кабель с ограды. Ушёл.", "warn")
			train["condition"] = max(0.0, float(train["condition"]) - 2.0)
		3:
			add_log("Нашёл старый ящик с крепежом в углу депо.", "good")
			add_resource("materials", 6.0)
		4:
			add_log("Лампа в коридоре мигает. Марта обещала посмотреть.", "hint")


# ---------------------------------------------------------------------------
# Погода и сутки
# ---------------------------------------------------------------------------
func weather_name() -> String:
	match weather:
		"clear":
			return "ЯСНО"
		"overcast":
			return "ОБЛАЧНО"
		"rain":
			return "ДОЖДЬ"
		"storm":
			return "ГРОЗА"
		"fog":
			return "ТУМАН"
		"snow":
			return "СНЕГ"
	return "ЯСНО"


func weather_is_night() -> bool:
	return hour < 6 or hour >= 21


func weather_visibility() -> float:
	match weather:
		"fog":
			return 0.45
		"storm":
			return 0.55
		"rain":
			return 0.72
		"snow":
			return 0.65
		"overcast":
			return 0.86
	return 1.0


## Погода меняется не каждый час: иначе мир дёргается. Раз в 4 часа с шансом.
func _tick_weather() -> void:
	if hour % 4 != 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var roll := rng.randi_range(0, 99)
	var old := weather
	if day >= 12 and rng.randi_range(0, 4) == 0:
		weather = "snow"
	elif roll < 42:
		weather = "clear"
	elif roll < 66:
		weather = "overcast"
	elif roll < 82:
		weather = "rain"
	elif roll < 92:
		weather = "fog"
	else:
		weather = "storm"
	var base := 12.0
	match weather:
		"snow":
			base = -6.0
		"storm":
			base = 7.0
		"rain":
			base = 8.0
		"fog":
			base = 4.0
		"clear":
			base = 16.0
	temperature = base + sin(float(hour) / 24.0 * TAU) * 4.0
	if old != weather:
		add_log("Погода сменилась: %s, %.0f°C." % [weather_name(), temperature], "hint")


# ---------------------------------------------------------------------------
# Инвентарь
# ---------------------------------------------------------------------------
func _count_in(bag: Dictionary, id: String) -> int:
	return int(bag.get(id, 0))


func _put(bag: Dictionary, id: String, amount: int) -> void:
	var total := _count_in(bag, id) + amount
	if total <= 0:
		bag.erase(id)
	else:
		bag[id] = total


func carried_weight() -> float:
	var total := personal_loot_weight()
	for id in carried_items:
		total += ItemDB.item_weight(str(id)) * int(carried_items[id])
	return total


func personal_loot_weight() -> float:
	var total := 0.0
	for id in personal_loot:
		total += float(personal_loot[id])
	return total


func add_personal_loot(d: Dictionary) -> void:
	for id in d:
		var amount := float(d[id])
		if amount <= 0.0:
			continue
		personal_loot[id] = float(personal_loot.get(id, 0.0)) + amount
	EventBus.inventory_changed.emit()


func clear_personal_loot() -> void:
	personal_loot.clear()
	EventBus.inventory_changed.emit()


## Перенос личных припасов в общий мир. Для гостя сам вызов делает UI через
## запрос хосту; здесь — только локальная/хостевая часть.
func unload_personal_loot(id := "", amount := -1.0) -> Dictionary:
	var moved := take_personal_loot(id, amount)
	for rid in moved:
		add_resource(rid, float(moved[rid]))
	EventBus.resources_changed.emit(resources)
	EventBus.inventory_changed.emit()
	return moved


## Снимает личные припасы без добавления в общий мир (для гостя, который
## отправит их хосту запросом).
func take_personal_loot(id := "", amount := -1.0) -> Dictionary:
	var moved := {}
	if id == "":
		moved = personal_loot.duplicate(true)
		personal_loot.clear()
	else:
		if not personal_loot.has(id):
			return moved
		var have := float(personal_loot[id])
		var take := have if amount < 0.0 else minf(have, amount)
		if take <= 0.0:
			return moved
		moved[id] = take
		personal_loot[id] = have - take
		if float(personal_loot[id]) <= 0.0001:
			personal_loot.erase(id)
	EventBus.inventory_changed.emit()
	return moved


func stash_weight() -> float:
	var total := 0.0
	for id in stash:
		total += ItemDB.item_weight(str(id)) * int(stash[id])
	return total


func item_count(id: String, bag := "stash") -> int:
	if bag == "carry":
		return _count_in(carried_items, id)
	return _count_in(stash, id)


func stash_add(id: String, amount := 1) -> void:
	if amount <= 0:
		return
	_put(stash, id, amount)
	EventBus.inventory_changed.emit()


func stash_remove(id: String, amount := 1) -> bool:
	if _count_in(stash, id) < amount:
		return false
	_put(stash, id, -amount)
	EventBus.inventory_changed.emit()
	return true


## Кладёт предмет в рюкзак с учётом веса. Возвращает, сколько реально влезло.
func carry_add(id: String, amount := 1) -> int:
	if amount <= 0 or not ItemDB.has_item(id):
		return 0
	var w := ItemDB.item_weight(id)
	var free := BAG_CAPACITY - carried_weight()
	var fit := amount
	if w > 0.001:
		fit = mini(amount, int(floor(free / w + 0.0001)))
	if fit <= 0:
		return 0
	_put(carried_items, id, fit)
	EventBus.inventory_changed.emit()
	return fit


func carry_remove(id: String, amount := 1) -> bool:
	if _count_in(carried_items, id) < amount:
		return false
	_put(carried_items, id, -amount)
	EventBus.inventory_changed.emit()
	return true


func move_to_carry(id: String, amount := 1) -> int:
	if _count_in(stash, id) <= 0:
		return 0
	var can := mini(amount, _count_in(stash, id))
	var taken := carry_add(id, can)
	if taken > 0:
		_put(stash, id, -taken)
		EventBus.inventory_changed.emit()
	return taken


func move_to_stash(id: String, amount := 1) -> int:
	if _count_in(carried_items, id) <= 0:
		return 0
	var can := mini(amount, _count_in(carried_items, id))
	_put(carried_items, id, -can)
	_put(stash, id, can)
	EventBus.inventory_changed.emit()
	return can


func commit_carry() -> void:
	for id in carried_items:
		_put(stash, str(id), int(carried_items[id]))
	carried_items.clear()
	EventBus.inventory_changed.emit()


func clear_carry() -> void:
	carried_items.clear()
	EventBus.inventory_changed.emit()


func equipment_item(slot := "weapon") -> Dictionary:
	return ItemDB.get_item(str(equipment.get(slot, "")))


func equip_item(id: String) -> bool:
	var def := ItemDB.get_item(id)
	var kind := str(def.get("kind", ""))
	if kind != "weapon" and kind != "armor":
		return false
	if _count_in(stash, id) <= 0 and _count_in(carried_items, id) <= 0:
		return false
	equipment["weapon" if kind == "weapon" else "armor"] = id
	EventBus.inventory_changed.emit()
	add_log("Экипировано: %s." % ItemDB.item_name(id), "good")
	return true


## Использовать расходник. Возвращает true, если предмет сработал.
func use_item(id: String, from_carry := false) -> bool:
	var bag := carried_items if from_carry else stash
	if _count_in(bag, id) <= 0:
		return false
	var def := ItemDB.get_item(id)
	var used := false
	if def.has("heal"):
		player_state["health"] = minf(100.0, player_health() + float(def["heal"]))
		used = true
	if def.has("food"):
		add_resource("food", float(def["food"]))
		used = true
	if def.has("water"):
		add_resource("water", float(def["water"]))
		used = true
	if def.has("ammo"):
		add_player_ammo(int(def["ammo"]))
		used = true
	if def.has("pet_food") and bool(pet.get("adopted", false)):
		pet["hunger"] = maxf(0.0, float(pet.get("hunger", 50.0)) - float(def["pet_food"]))
		pet["loyalty"] = minf(100.0, float(pet.get("loyalty", 50.0)) + 6.0)
		used = true
		EventBus.pet_changed.emit()
	if used:
		_put(bag, id, -1)
		EventBus.inventory_changed.emit()
		EventBus.resources_changed.emit(resources)
	return used


# ---------------------------------------------------------------------------
# Питомец
# ---------------------------------------------------------------------------
func pet_name() -> String:
	return str(pet.get("name", "Ржавый"))


func pet_bonus() -> float:
	if not bool(pet.get("adopted", false)) or not bool(pet.get("alive", true)):
		return 0.0
	if float(pet.get("hunger", 0.0)) >= 85.0:
		return 0.0
	return 0.05 + 0.05 * (float(pet.get("loyalty", 0.0)) / 100.0)


func _tick_pet() -> void:
	if not bool(pet.get("adopted", false)) or not bool(pet.get("alive", true)):
		return
	pet["hunger"] = minf(100.0, float(pet.get("hunger", 30.0)) + 1.2)
	if float(pet["hunger"]) >= 85.0:
		pet["loyalty"] = maxf(0.0, float(pet.get("loyalty", 50.0)) - 0.8)
	elif float(pet["hunger"]) < 40.0:
		pet["loyalty"] = minf(100.0, float(pet.get("loyalty", 50.0)) + 0.25)
	EventBus.pet_changed.emit()


func feed_pet() -> bool:
	if not bool(pet.get("adopted", false)):
		return false
	if use_item("pet_food", false):
		add_log("%s накормлен." % pet_name(), "good")
		return true
	if use_item("pet_food", true):
		add_log("%s накормлен." % pet_name(), "good")
		return true
	add_log("Нет корма для питомца.", "warn")
	return false


# ---------------------------------------------------------------------------
# Ферма и подпольная химия
# ---------------------------------------------------------------------------
func farm_plot(index: int) -> Dictionary:
	var plots: Array = farm.get("plots", [])
	if index < 0 or index >= plots.size():
		return {}
	return plots[index]


func plant_plot(index: int) -> bool:
	var plot := farm_plot(index)
	if plot.is_empty():
		return false
	if str(plot.get("state", "")) != "empty":
		return false
	if not stash_remove("seeds", 1):
		add_log("Нужны семена, чтобы засеять грядку.", "warn")
		return false
	if not spend({"water": 2}):
		stash_add("seeds", 1)
		add_log("Нужна вода для полива.", "warn")
		return false
	plot["state"] = "growing"
	plot["growth"] = 0.0
	EventBus.farm_changed.emit()
	add_log("Грядка %d засеяна." % (index + 1), "good")
	return true


func harvest_plot(index: int) -> bool:
	var plot := farm_plot(index)
	if plot.is_empty() or str(plot.get("state", "")) != "ready":
		return false
	plot["state"] = "empty"
	plot["growth"] = 0.0
	add_resource("food", 10.0)
	stash_add("seeds", 1)
	EventBus.resources_changed.emit(resources)
	EventBus.farm_changed.emit()
	add_log("С грядки %d собран урожай: +10 еды." % (index + 1), "good")
	return true


func start_chem_batch() -> bool:
	if bool(farm.get("chem_active", false)):
		return false
	if not stash_remove("chem_base", 2):
		add_log("Нужна химическая основа.", "warn")
		return false
	if not spend({"components": 1}):
		stash_add("chem_base", 2)
		add_log("Нужны компоненты для партии.", "warn")
		return false
	farm["chem_active"] = true
	farm["chem_progress"] = 0.0
	farm["chem_ready"] = false
	EventBus.farm_changed.emit()
	add_log("Подпольная партия запущена. Дым и риск.", "warn")
	return true


func collect_chem_batch() -> bool:
	if not bool(farm.get("chem_ready", false)):
		return false
	farm["chem_ready"] = false
	farm["chem_active"] = false
	farm["chem_progress"] = 0.0
	farm["heat"] = clampi(int(farm.get("heat", 0)) + 12, 0, 100)
	stash_add("stimulant", 1)
	EventBus.farm_changed.emit()
	add_log("Партия собрана. Товар на складе, внимание патруля растёт.", "warn")
	if int(farm["heat"]) >= 70:
		add_log("Патруль интересуется депо. Пора залечь на дно.", "warn")
	return true


func sell_stimulant() -> bool:
	if not stash_remove("stimulant", 1):
		add_log("Нечего продавать.", "warn")
		return false
	add_resource("materials", 40.0)
	farm["heat"] = clampi(int(farm.get("heat", 0)) + 4, 0, 100)
	EventBus.resources_changed.emit(resources)
	EventBus.farm_changed.emit()
	add_log("Стимулятор ушёл за 40 материалов.", "good")
	return true


## Общий лут городского здания для кооператива. Локальная сцена тоже
## использует свои контейнеры, но гость получает добычу только через хоста.
func city_loot(kind: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var table := {
		"materials": [3, 9, 0.8], "food": [2, 5, 0.45],
		"medicine": [1, 2, 0.35], "components": [1, 2, 0.3],
	}
	match kind:
		"bank":
			table["crystals"] = [1, 2, 0.35]
		"police":
			table["components"] = [1, 3, 0.6]
		"gas":
			table["water"] = [2, 5, 0.5]
		"shop":
			table["food"] = [3, 8, 0.7]
	var gained := {}
	for id in table:
		var spec: Array = table[id]
		if rng.randf() <= float(spec[2]):
			var amount := rng.randi_range(int(spec[0]), int(spec[1]))
			add_resource(id, float(amount))
			gained[id] = amount
	var special := ItemDB.roll_special({"risk": 2 if kind in ["bank", "police"] else 1})
	if not special.is_empty():
		stash_add(str(special["id"]), int(special.get("count", 1)))
		gained[str(special["id"])] = 1
	EventBus.resources_changed.emit(resources)
	EventBus.inventory_changed.emit()
	return gained


func _tick_farm() -> void:
	var plots: Array = farm.get("plots", [])
	var growth_step := 1.0
	if weather == "rain":
		growth_step = 1.35
	elif weather == "snow":
		growth_step = 0.55
	elif weather == "storm":
		growth_step = 0.75
	for plot in plots:
		if str(plot.get("state", "")) == "growing":
			plot["growth"] = float(plot.get("growth", 0.0)) + growth_step
			if float(plot["growth"]) >= FARM_GROW_HOURS:
				plot["state"] = "ready"
	if bool(farm.get("chem_active", false)):
		farm["chem_progress"] = float(farm.get("chem_progress", 0.0)) + 1.0
		if float(farm["chem_progress"]) >= CHEM_BATCH_HOURS:
			farm["chem_active"] = false
			farm["chem_ready"] = true
	if int(farm.get("heat", 0)) > 0:
		farm["heat"] = maxi(0, int(farm["heat"]) - 1)
	EventBus.farm_changed.emit()


# ---------------------------------------------------------------------------
# Ресурсы
# ---------------------------------------------------------------------------
func add_resource(id: String, amount: float) -> void:
	if not resources.has(id):
		return
	resources[id] = max(0.0, float(resources[id]) + amount)
	if DataDB.RARE.has(id):
		resources[id] = round(resources[id] * 10.0) / 10.0


func add_resources(dict: Dictionary) -> void:
	for id in dict:
		add_resource(id, float(dict[id]))
	EventBus.resources_changed.emit(resources)


func can_afford(cost: Dictionary) -> bool:
	for id in cost:
		if float(resources.get(id, 0.0)) < float(cost[id]):
			return false
	return true


func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for id in cost:
		add_resource(id, -float(cost[id]))
	EventBus.resources_changed.emit(resources)
	return true


# ---------------------------------------------------------------------------
# Люди и модули
# ---------------------------------------------------------------------------
func get_person(pid: String) -> Variant:
	for p in people:
		if p["id"] == pid:
			return p
	return null


func get_person_by_name(pname: String) -> Variant:
	for p in people:
		if p["name"] == pname:
			return p
	return null


func assign_person(pid: String, module_id: String, emit := true) -> bool:
	var p = get_person(pid)
	if p == null:
		return false
	# снять со старого модуля
	for id in modules:
		modules[id]["workers"].erase(pid)
	if module_id != "":
		if not modules.has(module_id):
			return false
		var slots: int = int(DataDB.MODULES[module_id].get("worker_slots", 0))
		if modules[module_id]["workers"].size() >= slots:
			return false
		modules[module_id]["workers"].append(pid)
		p["module"] = module_id
	else:
		p["module"] = ""
	if emit:
		EventBus.people_changed.emit()
		EventBus.modules_changed.emit()
	return true


func upgrade_module(id: String) -> bool:
	if not modules.has(id):
		return false
	var m: Dictionary = modules[id]
	var level: int = int(m["level"])
	var def: Dictionary = DataDB.MODULES[id]
	if level >= int(def["max_level"]):
		add_log("%s уже на максимуме." % def["name"], "warn")
		return false
	var cost := DataDB.module_upgrade_cost(id, level)
	if not spend(cost):
		add_log("Не хватает ресурсов на %s." % def["name"], "warn")
		return false
	m["level"] = level + 1
	m["condition"] = 1.0
	add_log("%s улучшен до уровня %d." % [def["name"], level + 1], "good")
	EventBus.modules_changed.emit()
	return true


func repair_train() -> bool:
	if not spend({"materials": 8}):
		add_log("Не хватает материалов на ремонт состава.", "warn")
		return false
	train["condition"] = minf(100.0, float(train.get("condition", 0.0)) + 18.0)
	EventBus.log_added.emit("Состав отремонтирован: %d%%." % int(train["condition"]), "good")
	return true


func fuel_train() -> bool:
	if not spend({"materials": 5}):
		add_log("Не хватает материалов на топливо.", "warn")
		return false
	train["fuel"] = minf(100.0, float(train.get("fuel", 0.0)) + 25.0)
	EventBus.log_added.emit("Бак состава: %d%%." % int(train["fuel"]), "good")
	return true


func total_workers() -> int:
	var n := 0
	for id in modules:
		n += modules[id]["workers"].size()
	return n


func idle_people() -> Array:
	var out := []
	for p in people:
		if str(p["module"]) == "" and float(p["health"]) > 0.0:
			out.append(p)
	return out


# ---------------------------------------------------------------------------
# Отряд на вылазку
# ---------------------------------------------------------------------------
func is_in_squad(pid: String) -> bool:
	return squad.has(pid)


func squad_people() -> Array:
	var out := []
	for pid in squad:
		var p = get_person(pid)
		if p != null and float(p["health"]) > SQUAD_MIN_HEALTH:
			out.append(p)
	return out


## Возвращает false, если человек ранен или мест уже нет.
func toggle_squad(pid: String) -> bool:
	var p = get_person(pid)
	if p == null:
		return false
	if squad.has(pid):
		squad.erase(pid)
		EventBus.people_changed.emit()
		return true
	if squad.size() >= MAX_SQUAD or float(p["health"]) <= SQUAD_MIN_HEALTH:
		return false
	squad.append(pid)
	EventBus.people_changed.emit()
	return true


func _default_squad_ids() -> Array:
	var out := []
	for role in ["guard", "medic"]:
		for p in people:
			if str(p["role"]) == role and not out.has(p["id"]):
				out.append(p["id"])
				break
	return out


## После вылазки: здоровье спутников переносится в бункер.
## status: [{id, health, downed}]. Погибшие уходят из состава навсегда.
func apply_squad_result(status: Array) -> void:
	if status.is_empty():
		return
	var lost: Array[String] = []
	var wounded: Array[String] = []
	for s in status:
		var pid := str(s.get("id", ""))
		var p = get_person(pid)
		if p == null:
			continue
		var hp := 0.0 if bool(s.get("downed", false)) else clampf(float(s.get("health", 100.0)), 0.0, 100.0)
		if hp <= 0.0:
			lost.append(str(p["name"]))
			_remove_person(pid)
			continue
		if hp < float(p["health"]):
			wounded.append(str(p["name"]))
		p["health"] = hp
		p["morale"] = clampf(float(p["morale"]) - (8.0 if hp < 50.0 else 2.0), 0.0, 100.0)
	for p in people:
		if not lost.is_empty():
			p["morale"] = clampf(float(p["morale"]) - 9.0, 0.0, 100.0)
		elif not wounded.is_empty():
			p["morale"] = clampf(float(p["morale"]) - 2.0, 0.0, 100.0)
	for n in lost:
		add_log("Не вернулся из вылазки: %s." % n, "bad")
	for n in wounded:
		add_log("%s вернулся раненым." % n, "warn")
	EventBus.people_changed.emit()


func _remove_person(pid: String) -> void:
	var p = get_person(pid)
	if p == null:
		return
	for id in modules:
		var w: Array = modules[id]["workers"]
		w.erase(pid)
	people.erase(p)
	squad.erase(pid)


func module_output(id: String) -> Dictionary:
	var def: Dictionary = DataDB.MODULES[id]
	var m: Dictionary = modules[id]
	var out := {}
	for res in def.get("prod", {}):
		out[res] = float(def["prod"][res]) * float(m["level"])
	return out


func module_consumption(id: String) -> Dictionary:
	var def: Dictionary = DataDB.MODULES[id]
	var m: Dictionary = modules[id]
	var out := {}
	for res in def.get("consume", {}):
		out[res] = float(def["consume"][res]) * float(m["level"])
	return out


func heal_person(pid: String, amount := 18.0) -> void:
	var p = get_person(pid)
	if p == null:
		return
	if not spend({"medicine": 2}):
		add_log("Нет медикаментов.", "warn")
		return
	p["health"] = min(100.0, float(p["health"]) + amount)
	p["morale"] = min(100.0, float(p["morale"]) + 3.0)
	EventBus.people_changed.emit()
	add_log("%s подлечен." % p["name"], "good")


# ---------------------------------------------------------------------------
# Задания
# ---------------------------------------------------------------------------
func _generate_tasks(initial := false) -> void:
	if tasks.size() >= 4:
		return
	var pool := DataDB.TASKS.duplicate(true)
	pool.shuffle()
	var want := 4 if initial else 2
	var guard := 0
	while tasks.size() < want and guard < 20:
		guard += 1
		var t: Dictionary = pool.pop_back()
		if t.is_empty():
			break
		var exists := false
		for cur in tasks:
			if cur["id"] == t["id"]:
				exists = true
				break
		if exists:
			continue
		t = t.duplicate(true)
		t["accepted"] = false
		t["expires_day"] = day + 3
		tasks.append(t)
	EventBus.task_board_changed.emit()


func accept_task(task_id: String) -> bool:
	for t in tasks:
		if t["id"] == task_id:
			t["accepted"] = true
			add_log("Задание принято: %s." % t["title"], "good")
			EventBus.task_board_changed.emit()
			return true
	return false


func get_task(task_id: String) -> Dictionary:
	for t in tasks:
		if str(t["id"]) == task_id:
			return t
	return {}


func objective_progress(task_id: String, loot: Dictionary) -> Dictionary:
	var t := get_task(task_id)
	var obj: Dictionary = t.get("objective", {})
	if obj.is_empty():
		return {"have": 0, "need": 0, "met": true, "name": "", "id": ""}
	var need := int(obj.get("amount", 0))
	var have := int(loot.get(str(obj.get("id", "")), 0))
	return {"have": have, "need": need, "met": have >= need,
		"name": str(obj.get("name", "")), "id": str(obj.get("id", ""))}


func is_objective_met(task_id: String, loot: Dictionary) -> bool:
	if task_id == "":
		return true
	return bool(objective_progress(task_id, loot).get("met", true))


func complete_task(task_id: String, success: bool) -> void:
	for i in range(tasks.size()):
		var t: Dictionary = tasks[i]
		if t["id"] != task_id:
			continue
		if success:
			add_resources(t["reward"])
			completed_tasks.append(t)
			flags["raids_done"] = int(flags.get("raids_done", 0)) + 1
			add_log("Задание выполнено: %s." % t["title"], "good")
		else:
			add_log("Задание провалено: %s." % t["title"], "warn")
		tasks.remove_at(i)
		EventBus.task_board_changed.emit()
		return


## Здоровье и боезапас начальника — общие для бункера и вылазки.
func player_health() -> float:
	return clampf(float(player_state.get("health", 100.0)), 1.0, 100.0)


func heal_player(amount: float) -> float:
	var before := player_health()
	player_state["health"] = minf(100.0, before + amount)
	return player_health() - before


func add_player_ammo(amount: int) -> int:
	var before := int(player_state.get("reserve", 72))
	player_state["reserve"] = clampi(before + amount, 0, PLAYER_MAX_RESERVE)
	return int(player_state["reserve"]) - before


## Итог вылазки. Успех: груз в ресурсы, контракт закрыт.
## Провал: лут потерян, но прогресс сохранён — свои находят и лечат (время + медикаменты).
func apply_raid_result(success: bool, loot: Dictionary, task_id: String, reason: String, objective_met := true, personal := false) -> void:
	var report := ""
	if success:
		if not loot.is_empty():
			if personal:
				add_personal_loot(loot)
			else:
				add_resources(loot)
			var parts: Array[String] = []
			for id in loot:
				parts.append("+%d %s" % [int(loot[id]), str(DataDB.RESOURCES.get(id, {}).get("short", id))])
			report = ("ГРУЗ В РЮКЗАКЕ · " if personal else "ГРУЗ ВЫГРУЖЕН · ") + "  ".join(parts)
		if task_id != "":
			if objective_met:
				complete_task(task_id, true)
			else:
				add_log("Контракт не закрыт: нужный груз не найден, листы остались на доске.", "warn")
				report = "ЦЕЛЬ НЕ НАЙДЕНА · КОНТРАКТ НЕ ЗАКРЫТ"
		else:
			flags["raids_done"] = int(flags.get("raids_done", 0)) + 1
			add_log("Вылазка завершена. Состав вернулся с грузом.", "good")
		flags["raids_won"] = int(flags.get("raids_won", 0)) + 1
		if report == "":
			report = "ГРУЗ ВЫГРУЖЕН"
	else:
		if task_id != "":
			complete_task(task_id, false)
		flags["raids_lost"] = int(flags.get("raids_lost", 0)) + 1
		match reason:
			"death":
				report = "ВАС НАШЛИ СВОИ · ЛУТ ПОТЕРЯН"
				add_log("Вас нашли у путей и доставили в бункер. Снаряжение осталось там.", "warn")
			"timeout":
				report = "СОСТАВ УШЁЛ БЕЗ ВАС"
				add_log("Состав ушёл без вас. Пришлось возвращаться пешком.", "warn")
			"abort":
				report = "ВЫЛАЗКА ПРЕРВАНА"
				add_log("Вылазка прервана до погрузки.", "warn")
			_:
				report = "ГРУЗА НЕТ"
				add_log("Вы вернулись с пустыми руками.", "warn")
		# Пока вас искали и лечили, бункер жил: время идёт, лечение тратит медикаменты.
		advance_hours(6)
		if float(resources.get("medicine", 0)) >= 2.0:
			spend({"medicine": 2})
		if reason == "death":
			# Очнулись в лазарете, но раны ещё дают о себе знать.
			player_state["health"] = 45.0
	flags["raid_report"] = report


# ---------------------------------------------------------------------------
# Журнал
# ---------------------------------------------------------------------------
func add_log(text: String, kind := "info") -> void:
	log_lines.append({"day": day, "hour": hour, "text": text, "kind": kind})
	if log_lines.size() > 120:
		log_lines.pop_front()
	EventBus.log_added.emit(text, kind)


# ---------------------------------------------------------------------------
# Сохранение
# ---------------------------------------------------------------------------
## Снимок мира для гостя кооператива. Журнал не шлём: тосты приходят
## отдельными сообщениями, а 120 строк в каждом кадре — лишний трафик.
func snapshot_dict() -> Dictionary:
	var d := to_dict()
	d.erase("log_lines")
	# Здоровье, патроны, рюкзак и снаряжение — личные. Хозяин не должен
	# перезаписывать ими состояние гостя.
	d.erase("player_state")
	d.erase("carried_items")
	d.erase("personal_loot")
	d.erase("equipment")
	return d


## Применяет снимок мира на машине гостя. Симуляция остаётся выключенной,
## а личные здоровье/патроны сохраняются локальными.
func apply_snapshot(data: Dictionary, seed_personal := false) -> void:
	var personal := player_state.duplicate(true)
	var personal_carry := carried_items.duplicate(true)
	var personal_loot_saved := personal_loot.duplicate(true)
	var personal_equipment := equipment.duplicate(true)
	from_dict(data)
	player_state = personal
	carried_items = personal_carry
	personal_loot = personal_loot_saved
	equipment = personal_equipment
	# Первый снимок: у гостя ещё нет своего стартового набора (он личный и
	# не входит в общий мир). Даём тот же старт, что и хозяину, один раз.
	if seed_personal and carried_items.is_empty():
		carried_items = START_CARRY.duplicate()
	sim_enabled = false
	is_running = false


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION, "day": day, "hour": hour,
		"resources": resources.duplicate(true),
		"modules": modules.duplicate(true),
		"people": people.duplicate(true),
		"squad": squad.duplicate(),
		"tasks": tasks.duplicate(true),
		"completed_tasks": completed_tasks.duplicate(true),
		"train": train.duplicate(true),
		"log_lines": log_lines.duplicate(true),
		"flags": flags.duplicate(true),
		"player_state": player_state.duplicate(true),
		"stash": stash.duplicate(true),
		"carried_items": carried_items.duplicate(true),
		"personal_loot": personal_loot.duplicate(true),
		"equipment": equipment.duplicate(true),
		"weather": weather,
		"temperature": temperature,
		"pet": pet.duplicate(true),
		"farm": farm.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	day = int(data.get("day", 1))
	hour = int(data.get("hour", 7))
	resources = data.get("resources", {}).duplicate(true)
	modules = data.get("modules", {}).duplicate(true)
	people = data.get("people", []).duplicate(true)
	squad = Array(data.get("squad", [])).duplicate()
	if not data.has("squad"):
		squad = _default_squad_ids()
	tasks = data.get("tasks", []).duplicate(true)
	completed_tasks = data.get("completed_tasks", []).duplicate(true)
	train = data.get("train", {}).duplicate(true)
	if not train.has("condition"):
		train["condition"] = 92.0
	if not train.has("fuel"):
		train["fuel"] = 70.0
	if not train.has("name"):
		train["name"] = "«Гвоздь»"
	log_lines = data.get("log_lines", []).duplicate(true)
	flags = data.get("flags", {}).duplicate(true)
	var ps: Dictionary = data.get("player_state", {})
	player_state = {
		"health": clampf(float(ps.get("health", 100.0)), 1.0, 100.0),
		"ammo": clampi(int(ps.get("ammo", PLAYER_MAG)), 0, PLAYER_MAG),
		"reserve": clampi(int(ps.get("reserve", 72)), 0, PLAYER_MAX_RESERVE),
	}
	stash = data.get("stash", {}).duplicate(true)
	carried_items = data.get("carried_items", {}).duplicate(true)
	personal_loot = data.get("personal_loot", {}).duplicate(true)
	equipment = data.get("equipment", {"weapon": "weapon_rifle", "armor": ""}).duplicate(true)
	weather = str(data.get("weather", "clear"))
	temperature = float(data.get("temperature", 14.0))
	pet = data.get("pet", {
		"name": "Ржавый", "species": "dog", "adopted": true,
		"hunger": 45.0, "loyalty": 65.0, "alive": true,
	}).duplicate(true)
	farm = data.get("farm", {}).duplicate(true)
	if not farm.has("plots") or (farm["plots"] as Array).is_empty():
		farm["plots"] = [
			{"state": "empty", "growth": 0.0},
			{"state": "empty", "growth": 0.0},
			{"state": "empty", "growth": 0.0},
		]
	for key in ["chem_progress", "chem_active", "chem_ready", "heat"]:
		if not farm.has(key):
			farm[key] = 0.0 if key == "chem_progress" else false if key.begins_with("chem") else 0
	# обратная совместимость: гарантируем поля
	for id in DataDB.MODULES:
		if not modules.has(id):
			modules[id] = {"level": 1, "workers": [], "condition": 1.0}
		modules[id]["workers"] = Array(modules[id].get("workers", []))
		modules[id]["level"] = int(modules[id].get("level", 1))
		modules[id]["condition"] = float(modules[id].get("condition", 1.0))
	for p in people:
		p["health"] = float(p.get("health", 100.0))
		p["morale"] = float(p.get("morale", 70.0))
		p["module"] = str(p.get("module", ""))
	# Чистим отряд от устаревших/дублирующихся id
	var clean: Array = []
	for pid in squad:
		if clean.size() >= MAX_SQUAD:
			break
		if not clean.has(pid) and get_person(str(pid)) != null:
			clean.append(pid)
	squad = clean
	_emit_all()
	is_running = true
	EventBus.game_loaded.emit()
