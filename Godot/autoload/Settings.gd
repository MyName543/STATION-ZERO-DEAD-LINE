extends Node
## Настройки игры: единое место для графики, звука, управления, геймплея
## и доступности. Хранятся в user://settings.cfg и применяются сразу.
##
## Autoload идёт ДО AudioDirector: здесь создаются шины Music/SFX/Voice/UI,
## чтобы пулы звука сразу вставали на нужную шину.

signal changed(section: String, key: String, value: Variant)

const PATH := "user://settings.cfg"
const BASE_MOUSE_SENS := 0.0026
const FILTER_LAYER := 128

const DEFAULTS := {
	"graphics": {
		"window_mode": 0,            # 0 окно, 1 полный экран, 2 без рамок
		"resolution": "1600x900",
		"texture_quality": 2,        # 0 низко, 1 средне, 2 высоко
		"shadow_quality": 2,
		"lighting_quality": 2,
		"effects_quality": 2,
		"draw_distance": 240.0,
		"lod": 1.0,
		"antialiasing": 1,           # 0 выкл, 1 FXAA, 2 MSAA 2x, 3 MSAA 4x, 4 TAA
		"vsync": true,
		"fps_limit": 0,              # 0 без ограничения
		"brightness": 1.0,
		"contrast": 1.0,
		"gamma": 1.0,
	},
	"audio": {
		"master": 0.9,
		"music": 0.7,
		"sfx": 0.9,
		"voice": 0.9,
		"ui": 0.8,
	},
	"controls": {
		"mouse_sensitivity": 1.0,
		"gamepad_sensitivity": 1.0,
		"invert_x": false,
		"invert_y": false,
	},
	"gameplay": {
		"autosave": true,
		"hints": true,
	},
	"accessibility": {
		"ui_scale": 1.0,
		"colorblind": 0,             # 0 выкл, 1 протанопия, 2 дейтеранопия, 3 тританопия
	},
}

const DEFAULT_BINDINGS := {
	"move_forward": [
		{"type": "key", "code": KEY_W},
		{"type": "axis", "axis": JOY_AXIS_LEFT_Y, "value": -1.0},
	],
	"move_back": [
		{"type": "key", "code": KEY_S},
		{"type": "axis", "axis": JOY_AXIS_LEFT_Y, "value": 1.0},
	],
	"move_left": [
		{"type": "key", "code": KEY_A},
		{"type": "axis", "axis": JOY_AXIS_LEFT_X, "value": -1.0},
	],
	"move_right": [
		{"type": "key", "code": KEY_D},
		{"type": "axis", "axis": JOY_AXIS_LEFT_X, "value": 1.0},
	],
	"sprint": [
		{"type": "key", "code": KEY_SHIFT},
		{"type": "joy", "button": JOY_BUTTON_LEFT_SHOULDER},
	],
	"jump": [
		{"type": "key", "code": KEY_SPACE},
		{"type": "joy", "button": JOY_BUTTON_A},
	],
	"crouch": [
		{"type": "key", "code": KEY_C},
		{"type": "joy", "button": JOY_BUTTON_B},
	],
	"interact": [
		{"type": "key", "code": KEY_E},
		{"type": "joy", "button": JOY_BUTTON_X},
	],
	"fire": [
		{"type": "mouse", "button": MOUSE_BUTTON_LEFT},
		{"type": "axis", "axis": JOY_AXIS_TRIGGER_RIGHT, "value": 1.0},
	],
	"aim": [
		{"type": "mouse", "button": MOUSE_BUTTON_RIGHT},
		{"type": "axis", "axis": JOY_AXIS_TRIGGER_LEFT, "value": 1.0},
	],
	"reload": [
		{"type": "key", "code": KEY_R},
		{"type": "joy", "button": JOY_BUTTON_Y},
	],
	"melee": [
		{"type": "key", "code": KEY_V},
		{"type": "joy", "button": JOY_BUTTON_RIGHT_SHOULDER},
	],
	"pause": [
		{"type": "key", "code": KEY_ESCAPE},
		{"type": "joy", "button": JOY_BUTTON_START},
	],
	"look_left": [
		{"type": "axis", "axis": JOY_AXIS_RIGHT_X, "value": -1.0},
	],
	"look_right": [
		{"type": "axis", "axis": JOY_AXIS_RIGHT_X, "value": 1.0},
	],
	"look_up": [
		{"type": "axis", "axis": JOY_AXIS_RIGHT_Y, "value": -1.0},
	],
	"look_down": [
		{"type": "axis", "axis": JOY_AXIS_RIGHT_Y, "value": 1.0},
	],
}

