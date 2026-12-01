class_name PlayerCharacter
extends CharacterBody3D
## Игрок от третьего лица: движение, камера на пружине, процедурные анимации,
## стрельба хитсканом и урон.
##
## Иерархия разделена так, чтобы камера НИКОГДА не наследовала поворот тела:
##   Player (CharacterBody3D) — только физика, rotation всегда (0,0,0);
##   ├── CollisionShape3D
##   ├── visual (Node3D)      — силуэт, поворачивается по направлению движения;
##   │   └── model (GLB)      — 10 суставов: Torso → ArmR → ForearmR → HandR;
##   └── pivot (Node3D)       — вращается ТОЛЬКО мышью; на нём SpringArm3D + Camera3D.
##
## Руки не «приклеены» к телу: кисти ставятся в точки хвата оружия
## аналитическим IK (двухзвенная цепь плечо-предплечье), оружие висит
## на узле кисти HandR, поэтому всегда в руке.

const MODEL := preload("res://assets/models/character/survivor.glb")

signal prompt_changed(text: String)
signal interact_pressed(target: Node)
signal damaged(amount: float)
signal died
signal hit_confirmed(killed: bool)
signal ammo_changed(mag: int, reserve: int)

const WALK_SPEED := 3.1
const SPRINT_SPEED := 5.4
const CROUCH_SPEED := 1.5
const ACCEL := 14.0
const FRICTION := 16.0
const JUMP_SPEED := 5.0
const GRAVITY := 18.0
const PITCH_MIN := -1.05
const PITCH_MAX := 0.62
const SHOT_DAMAGE := 34.0
const SHOT_RANGE := 90.0
const FIRE_DELAY := 0.22
const RELOAD_TIME := 1.35
const MELEE_TIME := 0.55
const MELEE_DAMAGE := 30.0
const MELEE_RANGE := 2.2
const MAG_SIZE := 24
const START_RESERVE := 72
const MAX_RESERVE := 240

# --- Риг -------------------------------------------------------------------
const PIVOT_HEIGHT := 1.45
const PIVOT_CROUCH := 1.06
const TORSO_Y := 0.92
## Камера: сзади-справа в обычном режиме и плотно у плеча в прицеле.
## В прицеле пружина укорачивается, камера уходит к правому плечу и сужает FOV —
## игрок видит, куда смотрит ствол, а не спину персонажа.
const ARM_LEN := 3.2
const ARM_LEN_AIM := 2.0
const CAM_OFFSET := Vector3(0.45, 0.0, 0.0)
const CAM_OFFSET_AIM := Vector3(0.92, 0.26, 0.0)
const CAM_FOV := 68.0
const CAM_FOV_AIM := 55.0
## Длины звеньев в метрах (из Blender-модели): плечо → локоть → кисть.
## Верхнее звено 0.33 (плечо-локоть), нижнее 0.42 (локоть-ладонь).
const L_UPPER := 0.33
const L_FORE := 0.40
## Точка хвата правой рукой в пространстве модели (origin оружия = рукоять).
const GRIP_LOW := Vector3(0.13, 1.20, -0.20)
const GRIP_AIM := Vector3(0.11, 1.31, -0.30)
## Смещение оружия относительно узла кисти: рукоять приходится ровно в ладонь.
const GUN_OFFSET := Vector3(0.0, 0.04, -0.06)
## Цевьё в системе оружия — сюда тянется левая рука.
const FOREGRIP := Vector3(0.0, -0.005, -0.24)
## Куда уводить локти: вниз и чуть наружу. Если тянуть сильно в сторону,
## локоть выворачивается крылом и рука читается как сломанная.
const POLE_R := Vector3(0.45, -1.0, 0.15)
const POLE_L := Vector3(-0.7, -1.0, 0.0)

var visual: Node3D
var model: Node3D
var pivot: Node3D
var arm: SpringArm3D
var cam: Camera3D

var health := 100.0
var stamina := 100.0
var max_stamina := 100.0
var combat_enabled := false
var ammo := MAG_SIZE
var reserve := START_RESERVE
var weapon_damage := SHOT_DAMAGE
var mag_size := MAG_SIZE
var armor_protection := 0.0
var dead := false
var spawn_point := Vector3.ZERO

var _yaw := 0.0
var _pitch := -0.16
var _walk_phase := 0.0
var _leg_l: Node3D
var _leg_r: Node3D
var _shin_l: Node3D
var _shin_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _fore_l: Node3D
var _fore_r: Node3D
var _head: Node3D
var _torso: Node3D
var _hand_r: Node3D
var _gun: Node3D
var _mag: Node3D
var _col: CollisionShape3D
var _cap: CapsuleShape3D
var _muzzle: OmniLight3D
var _flash: MeshInstance3D
var _nearest: Node = null
var _scan_timer := 0.0
var _mouse_look := true
var _fire_cd := 0.0
var _reload_left := 0.0
var _invuln := 0.0
var _recoil := 0.0
var _flash_left := 0.0
var _step_accum := 0.0
var _was_on_floor := true
var _aiming := false
var _crouch := false
var _land_timer := 0.0
var _reload_anim := 0.0
var _shoot_kick := 0.0
var _interact_anim := 0.0
var _death_t := 0.0
var _idle_t := 0.0
var _lean := 0.0
var _melee_left := 0.0
var _melee_total := MELEE_TIME
var _melee_hit := false


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(50.0)
	safe_margin = 0.02
	spawn_point = global_position
	# Стартовый разворот переносим на силуэт, тело всегда стоит ровно.
	_build_body()
	visual.rotation.y = rotation.y
	_yaw = rotation.y
	rotation = Vector3.ZERO
	_build_weapon()
	_build_camera()
	pivot.rotation.y = _yaw
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_animate(0.016)
	set_process(true)


