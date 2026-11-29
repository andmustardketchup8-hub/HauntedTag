extends CharacterBody3D

# Standalone Quest OpenXR hand-push locomotion.
# XRController3D grip poses remain directly driven by OpenXR; the player rig
# moves around planted hands, rather than animating hands independently.
const GRAVITY := 9.8
const HAND_RADIUS := 0.17
const MAX_HAND_STEP := 0.90
const MAX_PUSH_DISTANCE := 0.20
const MAX_HORIZONTAL_SPEED := 6.0
const MAX_VERTICAL_SPEED := 4.5
const PUSH_VELOCITY_BLEND := 0.24
const JUMP_PUSH_THRESHOLD := 0.095

var xr_origin: XROrigin3D
var head: XRCamera3D
var left_controller: XRController3D
var right_controller: XRController3D

var previous_left := Vector3.ZERO
var previous_right := Vector3.ZERO
var left_has_previous := false
var right_has_previous := false
var hand_collision_shape: SphereShape3D
var head_visual: MeshInstance3D
var player_name_label: Label3D
var monster_eyes: Array[MeshInstance3D] = []
var desktop_mode := false
const DESKTOP_MOVE_SPEED := 5.0
const DESKTOP_MOUSE_SENSITIVITY := 0.0025
var desktop_pitch := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.12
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
	xr_origin.add_child(head)

	# The spherical head is centered on the headset. The local camera sits inside
	# the sphere (so it does not obstruct first-person vision); other players
	# see the outside of the head when this pose is network-synchronized.
	head_visual = MeshInstance3D.new()
	head_visual.name = "PlayerHead"
	var head_sphere := SphereMesh.new()
	head_sphere.radius = 0.19
	head_sphere.height = 0.38
	head_visual.mesh = head_sphere
	var head_material := StandardMaterial3D.new()
	head_material.albedo_color = Color(0.025, 0.12, 0.95)
	head_material.roughness = 0.5
	head_visual.material_override = head_material
	add_child(head_visual)

	player_name_label = Label3D.new()
	player_name_label.name = "PlayerName"
	player_name_label.text = "Player"
	player_name_label.font_size = 32
	player_name_label.outline_size = 8
	player_name_label.pixel_size = 0.002
	player_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(player_name_label)

	var xr_interface := XRServer.find_interface("OpenXR") as OpenXRInterface
	desktop_mode = xr_interface == null or not xr_interface.is_initialized()
	if desktop_mode:
		head.position = Vector3(0.0, 1.6, 0.0)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		print("HAUNTED TAG: Desktop controls enabled (WASD + mouse).")

	hand_collision_shape = SphereShape3D.new()
	hand_collision_shape.radius = HAND_RADIUS
	left_controller = _create_hand("LeftBallHand", &"left_hand", Color(0.025, 0.12, 0.95))
	right_controller = _create_hand("RightBallHand", &"right_hand", Color(0.025, 0.12, 0.95))

	# Meta VRC.Quest.Input.4: keep rendering while unfocused, but hide tracked
	# hands and stop all player movement/input until OpenXR focus returns.
	if not desktop_mode and xr_interface != null:
		xr_interface.session_visible.connect(_on_xr_session_not_focused)
		xr_interface.session_synchronized.connect(_on_xr_session_not_focused)
		xr_interface.session_focussed.connect(_on_xr_session_focused)
		if int(xr_interface.get_session_state()) != 5:
			_set_xr_focused(false)
	print("HAUNTED TAG: Quest OpenXR hand-push locomotion ready.")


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
	if is_instance_valid(head) and is_instance_valid(head_visual):
		head_visual.global_position = head.global_position
		head_visual.global_rotation = head.global_rotation
		player_name_label.global_position = head.global_position + Vector3(0.0, 0.32, 0.0)


func _physics_process(delta: float) -> void:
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


func _create_hand(hand_name: String, tracker_name: StringName, hand_color: Color) -> XRController3D:
	var controller := XRController3D.new()
	controller.name = hand_name
	controller.tracker = tracker_name
	controller.pose = &"grip"
	controller.show_when_tracked = true
	controller.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# XRController3D nodes must be direct children of XROrigin3D.
	xr_origin.add_child(controller)
	controller.tracking_changed.connect(_on_hand_tracking_changed.bind(hand_name))

	var hand_mesh := MeshInstance3D.new()
	hand_mesh.name = "TrackedBallVisual"
	var sphere := SphereMesh.new()
	sphere.radius = 0.085
	sphere.height = 0.17
	hand_mesh.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = hand_color
	material.metallic = 0.08
	material.roughness = 0.35
	material.emission_enabled = true
	material.emission = hand_color
	material.emission_energy_multiplier = 0.35
	hand_mesh.material_override = material
	controller.add_child(hand_mesh)
	return controller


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
		left_has_previous = false
		right_has_previous = false


