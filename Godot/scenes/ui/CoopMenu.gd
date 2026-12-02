extends Control
## Окно кооператива: создать сеанс EOS, войти по коду, скопировать код.
## Сама сеть живёт в EOSNet/Coop; здесь только состояние и действия игрока.

signal closed

var _panel: PanelContainer
var _status: Label
var _detail: Label
var _name_edit: LineEdit
var _code_edit: LineEdit
var _join_edit: LineEdit
var _host_btn: Button
var _join_btn: Button
var _leave_btn: Button
var _copy_btn: Button
var _creds_hint: Label
var _open_folder_btn: Button
var _log: RichTextLabel
var _direct_edit: LineEdit
var _direct_host_btn: Button
var _direct_join_btn: Button
var _direct_dialog: AcceptDialog
var _busy := false
var _refresh_cd := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 220
	_build()
	EOSNet.net_log.connect(_append_log)
	EOSNet.session_state_changed.connect(_refresh)
	EOSNet.code_generated.connect(_on_code)
	EOSNet.join_result.connect(_on_join_result)
	Coop.peer_state_changed.connect(_refresh)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()
	set_process(true)


func _process(delta: float) -> void:
	_refresh_cd -= delta
	if _refresh_cd <= 0.0:
		_refresh_cd = 0.2
		_refresh()


# ---------------------------------------------------------------------------
# Сборка
# ---------------------------------------------------------------------------
func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.011, 0.009, 0.82)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(860, 650)
	_panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#0e1310"), Color("#3c463b"), 5, 1))
	center.add_child(_panel)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 16)
	_panel.add_child(pad)

	var root := UITheme.vbox(9)
	pad.add_child(root)

	# Заголовок
	var head := UITheme.hbox(12)
	var hv := UITheme.vbox(1)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UITheme.label("КООПЕРАТИВ", 27, UITheme.TEXT)
	hv.add_child(title)
	hv.add_child(UITheme.dim_label("EPIC ONLINE SERVICES  ·  ДВА ЧЕЛОВЕКА В ОДНОМ БУНКЕРЕ", 11))
	head.add_child(hv)
	var help := UITheme.small_button("ПОЧЕМУ EOS?")
	help.custom_minimum_size = Vector2(124, 34)
	help.pressed.connect(_show_eos_help)
	head.add_child(help)
	var close := UITheme.button("ЗАКРЫТЬ", false, 34)
	close.custom_minimum_size = Vector2(120, 34)
	close.pressed.connect(_close)
	head.add_child(close)
	root.add_child(head)
	root.add_child(UITheme.separator(1, UITheme.BORDER))

	# Статус
	var st := PanelContainer.new()
	st.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#121812"), Color("#30402f"), 3, 1))
	var stp := MarginContainer.new()
	stp.add_theme_constant_override("margin_left", 12)
	stp.add_theme_constant_override("margin_right", 12)
	stp.add_theme_constant_override("margin_top", 7)
	stp.add_theme_constant_override("margin_bottom", 7)
	st.add_child(stp)
	var stv := UITheme.vbox(2)
	stp.add_child(stv)
	_status = UITheme.label("СЕТЬ ВЫКЛЮЧЕНА", 14, UITheme.DIM)
	stv.add_child(_status)
	_detail = UITheme.dim_label("", 11)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stv.add_child(_detail)
	root.add_child(st)

	# Имя игрока
	var name_row := UITheme.hbox(10)
	var name_v := UITheme.vbox(1)
	name_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_v.add_child(UITheme.label("ИМЯ НАПАРНИКА", 12, UITheme.AMBER))
	name_v.add_child(UITheme.dim_label("Так вас увидят в сеансе.", 11))
	name_row.add_child(name_v)
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(300, 34)
	_name_edit.max_length = 24
	_name_edit.text = str(Settings.get_value("network", "player_name"))
	_name_edit.add_theme_font_size_override("font_size", 13)
	_style_edit(_name_edit)
	_name_edit.text_changed.connect(func(t: String):
		var clean := t.strip_edges()
		if clean != "":
			Settings.set_value("network", "player_name", clean)
	)
	name_row.add_child(_name_edit)
	root.add_child(name_row)

	# Две карточки: хост и гость
	var cards := UITheme.hbox(12)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cards)
	cards.add_child(_host_card())
	cards.add_child(_join_card())

	# Ключи Epic
	var creds := UITheme.hbox(10)
	_creds_hint = UITheme.dim_label("", 11)
	_creds_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_creds_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	creds.add_child(_creds_hint)
	_open_folder_btn = UITheme.small_button("ОТКРЫТЬ ПАПКУ КОНФИГА")
	_open_folder_btn.custom_minimum_size = Vector2(190, 28)
	_open_folder_btn.pressed.connect(func():
		OS.shell_open(OS.get_user_data_dir())
	)
	creds.add_child(_open_folder_btn)
	root.add_child(creds)

	# Журнал
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.custom_minimum_size = Vector2(0, 82)
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 11)
	_log.add_theme_color_override("default_color", UITheme.DIM)
	var log_bg := UITheme.panel_style(Color("#0a0e0b"), Color("#273027"), 3, 1)
	log_bg.content_margin_left = 10
	log_bg.content_margin_right = 10
	log_bg.content_margin_top = 6
	log_bg.content_margin_bottom = 6
	_log.add_theme_stylebox_override("normal", log_bg)
	root.add_child(_log)

	# Низ
	root.add_child(UITheme.separator(1, UITheme.BORDER))
	var foot := UITheme.hbox(10)
	_leave_btn = UITheme.button("ПОКИНУТЬ СЕАНС", false, 38)
	_leave_btn.custom_minimum_size = Vector2(190, 38)
	_leave_btn.pressed.connect(_leave)
	foot.add_child(_leave_btn)
	var direct_btn := UITheme.small_button("EOS НЕ РАБОТАЕТ?")
	direct_btn.custom_minimum_size = Vector2(170, 30)
	direct_btn.pressed.connect(_show_direct)
	foot.add_child(direct_btn)
	foot.add_child(UITheme.spacer())
	var tip := UITheme.dim_label("Хозяин начинает смену первым. Гость увидит тот же бункер.", 11)
	tip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(tip)
	root.add_child(foot)


