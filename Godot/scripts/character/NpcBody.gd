class_name NpcBody
extends Node3D
## Процедурное тело NPC: один GLB-риг, но разные роли, одежда, аксессуары,
## оружие и манера держаться. Владелец (рейдер, спутник, житель бункера)
## двигает родительский CharacterBody3D, а NpcBody отвечает за силуэт и позы.
##
## Риг тот же, что у игрока: 10 суставов, руки и ноги из двух звеньев.
## Кисти ставятся аналитическим IK, поэтому оружие действительно в руках,
## а не висит рядом с телом.

const MODEL := preload("res://assets/models/character/survivor.glb")

const TORSO_Y := 0.92
const L_UPPER := 0.33
const L_FORE := 0.40
const GRIP_LOW := Vector3(0.13, 1.19, -0.20)
const GRIP_AIM := Vector3(0.11, 1.31, -0.30)
const GUN_OFFSET := Vector3(0.0, 0.04, -0.06)
const FOREGRIP := Vector3(0.0, -0.005, -0.24)
const POLE_R := Vector3(0.45, -1.0, 0.15)
const POLE_L := Vector3(-0.7, -1.0, 0.0)

const MAT_KEYS := {
	"M_Coat": "coat",
	"M_CoatDark": "coat_dark",
	"M_Pants": "pants",
	"M_Leather": "leather",
	"M_RubberBoot": "boots",
	"M_Mask": "mask",
	"M_Lens": "lens",
	"M_Pack": "pack",
	"M_Strap": "strap",
	"M_Brass": "brass",
	"M_Amber": "amber",
	"M_Teal": "teal",
	"M_Khaki": "khaki",
}

## Роль, вариант внешности, оружие и активность.
var role := "survivor"
var variant := 0
var weapon := "none"          # none | rifle | pipe | wrench
var activity := "idle"        # idle | work | rest | talk | sleep
var combat := false
var aiming := false
var motion_speed := 0.0
var body_scale := 1.0
var weapon_override := ""

var model: Node3D
var hand_r: Node3D
var gun: Node3D
var muzzle: Node3D

var _torso: Node3D
var _head: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _fore_l: Node3D
var _fore_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _shin_l: Node3D
var _shin_r: Node3D

var _phase := 0.0
var _idle_t := 0.0
var _lean := 0.0
var _recoil := 0.0
var _reload_left := 0.0
var _reload_total := 1.0
var _melee_left := 0.0
var _melee_total := 0.55
var _flash_left := 0.0
var _flash: MeshInstance3D
var _muzzle_light: OmniLight3D
var _accent := Color("#d99a34")
var _scale_tween := 1.0


func _ready() -> void:
	add_to_group("npc")
	_apply_profile()
	set_process(true)


# ---------------------------------------------------------------------------
# Сборка внешности
# ---------------------------------------------------------------------------
func _apply_profile() -> void:
	var p := _profile()
	body_scale = float(p.get("scale", 1.0))
	_accent = p["accent"]
	if weapon_override != "":
		weapon = weapon_override
		combat = weapon != "none"

	model = MODEL.instantiate()
	model.scale = Vector3.ONE * body_scale
	add_child(model)

	_torso = model.find_child("SM_Survivor_Torso", true, false)
	_head = model.find_child("SM_Survivor_Head", true, false)
	_arm_l = model.find_child("SM_Survivor_ArmL", true, false)
	_arm_r = model.find_child("SM_Survivor_ArmR", true, false)
	_fore_l = model.find_child("SM_Survivor_ForearmL", true, false)
	_fore_r = model.find_child("SM_Survivor_ForearmR", true, false)
	_leg_l = model.find_child("SM_Survivor_LegL", true, false)
	_leg_r = model.find_child("SM_Survivor_LegR", true, false)
	_shin_l = model.find_child("SM_Survivor_ShinL", true, false)
	_shin_r = model.find_child("SM_Survivor_ShinR", true, false)

	_recolor(p)
	_add_accessories(p)
	_build_hand_and_weapon()
	_apply_activity_pose()


