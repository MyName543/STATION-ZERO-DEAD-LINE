extends Node3D
## Экран бункера: 3D-депо + панель управления.
## UI собран кодом по правилам UITheme, данные приходят из GameState и EventBus.

signal travel_requested(location_id: String, task_id: String)
signal exit_requested

var depot: DepotScene
var ui_layer: CanvasLayer

var _res_values := {}
var _res_chips := {}
var _module_list: VBoxContainer
var _log_box: VBoxContainer
var _time_label: Label
var _day_label: Label
var _crew_label: Label
var _crew_bar: ProgressBar
var _train_bar: ProgressBar
var _train_label: Label
var _pause_btn: Button
var _toast: Label

var _clock: Timer
var _clock_running := true
var _modal_open := false
var _modal_root: Control


func _ready() -> void:
	depot = DepotScene.new()
	add_child(depot)
	_build_ui()
	_connect_signals()
	_build_clock()
	_refresh_all()


func _connect_signals() -> void:
	EventBus.resources_changed.connect(_refresh_resources)
	EventBus.modules_changed.connect(_refresh_modules)
	EventBus.people_changed.connect(_refresh_crew)
	EventBus.time_changed.connect(_refresh_clock)
	EventBus.log_added.connect(_on_log_added)
	EventBus.task_board_changed.connect(func(): _refresh_crew())


func _build_clock() -> void:
	_clock = Timer.new()
	_clock.wait_time = GameState.HOUR_SECONDS
	_clock.autostart = true
	_clock.timeout.connect(_on_clock_tick)
	add_child(_clock)


func _on_clock_tick() -> void:
	if not _clock_running or _modal_open:
		return
	GameState.advance_hours(1)


# ---------------------------------------------------------------------------
# UI: каркас
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(root)

	_build_top_bar(root)
	_build_left_panel(root)
	_build_right_panel(root)
	_build_bottom_bar(root)

	_toast = UITheme.label("", 15, UITheme.AMBER)
	_toast.modulate.a = 0.0
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(-200, 84)
	_toast.custom_minimum_size = Vector2(400, 30)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_toast)

	_modal_root = Control.new()
	_modal_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_modal_root)


func _build_top_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.055, 0.065, 0.06, 0.96), UITheme.BORDER, 0, 0))
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.custom_minimum_size = Vector2(0, 68)
	root.add_child(bar)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	bar.add_child(m)

	var h := UITheme.hbox(16)
	m.add_child(h)

	var time_box := UITheme.vbox(0)
	_day_label = UITheme.label("СУТКИ 1", 12, UITheme.DIM)
	_time_label = UITheme.label("07:00", 26, UITheme.TEXT)
	time_box.add_child(_day_label)
	time_box.add_child(_time_label)
	h.add_child(time_box)

	var clock_state := UITheme.vbox(2)
	clock_state.add_child(UITheme.spacer())
	_pause_btn = UITheme.small_button("ВРЕМЯ ИДЁТ")
	_pause_btn.pressed.connect(_toggle_clock)
	clock_state.add_child(_pause_btn)
	h.add_child(clock_state)

	var sep := ColorRect.new()
	sep.color = UITheme.BORDER
	sep.custom_minimum_size = Vector2(1, 44)
	sep.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	h.add_child(sep)

	var res_box := UITheme.hbox(18)
	for id in DataDB.RESOURCE_IDS:
		var r: Dictionary = DataDB.RESOURCES[id]
		var v := UITheme.vbox(0)
		v.custom_minimum_size = Vector2(64, 0)
		var cap := UITheme.label(r["short"], 11, UITheme.DIM)
		var val := UITheme.label("0", 19, r["color"])
		v.add_child(cap)
		v.add_child(val)
		v.mouse_filter = Control.MOUSE_FILTER_PASS
		v.tooltip_text = "%s · %s" % [r["name"], _resource_hint(id)]
		res_box.add_child(v)
		_res_chips[id] = val
	h.add_child(res_box)

	h.add_child(UITheme.spacer())

	var actions := UITheme.hbox(8)
	var b_save := UITheme.small_button("СОХРАНИТЬ")
	b_save.pressed.connect(func(): SaveSystem.save_game(false); _show_toast("Сохранено"))
	actions.add_child(b_save)
	var b_menu := UITheme.small_button("В МЕНЮ")
	b_menu.pressed.connect(func():
		SaveSystem.save_game(true)
		exit_requested.emit())
	actions.add_child(b_menu)
	h.add_child(actions)


