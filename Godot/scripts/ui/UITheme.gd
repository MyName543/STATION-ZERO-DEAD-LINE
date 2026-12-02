class_name UITheme
extends RefCounted
## Единый визуальный язык интерфейса: промышленная диспетчерская.
## Все панели строятся кодом — так проще держать стиль в одном месте.

const BG := Color("#0c0e0e")
const PANEL := Color("#141716")
const PANEL_2 := Color("#1b1f1d")
const BORDER := Color("#333a34")
const TEXT := Color("#ded7c6")
const DIM := Color("#8e8878")
const AMBER := Color("#d99a34")
const AMBER_DIM := Color("#7a5720")
const TEAL := Color("#4b9b97")
const RED := Color("#b44b3a")
const GREEN := Color("#7fa05f")

const FONT_MAIN := 16
const FONT_SMALL := 13
const FONT_TITLE := 30
const FONT_3D := preload("res://assets/fonts/Inter3D.ttf")


static func label3d_font() -> Font:
	return FONT_3D


static func panel_style(bg := PANEL, border := BORDER, radius := 4, border_w := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


static func label(text: String, size := FONT_MAIN, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func dim_label(text: String, size := FONT_SMALL) -> Label:
	return label(text, size, DIM)


static func title_label(text: String, size := FONT_TITLE) -> Label:
	var l := label(text, size, TEXT)
	l.add_theme_constant_override("outline_size", 0)
	return l


static func button(text: String, accent := false, min_height := 38) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, min_height)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_stylebox_override("normal", panel_style(
		Color("#262a26") if not accent else Color("#3a2a12"), 
		BORDER if not accent else AMBER_DIM, 3))
	b.add_theme_stylebox_override("hover", panel_style(
		Color("#31362f") if not accent else Color("#4a3413"),
		AMBER if accent else Color("#4c554b"), 3))
	b.add_theme_stylebox_override("pressed", panel_style(
		Color("#20241f"), AMBER_DIM, 3))
	b.add_theme_stylebox_override("disabled", panel_style(
		Color("#171a17"), Color("#2a2e29"), 3))
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE if accent else TEXT)
	b.add_theme_color_override("font_disabled_color", Color("#5a5c54"))
	b.pressed.connect(func(): AudioDirector.play_2d("click", -20.0, randf_range(0.94, 1.06)))
	return b


static func small_button(text: String) -> Button:
	var b := button(text, false, 28)
	b.add_theme_font_size_override("font_size", 12)
	return b


static func separator(height := 1, color := BORDER) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, height)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


static func hbox(sep := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func bar(value: float, max_value: float, color := AMBER, height := 6) -> ProgressBar:
	var p := ProgressBar.new()
	p.min_value = 0
	p.max_value = max(1.0, max_value)
	p.value = clampf(value, 0, max_value)
	p.show_percentage = false
	p.custom_minimum_size = Vector2(60, height)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#232723")
	bg.set_corner_radius_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(2)
	p.add_theme_stylebox_override("background", bg)
	p.add_theme_stylebox_override("fill", fill)
	return p


static func res_color(id: String) -> Color:
	return DataDB.RESOURCES.get(id, {}).get("color", TEXT)


static func chip(text: String, color := AMBER) -> PanelContainer:
	var p := PanelContainer.new()
	var s := panel_style(Color(0, 0, 0, 0.0), color.darkened(0.35), 2, 1)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	p.add_child(label(text, 12, color))
	return p
