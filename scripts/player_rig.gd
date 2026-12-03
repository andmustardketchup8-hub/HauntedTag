extends CharacterBody3D

# Standalone Quest OpenXR hand-push locomotion.
# XRController3D grip poses remain directly driven by OpenXR; the player rig
# moves around planted hands, rather than animating hands independently.
const AVATAR = preload("res://scripts/avatar_parts.gd")

const GRAVITY := 9.8
# Slightly larger than the visible hand so a hand "touches" just as it looks
# like it does.
const HAND_RADIUS := 0.17
const MAX_HAND_STEP := 0.90
const MAX_PUSH_DISTANCE := 0.20
const MAX_HORIZONTAL_SPEED := 6.0
const MAX_VERTICAL_SPEED := 4.5
const PUSH_VELOCITY_BLEND := 0.24
const JUMP_PUSH_THRESHOLD := 0.095
const RESPAWN_HEIGHT := -20.0
const SPAWN_POSITION := Vector3(0.0, 0.02, 0.0)
const DESKTOP_MOVE_SPEED := 5.0
const DESKTOP_MOUSE_SENSITIVITY := 0.0025
const DESKTOP_LEFT_HAND := Vector3(-0.30, -0.36, -0.42)
const DESKTOP_RIGHT_HAND := Vector3(0.30, -0.36, -0.42)

var xr_origin: XROrigin3D
var head: XRCamera3D
var left_controller: XRController3D
var right_controller: XRController3D

# Hand history is stored in tracking space (relative to the XR origin) so the
# player's own body movement can never be mistaken for hand movement.
var previous_left := Vector3.ZERO
var previous_right := Vector3.ZERO
var left_has_previous := false
var right_has_previous := false
var hand_query: PhysicsShapeQueryParameters3D
var avatar_material: StandardMaterial3D
var head_visual: MeshInstance3D
var torso_visual: MeshInstance3D
var left_arm_visual: MeshInstance3D
var right_arm_visual: MeshInstance3D
var left_leg_visual: MeshInstance3D
var right_leg_visual: MeshInstance3D
var spawn_initialized := false
var desktop_mode := false
var desktop_pitch := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.35
	floor_stop_on_slope = false
	floor_block_on_wall = true
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED

	var body_collision := CollisionShape3D.new()
	var body_shape := CapsuleShape3D.new()
	body_shape.radius = 0.28
	body_shape.height = 1.65
	body_collision.shape = body_shape
	body_collision.position = Vector3(0.0, 0.825, 0.0)
	add_child(body_collision)

	xr_origin = XROrigin3D.new()
	xr_origin.name = "XROrigin3D"
	xr_origin.current = true
	xr_origin.world_scale = 1.0
	add_child(xr_origin)

	head = XRCamera3D.new()
	head.name = "Head"
	head.current = true
	# The local head model lives on LAYER_LOCAL_HEAD. The headset camera does
	# not render that layer, so the player's own head can never block the view,
	# while the mirror camera (and the shadow pass) still see it.
	head.cull_mask = 0xFFFFF & ~AVATAR.LAYER_LOCAL_HEAD
	xr_origin.add_child(head)

	var xr_interface := XRServer.find_interface("OpenXR") as OpenXRInterface
	desktop_mode = xr_interface == null or not xr_interface.is_initialized()
	if desktop_mode:
		head.position = Vector3(0.0, 1.6, 0.0)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		print("HAUNTED TAG: Desktop controls enabled (WASD + mouse).")

	# One shared material keeps the head and both hands identical.
	avatar_material = AVATAR.make_material()
	head_visual = AVATAR.make_head(avatar_material, AVATAR.LAYER_LOCAL_HEAD)
	head_visual.position = AVATAR.HEAD_OFFSET
	head.add_child(head_visual)
	_build_local_player_model()

	var hand_shape := SphereShape3D.new()
	hand_shape.radius = HAND_RADIUS
	hand_query = PhysicsShapeQueryParameters3D.new()
	hand_query.shape = hand_shape
	hand_query.collision_mask = 1
	hand_query.collide_with_bodies = true
	hand_query.collide_with_areas = false
	hand_query.margin = 0.01

	left_controller = _create_hand("LeftBallHand", &"left_hand")
	right_controller = _create_hand("RightBallHand", &"right_hand")

	# Meta VRC.Quest.Input.4: keep rendering while unfocused, but hide tracked
	# hands and stop all player movement/input until OpenXR focus returns.
	if not desktop_mode and xr_interface != null:
		xr_interface.session_visible.connect(_on_xr_session_not_focused)
		xr_interface.session_synchronized.connect(_on_xr_session_not_focused)
		xr_interface.session_focussed.connect(_on_xr_session_focused)
		if int(xr_interface.get_session_state()) != 5:
			_set_xr_focused(false)
	print("HAUNTED TAG: Quest OpenXR hand-push locomotion ready.")


