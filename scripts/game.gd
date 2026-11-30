extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player_rig.gd")
const REMOTE_PLAYER_SCRIPT = preload("res://scripts/remote_player.gd")
const AVATAR = preload("res://scripts/avatar_parts.gd")

const GROUND_SIZE := 400.0
const TARGET_REFRESH_RATE := 90.0

# Mirror: a flat rectangle standing on the ground, facing +Z.
const MIRROR_SIZE := Vector2(1.85, 2.25)
const MIRROR_CENTER := Vector3(0.0, 1.2, -5.0)
const MIRROR_VIEWPORT_WIDTH := 512
const MIRROR_MAX_DISTANCE := 16.0
const MIRROR_FAR := 300.0

# Areas kept free of rocks and bushes: spawn, mirror, platforms. [centre(x,z), radius]
const CLEAR_ZONES := [
	[Vector2(0.0, 0.0), 3.0],
	[Vector2(0.0, -3.8), 3.8],
	[Vector2(3.8, -4.0), 3.0],
	[Vector2(-4.0, -7.0), 2.8],
	[Vector2(0.0, 5.0), 2.6],
]

var player: CharacterBody3D
var world_environment: WorldEnvironment
var remote_players: Dictionary = {}

var mirror_viewport: SubViewport
var mirror_camera: Camera3D
var mirror_plane_z := MIRROR_CENTER.z
var mirror_active := false
var mirror_source_camera: Camera3D


func _ready() -> void:
	_start_openxr()
	_setup_lighting()
	_build_forest()
	_spawn_player()
	_create_mirror()
	MultiplayerClient.remote_player_joined.connect(_on_remote_player_joined)
	MultiplayerClient.remote_player_left.connect(_on_remote_player_left)
	MultiplayerClient.remote_pose_received.connect(_on_remote_pose)
	MultiplayerClient.joined_room.connect(_on_joined_room)
	MultiplayerClient.disconnected.connect(_clear_remote_players)
	# Join a public room automatically as soon as the game starts.
	MultiplayerClient.connect_server()


func _start_openxr() -> void:
	var xr_interface := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr_interface == null:
		push_warning("OpenXR interface is unavailable. This build is intended for a Quest headset.")
		return
	if not xr_interface.is_initialized():
		xr_interface.initialize()
	if xr_interface.is_initialized():
		get_viewport().use_xr = true
		_match_physics_to_display(xr_interface)
		print("HAUNTED TAG: OpenXR started.")
	else:
		push_warning("OpenXR did not initialize. This build is intended for a Quest headset.")


# Hand-push locomotion samples the controllers once per physics tick. Running
# physics at the headset's refresh rate keeps every tick paired with a fresh
# tracking sample instead of beating against the display rate.
func _match_physics_to_display(xr_interface: OpenXRInterface) -> void:
	var rates: Array = xr_interface.get_available_display_refresh_rates()
	if rates.has(TARGET_REFRESH_RATE):
		xr_interface.display_refresh_rate = TARGET_REFRESH_RATE
	var rate := xr_interface.display_refresh_rate
	if rate >= 60.0:
		Engine.physics_ticks_per_second = int(round(rate))
	print("HAUNTED TAG: display refresh ", rate, " Hz, physics ", Engine.physics_ticks_per_second, " Hz.")


func _setup_lighting() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.38, 0.80)
	sky_material.sky_horizon_color = Color(0.64, 0.81, 0.96)
	sky_material.ground_horizon_color = Color(0.64, 0.81, 0.96)
	sky_material.ground_bottom_color = Color(0.30, 0.42, 0.30)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32

	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.70, 0.80, 0.95)
	environment.ambient_light_energy = 0.75
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.64, 0.81, 0.96)
	environment.fog_density = 0.0025
	environment.fog_sky_affect = 0.1
	world.environment = environment
	world_environment = world
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	# One cascade over the play area is the cheapest shadow setup for Quest.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)


# --- Forest ---------------------------------------------------------------

