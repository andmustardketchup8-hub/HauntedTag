extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player_rig.gd")
const MONSTER_SCRIPT = preload("res://scripts/monster.gd")
const DUMMY_SCRIPT = preload("res://scripts/player_dummy.gd")

var player: CharacterBody3D
var monster: CharacterBody3D
var npc_player: Node3D
var monster_mode := false
var respawn_point := Vector3(0.0, 0.0, 0.0)
var monster_start := Vector3(0.0, 0.0, -16.0)
var caught_cooldown := 0.0
var jumpscare_active := false
var world_environment: WorldEnvironment
var control_panel: Node3D
var blue_sky_enabled := false
var player_placement_mode := false
var placement_controller: XRController3D
var placement_line: MeshInstance3D
var placement_mesh: ImmediateMesh
var placement_hit := Vector3.ZERO
var npc_spawn_position := Vector3.ZERO
var placement_has_hit := false
var left_trigger_was_down := false
var right_trigger_was_down := false
var left_grip_was_down := false
var right_grip_was_down := false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not is_instance_valid(player) or not player.desktop_mode:
			return
		var camera := player.head as Camera3D
		if camera == null:
			return
		var ray_origin := camera.project_ray_origin(event.position)
		var ray_end := ray_origin + camera.project_ray_normal(event.position) * 12.0
		var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
		query.collision_mask = 4
		query.collide_with_areas = true
		query.collide_with_bodies = false
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var hit_area := hit.collider as Area3D
			if is_instance_valid(hit_area) and hit_area.has_meta("action"):
				_activate_control_action(String(hit_area.get_meta("action")))


func _ready() -> void:
	_start_openxr()
	_setup_lighting()
	_build_forest()
	_spawn_player()
	_create_control_panel()


func _process(delta: float) -> void:
	if caught_cooldown > 0.0:
		caught_cooldown -= delta
	_update_placement_line()
	_poll_controller_triggers()
	_poll_npc_head_grab()
	# Monster Mode is a manual head-grab mode. Do not auto-tag or teleport
	# the NPC just because the monster walks close to it.


func _tag_npc_player() -> void:
	if caught_cooldown > 0.0 or not is_instance_valid(npc_player):
		return
	caught_cooldown = 2.0
	npc_player.global_position = npc_spawn_position
	print("HAUNTED TAG: NPC tagged. Respawning player model.")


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
	world_environment = world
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
	if is_instance_valid(monster):
		return
	monster = CharacterBody3D.new()
	monster.name = "ForestMonster"
	monster.set_script(MONSTER_SCRIPT)
	add_child(monster)
	monster.global_position = monster_start
	monster.target = player
	monster.set_physics_process(true)
	print("HAUNTED TAG: Monster chase target assigned: ", player.name)


func _remove_monster() -> void:
	if is_instance_valid(monster):
		monster.queue_free()
	monster = null
	print("HAUNTED TAG: Monster removed.")


func _create_control_panel() -> void:
	# Fixed map kiosk: players walk over to it instead of having UI in their face.
	control_panel = Node3D.new()
	control_panel.name = "ForestControlKiosk"
	control_panel.position = Vector3(0.0, 1.25, -5.0)
	add_child(control_panel)

	var post := MeshInstance3D.new()
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.12
	post_mesh.bottom_radius = 0.18
	post_mesh.height = 1.0
	post.mesh = post_mesh
	post.position.y = -0.62
	post.material_override = _material(Color(0.10, 0.13, 0.17))
	control_panel.add_child(post)

	_add_control_button("Spawn Player", Vector3(-1.15, 0.0, 0.0), Color(0.12, 0.75, 0.24), "spawn_player")
	_add_control_button("Remove Player", Vector3(-0.69, 0.0, 0.0), Color(0.85, 0.18, 0.16), "remove_player")
	_add_control_button("Monster Mode", Vector3(-0.23, 0.0, 0.0), Color(0.55, 0.08, 0.10), "monster_mode")
	_add_control_button("Spawn Monster", Vector3(0.23, 0.0, 0.0), Color(0.65, 0.08, 0.08), "spawn_monster")
	_add_control_button("Remove Monster", Vector3(0.69, 0.0, 0.0), Color(0.25, 0.06, 0.06), "remove_monster")
	_add_control_button("Blue Sky", Vector3(1.15, 0.0, 0.0), Color(0.12, 0.48, 1.0), "sky")

	_setup_placement_line()


