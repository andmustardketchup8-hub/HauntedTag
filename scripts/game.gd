extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player_rig.gd")
const MONSTER_SCRIPT = preload("res://scripts/monster.gd")

var player: CharacterBody3D
var monster: CharacterBody3D
var respawn_point := Vector3(0.0, 0.0, 0.0)
var monster_start := Vector3(0.0, 0.0, -16.0)
var caught_cooldown := 0.0
var jumpscare_active := false


func _ready() -> void:
	_start_openxr()
	_setup_lighting()
	_build_forest()
	_spawn_player()
	_spawn_monster()


func _process(delta: float) -> void:
	if caught_cooldown > 0.0:
		caught_cooldown -= delta
		return
	if jumpscare_active:
		return
	if is_instance_valid(player) and is_instance_valid(monster):
		var distance := Vector2(
			player.global_position.x - monster.global_position.x,
			player.global_position.z - monster.global_position.z
		).length()
		if distance < 1.35:
			_begin_jumpscare()


func _begin_jumpscare() -> void:
	if jumpscare_active or not is_instance_valid(player) or not is_instance_valid(monster):
		return
	jumpscare_active = true
	player.velocity = Vector3.ZERO
	player.set_physics_process(false)

	# A brief, stylized monster-face pop directly in front of the headset camera.
	var scare := Node3D.new()
	scare.name = "JumpscareFace"
	player.head.add_child(scare)
	scare.position = Vector3(0.0, 0.0, -1.25)
	scare.scale = Vector3.ONE * 0.08

	var face := MeshInstance3D.new()
	var face_mesh := SphereMesh.new()
	face_mesh.radius = 0.30
	face_mesh.height = 0.60
	face.mesh = face_mesh
	var face_material := StandardMaterial3D.new()
	face_material.albedo_color = Color(0.008, 0.012, 0.016)
	face_material.roughness = 0.95
	face.material_override = face_material
	scare.add_child(face)

	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = Color(1.0, 0.08, 0.025)
	eye_material.emission_enabled = true
	eye_material.emission = Color(1.0, 0.025, 0.005)
	eye_material.emission_energy_multiplier = 3.0
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var eye_mesh := SphereMesh.new()
		eye_mesh.radius = 0.055
		eye_mesh.height = 0.11
		eye.mesh = eye_mesh
		eye.material_override = eye_material
		eye.position = Vector3(0.12 * side, 0.08, -0.265)
		scare.add_child(eye)

	var scare_tween := create_tween().set_parallel(true)
	scare_tween.tween_property(scare, "position", Vector3(0.0, 0.0, -0.38), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	scare_tween.tween_property(scare, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(0.85).timeout

	if is_instance_valid(scare):
		scare.queue_free()
	_respawn_player()
	player.set_physics_process(true)
	jumpscare_active = false


func _start_openxr() -> void:
	var xr_interface := XRServer.find_interface("OpenXR")
	if xr_interface == null:
		push_warning("OpenXR interface is unavailable. This build is intended for a Quest headset.")
		return
	if not xr_interface.is_initialized():
		xr_interface.initialize()
	if xr_interface.is_initialized():
		get_viewport().use_xr = true
		print("HAUNTED TAG: OpenXR started.")
	else:
		push_warning("OpenXR did not initialize. This build is intended for a Quest headset.")


func _setup_lighting() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.006, 0.010, 0.020)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.24, 0.29, 0.38)
	environment.ambient_light_energy = 0.38
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.045, 0.065, 0.085)
	environment.fog_density = 0.012
	world.environment = environment
	add_child(world)

	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	moon.light_color = Color(0.55, 0.65, 0.82)
	moon.light_energy = 0.28
	moon.shadow_enabled = true
	add_child(moon)


func _build_forest() -> void:
	_add_static_box(
		Vector3(100.0, 1.0, 100.0),
		Vector3(0.0, -0.5, 0.0),
		Color(0.035, 0.075, 0.045)
	)

	# Low platforms give the player a few routes through the clearing.
	_add_static_box(Vector3(3.0, 0.45, 3.0), Vector3(3.8, 0.25, -4.0), Color(0.12, 0.16, 0.13))
	_add_static_box(Vector3(2.2, 0.55, 2.2), Vector3(-4.0, 0.30, -7.0), Color(0.10, 0.14, 0.12))
	_add_static_box(Vector3(2.5, 0.35, 2.5), Vector3(0.0, 0.18, 5.0), Color(0.13, 0.17, 0.13))

	var rng := RandomNumberGenerator.new()
	rng.seed = 832741
	for i in range(64):
		var angle := rng.randf_range(0.0, TAU)
		var radius := rng.randf_range(8.0, 31.0)
		var tree_position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		_add_tree(tree_position, rng.randf_range(0.82, 1.3), rng)


func _add_static_box(size: Vector3, position: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = position
	body.collision_layer = 1
	body.collision_mask = 1

	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.material_override = _material(color)
	body.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


func _add_tree(tree_position: Vector3, tree_scale: float, rng: RandomNumberGenerator) -> void:
	var tree := Node3D.new()
	tree.position = tree_position
	tree.scale = Vector3.ONE * tree_scale
	add_child(tree)

	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.18
	trunk_mesh.bottom_radius = 0.30
	trunk_mesh.height = 4.4
	trunk.mesh = trunk_mesh
	trunk.position.y = 2.2
	trunk.material_override = _material(Color(0.055, 0.038, 0.030))
	tree.add_child(trunk)

	var canopy_mat := _material(Color(
		rng.randf_range(0.018, 0.035),
		rng.randf_range(0.075, 0.13),
		rng.randf_range(0.045, 0.075)
	))
	for layer in range(3):
		var canopy := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 1.55 - float(layer) * 0.18
		sphere.height = sphere.radius * 2.0
		canopy.mesh = sphere
		canopy.material_override = canopy_mat
		canopy.position = Vector3(
			rng.randf_range(-0.18, 0.18),
			3.5 + float(layer) * 0.95,
			rng.randf_range(-0.18, 0.18)
		)
		tree.add_child(canopy)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	return material


func _spawn_player() -> void:
	player = CharacterBody3D.new()
	player.name = "PlayerRig"
	player.set_script(PLAYER_SCRIPT)
	add_child(player)
	player.add_to_group("player")
	player.global_position = respawn_point


func _spawn_monster() -> void:
	monster = CharacterBody3D.new()
	monster.name = "ForestMonster"
	monster.set_script(MONSTER_SCRIPT)
	add_child(monster)
	monster.global_position = monster_start
	monster.target = player
	monster.set_physics_process(true)
	print("HAUNTED TAG: Monster chase target assigned: ", player.name)


func _respawn_player() -> void:
	caught_cooldown = 1.5
	player.global_position = respawn_point
	player.velocity = Vector3.ZERO
	monster.global_position = monster_start
	monster.velocity = Vector3.ZERO