func _build_forest() -> void:
	var ground_texture := _make_noise_texture(11, 0.03, 0.55)
	var stone_texture := _make_noise_texture(29, 0.06, 0.6)

	_add_ground(ground_texture)

	# Keep the original low platforms and forest layout.
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.52, 0.55, 0.50)
	stone.albedo_texture = stone_texture
	stone.roughness = 1.0
	stone.uv1_triplanar = true
	stone.uv1_scale = Vector3(0.6, 0.6, 0.6)
	_add_static_box(Vector3(3.0, 0.45, 3.0), Vector3(3.8, 0.25, -4.0), stone)
	_add_static_box(Vector3(2.2, 0.55, 2.2), Vector3(-4.0, 0.30, -7.0), stone)
	_add_static_box(Vector3(2.5, 0.35, 2.5), Vector3(0.0, 0.18, 5.0), stone)

	var rng := RandomNumberGenerator.new()
	rng.seed = 832741
	_build_trees(rng)
	_build_ground_cover(rng)


# Seamless greyscale noise lifted towards white, used as a subtle mottled
# albedo that is tinted by the material colour. Generated once at startup in
# native code (no per-pixel script loop).
func _make_noise_texture(seed_value: int, frequency: float, lift: float) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.frequency = frequency
	var image := noise.get_seamless_image(256, 256)
	image.convert(Image.FORMAT_RGBA8)
	var veil := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	veil.fill(Color(1.0, 1.0, 1.0, lift))
	image.blend_rect(veil, Rect2i(0, 0, 256, 256), Vector2i.ZERO)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _add_ground(texture: Texture2D) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.30, 0.52, 0.20)
	material.albedo_texture = texture
	material.roughness = 1.0
	material.uv1_scale = Vector3(GROUND_SIZE / 5.0, GROUND_SIZE / 5.0, 1.0)

	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = 1
	body.collision_mask = 1
	var visual := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	visual.mesh = plane
	visual.material_override = material
	body.add_child(visual)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(GROUND_SIZE, 1.0, GROUND_SIZE)
	collision.shape = shape
	collision.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(collision)
	add_child(body)


func _add_static_box(size: Vector3, box_position: Vector3, material: Material) -> void:
	var body := StaticBody3D.new()
	body.position = box_position
	body.collision_layer = 1
	body.collision_mask = 1

	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.material_override = material
	body.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


# Every tree of one kind is a single MultiMesh (one draw call for the whole
# group, two surfaces: bark and foliage), so a hundred trees stay cheap on Quest.
func _build_trees(rng: RandomNumberGenerator) -> void:
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.30, 0.20, 0.12)
	bark.roughness = 1.0
	var foliage := StandardMaterial3D.new()
	foliage.albedo_color = Color.WHITE
	foliage.vertex_color_use_as_albedo = true
	foliage.roughness = 1.0

	var pine_mesh := _make_tree_mesh(true, bark, foliage)
	var oak_mesh := _make_tree_mesh(false, bark, foliage)
	var pine_transforms: Array[Transform3D] = []
	var pine_colors: Array[Color] = []
	var oak_transforms: Array[Transform3D] = []
	var oak_colors: Array[Color] = []

	var trunks := StaticBody3D.new()
	trunks.name = "TreeTrunks"
	trunks.collision_layer = 1
	trunks.collision_mask = 1
	add_child(trunks)

	# 64 nearby trees keep the original layout; a second ring adds depth.
	for i in range(64 + 70):
		var near := i < 64
		var angle := rng.randf_range(0.0, TAU)
		var radius := rng.randf_range(8.0, 31.0) if near else rng.randf_range(36.0, 75.0)
		var tree_scale := rng.randf_range(0.82, 1.3)
		var is_pine := rng.randf() < 0.7
		var tree_position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		var tree_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * tree_scale)
		var tree_transform := Transform3D(tree_basis, tree_position)
		var tint := rng.randf_range(0.8, 1.15)
		if is_pine:
			pine_transforms.append(tree_transform)
			pine_colors.append(Color(0.07 * tint, 0.27 * tint, 0.12 * tint))
		else:
			oak_transforms.append(tree_transform)
			oak_colors.append(Color(0.17 * tint, 0.40 * tint, 0.10 * tint))
		if near:
			var trunk_shape := CylinderShape3D.new()
			trunk_shape.radius = 0.28 * tree_scale
			trunk_shape.height = 4.4 * tree_scale
			var trunk_collision := CollisionShape3D.new()
			trunk_collision.shape = trunk_shape
			trunk_collision.position = Vector3(tree_position.x, 2.2 * tree_scale, tree_position.z)
			trunks.add_child(trunk_collision)

	_add_multimesh("Pines", pine_mesh, pine_transforms, pine_colors)
	_add_multimesh("Oaks", oak_mesh, oak_transforms, oak_colors)