const FILTER_SHADER := """
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float brightness = 1.0;
uniform float contrast = 1.0;
uniform float gamma = 1.0;
uniform int colorblind = 0;
uniform int aa_mode = 0;
uniform vec2 screen_size = vec2(1920.0, 1080.0);

vec3 sample_rgb(vec2 uv) {
	return texture(screen_texture, uv).rgb;
}

// Компактный FXAA: работает в Compatibility, где screen_space_aa недоступен.
vec3 fxaa_pass(vec2 uv) {
	vec2 texel = 1.0 / max(screen_size, vec2(1.0));
	vec3 rgb_m = sample_rgb(uv);
	vec3 rgb_nw = sample_rgb(uv + vec2(-1.0, -1.0) * texel);
	vec3 rgb_ne = sample_rgb(uv + vec2(1.0, -1.0) * texel);
	vec3 rgb_sw = sample_rgb(uv + vec2(-1.0, 1.0) * texel);
	vec3 rgb_se = sample_rgb(uv + vec2(1.0, 1.0) * texel);
	const vec3 lw = vec3(0.299, 0.587, 0.114);
	float luma_m = dot(rgb_m, lw);
	float luma_nw = dot(rgb_nw, lw);
	float luma_ne = dot(rgb_ne, lw);
	float luma_sw = dot(rgb_sw, lw);
	float luma_se = dot(rgb_se, lw);
	float luma_min = min(luma_m, min(min(luma_nw, luma_ne), min(luma_sw, luma_se)));
	float luma_max = max(luma_m, max(max(luma_nw, luma_ne), max(luma_sw, luma_se)));
	if (luma_max - luma_min < max(0.0312, luma_max * 0.125)) {
		return rgb_m;
	}
	vec2 dir;
	dir.x = -((luma_nw + luma_ne) - (luma_sw + luma_se));
	dir.y = ((luma_nw + luma_sw) - (luma_ne + luma_se));
	float reduce = max((luma_nw + luma_ne + luma_sw + luma_se) * 0.0078125, 0.0078125);
	float rcp_min = 1.0 / (min(abs(dir.x), abs(dir.y)) + reduce);
	dir = clamp(dir * rcp_min, vec2(-8.0), vec2(8.0)) * texel;
	vec3 rgb_a = 0.5 * (sample_rgb(uv + dir * (1.0 / 3.0 - 0.5))
		+ sample_rgb(uv + dir * (2.0 / 3.0 - 0.5)));
	vec3 rgb_b = rgb_a * 0.5 + 0.25 * (sample_rgb(uv - dir * 0.5)
		+ sample_rgb(uv + dir * 0.5));
	float luma_b = dot(rgb_b, lw);
	return (luma_b < luma_min || luma_b > luma_max) ? rgb_a : rgb_b;
}

vec3 cb_sim(vec3 c, int m) {
	if (m == 1) {
		return vec3(dot(c, vec3(0.567, 0.433, 0.0)),
			dot(c, vec3(0.558, 0.442, 0.0)),
			dot(c, vec3(0.0, 0.242, 0.758)));
	} else if (m == 2) {
		return vec3(dot(c, vec3(0.625, 0.375, 0.0)),
			dot(c, vec3(0.7, 0.3, 0.0)),
			dot(c, vec3(0.0, 0.3, 0.7)));
	} else if (m == 3) {
		return vec3(dot(c, vec3(0.95, 0.05, 0.0)),
			dot(c, vec3(0.0, 0.433, 0.567)),
			dot(c, vec3(0.0, 0.475, 0.525)));
	}
	return c;
}

vec3 cb_err(vec3 e, int m) {
	if (m == 1) {
		return vec3(0.0, 0.7 * e.r + e.g, 0.7 * e.r + e.b);
	} else if (m == 2) {
		return vec3(e.r + 0.7 * e.g, 0.0, 0.7 * e.g + e.b);
	} else if (m == 3) {
		return vec3(e.r + 0.7 * e.b, e.g + 0.7 * e.b, 0.0);
	}
	return vec3(0.0);
}

void fragment() {
	vec3 c = aa_mode == 1 ? fxaa_pass(SCREEN_UV) : sample_rgb(SCREEN_UV);
	if (colorblind > 0) {
		vec3 s = cb_sim(c, colorblind);
		vec3 e = c - s;
		c = clamp(c + cb_err(e, colorblind), 0.0, 1.0);
	}
	c = (c - vec3(0.5)) * contrast + vec3(0.5);
	c = pow(max(c, vec3(0.0)), vec3(1.0 / max(gamma, 0.01)));
	c *= brightness;
	COLOR = vec4(clamp(c, vec3(0.0), vec3(1.0)), 1.0);
}
"""

