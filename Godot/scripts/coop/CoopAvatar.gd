class_name CoopAvatar
extends StaticBody3D
## Силуэт напарника по сети. Мир считает хост, поэтому чужой герой — это
## визуальный слепок: позиция и поворот приходят пакетами, а не физикой.
## Статическое тело на слое 2 нужно только для вражеских лучей: хост должен
## попадать по напарнику так же, как по своему игроку.

var body: NpcBody
var target_pos := Vector3.ZERO
var target_yaw := 0.0
var partner_name := "НАПАРНИК"

var _label: Label3D
var _speed := 0.0


func _ready() -> void:
	add_to_group("coop_avatar")
	collision_layer = 2
	collision_mask = 0
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.72
	col.shape = cap
	col.position.y = 0.86
	add_child(col)
	body = NpcBody.new()
	body.role = "survivor"
	body.variant = 2
	body.weapon = "none"
	body.activity = "idle"
	body.motion_speed = 0.0
	add_child(body)

	_label = Label3D.new()
	_label.font = UITheme.label3d_font()
	_label.text = partner_name
	_label.font_size = 34
	_label.outline_size = 3
	_label.modulate = Color("#e6dcc4")
	_label.outline_modulate = Color(0.02, 0.025, 0.02, 0.92)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.pixel_size = 0.0024
	_label.position = Vector3(0, 2.12, 0)
	add_child(_label)
	global_position = target_pos
	rotation.y = target_yaw


func set_partner_name(value: String) -> void:
	partner_name = value.strip_edges()
	if partner_name == "":
		partner_name = "НАПАРНИК"
	if _label != null:
		_label.text = partner_name


func snap_to(pos: Vector3, yaw: float) -> void:
	target_pos = pos
	target_yaw = yaw
	global_position = pos
	rotation.y = yaw
	_speed = 0.0


func set_target(pos: Vector3, yaw: float) -> void:
	target_pos = pos
	target_yaw = yaw


## Хост: враг попал в силуэт напарника. Урон не считается на хосте —
## он уходит гостю, у которого своя броня и своё здоровье.
func take_damage(amount: float) -> void:
	if Coop.is_host():
		if OS.has_environment("SZ_COOP_DEBUG"):
			print("[COOP] host sends player hit %.0f" % amount)
		Coop.send({"t": "exp_player_hit", "a": amount})


func is_down() -> bool:
	return bool(get_meta("down", false))


func set_down(value: bool) -> void:
	set_meta("down", value)
	visible = not value
	set_process(not value)
	collision_layer = 0 if value else 2


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	var before := global_position
	# Плавно, но без «резинки»: при телепорте по смене сцены просто догоняем.
	var k := 1.0 - exp(-14.0 * delta)
	global_position = global_position.lerp(target_pos, k)
	rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-10.0 * delta))
	var moved := before.distance_to(global_position)
	_speed = lerpf(_speed, moved / delta, 0.3)
	if body != null:
		body.motion_speed = _speed if _speed > 0.15 else 0.0
