extends Node
## Статические данные игры: ресурсы, модули, люди, задания, локации.
## Здесь нет состояния — только описания, чтобы UI и симуляция читали одно и то же.

const RESOURCE_IDS := ["food", "water", "energy", "materials", "medicine",
	"crystals", "components", "data"]

const RESOURCES := {
	"food": {"name": "Еда", "short": "ЕДА", "color": Color("#c8a15a")},
	"water": {"name": "Вода", "short": "ВОДА", "color": Color("#5aa9c8")},
	"energy": {"name": "Энергия", "short": "ЭНЕР", "color": Color("#e0b34a")},
	"materials": {"name": "Материалы", "short": "МАТ", "color": Color("#9a8f7a")},
	"medicine": {"name": "Медикаменты", "short": "МЕД", "color": Color("#b86a6a")},
	"crystals": {"name": "Кристаллы", "short": "КРИС", "color": Color("#9370c8")},
	"components": {"name": "Компоненты", "short": "КОМП", "color": Color("#7aa07a")},
	"data": {"name": "Данные", "short": "ДАНН", "color": Color("#6a9aa0")},
}

const RARE := ["crystals", "components", "data"]

## Модули бункера. prod — ресурс и выработка за час на уровень при 1 работнике.
const MODULES := {
	"housing": {
		"name": "Жилой отсек", "desc": "Койки, шкафчики, тепло. Вместимость и мораль.",
		"max_level": 5, "prod": {}, "consume": {"energy": 0.10},
		"capacity": 4, "cost": {"materials": 30, "components": 2}, "worker_slots": 0,
	},
	"farm": {
		"name": "Ферма", "desc": "Гидропоника под лампами. Требует воды и рук.",
		"max_level": 5, "prod": {"food": 1.25}, "consume": {"energy": 0.55, "water": 0.25},
		"cost": {"materials": 25, "components": 1}, "worker_slots": 2,
	},
	"water": {
		"name": "Очиститель воды", "desc": "Фильтры и насос. Даёт воду, ест энергию.",
		"max_level": 5, "prod": {"water": 1.75}, "consume": {"energy": 0.85},
		"cost": {"materials": 28, "components": 2}, "worker_slots": 1,
	},
	"generator": {
		"name": "Генератор", "desc": "Дизель. Топливо — материалы со склада.",
		"max_level": 5, "prod": {"energy": 5.0}, "consume": {"materials": 0.40},
		"cost": {"materials": 32, "components": 2}, "worker_slots": 1,
	},
	"workshop": {
		"name": "Мастерская", "desc": "Ремонт, разборка, крафт. Медленно возвращает материалы.",
		"max_level": 5, "prod": {"materials": 0.55}, "consume": {"energy": 0.45},
		"cost": {"materials": 35, "components": 3}, "worker_slots": 1,
	},
	"medbay": {
		"name": "Медотсек", "desc": "Лечит людей и вас. Расходует медикаменты.",
		"max_level": 5, "prod": {}, "consume": {"energy": 0.40, "medicine": 0.04},
		"cost": {"materials": 30, "medicine": 4, "components": 2}, "worker_slots": 1,
	},
	"storage": {
		"name": "Склад", "desc": "Вместимость и порядок. Без него ресурсы теряются.",
		"max_level": 5, "prod": {}, "consume": {"energy": 0.05},
		"cost": {"materials": 22, "components": 1}, "worker_slots": 0,
	},
	"defense": {
		"name": "Оборона", "desc": "Турели, баррикады, наблюдатели на стенах.",
		"max_level": 5, "prod": {}, "consume": {"energy": 0.25, "materials": 0.05},
		"cost": {"materials": 40, "components": 4}, "worker_slots": 1,
	},
}

const MODULE_ORDER := ["generator", "water", "farm", "workshop", "medbay",
	"housing", "storage", "defense"]

## Рабочие модули — куда можно ставить человека.
const WORK_MODULES := ["farm", "water", "generator", "workshop", "medbay", "defense"]

