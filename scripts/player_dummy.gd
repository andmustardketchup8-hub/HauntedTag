extends Node3D

const HEAD_RADIUS := 0.19
const BLUE := Color(0.025, 0.12, 0.95)

var head_mesh: MeshInstance3D
var left_hand: MeshInstance3D
var right_hand: MeshInstance3D
var head_is_detached := false


func _ready() -> void:
	name = "StationaryNPC"
	_build_body()
	head_mesh = _make_sphere("PlayerHead", HEAD_RADIUS, BLUE)
	head_mesh.position = Vector3(0.0, 1.48, 0.0)
	add_child(head_mesh)

	left_hand = _make_sphere("LeftHand", 0.085, BLUE)
	left_hand.position = Vector3(-0.36, 1.05, -0.02)
	add_child(left_hand)

	right_hand = _make_sphere("RightHand", 0.085, BLUE)
	right_hand.position = Vector3(0.36, 1.05, -0.02)
	add_child(right_hand)

	var name_tag := Label3D.new()
	name_tag.name = "NameTag"
	name_tag.text = "NPC"
	name_tag.font_size = 28
	name_tag.outline_size = 7
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.position = Vector3(0.0, 1.88, 0.0)
	add_child(name_tag)


func _build_body() -> void:
	var body := StaticBody3D.new()
	body.name = "NPCBody"
	body.collision_layer = 8
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.22
	capsule.height = 1.35
	shape.shape = capsule
	shape.position.y = 0.68
	body.add_child(shape)
	var visual := MeshInstance3D.new()
	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = 0.22
	capsule_mesh.height = 1.35
	visual.mesh = capsule_mesh
	visual.position.y = 0.68
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.035, 0.045, 0.075)
	material.roughness = 0.8
	visual.material_override = material
	body.add_child(visual)
	add_child(body)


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


func detach_head() -> void:
	if head_is_detached or not is_instance_valid(head_mesh):
		return
	head_is_detached = true
	var detached := RigidBody3D.new()
	detached.name = "DetachedNPCHead"
	detached.mass = 0.35
	detached.collision_layer = 8
	detached.collision_mask = 1
	var sphere_shape := CollisionShape3D.new()
	var collision_sphere := SphereShape3D.new()
	collision_sphere.radius = HEAD_RADIUS
	sphere_shape.shape = collision_sphere
	detached.add_child(sphere_shape)
	var visual := MeshInstance3D.new()
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = HEAD_RADIUS
	sphere_mesh.height = HEAD_RADIUS * 2.0
	visual.mesh = sphere_mesh
	if head_mesh.material_override != null:
		visual.material_override = head_mesh.material_override.duplicate()
	detached.add_child(visual)
	var head_position := head_mesh.global_position
	head_mesh.queue_free()
	head_mesh = null
	get_parent().add_child(detached)
	detached.global_position = head_position
	detached.apply_central_impulse(Vector3(0.15, 1.4, -0.25))
	await get_tree().create_timer(2.5).timeout
	if is_instance_valid(detached):
		detached.queue_free()
	if not is_inside_tree():
		return
	head_mesh = _make_sphere("PlayerHead", HEAD_RADIUS, BLUE)
	head_mesh.position = Vector3(0.0, 1.48, 0.0)
	add_child(head_mesh)
	head_is_detached = false
	print("HAUNTED TAG: NPC head respawned.")