func _build_body() -> void:
	_col = CollisionShape3D.new()
	_cap = CapsuleShape3D.new()
	_cap.radius = 0.33
	_cap.height = 1.72
	_col.shape = _cap
	_col.position.y = 0.86
	add_child(_col)

	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)

	model = MODEL.instantiate()
	visual.add_child(model)
	_leg_l = model.find_child("SM_Survivor_LegL", true, false)
	_leg_r = model.find_child("SM_Survivor_LegR", true, false)
	_shin_l = model.find_child("SM_Survivor_ShinL", true, false)
	_shin_r = model.find_child("SM_Survivor_ShinR", true, false)
	_arm_l = model.find_child("SM_Survivor_ArmL", true, false)
	_arm_r = model.find_child("SM_Survivor_ArmR", true, false)
	_fore_l = model.find_child("SM_Survivor_ForearmL", true, false)
	_fore_r = model.find_child("SM_Survivor_ForearmR", true, false)
	_head = model.find_child("SM_Survivor_Head", true, false)
	_torso = model.find_child("SM_Survivor_Torso", true, false)
	# Узел кисти: живёт на предплечье, но его глобальную ориентацию
	# выставляет _pose_weapon — так оружие «в руке», а ствол смотрит в прицел.
	_hand_r = Node3D.new()
	_hand_r.name = "HandR"
	if _fore_r:
		_fore_r.add_child(_hand_r)


func _can_stand() -> bool:
	# Проверяем только пространство над головой: капсула чуть уже игрока,
	# чтобы близкая стена не мешала встать.
	var probe := CapsuleShape3D.new()
	probe.radius = 0.30
	probe.height = 1.70
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = probe
	q.transform = Transform3D(Basis(), global_position + Vector3(0, 0.87, 0))
	q.collision_mask = 1
	q.exclude = [get_rid()]
	q.margin = 0.01
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _mat(color: Color, rough := 0.6, metal := 0.0, emission := Color(0, 0, 0), energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _build_weapon() -> void:
	_gun = Node3D.new()
	_gun.name = "Weapon"
	_gun.visible = false
	# Рукоять оружия совпадает с origin узла кисти.
	_gun.position = GUN_OFFSET
	if _hand_r:
		_hand_r.add_child(_gun)
	else:
		visual.add_child(_gun)

	var steel := _mat(Color("#22262a"), 0.45, 0.75)
	var dark := _mat(Color("#14171a"), 0.7, 0.35)
	var wood := _mat(Color("#3a2a1a"), 0.85, 0.0)
	var glow := _mat(Color("#ff9a3c"), 0.3, 0.0, Color("#ff8a20"), 2.0)

	var parts := [
		[Vector3(0.055, 0.105, 0.40), Vector3(0, 0, -0.10), steel],      # ствольная коробка
		[Vector3(0.032, 0.032, 0.22), Vector3(0, 0.005, -0.36), dark],   # ствол
		[Vector3(0.046, 0.046, 0.05), Vector3(0, 0.005, -0.50), steel],  # дульный тормоз
		[Vector3(0.05, 0.085, 0.14), Vector3(0, -0.05, 0.07), wood],     # рукоять
		[Vector3(0.05, 0.095, 0.20), Vector3(0, 0.005, 0.16), wood],     # приклад
		[Vector3(0.028, 0.05, 0.11), Vector3(0, 0.095, -0.12), dark],    # планка/оптика
		[Vector3(0.016, 0.016, 0.04), Vector3(0, 0.128, -0.07), glow],   # маркер
	]
	for p in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[0]
		mi.mesh = bm
		mi.material_override = p[2]
		mi.position = p[1]
		_gun.add_child(mi)

	# Магазин — отдельный узел: при перезарядке он выходит из шахты и
	# возвращается, а не просто «подсвечивается» на месте.
	_mag = Node3D.new()
	_mag.name = "Magazine"
	_mag.position = Vector3(0, -0.10, -0.02)
	_gun.add_child(_mag)
	var mag_mesh := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.048, 0.17, 0.09)
	mag_mesh.mesh = mm
	mag_mesh.material_override = dark
	_mag.add_child(mag_mesh)

	# Цевьё — то, за что держится левая рука.
	var guard := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.058, 0.058, 0.22)
	guard.mesh = gm
	guard.material_override = wood
	guard.position = FOREGRIP
	_gun.add_child(guard)

	_flash = MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.13, 0.13, 0.20)
	_flash.mesh = fm
	_flash.material_override = _mat(Color("#ffb463"), 0.2, 0.0, Color("#ff9a30"), 6.0)
	_flash.position = Vector3(0, 0.005, -0.56)
	_flash.visible = false
	_gun.add_child(_flash)

	_muzzle = OmniLight3D.new()
	_muzzle.light_color = Color("#ffb060")
	_muzzle.light_energy = 0.0
	_muzzle.omni_range = 9.0
	_muzzle.shadow_enabled = false
	_muzzle.position = Vector3(0, 0.005, -0.58)
	_gun.add_child(_muzzle)


