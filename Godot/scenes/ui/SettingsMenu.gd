class_name SettingsMenu
extends Control
## Полноценное меню настроек: графика, звук, управление, геймплей, доступность.
## Строится кодом в стиле UITheme. Открывается поверх главного меню и паузы.

signal closed

const ACTION_LABELS := {
	"move_forward": "Вперёд",
	"move_back": "Назад",
	"move_left": "Влево",
	"move_right": "Вправо",
	"sprint": "Бег",
	"jump": "Прыжок",
	"crouch": "Присесть",
	"interact": "Действие",
	"fire": "Огонь",
	"aim": "Прицел",
	"reload": "Перезарядка",
	"melee": "Удар прикладом",
	"pause": "Пауза",
}

var _tabs: TabContainer
var _status: Label
var _bind_buttons: Dictionary = {}
var _capture_action := ""
var _capture_button: Button


func _ready() -> void:
	add_to_group("settings_menu")
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 200
	_build()


func _build() -> void:
	_bind_buttons.clear()
	_capture_action = ""
	_capture_button = null

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.011, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(960, 640)
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#0f1310"), Color("#46503f"), 5, 1))
	center.add_child(panel)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 22)
	pad.add_theme_constant_override("margin_right", 22)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(pad)

	var root := UITheme.vbox(10)
	pad.add_child(root)

	var head := UITheme.hbox(14)
	var hv := UITheme.vbox(1)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UITheme.label("НАСТРОЙКИ", 26, UITheme.TEXT))
	hv.add_child(UITheme.dim_label("БУНКЕР-ДЕПО «УГОЛЬНАЯ»  ·  СЕКТОР 07", 11))
	head.add_child(hv)
	var close_top := UITheme.button("ЗАКРЫТЬ", false, 34)
	close_top.custom_minimum_size = Vector2(120, 34)
	close_top.pressed.connect(_close)
	head.add_child(close_top)
	root.add_child(head)
	root.add_child(UITheme.separator(1, UITheme.BORDER))

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.add_theme_font_size_override("font_size", 13)
	_tabs.add_theme_color_override("font_selected_color", UITheme.AMBER)
	_tabs.add_theme_color_override("font_unselected_color", UITheme.DIM)
	_tabs.add_theme_color_override("font_hovered_color", UITheme.TEXT)
	_tabs.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#0c100d"), Color("#2d352c"), 4, 1))
	_tabs.add_theme_stylebox_override("tab_selected", UITheme.panel_style(
		Color("#2b2416"), UITheme.AMBER_DIM, 3, 1))
	_tabs.add_theme_stylebox_override("tab_unselected", UITheme.panel_style(
		Color("#171b17"), Color("#2a312a"), 3, 1))
	_tabs.add_theme_stylebox_override("tab_hovered", UITheme.panel_style(
		Color("#232a22"), Color("#4c554b"), 3, 1))
	root.add_child(_tabs)

	_build_graphics_tab()
	_build_audio_tab()
	_build_controls_tab()
	_build_gameplay_tab()
	_build_accessibility_tab()

	root.add_child(UITheme.separator(1, UITheme.BORDER))
	var footer := UITheme.hbox(10)
	_status = UITheme.dim_label("Изменения применяются сразу.", 11)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(_status)
	footer.add_child(UITheme.spacer())
	var reset := UITheme.button("ПО УМОЛЧАНИЮ", false, 36)
	reset.custom_minimum_size = Vector2(170, 36)
	reset.pressed.connect(_reset_all)
	footer.add_child(reset)
	var apply := UITheme.button("ПРИМЕНИТЬ", true, 36)
	apply.custom_minimum_size = Vector2(150, 36)
	apply.pressed.connect(_apply_all)
	footer.add_child(apply)
	var close := UITheme.button("ГОТОВО", true, 36)
	close.custom_minimum_size = Vector2(120, 36)
	close.pressed.connect(_close)
	footer.add_child(close)
	root.add_child(footer)


