class_name ContentPlan
extends RefCounted
## Каталог контента: локации и оружие из res://data/*.json.
## JSON задаёт имена, категории и дизайнерские заметки; играбельные маршруты
## и лут-таблицы живут в DataDB.LOCATIONS. ContentPlan проверяет схему и
## согласованность каталога с игрой на старте и в тестах.

const PATHS := {
	"locations": "res://data/locations.json",
	"melee": "res://data/weapons_melee.json",
	"firearms": "res://data/weapons_firearms.json",
}

static var _cache: Dictionary = {}


static func _read(path: String) -> Dictionary:
	if _cache.has(path):
		return _cache[path]
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	var out: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	_cache[path] = out
	return out


static func reset_cache() -> void:
	_cache.clear()


static func locations() -> Array:
	return _read(PATHS["locations"]).get("locations", [])


static func melee_weapons() -> Array:
	return _read(PATHS["melee"]).get("weapons", [])


static func firearms() -> Dictionary:
	var d := _read(PATHS["firearms"])
	return {
		"categories": d.get("categories", []),
		"weapons": d.get("weapons", []),
	}


## Возвращает список проблем. Пустой список — данные согласованы.
static func validate() -> Array[String]:
	var errors: Array[String] = []

	var loc_ids := {}
	for loc in locations():
		if typeof(loc) != TYPE_DICTIONARY:
			errors.append("location is not an object")
			continue
		var id := str(loc.get("id", ""))
		var name := str(loc.get("name", ""))
		if id == "":
			errors.append("location without id")
		elif loc_ids.has(id):
			errors.append("duplicate location id: " + id)
		loc_ids[id] = true
		if name == "":
			errors.append("location without name: " + id)
		if not loc.has("loot") or typeof(loc["loot"]) != TYPE_ARRAY:
			errors.append("location loot is not an array: " + id)
		else:
			for item in loc["loot"]:
				if not DataDB.RESOURCES.has(str(item)):
					errors.append("unknown loot id: %s (%s)" % [str(item), id])
		var risk := int(loc.get("risk", 0))
		if risk < 1 or risk > 3:
			errors.append("location risk out of range: %s (%d)" % [id, risk])
		# Каталог и играбельная запись должны совпадать по имени и риску:
		# иначе JSON и DataDB расходятся, а игрок видит старое название.
		if not DataDB.LOCATIONS.has(id):
			errors.append("location missing from DataDB: " + id)
		else:
			var db: Dictionary = DataDB.LOCATIONS[id]
			if str(db.get("name", "")) != name:
				errors.append("location name mismatch: " + id)
			if int(db.get("risk", 0)) != risk:
				errors.append("location risk mismatch: " + id)
			var landmark := str(db.get("landmark", ""))
			if not ["warehouse", "crane", "rift", "garage", "shop", "houses", "factory"].has(landmark):
				errors.append("unknown landmark: %s (%s)" % [landmark, id])
			for key in db.get("loot_table", {}):
				if not DataDB.RESOURCES.has(str(key)):
					errors.append("unknown loot_table id: %s (%s)" % [str(key), id])

	var melee_ids := {}
	for w in melee_weapons():
		if typeof(w) != TYPE_DICTIONARY:
			errors.append("melee weapon is not an object")
			continue
		var id := str(w.get("id", ""))
		if id == "":
			errors.append("melee weapon without id")
		elif melee_ids.has(id):
			errors.append("duplicate melee id: " + id)
		melee_ids[id] = true
		if str(w.get("name", "")) == "":
			errors.append("melee weapon without name: " + id)

	var fdata := firearms()
	var cat_ids := {}
	for c in fdata["categories"]:
		if typeof(c) != TYPE_DICTIONARY:
			errors.append("firearm category is not an object")
			continue
		var cid := str(c.get("id", ""))
		if cid == "":
			errors.append("firearm category without id")
		cat_ids[cid] = true

	var gun_ids := {}
	for w in fdata["weapons"]:
		if typeof(w) != TYPE_DICTIONARY:
			errors.append("firearm is not an object")
			continue
		var id := str(w.get("id", ""))
		if id == "":
			errors.append("firearm without id")
		elif gun_ids.has(id):
			errors.append("duplicate firearm id: " + id)
		gun_ids[id] = true
		if str(w.get("name", "")) == "":
			errors.append("firearm without name: " + id)
		var cat := str(w.get("category", ""))
		if not cat_ids.has(cat):
			errors.append("unknown firearm category: %s (%s)" % [cat, id])

	return errors