const ROLES := {
	"mechanic": {"name": "Механик", "skill": "mechanics"},
	"medic": {"name": "Медик", "skill": "medicine"},
	"guard": {"name": "Охранник", "skill": "combat"},
	"farmer": {"name": "Фермер", "skill": "farming"},
	"engineer": {"name": "Инженер", "skill": "mechanics"},
	"cook": {"name": "Повар", "skill": "cooking"},
	"teacher": {"name": "Учитель", "skill": "morale"},
}

## Стартовый состав — с именами и короткой историей, а не «юнит №1».
const START_PEOPLE := [
	{"name": "Марта Ковач", "role": "mechanic", "skill": 4,
		"bio": "Держит генератор дольше, чем он должен работать. Верит в запасные части."},
	{"name": "Тимур Асланов", "role": "guard", "skill": 3,
		"bio": "Бывший охранник депо. Говорит мало, проверяет замки дважды."},
	{"name": "Лена Ветрова", "role": "medic", "skill": 3,
		"bio": "Держит аптеку в старом шкафчике для инструментов. Считает каждый бинт."},
	{"name": "Олег Дуб", "role": "farmer", "skill": 2,
		"bio": "Выращивает зелень под лампами и утверждает, что это лучше, чем мясо."},
	{"name": "Соня Райх", "role": "engineer", "skill": 2,
		"bio": "Читает старые чертежи поезда как книги. Ей девятнадцать."},
]

## Стартовые модули и уровни.
const START_MODULES := {
	"housing": 2, "farm": 1, "water": 1, "generator": 1,
	"workshop": 1, "medbay": 1, "storage": 1, "defense": 1,
}

## Стартовые работники: человек -> модуль.
const START_ASSIGN := {
	"Марта Ковач": "generator",
	"Тимур Асланов": "defense",
	"Лена Ветрова": "medbay",
	"Олег Дуб": "farm",
	"Соня Райх": "water",
}

## Задания доски. reward — ресурсы, risk — 1..3.
const TASKS := [
	{"id": "t_supply", "title": "Разбитый состав на ветке",
		"giver": "Диспетчерская", "risk": 1, "location": "warehouse",
		"desc": "На запасном пути стоит товарный вагон. Нужно вскрыть и вывезти всё, что уцелело.",
		"reward": {"materials": 28, "components": 2, "food": 6}, "minutes": 3,
		"objective": {"id": "components", "amount": 3, "name": "Компоненты"}},
	{"id": "t_medicine", "title": "Аптека у переезда",
		"giver": "Лена Ветрова", "risk": 2, "location": "shop",
		"desc": "В разбитом здании остался шкаф с медикаментами. Возможно, там уже кто-то есть.",
		"reward": {"medicine": 8, "data": 1}, "minutes": 4,
		"objective": {"id": "medicine", "amount": 4, "name": "Медикаменты"}},
	{"id": "t_scrap", "title": "Сортировочная горка",
		"giver": "Марта Ковач", "risk": 2, "location": "sorting_hill",
		"desc": "Нужны рельсы, крепления и медный кабель. Рейдеры тоже знают это место.",
		"reward": {"materials": 40, "components": 3}, "minutes": 4,
		"objective": {"id": "materials", "amount": 25, "name": "Материалы"}},
	{"id": "t_signal", "title": "Сигнал с шестого пути",
		"giver": "Неизвестный", "risk": 3, "location": "rift_edge",
		"desc": "Автоматический передатчик повторяет один и тот же код. Проверить, кто его включил.",
		"reward": {"data": 3, "crystals": 1, "components": 2}, "minutes": 5,
		"objective": {"id": "data", "amount": 2, "name": "Данные"}},
	{"id": "t_food", "title": "Теплицы совхоза",
		"giver": "Олег Дуб", "risk": 1, "location": "houses",
		"desc": "Стекло побито, но грядки живы. Собрать урожай до темноты.",
		"reward": {"food": 22, "water": 8}, "minutes": 3,
		"objective": {"id": "food", "amount": 15, "name": "Еда"}},
]