func _build_camera() -> void:
	pivot = Node3D.new()
	pivot.name = "CameraPivot"
	pivot.position = Vector3(0, PIVOT_HEIGHT, 0)
	add_child(pivot)

	arm = SpringArm3D.new()
	arm.spring_length = ARM_LEN
	arm.margin = 0.2
	arm.collision_mask = 1
	arm.add_excluded_object(get_rid())
	# SpringArm3D сам выставляет детей по своей оси, поэтому плечевой сдвиг
	# живёт на самом рычаге, а не на камере.
	arm.position = CAM_OFFSET
	# Сфера вместо луча: камера не проваливается в стены углами.
	var sh := SphereShape3D.new()
	sh.radius = 0.22
	arm.shape = sh
	pivot.add_child(arm)
	arm.rotation.x = _pitch

	cam = Camera3D.new()
	cam.fov = CAM_FOV
	cam.near = 0.08
	cam.far = Settings.draw_distance()
	cam.position = Vector3.ZERO
	cam.add_to_group("game_camera")
	arm.add_child(cam)
	cam.current = true

	# Мягкая подсветка игрока, чтобы силуэт читался в тёмном депо
	var fill := OmniLight3D.new()
	fill.light_color = Color("#cfd8cf")
	fill.light_energy = 0.38
	fill.omni_range = 3.2
	fill.omni_attenuation = 1.4
	fill.position = Vector3(0, 1.6, 0.8)
	fill.shadow_enabled = false
	add_child(fill)


func set_mouse_look(enabled: bool) -> void:
	_mouse_look = enabled
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if enabled else Input.MOUSE_MODE_VISIBLE


func set_combat(enabled: bool) -> void:
	combat_enabled = enabled
	_aiming = false
	if _gun:
		_gun.visible = enabled
	# Сразу ставим руки, чтобы оружие не висело у запястья первый кадр.
	if enabled:
		_pose_weapon(1.0)


func _unhandled_input(event: InputEvent) -> void:
	if not _mouse_look:
		return
	if event is InputEventMouseMotion:
		var sens := Settings.mouse_sensitivity()
		# В прицеле чувствительность ниже: иначе на близкой камере прицел «убегает».
		if _aiming:
			sens *= 0.62
		var ix := -1.0 if Settings.invert_x() else 1.0
		var iy := -1.0 if Settings.invert_y() else 1.0
		_yaw -= event.relative.x * sens * ix
		_pitch = clampf(_pitch - event.relative.y * sens * iy, PITCH_MIN, PITCH_MAX)
		# Камера вращается ТОЛЬКО здесь — тело на неё не влияет.
		pivot.rotation.y = _yaw
	elif event.is_action_pressed("fire") and combat_enabled:
		try_shoot()
	elif event.is_action_pressed("interact"):
		if _nearest != null:
			_interact_anim = 1.0
			interact_pressed.emit(_nearest)
	elif event.is_action_pressed("crouch"):
		if not dead:
			if _crouch:
				if _can_stand():
					_crouch = false
			else:
				_crouch = true
	elif event.is_action_pressed("jump") and is_on_floor() and not dead:
		if _crouch and not _can_stand():
			return
		_crouch = false
		velocity.y = JUMP_SPEED
	elif event.is_action_pressed("reload") and combat_enabled:
		reload()
	elif event.is_action_pressed("melee"):
		melee()


func try_shoot() -> bool:
	if dead or not combat_enabled or _fire_cd > 0.0 or _reload_left > 0.0:
		return false
	if ammo <= 0:
		AudioDirector.play_2d("click", -14.0)
		reload()
		return false
	ammo -= 1
	_fire_cd = FIRE_DELAY
	_recoil = minf(_recoil + 0.05, 0.14)
	_shoot_kick = 1.0
	_flash_left = 0.05
	_flash.visible = true
	_muzzle.light_energy = 3.2
	AudioDirector.play_2d("shot", -5.0, randf_range(0.96, 1.04))
	ammo_changed.emit(ammo, reserve)

	var origin := cam.global_position
	var dir := -cam.global_transform.basis.z
	# Небольшой разброс, чтобы стрельба не была лазером
	dir += cam.global_transform.basis.x * randf_range(-0.008, 0.008)
	dir += cam.global_transform.basis.y * randf_range(-0.008, 0.008)
	dir = dir.normalized()

	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * SHOT_RANGE, 1 | 4)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return true
	var target = hit.get("collider")
	if target != null and target.has_method("take_damage"):
		var killed: bool = target.take_damage(weapon_damage, hit.get("position"))
		hit_confirmed.emit(killed)
	return true