func _profile() -> Dictionary:
	var p := {
		"coat": Color("#424b3e"), "coat_dark": Color("#303830"),
		"pants": Color("#3c3c37"), "leather": Color("#57422f"),
		"boots": Color("#353535"), "mask": Color("#595d5d"),
		"lens": Color("#f3c46c"), "pack": Color("#5f5946"),
		"strap": Color("#352f24"), "brass": Color("#c49959"),
		"amber": Color("#edb350"), "teal": Color("#3fa0a2"),
		"khaki": Color("#908b76"), "accent": Color("#3fa0a2"),
		"skin": Color("#b98a68"), "face": false, "beard": false, "belly": false,
		"scale": 1.0, "hat": "", "vest": false, "apron": false,
		"satchel": false, "armband": false, "cloak": false,
		"spikes": false, "lantern": false, "goggles": false,
	}
	match role:
		"guard":
			p["coat"] = Color("#2f3a44")
			p["coat_dark"] = Color("#1e252c")
			p["pants"] = Color("#2c3034")
			p["pack"] = Color("#3d4238")
			p["accent"] = Color("#d99a34")
			p["face"] = true
			p["skin"] = Color("#b98a68")
			p["hat"] = "helmet"
			p["vest"] = true
			p["armband"] = true
			weapon = "rifle"
			combat = true
		"medic":
			p["coat"] = Color("#c9c4b4")
			p["coat_dark"] = Color("#8f8a7c")
			p["pants"] = Color("#4a4a42")
			p["mask"] = Color("#b9b3a4")
			p["pack"] = Color("#8a7f6a")
			p["accent"] = Color("#c03a30")
			p["face"] = true
			p["skin"] = Color("#c99a78")
			p["hat"] = "cap"
			p["satchel"] = true
			p["armband"] = true
			weapon = "none"
		"mechanic":
			p["coat"] = Color("#6b4a2e")
			p["coat_dark"] = Color("#4a3320")
			p["pants"] = Color("#3d332a")
			p["pack"] = Color("#4a3a28")
			p["accent"] = Color("#e0a13a")
			p["face"] = true
			p["skin"] = Color("#8a5a3c")
			p["beard"] = true
			p["hat"] = "cap"
			p["apron"] = true
			p["satchel"] = true
			weapon = "wrench"
		"farmer":
			p["coat"] = Color("#7a6a4a")
			p["coat_dark"] = Color("#554a34")
			p["pants"] = Color("#4a4436")
			p["pack"] = Color("#6a5a3a")
			p["accent"] = Color("#a8b06a")
			p["face"] = true
			p["skin"] = Color("#a87450")
			p["belly"] = true
			p["hat"] = "straw"
			p["apron"] = true
			weapon = "none"
		"engineer":
			p["coat"] = Color("#4a4f52")
			p["coat_dark"] = Color("#303538")
			p["pants"] = Color("#3a3d3f")
			p["pack"] = Color("#4a4a42")
			p["accent"] = Color("#e08030")
			p["face"] = true
			p["skin"] = Color("#6a4630")
			p["hat"] = "hardhat"
			p["vest"] = true
			p["satchel"] = true
			weapon = "wrench"
		"trader":
			p["coat"] = Color("#5a2f2a")
			p["coat_dark"] = Color("#3a1e1c")
			p["pants"] = Color("#3a322a")
			p["pack"] = Color("#4a3a2a")
			p["accent"] = Color("#d9a34a")
			p["face"] = true
			p["skin"] = Color("#c08a60")
			p["belly"] = true
			p["hat"] = "wide"
			p["satchel"] = true
			p["cloak"] = true
			weapon = "none"
		"child":
			p["coat"] = Color("#3a5a7a")
			p["coat_dark"] = Color("#2a4058")
			p["pants"] = Color("#3a3a3a")
			p["mask"] = Color("#b09080")
			p["pack"] = Color("#5a4a3a")
			p["accent"] = Color("#e0c050")
			p["face"] = true
			p["skin"] = Color("#d0a080")
			p["hat"] = "cap"
			p["scale"] = 0.72
			weapon = "none"
		"crew":
			p["coat"] = Color("#26323e")
			p["coat_dark"] = Color("#182028")
			p["pants"] = Color("#232a30")
			p["pack"] = Color("#303830")
			p["accent"] = Color("#c9a23a")
			p["face"] = true
			p["skin"] = Color("#9a6a4a")
			p["hat"] = "cap"
			p["lantern"] = true
			weapon = "none"
		"raider_thug":
			p["coat"] = Color("#3a2a22")
			p["coat_dark"] = Color("#241a16")
			p["pants"] = Color("#2e2620")
			p["pack"] = Color("#3a3026")
			p["accent"] = Color("#b03a24")
			p["hat"] = "none"
			p["cloak"] = true
			p["spikes"] = true
			weapon = "pipe"
			combat = true
		"raider_gunner":
			p["coat"] = Color("#3e3a2a")
			p["coat_dark"] = Color("#28251a")
			p["pants"] = Color("#33302a")
			p["pack"] = Color("#403a2a")
			p["accent"] = Color("#e0a030")
			p["cloak"] = true
			p["goggles"] = true
			p["armband"] = true
			weapon = "rifle"
			combat = true
		"raider_brute":
			p["coat"] = Color("#2e2a26")
			p["coat_dark"] = Color("#1c1a18")
			p["pants"] = Color("#2a2622")
			p["pack"] = Color("#302a24")
			p["accent"] = Color("#c04030")
			p["cloak"] = true
			p["spikes"] = true
			p["vest"] = true
			p["scale"] = 1.16
			weapon = "pipe"
			combat = true
		_:
			pass

	# Внутри одной роли — разные лица, головные уборы и снаряжение.
	# Это не новые роли, а вариации одного рига.
	match variant % 3:
		0:
			if role in ["mechanic", "engineer", "crew"]:
				p["goggles"] = true
		1:
			if role in ["guard", "medic", "trader"]:
				p["armband"] = true
		2:
			if role in ["farmer", "trader", "medic"]:
				p["satchel"] = true
	if role == "farmer" and variant % 2 == 1:
		p["hat"] = "cap"
	if role == "guard" and variant % 3 == 2:
		p["hat"] = "cap"
	if role == "trader" and variant % 2 == 1:
		p["hat"] = "cap"
	if role.begins_with("raider"):
		match variant % 4:
			0:
				p["goggles"] = true
			1:
				p["armband"] = true
			2:
				p["satchel"] = true
			3:
				p["vest"] = true

	# Вариации внешности: сдвиг оттенка и масштаба, чтобы толпа не выглядела
	# клонами. Один и тот же риг читается по-разному.
	var tint: float = [0.90, 1.0, 1.10][variant % 3]
	for key in ["coat", "coat_dark", "pants", "pack", "leather"]:
		p[key] = (p[key] as Color) * tint
	p["accent"] = _vary_accent(p["accent"], variant)
	p["scale"] = float(p["scale"]) * (1.0 + float((variant % 5) - 2) * 0.008)
	return p


