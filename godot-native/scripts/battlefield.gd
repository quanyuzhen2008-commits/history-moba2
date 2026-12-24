extends Node3D

const MAP_SIZE := 720.0
const CHUNK_SIZE := 90.0
const CHUNKS_PER_AXIS := 8
const CELLS_PER_CHUNK := 24

var camera: Camera3D
var soldier: Node3D
var selected_unit: Node3D
var move_vector := Vector2.ZERO
var camera_dragging := false
var last_pointer := Vector2.ZERO
var camera_yaw := 0.72
var camera_pitch := 0.78
var camera_distance := 250.0
var paused := false
var crater_data: Array[Dictionary] = []
var terrain_material: StandardMaterial3D
var stone_material: StandardMaterial3D
var ui_label: Label

func _ready() -> void:
    _seed_battlefield()
    _setup_materials()
    _setup_environment()
    _setup_camera()
    _setup_ui()
    await _build_terrain()
    _spawn_initial_units()
    _spawn_battlefield_landmarks()
    _update_camera()
    ui_label.text = "普通战场 · 原生引擎测试 | 地形与单位已部署"

func _seed_battlefield() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 20261224
    for i in range(115):
        var x := rng.randf_range(-330.0, 330.0)
        var z := rng.randf_range(-330.0, 330.0)
        if abs(z) < 22.0 and abs(x) < 125.0:
            x += 150.0
        crater_data.append({"x": x, "z": z, "r": rng.randf_range(5.2, 10.6), "depth": rng.randf_range(1.0, 2.0)})

func _setup_materials() -> void:
    terrain_material = StandardMaterial3D.new()
    terrain_material.albedo_color = Color(0.43, 0.45, 0.36)
    var dirt := load("res://assets/textures/dirt_diff_2k.jpg") as Texture2D
    var normal := load("res://assets/textures/dirt_nor_dx_2k.jpg") as Texture2D
    var rough := load("res://assets/textures/dirt_rough_2k.jpg") as Texture2D
    if dirt:
        terrain_material.albedo_texture = dirt
        terrain_material.uv1_scale = Vector3(14, 14, 1)
    if normal:
        terrain_material.normal_enabled = true
        terrain_material.normal_texture = normal
    if rough:
        terrain_material.roughness_texture = rough
    terrain_material.roughness = 0.95
    stone_material = StandardMaterial3D.new()
    stone_material.albedo_color = Color(0.35, 0.36, 0.34)
    stone_material.roughness = 0.96

func _setup_environment() -> void:
    var world := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.24, 0.31, 0.36)
    sky_material.sky_horizon_color = Color(0.66, 0.68, 0.62)
    sky_material.ground_bottom_color = Color(0.16, 0.17, 0.15)
    sky_material.ground_horizon_color = Color(0.47, 0.48, 0.43)
    sky.sky_material = sky_material
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.62, 0.65, 0.60)
    env.ambient_light_energy = 0.65
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    world.environment = env
    add_child(world)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-52, -28, 0)
    sun.light_energy = 1.15
    sun.shadow_enabled = true
    sun.directional_shadow_max_distance = 180.0
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
    add_child(sun)

func _setup_camera() -> void:
    camera = Camera3D.new()
    camera.current = true
    camera.fov = 52.0
    add_child(camera)

