extends Control
## Главное меню. Фон — живой шейдер (туман, искры, дыхание лампы), а не
## статичная картинка. Действия собраны в панель слева внизу: так глаз
## сначала читает мир, а потом уже тянется к кнопкам.

signal new_game_requested
signal continue_requested
signal quit_requested

const CoopMenuScript := preload("res://scenes/ui/CoopMenu.gd")

const MENU_SHADER := """
shader_type canvas_item;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	float t = TIME;
	vec2 uv = UV;

	// Как KEEP_ASPECT_COVERED, только с медленным параллаксом.
	float view_aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 0.00001);
	float tex_aspect = TEXTURE_PIXEL_SIZE.y / max(TEXTURE_PIXEL_SIZE.x, 0.00001);
	if (view_aspect > tex_aspect) {
		uv.x = (uv.x - 0.5) * (tex_aspect / view_aspect) + 0.5;
	} else {
		uv.y = (uv.y - 0.5) * (view_aspect / tex_aspect) + 0.5;
	}
	vec2 drift = vec2(
		sin(t * 0.031) * 0.006 + sin(t * 0.011) * 0.004,
		cos(t * 0.027) * 0.005);
	vec3 col = texture(TEXTURE, clamp(uv + drift, vec2(0.001), vec2(0.999))).rgb;

	// Два слоя тумана ползут в разные стороны.
	float fog = fbm(vec2(uv.x * 2.4 + t * 0.018, uv.y * 2.0 - t * 0.012));
	float fog2 = fbm(vec2(uv.x * 5.0 - t * 0.014, uv.y * 4.0 + t * 0.020));
	col += vec3(0.075, 0.085, 0.070) * (fog * 0.65 + fog2 * 0.35);

	// Искры/пыль поднимаются снизу и гаснут.
	vec2 grid = uv * vec2(80.0 * view_aspect, 80.0);
	vec2 cell = floor(grid);
	vec2 local = fract(grid) - 0.5;
	float rnd = hash21(cell);
	float life = fract(rnd * 7.0 + t * 0.055 * (0.4 + rnd));
	float spark = smoothstep(0.14, 0.0, length(local * vec2(1.0, 1.7)));
	spark *= step(0.975, rnd);
	spark *= smoothstep(0.0, 0.10, life) * (1.0 - smoothstep(0.55, 1.0, life));
	col += vec3(1.0, 0.52, 0.16) * spark * 0.95;

	// Медленный световой проход по стене.
	float sweep_x = fract(t * 0.025);
	float sweep = exp(-pow(uv.x - sweep_x, 2.0) * 24.0) * 0.035;
	col += vec3(0.9, 0.55, 0.20) * sweep;

	// Лампа наверху иногда «дышит».
	float flicker = 1.0 + 0.035 * sin(t * 6.3) + 0.018 * sin(t * 19.7);
	col *= flicker;

	float vig = smoothstep(0.96, 0.30, length((uv - 0.5) * vec2(view_aspect, 1.0)));
	col *= mix(0.50, 1.0, vig);
	COLOR = vec4(col, 1.0);
}
"""

var _has_save := false
var _coop_open := false
var _settings_open := false
var _b_new: Button
var _b_cont: Button
var _coop_status: Label
var _coop_cd := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_has_save = SaveSystem.has_save()
	_build()
	set_process(true)


func _process(delta: float) -> void:
	_coop_cd -= delta
	if _coop_cd > 0.0:
		return
	_coop_cd = 0.25
	_refresh_coop()


# ---------------------------------------------------------------------------
# Сборка
# ---------------------------------------------------------------------------
func _build() -> void:
	_build_background()
	_build_header()
	_build_actions()
	_build_footer()


func _build_background() -> void:
	var bg := TextureRect.new()
	bg.name = "MenuBackdrop"
	bg.texture = load("res://assets/ui/bg_bunker.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = MENU_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	bg.material = mat
	add_child(bg)

	# Затемнение: текст и кнопки должны читаться на любом кадре анимации.
	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.02, 0.017, 0.34)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	# Мягкий градиент под заголовком и панелью действий.
	var grad_tex := GradientTexture2D.new()
	grad_tex.width = 512
	grad_tex.height = 8
	grad_tex.fill_from = Vector2(0, 0.5)
	grad_tex.fill_to = Vector2(1, 0.5)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(0.015, 0.02, 0.017, 0.96),
		Color(0.015, 0.02, 0.017, 0.45),
		Color(0.015, 0.02, 0.017, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	grad_tex.gradient = grad
	var grad_rect := TextureRect.new()
	grad_rect.texture = grad_tex
	grad_rect.stretch_mode = TextureRect.STRETCH_SCALE
	grad_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grad_rect)

	# Тёмная полоса снизу: панель кнопок не висит «в воздухе».
	var bottom := ColorRect.new()
	bottom.color = Color(0.01, 0.013, 0.011, 0.35)
	bottom.anchor_left = 0.0
	bottom.anchor_top = 0.58
	bottom.anchor_right = 0.0
	bottom.anchor_bottom = 1.0
	bottom.offset_right = 720.0
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom)


