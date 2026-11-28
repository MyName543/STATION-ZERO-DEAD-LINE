class_name Anomaly
extends Area3D
## Аномалия на кромке разлома: светящееся ядро в кольцах. Внутри зоны
## здоровье медленно уходит, но в центре лежит артефакт — риск и награда.
## Визуал собран из процедурных мешей, без внешних ассетов.

signal harvested(reward: Dictionary, position: Vector3)
signal player_entered

var reward: Dictionary = {"crystals": 2, "data": 1}
var radius := 4.4
var active := true

var _player: Node3D
var _inside := false
var _damage_accum := 0.0
var _t := 0.0
var _core: MeshInstance3D
var _ring_a: MeshInstance3D
var _ring_b: MeshInstance3D
var _ground_ring: MeshInstance3D
var _light: OmniLight3D
var _artifact: Interactable


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	add_to_group("anomaly")

	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	shape.shape = sphere
	shape.position.y = 1.4
	add_child(shape)

	var glow := _emissive(Color(0.45, 0.26, 0.95, 0.8), Color("#8a5cff"), 4.6)
	_core = MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.55
	core_mesh.height = 1.1
	core_mesh.radial_segments = 20
	core_mesh.rings = 10
	_core.mesh = core_mesh
	_core.material_override = glow
	_core.position.y = 1.55
	add_child(_core)

	var ring_glow := _emissive(Color(0.55, 0.35, 1.0, 0.72), Color("#a07cff"), 3.4)
	_ring_a = _ring(1.15, 1.24, 2.0)
	_ring_a.material_override = ring_glow
	_ring_a.position.y = 1.45
	_ring_a.rotation_degrees = Vector3(24, 0, 0)
	add_child(_ring_a)

	_ring_b = _ring(1.55, 1.64, 1.2)
	_ring_b.material_override = ring_glow
	_ring_b.position.y = 1.6
	_ring_b.rotation_degrees = Vector3(0, 0, 68)
	add_child(_ring_b)

	var floor_glow := _emissive(Color(0.4, 0.22, 0.9, 0.6), Color("#7a4cff"), 2.6)
	_ground_ring = _ring(radius - 0.25, radius - 0.12, 0.25)
	_ground_ring.material_override = floor_glow
	_ground_ring.position.y = 0.05
	add_child(_ground_ring)

	_light = OmniLight3D.new()
	_light.light_color = Color("#8f6cff")
	_light.light_energy = 3.2
	_light.omni_range = 12.0
	_light.omni_attenuation = 1.3
	_light.position.y = 1.8
	add_child(_light)

	_artifact = Interactable.new()
	_artifact.prompt = "Извлечь артефакт"
	_artifact.radius = 2.8
	_artifact.kind = "artifact"
	_artifact.position.y = 1.2
	add_child(_artifact)
	_artifact.handler = func(_p): harvest()

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	set_process(true)


func _ring(inner: float, outer: float, height: float) -> MeshInstance3D:
	var r := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = inner
	torus.outer_radius = outer
	torus.rings = 28
	torus.ring_segments = 10
	r.mesh = torus
	r.scale.y = height
	return r


func _emissive(albedo: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _process(delta: float) -> void:
	_t += delta
	if _ring_a:
		_ring_a.rotation_degrees.y += delta * 34.0
		_ring_a.rotation_degrees.z = 18.0 + sin(_t * 0.8) * 12.0
	if _ring_b:
		_ring_b.rotation_degrees.x += delta * 46.0
		_ring_b.rotation_degrees.y -= delta * 18.0
	if _core and active:
		var pulse := 1.0 + sin(_t * 3.2) * 0.08
		_core.scale = Vector3(pulse, pulse, pulse)
	if _ground_ring:
		_ground_ring.rotation_degrees.y += delta * 8.0
	if not active or not _inside or _player == null or not is_instance_valid(_player):
		return
	_damage_accum += delta
	if _damage_accum >= 0.8:
		_damage_accum = 0.0
		if _player.get("dead") != true and _player.has_method("take_damage"):
			_player.take_damage(4.0)


func _on_body_entered(body: Node3D) -> void:
	if body is PlayerCharacter:
		_player = body
		_inside = true
		player_entered.emit()
		AudioDirector.play_3d("beep", global_position + Vector3(0, 1.5, 0), -15.0, 0.58)


func _on_body_exited(body: Node3D) -> void:
	if body == _player:
		_inside = false
		_damage_accum = 0.0


func harvest() -> void:
	if not active:
		return
	active = false
	_inside = false
	if _artifact:
		_artifact.remove_from_group("interactable")
		_artifact.prompt = ""
		_artifact.queue_free()
	if _light:
		var ltw := create_tween()
		ltw.tween_property(_light, "light_energy", 0.0, 0.7)
	if _core:
		var ctw := create_tween()
		ctw.tween_property(_core, "scale", Vector3(0.02, 0.02, 0.02), 0.45)
		ctw.tween_callback(_core.hide)
	if _ring_a and _ring_b:
		var rtw := create_tween().set_parallel(true)
		rtw.tween_property(_ring_a, "scale", Vector3(0.02, 0.02, 0.02), 0.6)
		rtw.tween_property(_ring_b, "scale", Vector3(0.02, 0.02, 0.02), 0.6)
	harvested.emit(reward, global_position)