func _build_left_panel(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.06, 0.07, 0.066, 0.93), UITheme.BORDER, 4))
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(18, 86)
	panel.custom_minimum_size = Vector2(372, 0)
	panel.size = Vector2(372, 560)
	panel.anchor_bottom = 1.0
	panel.offset_bottom = -92
	root.add_child(panel)

	var v := UITheme.vbox(8)
	panel.add_child(v)

	var head := UITheme.hbox(8)
	head.add_child(UITheme.label("МОДУЛИ БУНКЕРА", 15, UITheme.AMBER))
	head.add_child(UITheme.spacer())
	var hint := UITheme.dim_label("выберите модуль", 12)
	head.add_child(hint)
	v.add_child(head)
	v.add_child(UITheme.separator())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)

	_module_list = UITheme.vbox(6)
	_module_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_module_list)


func _build_right_panel(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.06, 0.07, 0.066, 0.93), UITheme.BORDER, 4))
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.position = Vector2(-338, 86)
	panel.size = Vector2(320, 420)
	panel.anchor_bottom = 1.0
	panel.offset_bottom = -92
	panel.offset_left = -338
	panel.offset_right = -18
	root.add_child(panel)

	var v := UITheme.vbox(8)
	panel.add_child(v)
	v.add_child(UITheme.label("СОСТОЯНИЕ ДЕПО", 15, UITheme.AMBER))
	v.add_child(UITheme.separator())

	# Экипаж
	var crew := UITheme.vbox(4)
	var ch := UITheme.hbox(6)
	ch.add_child(UITheme.label("ЭКИПАЖ", 12, UITheme.DIM))
	ch.add_child(UITheme.spacer())
	_crew_label = UITheme.label("0/0", 13, UITheme.TEXT)
	ch.add_child(_crew_label)
	crew.add_child(ch)
	_crew_bar = UITheme.bar(50, 100, UITheme.TEAL, 5)
	crew.add_child(_crew_bar)
	var crew_btn := UITheme.small_button("УПРАВЛЯТЬ ЛЮДЬМИ")
	crew_btn.pressed.connect(_open_people)
	crew.add_child(crew_btn)
	v.add_child(crew)

	v.add_child(UITheme.separator())

	# Поезд
	var train := UITheme.vbox(4)
	var th := UITheme.hbox(6)
	th.add_child(UITheme.label("СОСТАВ «ГВОЗДЬ»", 12, UITheme.DIM))
	th.add_child(UITheme.spacer())
	_train_label = UITheme.label("100%", 13, UITheme.TEXT)
	th.add_child(_train_label)
	train.add_child(th)
	_train_bar = UITheme.bar(100, 100, UITheme.AMBER, 5)
	train.add_child(_train_bar)
	var t_btn := UITheme.small_button("СОСТОЯНИЕ СОСТАВА")
	t_btn.pressed.connect(_open_train)
	train.add_child(t_btn)
	v.add_child(train)

	v.add_child(UITheme.separator())
	v.add_child(UITheme.label("ЖУРНАЛ", 12, UITheme.DIM))
	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(lscroll)
	_log_box = UITheme.vbox(4)
	_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(_log_box)


func _build_bottom_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color(0.05, 0.06, 0.056, 0.97), UITheme.BORDER, 0, 0))
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -74
	root.add_child(bar)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 9)
	m.add_theme_constant_override("margin_bottom", 9)
	bar.add_child(m)
	var h := UITheme.hbox(10)
	m.add_child(h)

	var hint := UITheme.dim_label("ЛКМ — вращать · колесо — масштаб", 12)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(hint)
	h.add_child(UITheme.spacer())

	var b_tasks := UITheme.button("ДОСКА ЗАДАНИЙ", true, 44)
	b_tasks.pressed.connect(_open_tasks)
	h.add_child(b_tasks)

	var b_people := UITheme.button("ЛЮДИ", false, 44)
	b_people.pressed.connect(_open_people)
	h.add_child(b_people)

	var b_raid := UITheme.button("ВЫЕЗД НА СОСТАВЕ", false, 44)
	b_raid.pressed.connect(_open_locations)
	h.add_child(b_raid)

	var b_wait := UITheme.button("+1 ЧАС", false, 44)
	b_wait.pressed.connect(func(): GameState.advance_hours(1))
	h.add_child(b_wait)