func _setup_ui() -> void:
    var layer := CanvasLayer.new()
    layer.process_mode = Node.PROCESS_MODE_ALWAYS
    add_child(layer)
    var panel := PanelContainer.new()
    panel.position = Vector2(14, 14)
    panel.custom_minimum_size = Vector2(440, 64)
    layer.add_child(panel)
    ui_label = Label.new()
    ui_label.text = "普通战场 · Godot 原生迁移测试"
    ui_label.add_theme_font_size_override("font_size", 20)
    panel.add_child(ui_label)
    var controls := HBoxContainer.new()
    controls.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
    controls.offset_left = 14
    controls.offset_right = -14
    controls.offset_top = -84
    controls.offset_bottom = -14
    controls.add_theme_constant_override("separation", 10)
    layer.add_child(controls)
    _add_move_button(controls, "前进", Vector2.UP)
    _add_move_button(controls, "后退", Vector2.DOWN)
    _add_move_button(controls, "左移", Vector2.LEFT)
    _add_move_button(controls, "右移", Vector2.RIGHT)
    var pause_button := Button.new()
    pause_button.text = "暂停"
    pause_button.custom_minimum_size = Vector2(112, 64)
    pause_button.pressed.connect(_toggle_pause)
    controls.add_child(pause_button)

func _add_move_button(parent: HBoxContainer, caption: String, direction: Vector2) -> void:
    var button := Button.new()
    button.text = caption
    button.custom_minimum_size = Vector2(112, 64)
    button.button_down.connect(func(): move_vector = direction)
    button.button_up.connect(func(): move_vector = Vector2.ZERO)
    parent.add_child(button)

func _toggle_pause() -> void:
    paused = not paused
    get_tree().paused = paused
    if ui_label:
        ui_label.text = "演示已暂停" if paused else "普通战场 · 原生引擎测试"

func _terrain_height(x: float, z: float) -> float:
    var height := 0.22 * sin(x * 0.018) * cos(z * 0.021)
    for crater in crater_data:
        var distance := Vector2(x - crater.x, z - crater.z).length()
        if distance < crater.r:
            var t: float = distance / float(crater.r)
            height = minf(height, -crater.depth * pow(1.0 - t * t, 1.35))
        elif distance < crater.r * 1.28:
            var rim_t: float = (distance - float(crater.r)) / (float(crater.r) * 0.28)
            height = maxf(height, 0.16 * sin(PI * rim_t))
    var trench_distance := _distance_to_trench(x, z)
    if trench_distance < 4.2:
        height = minf(height, -1.15 * (1.0 - pow(trench_distance / 4.2, 2.0)))
    elif trench_distance < 6.0:
        height = maxf(height, 0.22)
    return height

func _distance_to_trench(x: float, z: float) -> float:
    var routes := [
        [Vector2(-260, -70), Vector2(-245, -70), Vector2(-245, -52), Vector2(-210, -52), Vector2(-210, -34), Vector2(-178, -34), Vector2(-178, -12), Vector2(-145, -12), Vector2(-145, 8), Vector2(-110, 8), Vector2(-110, 28), Vector2(-72, 28), Vector2(-72, 48), Vector2(-36, 48), Vector2(-36, 68), Vector2(4, 68), Vector2(4, 88), Vector2(42, 88), Vector2(42, 108), Vector2(78, 108), Vector2(78, 126), Vector2(116, 126)],
        [Vector2(150, -180), Vector2(150, -160), Vector2(176, -160), Vector2(176, -140), Vector2(205, -140), Vector2(205, -118), Vector2(236, -118), Vector2(236, -96), Vector2(265, -96), Vector2(265, -74), Vector2(292, -74)],
        [Vector2(-300, 150), Vector2(-280, 150), Vector2(-280, 170), Vector2(-250, 170), Vector2(-250, 190), Vector2(-220, 190), Vector2(-220, 210), Vector2(-190, 210), Vector2(-190, 230)]
    ]
    var p := Vector2(x, z)
    var best := 99999.0
    for points in routes:
        for i in range(points.size() - 1):
            var a: Vector2 = points[i]
            var b: Vector2 = points[i + 1]
            var segment := b - a
            var length_sq := segment.length_squared()
            var t := clampf((p - a).dot(segment) / length_sq, 0.0, 1.0)
            best = minf(best, p.distance_to(a + segment * t))
    return best

