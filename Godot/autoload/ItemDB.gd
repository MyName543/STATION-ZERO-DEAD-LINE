extends Node
## ItemDB — статические описания предметов. Никакого состояния: только данные.
## Предметы лежат в res://data/items.json, чтобы их можно было править без кода.

const PATH := "res://data/items.json"

## Запасной набор, если JSON не попал в сборку. Игра не должна оставаться
## без предметов из-за одного отсутствующего файла.
const FALLBACK := {
	"medkit": {"name": "Аптечка", "kind": "consumable", "weight": 1.2, "value": 18,
		"heal": 40.0, "color": "#b44b3a", "desc": "Перевязка и обезболивающее."},
	"food_pack": {"name": "Сухой паёк", "kind": "consumable", "weight": 0.8, "value": 6,
		"food": 8.0, "color": "#c9a05a", "desc": "Калории для долгой смены."},
	"water_can": {"name": "Фляга воды", "kind": "consumable", "weight": 1.0, "value": 5,
		"water": 10.0, "color": "#4b9b97", "desc": "Чистая вода в помятой фляге."},
	"ammo_box": {"name": "Патроны 5.56", "kind": "consumable", "weight": 0.9, "value": 14,
		"ammo": 24, "color": "#d99a34", "desc": "Двадцать четыре патрона в резерв."},
	"pet_food": {"name": "Корм для собаки", "kind": "consumable", "weight": 0.5, "value": 4,
		"pet_food": 35.0, "color": "#a98b5e", "desc": "Собака будет довольна."},
	"seeds": {"name": "Семена", "kind": "material", "weight": 0.1, "value": 3,
		"color": "#7fa05f", "desc": "Грядки без семян — просто земля."},
	"chem_base": {"name": "Химическая основа", "kind": "material", "weight": 0.6, "value": 12,
		"color": "#8f6cf0", "desc": "Сырьё для подпольной лаборатории."},
	"stimulant": {"name": "Стимулятор «Пыль»", "kind": "valuable", "weight": 0.2, "value": 55,
		"illegal": true, "color": "#c06ad9", "desc": "Товар, за который платят и которым рискуют."},
	"scrap": {"name": "Лом", "kind": "material", "weight": 0.7, "value": 2,
		"color": "#8e8878", "desc": "Металл, из которого можно что-то собрать."},
	"armor_plate": {"name": "Бронепластина", "kind": "armor", "weight": 5.5, "value": 45,
		"protection": 0.18, "color": "#5f6f72", "desc": "Тяжёлая, но держит удар."},
	"weapon_pistol": {"name": "Пистолет «Клещ»", "kind": "weapon", "weight": 2.4, "value": 35,
		"damage": 22.0, "mag": 12, "color": "#b08a4a", "desc": "Лёгкий и быстрый."},
	"weapon_shotgun": {"name": "Дробовик «Гвоздь»", "kind": "weapon", "weight": 4.2, "value": 58,
		"damage": 48.0, "mag": 6, "color": "#9a5a3a", "desc": "Для близких разговоров."},
	"weapon_rifle": {"name": "Винтовка «Ветер»", "kind": "weapon", "weight": 3.6, "value": 52,
		"damage": 34.0, "mag": 24, "color": "#7f8f72", "desc": "Штатная винтовка начальника."},
}

var ITEMS: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	ITEMS = FALLBACK.duplicate(true)
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	for id in parsed:
		var row = parsed[id]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var merged: Dictionary = ITEMS.get(id, {}).duplicate(true)
		for key in row:
			merged[key] = row[key]
		ITEMS[id] = merged


func has_item(id: String) -> bool:
	return ITEMS.has(id)


func get_item(id: String) -> Dictionary:
	return ITEMS.get(id, {})


func item_name(id: String) -> String:
	return str(get_item(id).get("name", id))


func item_kind(id: String) -> String:
	return str(get_item(id).get("kind", "material"))


func item_weight(id: String) -> float:
	return float(get_item(id).get("weight", 0.1))


func item_color(id: String) -> Color:
	return Color(str(get_item(id).get("color", "#ded7c6")))


func item_value(id: String) -> float:
	return float(get_item(id).get("value", 0.0))


func max_stack(id: String) -> int:
	return int(get_item(id).get("stack", 99))


func is_illegal(id: String) -> bool:
	return bool(get_item(id).get("illegal", false))


func items_of_kind(kind: String) -> Array[String]:
	var out: Array[String] = []
	for id in ITEMS:
		if str(ITEMS[id].get("kind", "")) == kind:
			out.append(str(id))
	out.sort()
	return out


## Специальный предмет из контейнера. Ресурсы катятся отдельно, поэтому
## предметы — редкая, но заметная добавка к добыче.
func roll_special(route: Dictionary) -> Dictionary:
	var risk := int(route.get("risk", 1))
	var pool: Array[String] = ["pet_food", "food_pack", "water_can", "scrap"]
	if risk >= 2:
		pool += ["medkit", "ammo_box", "seeds"]
	if risk >= 3:
		pool += ["armor_plate", "weapon_pistol", "weapon_shotgun"]
	if str(route.get("landmark", "")).begins_with("rift"):
		pool += ["chem_base", "stimulant"]
	if pool.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if rng.randf() > 0.42:
		return {}
	var id: String = pool[rng.randi_range(0, pool.size() - 1)]
	return {"id": id, "count": 1}
