class_name Raider
extends CharacterBody3D
## Рейдер. Три архетипа:
##   thug   — преследует и бьёт вблизи;
##   gunner — держит дистанцию, стреляет хитсканом с трассером;
##   brute  — медленный, живучий, бьёт очень больно.
## Модель — общий риг NpcBody: у каждого архетипа своя одежда,
## маска, оружие и силуэт.

signal killed(position: Vector3)

const SPEED := 3.4
const ATTACK_RANGE := 1.7
const ATTACK_DAMAGE := 9.0
const ATTACK_DELAY := 1.15
const MAX_HEALTH := 70.0
const AGGRO_RANGE := 34.0

var archetype := "thug"
var health := MAX_HEALTH
var target: Node3D
var active := false
## Сетевой режим. Хост владеет здоровьем и ИИ; гость видит только прокси:
## позиция приходит пакетами, а выстрел отправляется хосту на подтверждение.
var net_id := 0
var networked := false
var proxy := false

var _snap_pos := Vector3.ZERO
var _snap_yaw := 0.0
var _has_snap := false
var _last_snap_pos := Vector3.ZERO
var _speed := SPEED
var _damage := ATTACK_DAMAGE
var _attack_range := ATTACK_RANGE
var _ranged := false
var _preferred := 13.0
var _strafe := 1.0
var _attack_cd := 0.0
var _hurt := 0.0
var _dead := false
var _marker: OmniLight3D
var _body: NpcBody
var _phase := 0.0


func configure(kind: String) -> void:
	archetype = kind
	if is_node_ready():
		_apply_archetype()


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	add_to_group("raider")
	_strafe = 1.0 if randf() > 0.5 else -1.0

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34

	_body = NpcBody.new()
	_body.role = "raider_thug"
	if archetype == "gunner":
		_body.role = "raider_gunner"
	elif archetype == "brute":
		_body.role = "raider_brute"
	_body.variant = randi() % 5
	_body.aiming = archetype == "gunner"
	add_child(_body)
	# Рост зависит от роли: у громилы капсула выше, у остальных — стандарт.
	var body_h := 1.72 * _body.body_scale
	cap.height = body_h
	col.shape = cap
	col.position.y = body_h * 0.5
	add_child(col)

	_marker = OmniLight3D.new()
	_marker.light_color = Color("#ff3a24")
	_marker.light_energy = 0.9
	_marker.omni_range = 2.2
	_marker.position = Vector3(0, 1.55, 0)
	add_child(_marker)
	_apply_archetype()
	if proxy:
		# Прокси не думает и не ходит физикой: позиция приходит с хоста.
		set_physics_process(false)
		add_to_group("raider_proxy")
		_last_snap_pos = global_position


func _apply_archetype() -> void:
	match archetype:
		"gunner":
			health = 56.0
			_speed = 3.05
			_damage = 8.5
			_ranged = true
			_preferred = 13.0
			if _marker:
				_marker.light_color = Color("#ffab34")
			if _body:
				_body.aiming = true
		"brute":
			health = 150.0
			_speed = 2.55
			_damage = 17.0
			_ranged = false
			_attack_range = 2.0
			if _marker:
				_marker.light_color = Color("#c46bff")
				_marker.omni_range = 3.0
			if _body:
				_body.aiming = false
		_:
			health = MAX_HEALTH
			_speed = SPEED
			_damage = ATTACK_DAMAGE
			_ranged = false
			_attack_range = ATTACK_RANGE
			if _marker:
				_marker.light_color = Color("#ff3a24")
			if _body:
				_body.aiming = false


