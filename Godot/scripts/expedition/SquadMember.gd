class_name SquadMember
extends CharacterBody3D
## Спутник из состава бункера. Держится рядом с игроком, сам выбирает
## ближайшего рейдера в прямой видимости и стреляет короткими очередями.
## Если падает — остаётся на земле, а его здоровье переносится в бункер.
## Внешность берётся из роли: охранник, медик, механик и т.д.

signal state_changed(person_id: String, health_ratio: float, downed: bool)

const FOLLOW_SPEED := 4.0
const SPRINT_SPEED := 5.8
const FIRE_RANGE := 28.0
const AGGRO_RANGE := 30.0
const FIRE_DELAY := 1.25

var person: Dictionary = {}
var person_id := ""
var display_name := "Спутник"
var role := "guard"
var max_health := 90.0
var health := 90.0
var downed := false
var player: Node3D
var target: Node3D
var slot := 0

var _damage := 20.0
var _fire_cd := 0.0
var _retarget := 0.0
var _phase := 0.0
var _hurt := 0.0
var _body: NpcBody
var _marker: MeshInstance3D
var _label: Label3D


func setup(p: Dictionary, player_node: Node3D, slot_index: int) -> void:
	person = p
	person_id = str(p.get("id", ""))
	display_name = str(p.get("name", "Спутник"))
	role = str(p.get("role", "guard"))
	player = player_node
	slot = slot_index
	var stamina := clampf(float(p.get("health", 100.0)), 1.0, 100.0)
	max_health = 52.0 + stamina * 0.42
	health = max_health
	_damage = 14.0 + float(p.get("skill", 2)) * 2.4


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_snap_length = 0.3
	add_to_group("companion")

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.33
	cap.height = 1.72
	col.shape = cap
	col.position.y = 0.86
	add_child(col)

	_body = NpcBody.new()
	_body.role = role
	_body.variant = slot
	_body.weapon_override = "rifle"
	_body.combat = true
	_body.aiming = true
	add_child(_body)
	_build_marker()
	_build_label()
	state_changed.emit(person_id, 1.0, false)


func _role_color() -> Color:
	match role:
		"guard":
			return Color("#d99a34")
		"medic":
			return Color("#4fb3a8")
		"engineer":
			return Color("#8f6cf0")
		"mechanic":
			return Color("#c46bff")
		_:
			return Color("#7f9a6a")


func _flat(color: Color, rough := 0.8, metal := 0.0, emission := Color(0, 0, 0), energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _build_marker() -> void:
	_marker = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 0.05, 0.02)
	_marker.mesh = bm
	var c := _role_color()
	_marker.material_override = _flat(c, 0.3, 0.0, c, 2.2)
	_marker.position = Vector3(0.16, 1.43, 0.16)
	_body.add_child(_marker)


func _build_label() -> void:
	_label = Label3D.new()
	_label.font = UITheme.label3d_font()
	_label.text = "%s · %s" % [display_name, DataDB.get_role_name(role)]
	_label.font_size = 20
	_label.pixel_size = 0.0032
	_label.modulate = Color("#d9d2be")
	_label.outline_size = 2
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.position = Vector3(0, 2.02, 0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(_label)


func _physics_process(delta: float) -> void:
	if downed:
		return
	_fire_cd = maxf(0.0, _fire_cd - delta)
	_hurt = maxf(0.0, _hurt - delta)
	_retarget -= delta
	if _retarget <= 0.0:
		_retarget = 0.45
		_pick_target()
	if target != null and (not is_instance_valid(target) or bool(target.get("_dead"))):
		target = null
	if target != null:
		_combat(delta)
	elif player != null and is_instance_valid(player):
		_follow(delta)

	if not is_on_floor():
		velocity.y -= 18.0 * delta
	move_and_slide()
	if _body:
		_body.motion_speed = Vector2(velocity.x, velocity.z).length()
		_body.aiming = target != null
	_update_label()


## Подпись спутника не должна лезть в кадр вблизи и в прицеле:
## на близкой камере она закрывает половину экрана.
func _update_label() -> void:
	if _label == null:
		return
	var show := true
	var cam := get_viewport().get_camera_3d()
	if cam:
		var d := cam.global_position.distance_to(global_position + Vector3(0, 1.8, 0))
		show = d > 2.4 and d < 18.0
		if show:
			# Держим подпись примерно одного размера на экране. Фиксированный
			# pixel_size на 8–10 м превращал имя в серую пылинку.
			_label.pixel_size = clampf(d * 0.0012, 0.0038, 0.02)
	if player != null and is_instance_valid(player) and player.has_method("is_aiming") and player.is_aiming():
		show = false
	_label.visible = show


func _pick_target() -> void:
	if player == null or not is_instance_valid(player):
		return
	var best: Node3D = null
	var best_d := AGGRO_RANGE
	for r in get_tree().get_nodes_in_group("raider"):
		if not is_instance_valid(r) or bool(r.get("_dead")):
			continue
		var d := global_position.distance_to(r.global_position)
		if d < best_d and _los_to(r):
			best = r
			best_d = d
	target = best


func _follow(delta: float) -> void:
	var side := -2.2 + float(slot) * 4.4
	var desired := player.global_position + player.global_transform.basis * Vector3(side, 0.0, 2.1)
	var to := desired - global_position
	to.y = 0.0
	var dist := to.length()
	if dist > 34.0:
		# Страховка от застревания: спутник не должен теряться на карте.
		global_position = desired + Vector3(0, 0.15, 0)
		velocity = Vector3.ZERO
		return
	if dist > 1.0:
		var speed := SPRINT_SPEED if dist > 7.0 else FOLLOW_SPEED
		var dir := to / dist
		velocity.x = move_toward(velocity.x, dir.x * speed, 13.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * speed, 13.0 * delta)
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-10.0 * delta))
	else:
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)