func _build_header() -> void:
	var head := VBoxContainer.new()
	head.anchor_left = 0.0
	head.anchor_top = 0.0
	head.anchor_right = 0.0
	head.anchor_bottom = 0.0
	head.offset_left = 72.0
	head.offset_top = 52.0
	head.offset_right = 860.0
	head.offset_bottom = 338.0
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 0)
	add_child(head)

	var over := UITheme.label("БУНКЕР-ДЕПО «УГОЛЬНАЯ»  ·  СЕКТОР 07  ·  ЛИНИЯ СВЯЗИ", 13, UITheme.AMBER)
	over.add_theme_constant_override("outline_size", 2)
	over.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	head.add_child(over)
	head.add_child(_spacer(10))

	var title := UITheme.label("STATION ZERO", 70, Color("#ebe3d1"))
	title.add_theme_constant_override("outline_size", 3)
	title.add_theme_color_override("font_outline_color", Color(0.01, 0.012, 0.01, 0.92))
	head.add_child(title)

	var line := UITheme.hbox(16)
	var dl := UITheme.label("DEAD LINE", 30, UITheme.AMBER)
	dl.add_theme_constant_override("outline_size", 2)
	dl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	line.add_child(dl)
	var rule := ColorRect.new()
	rule.color = UITheme.AMBER_DIM
	rule.custom_minimum_size = Vector2(188, 2)
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(rule)
	line.add_child(UITheme.dim_label("СМЕНА 01  ·  ПРОТОТИП", 11))
	head.add_child(line)

	head.add_child(_spacer(22))
	var sub := UITheme.label("Вы — начальник депо. Держите людей, поезд и путь.", 18, Color("#d3cbb9"))
	sub.add_theme_constant_override("outline_size", 2)
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	head.add_child(sub)
	head.add_child(_spacer(4))
	var sub2 := UITheme.dim_label("Один бункер. Один состав. Одна линия назад.", 13)
	sub2.add_theme_constant_override("outline_size", 1)
	sub2.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	head.add_child(sub2)


func _build_actions() -> void:
	var panel := PanelContainer.new()
	panel.name = "ActionPanel"
	panel.anchor_left = 0.0
	panel.anchor_top = 1.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 72.0
	panel.offset_top = -368.0
	panel.offset_right = 500.0
	panel.offset_bottom = -52.0
	var style := UITheme.panel_style(Color(0.035, 0.043, 0.037, 0.93), Color(0.30, 0.35, 0.29, 0.85), 4, 1)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	style.border_width_left = 3
	style.border_color = UITheme.AMBER_DIM
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var root := UITheme.vbox(8)
	panel.add_child(root)

	var head := UITheme.hbox(8)
	var cap := UITheme.label("УПРАВЛЕНИЕ СМЕНОЙ", 11, UITheme.AMBER)
	head.add_child(cap)
	head.add_child(UITheme.spacer())
	head.add_child(UITheme.dim_label("ДЕПО · 01", 10))
	root.add_child(head)
	root.add_child(UITheme.separator(1, Color("#3a433a")))

	_b_new = UITheme.button("НАЧАТЬ НОВУЮ СМЕНУ", true, 48)
	_b_new.add_theme_font_size_override("font_size", 15)
	_b_new.pressed.connect(func(): new_game_requested.emit())
	root.add_child(_b_new)

	_b_cont = UITheme.button("ПРОДОЛЖИТЬ" if _has_save else "НЕТ СОХРАНЕНИЯ", false, 42)
	_b_cont.add_theme_font_size_override("font_size", 14)
	_b_cont.disabled = not _has_save
	_b_cont.pressed.connect(func(): continue_requested.emit())
	root.add_child(_b_cont)

	var b_coop := UITheme.button("КООПЕРАТИВ  ·  EOS", false, 42)
	b_coop.add_theme_font_size_override("font_size", 14)
	b_coop.add_theme_color_override("font_color", Color("#a9c9bd"))
	b_coop.pressed.connect(_open_coop)
	root.add_child(b_coop)

	var row := UITheme.hbox(8)
	var b_settings := UITheme.button("НАСТРОЙКИ", false, 38)
	b_settings.add_theme_font_size_override("font_size", 13)
	b_settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_settings.pressed.connect(_open_settings)
	row.add_child(b_settings)
	var b_quit := UITheme.button("ВЫХОД", false, 38)
	b_quit.add_theme_font_size_override("font_size", 13)
	b_quit.custom_minimum_size = Vector2(128, 38)
	b_quit.pressed.connect(func(): quit_requested.emit())
	row.add_child(b_quit)
	root.add_child(row)

	root.add_child(UITheme.separator(1, Color(0.18, 0.21, 0.18, 0.75)))
	_coop_status = UITheme.label("EOS · НЕ ПОДКЛЮЧЕНО", 11, UITheme.DIM)
	_coop_status.add_theme_constant_override("outline_size", 2)
	_coop_status.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	root.add_child(_coop_status)
	var hint := UITheme.dim_label("Enter — начать · Esc — выйти", 10)
	root.add_child(hint)