func _flat(color: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


func hunt(player: Node3D) -> void:
	target = player
	active = true
	set_physics_process(true)


func take_damage(amount: float, _hit_pos: Variant = null) -> bool:
	if _dead:
		return false
	if proxy:
		# Гость не считает урон сам: хост подтверждает попадание и смерть.
		_hurt = 0.18
		Coop.request_enemy_hit(net_id, amount)
		AudioDirector.play_3d("hit", global_position + Vector3(0, 1.2, 0), -8.0, randf_range(0.9, 1.1))
		if _marker:
			_marker.light_energy = 3.0
		return false
	health -= amount
	_hurt = 0.18
	AudioDirector.play_3d("hit", global_position + Vector3(0, 1.2, 0), -8.0, randf_range(0.9, 1.1))
	if _marker:
		_marker.light_energy = 3.4
	if health <= 0.0:
		_die()
		return true
	return false


func _die() -> void:
	if _dead:
		return
	_dead = true
	active = false
	remove_from_group("raider")
	AudioDirector.play_3d("fall", global_position, -8.0, randf_range(0.92, 1.04))
	if _marker:
		_marker.queue_free()
	killed.emit(global_position)
	_animate_death()


## Гость получил от хоста команду «этот рейдер мёртв».
func die_remote() -> void:
	if _dead:
		return
	_dead = true
	active = false
	remove_from_group("raider")
	if _marker:
		_marker.queue_free()
	_animate_death()


func _animate_death() -> void:
	set_physics_process(false)
	set_process(false)
	# Падение и растворение, чтобы трупы не копились
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_body, "rotation_degrees:x", 88.0, 0.45)
	tw.tween_property(_body, "position:y", -0.35, 0.45)
	tw.chain().tween_interval(0.8)
	tw.chain().tween_property(_body, "scale", Vector3(0.01, 0.01, 0.01), 0.6)
	tw.chain().tween_callback(queue_free)


func _process(delta: float) -> void:
	if not proxy or _dead or not _has_snap:
		return
	var before := global_position
	var k := 1.0 - exp(-14.0 * delta)
	global_position = global_position.lerp(_snap_pos, k)
	rotation.y = lerp_angle(rotation.y, _snap_yaw, 1.0 - exp(-12.0 * delta))
	if _body:
		_body.motion_speed = before.distance_to(global_position) / maxf(delta, 0.001)


## Хост присылает позицию/поворот/здоровье прокси. Снапшоты идут чаще, чем
## видимые рывки, поэтому позиция плавно догоняется в _process.
func set_network_state(pos: Vector3, yaw: float, hp: float) -> void:
	_snap_pos = pos
	_snap_yaw = yaw
	health = hp
	_has_snap = true


## Цель хоста — ближайший живой игрок: сам хозяин или силуэт напарника.
## Гость в этот выбор не вмешивается: у прокси нет ИИ.
func _pick_target() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	if _target_alive(target):
		best = target
		best_d = global_position.distance_squared_to(target.global_position)
	for a in get_tree().get_nodes_in_group("coop_avatar"):
		if not _target_alive(a):
			continue
		var d: float = global_position.distance_squared_to((a as Node3D).global_position)
		if d < best_d:
			best = a as Node3D
			best_d = d
	return best