func _build_terrain() -> void:
    var slab := MeshInstance3D.new()
    var slab_mesh := BoxMesh.new()
    slab_mesh.size = Vector3(MAP_SIZE, 5.0, MAP_SIZE)
    slab.mesh = slab_mesh
    slab.position.y = -4.0
    slab.material_override = stone_material
    add_child(slab)
    var chunk_jobs: Array[Vector2i] = []
    for z in range(CHUNKS_PER_AXIS):
        for x in range(CHUNKS_PER_AXIS):
            chunk_jobs.append(Vector2i(x, z))
    chunk_jobs.sort_custom(func(a: Vector2i, b: Vector2i):
        return Vector2(a.x - 3.5, a.y - 3.5).length_squared() < Vector2(b.x - 3.5, b.y - 3.5).length_squared()
    )
    for chunk in chunk_jobs:
        _create_terrain_chunk(chunk.x, chunk.y)
        await get_tree().process_frame

func _create_terrain_chunk(cx: int, cz: int) -> void:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var start_x := -MAP_SIZE * 0.5 + float(cx) * CHUNK_SIZE
    var start_z := -MAP_SIZE * 0.5 + float(cz) * CHUNK_SIZE
    var step := CHUNK_SIZE / float(CELLS_PER_CHUNK)
    for z in range(CELLS_PER_CHUNK):
        for x in range(CELLS_PER_CHUNK):
            var x0 := start_x + x * step
            var x1 := x0 + step
            var z0 := start_z + z * step
            var z1 := z0 + step
            var a := Vector3(x0, _terrain_height(x0, z0), z0)
            var b := Vector3(x1, _terrain_height(x1, z0), z0)
            var c := Vector3(x0, _terrain_height(x0, z1), z1)
            var d := Vector3(x1, _terrain_height(x1, z1), z1)
            _add_terrain_vertex(surface, a, Vector2(float(x) / CELLS_PER_CHUNK, float(z) / CELLS_PER_CHUNK))
            _add_terrain_vertex(surface, c, Vector2(float(x) / CELLS_PER_CHUNK, float(z + 1) / CELLS_PER_CHUNK))
            _add_terrain_vertex(surface, b, Vector2(float(x + 1) / CELLS_PER_CHUNK, float(z) / CELLS_PER_CHUNK))
            _add_terrain_vertex(surface, b, Vector2(float(x + 1) / CELLS_PER_CHUNK, float(z) / CELLS_PER_CHUNK))
            _add_terrain_vertex(surface, c, Vector2(float(x) / CELLS_PER_CHUNK, float(z + 1) / CELLS_PER_CHUNK))
            _add_terrain_vertex(surface, d, Vector2(float(x + 1) / CELLS_PER_CHUNK, float(z + 1) / CELLS_PER_CHUNK))
    surface.generate_normals()
    var mesh_instance := MeshInstance3D.new()
    mesh_instance.mesh = surface.commit()
    mesh_instance.material_override = terrain_material
    add_child(mesh_instance)

func _add_terrain_vertex(surface: SurfaceTool, point: Vector3, uv: Vector2) -> void:
    surface.set_uv(uv)
    surface.add_vertex(point)