func _host_card() -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#141a15"), Color("#344034"), 4, 1))
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 12)
	pad.add_theme_constant_override("margin_bottom", 12)
	card.add_child(pad)
	var v := UITheme.vbox(7)
	pad.add_child(v)
	v.add_child(UITheme.label("СОЗДАТЬ СЕАНС", 14, UITheme.AMBER))
	var host_desc := UITheme.dim_label(
		"Вы — хозяин: ваш бункер, время и рейдеры общие. Напарник ходит рядом.", 11)
	host_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host_desc.custom_minimum_size = Vector2(0, 0)
	v.add_child(host_desc)
	v.add_child(UITheme.separator(1, Color("#2b352b")))
	_host_btn = UITheme.button("СОЗДАТЬ СЕАНС", true, 42)
	_host_btn.pressed.connect(_host)
	v.add_child(_host_btn)
	v.add_child(UITheme.label("КОД ДЛЯ ДРУГА · 5 БУКВ", 10, UITheme.DIM))
	var code_row := UITheme.hbox(6)
	_code_edit = LineEdit.new()
	_code_edit.editable = false
	_code_edit.placeholder_text = "ПОСЛЕ СТАРТА"
	_code_edit.custom_minimum_size = Vector2(0, 32)
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.add_theme_font_size_override("font_size", 16)
	_style_edit(_code_edit)
	code_row.add_child(_code_edit)
	_copy_btn = UITheme.small_button("КОПИРОВАТЬ")
	_copy_btn.custom_minimum_size = Vector2(112, 32)
	_copy_btn.pressed.connect(_copy_code)
	code_row.add_child(_copy_btn)
	v.add_child(code_row)
	v.add_child(UITheme.spacer())
	return card