# ---------------------------------------------------------------------------
# Вкладки
# ---------------------------------------------------------------------------
func _build_graphics_tab() -> void:
	var v := _tab("ГРАФИКА")
	_section(v, "ОКНО")
	_option(v, "Режим окна", ["В окне", "Полный экран", "Без рамок"],
		[0, 1, 2], "graphics", "window_mode")
	_option(v, "Разрешение", ["1280×720", "1600×900", "1920×1080", "2560×1440", "3840×2160"],
		["1280x720", "1600x900", "1920x1080", "2560x1440", "3840x2160"],
		"graphics", "resolution",
		"Применяется в оконном режиме.")

	_section(v, "КАЧЕСТВО")
	_option(v, "Текстуры", ["Низкое", "Среднее", "Высокое"], [0, 1, 2],
		"graphics", "texture_quality")
	_option(v, "Тени", ["Низкое", "Среднее", "Высокое"], [0, 1, 2],
		"graphics", "shadow_quality")
	_option(v, "Освещение", ["Низкое", "Среднее", "Высокое"], [0, 1, 2],
		"graphics", "lighting_quality")
	_option(v, "Эффекты", ["Низкое", "Среднее", "Высокое"], [0, 1, 2],
		"graphics", "effects_quality", "Свечение и вспышки.")

	_section(v, "ДАЛЬНОСТЬ И ДЕТАЛИ")
	_slider(v, "Дальность прорисовки", 80.0, 500.0, 10.0, "graphics", "draw_distance",
		"%.0f м")
	_slider(v, "Детализация LOD", 0.5, 2.0, 0.05, "graphics", "lod", "%.2f",
		"Меньше — подробнее, больше — быстрее.")
	_option(v, "Сглаживание", ["Выкл", "FXAA", "MSAA 2×", "MSAA 4×", "TAA"],
		[0, 1, 2, 3, 4], "graphics", "antialiasing",
		"TAA доступен только в Forward+. В Compatibility включается FXAA.")

	_section(v, "СИНХРОНИЗАЦИЯ")
	_check(v, "Вертикальная синхронизация", "graphics", "vsync")
	_option(v, "Ограничение FPS", ["Без ограничения", "60", "120", "144", "240"],
		[0, 60, 120, 144, 240], "graphics", "fps_limit")

	_section(v, "ЦВЕТ")
	_slider(v, "Яркость", 0.6, 1.4, 0.01, "graphics", "brightness", "%.2f")
	_slider(v, "Контраст", 0.6, 1.4, 0.01, "graphics", "contrast", "%.2f")
	_slider(v, "Гамма", 0.6, 2.0, 0.01, "graphics", "gamma", "%.2f")


func _build_audio_tab() -> void:
	var v := _tab("ЗВУК")
	_section(v, "ГРОМКОСТЬ")
	_volume(v, "Общая громкость", "master")
	_volume(v, "Музыка и атмосфера", "music")
	_volume(v, "Звуки мира и оружия", "sfx")
	_volume(v, "Голос", "voice")
	_volume(v, "Интерфейс", "ui")
	v.add_child(UITheme.dim_label(
		"Звук синтезируется на лету: внешних аудиофайлов нет.", 11))


func _build_controls_tab() -> void:
	var v := _tab("УПРАВЛЕНИЕ")
	_section(v, "МЫШЬ")
	_slider(v, "Чувствительность", 0.2, 3.0, 0.05, "controls", "mouse_sensitivity",
		"%.2f×")
	_check(v, "Инверсия горизонтали", "controls", "invert_x")
	_check(v, "Инверсия вертикали", "controls", "invert_y")
	_slider(v, "Чувствительность геймпада", 0.5, 2.0, 0.05, "controls",
		"gamepad_sensitivity", "%.2f×")

	_section(v, "КЛАВИШИ")
	v.add_child(UITheme.dim_label(
		"Нажмите на клавишу, затем назначьте новую. ESC — отмена.", 11))
	for action in ["move_forward", "move_back", "move_left", "move_right", "sprint",
			"jump", "crouch", "interact", "fire", "aim", "reload", "melee", "pause"]:
		_bind_row(v, action)

	_section(v, "ГЕЙМПАД")
	v.add_child(UITheme.dim_label(
		"Левый стик — движение, правый — камера. A — прыжок, B — присед, X — действие, "
		+ "Y — перезарядка, LB — бег, RB — удар, Start — пауза.", 11))
	v.add_child(UITheme.dim_label(
		"Курки: LT — прицел, RT — огонь. Назначения геймпада фиксированы.", 11))


