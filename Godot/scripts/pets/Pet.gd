class_name Pet
extends Node3D
## Питомец: процедурная собака, которая идёт рядом, реагирует на рейдеров
## и не является физическим препятствием для игрока.

signal barked(near_enemy: bool)

var target: Node3D
var _legs: Array[Node3D] = []
var _tail: Node3D
var _head: Node3D
var _phase := 0.0
var _bark_cd := 4.0
var _feed_glow := 0.0

const FUR := Color("#6b5238")
const FUR_DARK := Color("#4a3827")
const COLLAR := Color("#b44b3a")


func _ready() -> void:
	_build()


func set_target(node: Node3D) -> void:
	target = node
	if target != null:
		global_position = target.global_position \
			- target.global_transform.basis.z * 2.0 \
			+ target.global_transform.basis.x * 0.9


func _build() -> void:
	var body := _box(Vector3(0.62, 0.42, 1.05), Vector3(0, 0.58, 0), FUR)
	body.name = "Body"
	_head = _box(Vector3(0.42, 0.38, 0.46), Vector3(0, 0.74, 0.62), FUR)
	_head.name = "Head"
	_box(Vector3(0.20, 0.18, 0.24), Vector3(0, 0.64, 0.88), FUR_DARK, _head)
	# Уши
	_box(Vector3(0.12, 0.24, 0.08), Vector3(-0.16, 1.02, 0.58), FUR_DARK, _head)
	_box(Vector3(0.12, 0.24, 0.08), Vector3(0.16, 1.02, 0.58), FUR_DARK, _head)
	# Глаза
	_box(Vector3(0.055, 0.055, 0.04), Vector3(-0.12, 0.80, 0.86), Color("#e8c46a"), _head)
	_box(Vector3(0.055, 0.055, 0.04), Vector3(0.12, 0.80, 0.86), Color("#e8c46a"), _head)
	# Ошейник
	_box(Vector3(0.40, 0.08, 0.10), Vector3(0, 0.58, 0.40), COLLAR)
	# Лапы
	for x in [-0.20, 0.20]:
		for z in [-0.34, 0.34]:
			var leg := Node3D.new()
			leg.position = Vector3(x, 0.42, z)
			add_child(leg)
			_box(Vector3(0.13, 0.48, 0.15), Vector3(0, -0.22, 0), FUR_DARK, leg)
			_legs.append(leg)
	# Хвост
	_tail = Node3D.new()
	_tail.position = Vector3(0, 0.66, -0.54)
	add_child(_tail)
	var tail_mesh := _box(Vector3(0.12, 0.12, 0.42), Vector3(0, 0.08, -0.18), FUR_DARK, _tail)
	tail_mesh.rotation_degrees.x = -25
	# Имя над собакой
	var label := Label3D.new()
	label.font = UITheme.label3d_font()
	label.text = GameState.pet_name().to_upper()
	label.font_size = 26
	label.outline_size = 3
	label.modulate = Color("#e6dcc4")
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.0022
	label.position = Vector3(0, 1.35, 0)
	add_child(label)


func _box(size: Vector3, pos: Vector3, color: Color, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.92
	mi.material_override = mat
	mi.position = pos
	(parent if parent != null else self).add_child(mi)
	return mi


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var desired := target.global_position \
		- target.global_transform.basis.z * 1.7 \
		+ target.global_transform.basis.x * 0.9
	var dist := global_position.distance_to(desired)
	if dist > 2.0:
		var dir := (desired - global_position)
		dir.y = 0.0
		if dir.length() > 0.01:
			var speed := 4.8 if dist > 4.0 else 3.2
			global_position = global_position.move_toward(
				global_position + dir.normalized() * speed * delta, speed * delta)
			rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.18)
		_phase += delta * 10.0
		for i in _legs.size():
			_legs[i].rotation.x = sin(_phase + (PI if i % 2 == 0 else 0.0)) * 0.45
	else:
		for leg in _legs:
			leg.rotation.x = lerp_angle(leg.rotation.x, 0.0, 0.2)
		_phase += delta * 2.0
	if _tail != null:
		_tail.rotation.y = sin(_phase * 1.7) * 0.35
	_bark_cd -= delta
	if _bark_cd <= 0.0:
		_bark_cd = 7.0
		var near := false
		for r in get_tree().get_nodes_in_group("raider"):
			if r is Node3D and (r as Node3D).global_position.distance_to(global_position) < 18.0:
				near = true
				break
		if near:
			barked.emit(true)
			_bark_cd = 3.5
