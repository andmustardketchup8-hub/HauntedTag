extends Node

signal status_changed(text: String)
signal room_list_received(rooms: Array)
signal joined_room(room: Dictionary)
signal disconnected
# pose keys: position, has_full, head_position, head_rotation, left_hand, right_hand
signal remote_pose_received(player_id: String, player_name: String, pose: Dictionary)
signal remote_player_joined(player_id: String, player_name: String)
signal remote_player_left(player_id: String)

const SERVER_URL := "wss://haunted-tag-multiplayer.onrender.com"
# The server is on a free Render instance that sleeps when idle; waking it can
# take about a minute. Godot's default WebSocket handshake timeout is 3 s,
# which would fail every attempt during a cold start.
const HANDSHAKE_TIMEOUT := 30.0
const RETRY_SECONDS := 5.0
const POSE_INTERVAL := 1.0 / 15.0

var socket := WebSocketPeer.new()
var connected := false
var player_id := ""
var player_name := "Player"
var room_code := ""
var _pose_timer := 0.0
var _public_join_requested := false
var _wants_connection := false
var _retry_timer := 0.0


func _process(delta: float) -> void:
	var state := socket.get_ready_state()
	if state != WebSocketPeer.STATE_CLOSED:
		socket.poll()
		state = socket.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not connected:
			connected = true
			status_changed.emit("Connected")
		while socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			var parsed: Variant = JSON.parse_string(packet.get_string_from_utf8())
			if parsed is Dictionary:
				_handle_message(parsed)
		_send_pose(delta)
	elif state == WebSocketPeer.STATE_CLOSED:
		if connected:
			connected = false
			_public_join_requested = false
			room_code = ""
			player_id = ""
			disconnected.emit()
			status_changed.emit("Disconnected")
		if _wants_connection:
			_retry_timer -= delta
			if _retry_timer <= 0.0:
				_open_socket()


func connect_server() -> void:
	_wants_connection = true
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN or state == WebSocketPeer.STATE_CONNECTING:
		return
	_open_socket()


func _open_socket() -> void:
	socket = WebSocketPeer.new()
	socket.handshake_timeout = HANDSHAKE_TIMEOUT
	_public_join_requested = false
	_retry_timer = RETRY_SECONDS
	var error := socket.connect_to_url(SERVER_URL)
	if error != OK:
		status_changed.emit("Could not connect to public server - retrying")
	else:
		status_changed.emit("Connecting to public server...")


func set_player_name(value: String) -> void:
	player_name = value.strip_edges().substr(0, 16)
	if player_name.is_empty():
		player_name = "Player"


func request_public_rooms() -> void:
	_send({"type":"list"})


func join_public() -> void:
	if not connected:
		return
	_send({"type":"join_public","name":player_name})
	_public_join_requested = true


func create_private() -> void:
	_send({"type":"create","name":player_name})


func join_private(code: String) -> void:
	_send({"type":"join","name":player_name,"code":code.strip_edges().to_upper()})


func _send(data: Dictionary) -> void:
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.send_text(JSON.stringify(data))


func _send_pose(delta: float) -> void:
	if room_code == "":
		return
	_pose_timer += delta
	if _pose_timer < POSE_INTERVAL:
		return
	_pose_timer = 0.0
	var rig := get_tree().get_first_node_in_group("player")
	if rig == null or not rig.has_method("get_network_pose"):
		return
	var pose: Dictionary = rig.call("get_network_pose")
	var body: Vector3 = pose["position"]
	var head_rotation: Quaternion = pose["head_rotation"]
	_send({
		"type": "pose",
		"position": {"x": _round(body.x), "y": _round(body.y), "z": _round(body.z)},
		"head": {
			"p": _vec(pose["head_position"]),
			"q": [_round(head_rotation.x), _round(head_rotation.y), _round(head_rotation.z), _round(head_rotation.w)],
		},
		"lh": _vec(pose["left_hand"]),
		"rh": _vec(pose["right_hand"]),
	})


func _round(value: float) -> float:
	return snappedf(value, 0.001)


func _vec(value: Vector3) -> Array:
	return [_round(value.x), _round(value.y), _round(value.z)]


func _to_vec3(value: Variant) -> Variant:
	# Returns a Vector3, or null if the value is not a valid [x, y, z] array.
	if value is Array and value.size() == 3:
		for component in value:
			if not (component is float or component is int):
				return null
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return null


func _parse_pose(msg: Dictionary) -> Dictionary:
	var body: Dictionary = msg.get("position", {})
	var pose := {
		"position": Vector3(float(body.get("x", 0)), float(body.get("y", 0)), float(body.get("z", 0))),
		"has_full": false,
	}
	var head_data: Variant = msg.get("head", null)
	if head_data is Dictionary:
		var head_position: Variant = _to_vec3(head_data.get("p", null))
		var left_position: Variant = _to_vec3(msg.get("lh", null))
		var right_position: Variant = _to_vec3(msg.get("rh", null))
		var q: Variant = head_data.get("q", null)
		if head_position != null and left_position != null and right_position != null and q is Array and q.size() == 4:
			var rotation := Quaternion(float(q[0]), float(q[1]), float(q[2]), float(q[3]))
			if rotation.length_squared() > 0.5:
				pose["has_full"] = true
				pose["head_position"] = head_position
				pose["head_rotation"] = rotation.normalized()
				pose["left_hand"] = left_position
				pose["right_hand"] = right_position
	return pose


func _handle_message(msg: Dictionary) -> void:
	match str(msg.get("type","")):
		"welcome":
			player_id = str(msg.get("id",""))
			status_changed.emit("Connected - joining public room...")
			if not _public_join_requested:
				join_public()
		"room_list":
			room_list_received.emit(msg.get("rooms", []))
		"joined":
			room_code = str(msg.get("room", {}).get("code",""))
			_pose_timer = POSE_INTERVAL
			joined_room.emit(msg)
			status_changed.emit("Joined room " + room_code)
		"pose":
			remote_pose_received.emit(str(msg.get("id","")), str(msg.get("name","Player")), _parse_pose(msg))
		"player_joined":
			remote_player_joined.emit(str(msg.get("id","")), str(msg.get("name","Player")))
		"player_left":
			remote_player_left.emit(str(msg.get("id","")))
		"error":
			status_changed.emit(str(msg.get("reason","Server error")))