func _combat(delta: float) -> void:
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	if dist < 0.01:
		return
	var dir := to / dist
	var side := 1.0 if slot % 2 == 0 else -1.0
	var desired := Vector3.ZERO
	if dist > 15.0:
		desired = dir
	elif dist < 6.0:
		desired = -dir * 0.8 + Vector3(-dir.z, 0, dir.x) * 0.35 * side
	else:
		desired = Vector3(-dir.z, 0, dir.x) * 0.45 * side
	desired = desired.normalized()
	var speed := FOLLOW_SPEED if dist > 8.0 else 2.1
	velocity.x = move_toward(velocity.x, desired.x * speed, 11.0 * delta)
	velocity.z = move_toward(velocity.z, desired.z * speed, 11.0 * delta)
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-12.0 * delta))

	if dist < FIRE_RANGE and _fire_cd <= 0.0 and _los_to(target):
		_fire_cd = FIRE_DELAY + randf() * 0.35
		_shoot()


func _los_to(node: Node3D) -> bool:
	var from := global_position + Vector3(0, 1.32, 0)
	var to := node.global_position + Vector3(0, 1.05, 0)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _shoot() -> void:
	if _body:
		_body.play_shoot()

	var from := global_position + Vector3(0, 1.32, 0) + (-global_transform.basis.z) * 0.55
	if _body:
		from = _body.muzzle_position()
	var aim := target.global_position + Vector3(0, 1.05, 0)
	var dir := (aim - from).normalized()
	dir += Vector3(randf_range(-0.018, 0.018), randf_range(-0.013, 0.013), randf_range(-0.018, 0.018))
	dir = dir.normalized()
	var end := from + dir * 70.0
	var q := PhysicsRayQueryParameters3D.create(from, end, 1 | 4)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		end = hit["position"]
		var col = hit["collider"]
		if col != null and col.has_method("take_damage"):
			col.take_damage(_damage)
	_tracer(from, end)
	AudioDirector.play_3d("shot", global_position, -14.0, randf_range(1.0, 1.12))


func _tracer(a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	if length < 0.2:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.018, 0.018, length)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#c8f0e0")
	m.emission_enabled = true
	m.emission = Color("#6fd6b8")
	m.emission_energy_multiplier = 3.4
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	var parent := get_parent()
	if parent == null:
		return
	parent.add_child(mi)
	mi.global_position = (a + b) * 0.5
	mi.look_at(b, Vector3.UP)
	var tw := mi.create_tween()
	tw.tween_interval(0.05)
	tw.tween_callback(mi.queue_free)


func take_damage(amount: float, _hit_pos: Variant = null) -> bool:
	if downed:
		return false
	health -= amount
	_hurt = 0.2
	if _marker:
		var m := _marker.material_override as StandardMaterial3D
		if m:
			m.emission_energy_multiplier = 5.0
		var tw := create_tween()
		tw.tween_interval(0.16)
		tw.tween_callback(func():
			if _marker and _marker.material_override is StandardMaterial3D:
				(_marker.material_override as StandardMaterial3D).emission_energy_multiplier = 2.2
		)
	AudioDirector.play_3d("hit", global_position + Vector3(0, 1.2, 0), -11.0, randf_range(1.0, 1.1))
	state_changed.emit(person_id, clampf(health / max_health, 0.0, 1.0), false)
	if health <= 0.0:
		_down()
		return true
	return false


func _down() -> void:
	downed = true
	target = null
	remove_from_group("companion")
	collision_layer = 0
	velocity = Vector3.ZERO
	set_physics_process(false)
	state_changed.emit(person_id, 0.0, true)
	AudioDirector.play_3d("fall", global_position, -9.0, randf_range(0.9, 1.0))
	if _label:
		_label.text = "РАНЕН · %s" % display_name
		_label.modulate = Color("#e06a50")
	if _body:
		_body.set_process(false)
		if _body.gun:
			_body.gun.visible = false
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_body, "rotation_degrees:x", 86.0, 0.5)
	tw.tween_property(_body, "position:y", -0.45, 0.5)
	tw.chain().tween_interval(2.5)
	tw.chain().tween_property(_body, "scale", Vector3(0.01, 0.01, 0.01), 0.8)
	tw.chain().tween_callback(queue_free)