func _join_card() -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#141a15"), Color("#344034"), 4, 1))
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 12)
	pad.add_theme_constant_override("margin_bottom", 12)
	card.add_child(pad)
	var v := UITheme.vbox(7)
	pad.add_child(v)
	v.add_child(UITheme.label("ВОЙТИ ПО КОДУ", 14, UITheme.AMBER))
	var join_desc := UITheme.dim_label(
		"Введите пять заглавных букв, которые прислал хозяин. Epic Games Launcher не нужен.", 11)
	join_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	join_desc.custom_minimum_size = Vector2(0, 0)
	v.add_child(join_desc)
	v.add_child(UITheme.separator(1, Color("#2b352b")))
	var code_row := UITheme.hbox(6)
	_join_edit = LineEdit.new()
	_join_edit.placeholder_text = "ПЯТЬ БУКВ"
	_join_edit.max_length = 32
	_join_edit.custom_minimum_size = Vector2(0, 38)
	_join_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_edit.add_theme_font_size_override("font_size", 16)
	_style_edit(_join_edit)
	_join_edit.text_changed.connect(func(t: String):
		var up := t.to_upper()
		if up != t:
			_join_edit.text = up
			_join_edit.caret_column = up.length())
	_join_edit.text_submitted.connect(func(_t): _join())
	code_row.add_child(_join_edit)
	_join_btn = UITheme.button("ПОДКЛЮЧИТЬСЯ", true, 42)
	_join_btn.custom_minimum_size = Vector2(190, 42)
	_join_btn.pressed.connect(_join)
	code_row.add_child(_join_btn)
	v.add_child(code_row)
	var join_note := UITheme.dim_label(
		"Код из пяти заглавных букв. Сеанс живёт, пока хозяин не закроет игру или сеанс.", 10)
	join_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	join_note.custom_minimum_size = Vector2(0, 0)
	v.add_child(join_note)
	v.add_child(UITheme.spacer())
	return card


func _style_edit(edit: LineEdit) -> void:
	var normal := UITheme.panel_style(Color("#20261f"), Color("#39443a"), 3)
	normal.content_margin_left = 8
	normal.content_margin_right = 8
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	var focus := UITheme.panel_style(Color("#20261f"), UITheme.AMBER, 3)
	focus.content_margin_left = 8
	focus.content_margin_right = 8
	focus.content_margin_top = 4
	focus.content_margin_bottom = 4
	edit.add_theme_stylebox_override("normal", normal)
	edit.add_theme_stylebox_override("focus", focus)
	edit.add_theme_stylebox_override("read_only", normal)
	edit.add_theme_color_override("font_color", UITheme.TEXT)
	edit.add_theme_color_override("font_placeholder_color", UITheme.DIM)
	edit.add_theme_color_override("caret_color", UITheme.AMBER)


# ---------------------------------------------------------------------------
# Состояние
# ---------------------------------------------------------------------------
func _refresh() -> void:
	if _status == null:
		return
	var creds := EOSNet.credentials_ok()
	_creds_hint.text = "Ключи Epic: %s  ·  нужны product_id, sandbox_id, deployment_id, client_id; client_secret — если его требует клиент." % \
		EOSNet.credentials_file_hint()
	_creds_hint.add_theme_color_override("font_color", UITheme.DIM if creds else UITheme.AMBER)
	_creds_hint.visible = not creds
	_open_folder_btn.visible = not creds
	_host_btn.disabled = _busy or not creds or EOSNet.is_session_connected() \
		or EOSNet.state == EOSNet.S.HOSTING or EOSNet.state == EOSNet.S.JOINING
	_join_btn.disabled = _busy or not creds or EOSNet.is_session_connected() \
		or EOSNet.state == EOSNet.S.HOSTING or EOSNet.state == EOSNet.S.JOINING
	_leave_btn.disabled = _busy or Coop.role == Coop.Role.OFFLINE
	_copy_btn.disabled = EOSNet.lobby_code == ""
	if _direct_host_btn != null:
		_direct_host_btn.disabled = _busy or EOSNet.is_session_connected() \
			or EOSNet.state == EOSNet.S.HOSTING or EOSNet.state == EOSNet.S.JOINING
		_direct_join_btn.disabled = _busy or _direct_edit.text.strip_edges() == "" \
			or EOSNet.is_session_connected() \
			or EOSNet.state == EOSNet.S.HOSTING or EOSNet.state == EOSNet.S.JOINING
	_code_edit.text = EOSNet.lobby_code
	if not _code_edit.text.is_empty() and _join_edit.text.is_empty() and Coop.is_client():
		_join_edit.text = _code_edit.text

	match EOSNet.state:
		EOSNet.S.OFF:
			_set_status("EOS НЕ АКТИВЕН", "Создайте сеанс EOS, чтобы пригласить напарника.", UITheme.DIM)
		EOSNet.S.NO_CREDS:
			_set_status("НЕТ КЛЮЧЕЙ EPIC", "Заполните data/eos_config.json и перезапустите игру.", UITheme.AMBER)
		EOSNet.S.INITIALIZING, EOSNet.S.LOGGING_IN:
			_set_status("ПОДКЛЮЧЕНИЕ К EPIC...", "Анонимный вход по Device ID, без Epic Games Launcher.", UITheme.AMBER)
		EOSNet.S.READY:
			_set_status("EOS ГОТОВ", "Можно создавать сеанс или входить по коду.", UITheme.GREEN)
		EOSNet.S.HOSTING:
			_set_status("СЕАНС ОТКРЫТ", "Передайте код другу и начните смену.", UITheme.AMBER)
		EOSNet.S.JOINING:
			_set_status("ПОДКЛЮЧЕНИЕ К СЕАНСУ...", "Обмен рукопожатиями через RTC-канал.", UITheme.AMBER)
		EOSNet.S.CONNECTED:
			var peer := EOSNet.peer_name.strip_edges()
			if peer == "":
				peer = "напарник"
			_set_status("В СЕТИ · %s" % peer, "Мир ведёт хозяин. Позиции игроков синхронизируются.", UITheme.GREEN)
		EOSNet.S.ERROR:
			_set_status("ОШИБКА СЕТИ", EOSNet.last_error, UITheme.RED)
		_:
			_set_status("СЕТЬ", "", UITheme.DIM)