var _data: Dictionary = {}
var _bindings: Dictionary = {}
var _filter_layer: CanvasLayer
var _filter_rect: ColorRect
var _filter_mat: ShaderMaterial
var _fxaa := false
var _dirty := false
var _save_cd := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_ensure_audio_buses()
	_build_screen_filter()
	_load()
	_apply_bindings()
	apply_all()


func _process(delta: float) -> void:
	if not _dirty:
		return
	_save_cd -= delta
	if _save_cd <= 0.0:
		save()


func _exit_tree() -> void:
	if _dirty:
		save()


# ---------------------------------------------------------------------------
# Чтение и запись
# ---------------------------------------------------------------------------
func get_value(section: String, key: String) -> Variant:
	return _data.get(section, {}).get(key, DEFAULTS.get(section, {}).get(key))


func get_float(section: String, key: String) -> float:
	return float(get_value(section, key))


func get_int(section: String, key: String) -> int:
	return int(get_value(section, key))


func get_bool(section: String, key: String) -> bool:
	return bool(get_value(section, key))


func get_string(section: String, key: String) -> String:
	return str(get_value(section, key))


func set_value(section: String, key: String, value: Variant, save_now := true) -> void:
	if not _data.has(section):
		_data[section] = {}
	var def: Variant = DEFAULTS.get(section, {}).get(key)
	if typeof(def) == TYPE_INT:
		value = int(value)
	elif typeof(def) == TYPE_FLOAT:
		value = float(value)
	elif typeof(def) == TYPE_BOOL:
		value = bool(value)
	_data[section][key] = value
	_apply_section(section, key)
	if save_now:
		request_save()
	changed.emit(section, key, value)


## Откладывает запись, чтобы перетаскивание ползунка не писало файл каждый кадр.
func request_save() -> void:
	_dirty = true
	_save_cd = 0.45


func save() -> void:
	_dirty = false
	_save_cd = 0.0
	var cfg := ConfigFile.new()
	for section in _data:
		for key in _data[section]:
			cfg.set_value(section, key, _data[section][key])
	for action in _bindings:
		cfg.set_value("bindings", action, _bindings[action])
	cfg.save(PATH)


func reset_defaults() -> void:
	_data = DEFAULTS.duplicate(true)
	_bindings = DEFAULT_BINDINGS.duplicate(true)
	_apply_bindings()
	apply_all()
	save()
	changed.emit("all", "reset", true)


func _load() -> void:
	_data = DEFAULTS.duplicate(true)
	_bindings = DEFAULT_BINDINGS.duplicate(true)
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for section in DEFAULTS:
		if not cfg.has_section(section):
			continue
		for key in DEFAULTS[section]:
			if cfg.has_section_key(section, key):
				_data[section][key] = cfg.get_value(section, key, DEFAULTS[section][key])
	if cfg.has_section("bindings"):
		for action in DEFAULT_BINDINGS:
			if not cfg.has_section_key("bindings", action):
				continue
			var arr = cfg.get_value("bindings", action, null)
			if typeof(arr) == TYPE_ARRAY and not arr.is_empty():
				var clean: Array = []
				for item in arr:
					if typeof(item) == TYPE_DICTIONARY and _valid_binding(item):
						clean.append(item)
				if not clean.is_empty():
					_bindings[action] = clean