func reload() -> void:
	if _reload_left > 0.0 or ammo >= mag_size or reserve <= 0 or dead:
		return
	_reload_left = RELOAD_TIME
	_reload_anim = 1.0
	AudioDirector.play_2d("reload", -9.0, randf_range(0.97, 1.03))
	await get_tree().create_timer(RELOAD_TIME).timeout
	if dead:
		return
	var need := mag_size - ammo
	var take := mini(need, reserve)
	ammo += take
	reserve -= take
	_reload_left = 0.0
	ammo_changed.emit(ammo, reserve)


## Удар прикладом: короткая анимация замаха, урон в середине дуги.
## Это не отдельная система боя, а ближняя страховка, когда патроны кончились.
func melee() -> void:
	if dead or not combat_enabled or _melee_left > 0.0 or _reload_left > 0.0:
		return
	_melee_left = MELEE_TIME
	_melee_total = MELEE_TIME
	_melee_hit = false
	# Разворачиваем силуэт туда, куда смотрит камера, иначе удар уйдёт вбок.
	visual.rotation.y = _yaw
	AudioDirector.play_2d("swing", -8.0, randf_range(0.94, 1.06))


func _melee_strike() -> void:
	var fwd := -pivot.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return
	fwd = fwd.normalized()
	var from := global_position + Vector3(0, 1.05, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * MELEE_RANGE, 1 | 4)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var target = hit.get("collider")
	if target != null and target.has_method("take_damage"):
		var killed: bool = target.take_damage(MELEE_DAMAGE, hit.get("position"))
		hit_confirmed.emit(killed)
		AudioDirector.play_3d("hit", hit.get("position", from), -6.0, 0.9)


func take_damage(amount: float) -> void:
	if dead or _invuln > 0.0:
		return
	_invuln = 0.45
	amount *= (1.0 - clampf(armor_protection, 0.0, 0.8))
	health = maxf(0.0, health - amount)
	AudioDirector.play_2d("hurt", -4.0, randf_range(0.95, 1.05))
	damaged.emit(amount)
	if health <= 0.0:
		dead = true
		combat_enabled = false
		if _gun:
			_gun.visible = false
		died.emit()


func heal(amount: float) -> void:
	health = minf(100.0, health + amount)


## Снаряжение приходит из GameState: оружие меняет урон и магазин,
## броня снижает входящий урон. Это не косметика.
func apply_equipment(gear: Dictionary) -> void:
	var weapon := ItemDB.get_item(str(gear.get("weapon", "")))
	if not weapon.is_empty():
		weapon_damage = float(weapon.get("damage", SHOT_DAMAGE))
		mag_size = int(weapon.get("mag", MAG_SIZE))
	ammo = mini(ammo, mag_size)
	var armor := ItemDB.get_item(str(gear.get("armor", "")))
	armor_protection = float(armor.get("protection", 0.0))


## Состояние переживает переход бункер → состав → вылазка → бункер.
func apply_state(state: Dictionary) -> void:
	health = clampf(float(state.get("health", health)), 1.0, 100.0)
	ammo = clampi(int(state.get("ammo", ammo)), 0, mag_size)
	reserve = clampi(int(state.get("reserve", reserve)), 0, MAX_RESERVE)
	dead = false
	_reload_left = 0.0
	_fire_cd = 0.0
	_invuln = 0.0
	_melee_left = 0.0
	_melee_hit = false
	_death_t = 0.0
	visual.rotation.x = 0.0
	visual.position.y = 0.0
	if _gun:
		_gun.visible = combat_enabled
	ammo_changed.emit(ammo, reserve)


func sync_ammo() -> void:
	ammo = clampi(int(GameState.player_state.get("ammo", ammo)), 0, mag_size)
	reserve = clampi(int(GameState.player_state.get("reserve", reserve)), 0, MAX_RESERVE)
	ammo_changed.emit(ammo, reserve)