func _add_control_button(label_text: String, button_position: Vector3, button_color: Color, action: String) -> void:
	var button := Node3D.new()
	button.name = action.capitalize() + "Button"
	button.position = button_position
	button.set_meta("action", action)
	control_panel.add_child(button)

	# A physics hit target lets desktop players click the kiosk buttons.
	var click_area := Area3D.new()
	click_area.name = "ClickTarget"
	click_area.collision_layer = 4
	click_area.collision_mask = 0
	click_area.set_meta("action", action)
	var click_shape := CollisionShape3D.new()
	var click_sphere := SphereShape3D.new()
	click_sphere.radius = 0.24
	click_shape.shape = click_sphere
	click_area.add_child(click_shape)
	button.add_child(click_area)

	var visual := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	visual.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = button_color
	material.emission_enabled = true
	material.emission = button_color
	material.emission_energy_multiplier = 0.55
	visual.material_override = material
	button.add_child(visual)

	var label := Label3D.new()
	label.text = label_text
	label.font_size = 25
	label.outline_size = 7
	label.pixel_size = 0.0028
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0.0, 0.28, 0.0)
	button.add_child(label)


func _controller_trigger_down(controller: XRController3D) -> bool:
	if not is_instance_valid(controller):
		return false
	# Quest/OpenXR exposes the index trigger as trigger_click. The trigger
	# alias is also checked for runtimes that expose the analog action name.
	return controller.is_button_pressed("trigger_click") or controller.is_button_pressed("trigger")


func _poll_controller_triggers() -> void:
	if not is_instance_valid(player):
		return
	var left_down := _controller_trigger_down(player.left_controller)
	var right_down := _controller_trigger_down(player.right_controller)

	# Process only the press edge, so holding the trigger cannot repeatedly
	# activate a kiosk button or place multiple player models.
	if left_down and not left_trigger_was_down:
		_on_controller_trigger(player.left_controller)
	if right_down and not right_trigger_was_down:
		_on_controller_trigger(player.right_controller)

	left_trigger_was_down = left_down
	right_trigger_was_down = right_down


func _on_controller_trigger(controller: XRController3D) -> void:
	if not is_instance_valid(controller):
		return
	if is_instance_valid(control_panel):
		for button in control_panel.get_children():
			if button.has_meta("action") and controller.global_position.distance_to(button.global_position) <= 1.15:
				_activate_control_action(String(button.get_meta("action", "")))
				return
	if player_placement_mode and controller == placement_controller:
		_place_player_model()


func _activate_control_action(action: String) -> void:
	match action:
		"spawn_player":
			_spawn_player_model()
		"remove_player":
			_remove_player_model()
		"monster_mode":
			_toggle_monster_mode()
		"spawn_monster":
			_spawn_monster()
		"remove_monster":
			_remove_monster()
		"sky":
			_toggle_blue_sky()


func _setup_placement_line() -> void:
	if not is_instance_valid(player) or not is_instance_valid(player.right_controller):
		return
	placement_controller = player.right_controller
	placement_mesh = ImmediateMesh.new()
	placement_line = MeshInstance3D.new()
	placement_line.name = "PlayerPlacementAimLine"
	placement_line.mesh = placement_mesh
	var line_material := StandardMaterial3D.new()
	line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_material.albedo_color = Color(0.15, 0.9, 1.0)
	line_material.emission_enabled = true
	line_material.emission = Color(0.1, 0.8, 1.0)
	line_material.emission_energy_multiplier = 1.5
	placement_line.material_override = line_material
	placement_controller.add_child(placement_line)
	placement_line.visible = false


