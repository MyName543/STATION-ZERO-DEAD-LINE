extends Control
## Инвентарь: рюкзак, склад и питомец. Один экран на бункер и вылазку.
## Состояние живёт в GameState, здесь только отображение и действия.

signal closed

var mode := "bunker"          # bunker | expedition
var _tabs: TabContainer
var _carry_list: VBoxContainer
var _stash_list: VBoxContainer
var _pet_box: VBoxContainer
var _weight_label: Label
var _status: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 230
	_build()
	EventBus.inventory_changed.connect(_refresh)
	EventBus.pet_changed.connect(_refresh)
	_refresh()


func _exit_tree() -> void:
	if EventBus.inventory_changed.is_connected(_refresh):
		EventBus.inventory_changed.disconnect(_refresh)
	if EventBus.pet_changed.is_connected(_refresh):
		EventBus.pet_changed.disconnect(_refresh)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.011, 0.009, 0.84)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(900, 610)
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#0e1310"), Color("#3c463b"), 5, 1))
	center.add_child(panel)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 22)
	pad.add_theme_constant_override("margin_right", 22)
	pad.add_theme_constant_override("margin_top", 16)
	pad.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(pad)
	var root := UITheme.vbox(8)
	pad.add_child(root)

	var head := UITheme.hbox(12)
	var hv := UITheme.vbox(1)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UITheme.label("ИНВЕНТАРЬ", 26, UITheme.TEXT))
	hv.add_child(UITheme.dim_label("ЛИЧНЫЙ РЮКЗАК И ОБЩИЙ СКЛАД", 11))
	head.add_child(hv)
	_weight_label = UITheme.label("", 12, UITheme.DIM)
	_weight_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_weight_label)
	var close := UITheme.button("ЗАКРЫТЬ", false, 34)
	close.custom_minimum_size = Vector2(120, 34)
	close.pressed.connect(_close)
	head.add_child(close)
	root.add_child(head)
	root.add_child(UITheme.separator(1, UITheme.BORDER))

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.add_theme_font_size_override("font_size", 13)
	_tabs.add_theme_color_override("font_selected_color", UITheme.AMBER)
	_tabs.add_theme_color_override("font_unselected_color", UITheme.DIM)
	_tabs.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#0c100d"), Color("#2d352c"), 4, 1))
	_tabs.add_theme_stylebox_override("tab_selected", UITheme.panel_style(
		Color("#2b2416"), UITheme.AMBER_DIM, 3, 1))
	_tabs.add_theme_stylebox_override("tab_unselected", UITheme.panel_style(
		Color("#171b17"), Color("#2a312a"), 3, 1))
	root.add_child(_tabs)

	_carry_list = _tab("РЮКЗАК")
	_stash_list = _tab("СКЛАД")
	_pet_box = _tab("ПИТОМЕЦ")
	if mode == "expedition":
		_tabs.set_tab_hidden(1, true)

	root.add_child(UITheme.separator(1, UITheme.BORDER))
	_status = UITheme.dim_label("Расходники применяются сразу. Оружие и броня — через «Надеть».", 11)
	root.add_child(_status)


func _tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 10)
	var v := UITheme.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_child(v)
	scroll.add_child(pad)
	var idx := _tabs.get_tab_count()
	_tabs.add_child(scroll)
	_tabs.set_tab_title(idx, title)
	return v


func _refresh() -> void:
	if _carry_list == null:
		return
	_clear(_carry_list)
	_clear(_stash_list)
	_clear(_pet_box)
	_weight_label.text = "РЮКЗАК  %.1f / %.0f кг" % [
		GameState.carried_weight(), GameState.BAG_CAPACITY]
	_weight_label.add_theme_color_override("font_color",
		UITheme.AMBER if GameState.carried_weight() >= GameState.BAG_CAPACITY - 0.5 else UITheme.DIM)
	_fill_bag(_carry_list, GameState.carried_items, true)
	_fill_personal_loot(_carry_list)
	_fill_bag(_stash_list, GameState.stash, false)
	_fill_pet()


func _fill_personal_loot(box: VBoxContainer) -> void:
	if GameState.personal_loot.is_empty():
		return
	var head := UITheme.hbox(8)
	head.add_child(UITheme.label("ЛИЧНЫЕ ПРИПАСЫ", 13, UITheme.TEAL))
	head.add_child(UITheme.dim_label(
		"остаются у вас, пока вы сами не выгрузите их в общий склад", 10))
	head.add_child(UITheme.spacer())
	if mode == "bunker":
		var all := UITheme.small_button("ВЫГРУЗИТЬ ВСЁ")
		all.custom_minimum_size = Vector2(142, 30)
		all.pressed.connect(_unload_personal.bind("", -1.0))
		head.add_child(all)
	box.add_child(head)
	var ids: Array = GameState.personal_loot.keys()
	ids.sort()
	for raw_id in ids:
		var id := str(raw_id)
		var amount := float(GameState.personal_loot.get(id, 0.0))
		if amount <= 0.0:
			continue
		var info: Dictionary = DataDB.RESOURCES.get(id, {})
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#141b17"), Color("#2d3a32"), 3))
		var h := UITheme.hbox(10)
		row.add_child(h)
		var swatch := ColorRect.new()
		swatch.color = info.get("color", Color("#7f9a6a"))
		swatch.custom_minimum_size = Vector2(6, 36)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(swatch)
		var v := UITheme.vbox(1)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UITheme.label(str(info.get("name", id)), 13, UITheme.TEXT))
		v.add_child(UITheme.dim_label("%.1f кг · %.0f ед." % [amount, amount], 10))
		h.add_child(v)
		if mode == "bunker":
			var put := UITheme.small_button("В СКЛАД")
			put.custom_minimum_size = Vector2(108, 30)
			put.pressed.connect(_unload_personal.bind(id, amount))
			h.add_child(put)
		box.add_child(row)
	box.add_child(UITheme.separator(1, Color("#243029")))