func _valid_binding(d: Dictionary) -> bool:
	match str(d.get("type", "")):
		"key":
			return int(d.get("code", 0)) != 0
		"mouse", "joy":
			return int(d.get("button", -1)) >= 0
		"axis":
			return int(d.get("axis", -1)) >= 0
	return false


# ---------------------------------------------------------------------------
# Применение
# ---------------------------------------------------------------------------
func apply_all() -> void:
	_apply_audio()
	_apply_graphics()
	_apply_ui_scale()
	_apply_screen_filter()
	_apply_environments()


func _apply_section(section: String, key: String) -> void:
	match section:
		"audio":
			_apply_audio()
		"graphics":
			_apply_graphics_key(key)
		"accessibility":
			_apply_ui_scale()
			_apply_screen_filter()
		"controls":
			pass
		"gameplay":
			pass


func _apply_graphics_key(key: String) -> void:
	match key:
		"window_mode", "resolution", "vsync":
			_apply_window()
		"fps_limit":
			Engine.max_fps = get_int("graphics", "fps_limit")
		"antialiasing":
			_apply_antialiasing()
		"shadow_quality":
			_apply_shadow_quality()
		"texture_quality":
			_apply_texture_quality()
		"draw_distance", "lod":
			_apply_view_distance()
		"lighting_quality", "effects_quality":
			_apply_environments()
		"brightness", "contrast", "gamma":
			_apply_screen_filter()


func _ensure_audio_buses() -> void:
	for bus_name in ["Music", "SFX", "Voice", "UI"]:
		if AudioServer.get_bus_index(bus_name) >= 0:
			continue
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")


func _apply_audio() -> void:
	var map := {
		"master": "Master",
		"music": "Music",
		"sfx": "SFX",
		"voice": "Voice",
		"ui": "UI",
	}
	for key in map:
		var idx := AudioServer.get_bus_index(str(map[key]))
		if idx < 0:
			continue
		var v := clampf(get_float("audio", key), 0.0, 1.0)
		AudioServer.set_bus_mute(idx, v <= 0.001)
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.001)))


func _apply_graphics() -> void:
	_apply_window()
	Engine.max_fps = get_int("graphics", "fps_limit")
	_apply_antialiasing()
	_apply_shadow_quality()
	_apply_texture_quality()
	_apply_view_distance()
	_apply_screen_filter()
	_apply_environments()


func _apply_view_distance() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.mesh_lod_threshold = clampf(get_float("graphics", "lod"), 0.25, 4.0)
	var far := draw_distance()
	for cam in get_tree().get_nodes_in_group("game_camera"):
		if cam is Camera3D:
			(cam as Camera3D).far = far


func _apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mode := get_int("graphics", "window_mode")
	match mode:
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var res := get_string("graphics", "resolution")
			var parts := res.split("x")
			if parts.size() == 2:
				var w := int(parts[0])
				var h := int(parts[1])
				if w >= 640 and h >= 360:
					DisplayServer.window_set_size(Vector2i(w, h))
					var screen := DisplayServer.screen_get_size()
					DisplayServer.window_set_position((screen - Vector2i(w, h)) / 2)
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if get_bool("graphics", "vsync") else DisplayServer.VSYNC_DISABLED)


func _apply_antialiasing() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	var compat := str(ProjectSettings.get_setting(
		"rendering/renderer/rendering_method")) == "gl_compatibility"
	_fxaa = false
	match get_int("graphics", "antialiasing"):
		1:
			if compat:
				_fxaa = true
			else:
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		2:
			vp.msaa_3d = Viewport.MSAA_2X
		3:
			vp.msaa_3d = Viewport.MSAA_4X
		4:
			# TAA есть только в Forward+. В Compatibility его роль играет
			# собственный FXAA в экранном фильтре.
			if compat:
				_fxaa = true
			else:
				vp.use_taa = true
	if _filter_mat != null:
		_filter_mat.set_shader_parameter("aa_mode", 1 if _fxaa else 0)
	_apply_screen_filter()


