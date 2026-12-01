extends Node3D
## Переезд на бронепоезде. Короткая кинематографичная сцена между бункером
## и точкой вылазки: путь, туман, события в эфире и прибытие.

signal arrived
signal cancelled

const LOCO := preload("res://assets/models/train/locomotive.glb")
const WAGON := preload("res://assets/models/train/wagon_living.glb")
const RAIL := preload("res://assets/models/rail_12m.glb")
const AtmosphereScript := preload("res://scripts/world/Atmosphere.gd")

var route: Dictionary = {}
var task_id := ""

var train: Node3D
var cam: Camera3D
var _speed := 0.0
var _target_speed := 26.0
var _distance := 0.0
var _travel_time := 0.0
var _arrived := false

var _progress: ProgressBar
var _route_label: Label
var _risk_label: Label
var _event_label: Label
var _speed_label: Label
var _arrive_btn: Button
var _events: Array[String] = []
var _event_index := 0
var _event_timer := 0.0


func setup(r: Dictionary, tid: String) -> void:
	route = r
	task_id = tid


func _ready() -> void:
	# Перегон — сцена с интерфейсом, а не бой: курсор обязан быть видимым,
	# иначе кнопки «Пропустить» и «Выйти на путь» не нажать.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioDirector.set_ambient("rail", -20.0)
	_build_world()
	_build_ui()
	set_process(true)


func _process(delta: float) -> void:
	if train == null:
		return
	if not _arrived:
		_speed = lerpf(_speed, _target_speed, delta * 0.7)
		var step := _speed * delta
		train.position.x += step
		_distance += step
		_travel_time += delta

		# Ход камеры
		var target_pos := Vector3(train.position.x - 6.0, 2.9, 17.5)
		cam.position = cam.position.lerp(target_pos, delta * 2.2)
		cam.look_at(Vector3(train.position.x - 2.0, 2.4, 0), Vector3.UP)
		# Лёгкая тряска от хода
		cam.position.y += sin(_travel_time * 9.0) * 0.012

		_update_events(delta)
		if _progress:
			_progress.value = min(100.0, _travel_time / 16.0 * 100.0)
		if _speed_label:
			_speed_label.text = "%d км/ч" % int(_speed * 3.6)
		if _travel_time >= 16.0:
			_do_arrive()
	else:
		cam.position = cam.position.lerp(Vector3(train.position.x - 8.0, 3.4, 18.0), delta * 1.5)
		cam.look_at(Vector3(train.position.x - 2.0, 2.3, 0), Vector3.UP)


func _update_events(delta: float) -> void:
	_event_timer += delta
	if _event_timer < 3.4:
		return
	_event_timer = 0.0
	if _event_index < _events.size() and _event_label:
		_event_label.text = _events[_event_index]
		_event_index += 1


func _do_arrive() -> void:
	if _arrived:
		return
	_arrived = true
	_target_speed = 0.0
	_speed = 0.0
	# Прибытие всегда возвращает курсор: кнопка выхода должна быть кликабельной.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioDirector.play_2d("horn", -11.0)
	if _arrive_btn:
		_arrive_btn.visible = true
	if _progress:
		# Даже если прибытие вызвано кнопкой «Пропустить», полоса должна
		# показывать завершённый путь, а не 10%.
		_progress.value = 100.0
	if _speed_label:
		_speed_label.text = "0 км/ч"
	if _event_label:
		_event_label.text = "Состав остановлен. Далее — только пешком."
	_events = []


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#12161a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#3a4750")
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.fog_enabled = true
	env.fog_light_color = Color("#2a3338")
	env.fog_density = 0.012
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	Settings.apply_environment(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-24, 115, 0)
	sun.light_color = Color("#ffb877")
	sun.light_energy = 1.8
	sun.shadow_enabled = false
	add_child(sun)

	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 220)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color("#23231f")
	gm.roughness = 0.95
	ground.material_override = gm
	ground.position = Vector3(200, -0.03, 0)
	add_child(ground)

	# Рельсы на всю длину маршрута
	for i in range(26):
		var rail := RAIL.instantiate()
		rail.position = Vector3(-24.0 + i * 12.0, 0.0, 0.0)
		add_child(rail)

	# Столбы и провода вдоль пути
	for i in range(24):
		var x := -30.0 + i * 18.0
		var pole := Node3D.new()
		pole.position = Vector3(x, 0, -5.6)
		add_child(pole)
		var mast := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.10
		cyl.bottom_radius = 0.14
		cyl.height = 6.2
		mast.mesh = cyl
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color("#2e2f2a")
		mast.material_override = mm
		mast.position = Vector3(x, 3.1, -5.6)
		add_child(mast)
		var arm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.12, 0.12, 3.0)
		arm.mesh = bm
		arm.material_override = mm
		arm.position = Vector3(x, 6.0, -4.2)
		add_child(arm)

	# Дальние руины
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in range(22):
		var box := MeshInstance3D.new()
		var b := BoxMesh.new()
		var w := rng.randf_range(6, 20)
		var h := rng.randf_range(5, 26)
		b.size = Vector3(w, h, rng.randf_range(6, 14))
		box.mesh = b
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.07, 0.075, 0.07).lerp(Color(0.1, 0.09, 0.08), rng.randf())
		mat.roughness = 1.0
		box.material_override = mat
		box.position = Vector3(-40 + i * 24 + rng.randf_range(-6, 6), h / 2 - 1,
			-46 - rng.randf_range(0, 30))
		add_child(box)

	# Пыль/искры
	var particles := GPUParticles3D.new()
	particles.amount = 60
	particles.lifetime = 4.0
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(-1, 0.1, 0)
	pm.spread = 30.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3(0, 0.05, 0)
	pm.scale_min = 0.02
	pm.scale_max = 0.08
	particles.process_material = pm
	var dust := QuadMesh.new()
	dust.size = Vector2(0.08, 0.08)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.8, 0.7, 0.5, 0.5)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dust.material = dmat
	particles.draw_pass_1 = dust
	particles.position = Vector3(10, 4, 4)
	add_child(particles)

	# Состав
	train = Node3D.new()
	add_child(train)
	train.position = Vector3(-8, 0.33, 0)
	var loco := LOCO.instantiate()
	train.add_child(loco)
	for i in range(2):
		var w := WAGON.instantiate()
		w.position = Vector3(-15.2 - i * 12.9, 0, 0)
		train.add_child(w)

	# Тёплый свет из кабины
	var cab_light := OmniLight3D.new()
	cab_light.light_color = Color("#ffae66")
	cab_light.light_energy = 2.2
	cab_light.omni_range = 8.0
	cab_light.position = Vector3(-5.4, 3.4, 0)
	train.add_child(cab_light)
	var head := SpotLight3D.new()
	head.light_color = Color("#ffe0b0")
	head.light_energy = 6.0
	head.spot_range = 40.0
	head.spot_angle = 26.0
	head.position = Vector3(8.6, 3.5, 0)
	head.rotation_degrees = Vector3(0, 90, 0)
	train.add_child(head)

	cam = Camera3D.new()
	cam.fov = 50.0
	cam.position = Vector3(-14, 3.2, 18)
	add_child(cam)
	cam.look_at(Vector3(-10, 2.2, 0), Vector3.UP)
	cam.current = true

	_events = [
		"Диспетчер: путь до «%s» свободен." % route.get("name", "точки"),
		"Состав идёт на малом ходу. Слышен скрип левого буксового узла.",
		"В эфире чужая передача: три коротких, один длинный.",
		"Впереди — знак ограничения скорости. Машинист не сбавляет.",
		"Огни станции показались в дымке." if route.get("risk", 1) < 3 else "Впереди — зона помех. Компас врёт.",
	]

	var atmosphere := AtmosphereScript.new()
	atmosphere.follow_node = train
	add_child(atmosphere)


# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	# Верхняя плашка маршрута
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.04, 0.05, 0.05, 0.9), UITheme.BORDER, 0, 0))
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.custom_minimum_size = Vector2(0, 76)
	root.add_child(top)
	var tm := MarginContainer.new()
	tm.add_theme_constant_override("margin_left", 26)
	tm.add_theme_constant_override("margin_top", 10)
	tm.add_theme_constant_override("margin_bottom", 10)
	tm.add_theme_constant_override("margin_right", 26)
	top.add_child(tm)
	var th := UITheme.hbox(16)
	tm.add_child(th)
	var v := UITheme.vbox(0)
	_route_label = UITheme.label("ПУТЬ", 22, UITheme.TEXT)
	v.add_child(UITheme.dim_label("БРОНЕПОЕЗД «ГВОЗДЬ» · ПЕРЕГОН", 11))
	v.add_child(_route_label)
	th.add_child(v)
	th.add_child(UITheme.spacer())
	var rv := UITheme.vbox(0)
	rv.add_child(UITheme.dim_label("В ОЧАГЕ", 11))
	_risk_label = UITheme.label("РИСК 1/3", 18, UITheme.AMBER)
	rv.add_child(_risk_label)
	th.add_child(rv)
	var skip := UITheme.small_button("ПРОПУСТИТЬ ПЕРЕГОН")
	skip.pressed.connect(_do_arrive)
	th.add_child(skip)

	# Нижняя панель прогресса и событий
	var bottom := PanelContainer.new()
	bottom.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.035, 0.045, 0.045, 0.92), UITheme.BORDER, 0, 0))
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -128
	root.add_child(bottom)
	var bm := MarginContainer.new()
	bm.add_theme_constant_override("margin_left", 30)
	bm.add_theme_constant_override("margin_right", 30)
	bm.add_theme_constant_override("margin_top", 12)
	bm.add_theme_constant_override("margin_bottom", 12)
	bottom.add_child(bm)
	var bv := UITheme.vbox(6)
	bm.add_child(bv)
	_event_label = UITheme.label("", 17, Color("#d6c9ae"))
	bv.add_child(_event_label)
	var hp := UITheme.hbox(14)
	_progress = UITheme.bar(0, 100, UITheme.AMBER, 6)
	_progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp.add_child(_progress)
	_speed_label = UITheme.label("0 км/ч", 13, UITheme.DIM)
	hp.add_child(_speed_label)
	_arrive_btn = UITheme.button("ВЫЙТИ НА ПУТЬ", true, 38)
	_arrive_btn.visible = false
	_arrive_btn.pressed.connect(func(): arrived.emit())
	hp.add_child(_arrive_btn)
	bv.add_child(hp)

	# центрирующий заголовок/тёмно-желтая виньетка
	var vign := ColorRect.new()
	vign.color = Color(0.05, 0.04, 0.02, 0.10)
	vign.set_anchors_preset(Control.PRESET_FULL_RECT)
	vign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vign)

	_update_ui()


func _update_ui() -> void:
	if _route_label:
		_route_label.text = str(route.get("name", "ПЕРЕГОН"))
	if _risk_label:
		var risk := int(route.get("risk", 1))
		_risk_label.text = "РИСК %d/3" % risk
		_risk_label.add_theme_color_override("font_color",
			UITheme.RED if risk >= 3 else (UITheme.AMBER if risk == 2 else UITheme.TEAL))
	if _event_label and _event_label.text == "":
		_event_label.text = "Отправление. Двери задраены."


func _notification(what: int) -> void:
	pass