# Original stylized gorilla-inspired HAUNTED TAG avatar. This uses native
# Godot meshes and deliberately has its own proportions, face and silhouette;
# it does not copy or reuse the restricted third-party Gilla model.
func _build_local_player_model() -> void:
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = Color(0.055, 0.22, 0.78)
	body_material.roughness = 0.88

	var chest_material := StandardMaterial3D.new()
	chest_material.albedo_color = Color(0.12, 0.34, 0.88)
	chest_material.roughness = 0.9

	# Broad, rounded upper body instead of the thin capsule silhouette.
	torso_visual = MeshInstance3D.new()
	torso_visual.name = "PlayerTorso"
	var torso_mesh := SphereMesh.new()
	torso_mesh.radius = 0.5
	torso_mesh.height = 1.0
	torso_mesh.radial_segments = 24
	torso_mesh.rings = 12
	torso_visual.mesh = torso_mesh
	torso_visual.scale = Vector3(0.78, 1.08, 0.62)
	torso_visual.material_override = body_material
	torso_visual.position = Vector3(0.0, 0.91, 0.0)
	add_child(torso_visual)

	# Raised chest plate gives the torso a clear front and a more characterful
	# silhouette without relying on textures or external assets.
	var chest := MeshInstance3D.new()
	chest.name = "ChestPlate"
	var chest_mesh := SphereMesh.new()
	chest_mesh.radius = 0.36
	chest_mesh.height = 0.72
	chest_mesh.radial_segments = 20
	chest_mesh.rings = 10
	chest.mesh = chest_mesh
	chest.scale = Vector3(1.12, 0.88, 0.28)
	chest.material_override = chest_material
	chest.position = Vector3(0.0, 1.02, -0.285)
	add_child(chest)

	# Thick shoulder caps soften the join between the chest and long arms.
	for side in [-1.0, 1.0]:
		var shoulder := MeshInstance3D.new()
		shoulder.name = "Shoulder"
		var shoulder_mesh := SphereMesh.new()
		shoulder_mesh.radius = 0.22
		shoulder_mesh.height = 0.44
		shoulder.mesh = shoulder_mesh
		shoulder.material_override = body_material
		shoulder.position = Vector3(side * 0.34, 1.22, 0.0)
		add_child(shoulder)

	# Short, sturdy legs keep the body proportions compact.
	left_leg_visual = _make_model_limb("LeftLeg", body_material, 0.145, 0.58)
	right_leg_visual = _make_model_limb("RightLeg", body_material, 0.145, 0.58)
	left_leg_visual.position = Vector3(-0.17, 0.29, 0.015)
	right_leg_visual.position = Vector3(0.17, 0.29, 0.015)

	# Long, thick arms follow the real controller positions each frame.
	left_arm_visual = _make_model_limb("LeftArm", body_material, 0.145, 0.82)
	right_arm_visual = _make_model_limb("RightArm", body_material, 0.145, 0.82)


func _make_model_limb(limb_name: String, material: StandardMaterial3D, radius: float, height: float) -> MeshInstance3D:
	var limb := MeshInstance3D.new()
	limb.name = limb_name
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	mesh.rings = 8
	limb.mesh = mesh
	limb.material_override = material
	add_child(limb)
	return limb


func _update_local_player_model() -> void:
	if not is_instance_valid(torso_visual):
		return
	var left_shoulder := global_position + global_basis * Vector3(-0.36, 1.22, 0.0)
	var right_shoulder := global_position + global_basis * Vector3(0.36, 1.22, 0.0)
	var left_target := left_controller.global_position if is_instance_valid(left_controller) and left_controller.get_has_tracking_data() else left_shoulder + global_basis * Vector3(-0.48, -0.32, -0.12)
	var right_target := right_controller.global_position if is_instance_valid(right_controller) and right_controller.get_has_tracking_data() else right_shoulder + global_basis * Vector3(0.48, -0.32, -0.12)
	_position_model_limb(left_arm_visual, left_shoulder, left_target)
	_position_model_limb(right_arm_visual, right_shoulder, right_target)