func _build_gameplay_tab() -> void:
	var v := _tab("ГЕЙМПЛЕЙ")
	_section(v, "СОХРАНЕНИЕ")
	_check(v, "Автосохранение", "gameplay", "autosave",
		"Каждые 3 минуты реального времени.")
	_section(v, "ПОДСКАЗКИ")
	_check(v, "Показывать подсказки взаимодействия", "gameplay", "hints")
	_section(v, "МИР")
	_info(v, "Сложность", "Одна фиксированная. Мир не подстраивается под игрока.")
	_info(v, "Язык интерфейса", "Русский. Другие языки не планируются.")
	_info(v, "Режим", "Одиночная вылазка. Без PvP и рогалика.")


func _build_accessibility_tab() -> void:
	var v := _tab("ДОСТУПНОСТЬ")
	_section(v, "ИНТЕРФЕЙС")
	_slider(v, "Масштаб интерфейса", 0.8, 1.4, 0.05, "accessibility", "ui_scale",
		"%.0f%%", "", 100.0)
	_option(v, "Цветовая слепота", ["Выкл", "Протанопия", "Дейтеранопия", "Тританопия"],
		[0, 1, 2, 3], "accessibility", "colorblind",
		"Коррекция цветов через экранный фильтр.")
	_section(v, "ПРОЧЕЕ")
	_info(v, "Субтитры", "Озвучки нет — субтитры не требуются.")
	_info(v, "Цветовые метки", "Здоровье, силы и добыча подписаны текстом.")
	_info(v, "Размер шрифта", "Меняется масштабом интерфейса.")


# ---------------------------------------------------------------------------
# Строки и контролы
# ---------------------------------------------------------------------------
func _tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 10)
	var v := UITheme.vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_child(v)
	scroll.add_child(pad)
	var idx := _tabs.get_tab_count()
	_tabs.add_child(scroll)
	_tabs.set_tab_title(idx, title)
	return v


func _section(parent: VBoxContainer, title: String) -> void:
	parent.add_child(_space(8))
	parent.add_child(UITheme.label(title, 11, UITheme.AMBER))
	parent.add_child(UITheme.separator(1, UITheme.BORDER))


func _row(parent: VBoxContainer, title: String, hint := "") -> HBoxContainer:
	var row := UITheme.hbox(16)
	row.custom_minimum_size = Vector2(0, 42)
	var v := UITheme.vbox(1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UITheme.label(title, 14, UITheme.TEXT))
	if hint != "":
		v.add_child(UITheme.dim_label(hint, 11))
	row.add_child(v)
	parent.add_child(row)
	return row


func _option(parent: VBoxContainer, title: String, labels: Array, values: Array,
		section: String, key: String, hint := "") -> void:
	var row := _row(parent, title, hint)
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(270, 34)
	opt.focus_mode = Control.FOCUS_NONE
	opt.add_theme_font_size_override("font_size", 13)
	_style_option(opt)
	for l in labels:
		opt.add_item(str(l))
	var current = Settings.get_value(section, key)
	var idx := values.find(current)
	if idx < 0:
		idx = 0
	opt.select(idx)
	var vals: Array = values
	opt.item_selected.connect(func(i: int): Settings.set_value(section, key, vals[i]))
	row.add_child(opt)


