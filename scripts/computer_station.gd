extends Node3D

const KEY_SIZE := Vector3(0.105, 0.055, 0.095)
const HAND_TRIGGER_NAMES := ["trigger_click", "trigger"]

var screen_label: Label3D
var status_text := "Offline"
var typed_name := "Player"
var typed_code := ""
var active := false
var code_entry_mode := false
var key_nodes: Array[Dictionary] = []
var player_rig: Node3D


func _ready() -> void:
	position = Vector3(0.0, 0.0, -3.0)
	_build_computer()
	_connect_to_player()
	MultiplayerClient.status_changed.connect(_on_status)
	MultiplayerClient.joined_room.connect(_on_joined)
	MultiplayerClient.room_list_received.connect(_on_rooms)
	_refresh_screen()


func _connect_to_player() -> void:
	player_rig = get_tree().get_first_node_in_group("player") as Node3D
	if player_rig == null:
		return
	for node_name in ["LeftBallHand", "RightBallHand"]:
		var controller := player_rig.get_node_or_null("XROrigin3D/" + node_name) as XRController3D
		if controller != null and controller.has_signal("button_pressed"):
			controller.button_pressed.connect(_on_controller_button_pressed.bind(controller))


func _process(_delta: float) -> void:
	if active and Input.is_key_pressed(KEY_ESCAPE):
		active = false
		_refresh_screen()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if not active:
			if event.keycode == KEY_E:
				active = true
				_refresh_screen()
			return
		_handle_key_text(event)


func _handle_key_text(event: InputEventKey) -> void:
	if event.keycode == KEY_ESCAPE:
		active = false
	elif event.keycode == KEY_BACKSPACE:
		if code_entry_mode:
			typed_code = typed_code.left(-1)
		else:
			typed_name = typed_name.left(-1)
	elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		_submit_or_connect()
	elif event.keycode == KEY_SPACE and not code_entry_mode:
		typed_name += " "
	elif event.unicode > 0:
		_add_character(String.chr(event.unicode))
	_refresh_screen()


func _on_controller_button_pressed(button: String, controller: XRController3D) -> void:
	if button not in HAND_TRIGGER_NAMES and not button.contains("trigger"):
		return
	var hand_position := controller.global_position
	var closest_index := -1
	var closest_distance := 0.24
	for i in range(key_nodes.size()):
		var key_data: Dictionary = key_nodes[i]
		var key_node := key_data["node"] as Node3D
		if not is_instance_valid(key_node):
			continue
		var distance := hand_position.distance_to(key_node.global_position)
		if distance < closest_distance:
			closest_distance = distance
			closest_index = i
	if closest_index >= 0:
		active = true
		_activate_key(str(key_nodes[closest_index]["value"]))
		_refresh_screen()


func _build_computer() -> void:
	# Desk, monitor, stand, keyboard base, and every key are real physics bodies.
	_add_solid_box("DeskTop", Vector3(2.4, 0.16, 1.2), Vector3(0, 0.9, 0), Color(0.34, 0.19, 0.09))
	for x in [-1.05, 1.05]:
		for z in [-0.48, 0.48]:
			_add_solid_box("DeskLeg", Vector3(0.12, 0.9, 0.12), Vector3(x, 0.45, z), Color(0.22, 0.12, 0.06))
	_add_solid_box("MonitorHousing", Vector3(1.45, 0.92, 0.10), Vector3(0, 1.55, -0.20), Color(0.025, 0.035, 0.045))
	_add_solid_box("MonitorStand", Vector3(0.14, 0.42, 0.14), Vector3(0, 1.18, -0.20), Color(0.08, 0.09, 0.10))
	var screen := Label3D.new()
	screen.name = "ComputerScreen"
	screen.font_size = 30
	screen.pixel_size = 0.004
	screen.position = Vector3(0, 1.56, -0.142)
	screen.modulate = Color(0.25, 1.0, 0.65)
	screen.no_depth_test = true
	add_child(screen)
	screen_label = screen
	_add_solid_box("KeyboardBase", Vector3(1.12, 0.06, 0.42), Vector3(0, 1.02, 0.20), Color(0.035, 0.045, 0.055))

	var rows := ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
	for row in range(rows.size()):
		var row_text: String = rows[row]
		for col in range(row_text.length()):
			var x := (float(col) - float(row_text.length() - 1) / 2.0) * 0.105
			var z := 0.08 + float(row) * 0.105
			_add_key(row_text.substr(col, 1), Vector3(x, 1.085, z))
	_add_key("SPACE", Vector3(-0.10, 1.085, 0.42), Vector3(0.40, 0.055, 0.09))
	_add_key("BACK", Vector3(0.43, 1.085, 0.08), Vector3(0.16, 0.055, 0.09))
	_add_key("ENTER", Vector3(0.43, 1.085, 0.29), Vector3(0.16, 0.055, 0.09))
	_add_key("NAME", Vector3(-0.83, 1.085, 0.10), Vector3(0.20, 0.055, 0.12))
	_add_key("CODE", Vector3(-0.83, 1.085, 0.30), Vector3(0.20, 0.055, 0.12))
	_add_key("PUBLIC", Vector3(0.83, 1.085, 0.10), Vector3(0.22, 0.055, 0.12))
	_add_key("CREATE", Vector3(0.83, 1.085, 0.30), Vector3(0.22, 0.055, 0.12))
	_add_key("JOIN", Vector3(0.83, 1.085, 0.48), Vector3(0.22, 0.055, 0.12))