func _apply_shadow_quality() -> void:
	var q := get_int("graphics", "shadow_quality")
	var quality := RenderingServer.SHADOW_QUALITY_HARD
	var atlas := 1024
	match q:
		1:
			quality = RenderingServer.SHADOW_QUALITY_SOFT_LOW
			atlas = 2048
		2:
			quality = RenderingServer.SHADOW_QUALITY_SOFT_HIGH
			atlas = 4096
	RenderingServer.directional_soft_shadow_filter_set_quality(quality)
	RenderingServer.positional_soft_shadow_filter_set_quality(quality)
	RenderingServer.directional_shadow_atlas_set_size(atlas, true)
	var vp := get_viewport()
	if vp != null:
		vp.positional_shadow_atlas_size = atlas


func _apply_texture_quality() -> void:
	var aniso := 0
	match get_int("graphics", "texture_quality"):
		1:
			aniso = 2
		2:
			aniso = 4
	ProjectSettings.set_setting(
		"rendering/textures/default_filters/anisotropic_filtering_level", aniso)


func _apply_ui_scale() -> void:
	var root := get_tree().root
	if root == null:
		return
	root.content_scale_factor = clampf(get_float("accessibility", "ui_scale"), 0.8, 1.4)


func _build_screen_filter() -> void:
	_filter_layer = CanvasLayer.new()
	_filter_layer.name = "ScreenFilter"
	_filter_layer.layer = FILTER_LAYER
	add_child(_filter_layer)
	_filter_rect = ColorRect.new()
	_filter_rect.color = Color.WHITE
	_filter_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_filter_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = FILTER_SHADER
	_filter_mat = ShaderMaterial.new()
	_filter_mat.shader = sh
	_filter_rect.material = _filter_mat
	_filter_layer.add_child(_filter_rect)
	_filter_rect.visible = false
	var root := get_tree().root
	if root != null:
		root.size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()


func _on_viewport_resized() -> void:
	if _filter_mat == null:
		return
	var root := get_tree().root
	if root == null:
		return
	_filter_mat.set_shader_parameter("screen_size", Vector2(root.size))


func _apply_screen_filter() -> void:
	if _filter_rect == null or _filter_mat == null:
		return
	_on_viewport_resized()
	var b := get_float("graphics", "brightness")
	var c := get_float("graphics", "contrast")
	var g := get_float("graphics", "gamma")
	var cb := get_int("accessibility", "colorblind")
	_filter_mat.set_shader_parameter("brightness", b)
	_filter_mat.set_shader_parameter("contrast", c)
	_filter_mat.set_shader_parameter("gamma", g)
	_filter_mat.set_shader_parameter("colorblind", cb)
	_filter_mat.set_shader_parameter("aa_mode", 1 if _fxaa else 0)
	var neutral := absf(b - 1.0) < 0.001 and absf(c - 1.0) < 0.001 \
		and absf(g - 1.0) < 0.001 and cb == 0 and not _fxaa
	_filter_rect.visible = not neutral


func apply_environment(we: WorldEnvironment) -> void:
	if we == null or we.environment == null:
		return
	if not we.is_in_group("world_environment"):
		we.add_to_group("world_environment")
	var env := we.environment
	if not env.has_meta("sz_base_ambient"):
		env.set_meta("sz_base_ambient", env.ambient_light_energy)
		env.set_meta("sz_base_glow", env.glow_enabled)
		env.set_meta("sz_base_glow_intensity", env.glow_intensity)
	var light_k := 0.85
	match get_int("graphics", "lighting_quality"):
		1:
			light_k = 1.0
		2:
			light_k = 1.15
	env.ambient_light_energy = float(env.get_meta("sz_base_ambient")) * light_k
	var effects := get_int("graphics", "effects_quality")
	env.glow_enabled = bool(env.get_meta("sz_base_glow")) and effects > 0
	env.glow_intensity = float(env.get_meta("sz_base_glow_intensity")) * (1.15 if effects >= 2 else 1.0)


func _apply_environments() -> void:
	for n in get_tree().get_nodes_in_group("world_environment"):
		if n is WorldEnvironment:
			apply_environment(n as WorldEnvironment)


# ---------------------------------------------------------------------------
# Ввод
# ---------------------------------------------------------------------------
func _apply_bindings() -> void:
	for action in DEFAULT_BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		var arr: Array = _bindings.get(action, DEFAULT_BINDINGS[action])
		for item in arr:
			var ev := _make_event(item)
			if ev != null:
				InputMap.action_add_event(action, ev)


