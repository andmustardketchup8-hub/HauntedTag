extends Node3D

const SCREEN_WIDTH := 900
var screen_label: Label3D
var status_label: Label3D
var name_label: Label3D
var code_label: Label3D
var typed_name := "Player"
var typed_code := ""
var active := false
var _last_status := ""
var code_entry_mode := false

func _ready() -> void:
    _build_computer()
    MultiplayerClient.status_changed.connect(_on_status)
    MultiplayerClient.joined_room.connect(_on_joined)
    MultiplayerClient.room_list_received.connect(_on_rooms)

func _process(_delta: float) -> void:
    if Input.is_key_pressed(KEY_F1) and not active:
        active = true
        _refresh_screen()
    if active and Input.is_key_pressed(KEY_ESCAPE):
        active = false
        _refresh_screen()

func _unhandled_input(event: InputEvent) -> void:
    if not active:
        if event is InputEventKey and event.pressed and event.keycode == KEY_E:
            active = true
            _refresh_screen()
        return
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_ESCAPE:
            active = false
        elif event.keycode == KEY_BACKSPACE:
            if code_entry_mode:
                typed_code = typed_code.left(-1)
            else:
                typed_name = typed_name.left(-1)
        elif event.keycode == KEY_ENTER:
            MultiplayerClient.set_name(typed_name)
            if not MultiplayerClient.connected:
                MultiplayerClient.connect_server()
            elif code_entry_mode:
                MultiplayerClient.join_private(typed_code)
        elif event.keycode == KEY_P:
            MultiplayerClient.set_name(typed_name)
            if MultiplayerClient.connected:
                MultiplayerClient.join_public()
            else:
                MultiplayerClient.connect_server()
                _last_status = "Connect first, then press P"
        elif event.keycode == KEY_C:
            MultiplayerClient.set_name(typed_name)
            if MultiplayerClient.connected:
                MultiplayerClient.create_private()
            else:
                MultiplayerClient.connect_server()
                _last_status = "Connect first, then press C"
        elif event.keycode == KEY_J:
            code_entry_mode = true
            _last_status = "Type private room code, then ENTER"
        elif event.keycode == KEY_N:
            code_entry_mode = false
            _last_status = "Type your player name"
        elif event.keycode == KEY_SPACE and not code_entry_mode:
            typed_name += " "
        elif event.unicode > 0:
            var character := String.chr(event.unicode)
            if character.is_valid_identifier() or character.is_valid_int() or character == " " or character == "_":
                if code_entry_mode and typed_code.length() < 8:
                    typed_code += character.to_upper()
                elif not code_entry_mode and typed_name.length() < 16:
                    typed_name += character
        _refresh_screen()

func _build_computer() -> void:
    position = Vector3(0.0, 0.0, -3.0)
    var desk := MeshInstance3D.new()
    var desk_mesh := BoxMesh.new()
    desk_mesh.size = Vector3(2.4, 0.16, 1.2)
    desk.mesh = desk_mesh
    desk.position.y = 0.9
    desk.material_override = _mat(Color(0.12,0.10,0.085))
    add_child(desk)
    var monitor := MeshInstance3D.new()
    var monitor_mesh := BoxMesh.new()
    monitor_mesh.size = Vector3(1.45, 0.92, 0.10)
    monitor.mesh = monitor_mesh
    monitor.position = Vector3(0,1.55,-0.20)
    monitor.material_override = _mat(Color(0.025,0.035,0.045))
    add_child(monitor)
    var screen := Label3D.new()
    screen.name = "ComputerScreen"
    screen.text = "HAUNTED TAG  //  SERVER TERMINAL\nPress E to use\n"
    screen.font_size = 32
    screen.pixel_size = 0.004
    screen.position = Vector3(0,1.56,-0.145)
    screen.modulate = Color(0.25,1.0,0.65)
    screen.no_depth_test = true
    add_child(screen)
    screen_label = screen
    var keyboard := MeshInstance3D.new()
    var keyboard_mesh := BoxMesh.new()
    keyboard_mesh.size = Vector3(0.95,0.06,0.36)
    keyboard.mesh = keyboard_mesh
    keyboard.position = Vector3(0,1.02,0.18)
    keyboard.material_override = _mat(Color(0.035,0.045,0.055))
    add_child(keyboard)
    for row in range(3):
        for col in range(10):
            var key := MeshInstance3D.new()
            var key_mesh := BoxMesh.new()
            key_mesh.size = Vector3(0.075,0.035,0.075)
            key.mesh = key_mesh
            key.position = Vector3(-0.40 + float(col)*0.088,1.07,0.07 + float(row)*0.09)
            key.material_override = _mat(Color(0.18,0.20,0.23))
            add_child(key)
    var stem := MeshInstance3D.new()
    var stem_mesh := BoxMesh.new()
    stem_mesh.size = Vector3(0.12,0.48,0.12)
    stem.mesh = stem_mesh
    stem.position = Vector3(0,1.19,-0.2)
    stem.material_override = _mat(Color(0.08,0.09,0.10))
    add_child(stem)
    _refresh_screen()

func _mat(color: Color) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = color
    m.metallic = 0.15
    m.roughness = 0.55
    return m

func _refresh_screen() -> void:
    if not is_instance_valid(screen_label):
        return
    var state := "ONLINE" if MultiplayerClient.connected else "OFFLINE"
    var lines := "HAUNTED TAG  //  SERVER TERMINAL\n"
    lines += "Status: " + state + "  " + _last_status + "\n"
    lines += "Name: " + typed_name + "_\n"
    lines += "Private code: " + typed_code + "\n\n"
    lines += "[ENTER] Connect   [E] Use / close\n"
    lines += "[P] Join public   [C] Create private\n"
    lines += "[J] Join private code\n"
    lines += "Type using a connected keyboard while terminal is open."
    screen_label.text = lines

func _on_status(text: String) -> void:
    _last_status = text
    _refresh_screen()

func _on_joined(data: Dictionary) -> void:
    var room: Dictionary = data.get("room", {})
    _last_status = "Room " + str(room.get("code","")) + " (" + str(room.get("count",1)) + " players)"
    _refresh_screen()

func _on_rooms(rooms: Array) -> void:
    _last_status = str(rooms.size()) + " public rooms available"
    _refresh_screen()
