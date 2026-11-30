extends RefCounted

# Shared builders for the HAUNTED TAG player avatar. The local player, the
# mirror and every remote player all use these functions, so there is exactly
# one avatar design: a smooth round head with two small eyes and two round
# hands, all in the same blue material.

const AVATAR_COLOR := Color(0.025, 0.12, 0.95)
const EYE_COLOR := Color(0.015, 0.02, 0.05)
const HEAD_RADIUS := 0.18
const HAND_RADIUS := 0.095

# Centre of the head sphere relative to the headset camera. The camera looks
# down -Z, so +Z is behind the eyes: the eyes sit on the front of the head.
const HEAD_OFFSET := Vector3(0.0, -0.01, 0.085)

# Render layers (bit masks). World geometry and hands are on LAYER_WORLD.
# The mirror and its frame are on LAYER_MIRROR so the mirror camera never sees
# itself. The local player's head is on LAYER_LOCAL_HEAD: the headset camera
# skips it (so it can never block the view) while the mirror camera renders it.
const LAYER_WORLD := 1
const LAYER_MIRROR := 2
const LAYER_LOCAL_HEAD := 8


static func make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = AVATAR_COLOR
	material.roughness = 0.55
	return material


static func make_head(material: StandardMaterial3D, layer_mask: int) -> MeshInstance3D:
	var head := MeshInstance3D.new()
	head.name = "PlayerHead"
	var sphere := SphereMesh.new()
	sphere.radius = HEAD_RADIUS
	sphere.height = HEAD_RADIUS * 2.0
	sphere.radial_segments = 24
	sphere.rings = 12
	head.mesh = sphere
	head.material_override = material
	head.layers = layer_mask

	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = EYE_COLOR
	eye_material.roughness = 0.4
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		eye.name = "Eye"
		var eye_mesh := SphereMesh.new()
		eye_mesh.radius = 0.028
		eye_mesh.height = 0.056
		eye_mesh.radial_segments = 12
		eye_mesh.rings = 6
		eye.mesh = eye_mesh
		eye.material_override = eye_material
		eye.layers = layer_mask
		var direction := Vector3(side * 0.34, 0.16, -0.93).normalized()
		eye.position = direction * (HEAD_RADIUS - 0.006)
		eye.scale = Vector3(1.0, 1.35, 0.5)
		head.add_child(eye)
	head.set_meta("eye_material", eye_material)
	return head


static func make_hand(material: StandardMaterial3D, layer_mask: int) -> MeshInstance3D:
	var hand := MeshInstance3D.new()
	hand.name = "TrackedBallVisual"
	var sphere := SphereMesh.new()
	sphere.radius = HAND_RADIUS
	sphere.height = HAND_RADIUS * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	hand.mesh = sphere
	hand.material_override = material
	hand.layers = layer_mask
	return hand


# Dark body with glowing red eyes. Works on any avatar built with the
# functions above.
static func set_monster_look(material: StandardMaterial3D, head: MeshInstance3D, enabled: bool) -> void:
	material.albedo_color = Color(0.045, 0.025, 0.035) if enabled else AVATAR_COLOR
	material.emission_enabled = enabled
	material.emission = Color(0.65, 0.025, 0.015)
	material.emission_energy_multiplier = 0.8
	var eye_material := head.get_meta("eye_material", null) as StandardMaterial3D
	if eye_material != null:
		eye_material.albedo_color = Color(1.0, 0.035, 0.01) if enabled else EYE_COLOR
		eye_material.emission_enabled = enabled
		eye_material.emission = Color(1.0, 0.015, 0.005)
		eye_material.emission_energy_multiplier = 3.0