func _slider(parent: VBoxContainer, title: String, minv: float, maxv: float,
		step: float, section: String, key: String, fmt: String, hint := "",
		display_scale := 1.0) -> void:
	var row := _row(parent, title, hint)
	var box := UITheme.hbox(10)
	box.custom_minimum_size = Vector2(270, 0)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var slider := HSlider.new()
	slider.min_value = minv
	slider.max_value = maxv
	slider.step = step
	slider.value = float(Settings.get_value(section, key))
	slider.custom_minimum_size = Vector2(200, 26)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var val := UITheme.label(fmt % (slider.value * display_scale), 12, UITheme.DIM)
	val.custom_minimum_size = Vector2(58, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.value_changed.connect(func(x: float):
		val.text = fmt % (x * display_scale)
		Settings.set_value(section, key, x)
	)
	box.add_child(slider)
	box.add_child(val)
	row.add_child(box)


func _volume(parent: VBoxContainer, title: String, key: String) -> void:
	var row := _row(parent, title)
	var box := UITheme.hbox(10)
	box.custom_minimum_size = Vector2(270, 0)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	slider.value = Settings.get_float("audio", key) * 100.0
	slider.custom_minimum_size = Vector2(200, 26)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var val := UITheme.label("%.0f%%" % slider.value, 12, UITheme.DIM)
	val.custom_minimum_size = Vector2(58, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.value_changed.connect(func(x: float):
		val.text = "%.0f%%" % x
		Settings.set_value("audio", key, x / 100.0)
	)
	box.add_child(slider)
	box.add_child(val)
	row.add_child(box)


func _check(parent: VBoxContainer, title: String, section: String, key: String,
		hint := "") -> void:
	var row := _row(parent, title, hint)
	var cb := CheckBox.new()
	cb.text = "ВКЛ" if Settings.get_bool(section, key) else "ВЫКЛ"
	cb.button_pressed = Settings.get_bool(section, key)
	cb.focus_mode = Control.FOCUS_NONE
	cb.add_theme_font_size_override("font_size", 13)
	cb.add_theme_color_override("font_color", UITheme.TEXT)
	cb.add_theme_color_override("font_pressed_color", UITheme.AMBER)
	cb.add_theme_color_override("font_hover_color", Color.WHITE)
	cb.toggled.connect(func(on: bool):
		cb.text = "ВКЛ" if on else "ВЫКЛ"
		Settings.set_value(section, key, on)
	)
	row.add_child(cb)


func _info(parent: VBoxContainer, title: String, text: String) -> void:
	var row := _row(parent, title)
	var l := UITheme.dim_label(text, 12)
	l.custom_minimum_size = Vector2(320, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)


func _bind_row(parent: VBoxContainer, action: String) -> void:
	var row := _row(parent, str(ACTION_LABELS.get(action, action)))
	var b := UITheme.button("[ %s ]" % Settings.binding_text(action), false, 32)
	b.custom_minimum_size = Vector2(190, 32)
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(func(): _start_capture(action, b))
	row.add_child(b)
	_bind_buttons[action] = b


func _style_option(opt: OptionButton) -> void:
	opt.add_theme_stylebox_override("normal", UITheme.panel_style(
		Color("#20241f"), Color("#333a34"), 3))
	opt.add_theme_stylebox_override("hover", UITheme.panel_style(
		Color("#2a302a"), Color("#4c554b"), 3))
	opt.add_theme_stylebox_override("pressed", UITheme.panel_style(
		Color("#1e1a11"), UITheme.AMBER_DIM, 3))
	opt.add_theme_color_override("font_color", UITheme.TEXT)
	opt.add_theme_color_override("font_hover_color", Color.WHITE)


func _space(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


# ---------------------------------------------------------------------------
# Переназначение клавиш
# ---------------------------------------------------------------------------
func _start_capture(action: String, button: Button) -> void:
	if _capture_action != "":
		return
	_capture_action = action
	_capture_button = button
	button.text = "НАЖМИТЕ..."
	_set_status("Нажмите клавишу или кнопку мыши. ESC — отмена.", UITheme.AMBER)


func _input(event: InputEvent) -> void:
	if _capture_action != "":
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
				_cancel_capture()
			else:
				_assign(event)
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and event.pressed:
			_assign(event)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		_close()
		get_viewport().set_input_as_handled()


func _assign(event: InputEvent) -> void:
	var action := _capture_action
	var conflicts := Settings.set_binding(action, event)
	var text := Settings.binding_text(action)
	if _capture_button != null:
		_capture_button.text = "[ %s ]" % text
	_capture_action = ""
	_capture_button = null
	if conflicts.is_empty():
		_set_status("Назначено: %s" % text, UITheme.GREEN)
	else:
		var names: Array[String] = []
		for c in conflicts:
			names.append(str(ACTION_LABELS.get(c, c)))
		_set_status("Назначено: %s. Снято с: %s." % [text, ", ".join(names)], UITheme.AMBER)


func _cancel_capture() -> void:
	if _capture_button != null and _capture_action != "":
		_capture_button.text = "[ %s ]" % Settings.binding_text(_capture_action)
	_capture_action = ""
	_capture_button = null
	_set_status("Переназначение отменено.", UITheme.DIM)


# ---------------------------------------------------------------------------
# Кнопки
# ---------------------------------------------------------------------------
func _apply_all() -> void:
	Settings.apply_all()
	Settings.save()
	_set_status("Настройки применены и сохранены.", UITheme.GREEN)


func _reset_all() -> void:
	Settings.reset_defaults()
	_rebuild()
	_set_status("Сброшено к настройкам по умолчанию.", UITheme.AMBER)


func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()


func _close() -> void:
	Settings.save()
	closed.emit()
	queue_free()


func _set_status(text: String, color: Color) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", color)