# ---------------------------------------------------------------------------
# Обновление данных
# ---------------------------------------------------------------------------
func _refresh_all() -> void:
	_refresh_resources(GameState.resources)
	_refresh_modules()
	_refresh_crew()
	_refresh_clock(GameState.day, GameState.hour)
	_rebuild_log()


func _refresh_resources(res: Dictionary) -> void:
	for id in _res_chips:
		var v: float = float(res.get(id, 0.0))
		var txt := str(int(v)) if v >= 100.0 else ("%.1f" % v if v < 20.0 and v != floor(v) else str(int(v)))
		_res_chips[id].text = txt
		_res_chips[id].add_theme_color_override("font_color",
			UITheme.RED if v < 3.0 else DataDB.RESOURCES[id]["color"])


func _refresh_modules() -> void:
	if _module_list == null:
		return
	for c in _module_list.get_children():
		c.queue_free()
	for id in DataDB.MODULE_ORDER:
		var m: Dictionary = GameState.modules[id]
		var def: Dictionary = DataDB.MODULES[id]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#191d1a"), Color("#2c332c"), 3))
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var iv := UITheme.vbox(3)
		card.add_child(iv)

		var top := UITheme.hbox(6)
		var name_l := UITheme.label(def["name"], 14, UITheme.TEXT)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(name_l)
		top.add_child(UITheme.chip("УР. %d" % int(m["level"]), UITheme.AMBER))
		iv.add_child(top)

		var slots: int = int(def.get("worker_slots", 0))
		var workers: Array = m["workers"]
		var sub := UITheme.dim_label("", 12)
		if slots > 0:
			sub.text = "Работники: %d/%d" % [workers.size(), slots]
		else:
			sub.text = "Обслуживание: автоматическое"
		iv.add_child(sub)

		# Производство за час
		var line := UITheme.hbox(10)
		for res in def.get("prod", {}):
			var amount: float = float(def["prod"][res]) * float(m["level"])
			line.add_child(UITheme.label("+%.1f %s" % [amount, DataDB.RESOURCES[res]["short"]],
				12, DataDB.RESOURCES[res]["color"]))
		for res in def.get("consume", {}):
			var amount2: float = float(def["consume"][res]) * float(m["level"])
			line.add_child(UITheme.label("−%.1f %s" % [amount2, DataDB.RESOURCES[res]["short"]],
				12, UITheme.DIM))
		if line.get_child_count() == 0:
			line.add_child(UITheme.dim_label("пассивный модуль", 12))
		iv.add_child(line)

		var cond: float = float(m["condition"]) * 100.0
		iv.add_child(UITheme.bar(cond, 100.0,
			UITheme.GREEN if cond > 60 else (UITheme.AMBER if cond > 30 else UITheme.RED), 3))

		card.gui_input.connect(_on_module_card_input.bind(id))
		_module_list.add_child(card)


func _on_module_card_input(event: InputEvent, id: String) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_module(id)


func _refresh_crew() -> void:
	if _crew_label == null:
		return
	var n := GameState.people.size()
	var assigned := 0
	var morale := 0.0
	for p in GameState.people:
		if str(p["module"]) != "":
			assigned += 1
		morale += float(p["morale"])
	morale /= max(1, n)
	_crew_label.text = "%d человек · %d на смене" % [n, assigned]
	_crew_bar.value = morale
	_train_label.text = "%d%%" % int(GameState.train.get("condition", 0))
	_train_bar.value = float(GameState.train.get("condition", 0))
	_train_bar.add_theme_stylebox_override("fill", _bar_fill(
		UITheme.GREEN if float(GameState.train.get("condition", 0)) > 60 else UITheme.AMBER))