func _load_model(file_name: String, position: Vector3, scale_value: Vector3) -> Node3D:
    var path := "res://assets/models/" + file_name
    var packed := load(path) as PackedScene
    if packed == null:
        push_warning("Model unavailable: " + path)
        return null
    var instance := packed.instantiate() as Node3D
    if instance == null:
        return null
    instance.position = position
    instance.scale = scale_value
    add_child(instance)

    # Normalize different GLB authoring scales so imported assets do not appear microscopic or enormous.
    var desired_size := Vector3(3.0, 2.8, 6.2)
    match file_name:
        "infantry-soldier.glb":
            desired_size = Vector3(0.9, 1.9, 0.9)
        "main-battle-tank.glb":
            desired_size = Vector3(3.2, 2.8, 6.8)
        "tracked-ifv.glb":
            desired_size = Vector3(2.8, 2.7, 6.0)
        "ruined-apartment-shell.glb":
            desired_size = Vector3(26.0, 16.0, 20.0)
        "military-guard-tower.glb":
            desired_size = Vector3(5.0, 13.0, 5.0)
        "timber-sandbag-bunker.glb":
            desired_size = Vector3(8.0, 3.2, 6.0)
    var combined_bounds := AABB()
    var has_bounds := false
    for visual in instance.find_children("*", "VisualInstance3D", true, false):
        var visual_instance := visual as VisualInstance3D
        var visual_bounds: AABB = visual_instance.global_transform * visual_instance.get_aabb()
        if not has_bounds:
            combined_bounds = visual_bounds
            has_bounds = true
        else:
            combined_bounds = combined_bounds.merge(visual_bounds)
    if has_bounds and combined_bounds.size.length() > 0.001:
        var factor := minf(
            desired_size.x / maxf(combined_bounds.size.x, 0.001),
            minf(desired_size.y / maxf(combined_bounds.size.y, 0.001), desired_size.z / maxf(combined_bounds.size.z, 0.001))
        )
        var old_y := instance.position.y
        instance.scale *= factor
        instance.position.y -= (combined_bounds.position.y - old_y) * factor
    return instance

func _spawn_initial_units() -> void:
    soldier = _load_model("infantry-soldier.glb", Vector3(-10, 0.15, -10), Vector3.ONE)
    selected_unit = soldier
    _load_model("main-battle-tank.glb", Vector3(-18, 0.15, -12), Vector3.ONE)
    _load_model("tracked-ifv.glb", Vector3(18, 0.15, 12), Vector3.ONE)
    if soldier == null:
        var fallback := MeshInstance3D.new()
        fallback.mesh = CapsuleMesh.new()
        fallback.position = Vector3(-10, 1.0, -10)
        add_child(fallback)
        soldier = fallback
        selected_unit = fallback

func _spawn_battlefield_landmarks() -> void:
    _load_model("ruined-apartment-shell.glb", Vector3(-75, 0.0, -65), Vector3.ONE)
    _load_model("military-guard-tower.glb", Vector3(95, 0.0, -90), Vector3.ONE)
    _load_model("timber-sandbag-bunker.glb", Vector3(-120, 0.0, 75), Vector3.ONE)

func _update_camera() -> void:
    if camera == null:
        return
    var target := Vector3.ZERO
    if selected_unit:
        target = selected_unit.global_position
    var horizontal := camera_distance * cos(camera_pitch)
    camera.position = target + Vector3(sin(camera_yaw) * horizontal, camera_distance * sin(camera_pitch), cos(camera_yaw) * horizontal)
    camera.look_at(target + Vector3(0, 1.5, 0), Vector3.UP)

func _process(delta: float) -> void:
    if paused:
        return
    if soldier and move_vector.length() > 0.05:
        var direction := Vector3(move_vector.x, 0, move_vector.y).normalized()
        soldier.position += direction * 5.0 * delta
        soldier.position.x = clampf(soldier.position.x, -350, 350)
        soldier.position.z = clampf(soldier.position.z, -350, 350)
    _update_camera()

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventScreenTouch:
        camera_dragging = event.pressed
        last_pointer = event.position
    elif event is InputEventScreenDrag and camera_dragging:
        var drag_delta: Vector2 = event.position - last_pointer
        last_pointer = event.position
        camera_yaw -= drag_delta.x * 0.004
        camera_pitch = clampf(camera_pitch + drag_delta.y * 0.003, 0.22, 1.25)
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP:
            camera_distance = maxf(35.0, camera_distance - 18.0)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            camera_distance = minf(420.0, camera_distance + 18.0)
    elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        camera_yaw -= event.relative.x * 0.004
        camera_pitch = clampf(camera_pitch + event.relative.y * 0.003, 0.22, 1.25)
    elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
        _toggle_pause()