func _unload_personal(id: String, amount: float) -> void:
	if Coop.is_client():
		var moved := GameState.take_personal_loot(id, amount)
		if moved.is_empty():
			return
		Coop.player_action("unload_loot", {"loot": moved})
		_set_status("Припасы отправлены на общий склад.", UITheme.GREEN)
		_refresh()
		return
	var moved := GameState.unload_personal_loot(id, amount)
	_set_status("На общий склад: %d." % moved.size() if not moved.is_empty()
		else "Нечего выгружать.", UITheme.GREEN if not moved.is_empty() else UITheme.AMBER)
	_refresh()


func _clear(box: VBoxContainer) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _fill_bag(box: VBoxContainer, bag: Dictionary, carried: bool) -> void:
	if bag.is_empty():
		box.add_child(UITheme.dim_label(
			"Пусто." if carried else "Склад пуст. Личная добыча остаётся в рюкзаке.", 13))
		return
	var ids: Array = bag.keys()
	ids.sort()
	for raw_id in ids:
		var id := str(raw_id)
		var count := int(bag[raw_id])
		if count <= 0:
			continue
		var def := ItemDB.get_item(id)
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color("#161a17"), Color("#2f362f"), 3))
		var h := UITheme.hbox(10)
		row.add_child(h)
		var swatch := ColorRect.new()
		swatch.color = ItemDB.item_color(id)
		swatch.custom_minimum_size = Vector2(6, 40)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(swatch)
		var v := UITheme.vbox(1)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_row := UITheme.hbox(8)
		name_row.add_child(UITheme.label(ItemDB.item_name(id), 14, UITheme.TEXT))
		var count_lbl := UITheme.label("×%d" % count, 12, UITheme.AMBER)
		name_row.add_child(count_lbl)
		if ItemDB.is_illegal(id):
			name_row.add_child(UITheme.chip("РИСК", UITheme.RED))
		v.add_child(name_row)
		var info := "%.1f кг · %.0f ценность" % [
			ItemDB.item_weight(id) * count, ItemDB.item_value(id) * count]
		v.add_child(UITheme.dim_label(info + " · " + str(def.get("desc", "")), 10))
		h.add_child(v)

		var kind := ItemDB.item_kind(id)
		if kind == "consumable":
			var use := UITheme.small_button("ИСПОЛЬЗОВАТЬ")
			use.custom_minimum_size = Vector2(128, 30)
			use.pressed.connect(_on_action.bind(id, "use", carried))
			h.add_child(use)
		if kind == "weapon" or kind == "armor":
			var slot := "weapon" if kind == "weapon" else "armor"
			var equipped := str(GameState.equipment.get(slot, "")) == id
			var equip := UITheme.small_button("НАДЕТО" if equipped else "НАТЯНУТЬ")
			equip.disabled = equipped
			equip.custom_minimum_size = Vector2(108, 30)
			equip.pressed.connect(_on_action.bind(id, "equip", carried))
			h.add_child(equip)
		if carried and mode == "bunker":
			var store := UITheme.small_button("В СКЛАД")
			store.custom_minimum_size = Vector2(94, 30)
			store.pressed.connect(_on_action.bind(id, "store", true))
			h.add_child(store)
		elif not carried and mode == "bunker":
			var take := UITheme.small_button("В РЮКЗАК")
			take.custom_minimum_size = Vector2(104, 30)
			take.pressed.connect(_on_action.bind(id, "take", false))
			h.add_child(take)
		if carried:
			var drop := UITheme.small_button("ВЫБРОСИТЬ")
			drop.custom_minimum_size = Vector2(100, 30)
			drop.pressed.connect(_on_action.bind(id, "drop", true))
			h.add_child(drop)
		box.add_child(row)