func _make_tree_mesh(is_pine: bool, bark: Material, foliage: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.16
	trunk.bottom_radius = 0.28
	trunk.height = 4.4 if is_pine else 3.4
	trunk.radial_segments = 8
	trunk.rings = 1
	var trunk_tool := SurfaceTool.new()
	trunk_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	trunk_tool.append_from(trunk, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, trunk.height * 0.5, 0.0)))
	trunk_tool.commit(mesh)

	var leaf_tool := SurfaceTool.new()
	leaf_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	if is_pine:
		# Four stacked cones: base heights, radii and heights.
		var base_y := [2.1, 3.0, 3.9, 4.8]
		var radii := [1.5, 1.2, 0.9, 0.6]
		var heights := [1.7, 1.6, 1.5, 1.4]
		for i in range(4):
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = radii[i]
			cone.height = heights[i]
			cone.radial_segments = 10
			cone.rings = 1
			cone.cap_top = false
			cone.cap_bottom = true
			leaf_tool.append_from(cone, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, base_y[i] + heights[i] * 0.5, 0.0)))
	else:
		# Two overlapping rounded crowns.
		var crowns := [Vector3(0.0, 3.9, 0.0), Vector3(0.55, 4.5, -0.3)]
		var crown_radii := [1.7, 1.2]
		for i in range(2):
			var crown := SphereMesh.new()
			crown.radius = crown_radii[i]
			crown.height = crown_radii[i] * 1.7
			crown.radial_segments = 10
			crown.rings = 6
			leaf_tool.append_from(crown, 0, Transform3D(Basis.IDENTITY, crowns[i]))
	leaf_tool.commit(mesh)

	mesh.surface_set_material(0, bark)
	mesh.surface_set_material(1, foliage)
	return mesh


func _add_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color]) -> void:
	if transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.instance_count = transforms.size()
	multimesh.mesh = mesh
	for i in range(transforms.size()):
		multimesh.set_instance_transform(i, transforms[i])
		multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	add_child(instance)


# A few rocks and bushes break up the flat ground. Each kind is one draw call.
func _build_ground_cover(rng: RandomNumberGenerator) -> void:
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.5
	rock_mesh.height = 1.0
	rock_mesh.radial_segments = 7
	rock_mesh.rings = 4
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = Color.WHITE
	rock_material.vertex_color_use_as_albedo = true
	rock_material.roughness = 1.0
	rock_mesh.material = rock_material

	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.5
	bush_mesh.height = 0.9
	bush_mesh.radial_segments = 8
	bush_mesh.rings = 5
	var bush_material := StandardMaterial3D.new()
	bush_material.albedo_color = Color.WHITE
	bush_material.vertex_color_use_as_albedo = true
	bush_material.roughness = 1.0
	bush_mesh.material = bush_material

	var rock_transforms: Array[Transform3D] = []
	var rock_colors: Array[Color] = []
	var bush_transforms: Array[Transform3D] = []
	var bush_colors: Array[Color] = []

	var attempts := 0
	while rock_transforms.size() < 36 and attempts < 400:
		attempts += 1
		var spot := _random_ground_spot(rng, 5.0, 38.0)
		if _in_clear_zone(spot):
			continue
		var size := rng.randf_range(0.35, 1.1)
		var rock_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(size, size * 0.6, size * 0.85))
		rock_transforms.append(Transform3D(rock_basis, Vector3(spot.x, size * 0.18, spot.y)))
		var grey := rng.randf_range(0.38, 0.55)
		rock_colors.append(Color(grey, grey * 0.98, grey * 0.94))

	attempts = 0
	while bush_transforms.size() < 48 and attempts < 600:
		attempts += 1
		var spot := _random_ground_spot(rng, 5.0, 45.0)
		if _in_clear_zone(spot):
			continue
		var size := rng.randf_range(0.7, 1.5)
		var bush_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * size)
		bush_transforms.append(Transform3D(bush_basis, Vector3(spot.x, size * 0.22, spot.y)))
		var tint := rng.randf_range(0.8, 1.2)
		bush_colors.append(Color(0.12 * tint, 0.33 * tint, 0.09 * tint))

	_add_multimesh("Rocks", rock_mesh, rock_transforms, rock_colors)
	_add_multimesh("Bushes", bush_mesh, bush_transforms, bush_colors)


