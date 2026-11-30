extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player_rig.gd")

var player: CharacterBody3D
var world_environment: WorldEnvironment
var remote_players: Dictionary = {}
var mirror_viewport: SubViewport
var mirror_camera: Camera3D
var mirror_plane_z := -5.0
var mirror_player_head: MeshInstance3D
var mirror_player_hands: Array[MeshInstance3D] = []


func _ready() -> void:
	_start_openxr()
	_setup_lighting()
	_build_forest()
	_spawn_player()
	_create_mirror()
	MultiplayerClient.remote_player_joined.connect(_on_remote_player_joined)
	MultiplayerClient.remote_player_left.connect(_on_remote_player_left)
	MultiplayerClient.remote_pose_received.connect(_on_remote_pose)
	# Join a public room automatically as soon as the game starts.
	MultiplayerClient.connect_server()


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


func _create_mirror() -> void:
	# A small live render-to-texture mirror. The mirror itself is on render
	# layer 2, while the mirror camera only sees layer 1, preventing recursion.
	mirror_viewport = SubViewport.new()
	mirror_viewport.name = "MirrorViewport"
	mirror_viewport.size = Vector2i(512, 512)
	mirror_viewport.disable_3d = false
	mirror_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	mirror_viewport.own_world_3d = false
	add_child(mirror_viewport)

	mirror_camera = Camera3D.new()
	mirror_camera.name = "MirrorCamera"
	mirror_camera.current = true
	mirror_camera.cull_mask = 5
	mirror_camera.fov = 70.0
	mirror_viewport.add_child(mirror_camera)

	var frame_material := _material(Color(0.035, 0.045, 0.065))
	var frame := MeshInstance3D.new()
	frame.name = "MirrorFrame"
	var frame_mesh := BoxMesh.new()
	frame_mesh.size = Vector3(2.05, 2.45, 0.12)
	frame.mesh = frame_mesh
	frame.material_override = frame_material
	frame.position = Vector3(0.0, 1.55, mirror_plane_z - 0.08)
	frame.layers = 2
	add_child(frame)

	var surface := MeshInstance3D.new()
	surface.name = "MirrorSurface"
	var quad := QuadMesh.new()
	quad.size = Vector2(1.85, 2.25)
	surface.mesh = quad
	var mirror_material := StandardMaterial3D.new()
	mirror_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mirror_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mirror_material.albedo_texture = mirror_viewport.get_texture()
	mirror_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	surface.material_override = mirror_material
	surface.position = Vector3(0.0, 1.55, mirror_plane_z)
	surface.layers = 2
	add_child(surface)

	# Keep the virtual camera reflected across the mirror plane and reflect
	# its forward vector, so the player's own full avatar appears in the glass.
	_create_mirror_avatar()
	_update_mirror_camera()


func _create_mirror_avatar() -> void:
	# These mirror-only copies are rendered on layer 3. The mirror camera sees
	# world geometry (layer 1) plus these copies, but not the mirror itself (layer 2).
	var avatar_material := _material(Color(0.025, 0.12, 0.95))
	mirror_player_head = MeshInstance3D.new()
	mirror_player_head.name = "MirrorPlayerHead"
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.19
	head_mesh.height = 0.38
	mirror_player_head.mesh = head_mesh
	mirror_player_head.material_override = avatar_material
	mirror_player_head.layers = 4
	add_child(mirror_player_head)

	for i in range(2):
		var hand := MeshInstance3D.new()
		var hand_mesh := SphereMesh.new()
		hand_mesh.radius = 0.105
		hand_mesh.height = 0.21
		hand.mesh = hand_mesh
		hand.material_override = avatar_material
		hand.layers = 4
		add_child(hand)
		mirror_player_hands.append(hand)


func _process(_delta: float) -> void:
	_update_mirror_camera()
	_update_mirror_avatar()


func _update_mirror_avatar() -> void:
	if not is_instance_valid(player) or not is_instance_valid(mirror_player_head):
		return
	var source_camera := player.get_node_or_null("XROrigin3D/Head") as Camera3D
	if source_camera == null:
		return
	var source_forward := -source_camera.global_basis.z
	var reflected_forward := Vector3(source_forward.x, source_forward.y, -source_forward.z).normalized()
	var head_position := source_camera.global_position
	var reflected_head := Vector3(head_position.x, head_position.y, 2.0 * mirror_plane_z - head_position.z)
	# The headset camera is at eye level; offset the mirror-only head sphere
	# slightly forward so the reflection shows the round head rather than looking from inside it.
	mirror_player_head.global_position = reflected_head + reflected_forward * 0.23
	var controller_paths := ["XROrigin3D/LeftBallHand", "XROrigin3D/RightBallHand"]
	for i in range(mini(controller_paths.size(), mirror_player_hands.size())):
		var controller := player.get_node_or_null(controller_paths[i]) as Node3D
		if controller != null:
			var hand_position := controller.global_position
			mirror_player_hands[i].global_position = Vector3(hand_position.x, hand_position.y, 2.0 * mirror_plane_z - hand_position.z)


func _update_mirror_camera() -> void:
	if not is_instance_valid(mirror_camera) or not is_instance_valid(player):
		return
	var source_camera: Camera3D = player.get_node_or_null("XROrigin3D/Head") as Camera3D
	if source_camera == null:
		return
	var source_position := source_camera.global_position
	var reflected_position := Vector3(
		source_position.x,
		source_position.y,
		2.0 * mirror_plane_z - source_position.z
	)
	var source_forward := -source_camera.global_basis.z
	var reflected_forward := Vector3(source_forward.x, source_forward.y, -source_forward.z).normalized()
	if reflected_forward.length_squared() < 0.001:
		reflected_forward = Vector3.FORWARD
	mirror_camera.global_position = reflected_position
	mirror_camera.look_at(reflected_position + reflected_forward, Vector3.UP)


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


func _on_remote_player_joined(player_id: String, player_name: String) -> void:
	if remote_players.has(player_id):
		return
	# Match the simple local avatar: a round head and two ball hands only.
	var avatar := Node3D.new()
	avatar.name = "Remote_" + player_id
	var avatar_material := _material(Color(0.025, 0.12, 0.95))

	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.19
	head_mesh.height = 0.38
	head.mesh = head_mesh
	head.material_override = avatar_material
	head.position.y = 1.62
	avatar.add_child(head)

	for side in [-1.0, 1.0]:
		var hand := MeshInstance3D.new()
		hand.name = "RemoteBallHand"
		var hand_mesh := SphereMesh.new()
		hand_mesh.radius = 0.105
		hand_mesh.height = 0.21
		hand.mesh = hand_mesh
		hand.material_override = avatar_material
		hand.position = Vector3(side * 0.48, 1.05, -0.22)
		avatar.add_child(hand)

	var label := Label3D.new()
	label.text = player_name
	label.position = Vector3(0.0, 1.98, 0.0)
	label.font_size = 28
	label.pixel_size = 0.002
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	avatar.add_child(label)
	add_child(avatar)
	remote_players[player_id] = avatar


func _on_remote_player_left(player_id: String) -> void:
	if remote_players.has(player_id):
		(remote_players[player_id] as Node).queue_free()
		remote_players.erase(player_id)


func _on_remote_pose(player_id: String, player_name: String, position: Vector3) -> void:
	if not remote_players.has(player_id):
		_on_remote_player_joined(player_id, player_name)
	(remote_players[player_id] as Node3D).global_position = position
