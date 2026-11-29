extends Node3D

const HEAD_RADIUS := 0.19
const HAND_RADIUS := 0.085
const BLUE := Color(0.025, 0.12, 0.95)

var head_mesh: MeshInstance3D
var left_hand: MeshInstance3D
var right_hand: MeshInstance3D
var has_been_taken_down := false


func _ready() -> void:
	name = "StationaryNPC"
	# The NPC intentionally has no torso/capsule visual: only the head and
	# the two blue ball hands are visible.
	head_mesh = _make_sphere("PlayerHead", HEAD_RADIUS, BLUE)
	head_mesh.position = Vector3(0.0, 1.48, 0.0)
	add_child(head_mesh)

	left_hand = _make_sphere("LeftHand", HAND_RADIUS, BLUE)
	left_hand.position = Vector3(-0.36, 1.05, -0.02)
	add_child(left_hand)

	right_hand = _make_sphere("RightHand", HAND_RADIUS, BLUE)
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


func _detach_ball(source: MeshInstance3D, piece_name: String, radius: float, impulse: Vector3) -> void:
	if not is_instance_valid(source):
		return
	var detached := RigidBody3D.new()
	detached.name = piece_name
	detached.mass = 0.22 if radius < 0.1 else 0.35
	detached.collision_layer = 8
	detached.collision_mask = 1
	var sphere_shape := SphereShape3D.new()
	sphere_shape.radius = radius
	var collision := CollisionShape3D.new()
	collision.shape = sphere_shape
	detached.add_child(collision)
	var visual := MeshInstance3D.new()
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = radius
	sphere_mesh.height = radius * 2.0
	visual.mesh = sphere_mesh
	if source.material_override != null:
		visual.material_override = source.material_override.duplicate()
	detached.add_child(visual)
	var piece_position := source.global_position
	source.queue_free()
	get_parent().add_child(detached)
	detached.global_position = piece_position
	detached.apply_central_impulse(impulse)


func detach_head() -> void:
	if has_been_taken_down or not is_instance_valid(head_mesh):
		return
	has_been_taken_down = true
	# A quick stylized separation: head and both ball hands fall as separate
	# physics objects. No blood, injury detail, or bouncing respawn.
	_detach_ball(head_mesh, "DetachedNPCHead", HEAD_RADIUS, Vector3(0.0, 1.25, -0.18))
	_detach_ball(left_hand, "DetachedNPCLeftBall", HAND_RADIUS, Vector3(-0.42, 0.72, 0.0))
	_detach_ball(right_hand, "DetachedNPCRightBall", HAND_RADIUS, Vector3(0.42, 0.72, 0.0))
	var name_tag := get_node_or_null("NameTag")
	if is_instance_valid(name_tag):
		name_tag.queue_free()
	print("HAUNTED TAG: NPC taken down. Head and both ball hands detached.")
