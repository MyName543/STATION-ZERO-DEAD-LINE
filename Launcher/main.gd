extends Control
## Лаунчер: запуск игры и бесплатные обновления через GitHub Releases.
## Никакого своего сервера: публичный репозиторий + релизы = бесплатный хостинг.
##
## Безопасность обновления:
##   1. Из релиза скачивается manifest.json.
##   2. Манифест содержит версию, SHA-256 архива и SHA-256 каждого файла.
##   3. Архив скачивается во временную папку и проверяется по хешу.
##   4. Каждый файл распаковывается в staging и сверяется по хешу.
##   5. Только после этого файлы заменяются в папке игры.
## Непроверенный архив никогда не распаковывается поверх игры.

const CONFIG_PATH := "launcher_config.json"
const DEFAULT_REPO := ""
const ACCENT := Color("#d99a34")
const TEXT := Color("#ded7c6")
const DIM := Color("#8e8878")
const BG := Color("#0c0e0d")
const ERROR_COLOR := Color("#c46a55")
const OK_COLOR := Color("#9ab77a")
const UPDATE_DIR := "user://updates"
const MAX_UPDATE_BYTES := 2_147_483_648  # 2 ГБ — защита от zip-бомб

enum Mode { IDLE, CHECK, MANIFEST, ZIP }

var base_dir := ""
var game_exe := ""
var version_file := ""
var launcher_exe := "StationZeroLauncher.exe"
var repo := ""
var repo_api := ""
var current_version := "0.1.6"
var latest_version := ""
var manifest_asset := "manifest.json"
var auto_play_after_update := true

var http: HTTPRequest
var mode := Mode.IDLE
var checking := false
var updating := false
var _selftest := false

var manifest: Dictionary = {}
var zip_url := ""
var zip_name := ""
var zip_size := 0
var zip_sha := ""
var _manifest_url := ""
var _fallback_zip_url := ""
var _fallback_zip_name := ""
var _fallback_zip_size := 0

var _download_total := 0
var _speed := 0.0
var _speed_bytes := 0
var _speed_ms := 0
var _stall_ms := 0
var _last_got := -1
var _install_total := 0
var _install_done := 0

var status: Label
var version_label: Label
var play_button: Button
var check_button: Button
var update_button: Button
var progress: ProgressBar
var progress_label: Label


func _ready() -> void:
	base_dir = OS.get_executable_path().get_base_dir()
	# В редакторе exe лежит в Godot/, а игра — рядом с проектом.
	if not FileAccess.file_exists(base_dir.path_join("StationZero.exe")):
		var alt := ProjectSettings.globalize_path("res://").path_join("../Build")
		if FileAccess.file_exists(alt.path_join("StationZero.exe")):
			base_dir = alt.simplify_path()
	game_exe = base_dir.path_join("StationZero.exe")
	version_file = base_dir.path_join("version.txt")
	current_version = _read_version()
	_load_config()
	_build_ui()
	# Играть можно сразу, не дожидаясь ответа GitHub: проверка обновлений
	# идёт фоном и не должна превращать лаунчер в «подождите».
	_set_play_ready(true)

	http = HTTPRequest.new()
	http.timeout = 20.0
	http.request_completed.connect(_on_http_completed)
	add_child(http)

	# Автоматический прогон критика: лаунчер остаётся входом в игру,
	# но сам запускает тестовый проход и ждёт его завершения.
	if OS.get_cmdline_user_args().has("--critic-run"):
		_critic_run()
		return

	# Автономная проверка системы обновлений без сети и без правок игры.
	if OS.get_cmdline_user_args().has("--update-selftest"):
		await _update_selftest()
		return

	# Кадр лаунчера для визуальной проверки вёрстки без ручного скриншота.
	if OS.get_cmdline_user_args().has("--shot"):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := OS.get_environment("SZ_LAUNCHER_SHOT")
		if path == "":
			path = ProjectSettings.globalize_path("user://launcher_shot.png")
		get_viewport().get_texture().get_image().save_png(path)
		print("LAUNCHER SHOT: %s" % path)
		get_tree().quit(0)
		return

	await get_tree().create_timer(0.35).timeout
	_check_updates()