func _vary_accent(base: Color, v: int) -> Color:
	var shift := float(v % 4) * 0.05
	return Color(
		clampf(base.r + shift, 0.0, 1.0),
		clampf(base.g - shift * 0.5, 0.0, 1.0),
		clampf(base.b + shift * 0.25, 0.0, 1.0)
	)


func _recolor(p: Dictionary) -> void:
	for mi in _mesh_instances(model):
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			if src is StandardMaterial3D:
				var mat := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
				var key := str(MAT_KEYS.get(mat.resource_name, ""))
				if key != "" and p.has(key):
					mat.albedo_color = p[key]
				if bool(p.get("face", false)):
					# Дружелюбные роли показывают лицо: маска становится кожей,
					# линзы — тёмными глазами без свечения.
					if key == "mask":
						mat.albedo_color = p["skin"]
					elif key == "lens":
						mat.albedo_color = Color("#171310")
						mat.emission_enabled = false
				mi.set_surface_override_material(s, mat)


func _mesh_instances(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			out.append(n)
		for c in n.get_children():
			stack.append(c)
	return out


func _add_accessories(p: Dictionary) -> void:
	if _torso == null:
		return
	match str(p.get("hat", "")):
		"helmet":
			_sphere(_head, 0.15, Vector3(0, 0.215, 0.005), Color("#3b4247"),
				Vector3(1.15, 0.80, 1.15))
			_cyl(_head, 0.165, 0.028, Vector3(0, 0.175, 0.0), Color("#23282c"))
			_box(_head, Vector3(0.17, 0.045, 0.035), Vector3(0, 0.10, -0.135),
				Color("#1a1e20"))
		"cap":
			_cyl(_head, 0.125, 0.10, Vector3(0, 0.245, 0.01), p["coat_dark"])
			_box(_head, Vector3(0.20, 0.022, 0.12), Vector3(0, 0.205, -0.12),
				p["coat_dark"])
		"hardhat":
			_sphere(_head, 0.145, Vector3(0, 0.235, 0.0), Color("#d9a52e"),
				Vector3(1.10, 0.75, 1.10))
			_cyl(_head, 0.17, 0.025, Vector3(0, 0.19, 0.0), Color("#b8871f"))
		"straw":
			_cyl(_head, 0.255, 0.022, Vector3(0, 0.215, 0.0), Color("#b79a5e"))
			_cyl(_head, 0.125, 0.14, Vector3(0, 0.29, 0.0), Color("#c9ad70"))
			_cyl(_head, 0.132, 0.03, Vector3(0, 0.235, 0.0), Color("#6a4a2c"))
		"wide":
			_cyl(_head, 0.245, 0.022, Vector3(0, 0.22, 0.0), Color("#2e2620"))
			_cyl(_head, 0.125, 0.15, Vector3(0, 0.30, 0.0), Color("#2e2620"))
			_cyl(_head, 0.132, 0.035, Vector3(0, 0.245, 0.0), p["accent"])

	if bool(p.get("vest", false)):
		_box(_torso, Vector3(0.38, 0.31, 0.055), Vector3(0, 0.30, -0.145), p["coat_dark"])
		for s in [-1, 1]:
			_box(_torso, Vector3(0.05, 0.34, 0.035), Vector3(s * 0.10, 0.30, -0.175),
				p["strap"])
		_box(_torso, Vector3(0.24, 0.055, 0.02), Vector3(0, 0.36, -0.185), p["accent"])
	if bool(p.get("apron", false)):
		_box(_torso, Vector3(0.34, 0.42, 0.03), Vector3(0, 0.16, -0.155), p["coat_dark"])
		_box(_torso, Vector3(0.30, 0.05, 0.035), Vector3(0, 0.38, -0.165), p["leather"])
	if bool(p.get("belly", false)):
		_sphere(_torso, 0.19, Vector3(0, 0.12, -0.10), p["coat"],
			Vector3(1.05, 0.90, 0.62))
	if bool(p.get("face", false)):
		var hair := Color("#2a1e16") if variant % 2 == 0 else Color("#4a3424")
		_box(_head, Vector3(0.20, 0.08, 0.10), Vector3(0, 0.17, 0.04), hair)
		if bool(p.get("beard", false)) or variant % 3 == 0:
			_box(_head, Vector3(0.16, 0.10, 0.055), Vector3(0, 0.025, -0.115), hair)
	if bool(p.get("satchel", false)):
		_box(_torso, Vector3(0.14, 0.18, 0.09), Vector3(0.235, 0.14, 0.03), p["leather"])
		_box(_torso, Vector3(0.15, 0.04, 0.10), Vector3(0.235, 0.22, 0.03), p["strap"])
	if bool(p.get("armband", false)):
		for arm in [_arm_l, _arm_r]:
			if arm:
				_box(arm, Vector3(0.145, 0.06, 0.15), Vector3(0, -0.13, 0.0), _accent)
	if bool(p.get("cloak", false)):
		_box(_torso, Vector3(0.44, 0.52, 0.045), Vector3(0, 0.20, 0.155), p["coat_dark"],
			Vector3(deg_to_rad(-6), 0, 0))
		for i in 3:
			var h := 0.20 + float(i % 2) * 0.12
			_box(_torso, Vector3(0.12, h, 0.035),
				Vector3(-0.14 + i * 0.14, 0.02 - h * 0.35, 0.165), p["coat"])
	if bool(p.get("spikes", false)):
		for s in [-1, 1]:
			var arm := _arm_l if s < 0 else _arm_r
			if arm:
				_cyl(arm, 0.035, 0.13, Vector3(s * 0.02, -0.03, 0.0), p["strap"],
					Vector3(0, 0, s * deg_to_rad(-55)))
	if bool(p.get("goggles", false)):
		_box(_head, Vector3(0.19, 0.055, 0.035), Vector3(0, 0.065, -0.12), p["strap"])
		for s in [-1, 1]:
			_cyl(_head, 0.038, 0.025, Vector3(s * 0.048, 0.065, -0.14),
				p["lens"], Vector3(deg_to_rad(90), 0, 0))
	if bool(p.get("lantern", false)):
		var lm := _mat(Color("#e0b050"), 0.35, 0.0, Color("#ffb040"), 2.4)
		var l := _box(_torso, Vector3(0.09, 0.11, 0.05), Vector3(0.13, 0.27, -0.17),
			Color("#e0b050"))
		l.material_override = lm
		var light := OmniLight3D.new()
		light.light_color = Color("#ffbe6a")
		light.light_energy = 0.55
		light.omni_range = 3.2
		light.shadow_enabled = false
		light.position = Vector3(0.13, 0.27, -0.22)
		_torso.add_child(light)


# ---------------------------------------------------------------------------
# Руки, оружие, вспышка
# ---------------------------------------------------------------------------
func _build_hand_and_weapon() -> void:
	hand_r = Node3D.new()
	hand_r.name = "NpcHandR"
	hand_r.position = Vector3(0, -L_FORE, 0)
	if _fore_r:
		_fore_r.add_child(hand_r)

	if weapon == "none":
		return
	gun = Node3D.new()
	gun.name = "NpcWeapon"
	gun.position = GUN_OFFSET
	hand_r.add_child(gun)

	match weapon:
		"rifle":
			_build_rifle()
		"pipe":
			_build_pipe()
		"wrench":
			_build_wrench()


func _build_rifle() -> void:
	var steel := _mat(Color("#24282b"), 0.5, 0.7)
	var dark := _mat(Color("#14171a"), 0.7, 0.3)
	var wood := _mat(Color("#3a2a1a"), 0.85, 0.0)
	var parts := [
		[Vector3(0.055, 0.105, 0.42), Vector3(0, 0, -0.10), steel],
		[Vector3(0.030, 0.030, 0.26), Vector3(0, 0.005, -0.40), dark],
		[Vector3(0.045, 0.045, 0.05), Vector3(0, 0.005, -0.54), steel],
		[Vector3(0.048, 0.17, 0.09), Vector3(0, -0.10, -0.02), dark],
		[Vector3(0.05, 0.085, 0.14), Vector3(0, -0.05, 0.10), wood],
		[Vector3(0.05, 0.09, 0.24), Vector3(0, 0.005, 0.19), wood],
		[Vector3(0.045, 0.06, 0.12), Vector3(0, 0.055, -0.20), dark],
	]
	for part in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[0]
		mi.mesh = bm
		mi.material_override = part[2]
		mi.position = part[1]
		gun.add_child(mi)
	_build_muzzle(Vector3(0, 0.005, -0.60))


func _build_pipe() -> void:
	var rust := _mat(Color("#4a3a30"), 0.9, 0.35)
	var grip := _mat(Color("#241c16"), 0.95, 0.0)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.032
	cm.bottom_radius = 0.040
	cm.height = 0.78
	cm.radial_segments = 10
	mi.mesh = cm
	mi.material_override = rust
	mi.rotation.x = deg_to_rad(90)
	mi.position = Vector3(0, 0.0, -0.30)
	gun.add_child(mi)
	var wrap := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.09, 0.09, 0.18)
	wrap.mesh = bm
	wrap.material_override = grip
	wrap.position = Vector3(0, 0, 0.02)
	gun.add_child(wrap)
	var head := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.10, 0.10, 0.12)
	head.mesh = hm
	head.material_override = rust
	head.position = Vector3(0, 0, -0.66)
	gun.add_child(head)