func _make_event(d: Dictionary) -> InputEvent:
	match str(d.get("type", "")):
		"key":
			var k := InputEventKey.new()
			k.physical_keycode = int(d.get("code", 0))
			return k
		"mouse":
			var m := InputEventMouseButton.new()
			m.button_index = int(d.get("button", 0))
			return m
		"joy":
			var j := InputEventJoypadButton.new()
			j.button_index = int(d.get("button", 0))
			return j
		"axis":
			var a := InputEventJoypadMotion.new()
			a.axis = int(d.get("axis", 0))
			a.axis_value = float(d.get("value", 1.0))
			return a
	return null


## Назначает клавишу или кнопку мыши. Возвращает список действий,
## у которых эта клавиша была снята (конфликты).
func set_binding(action: String, event: InputEvent) -> Array[String]:
	var d := _describe(event)
	if d.is_empty():
		return []
	var conflicts: Array[String] = []
	for other in _bindings:
		if other == action:
			continue
		var arr: Array = _bindings[other]
		var kept: Array = []
		for item in arr:
			if _same_binding(item, d):
				conflicts.append(other)
			else:
				kept.append(item)
		_bindings[other] = kept
	var keep_joy: Array = []
	for item in _bindings.get(action, []):
		var t := str(item.get("type", ""))
		if t == "joy" or t == "axis":
			keep_joy.append(item)
	var fresh: Array = [d]
	fresh.append_array(keep_joy)
	_bindings[action] = fresh
	_apply_bindings()
	save()
	changed.emit("controls", "bindings", action)
	return conflicts


func _describe(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var key: int = event.physical_keycode
		if key == 0:
			key = event.keycode
		if key == 0:
			return {}
		return {"type": "key", "code": int(key)}
	if event is InputEventMouseButton:
		return {"type": "mouse", "button": int(event.button_index)}
	return {}


func _same_binding(a: Dictionary, b: Dictionary) -> bool:
	if str(a.get("type", "")) != str(b.get("type", "")):
		return false
	match str(a.get("type", "")):
		"key":
			return int(a.get("code", 0)) == int(b.get("code", 0))
		"mouse", "joy":
			return int(a.get("button", -1)) == int(b.get("button", -1))
		"axis":
			return int(a.get("axis", -1)) == int(b.get("axis", -1)) \
				and signf(float(a.get("value", 0.0))) == signf(float(b.get("value", 0.0)))
	return false


func binding_text(action: String) -> String:
	var arr: Array = _bindings.get(action, [])
	for item in arr:
		var t := str(item.get("type", ""))
		if t == "key":
			return OS.get_keycode_string(int(item.get("code", 0)))
		if t == "mouse":
			return _mouse_name(int(item.get("button", 0)))
	if not arr.is_empty():
		return "Геймпад"
	return "—"


func _mouse_name(button: int) -> String:
	match button:
		MOUSE_BUTTON_LEFT:
			return "ЛКМ"
		MOUSE_BUTTON_RIGHT:
			return "ПКМ"
		MOUSE_BUTTON_MIDDLE:
			return "СКМ"
	return "Кнопка %d" % (button + 1)


func reset_bindings() -> void:
	_bindings = DEFAULT_BINDINGS.duplicate(true)
	_apply_bindings()
	save()
	changed.emit("controls", "bindings", "reset")


# ---------------------------------------------------------------------------
# Удобные геттеры для игры
# ---------------------------------------------------------------------------
func mouse_sensitivity() -> float:
	return BASE_MOUSE_SENS * get_float("controls", "mouse_sensitivity")


func gamepad_sensitivity() -> float:
	return get_float("controls", "gamepad_sensitivity")


func invert_x() -> bool:
	return get_bool("controls", "invert_x")


func invert_y() -> bool:
	return get_bool("controls", "invert_y")


func autosave_enabled() -> bool:
	return get_bool("gameplay", "autosave")


func hints_enabled() -> bool:
	return get_bool("gameplay", "hints")


func draw_distance() -> float:
	return clampf(get_float("graphics", "draw_distance"), 80.0, 500.0)