func _random_ground_spot(rng: RandomNumberGenerator, min_radius: float, max_radius: float) -> Vector2:
	var angle := rng.randf_range(0.0, TAU)
	var radius := rng.randf_range(min_radius, max_radius)
	return Vector2(cos(angle) * radius, sin(angle) * radius)


func _in_clear_zone(point: Vector2) -> bool:
	for zone in CLEAR_ZONES:
		var center: Vector2 = zone[0]
		var zone_radius: float = zone[1]
		if point.distance_to(center) < zone_radius:
			return true
	return false


# --- Mirror ---------------------------------------------------------------
#
# A real planar mirror. A camera sits at the viewer's eye reflected through the
# mirror plane and looks straight along +Z, and its frustum is skewed
# (off-axis) so it passes exactly through the glass. That gives correct
# parallax, scale and orientation from any standing position, and it renders
# the real avatar nodes (head on LAYER_LOCAL_HEAD, hands on LAYER_WORLD), so
# there are no duplicate avatars to keep in sync. The mirror and frame are on
# LAYER_MIRROR, which the mirror camera does not render, so there is never a
# mirror inside the reflection.

func _create_mirror() -> void:
	var aspect := MIRROR_SIZE.x / MIRROR_SIZE.y
	mirror_viewport = SubViewport.new()
	mirror_viewport.name = "MirrorViewport"
	mirror_viewport.size = Vector2i(MIRROR_VIEWPORT_WIDTH, int(round(float(MIRROR_VIEWPORT_WIDTH) / aspect)))
	mirror_viewport.own_world_3d = false
	mirror_viewport.gui_disable_input = true
	mirror_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(mirror_viewport)

	mirror_camera = Camera3D.new()
	mirror_camera.name = "MirrorCamera"
	mirror_camera.cull_mask = AVATAR.LAYER_WORLD | AVATAR.LAYER_LOCAL_HEAD
	mirror_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	mirror_camera.current = true
	mirror_viewport.add_child(mirror_camera)

	var frame_material := StandardMaterial3D.new()
	frame_material.albedo_color = Color(0.035, 0.045, 0.065)
	frame_material.roughness = 0.9
	var frame := MeshInstance3D.new()
	frame.name = "MirrorFrame"
	var frame_mesh := BoxMesh.new()
	frame_mesh.size = Vector3(MIRROR_SIZE.x + 0.2, MIRROR_SIZE.y + 0.2, 0.12)
	frame.mesh = frame_mesh
	frame.material_override = frame_material
	frame.position = Vector3(MIRROR_CENTER.x, MIRROR_CENTER.y, mirror_plane_z - 0.08)
	frame.layers = AVATAR.LAYER_MIRROR
	add_child(frame)

	var glass_material := StandardMaterial3D.new()
	glass_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass_material.albedo_texture = mirror_viewport.get_texture()
	glass_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	# The reflected camera looks along +Z, so its image is left/right reversed
	# relative to the glass. Flip U so the reflection reads correctly.
	glass_material.uv1_scale = Vector3(-1.0, 1.0, 1.0)
	glass_material.uv1_offset = Vector3(1.0, 0.0, 0.0)
	var surface := MeshInstance3D.new()
	surface.name = "MirrorSurface"
	var quad := QuadMesh.new()
	quad.size = MIRROR_SIZE
	surface.mesh = quad
	surface.material_override = glass_material
	surface.position = MIRROR_CENTER
	surface.layers = AVATAR.LAYER_MIRROR
	add_child(surface)


func _process(_delta: float) -> void:
	_update_mirror()