func _build_wrench() -> void:
	var steel := _mat(Color("#5a5e60"), 0.55, 0.8)
	var handle := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.045, 0.035, 0.46)
	handle.mesh = hm
	handle.material_override = steel
	handle.position = Vector3(0, 0, -0.18)
	gun.add_child(handle)
	var jaw := MeshInstance3D.new()
	var jm := BoxMesh.new()
	jm.size = Vector3(0.14, 0.055, 0.14)
	jaw.mesh = jm
	jaw.material_override = steel
	jaw.position = Vector3(0, 0, -0.44)
	gun.add_child(jaw)
	var slot := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.05, 0.07, 0.08)
	slot.mesh = sm
	slot.material_override = _mat(Color("#1a1c1d"), 0.8, 0.2)
	slot.position = Vector3(0, 0, -0.50)
	gun.add_child(slot)


func _build_muzzle(pos: Vector3) -> void:
	muzzle = Node3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = pos
	gun.add_child(muzzle)

	_flash = MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.12, 0.12, 0.20)
	_flash.mesh = fm
	_flash.material_override = _mat(Color("#ffb463"), 0.2, 0.0, Color("#ff9a30"), 6.0)
	_flash.position = pos
	_flash.visible = false
	gun.add_child(_flash)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color("#ffb060")
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 7.0
	_muzzle_light.shadow_enabled = false
	_muzzle_light.position = pos
	gun.add_child(_muzzle_light)