func capture_state() -> Dictionary:
	return {"health": health, "ammo": ammo, "reserve": reserve}


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	_gamepad_look(delta)
	if not dead:
		_move(delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)

	if _fire_cd > 0.0:
		_fire_cd -= delta
	if _invuln > 0.0:
		_invuln -= delta
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0 and _flash:
			_flash.visible = false
			_muzzle.light_energy = 0.0

	# Таймеры анимаций. Перезарядка читается из оставшегося времени,
	# поэтому анимация всегда совпадает со звуком и подменой магазина.
	if _land_timer > 0.0:
		_land_timer = maxf(0.0, _land_timer - delta)
	if _shoot_kick > 0.0:
		_shoot_kick = maxf(0.0, _shoot_kick - delta * 7.0)
	if _interact_anim > 0.0:
		_interact_anim = maxf(0.0, _interact_anim - delta * 2.6)
	if _reload_left > 0.0:
		_reload_anim = clampf(_reload_left / RELOAD_TIME, 0.0, 1.0)
	else:
		_reload_anim = maxf(0.0, _reload_anim - delta * 7.0)

	if _melee_left > 0.0:
		_melee_left = maxf(0.0, _melee_left - delta)
		if not _melee_hit and _melee_total - _melee_left >= 0.27:
			_melee_hit = true
			_melee_strike()

	# Присед опускает камеру и реально уменьшает капсулу: иначе игрок
	# проходит только визуально, а физически остаётся в полный рост.
	var pivot_target := PIVOT_CROUCH if _crouch else PIVOT_HEIGHT
	pivot.position.y = lerp(pivot.position.y, pivot_target, 1.0 - exp(-11.0 * delta))
	var cap_target := 1.42 if _crouch else 1.72
	if absf(_cap.height - cap_target) > 0.002:
		_cap.height = lerp(_cap.height, cap_target, 1.0 - exp(-16.0 * delta))
		_col.position.y = _cap.height * 0.5

	# Отдача поднимает ствол, но наклон камеры задаётся всегда — иначе
	# после затухания отдачи вертикаль перестаёт работать.
	_recoil = maxf(0.0, _recoil - delta * 0.55)
	arm.rotation.x = clampf(_pitch + _recoil, PITCH_MIN, PITCH_MAX + 0.16)
	_update_camera(delta)

	move_and_slide()
	var grounded := is_on_floor()
	if grounded and not _was_on_floor:
		_land_timer = 0.2
		AudioDirector.play_3d("step", global_position, -11.0, 0.82)
	_was_on_floor = grounded
	_animate(delta)
	_scan_interactables(delta)

	# Страховка от провала под пол
	if global_position.y < -8.0:
		global_position = spawn_point + Vector3(0, 0.2, 0)
		velocity = Vector3.ZERO


func _move(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	if input.length() > 1.0:
		input = input.normalized()

	# Направление берём у pivot: он вращается только мышью.
	var forward := -pivot.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := pivot.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()

	var dir := (forward * input.y + right * input.x)
	var sprinting := Input.is_action_pressed("sprint") and stamina > 1.0 \
		and input.length() > 0.1 and not _crouch
	var target_speed := CROUCH_SPEED if _crouch else (SPRINT_SPEED if sprinting else WALK_SPEED)
	var target := dir * target_speed

	if dir.length() > 0.05:
		velocity.x = move_toward(velocity.x, target.x, ACCEL * delta)
		velocity.z = move_toward(velocity.z, target.z, ACCEL * delta)
		var target_yaw := atan2(-dir.x, -dir.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_yaw, 1.0 - exp(-12.0 * delta))
	else:
		velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)
		velocity.z = move_toward(velocity.z, 0.0, FRICTION * delta)

	if sprinting:
		stamina = maxf(0.0, stamina - 17.0 * delta)
	elif stamina < max_stamina:
		stamina = minf(max_stamina, stamina + 11.0 * delta)

	# В прицеливании силуэт (а значит и ствол) разворачивается по камере
	_aiming = combat_enabled and Input.is_action_pressed("aim")
	if _aiming:
		visual.rotation.y = lerp_angle(visual.rotation.y, _yaw, 1.0 - exp(-18.0 * delta))


## Плавно переводит камеру из походного положения в прицельное и обратно.
## Пружина укорачивается к плечу, FOV сужается — ствол и перекрестие
## оказываются на одной линии, и видно, куда уйдёт выстрел.
func _update_camera(delta: float) -> void:
	var k := 1.0 - exp(-13.0 * delta)
	var want_len := ARM_LEN_AIM if _aiming else ARM_LEN
	var want_off := CAM_OFFSET_AIM if _aiming else CAM_OFFSET
	var want_fov := CAM_FOV_AIM if _aiming else CAM_FOV
	arm.spring_length = lerpf(arm.spring_length, want_len, k)
	arm.position = arm.position.lerp(want_off, k)
	cam.fov = lerpf(cam.fov, want_fov, k)


func is_aiming() -> bool:
	return _aiming


func _gamepad_look(delta: float) -> void:
	if not _mouse_look or dead:
		return
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look.length() < 0.12:
		return
	var s := Settings.gamepad_sensitivity() * 2.6
	_yaw -= look.x * s * delta
	_pitch = clampf(_pitch - look.y * s * 0.7 * delta, PITCH_MIN, PITCH_MAX)
	pivot.rotation.y = _yaw


