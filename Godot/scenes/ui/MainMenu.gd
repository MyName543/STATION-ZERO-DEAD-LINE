extends Control
## Главное меню. Строится кодом, чтобы стиль жил в UITheme.

signal new_game_requested
signal continue_requested
signal quit_requested

var _has_save := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_has_save = SaveSystem.has_save()
	_build()


func _build() -> void:
	# Фон
	var bg := TextureRect.new()
	bg.texture = load("res://assets/ui/bg_bunker.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.025, 0.022, 0.62)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	# Вертикальный градиент слева для читаемости текста
	var grad_tex := GradientTexture2D.new()
	grad_tex.width = 512
	grad_tex.height = 8
	grad_tex.fill_from = Vector2(0, 0.5)
	grad_tex.fill_to = Vector2(1, 0.5)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0.02, 0.025, 0.022, 0.90), Color(0.02, 0.025, 0.022, 0.0)])
	grad_tex.gradient = grad
	var grad_rect := TextureRect.new()
	grad_rect.texture = grad_tex
	grad_rect.stretch_mode = TextureRect.STRETCH_SCALE
	grad_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grad_rect)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 96)
	margin.add_theme_constant_override("margin_top", 72)
	margin.add_theme_constant_override("margin_bottom", 56)
	margin.add_theme_constant_override("margin_right", 96)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 0)
	margin.add_child(root)

	var over := UITheme.label("БУНКЕР-ДЕПО «УГОЛЬНАЯ»  ·  СЕКТОР 07", 14, UITheme.AMBER)
	over.add_theme_constant_override("outline_size", 4)
	over.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	root.add_child(over)

	root.add_child(_spacer(6))

	var t1 := UITheme.label("STATION ZERO", 66, UITheme.TEXT)
	t1.add_theme_constant_override("outline_size", 10)
	t1.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.02, 0.85))
	root.add_child(t1)

	var line := UITheme.hbox(0)
	line.add_child(UITheme.label("DEAD LINE", 30, UITheme.AMBER))
	line.add_child(_spacer_h(18))
	var rule := ColorRect.new()
	rule.color = UITheme.AMBER
	rule.custom_minimum_size = Vector2(140, 2)
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(rule)
	root.add_child(line)

	root.add_child(_spacer(18))

	var sub := UITheme.label("Вы — начальник депо. Держите людей, поезд и путь.", 18, Color("#c9c2b0"))
	sub.add_theme_constant_override("outline_size", 5)
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	root.add_child(sub)

	root.add_child(_spacer(48))

	var btns := VBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	btns.custom_minimum_size = Vector2(330, 0)
	root.add_child(btns)

	var b_new := UITheme.button("НАЧАТЬ НОВУЮ СМЕНУ", true, 48)
	b_new.pressed.connect(func(): new_game_requested.emit())
	btns.add_child(b_new)

	var b_cont := UITheme.button("ПРОДОЛЖИТЬ" if _has_save else "НЕТ СОХРАНЕНИЯ", false, 44)
	b_cont.disabled = not _has_save
	b_cont.pressed.connect(func(): continue_requested.emit())
	btns.add_child(b_cont)

	var b_settings := UITheme.button("НАСТРОЙКИ", false, 44)
	b_settings.pressed.connect(_open_settings)
	btns.add_child(b_settings)

	var b_quit := UITheme.button("ВЫХОД", false, 40)
	b_quit.pressed.connect(func(): quit_requested.emit())
	btns.add_child(b_quit)

	root.add_child(UITheme.spacer())

	var footer := UITheme.hbox(16)
	var build := UITheme.dim_label("ПРОТОТИП 0.1 · GODOT 4.x · 2026", 12)
	footer.add_child(build)
	footer.add_child(UITheme.label("·", 12, UITheme.BORDER))
	footer.add_child(UITheme.dim_label("СТАНЦИЯ «УГОЛЬНАЯ» / БРОНЕПОЕЗД «ГВОЗДЬ»", 12))
	footer.add_child(UITheme.spacer())
	var hint := UITheme.dim_label("Все совпадения с реальностью случайны. Почти.", 12)
	footer.add_child(hint)
	root.add_child(footer)


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _spacer_h(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, 0)
	return c


func _open_settings() -> void:
	var menu := SettingsMenu.new()
	add_child(menu)