## Локации вылазок. Все записи играбельны: маршрут, лут-таблица и тип
## площадки читаются Expedition. `landmark` выбирает силуэт локации,
## `containers` — число контейнеров, `loot_table` — [минимум, максимум, шанс].
const LOCATIONS := {
	"depot_yard": {
		"name": "Станция «Угольная»", "subtitle": "Северный переезд · безопасный сектор",
		"risk": 1, "loot": 3, "containers": 10, "landmark": "warehouse",
		"reward": {"materials": 14, "food": 4},
		"desc": "Ржавые пути, пустые платформы и склад, который ещё не разобрали.",
		"loot_table": {
			"materials": [3, 8, 1.0], "food": [1, 3, 0.6],
			"water": [1, 2, 0.5], "components": [1, 1, 0.2],
		},
	},
	"sorting_hill": {
		"name": "Сортировочная горка", "subtitle": "Западный узел · рискованный сектор",
		"risk": 2, "loot": 5, "containers": 12, "landmark": "crane",
		"reward": {"materials": 26, "components": 2},
		"desc": "Лабиринт вагонов и кранов. Хороший лут, плохая видимость.",
		"loot_table": {
			"materials": [4, 10, 1.0], "components": [1, 2, 0.55],
			"medicine": [1, 1, 0.35], "food": [1, 2, 0.4],
		},
	},
	"rift_edge": {
		"name": "Кромка разлома", "subtitle": "Аномальная зона · высокий риск",
		"risk": 3, "loot": 6, "containers": 11, "landmark": "rift",
		"reward": {"crystals": 2, "data": 2, "components": 3},
		"desc": "Рельсы здесь изгибаются вверх. Свет приходит с задержкой.",
		"loot_table": {
			"crystals": [1, 2, 1.0], "data": [1, 2, 0.65],
			"components": [1, 3, 0.7], "materials": [2, 5, 0.3],
		},
	},
	"gas_station": {
		"name": "Заправка", "subtitle": "Северная трасса · топливо и инструмент",
		"risk": 2, "loot": 4, "containers": 11, "landmark": "garage",
		"reward": {"energy": 10, "components": 2},
		"desc": "Колонки сухие, но в подсобке осталось топливо и кое-какой инструмент.",
		"loot_table": {
			"energy": [2, 5, 1.0], "components": [1, 2, 0.5],
			"materials": [1, 4, 0.6],
		},
	},
	"shop": {
		"name": "Магазин", "subtitle": "Придорожный магазин · еда и медикаменты",
		"risk": 1, "loot": 3, "containers": 10, "landmark": "shop",
		"reward": {"food": 8, "medicine": 3},
		"desc": "Полки перевёрнуты, зато склад за кассой почти не тронут.",
		"loot_table": {
			"food": [2, 5, 1.0], "medicine": [1, 2, 0.5],
			"materials": [1, 3, 0.5],
		},
	},
	"mall": {
		"name": "Торговый центр", "subtitle": "Три этажа · высокий риск",
		"risk": 3, "loot": 6, "containers": 13, "landmark": "factory",
		"reward": {"materials": 20, "food": 6, "medicine": 2},
		"desc": "Пустые витрины и эхо шагов в атриуме. Кто-то ещё ходит по этажам.",
		"loot_table": {
			"materials": [3, 7, 1.0], "food": [2, 5, 0.6],
			"medicine": [1, 3, 0.45], "components": [1, 2, 0.4],
		},
	},
	"police_station": {
		"name": "Полицейский участок", "subtitle": "Участок · оружейная",
		"risk": 3, "loot": 6, "containers": 12, "landmark": "shop",
		"reward": {"components": 4, "materials": 12, "medicine": 2},
		"desc": "Оружейная вскрыта, но патроны и снаряжение ещё остались.",
		"loot_table": {
			"components": [2, 4, 1.0], "materials": [2, 6, 0.7],
			"medicine": [1, 2, 0.4],
		},
	},
	"post_office": {
		"name": "Почта", "subtitle": "Почтовый узел · документы",
		"risk": 2, "loot": 4, "containers": 10, "landmark": "shop",
		"reward": {"data": 2, "materials": 8},
		"desc": "Мешки с письмами и посылками. Часть так и не дошла до адресатов.",
		"loot_table": {
			"data": [1, 2, 0.7], "materials": [1, 3, 1.0],
			"components": [1, 1, 0.35],
		},
	},
	"houses": {
		"name": "Дома", "subtitle": "Жилой сектор · кладовки",
		"risk": 1, "loot": 3, "containers": 11, "landmark": "houses",
		"reward": {"food": 10, "water": 6},
		"desc": "Печи остыли, но в кладовках осталась еда и вода.",
		"loot_table": {
			"food": [2, 4, 1.0], "water": [1, 3, 0.8],
			"materials": [1, 2, 0.5],
		},
	},
	"warehouse": {
		"name": "Склад", "subtitle": "Складской терминал · компоненты",
		"risk": 2, "loot": 5, "containers": 11, "landmark": "warehouse",
		"reward": {"components": 4, "materials": 16},
		"desc": "Ящики, крепления и медный кабель. Всё, что нужно мастерской.",
		"loot_table": {
			"components": [2, 4, 1.0], "materials": [3, 7, 0.8],
		},
	},
	"factory": {
		"name": "Завод", "subtitle": "Цеха · высокий риск",
		"risk": 3, "loot": 6, "containers": 13, "landmark": "factory",
		"reward": {"components": 6, "materials": 18, "data": 1},
		"desc": "Станки стоят, в цехах пахнет маслом и гарью. Где-то гудит генератор.",
		"loot_table": {
			"components": [3, 5, 1.0], "materials": [3, 6, 0.7],
			"data": [1, 1, 0.3],
		},
	},
	"car_dealership": {
		"name": "Автосалон", "subtitle": "Витрина и боксы · запчасти",
		"risk": 3, "loot": 6, "containers": 11, "landmark": "garage",
		"reward": {"components": 3, "materials": 12, "energy": 4},
		"desc": "Стёкла выбиты, в боксах — инструмент, канистры и запчасти.",
		"loot_table": {
			"components": [2, 4, 1.0], "materials": [2, 5, 0.7],
			"energy": [1, 3, 0.5],
		},
	},
	"moto_dealership": {
		"name": "Мотосалон", "subtitle": "Тесный зал · склад",
		"risk": 3, "loot": 5, "containers": 10, "landmark": "garage",
		"reward": {"components": 3, "materials": 10, "energy": 3},
		"desc": "Тесный зал, запчасти на стеллажах и канистры в подсобке.",
		"loot_table": {
			"components": [2, 4, 1.0], "materials": [2, 4, 0.7],
			"energy": [1, 2, 0.5],
		},
	},
}