func _critic_run() -> void:
	if not FileAccess.file_exists(game_exe):
		printerr("CRITIC LAUNCH: не найден %s" % game_exe)
		get_tree().quit(2)
		return
	var pid := OS.create_process(game_exe, ["--headless", "--", "--critic-test"])
	if pid <= 0:
		printerr("CRITIC LAUNCH: не удалось запустить игру")
		get_tree().quit(3)
		return
	print("CRITIC LAUNCH: game pid=%d" % pid)
	while OS.is_process_running(pid):
		await get_tree().create_timer(0.25).timeout
	print("CRITIC LAUNCH: game finished")
	get_tree().quit(0)


# ---------------------------------------------------------------------------
# Конфигурация и версия
# ---------------------------------------------------------------------------
func _load_config() -> void:
	var path := base_dir.path_join(CONFIG_PATH)
	if not FileAccess.file_exists(path):
		# рядом с лаунчером в Build; в редакторе — в корне проекта
		path = ProjectSettings.globalize_path("res://").path_join(CONFIG_PATH)
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			var data = JSON.parse_string(f.get_as_text())
			if typeof(data) == TYPE_DICTIONARY:
				repo = str(data.get("repo", DEFAULT_REPO)).strip_edges()
				game_exe = base_dir.path_join(str(data.get("game_exe", "StationZero.exe")))
				launcher_exe = str(data.get("launcher_exe", "StationZeroLauncher.exe"))
				manifest_asset = str(data.get("manifest_asset", "manifest.json"))
				auto_play_after_update = bool(data.get("auto_play_after_update", true))
	if repo != "":
		repo_api = "https://api.github.com/repos/%s/releases/latest" % repo


func _read_version() -> String:
	if FileAccess.file_exists(version_file):
		var f := FileAccess.open(version_file, FileAccess.READ)
		if f:
			return f.get_as_text().strip_edges().trim_prefix("v").trim_prefix("V")
	return "0.1.6"


func _write_version(v: String) -> bool:
	var f := FileAccess.open(version_file, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(v)
	f.close()
	return true


# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var art := TextureRect.new()
	if ResourceLoader.exists("res://assets/bg_bunker.jpg"):
		art.texture = load("res://assets/bg_bunker.jpg")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.modulate = Color(1, 1, 1, 0.55)
	add_child(art)

	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.025, 0.022, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var grad_tex := GradientTexture2D.new()
	grad_tex.width = 256
	grad_tex.height = 8
	grad_tex.fill_from = Vector2(0, 0.5)
	grad_tex.fill_to = Vector2(1, 0.5)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0.02, 0.025, 0.022, 0.94), Color(0.02, 0.025, 0.022, 0.10)])
	grad_tex.gradient = grad
	var grad_rect := TextureRect.new()
	grad_rect.texture = grad_tex
	grad_rect.stretch_mode = TextureRect.STRETCH_SCALE
	grad_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(grad_rect)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 54)
	margin.add_theme_constant_override("margin_top", 42)
	margin.add_theme_constant_override("margin_right", 54)
	margin.add_theme_constant_override("margin_bottom", 38)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 0)
	margin.add_child(root)

	root.add_child(_label("БУНКЕР-ДЕПО «УГОЛЬНАЯ»  ·  СЕКТОР 07", 12, ACCENT))
	root.add_child(_space(10))
	root.add_child(_label("STATION ZERO", 46, TEXT))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 14)
	var dl := _label("DEAD LINE", 22, ACCENT)
	line.add_child(dl)
	var rule := ColorRect.new()
	rule.color = ACCENT
	rule.custom_minimum_size = Vector2(96, 2)
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(rule)
	root.add_child(line)
	root.add_child(_space(12))
	root.add_child(_label("Выживание, вылазки и бронепоезд.", 14, Color("#c9c2b0")))
	root.add_child(_label("Один начальник. Один состав. Один путь назад.", 13, DIM))

	root.add_child(_space(26))

	status = _label("Проверка сборки...", 13, DIM)
	root.add_child(status)
	root.add_child(_space(6))

	var vrow := HBoxContainer.new()
	vrow.add_theme_constant_override("separation", 12)
	version_label = _label("ВЕРСИЯ %s" % current_version, 11, DIM)
	version_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vrow.add_child(version_label)
	vrow.add_child(_spacer_h())
	var net := _label("ОБНОВЛЕНИЯ · GITHUB RELEASES", 10, DIM)
	net.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vrow.add_child(net)
	root.add_child(vrow)

	root.add_child(_space(16))

	progress = ProgressBar.new()
	progress.min_value = 0
	progress.max_value = 100
	progress.show_percentage = false
	progress.custom_minimum_size = Vector2(0, 6)
	progress.visible = false
	progress.add_theme_stylebox_override("background", _bar_style(Color("#232723")))
	progress.add_theme_stylebox_override("fill", _bar_style(ACCENT))
	root.add_child(progress)

	progress_label = _label("", 11, DIM)
	progress_label.visible = false
	root.add_child(progress_label)

	root.add_child(_spacer())

	# Одна группа действий справа внизу: второстепенное — слева от главного.
	# Так «Играть» всегда на одном месте, а кнопки не разъезжаются по краям.
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(buttons)

	buttons.add_child(_spacer_h())

	check_button = _button("ПРОВЕРИТЬ ОБНОВЛЕНИЯ", false, 40)
	check_button.custom_minimum_size = Vector2(214, 40)
	check_button.add_theme_font_size_override("font_size", 11)
	check_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check_button.pressed.connect(_check_updates)
	buttons.add_child(check_button)

	update_button = _button("ОБНОВИТЬ", true, 46)
	update_button.custom_minimum_size = Vector2(176, 46)
	update_button.add_theme_font_size_override("font_size", 14)
	update_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	update_button.visible = false
	update_button.pressed.connect(_start_update)
	buttons.add_child(update_button)

	play_button = _button("ИГРАТЬ", true, 54)
	play_button.custom_minimum_size = Vector2(238, 54)
	play_button.add_theme_font_size_override("font_size", 18)
	play_button.pressed.connect(_play)
	play_button.disabled = true
	buttons.add_child(play_button)

	root.add_child(_space(10))
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	var f1 := _label("ПРОТОТИП", 10, DIM)
	footer.add_child(f1)
	footer.add_child(_label("·", 10, Color("#3a3d38")))
	footer.add_child(_label("СОХРАНЕНИЯ В ПАПКЕ ПОЛЬЗОВАТЕЛЯ", 10, DIM))
	footer.add_child(_spacer_h())
	footer.add_child(_label("ENTER — ИГРАТЬ   ·   ESC — ВЫХОД", 10, DIM))
	root.add_child(footer)