func _update_placement_line() -> void:
	if not player_placement_mode or not is_instance_valid(placement_controller) or not is_instance_valid(placement_line):
		if is_instance_valid(placement_line):
			placement_line.visible = false
		return
	var ray_start := placement_controller.global_position
	var ray_end := ray_start + (-placement_controller.global_basis.z * 30.0)
	var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, 1)
	query.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target := ray_end
	placement_has_hit = not hit.is_empty()
	if placement_has_hit:
		target = hit.position
	placement_hit = target
	var local_end := placement_controller.to_local(target)
	placement_mesh.clear_surfaces()
	placement_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	placement_mesh.surface_add_vertex(Vector3.ZERO)
	placement_mesh.surface_add_vertex(local_end)
	placement_mesh.surface_end()
	placement_line.visible = true


func _controller_grip_down(controller: XRController3D) -> bool:
	if not is_instance_valid(controller):
		return false
	return controller.is_button_pressed("grip_click") or controller.is_button_pressed("grip")


func _poll_npc_head_grab() -> void:
	if not monster_mode or not is_instance_valid(player):
		left_grip_was_down = _controller_grip_down(player.left_controller) if is_instance_valid(player) else false
		right_grip_was_down = _controller_grip_down(player.right_controller) if is_instance_valid(player) else false
		return
	if not is_instance_valid(npc_player) or not npc_player.has_method("detach_head"):
		return
	var left_down := _controller_grip_down(player.left_controller)
	var right_down := _controller_grip_down(player.right_controller)
	if left_down and not left_grip_was_down:
		_try_grab_npc_head(player.left_controller)
	if right_down and not right_grip_was_down:
		_try_grab_npc_head(player.right_controller)
	left_grip_was_down = left_down
	right_grip_was_down = right_down


func _try_grab_npc_head(controller: XRController3D) -> void:
	if not is_instance_valid(controller):
		return
	var head := npc_player.get("head_mesh") as MeshInstance3D
	if not is_instance_valid(head):
		return
	if controller.global_position.distance_to(head.global_position) <= 0.42:
		npc_player.call("detach_head")


func _place_player_model() -> void:
	if not player_placement_mode or not placement_has_hit:
		return
	if is_instance_valid(npc_player):
		npc_player.queue_free()
	npc_player = CharacterBody3D.new()
	npc_player.name = "StationaryPlayerModel"
	npc_player.set_script(DUMMY_SCRIPT)
	add_child(npc_player)
	npc_spawn_position = placement_hit
	npc_player.global_position = npc_spawn_position
	player_placement_mode = false
	placement_has_hit = false
	if is_instance_valid(placement_line):
		placement_line.visible = false
	print("HAUNTED TAG: Stationary player placed at ", npc_spawn_position)


func _spawn_player_model() -> void:
	if not is_instance_valid(player):
		return
	player_placement_mode = true
	placement_controller = player.right_controller
	placement_has_hit = false
	if is_instance_valid(placement_line):
		placement_line.visible = true
	print("HAUNTED TAG: Aim the blue line at the ground, then press the right trigger to place the stationary NPC.")


func _remove_player_model() -> void:
	if is_instance_valid(npc_player):
		npc_player.queue_free()
	npc_player = null


func _toggle_monster_mode() -> void:
	monster_mode = not monster_mode
	if is_instance_valid(player) and player.has_method("set_monster_mode"):
		player.set_monster_mode(monster_mode)
	print("HAUNTED TAG: Monster mode ", "ON - grab the NPC head with grip" if monster_mode else "OFF")


func _toggle_blue_sky() -> void:
	if not is_instance_valid(world_environment) or world_environment.environment == null:
		return
	blue_sky_enabled = not blue_sky_enabled
	var environment := world_environment.environment
	if blue_sky_enabled:
		environment.background_color = Color(0.22, 0.58, 1.0)
		environment.fog_light_color = Color(0.38, 0.68, 0.95)
		environment.ambient_light_color = Color(0.55, 0.68, 0.88)
	else:
		environment.background_color = Color(0.006, 0.010, 0.020)
		environment.fog_light_color = Color(0.045, 0.065, 0.085)
		environment.ambient_light_color = Color(0.24, 0.29, 0.38)


func _respawn_player() -> void:
	caught_cooldown = 1.5
	player.global_position = respawn_point
	player.velocity = Vector3.ZERO
	if is_instance_valid(monster):
		monster.global_position = monster_start
		monster.velocity = Vector3.ZERO