func muzzle_position() -> Vector3:
	if muzzle != null:
		return muzzle.global_position
	if hand_r != null:
		return hand_r.global_position
	return global_position + Vector3(0, 1.2, 0)


func is_armed() -> bool:
	return weapon != "none"


# ---------------------------------------------------------------------------
# Публичные команды анимации
# ---------------------------------------------------------------------------
func play_shoot() -> void:
	_recoil = 1.0
	if _flash:
		_flash.visible = true
		_flash_left = 0.05
	if _muzzle_light:
		_muzzle_light.light_energy = 2.6


func play_reload(duration := 1.3) -> void:
	_reload_total = maxf(0.1, duration)
	_reload_left = _reload_total


func play_melee(duration := 0.55) -> void:
	_melee_total = maxf(0.1, duration)
	_melee_left = _melee_total


func set_activity(value: String) -> void:
	if activity != value:
		activity = value
		_apply_activity_pose()


# ---------------------------------------------------------------------------
# Покадровая анимация
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	if model == null or _torso == null:
		return
	_idle_t += delta
	_phase += delta * maxf(0.0, motion_speed) * 2.1

	if _recoil > 0.0:
		_recoil = maxf(0.0, _recoil - delta * 7.0)
	if _reload_left > 0.0:
		_reload_left = maxf(0.0, _reload_left - delta)
	if _melee_left > 0.0:
		_melee_left = maxf(0.0, _melee_left - delta)
	if _flash_left > 0.0:
		_flash_left = maxf(0.0, _flash_left - delta)
		if _flash_left <= 0.0 and _flash:
			_flash.visible = false
			if _muzzle_light:
				_muzzle_light.light_energy = 0.0

	_animate_legs(delta)
	_animate_torso(delta)
	if gun != null:
		if weapon == "rifle":
			_pose_rifle(delta)
		elif _melee_left > 0.0:
			_pose_melee(delta)
		else:
			_pose_sidearm(delta)
	else:
		_pose_free(delta)