func _build_footer() -> void:
	var foot := HBoxContainer.new()
	foot.anchor_left = 1.0
	foot.anchor_top = 1.0
	foot.anchor_right = 1.0
	foot.anchor_bottom = 1.0
	foot.offset_left = -620.0
	foot.offset_top = -42.0
	foot.offset_right = -56.0
	foot.offset_bottom = -22.0
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 14)
	var version := str(ProjectSettings.get_setting("application/config/version", "0.1.7"))
	var build := UITheme.dim_label("ПРОТОТИП %s  ·  GODOT 4.7" % version, 10)
	build.add_theme_constant_override("outline_size", 2)
	build.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	foot.add_child(build)
	var dot := UITheme.label("·", 10, Color("#4f5748"))
	foot.add_child(dot)
	var warn := UITheme.dim_label("СОВПАДЕНИЯ С РЕАЛЬНОСТЬЮ СЛУЧАЙНЫ", 10)
	warn.add_theme_constant_override("outline_size", 2)
	warn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	foot.add_child(warn)
	add_child(foot)


# ---------------------------------------------------------------------------
# Кооператив и состояние
# ---------------------------------------------------------------------------
func _refresh_coop() -> void:
	if _coop_status == null:
		return
	if Coop.is_client():
		_b_new.disabled = true
		_b_new.text = "ЖДЁМ ХОЗЯИНА СЕАНСА"
		_b_cont.disabled = true
		if EOSNet.is_session_connected():
			_coop_status.text = "EOS · ГОСТЬ  ·  %s" % _peer_name()
			_coop_status.add_theme_color_override("font_color", UITheme.GREEN)
		else:
			_coop_status.text = "EOS · ПОДКЛЮЧЕНИЕ К СЕАНСУ..."
			_coop_status.add_theme_color_override("font_color", UITheme.AMBER)
		return

	_b_new.disabled = false
	_b_new.text = "НАЧАТЬ НОВУЮ СМЕНУ"
	_b_cont.disabled = not _has_save

	if Coop.is_host():
		if EOSNet.is_session_connected():
			_coop_status.text = "EOS · ХОЗЯИН  ·  %s В СЕТИ" % _peer_name()
			_coop_status.add_theme_color_override("font_color", UITheme.GREEN)
		elif EOSNet.state == EOSNet.S.HOSTING:
			_coop_status.text = "EOS · СЕАНС ОТКРЫТ  ·  ЖДЁМ НАПАРНИКА"
			_coop_status.add_theme_color_override("font_color", UITheme.AMBER)
		else:
			_coop_status.text = "EOS · %s" % EOSNet.last_error
			_coop_status.add_theme_color_override("font_color", UITheme.RED)
	elif not EOSNet.credentials_ok():
		_coop_status.text = "EOS · НУЖНЫ КЛЮЧИ  ·  data/eos_config.json"
		_coop_status.add_theme_color_override("font_color", UITheme.AMBER)
	elif EOSNet.state == EOSNet.S.ERROR:
		_coop_status.text = "EOS · %s" % EOSNet.last_error
		_coop_status.add_theme_color_override("font_color", UITheme.RED)
	else:
		_coop_status.text = "EOS · НЕ ПОДКЛЮЧЕНО  ·  ОТКРЫТЬ КООПЕРАТИВ"
		_coop_status.add_theme_color_override("font_color", UITheme.DIM)


func _peer_name() -> String:
	var n := EOSNet.peer_name.strip_edges()
	return n if n != "" else "НАПАРНИК"


func _open_coop() -> void:
	if _coop_open:
		return
	_coop_open = true
	var menu: Control = CoopMenuScript.new()
	add_child(menu)
	menu.closed.connect(func(): _coop_open = false)
	_refresh_coop()


func _open_settings() -> void:
	_settings_open = true
	var menu := SettingsMenu.new()
	add_child(menu)
	menu.closed.connect(func(): _settings_open = false)


func _close_coop() -> void:
	for c in get_children():
		if c.has_method("_close") and c.has_method("_refresh"):
			c.call("_close")
	_coop_open = false


# ---------------------------------------------------------------------------
# Клавиатура
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if _coop_open or _settings_open:
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		if not _b_new.disabled:
			new_game_requested.emit()
			get_viewport().set_input_as_handled()


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c