# ---------------------------------------------------------------------------
# Анимация
# ---------------------------------------------------------------------------
func _animate(delta: float) -> void:
	if model == null or _torso == null:
		return
	_idle_t += delta
	var horizontal := Vector2(velocity.x, velocity.z).length()
	var moving := horizontal > 0.18 and not dead
	var grounded := is_on_floor()
	var speed_ratio := clampf(horizontal / SPRINT_SPEED, 0.0, 1.0)
	var k := 1.0 - exp(-14.0 * delta)

	# Шаги: звук привязан к пройденному пути, а не к таймеру.
	if moving and grounded:
		_step_accum += delta * maxf(0.55, horizontal / WALK_SPEED)
		if _step_accum >= 0.5:
			_step_accum = 0.0
			AudioDirector.play_3d("step", global_position, -15.0, randf_range(0.88, 1.12))
	else:
		_step_accum = 0.0
	if moving:
		_walk_phase += delta * horizontal * 2.1

	# Смерть: падение вперёд, руки разлетаются. Камера остаётся на месте.
	if dead:
		_death_t = minf(_death_t + delta, 1.0)
		visual.rotation.x = lerp_angle(visual.rotation.x, -1.5, 1.0 - exp(-7.0 * delta))
		visual.position.y = lerp(visual.position.y, 0.16, 1.0 - exp(-7.0 * delta))
		if _arm_l:
			_arm_l.rotation = _arm_l.rotation.lerp(Vector3(0.35, 0.0, -1.15), 1.0 - exp(-5.0 * delta))
		if _arm_r:
			_arm_r.rotation = _arm_r.rotation.lerp(Vector3(0.35, 0.0, 1.15), 1.0 - exp(-5.0 * delta))
		if _fore_l:
			_fore_l.rotation = _fore_l.rotation.lerp(Vector3(0.15, 0.0, 0.0), 1.0 - exp(-5.0 * delta))
		if _fore_r:
			_fore_r.rotation = _fore_r.rotation.lerp(Vector3(0.15, 0.0, 0.0), 1.0 - exp(-5.0 * delta))
		if _leg_l:
			_leg_l.rotation.x = lerp_angle(_leg_l.rotation.x, 0.12, k)
		if _leg_r:
			_leg_r.rotation.x = lerp_angle(_leg_r.rotation.x, -0.08, k)
		return

	visual.rotation.x = lerp_angle(visual.rotation.x, 0.0, k)

	# Присед и приземление опускают весь силуэт; ноги компенсируют сгибом.
	var drop := -0.18 if _crouch else 0.0
	if _land_timer > 0.0:
		drop -= 0.11 * (_land_timer / 0.2)
	visual.position.y = lerp(visual.position.y, drop, k)

	var swing_amp := 0.55 * clampf(horizontal / WALK_SPEED, 0.0, 1.35)
	if _crouch:
		swing_amp *= 0.55
	var swing := sin(_walk_phase) * swing_amp

	# Ноги: бедро качается, колено подгибается на заднем шаге.
	var leg_l := 0.0
	var leg_r := 0.0
	var shin_l := -0.08
	var shin_r := -0.08
	if not grounded:
		# В полёте ноги подобраны; при падении разводятся чуть шире.
		var fall := clampf(-velocity.y * 0.05, 0.0, 0.3)
		leg_l = 0.42 + fall
		leg_r = 0.10 + fall * 0.5
		shin_l = -0.95
		shin_r = -0.55
	elif _crouch:
		# Присед — своя поза: оба бедра вперёд, колени глубоко согнуты.
		leg_l = 0.62 + swing * 0.4
		leg_r = 0.62 - swing * 0.4
		shin_l = -1.18
		shin_r = -1.18
	elif moving:
		leg_l = swing
		leg_r = -swing
		shin_l = -0.08 - maxf(0.0, -leg_l) * 1.25
		shin_r = -0.08 - maxf(0.0, -leg_r) * 1.25
	if _land_timer > 0.0 and grounded:
		var lf := _land_timer / 0.2
		shin_l -= 0.5 * lf
		shin_r -= 0.5 * lf
		leg_l += 0.18 * lf
		leg_r += 0.18 * lf

	if _leg_l:
		_leg_l.rotation.x = lerp_angle(_leg_l.rotation.x, leg_l, k)
	if _leg_r:
		_leg_r.rotation.x = lerp_angle(_leg_r.rotation.x, leg_r, k)
	if _shin_l:
		_shin_l.rotation.x = lerp_angle(_shin_l.rotation.x, shin_l, k)
	if _shin_r:
		_shin_r.rotation.x = lerp_angle(_shin_r.rotation.x, shin_r, k)

	# Корпус: наклон вперёд на бегу (отрицательный X), в приседе — глубже.
	var lean_target := -0.13 * clampf(speed_ratio * 1.6, 0.0, 1.0)
	if _crouch:
		lean_target -= 0.20
	if _aiming:
		lean_target -= 0.05
	lean_target += _shoot_kick * 0.05
	_lean = lerp(_lean, lean_target, 1.0 - exp(-9.0 * delta))
	_torso.rotation.x = _lean
	var sway := sin(_idle_t * 0.37) * 0.012 if not moving else 0.0
	_torso.rotation.z = lerp(_torso.rotation.z, sway, k)

	# Дыхание и вертикальное покачивание шага.
	var bob := absf(sin(_walk_phase)) * 0.03 * clampf(horizontal / WALK_SPEED, 0.0, 1.2) \
		if (moving and grounded) else 0.0
	var breathe := sin(_idle_t * 1.6) * 0.007 if not moving else 0.0
	_torso.position.y = TORSO_Y + bob + breathe

	# Голова: в покое осматривается, в бою тянется к прицелу.
	if _head:
		var look := clampf(angle_difference(visual.rotation.y, _yaw), -0.55, 0.55)
		if not moving and not combat_enabled:
			look += sin(_idle_t * 0.21) * 0.10
		_head.rotation.y = lerp_angle(_head.rotation.y, look, 1.0 - exp(-6.0 * delta))
		var pitch_target := 0.0
		if combat_enabled:
			pitch_target = clampf(_pitch * 0.45, -0.30, 0.24) - _lean
		else:
			pitch_target = sin(_idle_t * 0.13) * 0.03 - _lean
		_head.rotation.x = lerp_angle(_head.rotation.x, pitch_target, 1.0 - exp(-6.0 * delta))

	if combat_enabled:
		_pose_weapon(delta)
	else:
		_pose_free_arms(swing, delta)


