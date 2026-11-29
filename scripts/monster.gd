extends CharacterBody3D

@export var target: Node3D
@export var chase_speed := 3.8
@export var chase_acceleration := 9.0
const GRAVITY := 9.8


func _ready() -> void:
	add_to_group("monster")
	floor_snap_length = 0.15
	floor_stop_on_slope = false
	collision_layer = 4
	collision_mask = 1

	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.40
	capsule.height = 1.75
	collision.shape = capsule
	collision.position.y = 0.875
	add_child(collision)

	var body_mesh := MeshInstance3D.new()
	var body_shape := CapsuleMesh.new()
	body_shape.radius = 0.40
	body_shape.height = 1.75
	body_mesh.mesh = body_shape
	body_mesh.position.y = 0.875
	var dark_material := StandardMaterial3D.new()
	dark_material.albedo_color = Color(0.018, 0.025, 0.032)
	dark_material.roughness = 0.9
	body_mesh.material_override = dark_material
	add_child(body_mesh)

	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = Color(1.0, 0.20, 0.045)
	eye_material.emission_enabled = true
	eye_material.emission = Color(1.0, 0.06, 0.015)
	eye_material.emission_energy_multiplier = 2.0
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var eye_sphere := SphereMesh.new()
		eye_sphere.radius = 0.075
		eye_sphere.height = 0.15
		eye.mesh = eye_sphere
		eye.material_override = eye_material
		eye.position = Vector3(0.14 * side, 1.18, -0.34)
		add_child(eye)

	var glow := OmniLight3D.new()
	glow.position = Vector3(0.0, 1.15, -0.55)
	glow.light_color = Color(1.0, 0.12, 0.035)
	glow.light_energy = 0.65
	glow.omni_range = 3.5
	add_child(glow)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(target):
		target = get_tree().get_first_node_in_group("player") as Node3D
		if not is_instance_valid(target):
			return

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0

	var to_player := target.global_position - global_position
	to_player.y = 0.0
	if to_player.length() > 0.65:
		var direction := to_player.normalized()
		velocity.x = move_toward(velocity.x, direction.x * chase_speed, chase_acceleration * delta)
		velocity.z = move_toward(velocity.z, direction.z * chase_speed, chase_acceleration * delta)
		var look_target := Vector3(target.global_position.x, global_position.y, target.global_position.z)
		if global_position.distance_squared_to(look_target) > 0.0001:
			look_at(look_target, Vector3.UP)
	else:
		velocity.x = move_toward(velocity.x, 0.0, chase_speed * 3.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, chase_speed * 3.0 * delta)

	move_and_slide()