func _bar_fill(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(2)
	return s


func _refresh_clock(d: int, h: int) -> void:
	if _day_label == null:
		return
	_day_label.text = "СУТКИ %d · %s" % [d, _part_of_day(h)]
	_time_label.text = "%02d:00" % h


func _part_of_day(h: int) -> String:
	if h < 6:
		return "НОЧЬ"
	if h < 12:
		return "УТРО"
	if h < 18:
		return "ДЕНЬ"
	return "ВЕЧЕР"


func _rebuild_log() -> void:
	if _log_box == null:
		return
	for c in _log_box.get_children():
		c.queue_free()
	var lines: Array = GameState.log_lines
	var start: int = max(0, lines.size() - 10)
	for i in range(start, lines.size()):
		_add_log_line(lines[i])


func _on_log_added(text: String, kind: String) -> void:
	if _log_box == null:
		return
	_add_log_line({"day": GameState.day, "hour": GameState.hour, "text": text, "kind": kind})
	while _log_box.get_child_count() > 12:
		var oldest := _log_box.get_child(0)
		oldest.queue_free()
		_log_box.remove_child(oldest)
	_show_toast(text)


func _add_log_line(entry: Dictionary) -> void:
	var color := UITheme.TEXT
	match str(entry.get("kind", "info")):
		"warn": color = Color("#d98a5a")
		"good": color = Color("#9ab77a")
		"system": color = UITheme.TEAL
		"hint": color = UITheme.DIM
	var l := UITheme.label("%02d:%02d  %s" % [int(entry.get("hour", 0)), 0, entry.get("text", "")],
		12, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_box.add_child(l)


func _show_toast(text: String) -> void:
	if _toast == null:
		return
	_toast.text = text
	var tw := create_tween()
	_toast.modulate.a = 0.0
	tw.tween_property(_toast, "modulate:a", 1.0, 0.15)
	tw.tween_interval(2.6)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.5)


func _toggle_clock() -> void:
	_clock_running = not _clock_running
	_pause_btn.text = "ВРЕМЯ ИДЁТ" if _clock_running else "ПАУЗА"
	_pause_btn.add_theme_color_override("font_color",
		UITheme.TEXT if _clock_running else UITheme.AMBER)


func _resource_hint(id: String) -> String:
	match id:
		"food": return "Едят люди. Падение до нуля бьёт по здоровью."
		"water": return "Питьё и ферма."
		"energy": return "Питает модули. Производится генератором."
		"materials": return "Стройка, ремонт, топливо генератора."
		"medicine": return "Лечение людей."
		"crystals": return "Руны и редкие улучшения."
		"components": return "Оружие, поезд, сложные модули."
		"data": return "Исследования и лор."
	return ""


# ---------------------------------------------------------------------------
# Модальные окна
# ---------------------------------------------------------------------------
func _open_modal(title: String, size := Vector2(780, 600)) -> VBoxContainer:
	_close_modal()
	_modal_open = true
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.011, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_root.add_child(dim)
	_modal_root.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = size
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#111512"), Color("#3b443b"), 5, 1))
	center.add_child(panel)

	var outer := UITheme.vbox(8)
	panel.add_child(outer)
	var head := UITheme.hbox(10)
	head.add_child(UITheme.label(title, 20, UITheme.TEXT))
	head.add_child(UITheme.spacer())
	var close := UITheme.small_button("ЗАКРЫТЬ  ✕")
	close.pressed.connect(_close_modal)
	head.add_child(close)
	outer.add_child(head)
	outer.add_child(UITheme.separator())

	var body := UITheme.vbox(10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	return body


func _close_modal() -> void:
	_modal_open = false
	if _modal_root == null:
		return
	for c in _modal_root.get_children():
		c.queue_free()
	_modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _open_module(id: String) -> void:
	var m: Dictionary = GameState.modules[id]
	var def: Dictionary = DataDB.MODULES[id]
	var body := _open_modal(def["name"], Vector2(760, 620))

	var sub := UITheme.dim_label(def["desc"], 14)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(sub)

	var stats := UITheme.hbox(28)
	stats.add_child(UITheme.label("Уровень %d / %d" % [int(m["level"]), int(def["max_level"])], 16, UITheme.AMBER))
	stats.add_child(UITheme.label("Состояние: %d%%" % int(float(m["condition"]) * 100.0), 15, UITheme.TEXT))
	body.add_child(stats)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 6)
	for res in def.get("prod", {}):
		var amount: float = float(def["prod"][res]) * float(m["level"])
		grid.add_child(UITheme.dim_label("Производит за час:"))
		grid.add_child(UITheme.label("%s %+.1f" % [DataDB.RESOURCES[res]["name"], amount], 15,
			DataDB.RESOURCES[res]["color"]))
	for res in def.get("consume", {}):
		var amount2: float = float(def["consume"][res]) * float(m["level"])
		grid.add_child(UITheme.dim_label("Потребляет за час:"))
		grid.add_child(UITheme.label("%s −%.2f" % [DataDB.RESOURCES[res]["name"], amount2], 15, UITheme.DIM))
	body.add_child(grid)
	body.add_child(UITheme.separator())

	# Улучшение
	var up := UITheme.hbox(14)
	var next_level := int(m["level"]) + 1
	if next_level <= int(def["max_level"]):
		var cost := DataDB.module_upgrade_cost(id, int(m["level"]))
		var cost_box := UITheme.hbox(10)
		for res in cost:
			var enough := float(GameState.resources.get(res, 0)) >= float(cost[res])
			cost_box.add_child(UITheme.label("%s %d" % [DataDB.RESOURCES[res]["short"], int(cost[res])],
				14, UITheme.TEXT if enough else UITheme.RED))
		up.add_child(UITheme.label("Улучшить до ур. %d:" % next_level, 14, UITheme.DIM))
		up.add_child(cost_box)
		up.add_child(UITheme.spacer())
		var b_up := UITheme.button("УЛУЧШИТЬ", true, 38)
		b_up.disabled = not GameState.can_afford(cost)
		b_up.pressed.connect(func():
			if GameState.upgrade_module(id):
				_open_module(id)
				_refresh_modules()
		)
		up.add_child(b_up)
	else:
		up.add_child(UITheme.label("Максимальный уровень.", 14, UITheme.AMBER))
	body.add_child(up)
	body.add_child(UITheme.separator())

	# Работники
	var slots: int = int(def.get("worker_slots", 0))
	if slots > 0:
		body.add_child(UITheme.label("Работники  %d / %d" % [m["workers"].size(), slots], 16, UITheme.TEXT))
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.custom_minimum_size = Vector2(0, 190)
		body.add_child(scroll)
		var list := UITheme.vbox(6)
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(list)

		for p in GameState.people:
			var row := PanelContainer.new()
			row.add_theme_stylebox_override("panel", UITheme.panel_style(Color("#171b18"), Color("#2a302a"), 2))
			var rh := UITheme.hbox(10)
			row.add_child(rh)
			var assigned_here: bool = str(p["module"]) == id
			rh.add_child(UITheme.label(p["name"], 14, UITheme.TEXT))
			rh.add_child(UITheme.dim_label(DataDB.get_role_name(p["role"])))
			rh.add_child(UITheme.spacer())
			if assigned_here:
				var b_off := UITheme.small_button("СНЯТЬ")
				b_off.pressed.connect(func():
					GameState.assign_person(p["id"], "")
					_open_module(id)
				)
				rh.add_child(b_off)
			elif str(p["module"]) == "":
				var b_on := UITheme.small_button("НАЗНАЧИТЬ")
				b_on.disabled = m["workers"].size() >= slots or float(p["health"]) <= 0.0
				b_on.pressed.connect(func():
					if GameState.assign_person(p["id"], id):
						_open_module(id)
				)
				rh.add_child(b_on)
			else:
				rh.add_child(UITheme.dim_label("занят: " + DataDB.get_module_name(str(p["module"]))))
			list.add_child(row)
	else:
		body.add_child(UITheme.dim_label("Модуль не требует постоянного работника."))


func _open_people() -> void:
	var body := _open_modal("ЛЮДИ БУНКЕРА", Vector2(860, 640))
	body.add_child(UITheme.dim_label(
		"Люди работают в модулях, едят, устают и теряют мораль. Назначение меняется в любой момент.",
		13))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var list := UITheme.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	for p in GameState.people:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(Color("#161a17"), Color("#2a302a"), 3))
		var v := UITheme.vbox(5)
		card.add_child(v)

		var h := UITheme.hbox(10)
		h.add_child(UITheme.label(p["name"], 16, UITheme.TEXT))
		h.add_child(UITheme.chip(DataDB.get_role_name(p["role"]), UITheme.TEAL))
		h.add_child(UITheme.spacer())
		var skill := UITheme.label("Навык %d" % int(p["skill"]), 12, UITheme.DIM)
		h.add_child(skill)
		v.add_child(h)

		var bio := UITheme.dim_label(p.get("bio", ""), 12)
		bio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(bio)

		var bars := UITheme.hbox(18)
		bars.add_child(UITheme.label("Здоровье", 12, UITheme.DIM))
		var hb := UITheme.bar(float(p["health"]), 100.0, UITheme.GREEN, 5)
		hb.custom_minimum_size = Vector2(110, 5)
		bars.add_child(hb)
		bars.add_child(UITheme.label("Мораль", 12, UITheme.DIM))
		var mb := UITheme.bar(float(p["morale"]), 100.0, UITheme.TEAL, 5)
		mb.custom_minimum_size = Vector2(110, 5)
		bars.add_child(mb)
		bars.add_child(UITheme.spacer())
		var heal := UITheme.small_button("ЛЕЧИТЬ · 2 МЕД")
		heal.disabled = float(p["health"]) >= 99.5 or float(GameState.resources.get("medicine", 0)) < 2
		heal.pressed.connect(func():
			GameState.heal_person(p["id"])
			_open_people()
		)
		bars.add_child(heal)
		v.add_child(bars)

		var assign := UITheme.hbox(8)
		assign.add_child(UITheme.label("Назначение:", 12, UITheme.DIM))
		var opt := OptionButton.new()
		opt.add_theme_font_size_override("font_size", 12)
		opt.custom_minimum_size = Vector2(240, 30)
		var mods := [""] + DataDB.WORK_MODULES
		for mid in mods:
			var txt := "Без назначения" if mid == "" else DataDB.get_module_name(mid)
			if mid != "":
				txt += "  (%d/%d)" % [GameState.modules[mid]["workers"].size(),
					int(DataDB.MODULES[mid].get("worker_slots", 0))]
			opt.add_item(txt)
			if str(p["module"]) == mid:
				opt.select(opt.item_count - 1)
		opt.item_selected.connect(func(index: int):
			var target: String = mods[index]
			GameState.assign_person(p["id"], target)
			_open_people()
		)
		assign.add_child(opt)
		assign.add_child(UITheme.spacer())
		v.add_child(assign)
		list.add_child(card)


