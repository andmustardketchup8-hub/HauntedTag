extends CharacterBody3D

const GRAVITY := 9.8
const WALK_SPEED := 1.8
var destination := Vector3.ZERO
var change_direction_timer := 0.0
var head_mesh: MeshInstance3D
var left_hand: MeshInstance3D
var right_hand: MeshInstance3D
var walk_clock := 0.0


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_snap_length = 0.15
	var body_collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.22
	capsule.height = 1.45
	body_collision.shape = capsule
	body_collision.position.y = 0.72
	add_child(body_collision)

	head_mesh = _make_sphere("PlayerHead", 0.19, Color(0.025, 0.12, 0.95))
	head_mesh.position.y = 1.48
	add_child(head_mesh)
	left_hand = _make_sphere("LeftHand", 0.085, Color(0.025, 0.12, 0.95))
	right_hand = _make_sphere("RightHand", 0.085, Color(0.025, 0.12, 0.95))
	add_child(left_hand)
	add_child(right_hand)

	var name_tag := Label3D.new()
	name_tag.text = "Player"
	name_tag.font_size = 28
	name_tag.outline_size = 7
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.position.y = 1.85
	add_child(name_tag)
	_choose_destination()


func _make_sphere(node_name: String, radius: float, color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	mesh_instance.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.5
	mesh_instance.material_override = material
	return mesh_instance


func _physics_process(delta: float) -> void:
	walk_clock += delta
	change_direction_timer -= delta
	if change_direction_timer <= 0.0 or Vector2(destination.x - global_position.x, destination.z - global_position.z).length() < 0.8:
		_choose_destination()

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0

	var offset := destination - global_position
	offset.y = 0.0
	if offset.length() > 0.15:
		var direction := offset.normalized()
		velocity.x = move_toward(velocity.x, direction.x * WALK_SPEED, 4.0 * delta)
		velocity.z = move_toward(velocity.z, direction.z * WALK_SPEED, 4.0 * delta)
		look_at(Vector3(destination.x, global_position.y, destination.z), Vector3.UP)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 4.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 4.0 * delta)
	move_and_slide()


func _process(_delta: float) -> void:
	var swing := sin(walk_clock * 5.5) * 0.20
	left_hand.position = Vector3(-0.36, 1.05 + swing, -0.02)
	right_hand.position = Vector3(0.36, 1.05 - swing, -0.02)


func _choose_destination() -> void:
	var angle := randf() * TAU
	var radius := randf_range(3.0, 9.0)
	destination = Vector3(cos(angle) * radius, 0.0, -7.0 + sin(angle) * radius)
	change_direction_timer = randf_range(2.0, 4.0)
