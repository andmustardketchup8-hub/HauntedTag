extends Node3D
class_name HauntedTagRemotePlayer

# Visual representation of a remote HAUNTED TAG player: the same round head and
# two round hands as the local avatar. Network code feeds world-space poses in
# through apply_snapshot(); the avatar eases toward them every frame so the
# ~15 Hz network updates look smooth.

const AVATAR = preload("res://scripts/avatar_parts.gd")

const SMOOTHING := 18.0
const SNAP_DISTANCE := 4.0
const NAME_HEIGHT := 0.34
const POSITION_ONLY_HEAD_HEIGHT := 1.6
const POSITION_ONLY_HAND_HEIGHT := 1.05

var avatar_material: StandardMaterial3D
var head: MeshInstance3D
var left_hand: MeshInstance3D
var right_hand: MeshInstance3D
var name_label: Label3D

var has_pose := false
var target_head_position := Vector3.ZERO
var target_head_rotation := Quaternion.IDENTITY
var target_left_hand := Vector3.ZERO
var target_right_hand := Vector3.ZERO


func _ready() -> void:
	# Hidden until the first pose arrives so a new player never flashes at the origin.
	visible = false
	avatar_material = AVATAR.make_material()
	head = AVATAR.make_head(avatar_material, AVATAR.LAYER_WORLD)
	left_hand = AVATAR.make_hand(avatar_material, AVATAR.LAYER_WORLD)
	right_hand = AVATAR.make_hand(avatar_material, AVATAR.LAYER_WORLD)
	left_hand.name = "LeftBallHand"
	right_hand.name = "RightBallHand"
	add_child(head)
	add_child(left_hand)
	add_child(right_hand)

	name_label = Label3D.new()
	name_label.name = "PlayerName"
	name_label.text = "Player"
	name_label.font_size = 32
	name_label.outline_size = 8
	name_label.pixel_size = 0.002
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(name_label)


func set_player_name(value: String) -> void:
	if is_instance_valid(name_label):
		if name_label.text != value:
			name_label.text = value
	else:
		# Called before _ready(): remember it until the label exists.
		set_meta("pending_name", value)


# Poses are world-space. head_position is the head sphere centre.
func apply_snapshot(head_position: Vector3, head_rotation: Quaternion, left_position: Vector3, right_position: Vector3) -> void:
	target_head_position = head_position
	target_head_rotation = head_rotation
	target_left_hand = left_position
	target_right_hand = right_position
	if not has_pose or head.global_position.distance_to(head_position) > SNAP_DISTANCE:
		head.global_position = head_position
		head.global_basis = Basis(head_rotation)
		left_hand.global_position = left_position
		right_hand.global_position = right_position
	has_pose = true
	visible = true


# Fallback for a server that only relays the body position: a plausible
# standing pose facing -Z, so the player is still visible and labelled.
func apply_position_only(body_position: Vector3) -> void:
	apply_snapshot(
		body_position + Vector3(0.0, POSITION_ONLY_HEAD_HEIGHT, 0.0),
		Quaternion.IDENTITY,
		body_position + Vector3(-0.30, POSITION_ONLY_HAND_HEIGHT, -0.25),
		body_position + Vector3(0.30, POSITION_ONLY_HAND_HEIGHT, -0.25)
	)


func _process(delta: float) -> void:
	if not has_pose:
		return
	if has_meta("pending_name"):
		name_label.text = str(get_meta("pending_name"))
		remove_meta("pending_name")
	var weight := 1.0 - exp(-SMOOTHING * delta)
	head.global_position = head.global_position.lerp(target_head_position, weight)
	var current_rotation := head.global_basis.get_rotation_quaternion()
	head.global_basis = Basis(current_rotation.slerp(target_head_rotation, weight))
	left_hand.global_position = left_hand.global_position.lerp(target_left_hand, weight)
	right_hand.global_position = right_hand.global_position.lerp(target_right_hand, weight)
	name_label.global_position = head.global_position + Vector3(0.0, NAME_HEIGHT, 0.0)