func _open_tasks() -> void:
	var body := _open_modal("ДОСКА ЗАДАНИЙ", Vector2(880, 660))
	body.add_child(UITheme.dim_label(
		"Контракты обновляются каждые сутки. Выезд занимает время состава и несёт риск.",
		13))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var list := UITheme.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	if GameState.tasks.is_empty():
		list.add_child(UITheme.dim_label("Пока новых контрактов нет. Подождите смену.", 14))
	for t in GameState.tasks:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(Color("#161a17"), Color("#2f362f"), 3))
		var v := UITheme.vbox(6)
		card.add_child(v)
		var h := UITheme.hbox(10)
		h.add_child(UITheme.label(t["title"], 17, UITheme.TEXT))
		h.add_child(UITheme.spacer())
		h.add_child(UITheme.chip("РИСК %d/3" % int(t["risk"]),
			UITheme.RED if int(t["risk"]) >= 3 else (UITheme.AMBER if int(t["risk"]) == 2 else UITheme.TEAL)))
		v.add_child(h)
		var giver := UITheme.dim_label("Источник: " + str(t["giver"]), 12)
		v.add_child(giver)
		var desc := UITheme.label(t["desc"], 13, Color("#c4bdac"))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(desc)
		var rew := UITheme.hbox(12)
		rew.add_child(UITheme.dim_label("Награда:"))
		for res in t["reward"]:
			rew.add_child(UITheme.label("+%s %s" % [str(t["reward"][res]), DataDB.RESOURCES[res]["short"]],
				13, DataDB.RESOURCES[res]["color"]))
		rew.add_child(UITheme.spacer())
		var b := UITheme.button("ПРИНЯТЬ И ВЫЕХАТЬ", true, 36)
		var task_id: String = str(t["id"])
		var dest: String = str(t.get("location", "depot_yard"))
		b.pressed.connect(func():
			GameState.accept_task(task_id)
			_close_modal()
			travel_requested.emit(dest, task_id)
		)
		rew.add_child(b)
		v.add_child(rew)
		list.add_child(card)