func _animate_legs(delta: float) -> void:
	var k := 1.0 - exp(-13.0 * delta)
	var amp := 0.50 * clampf(motion_speed / 3.0, 0.0, 1.35)
	var swing := sin(_phase) * amp
	var leg_l := swing
	var leg_r := -swing
	var shin_l := -0.07 - maxf(0.0, -leg_l) * 1.25
	var shin_r := -0.07 - maxf(0.0, -leg_r) * 1.25

	if activity == "sleep":
		leg_l = 0.10
		leg_r = 0.02
		shin_l = -0.30
		shin_r = -0.18
	if _leg_l:
		_leg_l.rotation.x = lerp_angle(_leg_l.rotation.x, leg_l, k)
	if _leg_r:
		_leg_r.rotation.x = lerp_angle(_leg_r.rotation.x, leg_r, k)
	if _shin_l:
		_shin_l.rotation.x = lerp_angle(_shin_l.rotation.x, shin_l, k)
	if _shin_r:
		_shin_r.rotation.x = lerp_angle(_shin_r.rotation.x, shin_r, k)


func _animate_torso(delta: float) -> void:
	var k := 1.0 - exp(-10.0 * delta)
	var ratio := clampf(motion_speed / 5.0, 0.0, 1.0)
	var lean_target := -0.12 * ratio
	if combat and aiming:
		lean_target -= 0.05
	if activity == "sleep":
		lean_target = 0.45
	_lean = lerp(_lean, lean_target, k)
	_torso.rotation.x = _lean

	var bob := absf(sin(_phase)) * 0.028 * clampf(motion_speed / 3.0, 0.0, 1.2)
	var breathe := sin(_idle_t * 1.5) * 0.006 if motion_speed < 0.2 else 0.0
	_torso.position.y = TORSO_Y + bob + breathe

	if _head:
		var look := sin(_idle_t * 0.19) * 0.16 if motion_speed < 0.2 and not combat else 0.0
		_head.rotation.y = lerp_angle(_head.rotation.y, look, 1.0 - exp(-5.0 * delta))
		var pitch := 0.0
		if combat:
			pitch = -_lean
		elif activity == "work":
			pitch = 0.18 - _lean
		elif activity == "sleep":
			pitch = 0.55
		_head.rotation.x = lerp_angle(_head.rotation.x, pitch, 1.0 - exp(-5.0 * delta))