func _process_hand_push(controller: XRController3D, is_left: bool, delta: float) -> void:
	if controller == null or not controller.get_has_tracking_data():
		_set_hand_history(is_left, Vector3.ZERO, false)
		return

	# Read the physical OpenXR grip position. No camera-relative fake hand motion.
	var hand_now := controller.global_position
	var has_previous := left_has_previous if is_left else right_has_previous
	var hand_before := previous_left if is_left else previous_right

	if has_previous:
		var hand_delta := hand_now - hand_before
		if hand_delta.length() <= MAX_HAND_STEP and hand_delta.length() > 0.0005:
			# Check the whole path so a quick hand movement cannot tunnel through
			# a thin floor/platform between physics frames.
			if _hand_path_touches_world(hand_before, hand_now):
				var player_before := global_position
				var push := (-hand_delta).limit_length(MAX_PUSH_DISTANCE)
				var collision := move_and_collide(push, false, 0.001, false)
				var actual_push := global_position - player_before

				if delta > 0.0 and actual_push.length() > 0.0005:
					# Convert a portion of the actual resolved push into momentum.
					velocity += actual_push / delta * PUSH_VELOCITY_BLEND
					# Pushing down against the floor creates an upward launch.
					if actual_push.y > JUMP_PUSH_THRESHOLD:
						velocity.y = maxf(velocity.y, minf(actual_push.y / delta * 0.22, 2.2))

	# Character movement shifts the XR origin and both tracked hand world positions.
	# Store the post-correction position to keep a planted hand stable next frame.
	var hand_after := controller.global_position
	_set_hand_history(is_left, hand_after, true)


func _set_hand_history(is_left: bool, position: Vector3, valid: bool) -> void:
	if is_left:
		previous_left = position
		left_has_previous = valid
	else:
		previous_right = position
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
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hand_collision_shape
	query.transform = Transform3D(Basis.IDENTITY, hand_position)
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.margin = 0.015
	return not get_world_3d().direct_space_state.intersect_shape(query, 8).is_empty()


func _center_body_under_head() -> void:
	if head == null or xr_origin == null:
		return
	var head_local := xr_origin.to_local(head.global_position)
	var horizontal_offset := Vector3(head_local.x, 0.0, head_local.z)
	if horizontal_offset.length() > 0.0001:
		global_position += global_basis * horizontal_offset
		xr_origin.position -= horizontal_offset



func set_monster_mode(enabled: bool) -> void:
	var avatar_color := Color(0.025, 0.12, 0.95) if not enabled else Color(0.045, 0.025, 0.035)
	var head_material := head_visual.material_override as StandardMaterial3D
	if head_material != null:
		head_material.albedo_color = avatar_color
		head_material.emission_enabled = enabled
		head_material.emission = Color(0.65, 0.025, 0.015) if enabled else Color.BLACK
		head_material.emission_energy_multiplier = 0.8
	for controller in [left_controller, right_controller]:
		if not is_instance_valid(controller):
			continue
		var hand_visual := controller.get_node_or_null("TrackedBallVisual") as MeshInstance3D
		if hand_visual != null and hand_visual.material_override is StandardMaterial3D:
			var hand_material := hand_visual.material_override as StandardMaterial3D
			hand_material.albedo_color = avatar_color
			hand_material.emission = Color(0.65, 0.025, 0.015) if enabled else Color(0.025, 0.12, 0.95)
			hand_material.emission_enabled = enabled

	if enabled and monster_eyes.is_empty():
		var eye_material := StandardMaterial3D.new()
		eye_material.albedo_color = Color(1.0, 0.035, 0.01)
		eye_material.emission_enabled = true
		eye_material.emission = Color(1.0, 0.015, 0.005)
		eye_material.emission_energy_multiplier = 3.0
		for side in [-1.0, 1.0]:
			var eye := MeshInstance3D.new()
			eye.name = "MonsterEye"
			var eye_sphere := SphereMesh.new()
			eye_sphere.radius = 0.045
			eye_sphere.height = 0.09
			eye.mesh = eye_sphere
			eye.material_override = eye_material
			head_visual.add_child(eye)
			eye.position = Vector3(side * 0.085, 0.035, -0.145)
			monster_eyes.append(eye)
	elif not enabled:
		for eye in monster_eyes:
			if is_instance_valid(eye):
				eye.queue_free()
		monster_eyes.clear()