func _open_locations() -> void:
	var body := _open_modal("КУДА ИДЁТ СОСТАВ", Vector2(880, 560))
	body.add_child(UITheme.dim_label(
		"Свободная вылазка: лут зависит от риска. Можно вернуться с пустыми руками — но живыми.",
		13))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var list := UITheme.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for id in DataDB.LOCATIONS:
		var loc: Dictionary = DataDB.LOCATIONS[id]
		var loc_id: String = str(id)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(Color("#161a17"), Color("#2f362f"), 3))
		var h := UITheme.hbox(14)
		card.add_child(h)
		var v := UITheme.vbox(4)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UITheme.label(loc["name"], 18, UITheme.TEXT))
		v.add_child(UITheme.dim_label(loc["subtitle"], 12))
		var d := UITheme.label(loc["desc"], 13, Color("#c4bdac"))
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
		var rew := UITheme.hbox(10)
		for res in loc["reward"]:
			rew.add_child(UITheme.label("+%s %s" % [str(loc["reward"][res]), DataDB.RESOURCES[res]["short"]],
				12, DataDB.RESOURCES[res]["color"]))
		v.add_child(rew)
		h.add_child(v)
		var side := UITheme.vbox(6)
		side.custom_minimum_size = Vector2(150, 0)
		side.add_child(UITheme.chip("РИСК %d/3" % int(loc["risk"]),
			UITheme.RED if int(loc["risk"]) >= 3 else UITheme.AMBER))
		var b := UITheme.button("ОТПРАВИТЬ", true, 40)
		b.pressed.connect(func():
			_close_modal()
			travel_requested.emit(loc_id, "")
		)
		side.add_child(b)
		h.add_child(side)
		list.add_child(card)