func _play() -> void:
	if updating:
		return
	if not FileAccess.file_exists(game_exe):
		_set_status("Не найден StationZero.exe рядом с лаунчером.", ERROR_COLOR)
		return
	_set_status("Запуск состава...", ACCENT)
	OS.create_process(game_exe, [])
	await get_tree().create_timer(0.8).timeout
	get_tree().quit()


func _set_play_ready(ready: bool) -> void:
	# Проверка обновлений не должна блокировать запуск: офлайн-игрок имеет
	# право играть сразу. Кнопка гаснет только на время установки или если
	# рядом действительно нет StationZero.exe.
	play_button.disabled = updating or not ready or not FileAccess.file_exists(game_exe)


func _set_checking(value: bool) -> void:
	checking = value
	check_button.disabled = value or updating


func _set_status(text: String, color: Color) -> void:
	status.text = text
	status.add_theme_color_override("font_color", color)


# ---------------------------------------------------------------------------
# Проверка обновлений
# ---------------------------------------------------------------------------
func _check_updates() -> void:
	if checking or updating:
		return
	if repo_api == "":
		_set_status("Локальная сборка. Обновления не настроены.", DIM)
		_set_play_ready(true)
		return
	_set_checking(true)
	progress.visible = false
	progress_label.visible = false
	update_button.visible = false
	_set_status("Проверка обновлений...", DIM)
	mode = Mode.CHECK
	http.download_file = ""
	http.request(repo_api, ["Accept: application/vnd.github+json", "User-Agent: StationZeroLauncher"])


func _finish_check() -> void:
	_set_checking(false)
	_set_play_ready(true)
	if mode == Mode.CHECK or mode == Mode.MANIFEST:
		mode = Mode.IDLE


func _on_http_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	match mode:
		Mode.CHECK:
			_on_check_response(result, code, body)
		Mode.MANIFEST:
			_on_manifest_response(result, code, body)
		Mode.ZIP:
			_on_zip_response(result)