func _target_alive(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	var dead_flag = n.get("dead")
	if dead_flag != null and dead_flag:
		return false
	if n.has_method("is_down") and n.call("is_down"):
		return false
	return true


func _physics_process(delta: float) -> void:
	if proxy or _dead:
		return
	var picked := _pick_target()
	if picked == null:
		return
	target = picked
	if _attack_cd > 0.0:
		_attack_cd -= delta
	if _hurt > 0.0:
		_hurt -= delta
		if _hurt <= 0.0 and _marker:
			_marker.light_energy = 0.9

	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	if not active:
		if dist <= AGGRO_RANGE:
			active = true
		else:
			return

	if _ranged:
		_ranged_think(delta, to, dist, target)
	else:
		_melee_think(delta, to, dist, target)

	if not is_on_floor():
		velocity.y -= 18.0 * delta
	move_and_slide()
	if _body:
		_body.motion_speed = Vector2(velocity.x, velocity.z).length()


func _melee_think(delta: float, to: Vector3, dist: float, tgt: Node3D) -> void:
	if dist > _attack_range:
		var dir := to.normalized()
		velocity.x = move_toward(velocity.x, dir.x * _speed, 12.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * _speed, 12.0 * delta)
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-9.0 * delta))
		_phase += delta * 9.0
		_body.position.y = absf(sin(_phase)) * 0.05
	else:
		velocity.x = move_toward(velocity.x, 0.0, 16.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 16.0 * delta)
		if _attack_cd <= 0.0:
			_attack_cd = ATTACK_DELAY
			AudioDirector.play_3d("swing", global_position, -12.0, randf_range(0.9, 1.1))
			if _body:
				_body.play_melee(0.55)
			# Удар наносится в середине замаха, а не мгновенно.
			await get_tree().create_timer(0.26).timeout
			if _dead or tgt == null or not is_instance_valid(tgt):
				return
			var reach := tgt.global_position - global_position
			reach.y = 0.0
			if reach.length() <= _attack_range + 0.55 and tgt.has_method("take_damage"):
				tgt.take_damage(_damage)


func _ranged_think(delta: float, to: Vector3, dist: float, tgt: Node3D) -> void:
	var dir := to.normalized()
	var lateral := Vector3(-dir.z, 0.0, dir.x) * _strafe
	var desired := lateral
	if dist > _preferred + 2.5:
		desired = dir
	elif dist < _preferred - 4.0:
		desired = -dir * 0.85 + lateral * 0.25
	desired = desired.normalized()

	velocity.x = move_toward(velocity.x, desired.x * _speed, 10.0 * delta)
	velocity.z = move_toward(velocity.z, desired.z * _speed, 10.0 * delta)
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-11.0 * delta))
	_phase += delta * 7.0
	_body.position.y = absf(sin(_phase)) * 0.03

	if dist < 24.0 and _attack_cd <= 0.0 and _has_los(tgt):
		_attack_cd = 1.9
		_ranged_attack(tgt)


func _has_los(tgt: Node3D) -> bool:
	var from := global_position + Vector3(0, 1.32, 0)
	var to := tgt.global_position + Vector3(0, 1.1, 0)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _ranged_attack(tgt: Node3D) -> void:
	# Короткая вспышка маркера — предупреждение перед выстрелом.
	if _marker:
		_marker.light_energy = 3.8
	await get_tree().create_timer(0.24).timeout
	if _dead or tgt == null or not is_instance_valid(tgt):
		return
	if _marker:
		_marker.light_energy = 0.9
	if not _has_los(tgt):
		return
	if _body:
		_body.play_shoot()

	var from := global_position + Vector3(0, 1.32, 0) + (-global_transform.basis.z) * 0.45
	if _body:
		from = _body.muzzle_position()
	var aim := tgt.global_position + Vector3(0, 1.1, 0)
	var dir := (aim - from).normalized()
	dir += Vector3(randf_range(-0.022, 0.022), randf_range(-0.016, 0.016), randf_range(-0.022, 0.022))
	dir = dir.normalized()
	var end := from + dir * 70.0
	var q := PhysicsRayQueryParameters3D.create(from, end, 1 | 2)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		end = hit["position"]
		var col = hit["collider"]
		if col == tgt and tgt.has_method("take_damage"):
			tgt.take_damage(_damage)
	_tracer(from, end)
	AudioDirector.play_3d("shot", global_position, -9.0, randf_range(0.82, 0.9))


func _tracer(a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	if length < 0.2:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.022, 0.022, length)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#ffd58a")
	m.emission_enabled = true
	m.emission = Color("#ffb040")
	m.emission_energy_multiplier = 4.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	var parent := get_parent()
	if parent == null:
		return
	parent.add_child(mi)
	mi.global_position = (a + b) * 0.5
	mi.look_at(b, Vector3.UP)
	var tw := mi.create_tween()
	tw.tween_interval(0.055)
	tw.tween_callback(mi.queue_free)