# --- Оружие -----------------------------------------------------------------
func _pose_rifle(delta: float) -> void:
	var aim_pitch := 0.0 if aiming else -0.17
	var aim := (Basis(Vector3.RIGHT, aim_pitch) * Vector3(0, 0, -1)).normalized()
	var gb := _basis_from_forward(aim, Vector3.UP)
	var grip_local := (GRIP_AIM if aiming else GRIP_LOW) - Vector3(0, TORSO_Y, 0)
	var grip: Vector3 = _torso.transform * grip_local

	if _arm_r and _fore_r:
		_solve_arm(_arm_r, _fore_r, grip, POLE_R)
	hand_r.global_transform = model.global_transform * Transform3D(gb, grip)

	var rl := clampf(_reload_left / _reload_total, 0.0, 1.0)
	gun.rotation = Vector3(-_recoil * 0.16 - rl * 0.30, 0.0, rl * 0.65)

	if _arm_l and _fore_l:
		var point := FOREGRIP if rl < 0.03 else Vector3(0.0, -0.17, -0.01)
		var gun_xf := Transform3D(gb, grip) * gun.transform
		_solve_arm(_arm_l, _fore_l, gun_xf * point, POLE_L)

	if _head:
		_head.rotation.y = lerp_angle(_head.rotation.y, 0.0, 1.0 - exp(-9.0 * delta))


func _pose_sidearm(delta: float) -> void:
	# Пистолет/труба/ключ в правой руке, левая свободна.
	var aim := (Basis(Vector3.RIGHT, -0.55) * Vector3(0, 0, -1)).normalized()
	var gb := _basis_from_forward(aim, Vector3.UP)
	var grip: Vector3 = _torso.transform * Vector3(0.20, 0.30, -0.16)
	if _arm_r and _fore_r:
		_solve_arm(_arm_r, _fore_r, grip, POLE_R)
	hand_r.global_transform = model.global_transform * Transform3D(gb, grip)
	gun.rotation = Vector3(-_recoil * 0.2, 0.0, 0.0)
	_pose_left_free(delta)


func _pose_melee(delta: float) -> void:
	var p := 1.0 - clampf(_melee_left / _melee_total, 0.0, 1.0)
	var wind: float = smoothstep(0.0, 0.30, p)
	var strike: float = smoothstep(0.30, 0.62, p)
	var recover: float = smoothstep(0.72, 1.0, p)
	var yaw: float = lerp(0.55, -0.95, strike)
	yaw = lerp(yaw, 0.0, recover)
	var aim := (Basis(Vector3.UP, yaw) * Vector3(0, -0.25, -1)).normalized()
	var gb := _basis_from_forward(aim, Vector3.UP)
	var grip_local := Vector3(0.16, 0.36, -0.18)
	grip_local.x += 0.22 * wind - 0.30 * strike
	grip_local.z -= 0.16 * strike
	var grip: Vector3 = _torso.transform * grip_local
	if _arm_r and _fore_r:
		_solve_arm(_arm_r, _fore_r, grip, POLE_R)
	hand_r.global_transform = model.global_transform * Transform3D(gb, grip)
	gun.rotation = Vector3(0.0, 0.0, 0.0)
	_pose_left_free(delta)


# --- Свободные руки и бытовые позы -----------------------------------------
func _pose_free(delta: float) -> void:
	var k := 1.0 - exp(-10.0 * delta)
	if activity == "work":
		_pose_work(delta, k)
		return
	if activity == "rest":
		_pose_rest(delta, k)
		return
	if activity == "talk":
		_pose_talk(delta, k)
		return
	if activity == "sleep":
		_pose_sleep(delta, k)
		return
	_pose_walk_arms(delta, k)


func _pose_walk_arms(delta: float, k: float) -> void:
	var amp := 0.50 * clampf(motion_speed / 3.0, 0.0, 1.2)
	var swing := sin(_phase) * amp
	# В покое руки не замирают: дыхание и микро-перенос веса.
	var idle := sin(_idle_t * 1.5) * 0.022 if motion_speed < 0.2 else 0.0
	if _arm_l:
		_arm_l.rotation = _arm_l.rotation.lerp(Vector3(-swing + idle, 0.0, -0.07 - idle * 0.6), k)
	if _arm_r:
		_arm_r.rotation = _arm_r.rotation.lerp(Vector3(swing + idle, 0.0, 0.07 + idle * 0.6), k)
	if _fore_l:
		_fore_l.rotation = _fore_l.rotation.lerp(
			Vector3(0.16 + maxf(0.0, swing) * 0.30 + idle, 0.0, 0.0), k)
	if _fore_r:
		_fore_r.rotation = _fore_r.rotation.lerp(
			Vector3(0.16 + maxf(0.0, -swing) * 0.30 + idle, 0.0, 0.0), k)


func _pose_left_free(_delta: float) -> void:
	if _arm_l:
		_arm_l.rotation = _arm_l.rotation.lerp(Vector3(-sin(_phase) * 0.25, 0.0, -0.10), 0.2)
	if _fore_l:
		_fore_l.rotation = _fore_l.rotation.lerp(Vector3(0.22, 0.0, 0.0), 0.2)