func _fill_pet() -> void:
	var adopted := bool(GameState.pet.get("adopted", false))
	if not adopted:
		_pet_box.add_child(UITheme.dim_label(
			"Питомца нет. Найди собаку в депо или приручи её в вылазке.", 13))
		return
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.panel_style(
		Color("#161a17"), Color("#3a433a"), 4))
	var v := UITheme.vbox(6)
	card.add_child(v)
	var head := UITheme.hbox(10)
	head.add_child(UITheme.label(GameState.pet_name(), 20, UITheme.TEXT))
	head.add_child(UITheme.chip("СОБАКА", UITheme.TEAL))
	head.add_child(UITheme.spacer())
	head.add_child(UITheme.dim_label("Бонус к добыче +%d%%" % int(GameState.pet_bonus() * 100.0), 11))
	v.add_child(head)
	v.add_child(UITheme.dim_label(
		"Идёт рядом, рычит на рейдеров и поднимает мораль. Кормить — из рюкзака.", 11))
	v.add_child(UITheme.separator(1, Color("#2b352b")))
	var hunger := UITheme.hbox(8)
	hunger.add_child(UITheme.dim_label("СЫТОСТЬ", 11))
	hunger.add_child(UITheme.spacer())
	hunger.add_child(UITheme.label("%d%%" % int(100.0 - float(GameState.pet.get("hunger", 0.0))), 11, UITheme.TEXT))
	v.add_child(hunger)
	v.add_child(UITheme.bar(100.0 - float(GameState.pet.get("hunger", 0.0)), 100, UITheme.GREEN, 5))
	var loyalty := UITheme.hbox(8)
	loyalty.add_child(UITheme.dim_label("ПРИВЯЗАННОСТЬ", 11))
	loyalty.add_child(UITheme.spacer())
	loyalty.add_child(UITheme.label("%d%%" % int(GameState.pet.get("loyalty", 0.0)), 11, UITheme.TEXT))
	v.add_child(loyalty)
	v.add_child(UITheme.bar(float(GameState.pet.get("loyalty", 0.0)), 100, UITheme.AMBER, 5))
	var actions := UITheme.hbox(8)
	actions.add_child(UITheme.spacer())
	var feed := UITheme.button("НАКОРМИТЬ", true, 36)
	feed.custom_minimum_size = Vector2(160, 36)
	feed.disabled = GameState.item_count("pet_food", "stash") <= 0 \
		and GameState.item_count("pet_food", "carry") <= 0
	feed.pressed.connect(func():
		if GameState.feed_pet():
			_set_status("Питомец накормлен.", UITheme.GREEN)
		else:
			_set_status("Нет корма. Поищи в контейнерах.", UITheme.AMBER)
		_refresh())
	actions.add_child(feed)
	v.add_child(actions)
	_pet_box.add_child(card)


func _on_action(id: String, action: String, from_carry: bool) -> void:
	match action:
		"use":
			if Coop.is_client() and not from_carry:
				_set_status("Общий склад ведёт хозяин. Возьми предмет в рюкзак.", UITheme.AMBER)
				return
			if GameState.use_item(id, from_carry):
				var fighter = get_tree().get_first_node_in_group("player")
				if fighter != null:
					fighter.health = GameState.player_health()
					if fighter.has_method("sync_ammo"):
						fighter.call("sync_ammo")
				_set_status("Использовано: %s." % ItemDB.item_name(id), UITheme.GREEN)
			else:
				_set_status("Предмет не сработал.", UITheme.RED)
		"equip":
			if Coop.is_client() and not from_carry:
				_set_status("Сначала возьми предмет из общего склада в рюкзак.", UITheme.AMBER)
				return
			if GameState.equip_item(id):
				var equipper = get_tree().get_first_node_in_group("player")
				if equipper != null and equipper.has_method("apply_equipment"):
					equipper.apply_equipment(GameState.equipment)
				_set_status("Надето: %s." % ItemDB.item_name(id), UITheme.GREEN)
			else:
				_set_status("Нельзя надеть этот предмет.", UITheme.RED)
		"take":
			if Coop.is_client():
				if GameState.carried_weight() + ItemDB.item_weight(id) > GameState.BAG_CAPACITY:
					_set_status("Рюкзак полон.", UITheme.AMBER)
					return
				Coop.player_action("stash_take", {"id": id})
				_set_status("Запрос на предмет отправлен хозяину.", UITheme.AMBER)
				return
			var got := GameState.move_to_carry(id, 1)
			_set_status("В рюкзак: %d." % got if got > 0 else "Рюкзак полон.", 
				UITheme.GREEN if got > 0 else UITheme.AMBER)
		"store":
			if Coop.is_client():
				if GameState.carry_remove(id, 1):
					Coop.player_action("stash_store", {"id": id})
					_set_status("Предмет отправлен на общий склад.", UITheme.GREEN)
				return
			var put := GameState.move_to_stash(id, 1)
			_set_status("На склад: %d." % put if put > 0 else "Нечего убирать.", UITheme.GREEN)
		"drop":
			if GameState.carry_remove(id, 1):
				_set_status("Выброшено: %s." % ItemDB.item_name(id), UITheme.AMBER)
	_refresh()


func _set_status(text: String, color: Color) -> void:
	if _status != null:
		_status.text = text
		_status.add_theme_color_override("font_color", color)


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		_close()
		get_viewport().set_input_as_handled()
