extends Node
## Сохранение и загрузка. JSON в user:// — читаемо, удобно для отладки.
## Атомарная запись: сначала .tmp, затем переименование.

const SAVE_PATH := "user://station_zero_save.json"
const SAVE_TMP := "user://station_zero_save.tmp"

signal saved(ok: bool, autosave: bool)
signal loaded(ok: bool)


func save_game(autosave := false) -> bool:
	if not GameState.has_active_game():
		return false
	if not Coop.can_save():
		EventBus.log_added.emit("В совместной смене сохранение ведёт хозяин сеанса.", "hint")
		return false
	var payload := {
		"game": "STATION ZERO: DEAD LINE",
		"saved_at": Time.get_datetime_string_from_system(),
		"data": GameState.to_dict(),
	}
	var text := JSON.stringify(payload, "\t")
	var f := FileAccess.open(SAVE_TMP, FileAccess.WRITE)
	if f == null:
		push_error("Save: cannot open temp file")
		saved.emit(false, autosave)
		return false
	f.store_string(text)
	f.close()
	var err := DirAccess.rename_absolute(SAVE_TMP, SAVE_PATH)
	if err != OK:
		# На некоторых платформах переименование с заменой не работает.
		DirAccess.remove_absolute(SAVE_PATH)
		err = DirAccess.rename_absolute(SAVE_TMP, SAVE_PATH)
	if err != OK:
		push_error("Save: rename failed %s" % err)
		saved.emit(false, autosave)
		return false
	if not autosave:
		EventBus.log_added.emit("Игра сохранена.", "system")
	saved.emit(true, autosave)
	return true


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func load_game() -> bool:
	if not has_save():
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Save: corrupt JSON")
		return false
	var data: Dictionary = parsed.get("data", {})
	if data.is_empty():
		return false
	GameState.from_dict(data)
	loaded.emit(true)
	EventBus.log_added.emit("Сохранение загружено: сутки %d, %02d:00." % [GameState.day, GameState.hour], "system")
	return true


func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(SAVE_PATH)