func _show_eos_help() -> void:
	var d := AcceptDialog.new()
	d.title = "EOS: ключи и политика клиента"
	d.dialog_text = """Если игра не создаёт лобби, проверьте три вещи в Epic Dev Portal.

1. Ключи клиента:
   Product Settings → Clients → ваш GameClient.
   Скопируйте именно его Client ID и Client Secret.
   Не используйте BPT Client — это отдельный ключ для BuildPatch Tool.

2. Политика:
   Product Settings → Clients → Client policy.
   Включите Lobbies и Sessions, все действия Lobbies (connect, readLobby, findLobbies, findLobbiesByUserId, findInvitesByUserId).

3. Deployment:
   Deployment должен быть Active, а client_id — привязан к этому продукту.

После сохранения перезапустите игру."""
	d.ok_button_text = "ПОНЯТНО"
	d.add_button("ОТКРЫТЬ ПОРТАЛ", true, "portal")
	d.custom_action.connect(func(action: StringName):
		if action == &"portal":
			OS.shell_open("https://dev.epicgames.com/portal/"))
	add_child(d)
	d.popup_centered(Vector2i(660, 360))


func _show_direct() -> void:
	if _direct_dialog == null:
		_direct_dialog = AcceptDialog.new()
		_direct_dialog.title = "ПРЯМОЕ ПОДКЛЮЧЕНИЕ"
		_direct_dialog.ok_button_text = "ЗАКРЫТЬ"
		var v := UITheme.vbox(10)
		var info := UITheme.dim_label(
			"Запасной канал без EOS RTC: локальная сеть или Radmin/ZeroTier. "
			+ "Хозяин нажимает ХОСТ и отправляет адрес вида 192.168.1.10:31257. "
			+ "Гость вводит этот адрес и нажимает ВОЙТИ.", 12)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.custom_minimum_size = Vector2(560, 0)
		v.add_child(info)
		var row := UITheme.hbox(6)
		_direct_edit = LineEdit.new()
		_direct_edit.placeholder_text = "IP:порт"
		_direct_edit.custom_minimum_size = Vector2(280, 34)
		_direct_edit.add_theme_font_size_override("font_size", 13)
		_style_edit(_direct_edit)
		row.add_child(_direct_edit)
		_direct_host_btn = UITheme.button("ХОСТ", true, 34)
		_direct_host_btn.custom_minimum_size = Vector2(100, 34)
		_direct_host_btn.pressed.connect(_host_direct)
		row.add_child(_direct_host_btn)
		_direct_join_btn = UITheme.button("ВОЙТИ", true, 34)
		_direct_join_btn.custom_minimum_size = Vector2(110, 34)
		_direct_join_btn.pressed.connect(_join_direct)
		row.add_child(_direct_join_btn)
		v.add_child(row)
		_direct_dialog.add_child(v)
		add_child(_direct_dialog)
	_direct_dialog.popup_centered(Vector2i(640, 220))