## Свободные руки: машут при ходьбе, в приседе подобраны, в полёте разведены.
func _pose_free_arms(swing: float, delta: float) -> void:
	var k := 1.0 - exp(-12.0 * delta)
	var crouch_k := 1.0 if _crouch else 0.0
	var air := not is_on_floor()
	var arm_swing := swing * (0.55 if _crouch else 0.85)
	var base_z := 0.07 + crouch_k * 0.05
	# Даже в покое руки дышат вместе с корпусом, а не висят неподвижно.
	var idle_arm := sin(_idle_t * 1.6) * 0.018 if Vector2(velocity.x, velocity.z).length() < 0.18 else 0.0
	if _arm_l:
		var tl := Vector3(-arm_swing + crouch_k * 0.45 + idle_arm, 0.0, -base_z - idle_arm * 0.5)
		if air:
			tl.z = -0.55
		_arm_l.rotation = _arm_l.rotation.lerp(tl, k)
	if _arm_r:
		var tr := Vector3(arm_swing + crouch_k * 0.45 + idle_arm, 0.0, base_z + idle_arm * 0.5)
		if air:
			tr.z = 0.55
		if _interact_anim > 0.01:
			# Короткий жест «взять/нажать»: рука тянется вперёд и возвращается.
			tr.x = 1.15 * _interact_anim
			tr.z = 0.02
		_arm_r.rotation = _arm_r.rotation.lerp(tr, k)
	if _fore_l:
		var fl := 0.18 + maxf(0.0, swing) * 0.3 + crouch_k * 0.5
		if air:
			fl = 0.35
		_fore_l.rotation = _fore_l.rotation.lerp(Vector3(fl, 0.0, 0.0), k)
	if _fore_r:
		var fr := 0.18 + maxf(0.0, -swing) * 0.3 + crouch_k * 0.5
		if air:
			fr = 0.35
		if _interact_anim > 0.01:
			fr = 0.22
		_fore_r.rotation = _fore_r.rotation.lerp(Vector3(fr, 0.0, 0.0), k)


## Оружие в руках: ствол смотрит вперёд (в прицеле — по камере),
## обе кисти ставятся на рукоять и цевьё аналитическим IK.
## Вся поза считается в пространстве модели, поэтому силуэт и оружие
## всегда двигаются вместе.
func _pose_weapon(delta: float) -> void:
	if _hand_r == null or _gun == null or _torso == null:
		return
	if _melee_left > 0.0:
		_pose_melee_weapon(delta)
		return
	var aim_pitch := clampf(_pitch if _aiming else -0.2, -0.72, 0.42)
	var aim := (Basis(Vector3.RIGHT, aim_pitch) * Vector3(0, 0, -1)).normalized()
	var gb := _basis_from_forward(aim, Vector3.UP)

	# Точка хвата живёт в системе торса: при наклоне и приседе оружие едет
	# вместе с корпусом, а не остаётся висеть в воздухе.
	var grip_local := (GRIP_AIM if _aiming else GRIP_LOW) - Vector3(0, TORSO_Y, 0)
	var grip: Vector3 = _torso.transform * grip_local

	if _arm_r and _fore_r:
		_solve_arm(_arm_r, _fore_r, grip, POLE_R)

	# Кисть ставится ПОСЛЕ плеча и предплечья, иначе уедет вместе с ними.
	_hand_r.global_transform = model.global_transform * Transform3D(gb, grip)

	# Отдача и перезарядка крутят оружие вокруг рукояти.
	var rl := clampf(_reload_anim, 0.0, 1.0)
	_gun.rotation = Vector3(-_shoot_kick * 0.16 - rl * 0.30, 0.0, rl * 0.65)

	if _mag:
		var t := 1.0 - rl
		var drop: float = float(smoothstep(0.05, 0.30, t)) * (1.0 - float(smoothstep(0.72, 0.94, t)))
		_mag.position = Vector3(0, -0.10 - 0.22 * drop, -0.02 + 0.10 * drop)
		_mag.rotation = Vector3(-0.55 * drop, 0.0, 0.25 * drop)

	# Левая рука: цевьё, а при перезарядке — магазин. Трансформ оружия
	# собираем в пространстве модели (кисть × смещение рукояти), а не читаем
	# global_transform: узел кисти только что переставлен, и глобальная
	# матрица ребёнка ещё может быть не обновлена в этом кадре.
	if _arm_l and _fore_l:
		var grip_point := FOREGRIP if rl < 0.02 else Vector3(0.0, -0.17, -0.01)
		var hand_xf := Transform3D(gb, grip)
		var gun_xf := hand_xf * _gun.transform
		var support: Vector3 = gun_xf * grip_point
		_solve_arm(_arm_l, _fore_l, support, POLE_L)

	if _head:
		_head.rotation.y = lerp_angle(_head.rotation.y, 0.0, 1.0 - exp(-10.0 * delta))