func _on_check_response(result: int, code: int, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_finish_check()
		var why := _http_error(result) if result != HTTPRequest.RESULT_SUCCESS else "Сервер вернул код %d." % code
		_set_status("Не удалось проверить обновления. %s Игра доступна локально." % why, DIM)
		return

	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		_finish_check()
		_set_status("Ответ сервера обновлений повреждён. Игра доступна локально.", DIM)
		return

	var tag := str(data.get("tag_name", ""))
	latest_version = tag.trim_prefix("v").trim_prefix("V")
	var assets: Array = data.get("assets", [])
	_manifest_url = ""
	_fallback_zip_url = ""
	_fallback_zip_name = ""
	_fallback_zip_size = 0
	for a in assets:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var name := str(a.get("name", ""))
		var url := str(a.get("browser_download_url", ""))
		if name.to_lower() == manifest_asset.to_lower():
			_manifest_url = url
		if name.to_lower().ends_with(".zip") and _fallback_zip_url == "":
			_fallback_zip_url = url
			_fallback_zip_name = name
			_fallback_zip_size = int(a.get("size", 0))

	if latest_version == "":
		_finish_check()
		_set_status("Локальная сборка.", DIM)
		return

	if not _is_newer(latest_version, current_version):
		_finish_check()
		_set_status("Обновлений нет. Версия %s." % current_version, DIM)
		return

	if _manifest_url == "":
		_finish_check()
		_set_status("Доступно v%s, но в релизе нет %s. Обновление отключено." % [latest_version, manifest_asset], ERROR_COLOR)
		return

	version_label.text = "УСТАНОВЛЕНО %s  ·  ДОСТУПНО %s" % [current_version, latest_version]
	_set_status("Доступно обновление v%s. Загрузка манифеста..." % latest_version, ACCENT)
	mode = Mode.MANIFEST
	http.request(_manifest_url, ["User-Agent: StationZeroLauncher"])


func _on_manifest_response(result: int, code: int, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_finish_check()
		var why := _http_error(result) if result != HTTPRequest.RESULT_SUCCESS else "Сервер вернул код %d." % code
		_set_status("Не удалось скачать манифест. %s" % why, ERROR_COLOR)
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	var man := _validate_manifest(data)
	if man.is_empty():
		_finish_check()
		_set_status("Манифест обновления повреждён или неполон. Обновление отменено.", ERROR_COLOR)
		return
	if not _is_newer(str(man["version"]), current_version):
		_finish_check()
		_set_status("Обновлений нет. Версия %s." % current_version, DIM)
		return

	manifest = man
	latest_version = str(man["version"])
	zip_sha = str(man["zip_sha256"])
	zip_name = str(man.get("zip_asset", _fallback_zip_name))
	if zip_name == "":
		zip_name = "StationZero-v%s.zip" % latest_version
	zip_size = int(man.get("zip_size", _fallback_zip_size))
	zip_url = str(man.get("zip_url", ""))
	if not zip_url.begins_with("http"):
		zip_url = _fallback_zip_url
	if zip_url == "":
		_finish_check()
		_set_status("В манифесте нет ссылки на архив. Обновление отменено.", ERROR_COLOR)
		return

	_begin_download()


func _begin_download() -> void:
	_set_checking(false)
	updating = true
	_set_play_ready(false)
	update_button.disabled = true
	update_button.visible = true
	update_button.text = "ОБНОВЛЕНИЕ v%s" % latest_version
	progress.visible = true
	progress.value = 0
	progress_label.visible = true
	progress_label.text = "Подключение..."
	_download_total = maxi(zip_size, 0)
	_speed = 0.0
	_speed_bytes = 0
	_speed_ms = Time.get_ticks_msec()
	_stall_ms = _speed_ms
	_last_got = -1

	var dir := ProjectSettings.globalize_path(UPDATE_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	var tmp := _tmp_zip_path()
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
	mode = Mode.ZIP
	http.download_file = tmp
	http.timeout = 0.0  # большой архив не должен обрываться по общему таймауту
	_set_status("Загрузка обновления v%s..." % latest_version, ACCENT)
	http.request(zip_url, ["User-Agent: StationZeroLauncher"])


func _start_update() -> void:
	if updating or zip_url == "":
		return
	if manifest.is_empty():
		_check_updates()
		return
	_begin_download()


func _tmp_zip_path() -> String:
	return ProjectSettings.globalize_path(UPDATE_DIR).path_join("update.zip")


func _process(_delta: float) -> void:
	if mode != Mode.ZIP or not updating:
		return
	var now := Time.get_ticks_msec()
	var got := http.get_downloaded_bytes()
	var total := http.get_body_size()
	if total > 0:
		_download_total = total
	# Сторож зависшей загрузки: нет новых байтов 60 секунд — отменяем.
	if got == _last_got:
		if now - _stall_ms > 60_000:
			http.cancel_request()
			_cleanup_tmp()
			_update_failed("Загрузка прервана: сервер не передаёт данные.")
			return
	else:
		_last_got = got
		_stall_ms = now
	if now - _speed_ms >= 250:
		var dt := float(now - _speed_ms) / 1000.0
		if dt > 0.0:
			var inst := float(got - _speed_bytes) / dt
			_speed = inst if _speed <= 0.0 else lerpf(_speed, inst, 0.35)
		_speed_bytes = got
		_speed_ms = now
	var pct := 0.0
	if _download_total > 0:
		pct = clampf(float(got) / float(_download_total) * 100.0, 0.0, 100.0)
	progress.value = pct
	var line := "%s / %s · %s/с" % [
		_fmt_size(float(got)),
		_fmt_size(float(_download_total)) if _download_total > 0 else "?",
		_fmt_size(_speed),
	]
	if _speed > 1024.0 and _download_total > got:
		line += " · осталось %s" % _fmt_time(float(_download_total - got) / _speed)
	progress_label.text = line


func _on_zip_response(result: int) -> void:
	http.download_file = ""
	http.timeout = 20.0
	mode = Mode.IDLE
	if result != HTTPRequest.RESULT_SUCCESS:
		_cleanup_tmp()
		_update_failed(_http_error(result))
		return
	var tmp := _tmp_zip_path()
	if not FileAccess.file_exists(tmp):
		_update_failed("Архив обновления не сохранился. Проверьте место на диске.")
		return
	var err: String = await _install_update(tmp)
	if err != "":
		_cleanup_tmp()
		_update_failed(err)
		return
	_update_success()


func _update_failed(message: String) -> void:
	updating = false
	mode = Mode.IDLE
	progress.visible = false
	progress_label.visible = false
	check_button.disabled = false
	update_button.disabled = false
	_set_play_ready(true)
	_set_status(message, ERROR_COLOR)


func _update_success() -> void:
	updating = false
	mode = Mode.IDLE
	progress.value = 100
	progress_label.text = "Установлено"
	check_button.disabled = false
	update_button.visible = false
	_set_play_ready(true)
	version_label.text = "ВЕРСИЯ %s" % current_version
	_set_status("Обновление v%s установлено. Можно играть." % current_version, OK_COLOR)
	if auto_play_after_update and not _selftest:
		await get_tree().create_timer(1.6).timeout
		if not updating:
			_play()


# ---------------------------------------------------------------------------
# Манифест и установка
# ---------------------------------------------------------------------------
func _validate_manifest(data: Variant) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = data
	var ver := str(d.get("version", "")).strip_edges().trim_prefix("v").trim_prefix("V")
	if ver == "":
		return {}
	var sha := str(d.get("zip_sha256", "")).to_lower()
	if not _is_sha256(sha):
		return {}
	var files_raw = d.get("files", null)
	if typeof(files_raw) != TYPE_ARRAY:
		return {}
	var files: Array = []
	var total := 0
	for f in files_raw:
		if typeof(f) != TYPE_DICTIONARY:
			return {}
		var fd: Dictionary = f
		var raw_path := str(fd.get("path", "")).replace("\\", "/")
		var safe := _safe_rel(raw_path)
		if safe == "" or safe != raw_path:
			return {}
		var h := str(fd.get("sha256", "")).to_lower()
		if not _is_sha256(h):
			return {}
		var size := int(fd.get("size", 0))
		if size < 0:
			return {}
		total += size
		files.append({"path": safe, "sha256": h, "size": size})
	if files.is_empty() or total > MAX_UPDATE_BYTES:
		return {}
	return {
		"version": ver,
		"zip_sha256": sha,
		"zip_size": int(d.get("zip_size", 0)),
		"zip_url": str(d.get("zip_url", "")),
		"zip_asset": str(d.get("zip_asset", "")),
		"files": files,
	}


## Возвращает пустую строку при успехе или текст ошибки. Ничего не пишет
## в папку игры, пока все файлы не проверены по хешам.
func _install_update(zip_path: String) -> String:
	updating = true
	_set_play_ready(false)
	update_button.disabled = true
	progress.visible = true
	progress.value = 0
	progress_label.visible = true
	_set_status("Проверка архива...", ACCENT)

	if zip_sha == "" or not FileAccess.file_exists(zip_path):
		return "Архив обновления отсутствует."
	var actual := FileAccess.get_sha256(zip_path).to_lower()
	if actual != zip_sha:
		return "Хеш архива не совпал с манифестом. Обновление отменено."

	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return "Архив обновления повреждён."
	var files: Array = manifest.get("files", [])
	if files.is_empty():
		zr.close()
		return "В манифесте нет файлов."

	# Карта «путь в манифесте → путь внутри архива». Поддерживает архивы,
	# упакованные с лишней папкой сверху, но не выпускает пути наружу.
	var wanted := {}
	for f in files:
		wanted[str(f["path"])] = true
	var entry_map := {}
	for entry in zr.get_files():
		if entry.ends_with("/"):
			continue
		var rel := _safe_rel(entry)
		while rel != "":
			if wanted.has(rel):
				entry_map[rel] = entry
				break
			var idx := rel.find("/")
			if idx < 0:
				break
			rel = rel.substr(idx + 1)

	var staging := ProjectSettings.globalize_path(UPDATE_DIR).path_join("staging")
	_clear_dir(staging)
	DirAccess.make_dir_recursive_absolute(staging)
	_install_total = files.size()
	_install_done = 0

	for f in files:
		var rel := str(f["path"])
		if _safe_rel(rel) != rel:
			zr.close()
			_clear_dir(staging)
			return "Небезопасный путь в манифесте: %s." % rel
		if not entry_map.has(rel):
			zr.close()
			_clear_dir(staging)
			return "В архиве нет файла %s." % rel
		var data := zr.read_file(str(entry_map[rel]))
		var declared := int(f.get("size", 0))
		if data.size() != declared:
			zr.close()
			_clear_dir(staging)
			return "Размер файла %s не совпал с манифестом." % rel
		var stage_path := staging.path_join(rel)
		DirAccess.make_dir_recursive_absolute(stage_path.get_base_dir())
		var out := FileAccess.open(stage_path, FileAccess.WRITE)
		if out == null:
			zr.close()
			_clear_dir(staging)
			return "Недостаточно места на диске или нет прав на запись."
		out.store_buffer(data)
		out.flush()
		var write_ok := out.get_error() == OK
		out.close()
		if not write_ok:
			zr.close()
			_clear_dir(staging)
			return "Не удалось записать %s. Проверьте место на диске." % rel
		var got := FileAccess.get_sha256(stage_path).to_lower()
		if got != str(f["sha256"]):
			zr.close()
			_clear_dir(staging)
			return "Хеш файла %s не совпал. Обновление отменено." % rel
		_install_done += 1
		progress.value = float(_install_done) / float(_install_total) * 100.0
		progress_label.text = "Проверка файлов: %d / %d" % [_install_done, _install_total]
		await get_tree().process_frame
	zr.close()

	# Все файлы проверены — только теперь заменяем их в папке игры.
	_set_status("Установка обновления...", ACCENT)
	progress.value = 0
	_install_done = 0
	for f in files:
		var rel := str(f["path"])
		if rel.get_file().to_lower() == launcher_exe.get_file().to_lower():
			_install_done += 1
			continue
		var src := staging.path_join(rel)
		var dst := base_dir.path_join(rel)
		DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
		var incoming := dst + ".new"
		if not _copy_file(src, incoming):
			_clear_dir(staging)
			return "Не удалось записать %s. Закройте игру и проверьте место на диске." % rel
		if not _replace_file(incoming, dst):
			_clear_dir(staging)
			return "Не удалось заменить %s. Закройте игру и повторите." % rel
		_install_done += 1
		progress.value = float(_install_done) / float(_install_total) * 100.0
		progress_label.text = "Установка: %d / %d" % [_install_done, _install_total]
		await get_tree().process_frame

	if not _write_version(latest_version):
		_clear_dir(staging)
		return "Файлы обновлены, но version.txt не записался. Проверьте права на папку."
	current_version = latest_version
	_clear_dir(staging)
	_cleanup_tmp()
	return ""


func _copy_file(src: String, dst: String) -> bool:
	var fi := FileAccess.open(src, FileAccess.READ)
	if fi == null:
		return false
	var fo := FileAccess.open(dst, FileAccess.WRITE)
	if fo == null:
		fi.close()
		return false
	while fi.get_position() < fi.get_length():
		var chunk := fi.get_buffer(1_048_576)
		if chunk.is_empty():
			break
		fo.store_buffer(chunk)
	fo.flush()
	var ok := fo.get_error() == OK
	fo.close()
	fi.close()
	return ok


func _replace_file(incoming: String, dst: String) -> bool:
	var backup := dst + ".bak"
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	if FileAccess.file_exists(dst):
		if DirAccess.rename_absolute(dst, backup) != OK:
			return false
	if DirAccess.rename_absolute(incoming, dst) != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(backup, dst)
		return false
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	return true


func _cleanup_tmp() -> void:
	var tmp := _tmp_zip_path()
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
	_clear_dir(ProjectSettings.globalize_path(UPDATE_DIR).path_join("staging"))


func _clear_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name != "." and name != "..":
			var full := path.path_join(name)
			if d.current_is_dir():
				_clear_dir(full)
				DirAccess.remove_absolute(full)
			else:
				DirAccess.remove_absolute(full)
		name = d.get_next()
	d.list_dir_end()


# ---------------------------------------------------------------------------
# Вспомогательные проверки
# ---------------------------------------------------------------------------
func _is_newer(a: String, b: String) -> bool:
	var pa := a.trim_prefix("v").split(".")
	var pb := b.trim_prefix("v").split(".")
	for i in maxi(pa.size(), pb.size()):
		var va := int(pa[i]) if i < pa.size() else 0
		var vb := int(pb[i]) if i < pb.size() else 0
		if va > vb:
			return true
		if va < vb:
			return false
	return false


func _is_sha256(s: String) -> bool:
	if s.length() != 64:
		return false
	var hex := "0123456789abcdef"
	for i in 64:
		if not hex.contains(s[i]):
			return false
	return true


## Приводит путь из архива к безопасному виду. Пустая строка — путь запрещён.
func _safe_rel(path: String) -> String:
	var p := path.replace("\\", "/")
	if p.begins_with("/") or p.contains(":"):
		return ""
	var parts := p.split("/", false)
	var out: Array[String] = []
	for part in parts:
		if part == "" or part == ".":
			continue
		if part == "..":
			return ""
		out.append(part)
	return "/".join(out)


func _http_error(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_CONNECT:
			return "Нет соединения с сервером обновлений."
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "Не удалось найти сервер. Проверьте интернет."
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "Соединение прервано."
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "Ошибка защищённого соединения."
		HTTPRequest.RESULT_NO_RESPONSE:
			return "Сервер не ответил."
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN:
			return "Не удалось создать файл обновления."
		HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "Недостаточно места на диске для обновления."
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "Слишком много перенаправлений."
		HTTPRequest.RESULT_TIMEOUT:
			return "Истекло время ожидания."
		_:
			return "Ошибка загрузки (код %d)." % result


func _fmt_size(bytes: float) -> String:
	if bytes >= 1_048_576.0:
		return "%.1f МБ" % (bytes / 1_048_576.0)
	if bytes >= 1024.0:
		return "%.0f КБ" % (bytes / 1024.0)
	return "%d Б" % int(bytes)


func _fmt_time(sec: float) -> String:
	if sec < 60.0:
		return "%d с" % int(ceil(sec))
	return "%d мин %d с" % [int(sec / 60.0), int(sec) % 60]


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		if not updating:
			get_tree().quit()
	elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		if play_button != null and not play_button.disabled:
			_play()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Автономный тест обновлений: сеть не нужна, игра не затрагивается.
# ---------------------------------------------------------------------------
func _update_selftest() -> void:
	_selftest = true
	auto_play_after_update = false
	var root := OS.get_user_data_dir().path_join("update_selftest")
	_clear_dir(root)
	DirAccess.make_dir_recursive_absolute(root)
	base_dir = root
	game_exe = root.path_join("StationZero.exe")
	version_file = root.path_join("version.txt")
	_write_version("0.1.0")
	var f := FileAccess.open(game_exe, FileAccess.WRITE)
	f.store_string("OLD-BUILD")
	f.close()

	var fails := 0
	fails += _st(_is_newer("0.1.3", "0.1.2"), "сравнение версий: новее")
	fails += _st(not _is_newer("0.1.2", "0.1.3"), "сравнение версий: старее")
	fails += _st(not _is_newer("0.1.2", "0.1.2"), "сравнение версий: равно")
	fails += _st(_safe_rel("../evil.txt") == "", "запрет выхода из папки")
	fails += _st(_safe_rel("C:/Windows/evil.dll") == "", "запрет абсолютного пути")
	fails += _st(_safe_rel("data\\file.bin") == "data/file.bin", "нормализация слэшей")

	# Брендинг: лаунчер не должен показывать логотип Godot.
	var splash_path := str(ProjectSettings.get_setting("application/boot_splash/image", ""))
	fails += _st(
		bool(ProjectSettings.get_setting("application/boot_splash/show_image", false))
		and splash_path != "" and FileAccess.file_exists(splash_path),
		"свой boot splash")
	var icon_path := str(ProjectSettings.get_setting("application/config/icon", ""))
	fails += _st(icon_path != "" and FileAccess.file_exists(icon_path), "своя иконка проекта")

	var payload := {
		"StationZero.exe": "NEW-BUILD-0.1.3",
		"launcher_config.json": "{\"repo\":\"\"}",
	}
	var files: Array = []
	for name in payload:
		var bytes: PackedByteArray = str(payload[name]).to_utf8_buffer()
		files.append({"path": name, "sha256": _sha_buffer(bytes), "size": bytes.size()})

	var zip_path := root.path_join("update.zip")
	var zp := ZIPPacker.new()
	if zp.open(zip_path) != OK:
		printerr("UPDATE SELFTEST: не удалось создать архив")
		get_tree().quit(1)
		return
	for name in payload:
		zp.start_file("StationZero-v0.1.3/" + name)
		zp.write_file(str(payload[name]).to_utf8_buffer())
		zp.close_file()
	zp.close()

	manifest = {
		"version": "0.1.3",
		"zip_sha256": FileAccess.get_sha256(zip_path).to_lower(),
		"zip_size": FileAccess.open(zip_path, FileAccess.READ).get_length(),
		"zip_url": "",
		"zip_asset": "StationZero-v0.1.3.zip",
		"files": files,
	}
	zip_sha = str(manifest["zip_sha256"])
	latest_version = "0.1.3"

	fails += _st(_validate_manifest({"version": "0.1.3", "files": files}).is_empty(),
		"манифест без хеша архива отклонён")
	fails += _st(_validate_manifest(manifest).size() > 0, "корректный манифест принят")

	# Повреждённый архив не должен ничего менять.
	zip_sha = "00".repeat(32)
	var err: String = await _install_update(zip_path)
	fails += _st(err != "", "неверный хеш архива отклонён")
	fails += _st(_read_text(game_exe) == "OLD-BUILD", "игра не изменена после ошибки")

	# Путь наружу отклоняется даже при верном хеше архива.
	zip_sha = str(manifest["zip_sha256"])
	var good_files: Array = manifest["files"].duplicate(true)
	manifest["files"] = [{"path": "../evil.txt", "sha256": _sha_buffer("evil".to_utf8_buffer()), "size": 4}]
	err = await _install_update(zip_path)
	fails += _st(err != "", "выход из папки отклонён")
	fails += _st(not FileAccess.file_exists(root.get_base_dir().path_join("evil.txt")),
		"файл вне папки не создан")
	manifest["files"] = good_files

	# Успешная установка.
	err = await _install_update(zip_path)
	fails += _st(err == "", "корректное обновление установлено")
	fails += _st(_read_text(game_exe) == "NEW-BUILD-0.1.3", "StationZero.exe заменён")
	fails += _st(_read_text(version_file) == "0.1.3", "version.txt обновлён")
	fails += _st(current_version == "0.1.3", "текущая версия обновилась")
	var leftovers := DirAccess.get_files_at(root)
	fails += _st(not leftovers.has("StationZero.exe.new") and not leftovers.has("StationZero.exe.bak"),
		"временных файлов не осталось")

	var checks := 19
	print("UPDATE SELFTEST: %s checks=%d failed=%d" % [
		"PASS" if fails == 0 else "FAIL", checks, fails])
	_clear_dir(root)
	await get_tree().process_frame
	get_tree().quit(0 if fails == 0 else 1)


func _st(ok: bool, name: String) -> int:
	print("UPDATE SELFTEST: [%s] %s" % ["x" if ok else " ", name])
	return 0 if ok else 1


func _sha_buffer(buf: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(buf)
	return ctx.finish().hex_encode()


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


# ---------------------------------------------------------------------------
# Мелкие фабрики UI
# ---------------------------------------------------------------------------
func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, accent: bool, height: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_stylebox_override("normal", _panel_style(
		Color("#2b2416") if accent else Color("#20241f"),
		Color("#7a5720") if accent else Color("#333a34"), 3))
	b.add_theme_stylebox_override("hover", _panel_style(
		Color("#3a2f1a") if accent else Color("#2a302a"),
		ACCENT if accent else Color("#4c554b"), 3))
	b.add_theme_stylebox_override("pressed", _panel_style(
		Color("#1e1a11"), Color("#7a5720"), 3))
	b.add_theme_stylebox_override("disabled", _panel_style(
		Color("#191c19"), Color("#2a2e29"), 3))
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color("#5d6158"))
	return b


func _panel_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


func _bar_style(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(2)
	return s


func _space(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


func _spacer_h() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c
