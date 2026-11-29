extends CharacterBody3D

const GRAVITY := 9.8
const MAX_HAND_PUSH := 0.20
const HAND_RADIUS := 0.13

var xr_origin: XROrigin3D
var head: XRCamera3D
var left_controller: XRController3D
var right_controller: XRController3D
var left_area: Area3D
var right_area: Area3D
var previous_left := Vector3.ZERO
var previous_right := Vector3.ZERO
var left_has_previous := false
var right_has_previous := false


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(48.0)

	var body_collision := CollisionShape3D.new()
	var body_shape := CapsuleShape3D.new()
	body_shape.radius = 0.28
	body_shape.height = 1.65
	body_collision.shape = body_shape
	body_collision.position = Vector3(0.0, 0.825, 0.0)
	add_child(body_collision)

	xr_origin = XROrigin3D.new()
	xr_origin.name = "XROrigin3D"
	add_child(xr_origin)

	head = XRCamera3D.new()
	head.name = "Head"
	xr_origin.add_child(head)

	left_controller = _create_hand("LeftBallHand", &"left_hand", Color(0.10, 0.72, 1.0))
	right_controller = _create_hand("RightBallHand", &"right_hand", Color(1.0, 0.58, 0.14))
	left_area = left_controller.get_node("HandContactArea") as Area3D
	right_area = right_controller.get_node("HandContactArea") as Area3D


func _physics_process(delta: float) -> void:
	_center_body_under_head()
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	_apply_hand_push(left_controller, left_area, true)
	_apply_hand_push(right_controller, right_area, false)
	move_and_slide()


func _create_hand(hand_name: String, tracker_name: StringName, hand_color: Color) -> XRController3D:
	var controller := XRController3D.new()
	controller.name = hand_name
	controller.tracker = tracker_name
	# OpenXR exposes controller positions through the standard grip pose.
	# "default_pose" is not a standard controller pose and can leave the
	# visual hands stuck at their initial positions on Quest.
	controller.pose = &"grip"
	controller.show_when_tracked = true
	xr_origin.add_child(controller)
	controller.tracking_changed.connect(_on_hand_tracking_changed.bind(hand_name))

	var hand_mesh := MeshInstance3D.new()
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

	var contact_area := Area3D.new()
	contact_area.name = "HandContactArea"
	contact_area.collision_layer = 0
	contact_area.collision_mask = 1
	contact_area.monitoring = true
	contact_area.monitorable = false
	controller.add_child(contact_area)

	var contact_shape := CollisionShape3D.new()
	var sphere_shape := SphereShape3D.new()
	sphere_shape.radius = HAND_RADIUS
	contact_shape.shape = sphere_shape
	contact_area.add_child(contact_shape)

	return controller


func _on_hand_tracking_changed(is_tracking: bool, hand_name: String) -> void:
	print("HAUNTED TAG: ", hand_name, " tracking ", "started" if is_tracking else "stopped")


func _apply_hand_push(controller: XRController3D, contact_area: Area3D, is_left: bool) -> void:
	if controller == null or contact_area == null:
		return

	# Never use an untracked controller's fallback transform for locomotion.
	if not controller.get_has_tracking_data():
		if is_left:
			left_has_previous = false
		else:
			right_has_previous = false
		return

	var current_position := controller.global_position
	var has_previous := left_has_previous if is_left else right_has_previous
	var previous_position := previous_left if is_left else previous_right

	if has_previous and contact_area.has_overlapping_bodies():
		var hand_delta := current_position - previous_position
		if hand_delta.length() > 0.006 and hand_delta.length() < 0.45:
			# Pushing a planted hand away from a surface moves the body the opposite way.
			global_position -= hand_delta.limit_length(MAX_HAND_PUSH)

	if is_left:
		previous_left = current_position
		left_has_previous = true
	else:
		previous_right = current_position
		right_has_previous = true


func _center_body_under_head() -> void:
	if head == null or xr_origin == null:
		return
	var head_local := xr_origin.to_local(head.global_position)
	var horizontal_offset := Vector3(head_local.x, 0.0, head_local.z)
	if horizontal_offset.length() > 0.0001:
		global_position += global_basis * horizontal_offset
		xr_origin.position -= horizontal_offset