## Оружейные каталоги из res://data. Заполняются в _ready, чтобы данные
## оставались в JSON, а интерфейс читал один источник.
var MELEE_WEAPONS: Array = []
var FIREARM_CATEGORIES: Array = []
var FIREARMS: Array = []


func _ready() -> void:
	MELEE_WEAPONS = ContentPlan.melee_weapons()
	var f := ContentPlan.firearms()
	FIREARM_CATEGORIES = f.get("categories", [])
	FIREARMS = f.get("weapons", [])


func weapon_category_name(id: String) -> String:
	for c in FIREARM_CATEGORIES:
		if str(c.get("id", "")) == id:
			return str(c.get("name", id))
	return id


func firearms_in_category(id: String) -> Array:
	var out: Array = []
	for w in FIREARMS:
		if str(w.get("category", "")) == id:
			out.append(w)
	return out


func get_resource_name(id: String) -> String:
	return RESOURCES.get(id, {}).get("name", id)


func get_module_name(id: String) -> String:
	return MODULES.get(id, {}).get("name", id)


func get_role_name(id: String) -> String:
	return ROLES.get(id, {}).get("name", id)


func module_upgrade_cost(id: String, level: int) -> Dictionary:
	var base: Dictionary = MODULES[id]["cost"]
	var out := {}
	for key in base:
		out[key] = int(ceil(base[key] * (1.0 + level * 0.75)))
	if id != "medbay" and level >= 3:
		out["components"] = int(out.get("components", 0)) + level - 2
	return out