func _pose_melee_weapon(delta: float) -> void:
	var p := 1.0 - clampf(_melee_left / _melee_total, 0.0, 1.0)
	var wind: float = smoothstep(0.0, 0.30, p)
	var strike: float = smoothstep(0.30, 0.62, p)
	var recover: float = smoothstep(0.74, 1.0, p)
	var yaw: float = lerp(0.55, -0.95, strike)
	yaw = lerp(yaw, 0.0, recover)
	var aim := (Basis(Vector3.UP, yaw) * Vector3(0, -0.32, -1)).normalized()
	var gb := _basis_from_forward(aim, Vector3.UP)

	var grip_local := Vector3(0.15, 0.30, -0.16)
	grip_local.x += 0.20 * wind - 0.34 * strike
	grip_local.z -= 0.18 * strike
	var grip: Vector3 = _torso.transform * grip_local

	if _arm_r and _fore_r:
		_solve_arm(_arm_r, _fore_r, grip, POLE_R)
	_hand_r.global_transform = model.global_transform * Transform3D(gb, grip)
	_gun.rotation = Vector3.ZERO

	if _arm_l and _fore_l:
		var chest: Vector3 = _torso.transform * Vector3(-0.10, 0.18, -0.16)
		_solve_arm(_arm_l, _fore_l, chest, POLE_L)

	if _head:
		_head.rotation.y = lerp_angle(_head.rotation.y, 0.0, 1.0 - exp(-12.0 * delta))


func _basis_from_forward(fwd: Vector3, up: Vector3) -> Basis:
	var z := -fwd.normalized()
	var x := up.cross(z)
	if x.length() < 0.001:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	var y := z.cross(x)
	return Basis(x, y, z)


## Двухзвенная IK-цепь: ставит кисть в target, локоть уводит в сторону pole.
## Оба узла — прямые дети торса/плеча, поэтому все расчёты идут в
## пространстве модели, без глобальных матриц.
func _solve_arm(arm_node: Node3D, fore_node: Node3D, target: Vector3, pole: Vector3) -> void:
	# Цель приходит в пространстве модели, а плечо и локоть живут в системе
	# торса. Переводим цель туда, иначе наклон корпуса уводит кисть от оружия.
	var local_target: Vector3 = _torso.transform.affine_inverse() * target
	var shoulder: Vector3 = arm_node.position
	var to := local_target - shoulder
	if to.length() < 0.0001:
		return
	var d := clampf(to.length(), 0.12, L_UPPER + L_FORE - 0.006)
	var dir := to.normalized()

	var cos_a := clampf((L_UPPER * L_UPPER + d * d - L_FORE * L_FORE) / (2.0 * L_UPPER * d), -1.0, 1.0)
	var n := dir.cross(pole)
	if n.length() < 0.0001:
		n = dir.cross(Vector3.RIGHT)
	n = n.normalized()
	var u := dir.rotated(n, acos(cos_a))
	var elbow := shoulder + u * L_UPPER

	var d2 := local_target - elbow
	if d2.length() < 0.0001:
		return
	d2 = d2.normalized()

	var cos_b := clampf((L_UPPER * L_UPPER + L_FORE * L_FORE - d * d) / (2.0 * L_UPPER * L_FORE), -1.0, 1.0)
	var theta := PI - acos(cos_b)
	var s := sin(theta)
	var w: Vector3
	if absf(s) < 0.001:
		w = d2
	else:
		w = ((d2 - u * cos(theta)) / s).normalized()

	# Базис плеча: локальная -Y смотрит вдоль звена, -Z — в плоскость сгиба.
	var basis := Basis(u.cross(w), -u, -w)
	arm_node.transform = Transform3D(basis, arm_node.position)
	fore_node.rotation = Vector3(theta, 0.0, 0.0)


func _scan_interactables(delta: float) -> void:
	_scan_timer += delta
	if _scan_timer < 0.12:
		return
	_scan_timer = 0.0
	var best: Node = null
	var best_d := 999.0
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	for n in get_tree().get_nodes_in_group("interactable"):
		if not is_instance_valid(n):
			continue
		var to: Vector3 = n.global_position - global_position
		to.y = 0.0
		var d := to.length()
		var radius: float = float(n.get("radius")) if n.get("radius") != null else 2.6
		if d > radius:
			continue
		if d > 0.05 and to.normalized().dot(fwd) < -0.35:
			continue
		if d < best_d:
			best_d = d
			best = n
	if best != _nearest:
		_nearest = best
		prompt_changed.emit("" if best == null else str(best.get("prompt")))


func get_nearest() -> Node:
	return _nearest