func _pose_work(_delta: float, k: float) -> void:
	var pulse := sin(_idle_t * 3.4) * 0.5 + 0.5
	if _arm_l and _arm_r:
		_arm_l.rotation = _arm_l.rotation.lerp(Vector3(0.85 + pulse * 0.18, 0.0, -0.22), k)
		_arm_r.rotation = _arm_r.rotation.lerp(Vector3(0.95 - pulse * 0.18, 0.0, 0.20), k)
	if _fore_l:
		_fore_l.rotation = _fore_l.rotation.lerp(Vector3(0.75 - pulse * 0.22, 0.0, 0.0), k)
	if _fore_r:
		_fore_r.rotation = _fore_r.rotation.lerp(Vector3(0.70 + pulse * 0.22, 0.0, 0.0), k)


func _pose_rest(_delta: float, k: float) -> void:
	if _arm_l and _arm_r:
		_arm_l.rotation = _arm_l.rotation.lerp(Vector3(1.05, 0.0, -0.42), k)
		_arm_r.rotation = _arm_r.rotation.lerp(Vector3(1.05, 0.0, 0.42), k)
	if _fore_l:
		_fore_l.rotation = _fore_l.rotation.lerp(Vector3(1.35, 0.0, 0.0), k)
	if _fore_r:
		_fore_r.rotation = _fore_r.rotation.lerp(Vector3(1.35, 0.0, 0.0), k)


func _pose_talk(_delta: float, k: float) -> void:
	var g := sin(_idle_t * 2.1) * 0.16
	if _arm_l:
		_arm_l.rotation = _arm_l.rotation.lerp(Vector3(0.55, 0.0, -0.16), k)
	if _arm_r:
		_arm_r.rotation = _arm_r.rotation.lerp(Vector3(0.80 + g, 0.0, 0.24), k)
	if _fore_l:
		_fore_l.rotation = _fore_l.rotation.lerp(Vector3(0.45, 0.0, 0.0), k)
	if _fore_r:
		_fore_r.rotation = _fore_r.rotation.lerp(Vector3(0.95 - g, 0.0, 0.0), k)


func _pose_sleep(_delta: float, k: float) -> void:
	if _arm_l:
		_arm_l.rotation = _arm_l.rotation.lerp(Vector3(0.35, 0.0, -0.24), k)
	if _arm_r:
		_arm_r.rotation = _arm_r.rotation.lerp(Vector3(0.30, 0.0, 0.24), k)
	if _fore_l:
		_fore_l.rotation = _fore_l.rotation.lerp(Vector3(0.55, 0.0, 0.0), k)
	if _fore_r:
		_fore_r.rotation = _fore_r.rotation.lerp(Vector3(0.55, 0.0, 0.0), k)


func _apply_activity_pose() -> void:
	# Мгновенная стартовая поза, чтобы NPC не «выпрямлялся» первую секунду.
	if activity == "work":
		if _arm_l:
			_arm_l.rotation = Vector3(0.9, 0.0, -0.2)
		if _arm_r:
			_arm_r.rotation = Vector3(0.9, 0.0, 0.2)
		if _fore_l:
			_fore_l.rotation = Vector3(0.7, 0.0, 0.0)
		if _fore_r:
			_fore_r.rotation = Vector3(0.7, 0.0, 0.0)


# ---------------------------------------------------------------------------
# Математика
# ---------------------------------------------------------------------------
func _solve_arm(arm_node: Node3D, fore_node: Node3D, target: Vector3, pole: Vector3) -> void:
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

	var basis := Basis(u.cross(w), -u, -w)
	arm_node.transform = Transform3D(basis, arm_node.position)
	fore_node.rotation = Vector3(theta, 0.0, 0.0)


func _basis_from_forward(fwd: Vector3, up: Vector3) -> Basis:
	var z := -fwd.normalized()
	var x := up.cross(z)
	if x.length() < 0.001:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	var y := z.cross(x)
	return Basis(x, y, z)


# ---------------------------------------------------------------------------
# Мелкие меши
# ---------------------------------------------------------------------------
func _mat(color: Color, rough := 0.8, metal := 0.0,
		emission := Color(0, 0, 0), energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(color)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, radius: float, height: float, pos: Vector3, color: Color,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = _mat(color)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _sphere(parent: Node3D, radius: float, pos: Vector3, color: Color,
		scale := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 14
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = _mat(color)
	mi.position = pos
	mi.scale = scale
	parent.add_child(mi)
	return mi