func _position_model_limb(limb: MeshInstance3D, from_point: Vector3, to_point: Vector3) -> void:
	if not is_instance_valid(limb):
		return
	var offset := to_point - from_point
	var length := offset.length()
	limb.global_position = (from_point + to_point) * 0.5
	if length > 0.01:
		limb.global_basis = Basis(Quaternion(Vector3.UP, offset.normalized()))
	var capsule := limb.mesh as CapsuleMesh
	capsule.height = maxf(0.24, length + 0.22)


func _unhandled_input(event: InputEvent) -> void:
	if not desktop_mode:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * DESKTOP_MOUSE_SENSITIVITY)
		desktop_pitch = clampf(desktop_pitch - event.relative.y * DESKTOP_MOUSE_SENSITIVITY, deg_to_rad(-80.0), deg_to_rad(80.0))
		head.rotation.x = desktop_pitch


func _process(_delta: float) -> void:
	_update_local_player_model()
	if desktop_mode:
		# No controllers on a flat-screen build: hold both hands in front of
		# the camera so other players and the mirror still see two hands.
		left_controller.transform = head.transform * Transform3D(Basis.IDENTITY, DESKTOP_LEFT_HAND)
		right_controller.transform = head.transform * Transform3D(Basis.IDENTITY, DESKTOP_RIGHT_HAND)


func _physics_process(delta: float) -> void:
	if global_position.y < RESPAWN_HEIGHT:
		respawn()
		return
	if not spawn_initialized:
		# Give the capsule one immediate downward floor-snap attempt at spawn.
		# Mark initialization complete even if the floor is not yet in range,
		# so normal gravity and hand locomotion begin on the very next tick.
		velocity = Vector3(0.0, -0.5, 0.0)
		move_and_slide()
		if is_on_floor():
			velocity = Vector3.ZERO
		spawn_initialized = true
		return
	if desktop_mode:
		_desktop_move(delta)
		return
	_center_body_under_head()

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
		# Gentle air drag prevents endless sideways bouncing without killing momentum.
		velocity.x = move_toward(velocity.x, 0.0, 0.22 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 0.22 * delta)
	else:
		if velocity.y < 0.0:
			velocity.y = 0.0
		# Ground friction, while still allowing a hand push to launch the player.
		velocity.x = move_toward(velocity.x, 0.0, 2.8 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 2.8 * delta)

	# Resolve both hand pushes before the normal capsule movement step.
	_process_hand_push(left_controller, true, delta)
	_process_hand_push(right_controller, false, delta)

	velocity.x = clampf(velocity.x, -MAX_HORIZONTAL_SPEED, MAX_HORIZONTAL_SPEED)
	velocity.z = clampf(velocity.z, -MAX_HORIZONTAL_SPEED, MAX_HORIZONTAL_SPEED)
	velocity.y = clampf(velocity.y, -MAX_VERTICAL_SPEED, MAX_VERTICAL_SPEED)
	move_and_slide()


func respawn() -> void:
	velocity = Vector3.ZERO
	global_position = SPAWN_POSITION
	xr_origin.position = Vector3.ZERO
	left_has_previous = false
	right_has_previous = false
	spawn_initialized = false


