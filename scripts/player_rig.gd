extends CharacterBody3D

# Quest/OpenXR tracked-hand locomotion.
# The XRController3D nodes are direct children of XROrigin3D so OpenXR
# supplies their real grip-pose transforms (position AND rotation).
const GRAVITY := 9.8
const HAND_RADIUS := 0.13
const MAX_HAND_CORRECTION := 0.22
const MAX_HORIZONTAL_SPEED := 8.0
const MAX_VERTICAL_SPEED := 6.0
const PUSH_MOMENTUM := 0.12

var xr_origin: XROrigin3D
var head: XRCamera3D
var left_controller: XRController3D
var right_controller: XRController3D

var previous_left := Vector3.ZERO
var previous_right := Vector3.ZERO
var left_has_previous := false
var right_has_previous := false
var hand_collision_shape: SphereShape3D


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.18
	floor_stop_on_slope = false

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

	# A single reusable query shape is used for solid world collision on both hands.
	hand_collision_shape = SphereShape3D.new()
	hand_collision_shape.radius = HAND_RADIUS

	left_controller = _create_hand("LeftBallHand", &"left_hand", Color(0.10, 0.72, 1.0))
	right_controller = _create_hand("RightBallHand", &"right_hand", Color(1.0, 0.58, 0.14))

	print("HAUNTED TAG: XR origin is current. Waiting for left_hand/right_hand OpenXR grip poses.")


func _physics_process(delta: float) -> void:
	_center_body_under_head()

	# Gravity and a little ground friction preserve momentum without endless sliding.
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		if velocity.y < 0.0:
			velocity.y = 0.0
		velocity.x = move_toward(velocity.x, 0.0, 1.6 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 1.6 * delta)

	_process_hand_push(left_controller, true, delta)
	_process_hand_push(right_controller, false, delta)

	velocity.x = clampf(velocity.x, -MAX_HORIZONTAL_SPEED, MAX_HORIZONTAL_SPEED)
	velocity.z = clampf(velocity.z, -MAX_HORIZONTAL_SPEED, MAX_HORIZONTAL_SPEED)
	velocity.y = clampf(velocity.y, -MAX_VERTICAL_SPEED, MAX_VERTICAL_SPEED)
	move_and_slide()


func _create_hand(hand_name: String, tracker_name: StringName, hand_color: Color) -> XRController3D:
	var controller := XRController3D.new()
	controller.name = hand_name
	controller.tracker = tracker_name
	controller.pose = &"grip"
	controller.show_when_tracked = true
	controller.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# IMPORTANT: XRController3D must be a direct child of XROrigin3D.
	xr_origin.add_child(controller)
	controller.tracking_changed.connect(_on_hand_tracking_changed.bind(hand_name))

	var hand_mesh := MeshInstance3D.new()
	hand_mesh.name = "TrackedBallVisual"
	var sphere := SphereMesh.new()
	sphere.radius = HAND_RADIUS
	sphere.height = HAND_RADIUS * 2.0
	hand_mesh.mesh = sphere
	var hand_material := StandardMaterial3D.new()
	hand_material.albedo_color = hand_color
	hand_material.metallic = 0.08
	hand_material.roughness = 0.35
	hand_material.emission_enabled = true
	hand_material.emission = hand_color
	hand_material.emission_energy_multiplier = 0.35
	hand_mesh.material_override = hand_material
	controller.add_child(hand_mesh)

	return controller


func _on_hand_tracking_changed(is_tracking: bool, hand_name: String) -> void:
	print("HAUNTED TAG: ", hand_name, " OpenXR tracking ", "ACTIVE" if is_tracking else "LOST")


func _process_hand_push(controller: XRController3D, is_left: bool, delta: float) -> void:
	if controller == null or not controller.get_has_tracking_data():
		if is_left:
			left_has_previous = false
		else:
			right_has_previous = false
		return

	# XRController3D is updated directly by XRServer. Do not interpolate or
	# animate this transform: its grip pose is the physical Touch controller.
	var current_position := controller.global_position
	var has_previous := left_has_previous if is_left else right_has_previous
	var previous_position := previous_left if is_left else previous_right

	if has_previous:
		var hand_motion := current_position - previous_position
		if hand_motion.length() > 0.001 and hand_motion.length() < 0.65:
			# Only push when the tracked hand's collision sphere touches world
			# geometry (layer 1). The player body is on layer 2 and is excluded.
			if _hand_overlaps_world(current_position):
				var requested_correction := -hand_motion.limit_length(MAX_HAND_CORRECTION)
				var before := global_position
				# Move the capsule through the normal CharacterBody collision solver.
				move_and_collide(requested_correction, false, 0.001, false)
				var actual_correction := global_position - before
				if delta > 0.0 and actual_correction.length() > 0.0005:
					# A small amount of the push becomes momentum, so releasing a
					# planted hand does not instantly cancel the movement.
					velocity += actual_correction / delta * PUSH_MOMENTUM

	if is_left:
		previous_left = current_position
		left_has_previous = true
	else:
		previous_right = current_position
		right_has_previous = true


func _hand_overlaps_world(hand_position: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hand_collision_shape
	query.transform = Transform3D(Basis.IDENTITY, hand_position)
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.margin = 0.01
	var hits := get_world_3d().direct_space_state.intersect_shape(query, 8)
	return not hits.is_empty()


func _center_body_under_head() -> void:
	if head == null or xr_origin == null:
		return
	var head_local := xr_origin.to_local(head.global_position)
	var horizontal_offset := Vector3(head_local.x, 0.0, head_local.z)
	if horizontal_offset.length() > 0.0001:
		global_position += global_basis * horizontal_offset
		xr_origin.position -= horizontal_offset