func _host_direct() -> void:
	if _busy:
		return
	_busy = true
	_refresh()
	_append_log("[color=#d99a34]Открываю прямое подключение...[/color]")
	var ok: bool = Coop.host_direct()
	_busy = false
	if ok:
		_direct_edit.text = EOSNet.lobby_code
		_append_log("[color=#9ab77a]Прямой сеанс открыт: %s[/color]" % EOSNet.lobby_code)
	else:
		_append_log("[color=#c46a55]Прямой сеанс не открылся: %s[/color]" % EOSNet.last_error)
	_refresh()


func _join_direct() -> void:
	if _busy:
		return
	var code := _direct_edit.text.strip_edges()
	if code == "":
		_set_status("НУЖЕН IP:ПОРТ", "Хозяин пришлёт адрес вида 192.168.1.10:31257.", UITheme.AMBER)
		return
	_busy = true
	_refresh()
	_append_log("[color=#d99a34]Прямое подключение к %s...[/color]" % code)
	var ok: bool = Coop.join_direct(code)
	_busy = false
	if not ok:
		_append_log("[color=#c46a55]Не удалось подключиться: %s[/color]" % EOSNet.last_error)
	_refresh()


func _set_status(title: String, detail: String, color: Color) -> void:
	_status.text = title
	_status.add_theme_color_override("font_color", color)
	_detail.text = detail


# ---------------------------------------------------------------------------
# Действия
# ---------------------------------------------------------------------------
func _host() -> void:
	if _busy:
		return
	_busy = true
	_refresh()
	_append_log("[color=#d99a34]Создаю сеанс Epic Online Services...[/color]")
	var ok: bool = await Coop.host_start()
	_busy = false
	if ok:
		_code_edit.text = EOSNet.lobby_code
		_append_log("[color=#9ab77a]Сеанс создан. Код скопирован в поле слева.[/color]")
	else:
		_append_log("[color=#c46a55]Не удалось создать сеанс: %s[/color]" % EOSNet.last_error)
	_refresh()


func _join() -> void:
	if _busy:
		return
	var code := _join_edit.text.strip_edges()
	if code == "":
		_set_status("НУЖЕН КОД", "Вставьте код сеанса, который прислал хозяин.", UITheme.AMBER)
		return
	_busy = true
	_refresh()
	_append_log("[color=#d99a34]Подключаюсь к %s...[/color]" % code)
	var ok: bool = await Coop.join_start(code)
	_busy = false
	if not ok:
		_append_log("[color=#c46a55]Не удалось войти: %s[/color]" % EOSNet.last_error)
	_refresh()


func _leave() -> void:
	Coop.end_session("Вы покинули сеанс.")
	_code_edit.text = ""
	_join_edit.text = ""
	_append_log("Сеанс закрыт.")
	_refresh()


func _copy_code() -> void:
	if EOSNet.lobby_code == "":
		return
	DisplayServer.clipboard_set(EOSNet.lobby_code)
	_append_log("Код скопирован в буфер обмена.")


func _on_code(code: String) -> void:
	_code_edit.text = code
	_copy_code()


func _on_join_result(ok: bool, reason: String) -> void:
	if ok:
		_append_log("[color=#9ab77a]Напарник подключился.[/color]")
	else:
		_append_log("[color=#c46a55]%s[/color]" % reason)
	_refresh()


func _append_log(text: String) -> void:
	if _log == null:
		return
	var line := text
	if not line.begins_with("["):
		line = "[color=#8e8878]%s[/color]" % line
	_log.append_text(line + "\n")
	while _log.get_parsed_text().length() > 6000:
		var caret := _log.get_parsed_text()
		_log.text = caret.substr(caret.length() - 4000)


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		_close()
		get_viewport().set_input_as_handled()
