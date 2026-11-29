extends Node3D
class_name HauntedTagRemotePlayer

# Visual representation for a remote HAUNTED TAG player.
# Network code should call apply_snapshot() with world-space poses.

@export var head_radius := 0.19
@export var hand_radius := 0.17

var head: MeshInstance3D
var left_hand: MeshInstance3D
var right_hand: MeshInstance3D
var name_label: Label3D


func _ready() -> void:
	name = "RemotePlayer"
	head = _make_sphere("Head", head_radius, Color(0.78, 0.82, 0.88))
	left_hand = _make_sphere("LeftBallHand", hand_radius, Color(0.10, 0.72, 1.0))
	right_hand = _make_sphere("RightBallHand", hand_radius, Color(1.0, 0.58, 0.14))

	name_label = Label3D.new()
	name_label.name = "PlayerName"
	name_label.text = "Player"
	name_label.position = Vector3(0.0, head_radius + 0.20, 0.0)
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.font_size = 32
	name_label.outline_size = 8
	name_label.pixel_size = 0.002
	add_child(name_label)


func _make_sphere(node_name: String, radius: float, color: Color) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = node_name
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	visual.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.48
	material.metallic = 0.04
	visual.material_override = material
	add_child(visual)
	return visual


# All positions are world-space poses received from the network.
func apply_snapshot(
		player_name: String,
		head_position: Vector3,
		head_rotation: Vector3,
		left_hand_position: Vector3,
		right_hand_position: Vector3
	) -> void:
	name_label.text = player_name
	head.global_position = head_position
	head.global_rotation = head_rotation
	left_hand.global_position = left_hand_position
	right_hand.global_position = right_hand_position