func _desktop_move(delta: float) -> void:
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input_dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input_dir.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input_dir.x += 1.0
	var direction := (global_basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	velocity.x = direction.x * DESKTOP_MOVE_SPEED
	velocity.z = direction.z * DESKTOP_MOVE_SPEED
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
		if Input.is_key_pressed(KEY_SPACE):
			velocity.y = 4.2
	move_and_slide()


func _create_hand(hand_name: String, tracker_name: StringName) -> XRController3D:
	var controller := XRController3D.new()
	controller.name = hand_name
	controller.tracker = tracker_name
	controller.pose = &"grip"
	controller.show_when_tracked = not desktop_mode
	controller.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# XRController3D nodes must be direct children of XROrigin3D.
	xr_origin.add_child(controller)
	controller.tracking_changed.connect(_on_hand_tracking_changed.bind(hand_name))
	controller.add_child(AVATAR.make_hand(avatar_material, AVATAR.LAYER_WORLD))
	return controller


# World-space pose of the avatar, used by the multiplayer client. The head
# centre is the same point the local head model (and so the mirror) uses.
func get_network_pose() -> Dictionary:
	return {
		"position": global_position,
		"head_position": head.global_transform * AVATAR.HEAD_OFFSET,
		"head_rotation": head.global_basis.get_rotation_quaternion(),
		"left_hand": left_controller.global_position,
		"right_hand": right_controller.global_position,
	}


func _on_hand_tracking_changed(is_tracking: bool, hand_name: String) -> void:
	print("HAUNTED TAG: ", hand_name, " tracking ", "ACTIVE" if is_tracking else "LOST")


func _on_xr_session_not_focused() -> void:
	_set_xr_focused(false)


func _on_xr_session_focused() -> void:
	_set_xr_focused(true)


func _set_xr_focused(focused: bool) -> void:
	# Do not pause the SceneTree: the XR compositor must continue rendering.
	set_physics_process(focused)
	set_process_input(focused)
	set_process_unhandled_input(focused)
	for controller in [left_controller, right_controller]:
		if is_instance_valid(controller):
			controller.visible = focused
	if not focused:
		# Never carry momentum across a system-menu pause.
		velocity = Vector3.ZERO
		left_has_previous = false
		right_has_previous = false


func _process_hand_push(controller: XRController3D, is_left: bool, delta: float) -> void:
	if controller == null or not controller.get_has_tracking_data():
		_set_hand_history(is_left, Vector3.ZERO, false)
		return

	# Keep history in WORLD space and refresh it after body/origin corrections.
	# This prevents room-scale recentering from being mistaken for hand motion,
	# while still measuring the real controller displacement between frames.
	var hand_now := controller.global_position
	var has_previous := left_has_previous if is_left else right_has_previous
	var hand_before := previous_left if is_left else previous_right

	if has_previous:
		var hand_delta := hand_now - hand_before
		var hand_distance := hand_delta.length()
		if hand_distance > 0.0005 and hand_distance <= MAX_HAND_STEP:
			if _hand_path_touches_world(hand_before, hand_now):
				var player_before := global_position
				var push := (-hand_delta).limit_length(MAX_PUSH_DISTANCE)
				move_and_collide(push, false, 0.001, false)
				var actual_push := global_position - player_before

				if delta > 0.0 and actual_push.length() > 0.0005:
					velocity += actual_push / delta * PUSH_VELOCITY_BLEND
					if actual_push.y > JUMP_PUSH_THRESHOLD:
						velocity.y = maxf(velocity.y, minf(actual_push.y / delta * 0.22, 2.2))

	# The body may have moved during the push, which also moves the XR origin.
	# Save the controller's final world position so the next frame starts cleanly.
	_set_hand_history(is_left, controller.global_position, true)

func _set_hand_history(is_left: bool, local_position: Vector3, valid: bool) -> void:
	if is_left:
		previous_left = local_position
		left_has_previous = valid
	else:
		previous_right = local_position
		right_has_previous = valid


func _hand_path_touches_world(from_position: Vector3, to_position: Vector3) -> bool:
	var distance := from_position.distance_to(to_position)
	var samples := maxi(2, int(ceil(distance / (HAND_RADIUS * 0.65))))
	for i in range(samples + 1):
		var point := from_position.lerp(to_position, float(i) / float(samples))
		if _hand_overlaps_world(point):
			return true
	return false


func _hand_overlaps_world(hand_position: Vector3) -> bool:
	hand_query.transform = Transform3D(Basis.IDENTITY, hand_position)
	return not get_world_3d().direct_space_state.intersect_shape(hand_query, 8).is_empty()


# Room-scale walking: keep the capsule under the headset. The body is moved
# with collision, so walking physically into a wall can no longer carry the
# collider through it. If the body is blocked, the headset simply stays offset
# from the capsule until the player steps back.
func _center_body_under_head() -> void:
	if head == null or xr_origin == null:
		return
	var head_local := xr_origin.to_local(head.global_position)
	var horizontal_offset := Vector3(head_local.x, 0.0, head_local.z)
	if horizontal_offset.length() < 0.001:
		return
	var before := global_position
	move_and_collide(xr_origin.global_basis * horizontal_offset, false, 0.001, false)
	var moved := global_position - before
	xr_origin.position -= global_basis.inverse() * moved


func set_monster_mode(enabled: bool) -> void:
	AVATAR.set_monster_look(avatar_material, head_visual, enabled)
