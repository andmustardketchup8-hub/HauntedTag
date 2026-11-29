extends Node

signal status_changed(text: String)
signal room_list_received(rooms: Array)
signal joined_room(room: Dictionary)
signal remote_pose_received(player_id: String, player_name: String, position: Vector3)
signal remote_player_joined(player_id: String, player_name: String)
signal remote_player_left(player_id: String)

const SERVER_URL := "wss://haunted-tag-multiplayer.onrender.com"
var socket := WebSocketPeer.new()
var connected := false
var player_id := ""
var player_name := "Player"
var room_code := ""
var _pose_timer := 0.0

func _process(delta: float) -> void:
    if socket.get_ready_state() == WebSocketPeer.STATE_CONNECTING or socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
        socket.poll()
    var state := socket.get_ready_state()
    if state == WebSocketPeer.STATE_OPEN and not connected:
        connected = true
        status_changed.emit("Connected")
    elif state == WebSocketPeer.STATE_CLOSED and connected:
        connected = false
        status_changed.emit("Disconnected")
    while socket.get_available_packet_count() > 0:
        var packet := socket.get_packet()
        var parsed: Variant = JSON.parse_string(packet.get_string_from_utf8())
        if parsed is Dictionary:
            _handle_message(parsed)
    if connected and room_code != "":
        _pose_timer += delta
        if _pose_timer >= 0.10:
            _pose_timer = 0.0
            var rig := get_tree().get_first_node_in_group("player") as Node3D
            if rig:
                _send({"type":"pose","position":{"x":rig.global_position.x,"y":rig.global_position.y,"z":rig.global_position.z}})

func connect_server() -> void:
    if socket.get_ready_state() == WebSocketPeer.STATE_OPEN or socket.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
        return
    socket = WebSocketPeer.new()
    var error := socket.connect_to_url(SERVER_URL)
    if error != OK:
        status_changed.emit("Could not connect")
    else:
        status_changed.emit("Connecting...")

func set_name(value: String) -> void:
    player_name = value.strip_edges().substr(0, 16)
    if player_name.is_empty():
        player_name = "Player"

func request_public_rooms() -> void:
    _send({"type":"list"})

func join_public() -> void:
    _send({"type":"join_public","name":player_name})

func create_private() -> void:
    _send({"type":"create","name":player_name})

func join_private(code: String) -> void:
    _send({"type":"join","name":player_name,"code":code.strip_edges().to_upper()})

func _send(data: Dictionary) -> void:
    if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
        socket.send_text(JSON.stringify(data))

func _handle_message(msg: Dictionary) -> void:
    match str(msg.get("type","")):
        "welcome":
            player_id = str(msg.get("id",""))
            status_changed.emit("Connected")
        "room_list":
            room_list_received.emit(msg.get("rooms", []))
        "joined":
            room_code = str(msg.get("room", {}).get("code",""))
            joined_room.emit(msg)
            status_changed.emit("In room " + room_code)
        "pose":
            var p: Dictionary = msg.get("position", {})
            remote_pose_received.emit(str(msg.get("id","")), str(msg.get("name","Player")), Vector3(float(p.get("x",0)),float(p.get("y",0)),float(p.get("z",0))))
        "player_joined":
            remote_player_joined.emit(str(msg.get("id","")), str(msg.get("name","Player")))
        "player_left":
            remote_player_left.emit(str(msg.get("id","")))
        "error":
            status_changed.emit(str(msg.get("reason","Server error")))