func _update_mirror() -> void:
	if not is_instance_valid(mirror_camera) or not is_instance_valid(player):
		return
	if not is_instance_valid(mirror_source_camera):
		mirror_source_camera = player.get_node_or_null("XROrigin3D/Head") as Camera3D
		if mirror_source_camera == null:
			return

	var eye := mirror_source_camera.global_position
	var distance := eye.z - mirror_plane_z
	var to_glass := Vector3(MIRROR_CENTER.x - eye.x, MIRROR_CENTER.y - eye.y, mirror_plane_z - eye.z)
	var facing := -mirror_source_camera.global_basis.z
	# Only render the mirror while the viewer is in front of it and looking
	# roughly toward it; a second render pass is not free on a headset.
	var should_render := distance > 0.1 and distance < MIRROR_MAX_DISTANCE and to_glass.normalized().dot(facing) > 0.1
	if should_render != mirror_active:
		mirror_active = should_render
		mirror_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if mirror_active else SubViewport.UPDATE_DISABLED
	if not mirror_active:
		return

	var camera_position := Vector3(eye.x, eye.y, 2.0 * mirror_plane_z - eye.z)
	mirror_camera.global_transform = Transform3D(Basis.looking_at(Vector3.BACK, Vector3.UP), camera_position)
	# Off-axis frustum through the glass. Frustum numbers are defined at the
	# near plane, so scale the glass size and the eye's offset from the glass
	# centre by near / distance. The camera's right vector is world -X.
	var near_plane := maxf(distance - 0.02, 0.05)
	var scale_to_near := near_plane / distance
	var frustum_offset := Vector2(eye.x - MIRROR_CENTER.x, MIRROR_CENTER.y - eye.y) * scale_to_near
	mirror_camera.set_frustum(MIRROR_SIZE.y * scale_to_near, frustum_offset, near_plane, MIRROR_FAR)


# --- Player ---------------------------------------------------------------

func _spawn_player() -> void:
	player = CharacterBody3D.new()
	player.name = "PlayerRig"
	player.set_script(PLAYER_SCRIPT)
	add_child(player)
	player.add_to_group("player")
	player.global_position = Vector3.ZERO


# --- Remote players -------------------------------------------------------

func _get_or_create_remote(player_id: String, player_name: String) -> Node3D:
	if remote_players.has(player_id):
		return remote_players[player_id] as Node3D
	var remote = REMOTE_PLAYER_SCRIPT.new()
	remote.name = "Remote_" + player_id
	add_child(remote)
	remote.set_player_name(player_name)
	remote_players[player_id] = remote
	return remote as Node3D


func _clear_remote_players() -> void:
	for remote in remote_players.values():
		if is_instance_valid(remote):
			(remote as Node).queue_free()
	remote_players.clear()


func _on_joined_room(data: Dictionary) -> void:
	# Joining (or switching) a room replaces the whole roster, so nobody from a
	# previous room is left behind and nobody is ever spawned twice.
	_clear_remote_players()
	var roster: Array = data.get("players", [])
	for entry in roster:
		if entry is Dictionary:
			var other_id := str(entry.get("id", ""))
			if other_id != "" and other_id != MultiplayerClient.player_id:
				_get_or_create_remote(other_id, str(entry.get("name", "Player")))


func _on_remote_player_joined(player_id: String, player_name: String) -> void:
	if player_id == MultiplayerClient.player_id:
		return
	_get_or_create_remote(player_id, player_name)


func _on_remote_player_left(player_id: String) -> void:
	if remote_players.has(player_id):
		var remote := remote_players[player_id] as Node
		if is_instance_valid(remote):
			remote.queue_free()
		remote_players.erase(player_id)


func _on_remote_pose(player_id: String, player_name: String, pose: Dictionary) -> void:
	if player_id == MultiplayerClient.player_id:
		return
	var remote = _get_or_create_remote(player_id, player_name)
	remote.set_player_name(player_name)
	if pose.get("has_full", false):
		remote.apply_snapshot(pose["head_position"], pose["head_rotation"], pose["left_hand"], pose["right_hand"])
	else:
		# Older server that only relays the body position.
		remote.apply_position_only(pose["position"])
