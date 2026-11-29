extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player_rig.gd")

var player: CharacterBody3D
var world_environment: WorldEnvironment
var remote_players: Dictionary = {}


func _ready() -> void:
	_start_openxr()
	_setup_lighting()
	_build_forest()
	_spawn_player()
	_spawn_computer()
	MultiplayerClient.remote_player_joined.connect(_on_remote_player_joined)
	MultiplayerClient.remote_player_left.connect(_on_remote_player_left)
	MultiplayerClient.remote_pose_received.connect(_on_remote_pose)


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
	environment.background_color = Color(0.28, 0.62, 0.96)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.82, 0.96)
	environment.ambient_light_energy = 0.85
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.48, 0.70, 0.91)
	environment.fog_density = 0.004
	world.environment = environment
	world_environment = world
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	add_child(sun)


func _build_forest() -> void:
	_add_static_box(
		Vector3(100.0, 1.0, 100.0),
		Vector3(0.0, -0.5, 0.0),
		Color(0.035, 0.075, 0.045)
	)

	# Keep the original low platforms and forest layout.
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
	player.global_position = Vector3.ZERO


func _spawn_computer() -> void:
	var computer := Node3D.new()
	computer.name = "ServerComputer"
	computer.set_script(load("res://scripts/computer_station.gd"))
	add_child(computer)


func _on_remote_player_joined(player_id: String, player_name: String) -> void:
	if remote_players.has(player_id):
		return
	var avatar := Node3D.new()
	avatar.name = "Remote_" + player_id
	var head_mesh := MeshInstance3D.new()
	var head_sphere := SphereMesh.new()
	head_sphere.radius = 0.19
	head_sphere.height = 0.38
	head_mesh.mesh = head_sphere
	var mat := _material(Color(0.12, 0.55, 1.0))
	head_mesh.material_override = mat
	avatar.add_child(head_mesh)
	var label := Label3D.new()
	label.text = player_name
	label.position = Vector3(0, 0.35, 0)
	label.font_size = 28
	label.pixel_size = 0.002
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	avatar.add_child(label)
	for side in [-1.0, 1.0]:
		var hand := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.085
		sphere.height = 0.17
		hand.mesh = sphere
		hand.position = Vector3(side * 0.35, -0.25, -0.15)
		hand.material_override = mat
		avatar.add_child(hand)
	add_child(avatar)
	remote_players[player_id] = avatar


func _on_remote_player_left(player_id: String) -> void:
	if remote_players.has(player_id):
		(remote_players[player_id] as Node).queue_free()
		remote_players.erase(player_id)


func _on_remote_pose(player_id: String, _player_name: String, position: Vector3) -> void:
	if not remote_players.has(player_id):
		_on_remote_player_joined(player_id, _player_name)
	(remote_players[player_id] as Node3D).global_position = position