func _open_train() -> void:
	var body := _open_modal("БРОНЕПОЕЗД «ГВОЗДЬ»", Vector2(760, 480))
	var cond := float(GameState.train.get("condition", 0.0))
	body.add_child(UITheme.label("Состояние: %d%%" % int(cond), 18, UITheme.TEXT))
	var b := UITheme.bar(cond, 100.0, UITheme.AMBER, 10)
	b.custom_minimum_size = Vector2(0, 10)
	body.add_child(b)
	body.add_child(UITheme.separator())

	var info := UITheme.vbox(6)
	info.add_child(UITheme.label("Локомотив: «Гвоздь», серия ТЭ-3 (переделан)", 14, UITheme.DIM))
	info.add_child(UITheme.label("Броня: накладные листы, таранная рама", 14, UITheme.DIM))
	info.add_child(UITheme.label("Вагоны: жилой · мастерская · склад", 14, UITheme.DIM))
	info.add_child(UITheme.label("Экипаж: 3 человека (в разработке)", 14, UITheme.DIM))
	body.add_child(info)
	body.add_child(UITheme.spacer())

	var row := UITheme.hbox(12)
	row.add_child(UITheme.label("Ремонт: 25 материалов → +30%", 14, UITheme.TEXT))
	row.add_child(UITheme.spacer())
	var repair := UITheme.button("РЕМОНТИРОВАТЬ", true, 40)
	repair.disabled = cond >= 99.5 or float(GameState.resources.get("materials", 0)) < 25
	repair.pressed.connect(func():
		if GameState.spend({"materials": 25}):
			GameState.train["condition"] = min(100.0, cond + 30.0)
			GameState.add_log("Состав отремонтирован: +30% состояния.", "good")
			_refresh_crew()
			_open_train()
	)
	row.add_child(repair)
	body.add_child(row)