func _add_solid_box(node_name: String, size: Vector3, local_position: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = local_position
	body.collision_layer = 1
	body.collision_mask = 1
	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh_instance.mesh = box_mesh
	mesh_instance.material_override = _mat(color)
	body.add_child(mesh_instance)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	return body


func _add_key(value: String, local_position: Vector3, size: Vector3 = KEY_SIZE) -> void:
	var key_body := _add_solid_box("Key_" + value, size, local_position, Color(0.18, 0.20, 0.23))
	var label := Label3D.new()
	label.text = value
	label.font_size = 15
	label.pixel_size = 0.003
	label.position = Vector3(0, size.y * 0.55 + 0.002, 0)
	label.modulate = Color(0.9, 0.95, 1.0)
	key_body.add_child(label)
	key_nodes.append({"node": key_body, "value": value})


func _mat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.12
	material.roughness = 0.65
	return material


func _add_character(character: String) -> void:
	if code_entry_mode:
		if typed_code.length() < 8 and character.strip_edges() != "":
			typed_code += character.to_upper()
	elif typed_name.length() < 16 and (character.is_valid_identifier() or character.is_valid_int()):
		typed_name += character


func _activate_key(value: String) -> void:
	match value:
		"SPACE":
			if not code_entry_mode and typed_name.length() < 16:
				typed_name += " "
		"BACK":
			if code_entry_mode:
				typed_code = typed_code.left(-1)
			else:
				typed_name = typed_name.left(-1)
		"ENTER":
			_submit_or_connect()
		"NAME":
			code_entry_mode = false
			_last_message("Editing player name")
		"CODE":
			code_entry_mode = true
			_last_message("Enter private room code")
		"PUBLIC":
			_set_name_and_connect()
			if MultiplayerClient.connected:
				MultiplayerClient.join_public()
			else:
				_last_message("Connecting... press PUBLIC again when connected")
		"CREATE":
			_set_name_and_connect()
			if MultiplayerClient.connected:
				MultiplayerClient.create_private()
			else:
				_last_message("Connecting... press CREATE again when connected")
		"JOIN":
			_set_name_and_connect()
			if MultiplayerClient.connected:
				MultiplayerClient.join_private(typed_code)
			else:
				_last_message("Connecting... press JOIN again when connected")
		_:
			_add_character(value)
	_refresh_screen()


func _set_name_and_connect() -> void:
	MultiplayerClient.set_name(typed_name)
	if not MultiplayerClient.connected:
		MultiplayerClient.connect_server()


func _submit_or_connect() -> void:
	_set_name_and_connect()
	if not MultiplayerClient.connected:
		_last_message("Connecting... press ENTER again")
	elif code_entry_mode and typed_code != "":
		MultiplayerClient.join_private(typed_code)
	else:
		_last_message("Connected. Choose PUBLIC or CREATE.")


func _last_message(message: String) -> void:
	status_text = message


func _refresh_screen() -> void:
	if not is_instance_valid(screen_label):
		return
	var state := "ONLINE" if MultiplayerClient.connected else "OFFLINE"
	var mode := "PRIVATE CODE" if code_entry_mode else "PLAYER NAME"
	screen_label.text = "HAUNTED TAG  //  SERVER COMPUTER\n"
	screen_label.text += "Connection: " + state + "  |  " + status_text + "\n"
	screen_label.text += mode + ": " + (typed_code if code_entry_mode else typed_name) + "_\n\n"
	screen_label.text += "Use the physical keys with a controller trigger.\n"
	screen_label.text += "NAME / CODE select input  |  BACK deletes  |  ENTER connects\n"
	screen_label.text += "PUBLIC joins a public room  |  CREATE makes a private room\n"
	screen_label.text += "Type a room code, then press JOIN."


func _on_status(message: String) -> void:
	status_text = message
	_refresh_screen()


func _on_joined(data: Dictionary) -> void:
	var room: Dictionary = data.get("room", {})
	status_text = "Room " + str(room.get("code", "")) + " | " + str(room.get("count", 1)) + " players"
	_refresh_screen()


func _on_rooms(rooms: Array) -> void:
	status_text = str(rooms.size()) + " public rooms available"
	_refresh_screen()
