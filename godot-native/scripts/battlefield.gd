extends Node3D

# 普通前线 Godot 原生移植 0.101
# 地图、单位控制、载具、移动、AI 与交战由本场景统一管理。
const MAP_SIZE := 720.0
const CHUNK_SIZE := 90.0
const CHUNKS_PER_AXIS := 8
const CELLS_PER_CHUNK := 48
const TEAM_RU := 0
const TEAM_UA := 1
const UNIT_SPATIAL_CELL_SIZE := 16.0
const TRENCH_SPATIAL_CELL_SIZE := 16.0
const TRENCH_QUERY_MARGIN := 16.0
const TERRAIN_BUILD_BUDGET_USEC := 2200
const UNIT_SPATIAL_REBUILD_INTERVAL := 0.10

var camera: Camera3D
var first_person_weapon_root: Node3D
var selected_unit: CharacterBody3D
var mounted_vehicle: CharacterBody3D
var mounted_soldier: CharacterBody3D
var crew_camera := false
var first_person_camera := true
var units: Array[Dictionary] = []
var unit_spatial_grid: Dictionary = {}
var camera_visibility_signature := ""
var projectiles: Array[Dictionary] = []
var impact_effects: Array[Dictionary] = []
var crater_data: Array[Dictionary] = []
var crater_spatial_index: Dictionary = {}
var cover_positions: Array[Vector3] = []
var trench_routes_cache: Array = []
var trench_segment_grid: Dictionary = {}
var mission_panel: PanelContainer
var mission_deployment := true
var mission_phase := "部署阶段"
var terrain_chunk_queue: Array[Vector2i] = []
var terrain_chunks_built: Dictionary = {}
var terrain_chunks_requested: Dictionary = {}
var terrain_chunk_build_state: Dictionary = {}
var detail_material_cache: Dictionary = {}
var unit_spatial_timer := 0.0
var terrain_worker_load: Array[int] = []
var terrain_worker_cursor := 0
var terrain_stream_timer := 0.0
var terrain_chunk_build_timer := 0.0
var terrain_chunks_total := CHUNKS_PER_AXIS * CHUNKS_PER_AXIS
var terrain_chunks_completed := 0
var squad_focus_target: CharacterBody3D
var squad_support_timer := 0.0
var terrain_material: ShaderMaterial
var stone_material: StandardMaterial3D
var road_material: StandardMaterial3D
var building_materials: Array[StandardMaterial3D] = []
var dirt_albedo_texture: Texture2D
var dirt_roughness_texture: Texture2D
var tank_triplanar_shader: Shader
var ui_label: Label
var unit_label: Label
var move_vector := Vector2.ZERO
var camera_dragging := false
var move_stick_active := false
var move_stick_origin := Vector2.ZERO
var move_stick_knob: Panel
var touch_moved := false
var last_pointer := Vector2.ZERO
var camera_yaw := 0.72
var camera_pitch := 0.0
var camera_distance := 155.0
var paused := false
var direct_control := true
var squad_command := false
var squad_stance := 0 # 0 advance, 1 hold, 2 fallback
var battle_result := ""
var camera_mode := 0
var loadout_panel: PanelContainer
var loadout_status: Label
var ammo_row_ui: HBoxContainer
var weapon_row_ui: VBoxContainer
var garage_controls_ui: VBoxContainer
var minimap_panel: PanelContainer
var minimap_canvas: Control
var minimap_markers: Array[ColorRect] = []
var first_person_reticle: Label
var fire_cooldown := 0.0
var hud_refresh_timer := 0.0
# FPS player state: hold-to-fire, aim, stance, sprint and jump.
var fire_held := false
var aiming_down_sights := false
var player_crouched := false
var player_sprinting := false
var player_vertical_speed := 0.0
var player_jump_requested := false
var player_recoil := 0.0
var player_recoil_pitch := 0.0
var player_base_fov := 78.0
var weapon_cycle_index := 0
var mobile_look_sensitivity := 0.0042
var cover_check_timer := 0.0
var player_in_cover := false
var ai_scan_interval := 0.35
var minimap_refresh_timer := 0.0
var elapsed := 0.0
var rng := RandomNumberGenerator.new()
var prebattle_menu: CanvasLayer
var match_config: Dictionary = {}
var player_team := TEAM_RU

func _ready() -> void:
    _setup_materials()
    _setup_environment()
    _setup_camera()
    _setup_ui()
    mission_deployment = true
    mission_phase = "赛前设置"
    if mission_panel:
        mission_panel.visible = false
    if loadout_panel:
        loadout_panel.visible = false
    prebattle_menu = load("res://scripts/prebattle_menu.gd").new()
    prebattle_menu.name = "PreBattleMenu"
    add_child(prebattle_menu)
    prebattle_menu.connect("setup_confirmed", Callable(self, "_on_prebattle_setup_confirmed"))
    prebattle_menu.connect("faction_selected", Callable(self, "_on_prebattle_faction_selected"))
    prebattle_menu.connect("deploy_requested", Callable(self, "_on_prebattle_deploy_requested"))


func _on_prebattle_setup_confirmed(config: Dictionary) -> void:
    match_config = config.duplicate(true)
    var map_index := int(match_config.get("map_index", 0))
    rng.seed = 20261224 + map_index * 7919
    _seed_battlefield()
    trench_routes_cache = _trench_routes()
    _build_trench_spatial_index()
    var difficulty_index := int(match_config.get("difficulty_index", 0))
    ai_scan_interval = 0.35 if difficulty_index == 0 else 0.28 if difficulty_index == 1 else 0.20
    if prebattle_menu:
        prebattle_menu.call("show_loading", "正在生成 " + String(match_config.get("map_name", "东欧城镇")) + " …")
    await _build_terrain()
    _build_roads()
    await _build_town()
    _build_vegetation()
    _build_trench_details()
    _spawn_landmark_models()
    if mission_panel:
        mission_panel.visible = false
    if loadout_panel:
        loadout_panel.visible = false
    if prebattle_menu:
        prebattle_menu.call("show_faction_selection")


func _on_prebattle_faction_selected(team: int) -> void:
    player_team = team
    weapon_cycle_index = 0
    camera_yaw = 0.0 if player_team == TEAM_RU else PI
    camera_pitch = 0.0
    _spawn_units()
    _apply_faction_weapon_filter()
    _initialize_terrain_workers()
    direct_control = true
    first_person_camera = true
    camera.fov = player_base_fov
    if is_instance_valid(selected_unit):
        _set_weapon_profile(_default_weapon_for_team(player_team))
    _update_camera()
    _refresh_hud()


func _on_prebattle_deploy_requested(weapon_name: String, attachments: Array) -> void:
    if not is_instance_valid(selected_unit):
        return
    _set_weapon_profile(weapon_name)
    for attachment in attachments:
        _toggle_attachment(String(attachment))
    if prebattle_menu:
        prebattle_menu.visible = false
    direct_control = true
    first_person_camera = true
    camera.fov = player_base_fov
    _update_camera()
    if ui_label:
        ui_label.text = "普通前线 0.101 · %s · %s · 战斗开始" % [String(match_config.get("map_name", "东欧城镇")), "俄罗斯阵营" if player_team == TEAM_RU else "乌克兰阵营"]
    _begin_mission()


func _allowed_weapons_for_team(team: int) -> Array[String]:
    if team == TEAM_RU:
        return ["AK-12", "AK-74M", "RPK-16", "SVD", "VSS", "PKM"]
    return ["M4A1", "HK416", "SCAR-L", "M249", "M110", "G36", "AUG"]


func _default_weapon_for_team(team: int) -> String:
    return "AK-12" if team == TEAM_RU else "M4A1"


func _apply_faction_weapon_filter() -> void:
    if not weapon_row_ui:
        return
    var allowed := _allowed_weapons_for_team(player_team)
    var all_profiles := ["AK-12", "AK-74M", "M4A1", "HK416", "SCAR-L", "PKM", "SVD", "M249", "RPK-16", "M110", "VSS", "G36", "AUG", "MP5", "MG3"]
    for node in weapon_row_ui.find_children("*", "Button", true, false):
        var button := node as Button
        if all_profiles.has(button.text):
            button.visible = allowed.has(button.text)

func _seed_battlefield() -> void:
    for i in range(150):
        var x := rng.randf_range(-330.0, 330.0)
        var z := rng.randf_range(-330.0, 330.0)
        if absf(z) < 22.0 and absf(x) < 125.0:
            x += 150.0
        var crater := {"x": x, "z": z, "r": rng.randf_range(5.2, 10.6), "depth": rng.randf_range(1.0, 2.0)}
        crater_data.append(crater)
        var reach := float(crater.r) * 1.28
        var min_cell := Vector2i(floori((x - reach) / 32.0), floori((z - reach) / 32.0))
        var max_cell := Vector2i(floori((x + reach) / 32.0), floori((z + reach) / 32.0))
        for cell_z in range(min_cell.y, max_cell.y + 1):
            for cell_x in range(min_cell.x, max_cell.x + 1):
                var cell := Vector2i(cell_x, cell_z)
                if not crater_spatial_index.has(cell):
                    crater_spatial_index[cell] = []
                crater_spatial_index[cell].append(crater)

func _load_visual_texture(resource_path: String) -> Texture2D:
    if not ResourceLoader.exists(resource_path):
        push_error("[TEXTURE-CHECK] Missing required visual texture: " + resource_path)
        return null
    var texture := load(resource_path) as Texture2D
    if texture == null:
        push_error("[TEXTURE-CHECK] Failed to import visual texture: " + resource_path)
        return null
    var dimensions := Vector2i(texture.get_width(), texture.get_height())
    if dimensions.x < 4096 or dimensions.y < 4096:
        push_error("[TEXTURE-CHECK] Texture below 4K requirement: %s (%dx%d)" % [resource_path, dimensions.x, dimensions.y])
        return null
    print("[TEXTURE-CHECK] Loaded 4K texture: %s (%dx%d)" % [resource_path, dimensions.x, dimensions.y])
    return texture


func _setup_materials() -> void:
    # Fully offline procedural soil shader: the native project does not ship
    # the optional external dirt image set, so the battlefield must never fall
    # back to a pale untextured plane.
    terrain_material = ShaderMaterial.new()
    var ground_shader := Shader.new()
    ground_shader.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
varying vec3 world_pos;
varying vec3 ground_tint;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float value_noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float fbm(vec2 p) {
    float value = 0.0;
    float amplitude = 0.55;
    for (int i = 0; i < 4; i++) {
        value += value_noise(p) * amplitude;
        p *= 2.03;
        amplitude *= 0.48;
    }
    return value;
}
void vertex() {
    vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
    world_pos = wp.xyz;
    ground_tint = COLOR.rgb;
}
void fragment() {
    vec2 p = world_pos.xz;
    float broad = fbm(p * 0.075);
    float medium = fbm(p * 0.72);
    float grain = value_noise(p * 7.5);
    float fine = value_noise(p * 24.0);
    float soil_mask = smoothstep(-0.035, 0.085, ground_tint.r - ground_tint.g);
    vec3 grass_base = vec3(0.19, 0.245, 0.125);
    vec3 soil_base = vec3(0.30, 0.205, 0.125);
    vec3 base = mix(grass_base, soil_base, soil_mask);
    base = mix(base * 0.78, base * 1.22, broad);
    base *= 0.82 + medium * 0.34;
    base *= 0.91 + grain * 0.18;
    base += vec3(0.035, 0.026, 0.016) * (fine - 0.5);
    base = mix(base, ground_tint, 0.20);
    ALBEDO = clamp(base, vec3(0.035), vec3(0.62));
    ROUGHNESS = 0.97;
    METALLIC = 0.0;
}
"""
    terrain_material.shader = ground_shader
    var dirt := _load_visual_texture("res://assets/textures/dirt_diff_4k.jpg")
    var rough := _load_visual_texture("res://assets/textures/dirt_rough_4k.jpg")
    dirt_albedo_texture = dirt
    dirt_roughness_texture = rough
    tank_triplanar_shader = Shader.new()
    tank_triplanar_shader.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(0.32, 0.36, 0.25, 1.0);
uniform float texture_scale = 0.82;
uniform float roughness_base = 0.72;
uniform float metallic_base = 0.12;
varying vec3 world_pos;
varying vec3 world_nrm;
void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_nrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment() {
    vec3 n = normalize(world_nrm);
    vec3 weights = pow(abs(n), vec3(4.0));
    weights /= max(weights.x + weights.y + weights.z, 0.0001);
    vec3 tex_x = texture(albedo_tex, world_pos.zy * texture_scale).rgb;
    vec3 tex_y = texture(albedo_tex, world_pos.xz * texture_scale).rgb;
    vec3 tex_z = texture(albedo_tex, world_pos.xy * texture_scale).rgb;
    vec3 surface_color = tex_x * weights.x + tex_y * weights.y + tex_z * weights.z;
    float rough_x = texture(roughness_tex, world_pos.zy * texture_scale).r;
    float rough_y = texture(roughness_tex, world_pos.xz * texture_scale).r;
    float rough_z = texture(roughness_tex, world_pos.xy * texture_scale).r;
    float surface_roughness = rough_x * weights.x + rough_y * weights.y + rough_z * weights.z;
    ALBEDO = tint.rgb * (0.72 + surface_color * 0.45);
    ROUGHNESS = clamp(roughness_base * (0.80 + surface_roughness * 0.40), 0.28, 1.0);
    METALLIC = metallic_base;
}
"""
    stone_material = _make_material(Color(0.31, 0.33, 0.31), 0.98)
    road_material = _make_material(Color(0.18, 0.19, 0.18), 0.98)
    var asphalt := _load_visual_texture("res://assets/textures/asphalt_01_diff_4k.jpg")
    var asphalt_normal := _load_visual_texture("res://assets/textures/asphalt_01_nor_dx_4k.jpg")
    var asphalt_rough := _load_visual_texture("res://assets/textures/asphalt_01_rough_4k.jpg")
    if asphalt:
        road_material.albedo_texture = asphalt
        road_material.uv1_scale = Vector3(30, 30, 1)
    if asphalt_normal:
        road_material.normal_enabled = true
        road_material.normal_texture = asphalt_normal
        road_material.normal_scale = 1.15
    if asphalt_rough:
        road_material.roughness_texture = asphalt_rough
    var concrete_diff := _load_visual_texture("res://assets/textures/concrete_diff_4k.jpg")
    var concrete_normal := _load_visual_texture("res://assets/textures/concrete_nor_dx_4k.jpg")
    var concrete_rough := _load_visual_texture("res://assets/textures/concrete_rough_4k.jpg")
    for color in [Color(0.39, 0.34, 0.28), Color(0.43, 0.39, 0.32), Color(0.34, 0.32, 0.29), Color(0.48, 0.43, 0.35)]:
        var facade := _make_material(color, 0.96)
        if concrete_diff:
            facade.albedo_texture = concrete_diff
            facade.uv1_scale = Vector3(3.2, 3.2, 1)
        if concrete_normal:
            facade.normal_enabled = true
            facade.normal_texture = concrete_normal
            facade.normal_scale = 1.2
        if concrete_rough:
            facade.roughness_texture = concrete_rough
        building_materials.append(facade)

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
    env.ambient_light_energy = 0.72
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_exposure = 1.0
    env.ambient_light_energy = 0.82
    # SSAO/SSIL are only supported by Forward+; Android Mobile renderer ignores them.
    # Keep the high-quality path on desktop without generating unsupported-feature warnings on mobile.
    if RenderingServer.get_current_rendering_method() == "forward_plus":
        env.ssao_enabled = true
        env.ssao_radius = 2.4
        env.ssao_intensity = 1.35
        env.ssao_power = 1.45
        env.ssil_enabled = true
        env.ssil_radius = 5.0
        env.ssil_intensity = 0.55
    env.glow_enabled = true
    env.glow_intensity = 0.32
    env.glow_strength = 0.72
    world.environment = env
    add_child(world)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-52, -28, 0)
    sun.light_energy = 1.2
    sun.shadow_enabled = true
    sun.directional_shadow_max_distance = 280.0
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    sun.directional_shadow_blend_splits = true
    sun.shadow_bias = 0.035
    sun.shadow_normal_bias = 1.2
    add_child(sun)

func _setup_camera() -> void:
    camera = Camera3D.new()
    camera.current = true
    camera.fov = player_base_fov
    add_child(camera)
    first_person_weapon_root = Node3D.new()
    first_person_weapon_root.name = "FirstPersonWeaponViewModel"
    first_person_weapon_root.position = Vector3(0.31, -0.29, -0.62)
    first_person_weapon_root.scale = Vector3(0.80, 0.80, 0.80)
    camera.add_child(first_person_weapon_root)

func _setup_ui() -> void:
    var layer := CanvasLayer.new()
    layer.process_mode = Node.PROCESS_MODE_ALWAYS
    add_child(layer)
    var panel := PanelContainer.new()
    panel.position = Vector2(14, 14)
    panel.custom_minimum_size = Vector2(520, 76)
    layer.add_child(panel)
    _style_tactical_panel(panel)
    var column := VBoxContainer.new()
    panel.add_child(column)
    ui_label = Label.new()
    ui_label.text = "普通前线 · 正在构建原生战场"
    ui_label.add_theme_font_size_override("font_size", 19)
    ui_label.add_theme_color_override("font_color", Color(0.90, 0.92, 0.86))
    column.add_child(ui_label)
    unit_label = Label.new()
    unit_label.text = "单位：0"
    unit_label.add_theme_color_override("font_color", Color(0.68, 0.76, 0.69))
    column.add_child(unit_label)
    var utility_row := HBoxContainer.new()
    utility_row.add_theme_constant_override("separation", 7)
    column.add_child(utility_row)
    var mission_button := Button.new()
    _style_icon_button(mission_button, "menu", "任务部署")
    mission_button.tooltip_text = "任务部署"
    mission_button.custom_minimum_size = Vector2(52, 48)
    mission_button.pressed.connect(_show_mission_panel)
    utility_row.add_child(mission_button)
    var loadout_button := Button.new()
    _style_icon_button(loadout_button, "loadout", "装备配置")
    loadout_button.tooltip_text = "装备配置"
    loadout_button.custom_minimum_size = Vector2(52, 48)
    loadout_button.pressed.connect(_show_loadout_panel)
    utility_row.add_child(loadout_button)
    var garage_button := Button.new()
    _style_icon_button(garage_button, "garage", "载具车库")
    garage_button.tooltip_text = "载具车库"
    garage_button.custom_minimum_size = Vector2(52, 48)
    garage_button.pressed.connect(_show_garage_panel)
    utility_row.add_child(garage_button)
    var camera_button := Button.new()
    _style_icon_button(camera_button, "camera", "切换镜头")
    camera_button.tooltip_text = "切换镜头"
    camera_button.custom_minimum_size = Vector2(52, 48)
    camera_button.pressed.connect(_cycle_camera_mode.bind(camera_button))
    utility_row.add_child(camera_button)
    var stance_button := Button.new()
    _style_icon_button(stance_button, "squad", "小队支援")
    stance_button.tooltip_text = "小队支援"
    stance_button.custom_minimum_size = Vector2(52, 48)
    stance_button.pressed.connect(_toggle_squad_command.bind(stance_button))
    utility_row.add_child(stance_button)
    first_person_reticle = Label.new()
    first_person_reticle.text = "＋"
    first_person_reticle.add_theme_font_size_override("font_size", 30)
    first_person_reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    first_person_reticle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    first_person_reticle.set_anchors_preset(Control.PRESET_CENTER)
    first_person_reticle.position = Vector2(-18, -22)
    first_person_reticle.size = Vector2(36, 44)
    first_person_reticle.visible = false
    layer.add_child(first_person_reticle)
    minimap_panel = PanelContainer.new()
    minimap_panel.anchor_left = 1.0
    minimap_panel.anchor_right = 1.0
    minimap_panel.offset_left = -174.0
    minimap_panel.offset_right = -14.0
    minimap_panel.offset_top = 14.0
    minimap_panel.offset_bottom = 174.0
    layer.add_child(minimap_panel)
    _style_tactical_panel(minimap_panel)
    minimap_canvas = Control.new()
    minimap_canvas.custom_minimum_size = Vector2(150, 150)
    minimap_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    minimap_canvas.clip_contents = true
    minimap_panel.add_child(minimap_canvas)
    var minimap_back := ColorRect.new()
    minimap_back.color = Color(0.17, 0.20, 0.16, 0.94)
    minimap_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    minimap_canvas.add_child(minimap_back)
    for marker_index in range(24):
        var marker := ColorRect.new()
        marker.size = Vector2(6, 6)
        marker.color = Color(0.18, 0.48, 0.95) if marker_index % 2 == 0 else Color(0.88, 0.20, 0.16)
        minimap_canvas.add_child(marker)
        minimap_markers.append(marker)
    loadout_panel = PanelContainer.new()
    loadout_panel.position = Vector2(14, 112)
    loadout_panel.custom_minimum_size = Vector2(330, 250)
    loadout_panel.visible = false
    layer.add_child(loadout_panel)
    _style_tactical_panel(loadout_panel)
    var loadout_column := VBoxContainer.new()
    loadout_panel.add_child(loadout_column)
    loadout_status = Label.new()
    loadout_status.text = "选择单位后配置装备或调用车库"
    loadout_column.add_child(loadout_status)
    ammo_row_ui = HBoxContainer.new()
    loadout_column.add_child(ammo_row_ui)
    _add_panel_button(ammo_row_ui, "标准弹", _set_loadout.bind("standard"))
    _add_panel_button(ammo_row_ui, "穿甲弹", _set_loadout.bind("ap"))
    _add_panel_button(ammo_row_ui, "高爆弹", _set_loadout.bind("he"))
    weapon_row_ui = VBoxContainer.new()
    loadout_column.add_child(weapon_row_ui)
    var rifle_row_one := HBoxContainer.new()
    weapon_row_ui.add_child(rifle_row_one)
    _add_panel_button(rifle_row_one, "AK-12", _set_weapon_profile.bind("AK-12"))
    _add_panel_button(rifle_row_one, "AK-74M", _set_weapon_profile.bind("AK-74M"))
    _add_panel_button(rifle_row_one, "M4A1", _set_weapon_profile.bind("M4A1"))
    var rifle_row_two := HBoxContainer.new()
    weapon_row_ui.add_child(rifle_row_two)
    _add_panel_button(rifle_row_two, "HK416", _set_weapon_profile.bind("HK416"))
    _add_panel_button(rifle_row_two, "SCAR-L", _set_weapon_profile.bind("SCAR-L"))
    _add_panel_button(rifle_row_two, "PKM", _set_weapon_profile.bind("PKM"))
    _add_panel_button(rifle_row_two, "SVD", _set_weapon_profile.bind("SVD"))
    var rifle_row_three := HBoxContainer.new()
    weapon_row_ui.add_child(rifle_row_three)
    _add_panel_button(rifle_row_three, "M249", _set_weapon_profile.bind("M249"))
    _add_panel_button(rifle_row_three, "RPK-16", _set_weapon_profile.bind("RPK-16"))
    _add_panel_button(rifle_row_three, "M110", _set_weapon_profile.bind("M110"))
    _add_panel_button(rifle_row_three, "VSS", _set_weapon_profile.bind("VSS"))
    var rifle_row_four := HBoxContainer.new()
    weapon_row_ui.add_child(rifle_row_four)
    _add_panel_button(rifle_row_four, "G36", _set_weapon_profile.bind("G36"))
    _add_panel_button(rifle_row_four, "AUG", _set_weapon_profile.bind("AUG"))
    _add_panel_button(rifle_row_four, "MP5", _set_weapon_profile.bind("MP5"))
    _add_panel_button(rifle_row_four, "MG3", _set_weapon_profile.bind("MG3"))
    var attachment_row_one := HBoxContainer.new()
    weapon_row_ui.add_child(attachment_row_one)
    _add_panel_button(attachment_row_one, "红点/全息", _toggle_attachment.bind("optic_1x"))
    _add_panel_button(attachment_row_one, "4倍镜", _toggle_attachment.bind("optic_4x"))
    _add_panel_button(attachment_row_one, "消音器", _toggle_attachment.bind("suppressor"))
    var attachment_row_two := HBoxContainer.new()
    weapon_row_ui.add_child(attachment_row_two)
    _add_panel_button(attachment_row_two, "垂直握把", _toggle_attachment.bind("vertical_grip"))
    _add_panel_button(attachment_row_two, "扩容弹匣", _toggle_attachment.bind("extended_mag"))
    var attachment_row_three := HBoxContainer.new()
    weapon_row_ui.add_child(attachment_row_three)
    _add_panel_button(attachment_row_three, "激光指示器", _toggle_attachment.bind("laser"))
    _add_panel_button(attachment_row_three, "两脚架", _toggle_attachment.bind("bipod"))
    _add_panel_button(attachment_row_three, "枪口制退器", _toggle_attachment.bind("compensator"))
    garage_controls_ui = VBoxContainer.new()
    loadout_column.add_child(garage_controls_ui)
    var garage_title := Label.new()
    garage_title.text = "载具车库 · 生成己方单位"
    garage_controls_ui.add_child(garage_title)
    var garage_row_one := HBoxContainer.new()
    garage_controls_ui.add_child(garage_row_one)
    _add_panel_button(garage_row_one, "步兵班", _spawn_garage_unit.bind("INFANTRY"))
    _add_panel_button(garage_row_one, "主战坦克", _spawn_garage_unit.bind("TANK"))
    var garage_row_two := HBoxContainer.new()
    garage_controls_ui.add_child(garage_row_two)
    _add_panel_button(garage_row_two, "步战车", _spawn_garage_unit.bind("IFV"))
    _add_panel_button(garage_row_two, "装甲运输车", _spawn_garage_unit.bind("APC"))
    var tank_variant_row := HBoxContainer.new()
    garage_controls_ui.add_child(tank_variant_row)
    _add_panel_button(tank_variant_row, "T-72B3", _spawn_garage_vehicle_variant.bind("T-72B3"))
    _add_panel_button(tank_variant_row, "T-90M", _spawn_garage_vehicle_variant.bind("T-90M"))
    _add_panel_button(tank_variant_row, "M1A1", _spawn_garage_vehicle_variant.bind("M1A1"))
    _add_panel_button(tank_variant_row, "豹2A6", _spawn_garage_vehicle_variant.bind("豹2A6"))
    var garage_row_three := HBoxContainer.new()
    garage_controls_ui.add_child(garage_row_three)
    _add_panel_button(garage_row_three, "维修/补给所选单位", _repair_selected_unit)
    _add_panel_button(garage_row_three, "回收所选单位", _recall_selected_unit)
    mission_panel = PanelContainer.new()
    mission_panel.position = Vector2(360, 112)
    mission_panel.custom_minimum_size = Vector2(360, 230)
    layer.add_child(mission_panel)
    _style_tactical_panel(mission_panel)
    var mission_column := VBoxContainer.new()
    mission_panel.add_child(mission_column)
    var mission_title := Label.new()
    mission_title.text = "战役部署 · 东欧战场"
    mission_column.add_child(mission_title)
    var mission_brief := Label.new()
    mission_brief.text = "目标：消灭敌方部队并控制交战区域。部署阶段可增派己方步兵或装甲单位。"
    mission_brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    mission_column.add_child(mission_brief)
    var deploy_row := HBoxContainer.new()
    mission_column.add_child(deploy_row)
    _add_panel_button(deploy_row, "增派步兵班", _deploy_mission_unit.bind("INFANTRY"))
    _add_panel_button(deploy_row, "增派坦克", _deploy_mission_unit.bind("TANK"))
    var deploy_row_two := HBoxContainer.new()
    mission_column.add_child(deploy_row_two)
    _add_panel_button(deploy_row_two, "增派步战车", _deploy_mission_unit.bind("IFV"))
    _add_panel_button(deploy_row_two, "增派运输车", _deploy_mission_unit.bind("APC"))
    var mission_actions := HBoxContainer.new()
    mission_column.add_child(mission_actions)
    _add_panel_button(mission_actions, "开始任务", _begin_mission)
    _add_panel_button(mission_actions, "撤离并结束", _end_mission)
    var close_button := Button.new()
    close_button.text = "关闭"
    close_button.pressed.connect(func(): loadout_panel.visible = false)
    loadout_column.add_child(close_button)

    var stick_base := Panel.new()
    stick_base.name = "MobileMoveJoystick"
    stick_base.anchor_left = 0.0
    stick_base.anchor_right = 0.0
    stick_base.anchor_top = 1.0
    stick_base.anchor_bottom = 1.0
    stick_base.offset_left = 18
    stick_base.offset_top = -208
    stick_base.offset_right = 188
    stick_base.offset_bottom = -38
    stick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var stick_style := StyleBoxFlat.new()
    stick_style.bg_color = Color(0.08, 0.10, 0.09, 0.48)
    stick_style.corner_radius_top_left = 85
    stick_style.corner_radius_top_right = 85
    stick_style.corner_radius_bottom_left = 85
    stick_style.corner_radius_bottom_right = 85
    stick_base.add_theme_stylebox_override("panel", stick_style)
    layer.add_child(stick_base)
    move_stick_knob = Panel.new()
    move_stick_knob.position = Vector2(50, 50)
    move_stick_knob.size = Vector2(70, 70)
    move_stick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var knob_style := StyleBoxFlat.new()
    knob_style.bg_color = Color(0.62, 0.67, 0.61, 0.62)
    knob_style.corner_radius_top_left = 35
    knob_style.corner_radius_top_right = 35
    knob_style.corner_radius_bottom_left = 35
    knob_style.corner_radius_bottom_right = 35
    move_stick_knob.add_theme_stylebox_override("panel", knob_style)
    stick_base.add_child(move_stick_knob)

    # Mobile FPS controls: keep the movement stick on the left and cluster combat actions at the lower-right, following the supplied reference layout.
    var controls := HBoxContainer.new()
    controls.name = "MobileCombatActions"
    controls.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
    controls.offset_left = -474
    controls.offset_right = -12
    controls.offset_top = -88
    controls.offset_bottom = -8
    controls.alignment = BoxContainer.ALIGNMENT_END
    controls.add_theme_constant_override("separation", 7)
    layer.add_child(controls)

    var aim_button := Button.new()
    _style_icon_button(aim_button, "aim", "瞄准")
    aim_button.tooltip_text = "瞄准"
    aim_button.custom_minimum_size = Vector2(58, 62)
    aim_button.toggle_mode = true
    aim_button.toggled.connect(_set_aiming)
    controls.add_child(aim_button)

    var reload_button := Button.new()
    _style_icon_button(reload_button, "reload", "装填")
    reload_button.tooltip_text = "装填"
    reload_button.custom_minimum_size = Vector2(58, 62)
    reload_button.pressed.connect(_reload_selected)
    controls.add_child(reload_button)

    var weapon_button := Button.new()
    _style_icon_button(weapon_button, "switch", "切换枪械")
    weapon_button.tooltip_text = "切换枪械"
    weapon_button.custom_minimum_size = Vector2(58, 62)
    weapon_button.pressed.connect(_cycle_player_weapon)
    controls.add_child(weapon_button)

    var attack_button := Button.new()
    _style_icon_button(attack_button, "fire", "开火")
    attack_button.tooltip_text = "按住开火"
    attack_button.custom_minimum_size = Vector2(78, 78)
    attack_button.button_down.connect(_set_fire_held.bind(true))
    attack_button.button_up.connect(_set_fire_held.bind(false))
    controls.add_child(attack_button)

    # A second, smaller row holds movement stance and vehicle/team commands.
    var fps_controls := HBoxContainer.new()
    fps_controls.name = "MobileUtilityActions"
    fps_controls.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
    fps_controls.offset_left = -474
    fps_controls.offset_right = -12
    fps_controls.offset_top = -158
    fps_controls.offset_bottom = -92
    fps_controls.alignment = BoxContainer.ALIGNMENT_END
    fps_controls.add_theme_constant_override("separation", 7)
    layer.add_child(fps_controls)

    _add_hold_action_button(fps_controls, "sprint", _set_sprint.bind(true), _set_sprint.bind(false), "冲刺")
    _add_hold_action_button(fps_controls, "crouch", _set_crouch.bind(true), _set_crouch.bind(false), "蹲下")
    _add_hold_action_button(fps_controls, "jump", _request_jump, Callable(), "跳跃")

    var next_button := Button.new()
    _style_icon_button(next_button, "switch", "切换单位")
    next_button.tooltip_text = "切换单位"
    next_button.custom_minimum_size = Vector2(56, 58)
    next_button.pressed.connect(_select_next_unit)
    fps_controls.add_child(next_button)

    var first_person_button := Button.new()
    _style_icon_button(first_person_button, "view", "切换镜头")
    first_person_button.tooltip_text = "切换镜头"
    first_person_button.custom_minimum_size = Vector2(56, 58)
    first_person_button.pressed.connect(_toggle_first_person.bind(first_person_button))
    fps_controls.add_child(first_person_button)

    var crew_button := Button.new()
    _style_icon_button(crew_button, "vehicle", "进入载具")
    crew_button.tooltip_text = "进入载具"
    crew_button.custom_minimum_size = Vector2(56, 58)
    crew_button.pressed.connect(_toggle_vehicle_crew.bind(crew_button))
    fps_controls.add_child(crew_button)

    var dismount_button := Button.new()
    _style_icon_button(dismount_button, "exit", "下车")
    dismount_button.tooltip_text = "下车"
    dismount_button.custom_minimum_size = Vector2(52, 58)
    dismount_button.pressed.connect(_dismount_vehicle_from_button)
    fps_controls.add_child(dismount_button)

    var pause_button := Button.new()
    _style_icon_button(pause_button, "pause", "暂停")
    pause_button.tooltip_text = "暂停"
    pause_button.custom_minimum_size = Vector2(52, 58)
    pause_button.pressed.connect(_toggle_pause)
    fps_controls.add_child(pause_button)

func _style_tactical_panel(panel: PanelContainer) -> void:
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.035, 0.052, 0.047, 0.91)
    style.border_color = Color(0.43, 0.50, 0.43, 0.82)
    style.set_border_width_all(1)
    style.set_corner_radius_all(8)
    style.content_margin_left = 10
    style.content_margin_right = 10
    style.content_margin_top = 8
    style.content_margin_bottom = 8
    panel.add_theme_stylebox_override("panel", style)


func _style_icon_button(button: Button, icon_name: String, hint: String) -> void:
    button.text = ""
    button.tooltip_text = hint
    button.set_script(load("res://scripts/battle_icon_button.gd"))
    button.set("icon_name", icon_name)
    button.custom_minimum_size = Vector2(64, 60)
    var normal_style := StyleBoxFlat.new()
    normal_style.bg_color = Color(0.045, 0.060, 0.065, 0.72)
    normal_style.border_color = Color(0.72, 0.79, 0.75, 0.58)
    normal_style.set_border_width_all(1)
    normal_style.set_corner_radius_all(32)
    button.add_theme_stylebox_override("normal", normal_style)
    var hover_style := normal_style.duplicate() as StyleBoxFlat
    hover_style.bg_color = Color(0.12, 0.18, 0.17, 0.92)
    button.add_theme_stylebox_override("hover", hover_style)
    var pressed_style := normal_style.duplicate() as StyleBoxFlat
    pressed_style.bg_color = Color(0.20, 0.29, 0.25, 0.96)
    button.add_theme_stylebox_override("pressed", pressed_style)


func _add_hold_action_button(parent: HBoxContainer, caption: String, down_action: Callable, up_action: Callable, hint: String = "") -> void:
    var button := Button.new()
    _style_icon_button(button, caption, hint)
    button.custom_minimum_size = Vector2(62, 58)
    button.button_down.connect(down_action)
    if up_action.is_valid():
        button.button_up.connect(up_action)
    parent.add_child(button)

func _add_panel_button(parent: HBoxContainer, caption: String, action: Callable) -> void:
    var button := Button.new()
    button.text = caption
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    button.add_theme_color_override("font_color", Color(0.88, 0.91, 0.85))
    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.09, 0.13, 0.11, 0.96)
    normal.border_color = Color(0.37, 0.46, 0.38, 0.92)
    normal.set_border_width_all(1)
    normal.set_corner_radius_all(5)
    button.add_theme_stylebox_override("normal", normal)
    var hover := normal.duplicate() as StyleBoxFlat
    hover.bg_color = Color(0.18, 0.25, 0.19, 1.0)
    button.add_theme_stylebox_override("hover", hover)
    var pressed := normal.duplicate() as StyleBoxFlat
    pressed.bg_color = Color(0.34, 0.14, 0.11, 1.0)
    button.add_theme_stylebox_override("pressed", pressed)
    button.pressed.connect(action)
    parent.add_child(button)

func _show_mission_panel() -> void:
    if mission_panel:
        mission_panel.visible = true


func _deploy_mission_unit(kind: String) -> void:
    if not mission_deployment:
        if ui_label:
            ui_label.text = "交战已开始，不能在部署阶段外增援"
        return
    if units.size() >= 48:
        if ui_label:
            ui_label.text = "战场单位已达48个上限"
        return
    var origin := Vector3(-22.0, 0.0, -18.0)
    if is_instance_valid(selected_unit):
        origin = selected_unit.global_position
    var offset := Vector3(7.0 + float(units.size() % 3) * 2.8, 0.0, 8.0 + float(units.size() % 4) * 2.5)
    var model_file := "infantry-soldier.glb" if kind == "INFANTRY" else "main-battle-tank.glb" if kind == "TANK" else "armored-carrier-8x8.glb" if kind == "APC" else "tracked-ifv.glb"
    _spawn_unit(TEAM_RU, kind, origin + offset, model_file)
    selected_unit = units[-1].actor
    _refresh_hud()
    if ui_label:
        ui_label.text = "已部署己方%s" % ("步兵班" if kind == "INFANTRY" else "主战坦克" if kind == "TANK" else "步战车" if kind == "IFV" else "装甲运输车")


func _begin_mission() -> void:
    mission_deployment = false
    mission_phase = "交战中"
    if mission_panel:
        mission_panel.visible = false
    if ui_label:
        ui_label.text = "任务开始：消灭敌方部队，注意保护己方单位"
    _refresh_hud()


func _end_mission() -> void:
    mission_deployment = false
    mission_phase = "任务已撤离"
    paused = true
    if mission_panel:
        mission_panel.visible = false
    if ui_label:
        ui_label.text = "任务已结束：部队撤离战场"


func _show_loadout_panel() -> void:
    if loadout_panel:
        loadout_panel.visible = true
        ammo_row_ui.visible = true
        weapon_row_ui.visible = true
        garage_controls_ui.visible = false
        _refresh_loadout_status()

func _show_garage_panel() -> void:
    if loadout_panel:
        loadout_panel.visible = true
        ammo_row_ui.visible = false
        weapon_row_ui.visible = false
        garage_controls_ui.visible = true
        _refresh_loadout_status()

func _refresh_loadout_status() -> void:
    if not loadout_status:
        return
    if not is_instance_valid(selected_unit):
        loadout_status.text = "当前没有选中的单位"
        return
    for unit in units:
        if unit.actor == selected_unit:
            var attachments: Array = unit.get("attachments", [])
            loadout_status.text = "%s | %s | 配件 %s | 伤害 %.0f | 护甲 %.0f" % [selected_unit.name, String(unit.get("weapon_name", "制式步枪")), str(attachments), float(unit.weapon_damage), float(unit.armor)]
            return


func _weapon_model_path_for_profile(profile: String) -> String:
    if profile == "MP5":
        return "res://assets/models/weapon-submachine-gun.glb"
    if profile in ["SVD", "M110"]:
        return "res://assets/models/weapon-sniper-rifle.glb"
    return "res://assets/models/weapon-assault-rifle.glb"


func _weapon_model_scale_for_profile(profile: String) -> float:
    if profile in ["SVD", "M110"]:
        return 0.86
    return 1.0


func _weapon_grip_anchor_for_profile(profile: String) -> Vector3:
    if profile in ["SVD", "M110"]:
        return Vector3(0.0, 0.075, -0.18)
    if profile == "MP5":
        return Vector3(0.0, 0.105, -0.065)
    return Vector3(0.0, 0.12, -0.075)


func _weapon_support_anchor_for_profile(profile: String) -> Vector3:
    if profile in ["SVD", "M110"]:
        return Vector3(0.0, 0.17, 0.30)
    if profile == "MP5":
        return Vector3(0.0, 0.17, 0.17)
    return Vector3(0.0, 0.22, 0.28)


func _refresh_first_person_weapon(profile: String, attachments: Array) -> void:
    if not is_instance_valid(first_person_weapon_root):
        return
    for child in first_person_weapon_root.get_children():
        child.queue_free()
    var metal := _make_material(Color(0.065, 0.075, 0.072), 0.62)
    var polymer := _make_material(Color(0.13, 0.145, 0.13), 0.88)
    var glass := _make_material(Color(0.10, 0.24, 0.22, 0.78), 0.18)
    # Use the imported low-poly GLB as the real viewmodel. All selected assets
    # share a +Z barrel axis; rotate once so the muzzle points down camera -Z.
    var imported_path := _weapon_model_path_for_profile(profile)
    if ResourceLoader.exists(imported_path):
        var imported_packed := load(imported_path) as PackedScene
        if imported_packed != null:
            var imported_model := imported_packed.instantiate() as Node3D
            if imported_model != null:
                imported_model.name = "ImportedWeaponViewModel"
                imported_model.rotation.y = PI
                imported_model.scale = Vector3.ONE * _weapon_model_scale_for_profile(profile)
                imported_model.position = Vector3(0.0, -0.16, 0.0)
                first_person_weapon_root.add_child(imported_model)
                var sleeve := _make_material(Color(0.19, 0.22, 0.18), 0.96)
                var grip_anchor := _weapon_grip_anchor_for_profile(profile)
                var support_anchor := _weapon_support_anchor_for_profile(profile)
                _add_arm_segment(imported_model, Vector3(-0.34, -0.28, 0.02), grip_anchor, 0.075, sleeve, "FP_RightForearm")
                var right_hand := Node3D.new()
                right_hand.name = "FP_RightHand"
                imported_model.add_child(right_hand)
                _add_soldier_hand_fingers(right_hand, "FP_Right")
                right_hand.position = grip_anchor
                _add_arm_segment(imported_model, Vector3(0.32, -0.30, 0.04), support_anchor, 0.073, sleeve, "FP_LeftForearm")
                var left_hand := Node3D.new()
                left_hand.name = "FP_LeftHand"
                imported_model.add_child(left_hand)
                _add_soldier_hand_fingers(left_hand, "FP_Left")
                left_hand.position = support_anchor
                if attachments.has("optic_1x"):
                    _add_box_mesh(imported_model, Vector3(0.10, 0.055, 0.12), Vector3(0.0, 0.30, 0.06), metal)
                    _add_box_mesh(imported_model, Vector3(0.075, 0.045, 0.018), Vector3(0.0, 0.31, 0.12), glass)
                elif attachments.has("optic_4x"):
                    _add_box_mesh(imported_model, Vector3(0.09, 0.075, 0.24), Vector3(0.0, 0.31, 0.06), metal)
                    _add_box_mesh(imported_model, Vector3(0.07, 0.055, 0.02), Vector3(0.0, 0.31, 0.18), glass)
                if attachments.has("suppressor"):
                    var suppressor := MeshInstance3D.new()
                    var suppressor_mesh := CylinderMesh.new()
                    suppressor_mesh.top_radius = 0.035
                    suppressor_mesh.bottom_radius = 0.035
                    suppressor_mesh.height = 0.18
                    suppressor.mesh = suppressor_mesh
                    suppressor.rotation.x = PI * 0.5
                    suppressor.position = Vector3(0.0, 0.22, 0.53)
                    suppressor.material_override = metal
                    imported_model.add_child(suppressor)
                elif attachments.has("compensator"):
                    _add_box_mesh(imported_model, Vector3(0.07, 0.06, 0.08), Vector3(0.0, 0.22, 0.48), metal)
                if attachments.has("laser"):
                    _add_box_mesh(imported_model, Vector3(0.045, 0.04, 0.09), Vector3(0.065, 0.12, 0.20), metal)
                first_person_weapon_root.set_meta("has_two_hand_viewmodel_grip", true)
                first_person_weapon_root.set_meta("uses_imported_weapon_model", true)
                return
    var length := 0.92
    if profile in ["PKM", "M249", "MG3", "SVD", "M110"]:
        length = 1.12
    elif profile == "MP5":
        length = 0.68
    # Recognizable rifle silhouette: stock, receiver, handguard, exposed barrel and muzzle.
    _add_box_mesh(first_person_weapon_root, Vector3(0.13, 0.12, 0.34), Vector3(0.0, 0.0, 0.31), polymer)
    _add_box_mesh(first_person_weapon_root, Vector3(0.13, 0.14, 0.34), Vector3(0.0, 0.0, 0.08), metal)
    _add_box_mesh(first_person_weapon_root, Vector3(0.12, 0.12, length * 0.52), Vector3(0.0, 0.015, -0.31), polymer)
    _add_box_mesh(first_person_weapon_root, Vector3(0.14, 0.035, length * 0.78), Vector3(0.0, 0.105, -0.34), metal)
    var barrel := MeshInstance3D.new()
    var barrel_mesh := CylinderMesh.new()
    barrel_mesh.top_radius = 0.022
    barrel_mesh.bottom_radius = 0.026
    barrel_mesh.height = length * 0.62
    barrel.mesh = barrel_mesh
    barrel.rotation.x = PI * 0.5
    barrel.position = Vector3(0.0, 0.025, -0.79)
    barrel.material_override = metal
    first_person_weapon_root.add_child(barrel)
    var gas_tube := MeshInstance3D.new()
    var gas_mesh := CylinderMesh.new()
    gas_mesh.top_radius = 0.018
    gas_mesh.bottom_radius = 0.018
    gas_mesh.height = length * 0.48
    gas_tube.mesh = gas_mesh
    gas_tube.rotation.x = PI * 0.5
    gas_tube.position = Vector3(0.0, 0.085, -0.63)
    gas_tube.material_override = polymer
    first_person_weapon_root.add_child(gas_tube)
    var muzzle := MeshInstance3D.new()
    var muzzle_mesh := CylinderMesh.new()
    muzzle_mesh.top_radius = 0.045
    muzzle_mesh.bottom_radius = 0.052
    muzzle_mesh.height = 0.10
    muzzle.mesh = muzzle_mesh
    muzzle.rotation.x = PI * 0.5
    muzzle.position = Vector3(0.0, 0.025, -1.12)
    muzzle.material_override = metal
    first_person_weapon_root.add_child(muzzle)
    _add_rifle_trigger_detail(first_person_weapon_root, metal, polymer)
    _add_box_mesh(first_person_weapon_root, Vector3(0.045, 0.045, 0.12), Vector3(0.0, 0.035, -0.17), metal)
    var magazine_height := 0.30 if attachments.has("extended_mag") else 0.20
    _add_box_mesh(first_person_weapon_root, Vector3(0.12, magazine_height, 0.15), Vector3(0.0, -0.12 - magazine_height * 0.20, -0.10), polymer)
    # Front and rear iron sights make the weapon orientation readable even without optics.
    _add_box_mesh(first_person_weapon_root, Vector3(0.045, 0.075, 0.055), Vector3(0.0, 0.15, -0.78), metal)
    _add_box_mesh(first_person_weapon_root, Vector3(0.065, 0.055, 0.06), Vector3(0.0, 0.145, -0.22), metal)
    if attachments.has("optic_1x"):
        _add_box_mesh(first_person_weapon_root, Vector3(0.16, 0.11, 0.22), Vector3(0.0, 0.19, -0.31), metal)
        _add_box_mesh(first_person_weapon_root, Vector3(0.12, 0.085, 0.035), Vector3(0.0, 0.20, -0.42), glass)
    elif attachments.has("optic_4x"):
        _add_box_mesh(first_person_weapon_root, Vector3(0.14, 0.13, 0.36), Vector3(0.0, 0.20, -0.34), metal)
        _add_box_mesh(first_person_weapon_root, Vector3(0.12, 0.12, 0.035), Vector3(0.0, 0.20, -0.53), glass)
        _add_box_mesh(first_person_weapon_root, Vector3(0.12, 0.12, 0.035), Vector3(0.0, 0.20, -0.15), glass)
    if attachments.has("suppressor"):
        _add_box_mesh(first_person_weapon_root, Vector3(0.09, 0.09, 0.25), Vector3(0.0, 0.025, -1.08), metal)
    elif attachments.has("compensator"):
        _add_box_mesh(first_person_weapon_root, Vector3(0.12, 0.10, 0.12), Vector3(0.0, 0.025, -0.98), metal)
    if attachments.has("vertical_grip"):
        _add_box_mesh(first_person_weapon_root, Vector3(0.075, 0.19, 0.10), Vector3(0.0, -0.105, -0.48), polymer)
    if attachments.has("laser"):
        _add_box_mesh(first_person_weapon_root, Vector3(0.09, 0.07, 0.12), Vector3(0.10, -0.025, -0.43), metal)
    if attachments.has("bipod"):
        for side in [-1.0, 1.0]:
            _add_box_mesh(first_person_weapon_root, Vector3(0.025, 0.23, 0.035), Vector3(side * 0.07, -0.12, -0.62), metal)
    # Fine receiver details: ejection port, bolt carrier, charging handle,
    # trigger guard, magazine ribs, handguard rail slots and sling points.
    _add_box_mesh(first_person_weapon_root, Vector3(0.012, 0.052, 0.17), Vector3(0.071, 0.055, 0.02), polymer)
    _add_box_mesh(first_person_weapon_root, Vector3(0.018, 0.026, 0.12), Vector3(0.078, 0.08, -0.02), metal)
    _add_box_mesh(first_person_weapon_root, Vector3(0.025, 0.025, 0.11), Vector3(-0.082, 0.07, 0.10), metal)
    _add_box_mesh(first_person_weapon_root, Vector3(0.018, 0.025, 0.16), Vector3(0.0, 0.12, -0.48), metal)
    _add_box_mesh(first_person_weapon_root, Vector3(0.018, 0.025, 0.16), Vector3(0.0, -0.055, -0.48), metal)
    _add_box_mesh(first_person_weapon_root, Vector3(0.018, 0.13, 0.025), Vector3(0.0, -0.02, -0.40), metal)
    _add_box_mesh(first_person_weapon_root, Vector3(0.13, 0.018, 0.025), Vector3(0.0, -0.12, -0.40), metal)
    for rib_index in range(5):
        _add_box_mesh(first_person_weapon_root, Vector3(0.145, 0.012, 0.025), Vector3(0.0, 0.09, -0.24 - float(rib_index) * 0.085), metal)
    for mag_rib in range(3):
        _add_box_mesh(first_person_weapon_root, Vector3(0.124, 0.012, 0.012), Vector3(0.0, -0.13 - float(mag_rib) * 0.045, -0.185), metal)
    # First-person viewmodel arms: right hand closes around the pistol grip,
    # while the left hand supports the fore-end. Both are rebuilt with the weapon.
    var sleeve := _make_material(Color(0.19, 0.22, 0.18), 0.96)
    var fp_right_arm := _add_arm_segment(first_person_weapon_root, Vector3(0.34, -0.34, 0.50), Vector3(0.055, -0.16, 0.18), 0.075, sleeve, "FP_RightForearm")
    fp_right_arm.set_meta("viewmodel_arm", "right")
    var fp_right_hand := Node3D.new()
    fp_right_hand.name = "FP_RightHand"
    first_person_weapon_root.add_child(fp_right_hand)
    _add_soldier_hand_fingers(fp_right_hand, "FP_Right")
    fp_right_hand.position = Vector3(0.0, -0.16, 0.17)
    var fp_left_arm := _add_arm_segment(first_person_weapon_root, Vector3(-0.34, -0.35, -0.18), Vector3(-0.035, -0.075, -0.48), 0.073, sleeve, "FP_LeftForearm")
    fp_left_arm.set_meta("viewmodel_arm", "left")
    var fp_left_hand := Node3D.new()
    fp_left_hand.name = "FP_LeftHand"
    first_person_weapon_root.add_child(fp_left_hand)
    _add_soldier_hand_fingers(fp_left_hand, "FP_Left")
    fp_left_hand.position = Vector3(-0.035, -0.075, -0.48)
    first_person_weapon_root.set_meta("has_two_hand_viewmodel_grip", true)

func _refresh_weapon_visual(actor: Node3D, profile: String, attachments: Array) -> void:
    if not is_instance_valid(actor):
        return
    var old_visual := actor.find_child("WeaponAttachmentVisual", true, false)
    if old_visual != null:
        var old_visual_parent := old_visual.get_parent()
        if old_visual_parent != null:
            old_visual_parent.remove_child(old_visual)
        old_visual.free()
    var visual := Node3D.new()
    visual.name = "WeaponAttachmentVisual"
    # A compact procedural rifle sits in the soldier's hands; attachment pieces
    # are separate meshes so the loadout changes are visible in the battlefield.
    # Center the rifle across the chest so both hands can reach their actual grip points.
    visual.position = Vector3(0.10, 1.22, -0.28)
    visual.rotation.x = -0.08
    actor.add_child(visual)
    visual.set_meta("weapon_profile", profile)
    # Bind the imported GLB to the soldier's actual hand skeleton. The profile
    # table supplies separate grip/support points for rifle, SMG and marksman rifle.
    var imported_path := _weapon_model_path_for_profile(profile)
    if ResourceLoader.exists(imported_path):
        var imported_packed := load(imported_path) as PackedScene
        if imported_packed != null:
            var imported_model := imported_packed.instantiate() as Node3D
            if imported_model != null:
                imported_model.name = "ImportedWeaponModel"
                imported_model.scale = Vector3.ONE * _weapon_model_scale_for_profile(profile)
                visual.add_child(imported_model)
                var imported_metal := _make_material(Color(0.075, 0.085, 0.082), 0.66)
                if attachments.has("optic_1x"):
                    _add_box_mesh(imported_model, Vector3(0.10, 0.055, 0.12), Vector3(0.0, 0.30, 0.06), imported_metal)
                elif attachments.has("optic_4x"):
                    _add_box_mesh(imported_model, Vector3(0.09, 0.075, 0.24), Vector3(0.0, 0.31, 0.06), imported_metal)
                if attachments.has("suppressor"):
                    _add_box_mesh(imported_model, Vector3(0.07, 0.07, 0.18), Vector3(0.0, 0.22, 0.55), imported_metal)
                if attachments.has("laser"):
                    _add_box_mesh(imported_model, Vector3(0.045, 0.04, 0.09), Vector3(0.065, 0.12, 0.20), imported_metal)
                visual.set_meta("uses_imported_weapon_model", true)
                _setup_soldier_weapon_skeleton(actor, visual)
                return
    var metal := _make_material(Color(0.075, 0.085, 0.082), 0.66)
    var polymer := _make_material(Color(0.16, 0.17, 0.15), 0.9)
    var rail := _make_material(Color(0.045, 0.05, 0.048), 0.72)
    var wood := _make_material(Color(0.24, 0.20, 0.14), 0.94)
    var weapon_length := 0.98
    if profile in ["PKM", "M249", "MG3"]:
        weapon_length = 1.18
    elif profile in ["SVD", "M110", "SCAR-L"]:
        weapon_length = 1.12
    elif profile == "MP5":
        weapon_length = 0.72
    var stock_length := 0.25 if profile != "MP5" else 0.12
    _add_box_mesh(visual, Vector3(0.12, 0.13, stock_length), Vector3(0, 0, 0.30), polymer)
    _add_box_mesh(visual, Vector3(0.14, 0.16, 0.34), Vector3(0, 0, 0.02), metal)
    _add_box_mesh(visual, Vector3(0.11, 0.12, weapon_length * 0.42), Vector3(0, 0.01, -0.32), polymer)
    var barrel := MeshInstance3D.new()
    var barrel_mesh := CylinderMesh.new()
    barrel_mesh.top_radius = 0.025
    barrel_mesh.bottom_radius = 0.032
    barrel_mesh.height = weapon_length * 0.48
    barrel.mesh = barrel_mesh
    barrel.rotation.x = PI * 0.5
    barrel.position = Vector3(0, 0.02, -0.70)
    barrel.material_override = metal
    visual.add_child(barrel)
    _add_box_mesh(visual, Vector3(0.18, 0.035, weapon_length * 0.62), Vector3(0, 0.105, -0.39), rail)
    var magazine_length := 0.24 if profile in ["PKM", "M249", "MG3"] else 0.30 if profile in ["SVD", "M110"] else 0.23
    _add_box_mesh(visual, Vector3(0.095, magazine_length, 0.13), Vector3(0, -0.17, -0.12), wood if profile in ["AK-74M"] else polymer)
    _add_box_mesh(visual, Vector3(0.10, 0.13, 0.12), Vector3(0, -0.12, 0.20), polymer)
    _add_rifle_trigger_detail(visual, metal, polymer)
    if attachments.has("optic_1x"):
        _add_box_mesh(visual, Vector3(0.16, 0.10, 0.22), Vector3(0, 0.20, -0.34), metal)
        _add_box_mesh(visual, Vector3(0.12, 0.12, 0.10), Vector3(0, 0.23, -0.34), _make_material(Color(0.12, 0.24, 0.20), 0.25))
    elif attachments.has("optic_4x"):
        _add_box_mesh(visual, Vector3(0.14, 0.13, 0.34), Vector3(0, 0.22, -0.35), metal)
        for lens_z in [-0.49, -0.21]:
            var lens := _add_box_mesh(visual, Vector3(0.13, 0.13, 0.035), Vector3(0, 0.22, lens_z), _make_material(Color(0.12, 0.22, 0.28), 0.2))
            lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    if attachments.has("suppressor"):
        var suppressor := MeshInstance3D.new()
        var suppressor_mesh := CylinderMesh.new()
        suppressor_mesh.top_radius = 0.055
        suppressor_mesh.bottom_radius = 0.055
        suppressor_mesh.height = 0.28
        suppressor.mesh = suppressor_mesh
        suppressor.rotation.x = PI * 0.5
        suppressor.position = Vector3(0, 0.02, -1.02)
        suppressor.material_override = metal
        visual.add_child(suppressor)
    elif attachments.has("compensator"):
        _add_box_mesh(visual, Vector3(0.09, 0.09, 0.12), Vector3(0, 0.02, -0.98), metal)
    if attachments.has("vertical_grip"):
        _add_box_mesh(visual, Vector3(0.085, 0.20, 0.09), Vector3(0, -0.12, -0.48), polymer)
    if attachments.has("extended_mag"):
        _add_box_mesh(visual, Vector3(0.12, 0.38, 0.15), Vector3(0, -0.23, -0.12), polymer)
    if attachments.has("laser"):
        _add_box_mesh(visual, Vector3(0.09, 0.08, 0.18), Vector3(0.105, -0.045, -0.53), metal)
        _add_box_mesh(visual, Vector3(0.045, 0.045, 0.035), Vector3(0.105, -0.045, -0.63), _make_material(Color(0.82, 0.08, 0.06), 0.35))
    if attachments.has("bipod"):
        for side in [-1.0, 1.0]:
            var leg := _add_box_mesh(visual, Vector3(0.035, 0.28, 0.04), Vector3(side * 0.07, -0.14, -0.78), metal)
            leg.rotation.x = -0.24
    if not _setup_soldier_weapon_skeleton(actor, visual):
        # Keep a visible two-arm grip only for rigs whose source skeleton lacks
        # usable upper-arm / forearm / hand bones.
        _build_two_hand_weapon_grip(visual, actor)


func _normalize_bone_label(value: String) -> String:
    var normalized := value.to_lower()
    for prefix in ["mixamorig:", "mixamorig_", "armature|", "bip01_", "bip_"]:
        normalized = normalized.replace(prefix, "")
    for separator in ["_", "-", ".", ":", "|", " "]:
        normalized = normalized.replace(separator, "")
    return normalized


func _find_skeleton_bone(skeleton: Skeleton3D, candidates: Array[String]) -> String:
    for candidate in candidates:
        var index := skeleton.find_bone(candidate)
        if index >= 0:
            return candidate
    for bone_index in range(skeleton.get_bone_count()):
        var bone_name := _normalize_bone_label(String(skeleton.get_bone_name(bone_index)))
        for candidate in candidates:
            var normalized := _normalize_bone_label(candidate)
            if bone_name == normalized or bone_name.ends_with(normalized):
                return String(skeleton.get_bone_name(bone_index))
    return ""


func _add_soldier_hand_fingers(hand_attachment: Node3D, side: String) -> void:
    # Closed tactical grip: fingers curl around the grip instead of remaining straight/open.
    if hand_attachment.get_node_or_null("FingerDetail_" + side) != null:
        return
    var detail := Node3D.new()
    detail.name = "FingerDetail_" + side
    hand_attachment.add_child(detail)
    var glove := _make_material(Color(0.075, 0.085, 0.073), 0.94)
    var seam := _make_material(Color(0.12, 0.135, 0.11), 0.96)
    var palm := _add_box_mesh(detail, Vector3(0.082, 0.031, 0.088), Vector3.ZERO, glove)
    palm.name = side + "GlovePalm"
    for finger_index in range(4):
        var x := -0.030 + float(finger_index) * 0.020
        var spread := (float(finger_index) - 1.5) * 0.003
        var proximal_start := Vector3(x, -0.006, 0.030 + spread)
        var proximal_end := Vector3(x + spread, -0.034, 0.060 + spread)
        var distal_end := Vector3(x + spread * 1.3, -0.052, 0.020 + spread)
        _add_arm_segment(detail, proximal_start, proximal_end, 0.009, glove, side + "Finger%d_Proximal" % finger_index)
        _add_arm_segment(detail, proximal_end, distal_end, 0.008, seam, side + "Finger%d_Distal" % finger_index)
        var fingertip := _add_arm_segment(detail, distal_end, distal_end + Vector3(0.0, 0.008, -0.014), 0.0075, glove, side + "Finger%d_Tip" % finger_index)
    # Thumb folds across the opposite side of the pistol grip.
    _add_arm_segment(detail, Vector3(0.040, 0.010, -0.025), Vector3(0.057, -0.014, 0.012), 0.010, glove, side + "Thumb_Proximal")
    _add_arm_segment(detail, Vector3(0.057, -0.014, 0.012), Vector3(0.025, -0.032, 0.047), 0.0085, seam, side + "Thumb_Distal")
    detail.set_meta("has_closed_grip_pose", true)
    hand_attachment.set_meta("has_individual_fingers", true)
    hand_attachment.set_meta("has_closed_grip_pose", true)


func _add_rifle_trigger_detail(parent: Node3D, metal: Material, polymer: Material) -> void:
    # Separate pistol grip, U-shaped trigger guard and trigger blade.
    var grip := _add_box_mesh(parent, Vector3(0.105, 0.19, 0.12), Vector3(0.0, -0.16, 0.17), polymer)
    grip.name = "PistolGrip"
    grip.rotation.x = -0.22
    var guard_left := _add_box_mesh(parent, Vector3(0.012, 0.095, 0.012), Vector3(-0.045, -0.15, 0.075), metal)
    guard_left.name = "TriggerGuardLeft"
    var guard_right := _add_box_mesh(parent, Vector3(0.012, 0.095, 0.012), Vector3(0.045, -0.15, 0.075), metal)
    guard_right.name = "TriggerGuardRight"
    var guard_bottom := _add_box_mesh(parent, Vector3(0.09, 0.012, 0.012), Vector3(0.0, -0.198, 0.075), metal)
    guard_bottom.name = "TriggerGuardBottom"
    var trigger := _add_box_mesh(parent, Vector3(0.014, 0.055, 0.012), Vector3(0.0, -0.155, 0.065), metal)
    trigger.name = "TriggerBlade"
    trigger.rotation.z = -0.16


func _setup_soldier_weapon_skeleton(actor: Node3D, weapon_root: Node3D) -> bool:
    var skeleton_nodes := actor.find_children("*", "Skeleton3D", true, false)
    if skeleton_nodes.is_empty():
        push_warning("[WEAPON-RIG] No Skeleton3D found; using fallback grip mesh.")
        return false
    var skeleton := skeleton_nodes[0] as Skeleton3D
    # Remove the previous weapon rig before rebuilding it. Without this, every
    # weapon switch leaves another hand socket and active support-arm IK behind.
    for stale_name in ["WeaponRightHandAttachment", "WeaponLeftHandFingerAttachment", "WeaponLeftArmSkeletonIK"]:
        var stale_node := skeleton.get_node_or_null(stale_name)
        if stale_node != null:
            if stale_node is SkeletonIK3D:
                (stale_node as SkeletonIK3D).stop()
            skeleton.remove_child(stale_node)
            stale_node.free()
    var stale_pole := actor.get_node_or_null("WeaponLeftElbowPole")
    if stale_pole != null:
        actor.remove_child(stale_pole)
        stale_pole.free()
    var right_hand_name := _find_skeleton_bone(skeleton, ["RightHand", "hand_r", "Hand_R", "mixamorig:RightHand", "right_hand", "handright", "righthand", "bip01_r_hand", "r_hand"])
    var left_upper_name := _find_skeleton_bone(skeleton, ["LeftArm", "upperarm_l", "UpperArm_L", "mixamorig:LeftArm", "left_upper_arm", "upperarmleft", "leftupperarm", "bip01_l_upperarm", "l_upperarm"])
    var left_lower_name := _find_skeleton_bone(skeleton, ["LeftForeArm", "lowerarm_l", "LowerArm_L", "mixamorig:LeftForeArm", "left_forearm", "forearmleft", "leftforearm", "bip01_l_forearm", "l_forearm"])
    var left_hand_name := _find_skeleton_bone(skeleton, ["LeftHand", "hand_l", "Hand_L", "mixamorig:LeftHand", "left_hand", "handleft", "lefthand", "bip01_l_hand", "l_hand"])
    if right_hand_name.is_empty() or left_upper_name.is_empty() or left_lower_name.is_empty() or left_hand_name.is_empty():
        var discovered: Array[String] = []
        for bone_index in range(skeleton.get_bone_count()):
            discovered.append(String(skeleton.get_bone_name(bone_index)))
        push_warning("[WEAPON-RIG] Required hand/arm bones not found. Bones: " + ", ".join(discovered))
        return false

    var left_pole := Node3D.new()
    left_pole.name = "WeaponLeftElbowPole"
    actor.add_child(left_pole)
    left_pole.global_position = actor.global_position + Vector3(-0.42, 1.18, 0.28)

    var right_attachment := BoneAttachment3D.new()
    right_attachment.name = "WeaponRightHandAttachment"
    right_attachment.bone_name = right_hand_name
    skeleton.add_child(right_attachment)
    _add_soldier_hand_fingers(right_attachment, "Right")
    var left_hand_attachment := BoneAttachment3D.new()
    left_hand_attachment.name = "WeaponLeftHandFingerAttachment"
    left_hand_attachment.bone_name = left_hand_name
    skeleton.add_child(left_hand_attachment)
    _add_soldier_hand_fingers(left_hand_attachment, "Left")
    # A Node can have only one parent. Detach the rifle from the actor before
    # moving it beneath the hand socket; otherwise it silently stays on the torso
    # and the IK target path resolves through the wrong hierarchy.
    var previous_parent := weapon_root.get_parent()
    if previous_parent:
        previous_parent.remove_child(weapon_root)
    right_attachment.add_child(weapon_root)
    weapon_root.position = Vector3(0.02, 0.015, -0.035)
    weapon_root.rotation = Vector3(0.0, PI, 0.0)
    weapon_root.scale = Vector3.ONE
    # The right palm/fingers are placed from the model-specific grip point.
    # Imported GLBs carry their own grip and support anchors; procedural fallback
    # keeps its original authored grip location.
    var weapon_profile := String(weapon_root.get_meta("weapon_profile", "AK-12"))
    var imported_model := weapon_root.get_node_or_null("ImportedWeaponModel") as Node3D
    var right_grip_anchor := Node3D.new()
    right_grip_anchor.name = "WeaponRightGripAnchor"
    var left_target := Node3D.new()
    left_target.name = "WeaponLeftGripTarget"
    if imported_model != null:
        right_grip_anchor.position = _weapon_grip_anchor_for_profile(weapon_profile)
        imported_model.add_child(right_grip_anchor)
        left_target.position = _weapon_support_anchor_for_profile(weapon_profile)
        imported_model.add_child(left_target)
    else:
        right_grip_anchor.position = Vector3(0.0, -0.16, 0.17)
        weapon_root.add_child(right_grip_anchor)
        left_target.position = Vector3(0.07, 0.0, -0.76)
        weapon_root.add_child(left_target)
    var right_hand_detail := right_attachment.get_node_or_null("FingerDetail_Right") as Node3D
    if right_hand_detail != null:
        var grip_frame := weapon_root.transform
        if imported_model != null:
            grip_frame = weapon_root.transform * imported_model.transform
        right_hand_detail.transform = grip_frame * right_grip_anchor.transform
        right_hand_detail.set_meta("aligned_to_weapon_grip", true)
    weapon_root.set_meta("right_hand_aligned_to_grip", right_hand_detail != null)

    # Godot 4.4.1 does not ship TwoBoneIK3D; SkeletonIK3D is the supported
    # chain solver in this project version and drives the full upper-arm/forearm/hand chain.
    var left_ik := SkeletonIK3D.new()
    left_ik.name = "WeaponLeftArmSkeletonIK"
    left_ik.root_bone = left_upper_name
    left_ik.tip_bone = left_hand_name
    left_ik.magnet = skeleton.to_local(left_pole.global_position)
    left_ik.use_magnet = true
    left_ik.max_iterations = 16
    left_ik.min_distance = 0.008
    skeleton.add_child(left_ik)
    # SkeletonIK3D resolves target_node relative to the IK node, not the Skeleton3D.
    # Build the path after parenting so the left hand target resolves correctly.
    left_ik.target_node = left_ik.get_path_to(left_target)
    left_ik.start()
    weapon_root.set_meta("two_hand_grip", true)
    weapon_root.set_meta("rig_mode", "bone_attachment_skeleton_ik")
    actor.set_meta("weapon_rig_mode", "bone_attachment_skeleton_ik")
    print("[WEAPON-RIG] Weapon attached to ", right_hand_name, "; SkeletonIK left arm ", left_upper_name, " -> ", left_lower_name, " -> ", left_hand_name)
    return true


func _add_arm_segment(parent: Node3D, start_point: Vector3, end_point: Vector3, radius: float, material: Material, node_name: String) -> MeshInstance3D:
    var segment := MeshInstance3D.new()
    segment.name = node_name
    var mesh := CapsuleMesh.new()
    mesh.radius = radius
    mesh.height = maxf(start_point.distance_to(end_point), radius * 2.0)
    segment.mesh = mesh
    segment.position = (start_point + end_point) * 0.5
    segment.quaternion = Quaternion(Vector3.UP, (end_point - start_point).normalized())
    segment.material_override = material
    segment.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    parent.add_child(segment)
    return segment


func _build_two_hand_weapon_grip(weapon_root: Node3D, actor: Node3D) -> void:
    # Procedural sleeves/gloves are attached to the same rifle anchor. This gives
    # every AI soldier a visible two-handed hold even when source GLBs lack hand IK.
    var sleeve := _make_material(Color(0.20, 0.23, 0.18), 0.96)
    var glove := _make_material(Color(0.075, 0.082, 0.073), 0.92)
    var cuff := _make_material(Color(0.13, 0.15, 0.12), 0.9)
    var left_shoulder := Vector3(-0.22, 1.43, 0.10) - weapon_root.position
    var right_shoulder := Vector3(0.22, 1.43, 0.10) - weapon_root.position
    var left_elbow := Vector3(-0.19, 1.25, -0.12) - weapon_root.position
    var right_elbow := Vector3(0.17, 1.25, 0.20) - weapon_root.position
    # Left hand supports the forward handguard; right hand wraps the pistol grip.
    var left_wrist := Vector3(0.07, 1.17, -0.76) - weapon_root.position
    var right_wrist := Vector3(0.10, 1.15, -0.02) - weapon_root.position
    _add_arm_segment(weapon_root, left_shoulder, left_elbow, 0.085, sleeve, "LeftUpperSleeve")
    _add_arm_segment(weapon_root, left_elbow, left_wrist, 0.068, sleeve, "LeftForearm")
    _add_arm_segment(weapon_root, right_shoulder, right_elbow, 0.085, sleeve, "RightUpperSleeve")
    _add_arm_segment(weapon_root, right_elbow, right_wrist, 0.068, sleeve, "RightForearm")
    var left_hand := _add_box_mesh(weapon_root, Vector3(0.13, 0.085, 0.16), left_wrist, glove)
    left_hand.name = "LeftGlovedHand"
    left_hand.rotation.x = -0.18
    var right_hand := _add_box_mesh(weapon_root, Vector3(0.13, 0.09, 0.14), right_wrist, glove)
    right_hand.name = "RightGlovedHand"
    right_hand.rotation.x = 0.12
    var left_finger_anchor := Node3D.new()
    left_finger_anchor.name = "LeftFallbackFingerAnchor"
    left_finger_anchor.position = left_wrist
    weapon_root.add_child(left_finger_anchor)
    _add_soldier_hand_fingers(left_finger_anchor, "LeftFallback")
    var right_finger_anchor := Node3D.new()
    right_finger_anchor.name = "RightFallbackFingerAnchor"
    right_finger_anchor.position = right_wrist
    weapon_root.add_child(right_finger_anchor)
    _add_soldier_hand_fingers(right_finger_anchor, "RightFallback")
    for wrist in [left_wrist, right_wrist]:
        var cuff_mesh := MeshInstance3D.new()
        var cuff_shape := CylinderMesh.new()
        cuff_shape.top_radius = 0.073
        cuff_shape.bottom_radius = 0.073
        cuff_shape.height = 0.075
        cuff_mesh.mesh = cuff_shape
        cuff_mesh.position = wrist
        cuff_mesh.material_override = cuff
        weapon_root.add_child(cuff_mesh)
    weapon_root.set_meta("two_hand_grip", true)
    weapon_root.set_meta("left_hand_target", left_wrist)
    weapon_root.set_meta("right_hand_target", right_wrist)


func _set_weapon_profile(profile: String) -> void:
    if not is_instance_valid(selected_unit):
        return
    if not _allowed_weapons_for_team(player_team).has(profile):
        if loadout_status:
            loadout_status.text = "该枪械不属于当前阵营的制式装备"
        return
    for i in range(units.size()):
        var unit: Dictionary = units[i]
        if unit.actor != selected_unit or String(unit.kind) != "INFANTRY":
            continue
        var damage := 16.0
        var magazine := 30
        var reload_time := 2.2
        match profile:
            "AK-12":
                damage = 17.0
                magazine = 30
                reload_time = 2.1
            "AK-74M":
                damage = 16.0
                magazine = 30
                reload_time = 2.2
            "M4A1":
                damage = 16.5
                magazine = 30
                reload_time = 2.0
            "HK416":
                damage = 17.0
                magazine = 30
                reload_time = 2.0
            "SCAR-L":
                damage = 18.0
                magazine = 30
                reload_time = 2.3
            "PKM":
                damage = 20.0
                magazine = 100
                reload_time = 4.2
            "SVD":
                damage = 27.0
                magazine = 10
                reload_time = 2.8
            "M249":
                damage = 18.0
                magazine = 100
                reload_time = 4.0
            "RPK-16":
                damage = 19.0
                magazine = 45
                reload_time = 3.0
            "M110":
                damage = 29.0
                magazine = 20
                reload_time = 2.6
            "VSS":
                damage = 24.0
                magazine = 20
                reload_time = 2.5
            "G36":
                damage = 17.0
                magazine = 30
                reload_time = 2.1
            "AUG":
                damage = 17.5
                magazine = 30
                reload_time = 2.2
            "MP5":
                damage = 14.0
                magazine = 30
                reload_time = 1.8
            "MG3":
                damage = 21.0
                magazine = 100
                reload_time = 4.4
        unit.weapon_name = profile
        unit.base_weapon_damage = damage
        unit.weapon_damage = damage
        unit.weapon_range = 90.0
        unit.base_magazine_size = magazine
        unit.magazine_size = magazine
        unit.ammo_in_mag = magazine
        unit.reserve_ammo = magazine * 4
        unit.base_reload_duration = reload_time
        unit.base_weapon_spread = 0.035 if profile in ["AK-12", "AK-74M", "M4A1", "HK416", "G36", "AUG"] else 0.042 if profile in ["SCAR-L", "RPK-16"] else 0.052 if profile in ["PKM", "M249", "MG3"] else 0.018
        unit.weapon_spread = float(unit.base_weapon_spread)
        unit.attachments = []
        units[i] = unit
        _refresh_weapon_visual(selected_unit, profile, [])
        _refresh_first_person_weapon(profile, [])
        if aiming_down_sights:
            _set_aiming(true)
        _refresh_loadout_status()
        _refresh_hud()
        return
    if loadout_status:
        loadout_status.text = "枪械配置仅适用于步兵单位"

func _toggle_attachment(attachment: String) -> void:
    if not is_instance_valid(selected_unit):
        return
    for i in range(units.size()):
        var unit: Dictionary = units[i]
        if unit.actor != selected_unit or String(unit.kind) != "INFANTRY":
            continue
        var attachments: Array = unit.get("attachments", [])
        if attachments.has(attachment):
            attachments.erase(attachment)
        else:
            if attachment.begins_with("optic_"):
                attachments.erase("optic_1x")
                attachments.erase("optic_4x")
            attachments.append(attachment)
        unit.attachments = attachments
        var base_damage := float(unit.get("base_weapon_damage", 16.0))
        unit.weapon_damage = base_damage
        unit.weapon_range = 90.0
        unit.weapon_spread = float(unit.get("base_weapon_spread", 0.035))
        unit.magazine_size = int(unit.get("base_magazine_size", 30))
        if attachments.has("optic_1x"):
            unit.weapon_range = 102.0
        if attachments.has("optic_4x"):
            unit.weapon_range = 125.0
        if attachments.has("suppressor"):
            unit.weapon_damage *= 0.94
            unit.weapon_range *= 0.92
            unit.weapon_spread *= 1.06
        if attachments.has("vertical_grip"):
            unit.weapon_spread *= 0.72
        if attachments.has("compensator"):
            unit.weapon_damage *= 1.02
        if attachments.has("laser"):
            unit.weapon_range *= 1.08
            unit.weapon_spread *= 0.82
        if attachments.has("bipod"):
            unit.weapon_range *= 1.12
            unit.weapon_spread *= 0.48
        if attachments.has("compensator"):
            unit.weapon_spread *= 0.84
        if attachments.has("extended_mag"):
            unit.magazine_size = int(float(unit.magazine_size) * 1.5)
        unit.ammo_in_mag = mini(int(unit.ammo_in_mag), int(unit.magazine_size))
        unit.attachments = attachments
        units[i] = unit
        _refresh_weapon_visual(selected_unit, String(unit.get("weapon_name", "AK-12")), attachments)
        _refresh_first_person_weapon(String(unit.get("weapon_name", "AK-12")), attachments)
        if aiming_down_sights:
            _set_aiming(true)
        _refresh_loadout_status()
        _refresh_hud()
        return
    if loadout_status:
        loadout_status.text = "配件配置仅适用于步兵单位"

func _set_loadout(ammo_type: String) -> void:
    if not is_instance_valid(selected_unit):
        return
    for i in range(units.size()):
        var unit: Dictionary = units[i]
        if unit.actor != selected_unit:
            continue
        var kind := String(unit.kind)
        var base_damage := float(unit.get("base_weapon_damage", 16.0)) if kind == "INFANTRY" else 42.0 if kind == "TANK" else 25.0 if kind == "IFV" else 18.0
        match ammo_type:
            "ap":
                unit.weapon_damage = 48.0 if kind == "INFANTRY" else base_damage * 1.65
                unit.weapon_radius = 0.65 if kind == "TANK" else 0.9
                unit.armor_penetration = 68.0 if kind == "INFANTRY" else 92.0 if kind == "TANK" else 72.0
                unit.ammo = "反装甲火箭" if kind == "INFANTRY" else "穿甲弹"
            "he":
                unit.weapon_damage = base_damage * 0.82
                unit.weapon_radius = 3.8 if kind == "TANK" else 2.2
                unit.armor_penetration = 2.0
                unit.ammo = "高爆弹"
            _:
                unit.weapon_damage = base_damage
                unit.weapon_radius = 1.2 if kind == "TANK" else 0.9
                unit.armor_penetration = 28.0 if kind == "TANK" else 18.0 if kind == "IFV" else 12.0
                unit.ammo = "标准弹"
        units[i] = unit
        _refresh_loadout_status()
        _refresh_hud()
        return

func _spawn_garage_unit(kind: String) -> void:
    if units.size() >= 48:
        if loadout_status:
            loadout_status.text = "战场单位已达48个上限"
        return
    var team := player_team
    if is_instance_valid(selected_unit):
        for unit in units:
            if unit.actor == selected_unit:
                team = int(unit.team)
                break
    var origin := selected_unit.global_position if is_instance_valid(selected_unit) else Vector3(-12, 0, -12)
    var offset := Vector3(8.0 + float(units.size() % 3) * 3.0, 0, 8.0 + float(units.size() % 4) * 2.0)
    var model_file := "infantry-soldier.glb" if kind == "INFANTRY" else "main-battle-tank.glb" if kind == "TANK" else "armored-carrier-8x8.glb" if kind == "APC" else "tracked-ifv.glb"
    _spawn_unit(team, kind, origin + offset, model_file)
    selected_unit = units[-1].actor
    _refresh_hud()
    _refresh_loadout_status()


func _spawn_garage_vehicle_variant(variant: String) -> void:
    if units.size() >= 48:
        if loadout_status:
            loadout_status.text = "战场单位已达48个上限"
        return
    var team := TEAM_RU
    if not _find_unit_record(selected_unit).is_empty():
        team = int(_find_unit_record(selected_unit).team)
    var origin := selected_unit.global_position if is_instance_valid(selected_unit) else Vector3(-12, 0, -12)
    _spawn_unit(team, "TANK", origin + Vector3(12.0, 0.0, 9.0), "main-battle-tank.glb")
    var index := units.size() - 1
    var record: Dictionary = units[index]
    record.vehicle_variant = variant
    match variant:
        "T-72B3":
            record.armor = 82.0
            record.weapon_damage = 44.0
            record.speed = 13.0
        "T-90M":
            record.armor = 96.0
            record.weapon_damage = 48.0
            record.speed = 12.0
        "M1A1":
            record.armor = 102.0
            record.weapon_damage = 47.0
            record.speed = 11.5
        "豹2A6":
            record.armor = 98.0
            record.weapon_damage = 49.0
            record.speed = 12.5
    units[index] = record
    _decorate_tank_variant(record.actor, variant)
    selected_unit = record.actor
    _refresh_hud()
    _refresh_loadout_status()

func _decorate_tank_variant(actor: Node3D, variant: String) -> void:
    # Replacing a garage vehicle's variant must not stack duplicate armor kits.
    for existing_detail in actor.get_children():
        if String(existing_detail.name).begins_with("VehicleVariant_"):
            existing_detail.queue_free()
    var detail_root := Node3D.new()
    detail_root.name = "VehicleVariant_" + variant
    actor.add_child(detail_root)
    # Variant kit follows the same 3x scale as the imported tank hull.
    detail_root.scale = Vector3.ONE * 1.5
    var armor_color := Color(0.30, 0.34, 0.27)
    var accent_color := Color(0.20, 0.23, 0.19)
    if variant == "M1A1":
        armor_color = Color(0.38, 0.39, 0.31)
        accent_color = Color(0.25, 0.26, 0.22)
    elif variant == "豹2A6":
        armor_color = Color(0.43, 0.42, 0.33)
        accent_color = Color(0.29, 0.28, 0.23)
    var armor := _make_material(armor_color, 0.88)
    var dark_metal := _make_material(accent_color, 0.72)
    # Distinct add-on armor packages, turret cheeks, smoke launchers and optics.
    var turret_width := 2.25 if variant == "M1A1" or variant == "豹2A6" else 1.95
    var turret_length := 2.75 if variant == "豹2A6" else 2.35
    _add_box_mesh(detail_root, Vector3(turret_width, 0.58, turret_length), Vector3(0, 2.05, -0.15), armor)
    _add_box_mesh(detail_root, Vector3(0.32, 0.50, 1.05), Vector3(-turret_width * 0.5 - 0.12, 2.02, 0.05), dark_metal)
    _add_box_mesh(detail_root, Vector3(0.32, 0.50, 1.05), Vector3(turret_width * 0.5 + 0.12, 2.02, 0.05), dark_metal)
    var barrel := MeshInstance3D.new()
    var barrel_mesh := CylinderMesh.new()
    barrel_mesh.top_radius = 0.095
    barrel_mesh.bottom_radius = 0.13
    barrel_mesh.height = 2.6
    barrel.mesh = barrel_mesh
    barrel.rotation.x = PI * 0.5
    barrel.position = Vector3(0, 2.15, -1.95)
    barrel.material_override = dark_metal
    detail_root.add_child(barrel)
    for side in [-1.0, 1.0]:
        for launcher in range(3):
            var tube := MeshInstance3D.new()
            var tube_mesh := CylinderMesh.new()
            tube_mesh.top_radius = 0.075
            tube_mesh.bottom_radius = 0.075
            tube_mesh.height = 0.42
            tube.mesh = tube_mesh
            tube.rotation.x = PI * 0.5
            tube.position = Vector3(side * 1.15, 2.08, 0.62 + float(launcher) * 0.22)
            tube.material_override = dark_metal
            detail_root.add_child(tube)
    if variant == "T-90M" or variant == "T-72B3":
        for side in [-1.0, 1.0]:
            for block in range(4):
                _add_box_mesh(detail_root, Vector3(0.52, 0.42, 0.62), Vector3(side * 1.48, 1.72, -1.25 + float(block) * 0.78), armor)
    else:
        _add_box_mesh(detail_root, Vector3(2.35, 0.30, 0.50), Vector3(0, 1.82, 1.58), armor)
    # Model-specific silhouette cues: turret cheeks, bustle, ERA and sensor housings.
    if variant == "T-72B3":
        for side in [-1.0, 1.0]:
            for block in range(3):
                var era := _add_box_mesh(detail_root, Vector3(0.46, 0.34, 0.48), Vector3(side * 1.24, 2.36, -0.82 + float(block) * 0.72), armor)
                era.rotation.z = side * -0.12
        _add_box_mesh(detail_root, Vector3(0.72, 0.34, 0.72), Vector3(0.0, 2.42, 0.62), dark_metal)
    elif variant == "T-90M":
        for side in [-1.0, 1.0]:
            var cheek := _add_box_mesh(detail_root, Vector3(0.54, 0.48, 1.38), Vector3(side * 1.24, 2.20, -0.35), armor)
            cheek.rotation.z = side * -0.18
            _add_box_mesh(detail_root, Vector3(0.12, 0.78, 1.85), Vector3(side * 1.78, 1.88, -0.15), dark_metal)
        _add_box_mesh(detail_root, Vector3(1.85, 0.36, 0.62), Vector3(0.0, 1.88, 1.72), armor)
        _add_box_mesh(detail_root, Vector3(0.34, 0.34, 0.42), Vector3(0.72, 2.55, 0.20), dark_metal)
    elif variant == "M1A1":
        for side in [-1.0, 1.0]:
            var cheek := _add_box_mesh(detail_root, Vector3(0.72, 0.62, 1.48), Vector3(side * 1.28, 2.10, -0.42), armor)
            cheek.rotation.z = side * -0.10
        _add_box_mesh(detail_root, Vector3(2.10, 0.58, 0.86), Vector3(0.0, 2.02, 1.42), armor)
        _add_box_mesh(detail_root, Vector3(0.40, 0.42, 0.58), Vector3(-0.86, 2.55, 0.18), dark_metal)
    elif variant == "豹2A6":
        for side in [-1.0, 1.0]:
            var cheek := _add_box_mesh(detail_root, Vector3(0.66, 0.54, 1.56), Vector3(side * 1.30, 2.16, -0.34), armor)
            cheek.rotation.z = side * -0.14
        _add_box_mesh(detail_root, Vector3(2.28, 0.48, 0.96), Vector3(0.0, 1.98, 1.48), armor)
        _add_box_mesh(detail_root, Vector3(0.32, 0.28, 0.50), Vector3(0.78, 2.54, 0.12), dark_metal)
    # Variant-specific hull kits make each garage choice readable beyond its paint color.
    if variant == "T-72B3":
        _add_box_mesh(detail_root, Vector3(2.62, 0.42, 1.10), Vector3(0, 1.22, -2.38), armor)
        for side in [-1.0, 1.0]:
            _add_box_mesh(detail_root, Vector3(0.22, 0.54, 3.45), Vector3(side * 1.53, 1.18, -0.12), dark_metal)
            _add_box_mesh(detail_root, Vector3(0.62, 0.44, 0.52), Vector3(side * 1.62, 1.66, 1.78), armor)
    elif variant == "T-90M":
        _add_box_mesh(detail_root, Vector3(2.72, 0.54, 1.16), Vector3(0, 1.30, -2.32), armor)
        for side in [-1.0, 1.0]:
            _add_box_mesh(detail_root, Vector3(0.24, 0.62, 3.62), Vector3(side * 1.58, 1.22, -0.08), dark_metal)
            for slat in range(4):
                var slat_bar := _add_box_mesh(detail_root, Vector3(0.08, 0.58, 0.08), Vector3(side * 1.82, 1.35, 0.82 + float(slat) * 0.30), armor)
                slat_bar.rotation.x = -0.18
    elif variant == "M1A1":
        _add_box_mesh(detail_root, Vector3(2.82, 0.48, 1.20), Vector3(0, 1.32, -2.25), armor)
        for side in [-1.0, 1.0]:
            for skirt_panel in range(4):
                var skirt := _add_box_mesh(detail_root, Vector3(0.20, 0.68, 0.86), Vector3(side * 1.64, 1.12, -1.30 + float(skirt_panel) * 0.90), armor)
                skirt.rotation.z = side * -0.035
            _add_box_mesh(detail_root, Vector3(0.30, 0.52, 0.58), Vector3(side * 1.48, 1.74, 1.88), dark_metal)
    elif variant == "豹2A6":
        _add_box_mesh(detail_root, Vector3(2.90, 0.52, 1.26), Vector3(0, 1.34, -2.28), armor)
        for side in [-1.0, 1.0]:
            for skirt_panel in range(5):
                var leopard_skirt := _add_box_mesh(detail_root, Vector3(0.22, 0.72, 0.72), Vector3(side * 1.68, 1.15, -1.52 + float(skirt_panel) * 0.78), armor)
                leopard_skirt.rotation.z = side * -0.045
        _add_box_mesh(detail_root, Vector3(2.10, 0.48, 0.84), Vector3(0, 1.70, 2.00), dark_metal)
    # Common functional-looking fittings: headlights, tow eyes and engine-deck grilles.
    var lamp_material := _make_material(Color(0.78, 0.69, 0.42), 0.28)
    for lamp_side in [-1.0, 1.0]:
        _add_box_mesh(detail_root, Vector3(0.18, 0.16, 0.12), Vector3(lamp_side * 1.08, 1.25, -2.72), lamp_material)
        _add_box_mesh(detail_root, Vector3(0.20, 0.12, 0.18), Vector3(lamp_side * 1.38, 0.88, 2.78), dark_metal)
    for grille_index in range(5):
        _add_box_mesh(detail_root, Vector3(0.09, 0.035, 0.62), Vector3(-0.38 + float(grille_index) * 0.19, 1.54, 2.16), dark_metal)
    # Shared visible periscope and commander optic blocks.
    for optic_index in range(3):
        var optic := _add_box_mesh(detail_root, Vector3(0.22, 0.16, 0.24), Vector3(-0.62 + float(optic_index) * 0.62, 2.42, -0.72), dark_metal)
        optic.rotation.y = float(optic_index) * 0.12
    # Additional silhouette and surface detail: track guards, six road wheels,
    # return rollers, segmented track pads, tow cables, hatch rims and grab rails.
    var rubber := _make_material(Color(0.055, 0.060, 0.055), 0.96)
    var wheel_metal := _make_material(Color(0.17, 0.18, 0.16), 0.82)
    var edge_metal := _make_material(Color(0.34, 0.35, 0.30), 0.72)
    for side in [-1.0, 1.0]:
        # Keep the exposed road wheels and track pads; omit the oversized solid
        # rubber side rail that appeared as a black rectangular cage around the hull.
        for wheel_index in range(7):
            var wheel_z := -2.30 + float(wheel_index) * 0.76
            var wheel := MeshInstance3D.new()
            var wheel_mesh := CylinderMesh.new()
            wheel_mesh.top_radius = 0.43 if wheel_index > 0 and wheel_index < 6 else 0.36
            wheel_mesh.bottom_radius = wheel_mesh.top_radius
            wheel_mesh.height = 0.20
            wheel.mesh = wheel_mesh
            wheel.rotation.z = PI * 0.5
            wheel.position = Vector3(side * 1.78, 0.58, wheel_z)
            wheel.material_override = wheel_metal
            detail_root.add_child(wheel)
            var hub := MeshInstance3D.new()
            var hub_mesh := CylinderMesh.new()
            hub_mesh.top_radius = 0.14
            hub_mesh.bottom_radius = 0.14
            hub_mesh.height = 0.22
            hub.mesh = hub_mesh
            hub.rotation.z = PI * 0.5
            hub.position = Vector3(side * 1.80, 0.58, wheel_z)
            hub.material_override = edge_metal
            detail_root.add_child(hub)
        for pad_index in range(22):
            var pad := _add_box_mesh(detail_root, Vector3(0.07, 0.10, 0.20), Vector3(side * 1.83, 0.20, -2.58 + float(pad_index) * 0.245), wheel_metal)
            pad.rotation.x = 0.0
        for grab_index in range(4):
            var grab := _add_box_mesh(detail_root, Vector3(0.055, 0.06, 0.34), Vector3(side * 1.54, 1.62, -1.32 + float(grab_index) * 0.82), edge_metal)
            grab.rotation.z = side * 0.12
    # Raised commander hatch, loader hatch, exhaust covers and tow fittings.
    for hatch_data in [
        [Vector3(0.78, 0.12, 0.78), Vector3(-0.62, 2.46, -0.42)],
        [Vector3(0.66, 0.12, 0.66), Vector3(0.66, 2.46, 0.28)]
    ]:
        _add_box_mesh(detail_root, hatch_data[0], hatch_data[1], edge_metal)
    for exhaust_side in [-1.0, 1.0]:
        _add_box_mesh(detail_root, Vector3(0.42, 0.18, 0.62), Vector3(exhaust_side * 0.92, 1.48, 2.36), rubber)
        _add_box_mesh(detail_root, Vector3(0.12, 0.12, 0.72), Vector3(exhaust_side * 1.92, 0.82, 2.48), edge_metal)

    # Model-specific sighting and weapon fittings. These are separate meshes so
    # the Abrams and Leopard silhouettes do not collapse into a recolored generic tank.
    var glass_lens := _make_material(Color(0.12, 0.28, 0.24), 0.18)
    var barrel_sleeve := _make_material(Color(0.24, 0.25, 0.22), 0.76)
    var coax_barrel := MeshInstance3D.new()
    var coax_mesh := CylinderMesh.new()
    coax_mesh.top_radius = 0.035
    coax_mesh.bottom_radius = 0.035
    coax_mesh.height = 1.28
    coax_barrel.mesh = coax_mesh
    coax_barrel.rotation.x = PI * 0.5
    coax_barrel.position = Vector3(-0.36, 2.12, -1.78)
    coax_barrel.material_override = dark_metal
    detail_root.add_child(coax_barrel)
    if variant == "M1A1":
        # Abrams: angular bustle, thermal sleeve, commander's cupola and CITV-style optic.
        _add_box_mesh(detail_root, Vector3(1.72, 0.48, 1.52), Vector3(0.0, 2.12, 1.52), armor)
        _add_box_mesh(detail_root, Vector3(0.56, 0.18, 0.64), Vector3(-0.62, 2.57, -0.32), dark_metal)
        _add_box_mesh(detail_root, Vector3(0.34, 0.28, 0.32), Vector3(0.76, 2.66, -0.62), glass_lens)
        var sleeve := MeshInstance3D.new()
        var sleeve_mesh := CylinderMesh.new()
        sleeve_mesh.top_radius = 0.19
        sleeve_mesh.bottom_radius = 0.19
        sleeve_mesh.height = 0.78
        sleeve.mesh = sleeve_mesh
        sleeve.rotation.x = PI * 0.5
        sleeve.position = Vector3(0.0, 2.15, -1.20)
        sleeve.material_override = barrel_sleeve
        detail_root.add_child(sleeve)
        for antenna_side in [-1.0, 1.0]:
            var antenna := _add_box_mesh(detail_root, Vector3(0.025, 1.18, 0.025), Vector3(antenna_side * 0.82, 3.12, 0.62), dark_metal)
            antenna.rotation.z = antenna_side * -0.035
    elif variant == "豹2A6":
        # Leopard 2A6: longer L/55 gun profile, wedge-shaped cheeks and rear bustle.
        _add_box_mesh(detail_root, Vector3(1.96, 0.42, 1.72), Vector3(0.0, 2.08, 1.62), armor)
        _add_box_mesh(detail_root, Vector3(0.46, 0.24, 0.46), Vector3(0.88, 2.56, -0.54), glass_lens)
        _add_box_mesh(detail_root, Vector3(0.48, 0.20, 0.52), Vector3(-0.84, 2.52, -0.42), dark_metal)
        var muzzle_ring := MeshInstance3D.new()
        var ring_mesh := CylinderMesh.new()
        ring_mesh.top_radius = 0.15
        ring_mesh.bottom_radius = 0.15
        ring_mesh.height = 0.16
        muzzle_ring.mesh = ring_mesh
        muzzle_ring.rotation.x = PI * 0.5
        muzzle_ring.position = Vector3(0.0, 2.15, -3.22)
        muzzle_ring.material_override = edge_metal
        detail_root.add_child(muzzle_ring)
        for antenna_side in [-1.0, 1.0]:
            var antenna := _add_box_mesh(detail_root, Vector3(0.025, 1.10, 0.025), Vector3(antenna_side * 0.96, 3.05, 0.58), dark_metal)
            antenna.rotation.z = antenna_side * -0.03
    # The imported tank hull remains the primary high-quality shadow caster.
    # Tiny procedural fittings do not need individual shadow-map draws.
    for detail_mesh_node in detail_root.find_children("*", "MeshInstance3D", true, false):
        var detail_mesh := detail_mesh_node as MeshInstance3D
        if is_instance_valid(detail_mesh):
            detail_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _aim_vehicle_turret() -> void:
    if not is_instance_valid(mounted_vehicle):
        return
    var parts := mounted_vehicle.find_children("*", "Node3D", true, false)
    for part in parts:
        var lower_name := String(part.name).to_lower()
        if lower_name.contains("turret") or lower_name.contains("炮塔") or lower_name.contains("tower"):
            part.rotation.y = wrapf(camera_yaw - mounted_vehicle.rotation.y, -PI, PI)
            part.rotation.x = camera_pitch
            return

func _toggle_vehicle_crew(button: Button) -> void:
    if is_instance_valid(mounted_vehicle) and is_instance_valid(mounted_soldier):
        if selected_unit == mounted_vehicle:
            crew_camera = not crew_camera
            button.text = "退出乘员视角" if crew_camera else "乘员视角"
            camera_mode = 1
        elif selected_unit == mounted_soldier:
            _dismount_vehicle()
            button.text = "进入载具"
        else:
            _dismount_vehicle()
            button.text = "进入载具"
        _update_camera()
        _refresh_hud()
        return
    if not is_instance_valid(selected_unit):
        if ui_label:
            ui_label.text = "先选择一名步兵，再靠近己方载具"
        return
    var selected_record := _find_unit_record(selected_unit)
    if selected_record.is_empty() or String(selected_record.kind) != "INFANTRY":
        if ui_label:
            ui_label.text = "只有步兵可以进入载具"
        return
    var nearest_vehicle: CharacterBody3D
    var nearest_distance := 18.0
    for unit in units:
        if not unit.alive or int(unit.team) != int(selected_record.team):
            continue
        if String(unit.kind) == "INFANTRY":
            continue
        var candidate: CharacterBody3D = unit.actor
        var distance := selected_unit.global_position.distance_to(candidate.global_position)
        if distance < nearest_distance:
            nearest_distance = distance
            nearest_vehicle = candidate
    if not is_instance_valid(nearest_vehicle):
        if ui_label:
            ui_label.text = "附近没有己方载具（18米内）"
        return
    mounted_vehicle = nearest_vehicle
    mounted_soldier = selected_unit
    mounted_soldier.reparent(mounted_vehicle)
    mounted_soldier.position = Vector3(0.0, 0.15, -0.45)
    mounted_soldier.collision_layer = 0
    mounted_soldier.collision_mask = 0
    mounted_soldier.visible = false
    for i in range(units.size()):
        if units[i].actor == mounted_soldier:
            var record: Dictionary = units[i]
            record.mounted = true
            units[i] = record
            break
    selected_unit = mounted_vehicle
    direct_control = true
    crew_camera = false
    camera_mode = 1
    button.text = "乘员视角"
    if ui_label:
        ui_label.text = "已进入载具：方向键驾驶，按钮切换乘员视角"
    _update_camera()
    _refresh_hud()

func _dismount_vehicle_from_button() -> void:
    if not is_instance_valid(mounted_vehicle) or not is_instance_valid(mounted_soldier):
        if ui_label:
            ui_label.text = "当前没有乘坐载具"
        return
    _dismount_vehicle()
    direct_control = true
    first_person_camera = true
    player_crouched = false
    player_vertical_speed = 0.0
    _update_camera()
    _refresh_hud()

func _dismount_vehicle() -> void:
    if not is_instance_valid(mounted_vehicle) or not is_instance_valid(mounted_soldier):
        mounted_vehicle = null
        mounted_soldier = null
        crew_camera = false
        return
    var exit_position := mounted_vehicle.global_position + mounted_vehicle.global_transform.basis * Vector3(3.2, 0.0, 1.5)
    mounted_soldier.reparent(self)
    mounted_soldier.global_position = exit_position
    mounted_soldier.collision_layer = 2
    mounted_soldier.collision_mask = 3
    mounted_soldier.visible = true
    for i in range(units.size()):
        if units[i].actor == mounted_soldier:
            var record: Dictionary = units[i]
            record.mounted = false
            units[i] = record
            break
    selected_unit = mounted_soldier
    mounted_vehicle = null
    mounted_soldier = null
    crew_camera = false
    direct_control = false
    move_vector = Vector2.ZERO

func _find_unit_record(actor: CharacterBody3D) -> Dictionary:
    for unit in units:
        if unit.actor == actor:
            return unit
    return {}

func _cycle_camera_mode(button: Button) -> void:
    camera_mode = (camera_mode + 1) % 3
    var names := ["镜头：战术", "镜头：近距", "镜头：俯瞰"]
    button.text = names[camera_mode]
    _update_camera()

func _add_move_button(parent: HBoxContainer, caption: String, direction: Vector2) -> void:
    var button := Button.new()
    button.text = caption
    button.custom_minimum_size = Vector2(86, 60)
    button.button_down.connect(_handle_move_button.bind(direction))
    button.button_up.connect(func(): move_vector = Vector2.ZERO)
    parent.add_child(button)

func _handle_move_button(direction: Vector2) -> void:
    if direct_control:
        move_vector = direction
        return
    if not is_instance_valid(selected_unit):
        return
    var forward := Vector3(sin(camera_yaw), 0.0, cos(camera_yaw))
    var right := Vector3(forward.z, 0.0, -forward.x)
    var world_direction := (right * direction.x - forward * direction.y).normalized()
    var destination := selected_unit.global_position + world_direction * 28.0
    destination.y = _terrain_height(destination.x, destination.z)
    _issue_move_target(destination)

func _toggle_squad_command(button: Button) -> void:
    squad_command = not squad_command
    button.text = "小队命令：开" if squad_command else "小队命令：关"
    if ui_label:
        ui_label.text = "小队编队移动：已开启" if squad_command else "单兵移动命令"

func _cycle_squad_stance(button: Button) -> void:
    squad_stance = (squad_stance + 1) % 3
    var stance_names := ["战术：推进", "战术：坚守", "战术：撤退"]
    button.text = stance_names[squad_stance]
    if ui_label:
        ui_label.text = "小队战术已切换：" + ["推进", "坚守", "撤退"][squad_stance]


func _toggle_control_mode(button: Button) -> void:
    direct_control = not direct_control
    button.text = "直接控制：开" if direct_control else "直接控制：关"
    move_vector = Vector2.ZERO
    if ui_label:
        ui_label.text = "直接控制所选单位" if direct_control else "指挥模式：单位按命令与AI行动"


func _toggle_first_person(button: Button) -> void:
    if not is_instance_valid(selected_unit):
        return
    var record := _find_unit_record(selected_unit)
    if record.is_empty() or String(record.kind) != "INFANTRY":
        if ui_label:
            ui_label.text = "第一人称视角需要选择步兵"
        return
    first_person_camera = not first_person_camera
    direct_control = first_person_camera
    if first_person_reticle:
        first_person_reticle.visible = first_person_camera
    if button:
        button.text = "退出第一人称" if first_person_camera else "第一人称"
    crew_camera = false
    camera_mode = 0
    camera_pitch = 0.0 if first_person_camera else 0.78
    if ui_label:
        ui_label.text = "第一人称步兵视角" if first_person_camera else "第三人称战术视角"
    _update_camera()


func _toggle_pause() -> void:
    paused = not paused
    if ui_label:
        ui_label.text = "演示已暂停" if paused else "普通前线 0.101 · 战场运行中"

func _update_move_stick(screen_position: Vector2) -> void:
    var offset := screen_position - move_stick_origin
    var radius := 66.0
    if offset.length() > radius:
        offset = offset.normalized() * radius
    move_vector = offset / radius
    if move_vector.length() < 0.16:
        move_vector = Vector2.ZERO
    if is_instance_valid(move_stick_knob):
        move_stick_knob.position = Vector2(50, 50) + offset

func _set_fire_held(held: bool) -> void:
    fire_held = held
    if held:
        _fire_selected()

func _set_sprint(enabled: bool) -> void:
    player_sprinting = enabled and not player_crouched and not aiming_down_sights

func _set_crouch(enabled: bool) -> void:
    player_crouched = enabled
    if enabled:
        player_sprinting = false
    if is_instance_valid(selected_unit):
        var body_shape := selected_unit.get_node_or_null("CollisionShape3D") as CollisionShape3D
        if body_shape and body_shape.shape is CapsuleShape3D:
            var capsule := body_shape.shape as CapsuleShape3D
            capsule.height = 1.25 if enabled else 1.9
            body_shape.position.y = 0.625 if enabled else 0.95
    _update_camera()

func _request_jump() -> void:
    if not is_instance_valid(selected_unit) or player_crouched or not first_person_camera:
        return
    var floor_y := _terrain_height(selected_unit.global_position.x, selected_unit.global_position.z)
    if selected_unit.global_position.y <= floor_y + 0.12:
        player_vertical_speed = 7.2

func _set_aiming(enabled: bool) -> void:
    aiming_down_sights = enabled
    if enabled:
        player_sprinting = false
    var optic_fov := 48.0
    if enabled and is_instance_valid(selected_unit):
        var aim_record := _find_unit_record(selected_unit)
        var attachments: Array = aim_record.get("attachments", [])
        if attachments.has("optic_4x"):
            optic_fov = 22.0
        elif attachments.has("optic_1x"):
            optic_fov = 38.0
    camera.fov = optic_fov if enabled else player_base_fov
    if first_person_reticle:
        first_person_reticle.text = "·" if enabled else "＋"
        first_person_reticle.add_theme_font_size_override("font_size", 18 if enabled else 30)

func _cycle_player_weapon() -> void:
    if not is_instance_valid(selected_unit):
        return
    var profiles := _allowed_weapons_for_team(player_team)
    weapon_cycle_index = (weapon_cycle_index + 1) % profiles.size()
    _set_weapon_profile(profiles[weapon_cycle_index])
    if ui_label:
        ui_label.text = "已切换武器：" + profiles[weapon_cycle_index]

func _is_paved_surface(x: float, z: float) -> bool:
    # Asphalt, curb and pedestrian slab footprints. The adjacent green strips
    # deliberately remain available for grass, shrubs and small trees.
    if absf(z) < 12.0 and absf(x) < 360.0:
        return true
    if z > -350.0 and z < 270.0 and absf(x + 28.0) < 12.0:
        return true
    if z > -336.0 and z < 284.0 and absf(x - 31.0) < 11.0:
        return true
    return false

func _cached_unit_ground_height(unit: Dictionary, actor: Node3D, delta: float) -> float:
    # Runtime actors do not need to re-run the full crater + trench spatial query
    # every physics frame. Refresh at 12.5 Hz, or immediately after meaningful
    # movement, while leaving terrain mesh sampling at full precision.
    var timer := float(unit.get("ground_sample_timer", 0.0)) - delta
    var sample_position := Vector2(actor.global_position.x, actor.global_position.z)
    var previous_position: Vector2 = unit.get("ground_sample_position", Vector2(INF, INF))
    var needs_sample := timer <= 0.0 or sample_position.distance_squared_to(previous_position) >= 0.64
    if needs_sample:
        var sampled_height := _terrain_height(sample_position.x, sample_position.y)
        unit.ground_sample_y = sampled_height
        unit.ground_sample_position = sample_position
        unit.ground_sample_timer = 0.08
        return sampled_height
    unit.ground_sample_timer = timer
    return float(unit.get("ground_sample_y", 0.0))


func _terrain_height(x: float, z: float) -> float:
    # Keep the complete street corridor level so asphalt, curbs and sidewalks
    # cannot be pierced by the procedural hills or crater bowls underneath.
    if absf(z) < 15.5 and absf(x) < 360.0:
        return 0.0
    if absf(x + 28.0) < 15.5 and z > -350.0 and z < 270.0:
        return 0.0
    if absf(x - 31.0) < 15.5 and z > -336.0 and z < 284.0:
        return 0.0
    var height := 0.22 * sin(x * 0.018) * cos(z * 0.021)
    var crater_cell := Vector2i(floori(x / 32.0), floori(z / 32.0))
    var nearby_craters: Array = crater_spatial_index.get(crater_cell, [])
    for crater in nearby_craters:
        var distance := Vector2(x - float(crater.x), z - float(crater.z)).length()
        if distance < float(crater.r):
            var t := distance / float(crater.r)
            height = minf(height, -float(crater.depth) * pow(1.0 - t * t, 1.35))
        elif distance < float(crater.r) * 1.28:
            var rim_t := (distance - float(crater.r)) / (float(crater.r) * 0.28)
            height = maxf(height, 0.16 * sin(PI * rim_t))
    var trench_distance := _distance_to_trench(x, z)
    if trench_distance < 4.2:
        height = minf(height, -1.15 * (1.0 - pow(trench_distance / 4.2, 2.0)))
    elif trench_distance < 6.0:
        height = maxf(height, 0.22)
    return height

func _trench_routes() -> Array:
    return [
        [Vector2(-260, -70), Vector2(-245, -70), Vector2(-245, -52), Vector2(-210, -52), Vector2(-210, -34), Vector2(-178, -34), Vector2(-178, -12), Vector2(-145, -12), Vector2(-145, 8), Vector2(-110, 8), Vector2(-110, 28), Vector2(-72, 28), Vector2(-72, 48), Vector2(-36, 48), Vector2(-36, 68), Vector2(4, 68), Vector2(4, 88), Vector2(42, 88), Vector2(42, 108), Vector2(78, 108), Vector2(78, 126), Vector2(116, 126)],
        [Vector2(150, -180), Vector2(150, -160), Vector2(176, -160), Vector2(176, -140), Vector2(205, -140), Vector2(205, -118), Vector2(236, -118), Vector2(236, -96), Vector2(265, -96), Vector2(265, -74), Vector2(292, -74)],
        [Vector2(-300, 150), Vector2(-280, 150), Vector2(-280, 170), Vector2(-250, 170), Vector2(-250, 190), Vector2(-220, 190), Vector2(-220, 210), Vector2(-190, 210), Vector2(-190, 230)]
    ]

func _build_trench_spatial_index() -> void:
    trench_segment_grid.clear()
    for points in trench_routes_cache:
        for segment_index in range(points.size() - 1):
            var a: Vector2 = points[segment_index]
            var b: Vector2 = points[segment_index + 1]
            var segment_record := {"a": a, "b": b}
            var min_x := floori((minf(a.x, b.x) - TRENCH_QUERY_MARGIN) / TRENCH_SPATIAL_CELL_SIZE)
            var max_x := floori((maxf(a.x, b.x) + TRENCH_QUERY_MARGIN) / TRENCH_SPATIAL_CELL_SIZE)
            var min_z := floori((minf(a.y, b.y) - TRENCH_QUERY_MARGIN) / TRENCH_SPATIAL_CELL_SIZE)
            var max_z := floori((maxf(a.y, b.y) + TRENCH_QUERY_MARGIN) / TRENCH_SPATIAL_CELL_SIZE)
            for cell_z in range(min_z, max_z + 1):
                for cell_x in range(min_x, max_x + 1):
                    var cell := Vector2i(cell_x, cell_z)
                    if not trench_segment_grid.has(cell):
                        trench_segment_grid[cell] = []
                    trench_segment_grid[cell].append(segment_record)


func _distance_to_trench(x: float, z: float) -> float:
    var p := Vector2(x, z)
    var cell := Vector2i(floori(x / TRENCH_SPATIAL_CELL_SIZE), floori(z / TRENCH_SPATIAL_CELL_SIZE))
    var candidates: Array = trench_segment_grid.get(cell, [])
    var best_sq := TRENCH_QUERY_MARGIN * TRENCH_QUERY_MARGIN
    for segment_record in candidates:
        var a: Vector2 = segment_record.a
        var b: Vector2 = segment_record.b
        var segment := b - a
        var length_sq := maxf(segment.length_squared(), 0.001)
        var t := clampf((p - a).dot(segment) / length_sq, 0.0, 1.0)
        best_sq = minf(best_sq, p.distance_squared_to(a + segment * t))
    return sqrt(best_sq)

func _build_terrain() -> void:
    var slab := MeshInstance3D.new()
    var slab_mesh := BoxMesh.new()
    slab_mesh.size = Vector3(MAP_SIZE, 5.0, MAP_SIZE)
    slab.mesh = slab_mesh
    slab.position.y = -4.0
    # Soil-colored foundation prevents any unloaded terrain chunk from
    # exposing a flat light-grey concrete plate during streaming.
    slab.material_override = _make_material(Color(0.27, 0.185, 0.115), 0.99)
    add_child(slab)
    terrain_worker_load.clear()
    for worker_index in range(10):
        terrain_worker_load.append(0)
    # Queue the starting 3x3 around spawn. Mesh vertices are emitted in small
    # frame slices so the main thread never builds an entire high-detail chunk at once.
    var start_chunk := Vector2i(3, 3)
    for z in range(CHUNKS_PER_AXIS):
        for x in range(CHUNKS_PER_AXIS):
            var chunk := Vector2i(x, z)
            if abs(x - start_chunk.x) <= 1 and abs(z - start_chunk.y) <= 1:
                terrain_chunk_queue.append(chunk)
                terrain_chunks_requested[chunk] = true
    ui_label.text = "普通前线 0.101 · 正在分帧生成初始高精度地形"
    await get_tree().process_frame


func _initialize_terrain_workers() -> void:
    if terrain_worker_load.is_empty():
        for worker_index in range(10):
            terrain_worker_load.append(0)
    _queue_visible_terrain_chunks()


func _queue_visible_terrain_chunks() -> void:
    var focus := Vector3(-10.0, 0.0, -10.0)
    if is_instance_valid(selected_unit):
        focus = selected_unit.global_position
    var center_x := clampi(floori((focus.x + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1)
    var center_z := clampi(floori((focus.z + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1)
    for z in range(maxi(0, center_z - 2), mini(CHUNKS_PER_AXIS, center_z + 3)):
        for x in range(maxi(0, center_x - 2), mini(CHUNKS_PER_AXIS, center_x + 3)):
            var key := Vector2i(x, z)
            if terrain_chunks_built.has(key) or terrain_chunks_requested.has(key):
                continue
            terrain_chunk_queue.append(key)
            terrain_chunks_requested[key] = true
    terrain_chunk_queue.sort_custom(func(a: Vector2i, b: Vector2i):
        return Vector2(a.x - center_x, a.y - center_z).length_squared() < Vector2(b.x - center_x, b.y - center_z).length_squared()
    )


func _dispatch_terrain_workers() -> void:
    if terrain_worker_load.size() < 10:
        return
    if terrain_chunk_build_state.is_empty():
        if terrain_chunk_queue.is_empty():
            return
        var next_chunk: Vector2i = terrain_chunk_queue.pop_front()
        var surface := SurfaceTool.new()
        surface.begin(Mesh.PRIMITIVE_TRIANGLES)
        terrain_chunk_build_state = {"cx": next_chunk.x, "cz": next_chunk.y, "row": 0, "surface": surface}
    var cx := int(terrain_chunk_build_state.cx)
    var cz := int(terrain_chunk_build_state.cz)
    var row_start := int(terrain_chunk_build_state.row)
    var row_end := row_start
    var build_started_usec := Time.get_ticks_usec()
    var surface := terrain_chunk_build_state.surface as SurfaceTool
    var start_x := -MAP_SIZE * 0.5 + float(cx) * CHUNK_SIZE
    var start_z := -MAP_SIZE * 0.5 + float(cz) * CHUNK_SIZE
    var step := CHUNK_SIZE / float(CELLS_PER_CHUNK)
    while row_end < CELLS_PER_CHUNK:
        var z := row_end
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
        row_end += 1
        if Time.get_ticks_usec() - build_started_usec >= TERRAIN_BUILD_BUDGET_USEC:
            break
    terrain_chunk_build_state.row = row_end
    if row_end < CELLS_PER_CHUNK:
        return
    # Merge identical grid vertices before normal generation to avoid storing six full vertices per cell.
    surface.index()
    surface.generate_normals()
    var mesh_instance := MeshInstance3D.new()
    mesh_instance.mesh = surface.commit()
    mesh_instance.material_override = terrain_material
    mesh_instance.name = "TerrainChunk_%d_%d" % [cx, cz]
    add_child(mesh_instance)
    terrain_chunks_built[Vector2i(cx, cz)] = true
    terrain_chunks_completed += 1
    var worker_index := terrain_worker_cursor % 10
    terrain_worker_cursor += 1
    terrain_worker_load[worker_index] += 1
    terrain_chunk_build_state.clear()
    # Decoration is batched with MultiMesh; retain the full detail density.
    _add_chunk_ground_detail(cx, cz)
    _add_chunk_crater_visuals(cx, cz)
    if ui_label and terrain_chunks_completed < terrain_chunks_total:
        ui_label.text = "普通前线 0.101 · 地形区块 %d/%d" % [terrain_chunks_completed, terrain_chunks_total]

func _create_terrain_chunk(cx: int, cz: int) -> void:
    # Chunk construction is performed by _dispatch_terrain_workers in bounded row slices.
    # Keep this guard so no legacy caller can accidentally trigger a blocking full build.
    if not terrain_chunks_requested.has(Vector2i(cx, cz)):
        terrain_chunks_requested[Vector2i(cx, cz)] = true
        terrain_chunk_queue.append(Vector2i(cx, cz))

func _add_terrain_vertex(surface: SurfaceTool, point: Vector3, uv: Vector2) -> void:
    var broad_noise := sin(point.x * 0.018 + point.z * 0.011) * cos(point.z * 0.023 - point.x * 0.009)
    var fine_noise := sin(point.x * 0.071) * cos(point.z * 0.063) + 0.42 * sin(point.x * 0.19 + point.z * 0.13)
    var field_mix := clampf(0.48 + broad_noise * 0.24 + fine_noise * 0.16, 0.0, 1.0)
    # Darker European field palette: visible olive grass, exposed brown earth and mixed churned soil instead of pale/washed-out ground.
    var grass_tint := Color(0.22, 0.30, 0.16).lerp(Color(0.34, 0.39, 0.20), field_mix)
    var soil_tint := Color(0.31, 0.22, 0.14).lerp(Color(0.43, 0.31, 0.20), field_mix)
    var scrub_mask := clampf((broad_noise + 0.22) * 1.2, 0.0, 0.72)
    var tint := grass_tint.lerp(soil_tint, scrub_mask)
    # Explicit street palette: dark asphalt underlay, concrete walks and
    # green planted strips. The green bands are visible between curb meshes.
    if absf(point.x) < 360.0 and absf(point.z) < 14.3:
        var street_offset := absf(point.z)
        if street_offset < 9.0:
            tint = Color(0.29, 0.30, 0.29)
        elif street_offset < 11.9:
            tint = Color(0.62, 0.63, 0.59)
        else:
            tint = Color(0.42, 0.58, 0.29)
    for street_x in [-28.0, 31.0]:
        var street_offset_x := absf(point.x - street_x)
        var half_road_width := 9.0 if street_x < 0.0 else 8.0
        if point.z > -350.0 and point.z < 284.0 and street_offset_x < 14.3:
            if street_offset_x < half_road_width:
                tint = Color(0.24, 0.255, 0.245)
            elif street_offset_x < 11.9:
                tint = Color(0.46, 0.47, 0.44)
            else:
                tint = Color(0.22, 0.34, 0.17)
    surface.set_color(tint)
    surface.set_uv(uv)
    surface.add_vertex(point)

func _add_chunk_ground_detail(cx: int, cz: int) -> void:
    # Batch the same visible ground detail into MultiMeshes. The previous version
    # created more than 100 scene nodes per chunk, causing progressive Android stalls.
    var detail_rng := RandomNumberGenerator.new()
    detail_rng.seed = int(cx * 92821 + cz * 68917 + 20261225)
    var origin_x := -MAP_SIZE * 0.5 + float(cx) * CHUNK_SIZE
    var origin_z := -MAP_SIZE * 0.5 + float(cz) * CHUNK_SIZE
    var grass_material := _cached_detail_material("grass", Color(0.28, 0.34, 0.22), 1.0)
    var dry_material := _cached_detail_material("dry_grass", Color(0.48, 0.43, 0.29), 1.0)
    var rock_material := _cached_detail_material("rock", Color(0.34, 0.33, 0.29), 1.0)
    var grass_transforms: Array[Transform3D] = []
    var dry_transforms: Array[Transform3D] = []
    var grass_blade := BoxMesh.new()
    grass_blade.size = Vector3(0.10, 1.0, 0.07)
    for i in range(22):
        var px := origin_x + detail_rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        var pz := origin_z + detail_rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        if _is_paved_surface(px, pz) or _distance_to_trench(px, pz) < 7.0:
            continue
        var is_dry := detail_rng.randf() > 0.55
        for blade in range(3):
            var height := detail_rng.randf_range(0.25, 0.62)
            var tilt := detail_rng.randf_range(-0.42, 0.42)
            var rotation_y := float(blade) * TAU / 3.0
            var transform := Transform3D(Basis.from_euler(Vector3(0.0, rotation_y, tilt)).scaled(Vector3(1.0, height, 1.0)), Vector3(px, _terrain_height(px, pz) + height * 0.5, pz))
            if is_dry:
                dry_transforms.append(transform)
            else:
                grass_transforms.append(transform)
    _add_multimesh_batch(grass_blade, grass_material, grass_transforms, "GrassBlades")
    _add_multimesh_batch(grass_blade, dry_material, dry_transforms, "DryGrassBlades")

    var rock_mesh := SphereMesh.new()
    rock_mesh.radius = 0.5
    rock_mesh.height = 0.5
    var rock_transforms: Array[Transform3D] = []
    for i in range(7):
        var rx := origin_x + detail_rng.randf_range(5.0, CHUNK_SIZE - 5.0)
        var rz := origin_z + detail_rng.randf_range(5.0, CHUNK_SIZE - 5.0)
        if _is_paved_surface(rx, rz):
            continue
        var size := detail_rng.randf_range(0.25, 0.85)
        var rock_basis := Basis.from_euler(Vector3(0.0, detail_rng.randf_range(0.0, TAU), 0.0)).scaled(Vector3(size, size * 0.45, size * 0.72))
        rock_transforms.append(Transform3D(rock_basis, Vector3(rx, _terrain_height(rx, rz) + size * 0.18, rz)))
    _add_multimesh_batch(rock_mesh, rock_material, rock_transforms, "GroundRocks")

    var scrub_mesh := BoxMesh.new()
    scrub_mesh.size = Vector3(0.07, 1.0, 0.08)
    var scrub_green: Array[Transform3D] = []
    var scrub_dry: Array[Transform3D] = []
    for i in range(12):
        var sx := origin_x + detail_rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        var sz := origin_z + detail_rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        if _is_paved_surface(sx, sz) or _distance_to_trench(sx, sz) < 6.5:
            continue
        var is_dry := detail_rng.randf() > 0.5
        for branch in range(4):
            var twig_size := detail_rng.randf_range(0.35, 0.8)
            var twig_position := Vector3(sx + detail_rng.randf_range(-0.35, 0.35), _terrain_height(sx, sz) + twig_size * 0.45, sz + detail_rng.randf_range(-0.35, 0.35))
            var twig_basis := Basis.from_euler(Vector3(0.0, detail_rng.randf_range(0.0, TAU), detail_rng.randf_range(-0.55, 0.55))).scaled(Vector3(1.0, twig_size, 1.0))
            var twig_transform := Transform3D(twig_basis, twig_position)
            if is_dry:
                scrub_dry.append(twig_transform)
            else:
                scrub_green.append(twig_transform)
    _add_multimesh_batch(scrub_mesh, grass_material, scrub_green, "ScrubGreen")
    _add_multimesh_batch(scrub_mesh, dry_material, scrub_dry, "ScrubDry")

    if detail_rng.randf() > 0.42:
        var rut_x := origin_x + detail_rng.randf_range(12.0, CHUNK_SIZE - 12.0)
        var rut_z := origin_z + detail_rng.randf_range(12.0, CHUNK_SIZE - 12.0)
        if _distance_to_trench(rut_x, rut_z) > 10.0 and not _is_paved_surface(rut_x, rut_z):
            var rut_mesh := BoxMesh.new()
            rut_mesh.size = Vector3(0.42, 0.035, 13.0)
            var rut_transforms: Array[Transform3D] = []
            for side in [-1.0, 1.0]:
                var rut_position := Vector3(rut_x + side * 1.15, _terrain_height(rut_x, rut_z) + 0.025, rut_z)
                var rut_basis := Basis.from_euler(Vector3(0.0, detail_rng.randf_range(-0.45, 0.45), 0.0))
                rut_transforms.append(Transform3D(rut_basis, rut_position))
            _add_multimesh_batch(rut_mesh, _cached_detail_material("wheel_rut", Color(0.24, 0.22, 0.17), 1.0), rut_transforms, "WheelRuts")


func _add_multimesh_batch(mesh: Mesh, material: Material, transforms: Array[Transform3D], batch_name: String) -> void:
    if transforms.is_empty():
        return
    var batch := MultiMesh.new()
    batch.transform_format = MultiMesh.TRANSFORM_3D
    batch.mesh = mesh
    batch.instance_count = transforms.size()
    for i in range(transforms.size()):
        batch.set_instance_transform(i, transforms[i])
    var instance := MultiMeshInstance3D.new()
    instance.name = batch_name
    instance.multimesh = batch
    instance.material_override = material
    add_child(instance)

func _add_chunk_crater_visuals(cx: int, cz: int) -> void:
    var start_x := -MAP_SIZE * 0.5 + float(cx) * CHUNK_SIZE
    var start_z := -MAP_SIZE * 0.5 + float(cz) * CHUNK_SIZE
    var scorched_material := _cached_detail_material("crater_scorch", Color(0.16, 0.145, 0.12), 1.0)
    var scorch_edge_material := _cached_detail_material("crater_scorch_edge", Color(0.22, 0.19, 0.15), 1.0)
    var rim_material := _cached_detail_material("crater_rim", Color(0.31, 0.25, 0.18), 1.0)
    var debris_material := _cached_detail_material("crater_debris", Color(0.25, 0.23, 0.19), 1.0)
    var bowl_surface := SurfaceTool.new()
    bowl_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var edge_surface := SurfaceTool.new()
    edge_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var lip_mesh := BoxMesh.new()
    lip_mesh.size = Vector3.ONE
    var rock_mesh := SphereMesh.new()
    rock_mesh.radius = 0.5
    rock_mesh.height = 0.5
    var debris_mesh := BoxMesh.new()
    debris_mesh.size = Vector3.ONE
    var lip_transforms: Array[Transform3D] = []
    var rock_transforms: Array[Transform3D] = []
    var debris_transforms: Array[Transform3D] = []
    var has_crater := false
    for crater in crater_data:
        var px := float(crater.x)
        var pz := float(crater.z)
        if _is_paved_surface(px, pz):
            continue
        if px < start_x or px >= start_x + CHUNK_SIZE or pz < start_z or pz >= start_z + CHUNK_SIZE:
            continue
        has_crater = true
        var radius := float(crater.r)
        var center := Vector3(px, _terrain_height(px, pz) + 0.045, pz)
        # Dark impact bowl follows the actual deformed terrain rather than
        # appearing as a flat decal floating above the crater.
        for segment in range(96):
            var a0 := TAU * float(segment) / 96.0
            var a1 := TAU * float(segment + 1) / 96.0
            var r0 := radius * (0.62 + 0.018 * sin(float(segment) * 2.7))
            var r1 := radius * (0.62 + 0.018 * sin(float(segment + 1) * 2.7))
            var p0 := Vector3(px + cos(a0) * r0, 0.0, pz + sin(a0) * r0)
            var p1 := Vector3(px + cos(a1) * r1, 0.0, pz + sin(a1) * r1)
            p0.y = _terrain_height(p0.x, p0.z) + 0.055
            p1.y = _terrain_height(p1.x, p1.z) + 0.055
            bowl_surface.add_vertex(center)
            bowl_surface.add_vertex(p1)
            bowl_surface.add_vertex(p0)
            # Irregular darkened soil halo around the lip, built into one mesh
            # per terrain chunk to avoid hundreds of extra scene nodes.
            var inner0 := radius * (0.76 + 0.025 * sin(float(segment) * 1.9))
            var inner1 := radius * (0.76 + 0.025 * sin(float(segment + 1) * 1.9))
            var outer0 := radius * (1.08 + 0.035 * sin(float(segment) * 1.3))
            var outer1 := radius * (1.08 + 0.035 * sin(float(segment + 1) * 1.3))
            var q0 := Vector3(px + cos(a0) * inner0, 0.0, pz + sin(a0) * inner0)
            var q1 := Vector3(px + cos(a1) * inner1, 0.0, pz + sin(a1) * inner1)
            var r_out0 := Vector3(px + cos(a0) * outer0, 0.0, pz + sin(a0) * outer0)
            var r_out1 := Vector3(px + cos(a1) * outer1, 0.0, pz + sin(a1) * outer1)
            q0.y = _terrain_height(q0.x, q0.z) + 0.035
            q1.y = _terrain_height(q1.x, q1.z) + 0.035
            r_out0.y = _terrain_height(r_out0.x, r_out0.z) + 0.028
            r_out1.y = _terrain_height(r_out1.x, r_out1.z) + 0.028
            edge_surface.add_vertex(q0)
            edge_surface.add_vertex(q1)
            edge_surface.add_vertex(r_out0)
            edge_surface.add_vertex(q1)
            edge_surface.add_vertex(r_out1)
            edge_surface.add_vertex(r_out0)
        for segment in range(48):
            var angle := TAU * float(segment) / 48.0
            var lip_radius := radius * (0.94 + rng.randf_range(-0.07, 0.10))
            var lip_size := rng.randf_range(0.8, 1.8)
            var lip_height := rng.randf_range(0.25, 0.65)
            var lip_x := px + cos(angle) * lip_radius
            var lip_z := pz + sin(angle) * lip_radius
            var lip_basis := Basis.from_euler(Vector3(0.0, angle + rng.randf_range(-0.5, 0.5), 0.0)).scaled(Vector3(lip_size, lip_height, lip_size * 0.72))
            lip_transforms.append(Transform3D(lip_basis, Vector3(lip_x, _terrain_height(lip_x, lip_z) + 0.18, lip_z)))
        for rock_index in range(20):
            var rock_radius := rng.randf_range(0.22, 0.62)
            var rock_height := rock_radius * rng.randf_range(0.65, 1.25)
            var rock_angle := rng.randf_range(0.0, TAU)
            var rock_distance := rng.randf_range(radius * 0.72, radius * 1.35)
            var rock_x := px + cos(rock_angle) * rock_distance
            var rock_z := pz + sin(rock_angle) * rock_distance
            var rock_scale := Vector3(rng.randf_range(0.7, 1.5), rng.randf_range(0.45, 0.9), rng.randf_range(0.7, 1.4))
            var rock_basis := Basis.from_euler(Vector3(rng.randf_range(-0.5, 0.5), rock_angle, rng.randf_range(-0.5, 0.5))).scaled(Vector3(rock_radius * 2.0 * rock_scale.x, rock_height * 2.0 * rock_scale.y, rock_radius * 2.0 * rock_scale.z))
            rock_transforms.append(Transform3D(rock_basis, Vector3(rock_x, _terrain_height(rock_x, rock_z) + rock_radius * 0.35, rock_z)))
        for debris_index in range(12):
            var debris_angle := rng.randf_range(0.0, TAU)
            var debris_distance := rng.randf_range(radius * 0.55, radius * 1.42)
            var debris_x := px + cos(debris_angle) * debris_distance
            var debris_z := pz + sin(debris_angle) * debris_distance
            var debris_size := rng.randf_range(0.25, 0.9)
            var debris_basis := Basis.from_euler(Vector3(0.0, debris_angle, 0.0)).scaled(Vector3(debris_size, debris_size * 0.35, debris_size * 0.8))
            debris_transforms.append(Transform3D(debris_basis, Vector3(debris_x, _terrain_height(debris_x, debris_z) + 0.12, debris_z)))
    if has_crater:
        bowl_surface.generate_normals()
        var bowls := MeshInstance3D.new()
        bowls.name = "CraterBowlBatch_%d_%d" % [cx, cz]
        bowls.mesh = bowl_surface.commit()
        bowls.material_override = scorched_material
        add_child(bowls)
        edge_surface.generate_normals()
        var scorch_edges := MeshInstance3D.new()
        scorch_edges.name = "CraterScorchEdgeBatch_%d_%d" % [cx, cz]
        scorch_edges.mesh = edge_surface.commit()
        scorch_edges.material_override = scorch_edge_material
        add_child(scorch_edges)
    _add_multimesh_batch(lip_mesh, rim_material, lip_transforms, "CraterEarthLips")
    _add_multimesh_batch(rock_mesh, debris_material, rock_transforms, "CraterRocks")
    _add_multimesh_batch(debris_mesh, debris_material, debris_transforms, "CraterDebris")

func _build_roads() -> void:
    var sidewalk_material := _make_material(Color(0.43, 0.44, 0.41), 0.92)
    var curb_material := _make_material(Color(0.31, 0.32, 0.29), 0.96)
    var verge_material := _make_material(Color(0.20, 0.27, 0.16), 1.0)
    var lane_material := _make_material(Color(0.72, 0.68, 0.49), 0.92)
    var white_line_material := _make_material(Color(0.72, 0.73, 0.66), 0.88)
    var drain_material := _make_material(Color(0.12, 0.14, 0.13), 0.82)
    var sidewalk_texture := load("res://assets/textures/concrete_diff_4k.jpg") as Texture2D
    var sidewalk_normal := load("res://assets/textures/concrete_nor_dx_4k.jpg") as Texture2D
    var sidewalk_rough := load("res://assets/textures/concrete_rough_4k.jpg") as Texture2D
    if sidewalk_texture:
        sidewalk_material.albedo_texture = sidewalk_texture
        sidewalk_material.uv1_scale = Vector3(5.0, 5.0, 1.0)
    if sidewalk_normal:
        sidewalk_material.normal_enabled = true
        sidewalk_material.normal_texture = sidewalk_normal
        sidewalk_material.normal_scale = 0.7
    if sidewalk_rough:
        sidewalk_material.roughness_texture = sidewalk_rough
    _add_box_mesh(self, Vector3(720, 0.16, 18), Vector3(0, 0.08, 0), road_material)
    _add_box_mesh(self, Vector3(18, 0.13, 620), Vector3(-28, 0.07, -40), road_material)
    _add_box_mesh(self, Vector3(16, 0.13, 620), Vector3(31, 0.07, -26), road_material)
    for side in [-1.0, 1.0]:
        _add_box_mesh(self, Vector3(720, 0.22, 0.32), Vector3(0, 0.11, side * 9.18), curb_material)
        _add_box_mesh(self, Vector3(720, 0.12, 2.55), Vector3(0, 0.07, side * 10.62), sidewalk_material)
        _add_box_mesh(self, Vector3(720, 0.08, 2.2), Vector3(0, 0.04, side * 13.02), verge_material)
        _add_box_mesh(self, Vector3(720, 0.18, 0.22), Vector3(0, 0.09, side * 14.18), curb_material)
    for road_x in [-28.0, 31.0]:
        var half_width := 9.0 if road_x < 0.0 else 8.0
        for side in [-1.0, 1.0]:
            var curb_x: float = road_x + side * (half_width + 0.16)
            var walk_x: float = road_x + side * (half_width + 1.55)
            var green_x: float = road_x + side * (half_width + 3.85)
            _add_box_mesh(self, Vector3(0.30, 0.20, 620), Vector3(curb_x, 0.10, -40), curb_material)
            _add_box_mesh(self, Vector3(2.45, 0.12, 620), Vector3(walk_x, 0.06, -40), sidewalk_material)
            _add_box_mesh(self, Vector3(2.0, 0.08, 620), Vector3(green_x, 0.04, -40), verge_material)
            _add_box_mesh(self, Vector3(0.20, 0.16, 620), Vector3(green_x + side * 1.08, 0.08, -40), curb_material)
    for x in range(-342, 343, 18):
        if absf(x + 28.0) < 12.0 or absf(x - 31.0) < 12.0:
            continue
        _add_box_mesh(self, Vector3(5.2, 0.025, 0.16), Vector3(float(x), 0.18, 0), lane_material)
    for side in [-1.0, 1.0]:
        _add_box_mesh(self, Vector3(720, 0.022, 0.12), Vector3(0, 0.17, side * 7.75), white_line_material)
    for road_x in [-28.0, 31.0]:
        for z in range(-330, 331, 24):
            _add_box_mesh(self, Vector3(0.14, 0.02, 5.0), Vector3(road_x, 0.15, float(z)), lane_material)
        for z in range(-280, 281, 70):
            for side in [-1.0, 1.0]:
                _add_box_mesh(self, Vector3(0.62, 0.025, 1.2), Vector3(road_x + side * 8.2, 0.17, float(z)), drain_material)
    # Zebra crossings at the two main junctions.
    for crossing_x in [-28.0, 31.0]:
        for stripe in range(9):
            var stripe_x: float = crossing_x - 5.6 + float(stripe) * 1.4
            _add_box_mesh(self, Vector3(0.72, 0.028, 7.2), Vector3(stripe_x, 0.19, 0), white_line_material)
    # Low shrubs planted into the green verges; grouped into two MultiMeshes.
    var shrub_mesh := SphereMesh.new()
    shrub_mesh.radius = 0.72
    shrub_mesh.height = 0.95
    var shrub_material := _make_material(Color(0.16, 0.25, 0.12), 1.0)
    var shrub_transforms: Array[Transform3D] = []
    for side in [-1.0, 1.0]:
        for x in range(-340, 341, 14):
            if absf(float(x) + 28.0) < 18.0 or absf(float(x) - 31.0) < 18.0:
                continue
            var shrub_scale := Vector3(1.0, rng.randf_range(0.65, 1.0), rng.randf_range(0.85, 1.2))
            shrub_transforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(shrub_scale), Vector3(float(x), 0.55, side * 13.0)))
    # The north-south streets receive planted strips too, not bare gray shoulders.
    for street_x in [-28.0, 31.0]:
        var half_road_width := 9.0 if street_x < 0.0 else 8.0
        for side in [-1.0, 1.0]:
            var green_x: float = street_x + side * (half_road_width + 3.85)
            for z in range(-330, 271, 14):
                if absf(float(z)) < 24.0:
                    continue
                var shrub_scale := Vector3(rng.randf_range(0.8, 1.2), rng.randf_range(0.55, 0.9), rng.randf_range(0.8, 1.15))
                shrub_transforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(shrub_scale), Vector3(green_x, 0.48, float(z))))
    _add_multimesh_batch(shrub_mesh, shrub_material, shrub_transforms, "StreetGreenery")
    # Concrete expansion joints: one batched mesh for each street direction.
    var main_joint_mesh := BoxMesh.new()
    main_joint_mesh.size = Vector3(0.035, 0.014, 2.5)
    var main_joint_xforms: Array[Transform3D] = []
    for x in range(-348, 349, 8):
        main_joint_xforms.append(Transform3D(Basis.IDENTITY, Vector3(float(x), 0.14, 10.62)))
        main_joint_xforms.append(Transform3D(Basis.IDENTITY, Vector3(float(x), 0.14, -10.62)))
    _add_multimesh_batch(main_joint_mesh, curb_material, main_joint_xforms, "MainSidewalkJoints")
    var branch_joint_mesh := BoxMesh.new()
    branch_joint_mesh.size = Vector3(2.45, 0.014, 0.035)
    var branch_joint_xforms: Array[Transform3D] = []
    for road_x in [-28.0, 31.0]:
        var half_width := 9.0 if road_x < 0.0 else 8.0
        for z in range(-344, 265, 8):
            for side in [-1.0, 1.0]:
                var walk_x: float = road_x + side * (half_width + 1.55)
                branch_joint_xforms.append(Transform3D(Basis.IDENTITY, Vector3(walk_x, 0.13, float(z))))
    _add_multimesh_batch(branch_joint_mesh, curb_material, branch_joint_xforms, "BranchSidewalkJoints")
    # Asphalt repair plates and worn patches are instanced rather than individual nodes.
    var patch_mesh := BoxMesh.new()
    patch_mesh.size = Vector3(2.8, 0.018, 4.6)
    var patch_material := _make_material(Color(0.13, 0.145, 0.14), 0.99)
    var patch_xforms: Array[Transform3D] = []
    for patch_index in range(34):
        var patch_x := rng.randf_range(-330.0, 330.0)
        var patch_z := rng.randf_range(-6.5, 6.5)
        if absf(patch_x + 28.0) < 15.0 or absf(patch_x - 31.0) < 15.0:
            continue
        var patch_rotation := rng.randf_range(-0.08, 0.08)
        patch_xforms.append(Transform3D(Basis(Vector3.UP, patch_rotation), Vector3(patch_x, 0.171, patch_z)))
    for patch_index in range(18):
        var branch_x: float = (-28.0 if patch_index % 2 == 0 else 31.0) + rng.randf_range(-6.0, 6.0)
        var branch_z := rng.randf_range(-325.0, 255.0)
        var patch_basis := Basis(Vector3.UP, PI * 0.5 + rng.randf_range(-0.06, 0.06))
        patch_xforms.append(Transform3D(patch_basis, Vector3(branch_x, 0.145, branch_z)))
    _add_multimesh_batch(patch_mesh, patch_material, patch_xforms, "AsphaltRepairPatches")
    # Street lamps: poles and lamp housings are batched; no per-lamp light nodes.
    var lamp_pole_mesh := CylinderMesh.new()
    lamp_pole_mesh.top_radius = 0.055
    lamp_pole_mesh.bottom_radius = 0.095
    lamp_pole_mesh.height = 5.2
    var lamp_material := _make_material(Color(0.19, 0.21, 0.20), 0.72)
    var lamp_arm_mesh := CylinderMesh.new()
    lamp_arm_mesh.top_radius = 0.045
    lamp_arm_mesh.bottom_radius = 0.055
    lamp_arm_mesh.height = 0.95
    var lamp_head_mesh := BoxMesh.new()
    lamp_head_mesh.size = Vector3(0.32, 0.12, 0.72)
    var lamp_head_material := _make_material(Color(0.72, 0.68, 0.48), 0.48)
    lamp_head_material.emission_enabled = true
    lamp_head_material.emission = Color(0.42, 0.34, 0.18)
    var lamp_poles: Array[Transform3D] = []
    var lamp_arms: Array[Transform3D] = []
    var lamp_heads: Array[Transform3D] = []
    for x in range(-315, 316, 70):
        for side in [-1.0, 1.0]:
            if absf(float(x) + 28.0) < 25.0 or absf(float(x) - 31.0) < 25.0:
                continue
            var lamp_z: float = side * 13.8
            lamp_poles.append(Transform3D(Basis.IDENTITY, Vector3(float(x), 2.6, lamp_z)))
            lamp_arms.append(Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), Vector3(float(x) + 0.43, 4.85, lamp_z)))
            lamp_heads.append(Transform3D(Basis.IDENTITY, Vector3(float(x) + 0.82, 5.15, lamp_z)))
    _add_multimesh_batch(lamp_pole_mesh, lamp_material, lamp_poles, "StreetLampPoles")
    _add_multimesh_batch(lamp_arm_mesh, lamp_material, lamp_arms, "StreetLampArms")
    _add_multimesh_batch(lamp_head_mesh, lamp_head_material, lamp_heads, "StreetLampHeads")
    # Small road-side bollards protect pedestrian edges and make the curb legible.
    var bollard_mesh := CylinderMesh.new()
    bollard_mesh.top_radius = 0.12
    bollard_mesh.bottom_radius = 0.16
    bollard_mesh.height = 0.82
    var bollard_material := _make_material(Color(0.30, 0.31, 0.28), 0.86)
    var bollard_xforms: Array[Transform3D] = []
    for x in range(-330, 331, 22):
        if absf(float(x) + 28.0) < 20.0 or absf(float(x) - 31.0) < 20.0:
            continue
        for side in [-1.0, 1.0]:
            bollard_xforms.append(Transform3D(Basis.IDENTITY, Vector3(float(x), 0.41, side * 14.35)))
    _add_multimesh_batch(bollard_mesh, bollard_material, bollard_xforms, "RoadsideBollards")
    var manhole_material := _make_material(Color(0.25, 0.27, 0.25), 0.72)
    for x in [-270.0, -135.0, 135.0, 270.0]:
        var cover := CylinderMesh.new()
        cover.top_radius = 0.62
        cover.bottom_radius = 0.62
        cover.height = 0.035
        var cover_node := MeshInstance3D.new()
        cover_node.mesh = cover
        cover_node.position = Vector3(x, 0.19, 5.2)
        cover_node.material_override = manhole_material
        add_child(cover_node)


func _build_town() -> void:
    # Three real layout profiles share the road/terrain base but change density,
    # building scale and destruction: compact town, sparse border village, industrial ruins.
    var map_index := int(match_config.get("map_index", 0))
    var primary_count := 17 if map_index == 0 else 11 if map_index == 1 else 9
    var building_spacing := 37.0 if map_index == 0 else 55.0 if map_index == 1 else 68.0
    var damage_bonus := 0.0 if map_index == 0 else 0.10 if map_index == 1 else 0.34
    for i in range(primary_count):
        var x := -300.0 + float(i) * building_spacing
        var house_x := x
        if absf(x + 28.0) < 19.0:
            house_x -= 20.0
        elif absf(x - 31.0) < 19.0:
            house_x += 20.0
        var width_scale := 1.0 if map_index != 2 else 1.55
        var depth_scale := 1.0 if map_index != 2 else 1.35
        var height_scale := 1.0 if map_index != 1 else 0.72
        var first_damage := clampf(0.18 + float(i % 4) * 0.16 + damage_bonus, 0.05, 0.96)
        var second_damage := clampf(0.22 + float(i % 3) * 0.18 + damage_bonus, 0.05, 0.98)
        _create_building(Vector3(house_x, _terrain_height(house_x, 29.0), 29.0), Vector3((12.0 + float(i % 3) * 2.0) * width_scale, (6.2 + float(i % 3) * 3.1) * height_scale, 10.0 * depth_scale), first_damage, 0.0)
        _create_building(Vector3(house_x, _terrain_height(house_x, -29.0), -29.0), Vector3((13.0 + float(i % 2) * 2.0) * width_scale, (6.2 + float(i % 2) * 3.1) * height_scale, 11.0 * depth_scale), second_damage, 0.0)
        if i % 4 == 0:
            await get_tree().process_frame
    var side_building_count := 8 if map_index == 0 else 5 if map_index == 1 else 4
    for i in range(side_building_count):
        var z := -280.0 + float(i) * (78.0 if map_index == 0 else 112.0 if map_index == 1 else 145.0)
        if absf(z) < 65.0:
            z = -90.0 if z < 0.0 else 90.0
        var left_x := -53.0 if map_index != 2 else -72.0
        var right_x := 56.0 if map_index != 2 else 78.0
        var side_scale := 1.0 if map_index != 2 else 1.7
        _create_building(Vector3(left_x, _terrain_height(left_x, z), z), Vector3(13 * side_scale, (6.2 + float(i % 2) * 3.1) * (0.72 if map_index == 1 else 1.0), 10 * side_scale), clampf(0.35 + damage_bonus, 0.05, 0.96), 0.08)
        _create_building(Vector3(right_x, _terrain_height(right_x, z + 14), z + 14), Vector3(15 * side_scale, 9.3 * (0.72 if map_index == 1 else 1.0), 11 * side_scale), clampf(0.55 + damage_bonus, 0.05, 0.98), -0.06)
        await get_tree().process_frame
    if map_index == 2:
        for warehouse_index in range(5):
            var warehouse_x := -260.0 + float(warehouse_index) * 130.0
            var warehouse_z := 218.0 if warehouse_index % 2 == 0 else -218.0
            _create_building(Vector3(warehouse_x, _terrain_height(warehouse_x, warehouse_z), warehouse_z), Vector3(34.0, 10.5, 24.0), 0.78 + float(warehouse_index % 2) * 0.12, 0.04)
            await get_tree().process_frame
    var ruins := [
        [Vector3(-86, 0, -64), Vector3(18, 10, 13), 0.82, 0.08],
        [Vector3(96, 0, 72), Vector3(17, 13, 12), 0.76, -0.1],
        [Vector3(188, 0, -118), Vector3(20, 10, 14), 0.9, 0.05],
        [Vector3(-206, 0, 145), Vector3(16, 6.2, 12), 0.68, 0.12],
        [Vector3(252, 0, 166), Vector3(19, 13, 14), 0.8, -0.08]
    ]
    for item in ruins:
        var pos: Vector3 = item[0]
        pos.y = _terrain_height(pos.x, pos.z)
        _create_building(pos, item[1], item[2], item[3])


func _create_building(position_value: Vector3, dimensions: Vector3, damage: float, rotation_y: float) -> void:
    var root := StaticBody3D.new()
    root.position = position_value
    root.rotation.y = rotation_y
    add_child(root)
    var building_hp := 220.0 * (1.0 - damage * 0.55)
    root.set_meta("building_hp", maxf(55.0, building_hp))
    root.set_meta("building_max_hp", maxf(55.0, building_hp))
    root.set_meta("building_dimensions", dimensions)
    var material: StandardMaterial3D = building_materials[rng.randi_range(0, building_materials.size() - 1)]
    var width := dimensions.x
    var height := dimensions.y
    var depth := dimensions.z
    var floors := maxi(1, int(round(height / 3.1)))
    var floor_height: float = height / float(floors)
    var interior_glass := _make_material(Color(0.045, 0.085, 0.09), 0.22)
    var interior_trim := _make_material(Color(0.24, 0.23, 0.20), 0.94)
    # Close the east/west ground-floor elevations. Previously only corner columns existed here.
    for side in [-1.0, 1.0]:
        _add_box_mesh(root, Vector3(0.28, floor_height, depth), Vector3(side * width * 0.5, floor_height * 0.5, 0), material)
    # Front and rear facades continue with their window and doorway detailing.
    _add_box_mesh(root, Vector3(0.55, height, 0.55), Vector3(-width * 0.5, height * 0.5, -depth * 0.5), material)
    _add_box_mesh(root, Vector3(0.55, height, 0.55), Vector3(width * 0.5, height * 0.5, -depth * 0.5), material)
    _add_box_mesh(root, Vector3(0.55, height, 0.55), Vector3(-width * 0.5, height * 0.5, depth * 0.5), material)
    _add_box_mesh(root, Vector3(0.55, height, 0.55), Vector3(width * 0.5, height * 0.5, depth * 0.5), material)
    for floor_index in range(floors):
        var y := float(floor_index) * 3.1 + 2.8
        if floor_index > 0:
            _add_box_mesh(root, Vector3(width, 0.42, 0.42), Vector3(0, y, -depth * 0.5), material)
            _add_box_mesh(root, Vector3(width, 0.42, 0.42), Vector3(0, y, depth * 0.5), material)
            for side in [-1.0, 1.0]:
                _add_box_mesh(root, Vector3(0.42, 3.1, depth), Vector3(side * width * 0.5, y - 1.4, 0), material)
            for window_x in [-0.28, 0.0, 0.28]:
                var glass := _make_material(Color(0.10, 0.15, 0.15), 0.35)
                _add_box_mesh(root, Vector3(1.1, 1.35, 0.10), Vector3(window_x * width, y - 0.1, depth * 0.5 + 0.24), glass)
        _add_box_mesh(root, Vector3(width, 0.20, depth), Vector3(0, float(floor_index) * 3.1, 0), stone_material)
    _add_box_mesh(root, Vector3(width, 0.3, depth), Vector3(0, height + 0.12, 0), stone_material)
    if damage > 0.5:
        _add_box_mesh(root, Vector3(width * 0.42, 0.2, depth * 0.5), Vector3(-width * 0.2, height + 0.28, -depth * 0.16), stone_material)
        for debris_index in range(5 + int(damage * 7.0)):
            var debris_size := Vector3(rng.randf_range(0.35, 1.2), rng.randf_range(0.18, 0.5), rng.randf_range(0.35, 1.0))
            var debris_pos := Vector3(rng.randf_range(-width * 0.65, width * 0.65), 0.16, rng.randf_range(-depth * 0.65, depth * 0.65))
            _add_box_mesh(root, debris_size, debris_pos, stone_material)
    _add_building_facades(root, width, height, depth, floors, material)
    # Interior floor plates and a visible stair run make multi-storey shells readable.
    for floor_index in range(1, floors):
        var floor_y: float = float(floor_index) * floor_height
        # Leave a real stairwell void through every intermediate floor.
        var inner_width := width - 0.8
        var stair_center_x := width * 0.28
        var stair_opening_width := 1.85
        var left_edge := -inner_width * 0.5
        var right_edge := inner_width * 0.5
        var left_width := maxf(0.0, stair_center_x - stair_opening_width * 0.5 - left_edge)
        var right_width := maxf(0.0, right_edge - stair_center_x - stair_opening_width * 0.5)
        if left_width > 0.2:
            var left_center := left_edge + left_width * 0.5
            _add_box_mesh(root, Vector3(left_width, 0.18, depth - 0.8), Vector3(left_center, floor_y, 0), stone_material)
            _add_building_collision_box(root, Vector3(left_width, 0.22, depth - 0.8), Vector3(left_center, floor_y, 0))
        if right_width > 0.2:
            var right_center := stair_center_x + stair_opening_width * 0.5 + right_width * 0.5
            _add_box_mesh(root, Vector3(right_width, 0.18, depth - 0.8), Vector3(right_center, floor_y, 0), stone_material)
            _add_building_collision_box(root, Vector3(right_width, 0.22, depth - 0.8), Vector3(right_center, floor_y, 0))
        if floor_index < floors:
            var stair_material := _make_material(Color(0.34, 0.32, 0.28), 0.98)
            var stair_run := minf(0.62, depth * 0.055)
            for step_index in range(9):
                var step_z: float = depth * 0.28 - float(step_index) * stair_run
                var step_y: float = floor_y - floor_height + 0.24 + float(step_index) * 0.29
                var step_size := Vector3(1.55, 0.22, maxf(0.72, stair_run + 0.08))
                var step_position := Vector3(stair_center_x, step_y, step_z)
                _add_box_mesh(root, step_size, step_position, stair_material)
                _add_building_collision_box(root, step_size, step_position)
            # A continuous sloped collision ramp lets the player climb the visible stair run.
            var stair_ramp := CollisionShape3D.new()
            var ramp_shape := BoxShape3D.new()
            ramp_shape.size = Vector3(1.48, 0.22, maxf(2.0, stair_run * 8.0 + 0.8))
            stair_ramp.shape = ramp_shape
            stair_ramp.position = Vector3(stair_center_x, floor_y - floor_height + 1.38, depth * 0.28 - stair_run * 4.0)
            stair_ramp.rotation.x = 0.26
            root.add_child(stair_ramp)
    # Side elevations receive window bays too; corner columns remain visible.
    for face in [-1.0, 1.0]:
        var x: float = face * (width * 0.5 + 0.035)
        for floor_index in range(floors):
            var floor_bottom: float = float(floor_index) * floor_height
            var opening_y: float = floor_bottom + floor_height * 0.57
            for window_index in range(2):
                var window_z: float = -depth * 0.22 + float(window_index) * depth * 0.44
                var side_pane := _add_box_mesh(root, Vector3(0.06, floor_height * 0.38, minf(1.45, depth * 0.22)), Vector3(x + face * 0.10, opening_y, window_z), interior_glass)
                side_pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                for frame_side in [-1.0, 1.0]:
                    _add_box_mesh(root, Vector3(0.15, floor_height * 0.43, 0.12), Vector3(x + face * 0.18, opening_y, window_z + frame_side * 0.76), interior_trim)
                _add_box_mesh(root, Vector3(0.12, 0.12, 1.5), Vector3(x + face * 0.18, opening_y + floor_height * 0.20, window_z), interior_trim)
    var door_center_x := -width * 0.24
    var door_half_width := 0.82
    # Entrance door, lintel, handle and exterior utility details make the facades read as lived-in buildings.
    var door_material := _make_material(Color(0.19, 0.15, 0.11), 0.94)
    var door_metal := _make_material(Color(0.09, 0.10, 0.095), 0.62)
    _add_box_mesh(root, Vector3(1.42, 2.12, 0.10), Vector3(door_center_x, 1.06, depth * 0.5 + 0.20), door_material)
    _add_box_mesh(root, Vector3(1.58, 0.16, 0.22), Vector3(door_center_x, 2.18, depth * 0.5 + 0.20), interior_trim)
    _add_box_mesh(root, Vector3(0.045, 0.12, 0.035), Vector3(door_center_x + 0.48, 1.08, depth * 0.5 + 0.27), door_metal)
    for balcony_floor in range(1, floors):
        var balcony_y := float(balcony_floor) * floor_height + 0.62
        for balcony_x in [-width * 0.27, width * 0.27]:
            _add_box_mesh(root, Vector3(minf(3.2, width * 0.30), 0.12, 0.92), Vector3(balcony_x, balcony_y - 0.52, depth * 0.5 + 0.48), stone_material)
            _add_box_mesh(root, Vector3(minf(3.0, width * 0.28), 0.62, 0.07), Vector3(balcony_x, balcony_y - 0.18, depth * 0.5 + 0.88), interior_trim)
            for rail_post in range(4):
                _add_box_mesh(root, Vector3(0.055, 0.58, 0.055), Vector3(balcony_x - 1.15 + float(rail_post) * 0.76, balcony_y - 0.18, depth * 0.5 + 0.88), door_metal)
    for ac_side in [-1.0, 1.0]:
        for ac_floor in range(floors):
            var ac := _add_box_mesh(root, Vector3(0.78, 0.46, 0.42), Vector3(ac_side * (width * 0.5 + 0.30), float(ac_floor) * floor_height + 1.72, depth * 0.18), door_metal)
            ac.rotation.z = ac_side * 0.04
            for vent in range(3):
                _add_box_mesh(root, Vector3(0.035, 0.28, 0.32), Vector3(ac_side * (width * 0.5 + 0.53), float(ac_floor) * floor_height + 1.72, depth * 0.18 - 0.12 + float(vent) * 0.12), interior_trim)
    # Rooftop parapet and small service housings.
    for roof_side in [-1.0, 1.0]:
        _add_box_mesh(root, Vector3(width, 0.42, 0.20), Vector3(0, height + 0.34, roof_side * depth * 0.5), interior_trim)
        _add_box_mesh(root, Vector3(0.20, 0.42, depth), Vector3(roof_side * width * 0.5, height + 0.34, 0), interior_trim)
    _add_box_mesh(root, Vector3(1.4, 0.82, 1.1), Vector3(width * 0.22, height + 0.72, -depth * 0.18), stone_material)
    # Interior partitions create two usable rooms per floor, with a clear doorway beside the stairwell.
    var room_wall_material := _make_material(Color(0.39, 0.37, 0.33), 0.98)
    var room_door_x: float = width * 0.28
    var room_gap_width: float = 1.72
    var room_segment_left: float = maxf(0.25, room_door_x + width * 0.5 - room_gap_width * 0.5)
    var room_segment_right: float = maxf(0.25, width * 0.5 - room_door_x - room_gap_width * 0.5)
    var room_wall_height: float = minf(2.55, floor_height - 0.35)
    for room_floor in range(floors):
        var room_floor_y: float = float(room_floor) * floor_height + room_wall_height * 0.5 + 0.22
        _add_box_mesh(root, Vector3(room_segment_left, room_wall_height, 0.18), Vector3(-width * 0.5 + room_segment_left * 0.5, room_floor_y, 0), room_wall_material)
        _add_box_mesh(root, Vector3(room_segment_right, room_wall_height, 0.18), Vector3(room_door_x + room_gap_width * 0.5 + room_segment_right * 0.5, room_floor_y, 0), room_wall_material)
        _add_box_mesh(root, Vector3(room_gap_width + 0.18, 0.22, 0.22), Vector3(room_door_x, room_floor_y + room_wall_height * 0.5 - 0.11, 0), interior_trim)
        _add_building_collision_box(root, Vector3(room_segment_left, room_wall_height, 0.18), Vector3(-width * 0.5 + room_segment_left * 0.5, room_floor_y, 0))
        _add_building_collision_box(root, Vector3(room_segment_right, room_wall_height, 0.18), Vector3(room_door_x + room_gap_width * 0.5 + room_segment_right * 0.5, room_floor_y, 0))
    # Interior collision is split into walls and floors rather than one solid block.
    _add_building_collision_box(root, Vector3(width, 0.28, 0.34), Vector3(0, 0.14, -depth * 0.5))
    var left_wall_width := maxf(0.25, door_center_x + width * 0.5 - door_half_width)
    var right_wall_width := maxf(0.25, width * 0.5 - door_center_x - door_half_width)
    _add_building_collision_box(root, Vector3(left_wall_width, 0.28, 0.34), Vector3(-width * 0.5 + left_wall_width * 0.5, 0.14, depth * 0.5))
    _add_building_collision_box(root, Vector3(right_wall_width, 0.28, 0.34), Vector3(door_center_x + door_half_width + right_wall_width * 0.5, 0.14, depth * 0.5))
    _add_building_collision_box(root, Vector3(1.64, 0.32, 0.34), Vector3(door_center_x, 2.38, depth * 0.5))
    _add_building_collision_box(root, Vector3(0.34, height, depth), Vector3(-width * 0.5, height * 0.5, 0))
    _add_building_collision_box(root, Vector3(0.34, height, depth), Vector3(width * 0.5, height * 0.5, 0))
    # Intermediate floor collision is generated in two wings around the stairwell above.
    # Infantry cover points are placed outside each building footprint.
    var cover_offset_x := width * 0.5 + 2.8
    var cover_offset_z := depth * 0.5 + 2.8
    for cover_offset in [Vector3(cover_offset_x, 0, 0), Vector3(-cover_offset_x, 0, 0), Vector3(0, 0, cover_offset_z), Vector3(0, 0, -cover_offset_z)]:
        var cover_point := position_value + Vector3(cos(rotation_y) * cover_offset.x - sin(rotation_y) * cover_offset.z, 0, sin(rotation_y) * cover_offset.x + cos(rotation_y) * cover_offset.z)
        cover_point.y = _terrain_height(cover_point.x, cover_point.z)
        cover_positions.append(cover_point)


func _damage_building(building: StaticBody3D, damage_value: float, blast_radius: float) -> void:
    if not is_instance_valid(building) or not building.has_meta("building_hp"):
        return
    if bool(building.get_meta("destroyed", false)):
        return
    var hp := float(building.get_meta("building_hp")) - damage_value * (1.0 + maxf(0.0, blast_radius - 1.0) * 0.24)
    building.set_meta("building_hp", hp)
    if hp > 0.0:
        # A visible impact mark gives feedback before the structure collapses.
        var chip := MeshInstance3D.new()
        var chip_mesh := BoxMesh.new()
        chip_mesh.size = Vector3(0.28, 0.18, 0.12)
        chip.mesh = chip_mesh
        chip.material_override = _make_material(Color(0.19, 0.18, 0.16), 1.0)
        chip.position = building.to_local(building.global_position + Vector3(rng.randf_range(-2.0, 2.0), rng.randf_range(0.8, 3.0), 0.0))
        building.add_child(chip)
        return
    building.set_meta("destroyed", true)
    var debris_origin := building.global_position
    var rubble_material := _make_material(Color(0.30, 0.29, 0.26), 1.0)
    var dark_rubble := _make_material(Color(0.15, 0.15, 0.14), 1.0)
    var dimensions: Vector3 = building.get_meta("building_dimensions", Vector3(12, 7, 10))
    building.visible = false
    for child in building.get_children():
        if child is CollisionShape3D:
            (child as CollisionShape3D).set_deferred("disabled", true)
    for rubble_index in range(22):
        var rubble := MeshInstance3D.new()
        var rubble_mesh := BoxMesh.new()
        rubble_mesh.size = Vector3(rng.randf_range(0.5, 2.2), rng.randf_range(0.25, 1.0), rng.randf_range(0.5, 1.8))
        rubble.mesh = rubble_mesh
        rubble.material_override = dark_rubble if rubble_index % 4 == 0 else rubble_material
        rubble.position = Vector3(debris_origin.x + rng.randf_range(-dimensions.x * 0.52, dimensions.x * 0.52), _terrain_height(debris_origin.x, debris_origin.z) + rubble_mesh.size.y * 0.5, debris_origin.z + rng.randf_range(-dimensions.z * 0.52, dimensions.z * 0.52))
        rubble.rotation = Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(0.0, TAU), rng.randf_range(-0.25, 0.25))
        add_child(rubble)
    _spawn_impact_effect(debris_origin + Vector3(0, 2.0, 0), maxf(2.0, blast_radius))


func _add_building_collision_box(root: StaticBody3D, size_value: Vector3, position_value: Vector3) -> void:
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = size_value
    collision.shape = shape
    collision.position = position_value
    root.add_child(collision)


func _add_building_facades(root: Node3D, width: float, height: float, depth: float, floors: int, wall: Material) -> void:
    var trim := _make_material(Color(0.24, 0.23, 0.20), 0.94)
    var glass := _make_material(Color(0.045, 0.085, 0.09), 0.22)
    var concrete := _make_material(Color(0.48, 0.45, 0.38), 0.98)
    var floor_height := height / float(floors)
    var window_count := 2 if width < 14.0 else 3
    var opening_width := minf(1.65, width / float(window_count + 1) * 0.58)
    for floor_index in range(floors):
        var bottom := float(floor_index) * floor_height
        var mid := bottom + floor_height * 0.5
        var opening_height := floor_height * 0.42
        var opening_y := bottom + floor_height * 0.57
        var segment := (width - float(window_count) * opening_width) / float(window_count + 1)
        for face in [-1.0, 1.0]:
            var z: float = face * (depth * 0.5 + 0.035)
            var cursor := -width * 0.5
            for window_index in range(window_count):
                _add_box_mesh(root, Vector3(segment, floor_height, 0.24), Vector3(cursor + segment * 0.5, mid, z), wall)
                cursor += segment
                var sill := maxf(0.45, (floor_height - opening_height) * 0.5)
                _add_box_mesh(root, Vector3(opening_width, sill, 0.24), Vector3(cursor + opening_width * 0.5, bottom + sill * 0.5, z), wall)
                _add_box_mesh(root, Vector3(opening_width, sill, 0.24), Vector3(cursor + opening_width * 0.5, opening_y + opening_height * 0.5 + sill * 0.5, z), wall)
                var pane := _add_box_mesh(root, Vector3(opening_width * 0.82, opening_height * 0.76, 0.06), Vector3(cursor + opening_width * 0.5, opening_y, z + face * 0.15), glass)
                pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                for frame_side in [-1.0, 1.0]:
                    _add_box_mesh(root, Vector3(0.12, opening_height, 0.16), Vector3(cursor + opening_width * 0.5 + frame_side * opening_width * 0.47, opening_y, z + face * 0.18), trim)
                _add_box_mesh(root, Vector3(opening_width, 0.12, 0.16), Vector3(cursor + opening_width * 0.5, opening_y + opening_height * 0.48, z + face * 0.18), trim)
                _add_box_mesh(root, Vector3(opening_width, 0.12, 0.16), Vector3(cursor + opening_width * 0.5, opening_y - opening_height * 0.48, z + face * 0.18), trim)
                # Window mullions, recessed shadow reveal and projecting concrete drip edge.
                _add_box_mesh(root, Vector3(0.075, opening_height * 0.82, 0.09), Vector3(cursor + opening_width * 0.5, opening_y, z + face * 0.23), trim)
                _add_box_mesh(root, Vector3(opening_width + 0.30, 0.10, 0.28), Vector3(cursor + opening_width * 0.5, opening_y + opening_height * 0.56, z + face * 0.10), concrete)
                if rng.randf() > 0.68:
                    var shutter := _add_box_mesh(root, Vector3(opening_width * 0.86, 0.10, 0.12), Vector3(cursor + opening_width * 0.5, opening_y - opening_height * 0.40, z + face * 0.24), trim)
                    shutter.rotation.z = rng.randf_range(-0.06, 0.06)
                cursor += opening_width
            var final_width := width * 0.5 - cursor
            if final_width > 0.1:
                _add_box_mesh(root, Vector3(final_width, floor_height, 0.24), Vector3(cursor + final_width * 0.5, mid, z), wall)
        # External concrete sill and balcony lip on selected upper-floor bays.
        if floor_index > 0 and floor_index % 2 == 1:
            var balcony_z := depth * 0.5 + 0.62
            _add_box_mesh(root, Vector3(width * 0.72, 0.16, 1.15), Vector3(0, bottom + 0.45, balcony_z), concrete)
            _add_box_mesh(root, Vector3(width * 0.72, 0.12, 0.10), Vector3(0, bottom + 1.02, balcony_z + 0.52), trim)
            _add_box_mesh(root, Vector3(width * 0.72, 0.12, 0.10), Vector3(0, bottom + 0.52, balcony_z + 0.52), trim)
            for rail_index in range(7):
                var rail_x := -width * 0.36 + float(rail_index) * (width * 0.12)
                _add_box_mesh(root, Vector3(0.075, 0.52, 0.075), Vector3(rail_x, bottom + 0.78, balcony_z + 0.52), trim)
    # Main entrance, door leaf, lintel and drain pipes.
    _add_box_mesh(root, Vector3(1.55, 2.35, 0.16), Vector3(-width * 0.24, 1.18, depth * 0.5 + 0.20), trim)
    _add_box_mesh(root, Vector3(1.30, 2.12, 0.10), Vector3(-width * 0.24, 1.08, depth * 0.5 + 0.28), concrete)
    for side in [-1.0, 1.0]:
        _add_box_mesh(root, Vector3(0.16, height, 0.16), Vector3(side * (width * 0.5 - 0.45), height * 0.5, depth * 0.5 + 0.18), trim)
    # Roof access hatch, raised parapets, utility equipment and rainwater pipes.
    _add_box_mesh(root, Vector3(2.0, 0.12, 2.0), Vector3(width * 0.22, height + 0.42, -depth * 0.18), trim)
    for edge in [-1.0, 1.0]:
        _add_box_mesh(root, Vector3(width, 0.48, 0.22), Vector3(0, height + 0.28, edge * depth * 0.5), concrete)
        _add_box_mesh(root, Vector3(0.22, 0.48, depth), Vector3(edge * width * 0.5, height + 0.28, 0), concrete)
    for equipment_index in range(2 if width > 14.0 else 1):
        var equipment_x := -width * 0.24 + float(equipment_index) * 2.0
        _add_box_mesh(root, Vector3(1.15, 0.72, 0.82), Vector3(equipment_x, height + 0.55, -depth * 0.12), trim)
        _add_box_mesh(root, Vector3(0.9, 0.12, 0.68), Vector3(equipment_x, height + 0.96, -depth * 0.12), trim)
    for side in [-1.0, 1.0]:
        _add_box_mesh(root, Vector3(0.12, height, 0.12), Vector3(side * (width * 0.5 - 0.18), height * 0.5, -depth * 0.5 - 0.18), trim)
        _add_box_mesh(root, Vector3(0.10, height, 0.10), Vector3(side * (width * 0.5 - 0.30), height * 0.5, depth * 0.5 + 0.23), trim)
    # Exterior AC condenser units with grille slats, brackets and cable conduits.
    for ac_floor in range(floors):
        if ac_floor % 2 == 0:
            var ac_y := float(ac_floor) * floor_height + 1.35
            var ac_x := width * 0.30
            _add_box_mesh(root, Vector3(0.95, 0.62, 0.42), Vector3(ac_x, ac_y, depth * 0.5 + 0.38), concrete)
            _add_box_mesh(root, Vector3(0.72, 0.42, 0.06), Vector3(ac_x, ac_y, depth * 0.5 + 0.62), trim)
            for grille_line in range(5):
                _add_box_mesh(root, Vector3(0.58, 0.035, 0.035), Vector3(ac_x, ac_y - 0.16 + float(grille_line) * 0.08, depth * 0.5 + 0.67), concrete)
            _add_box_mesh(root, Vector3(1.10, 0.08, 0.58), Vector3(ac_x, ac_y - 0.38, depth * 0.5 + 0.38), trim)

func _add_static_cover_box(size_value: Vector3, position_value: Vector3, material: Material) -> StaticBody3D:
    var cover := StaticBody3D.new()
    cover.name = "BattlefieldCover"
    cover.position = position_value
    cover.collision_layer = 1
    cover.collision_mask = 0
    var visual := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size_value
    visual.mesh = mesh
    visual.material_override = material
    visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    cover.add_child(visual)
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = size_value
    collision.shape = shape
    cover.add_child(collision)
    add_child(cover)
    return cover

func _add_box_mesh(parent: Node3D, size_value: Vector3, position_value: Vector3, material: Material) -> MeshInstance3D:
    var mesh_instance := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size_value
    mesh_instance.mesh = mesh
    mesh_instance.position = position_value
    mesh_instance.material_override = material
    mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    parent.add_child(mesh_instance)
    return mesh_instance

func _build_vegetation() -> void:
    # Batch repeated foliage meshes into MultiMesh instances. This preserves
    # the tree/grass counts while avoiding thousands of individual scene nodes.
    var bark := _make_material(Color(0.22, 0.17, 0.12), 0.96)
    var needles := _make_material(Color(0.12, 0.20, 0.15), 0.94)
    var needles_light := _make_material(Color(0.19, 0.27, 0.18), 0.96)
    var dead_bark := _make_material(Color(0.12, 0.115, 0.10), 1.0)
    var dead_branch := _make_material(Color(0.19, 0.17, 0.14), 1.0)
    var grass_material := _make_material(Color(0.28, 0.31, 0.19), 1.0)
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.18
    trunk_mesh.bottom_radius = 0.34
    trunk_mesh.height = 5.0
    var crown_meshes: Array[CylinderMesh] = []
    for crown_index in range(7):
        var crown_mesh := CylinderMesh.new()
        crown_mesh.top_radius = 0.0
        crown_mesh.bottom_radius = 1.95 - float(crown_index) * 0.23
        crown_mesh.height = 2.25
        crown_meshes.append(crown_mesh)
    var root_mesh := CylinderMesh.new()
    root_mesh.top_radius = 0.045
    root_mesh.bottom_radius = 0.13
    root_mesh.height = 1.2
    var dead_mesh := CylinderMesh.new()
    dead_mesh.top_radius = 0.08
    dead_mesh.bottom_radius = 0.28
    dead_mesh.height = 4.0
    var branch_mesh := CylinderMesh.new()
    branch_mesh.top_radius = 0.025
    branch_mesh.bottom_radius = 0.095
    branch_mesh.height = 1.5
    var grass_mesh := CylinderMesh.new()
    grass_mesh.top_radius = 0.015
    grass_mesh.bottom_radius = 0.07
    grass_mesh.height = 0.55
    var trunk_xforms: Array[Transform3D] = []
    var root_xforms: Array[Transform3D] = []
    var crown_xforms: Array = []
    for i in range(7):
        crown_xforms.append([])
    var attempts := 0
    while trunk_xforms.size() < 68 and attempts < 420:
        attempts += 1
        var x := rng.randf_range(-330.0, 330.0)
        var z := rng.randf_range(-330.0, 330.0)
        if absf(z) < 38.0 or (absf(x) < 62.0 and absf(z) < 92.0) or _is_paved_surface(x, z) or _distance_to_trench(x, z) < 9.0:
            continue
        var ground_y := _terrain_height(x, z)
        var height := rng.randf_range(4.0, 5.8)
        var yaw := rng.randf_range(0.0, TAU)
        trunk_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(1.0, height / 5.0, 1.0)), Vector3(x, ground_y + height * 0.5, z)))
        for root_index in range(6):
            var root_scale := Vector3(1.0, rng.randf_range(0.75, 1.2), 1.0)
            var root_rotation := Vector3(rng.randf_range(-1.1, 1.1), rng.randf_range(0.0, TAU), rng.randf_range(-1.1, 1.1))
            var root_pos := Vector3(x + rng.randf_range(-0.3, 0.3), ground_y + 0.18, z + rng.randf_range(-0.3, 0.3))
            root_xforms.append(Transform3D(Basis.from_euler(root_rotation).scaled(root_scale), root_pos))
        for crown_index in range(7):
            var crown_height := 2.25
            var crown_pos := Vector3(x, ground_y + 2.25 + float(crown_index) * 0.72, z)
            crown_xforms[crown_index].append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), crown_pos))
    _add_multimesh_batch(trunk_mesh, bark, trunk_xforms, "TreeTrunks")
    _add_multimesh_batch(root_mesh, bark, root_xforms, "TreeRoots")
    for crown_index in range(7):
        var crown_batch: Array[Transform3D] = []
        for crown_transform in crown_xforms[crown_index]:
            crown_batch.append(crown_transform)
        _add_multimesh_batch(crown_meshes[crown_index], needles if crown_index % 2 == 0 else needles_light, crown_batch, "TreeCrown_%d" % crown_index)
    var dead_xforms: Array[Transform3D] = []
    var branch_xforms: Array[Transform3D] = []
    for dead_index in range(28):
        var dead_x := rng.randf_range(-320.0, 320.0)
        var dead_z := rng.randf_range(-320.0, 320.0)
        if absf(dead_z) < 32.0 or _is_paved_surface(dead_x, dead_z) or _distance_to_trench(dead_x, dead_z) < 7.0:
            continue
        var ground_y := _terrain_height(dead_x, dead_z)
        var height := rng.randf_range(2.8, 5.2)
        dead_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(1.0, height / 4.0, 1.0)), Vector3(dead_x, ground_y + height * 0.5, dead_z)))
        for branch_index in range(6):
            var branch_height := rng.randf_range(1.0, 2.1)
            var branch_rot := Vector3(rng.randf_range(-1.1, 1.1), rng.randf_range(0.0, TAU), rng.randf_range(-0.9, 0.9))
            branch_xforms.append(Transform3D(Basis.from_euler(branch_rot).scaled(Vector3(1.0, branch_height / 1.5, 1.0)), Vector3(dead_x + rng.randf_range(-0.45, 0.45), ground_y + height * rng.randf_range(0.48, 0.88), dead_z + rng.randf_range(-0.45, 0.45))))
    _add_multimesh_batch(dead_mesh, dead_bark, dead_xforms, "BlastedTreeTrunks")
    _add_multimesh_batch(branch_mesh, dead_branch, branch_xforms, "BlastedTreeBranches")
    var grass_xforms: Array[Transform3D] = []
    for patch_index in range(150):
        var patch_x := rng.randf_range(-340.0, 340.0)
        var patch_z := rng.randf_range(-340.0, 340.0)
        if absf(patch_z) < 24.0 or _distance_to_trench(patch_x, patch_z) < 5.0:
            continue
        for blade_index in range(7):
            var blade_height := rng.randf_range(0.35, 0.72)
            var blade_rot := Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(0.0, TAU), 0.0)
            grass_xforms.append(Transform3D(Basis.from_euler(blade_rot).scaled(Vector3(1.0, blade_height / 0.55, 1.0)), Vector3(patch_x + rng.randf_range(-0.45, 0.45), _terrain_height(patch_x, patch_z) + blade_height * 0.5, patch_z + rng.randf_range(-0.45, 0.45))))
    _add_multimesh_batch(grass_mesh, grass_material, grass_xforms, "GrassBatches")


func _build_trench_details() -> void:
    var sandbag_material := _make_material(Color(0.42, 0.39, 0.29), 1.0)
    var timber_material := _make_material(Color(0.25, 0.20, 0.14), 1.0)
    for route in trench_routes_cache:
        for point_value in route:
            var trench_point: Vector2 = point_value
            var x: float = trench_point.x
            var z: float = trench_point.y
            var y: float = _terrain_height(x, z) + 0.55
            for side in [-1.0, 1.0]:
                _add_static_cover_box(Vector3(2.1, 0.75, 1.0), Vector3(x, y, z + side * 4.8), sandbag_material)
            if rng.randf() > 0.55:
                _add_static_cover_box(Vector3(1.5, 0.16, 4.0), Vector3(x, y - 0.35, z), timber_material)
    # Dugout entrances and timber revetments.
    for point in [Vector2(-178, -34), Vector2(42, 88), Vector2(205, -118)]:
        var entrance := Vector3(point.x, _terrain_height(point.x, point.y) + 0.25, point.y)
        _add_box_mesh(self, Vector3(5.0, 0.35, 2.0), entrance, timber_material)
        _add_box_mesh(self, Vector3(0.4, 2.1, 2.2), entrance + Vector3(-2.0, 1.0, 0), timber_material)
        _add_box_mesh(self, Vector3(0.4, 2.1, 2.2), entrance + Vector3(2.0, 1.0, 0), timber_material)

func _spawn_landmark_models() -> void:
    _load_model("ruined-apartment-shell.glb", Vector3(-232, _terrain_height(-232, 92), 92), Vector3(26, 16, 20))
    _load_model("military-guard-tower.glb", Vector3(278, _terrain_height(278, -220), -220), Vector3(5, 13, 5))
    _load_model("timber-sandbag-bunker.glb", Vector3(-70, _terrain_height(-70, 56), 56), Vector3(8, 3.2, 6))
    _load_model("sandbag-firing-position.glb", Vector3(42, _terrain_height(42, 92), 92), Vector3(5, 2, 4))
    _load_model("rubble-heap-large.glb", Vector3(106, _terrain_height(106, 76), 76), Vector3(13, 4, 10))
    _load_model("burnt-truck-cab.glb", Vector3(-164, _terrain_height(-164, -42), -42), Vector3(7, 3, 5))
    _load_model("wrecked-bus.glb", Vector3(205, _terrain_height(205, 12), 12), Vector3(13, 4, 3))
    _load_model("wrecked-pickup.glb", Vector3(-250, _terrain_height(-250, -188), -188), Vector3(6, 3, 3))
    _load_model("military-utility-vehicle.glb", Vector3(82, _terrain_height(82, -152), -152), Vector3(6, 3, 4))
    _load_model("tyre-and-pallet-barricade.glb", Vector3(156, _terrain_height(156, 132), 132), Vector3(5, 2, 3))

func _load_model(file_name: String, position_value: Vector3, desired_size: Vector3) -> Node3D:
    var model_path := "res://assets/models/" + file_name
    # Avoid ResourceLoader errors for optional art assets that are intentionally
    # represented by procedural fallbacks in the native/mobile build.
    if not FileAccess.file_exists(model_path):
        push_warning("可选模型未提供，使用程序化替代： " + file_name)
        return _create_landmark_fallback(file_name, position_value, desired_size)
    var packed := load(model_path) as PackedScene
    if packed == null:
        push_warning("模型无法导入，使用程序化替代： " + file_name)
        return _create_landmark_fallback(file_name, position_value, desired_size)
    var instance := packed.instantiate() as Node3D
    if instance == null:
        return null
    add_child(instance)
    instance.position = position_value
    instance.scale = Vector3.ONE
    var combined := AABB()
    var has_bounds := false
    for visual in instance.find_children("*", "VisualInstance3D", true, false):
        var visual_instance := visual as VisualInstance3D
        var bounds: AABB = visual_instance.transform * visual_instance.get_aabb()
        if not has_bounds:
            combined = bounds
            has_bounds = true
        else:
            combined = combined.merge(bounds)
    if has_bounds and combined.size.length() > 0.001:
        var factor := minf(desired_size.x / maxf(combined.size.x, 0.001), minf(desired_size.y / maxf(combined.size.y, 0.001), desired_size.z / maxf(combined.size.z, 0.001)))
        instance.scale = Vector3.ONE * factor
        instance.position.y -= combined.position.y * factor
    return instance


func _create_landmark_fallback(file_name: String, position_value: Vector3, desired_size: Vector3) -> Node3D:
    var root := Node3D.new()
    root.name = file_name.replace("-", "_") + "_fallback"
    root.position = position_value
    add_child(root)
    var dark := _make_material(Color(0.20, 0.22, 0.20), 0.98)
    var metal := _make_material(Color(0.30, 0.32, 0.29), 0.88)
    var cloth := _make_material(Color(0.43, 0.39, 0.30), 1.0)
    match file_name:
        "sandbag-firing-position.glb", "timber-sandbag-bunker.glb":
            for side in [-1.0, 1.0]:
                for i in range(5):
                    _add_box_mesh(root, Vector3(1.4, 0.55, 0.9), Vector3(float(i) * 1.1 - 2.2, 0.35, side * 2.0), cloth)
            _add_box_mesh(root, Vector3(5.5, 0.28, 0.8), Vector3(0, 1.05, 0), dark)
        "wrecked-bus.glb":
            _add_box_mesh(root, Vector3(3.0, 2.8, 10.0), Vector3(0, 1.5, 0), dark)
            _add_box_mesh(root, Vector3(2.8, 0.5, 8.0), Vector3(0, 2.95, -0.4), metal)
            for side in [-1.0, 1.0]:
                for i in range(5):
                    _add_box_mesh(root, Vector3(0.08, 0.75, 1.2), Vector3(side * 1.53, 2.0, -3.8 + float(i) * 1.65), cloth)
        "burnt-truck-cab.glb", "wrecked-pickup.glb", "military-utility-vehicle.glb":
            _add_box_mesh(root, Vector3(2.2, 1.0, 4.4), Vector3(0, 0.9, 0), dark)
            _add_box_mesh(root, Vector3(2.0, 1.2, 1.8), Vector3(0, 1.8, -0.7), metal)
            for side in [-1.0, 1.0]:
                for z in [-1.4, 1.4]:
                    var wheel := MeshInstance3D.new()
                    var wheel_mesh := CylinderMesh.new()
                    wheel_mesh.top_radius = 0.48
                    wheel_mesh.bottom_radius = 0.48
                    wheel_mesh.height = 0.28
                    wheel.mesh = wheel_mesh
                    wheel.position = Vector3(side * 1.18, 0.48, z)
                    wheel.rotation.z = PI * 0.5
                    wheel.material_override = dark
                    root.add_child(wheel)
        "rubble-heap-large.glb":
            for i in range(18):
                var size := rng.randf_range(0.7, 2.2)
                var debris := _add_box_mesh(root, Vector3(size, size * 0.45, size * 0.8), Vector3(rng.randf_range(-4, 4), size * 0.22, rng.randf_range(-3, 3)), stone_material)
                debris.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0, TAU), rng.randf_range(-0.3, 0.3))
        "tyre-and-pallet-barricade.glb":
            for i in range(5):
                var tyre := MeshInstance3D.new()
                var tyre_mesh := TorusMesh.new()
                tyre_mesh.inner_radius = 0.35
                tyre_mesh.outer_radius = 0.58
                tyre.mesh = tyre_mesh
                tyre.position = Vector3(float(i % 3) * 1.1 - 1.1, 0.58 + float(i / 3) * 0.8, 0)
                tyre.material_override = dark
                root.add_child(tyre)
            _add_box_mesh(root, Vector3(5.0, 0.3, 0.8), Vector3(0, 1.5, -0.5), cloth)
        _:
            _add_box_mesh(root, desired_size, Vector3(0, desired_size.y * 0.5, 0), metal)
    return root

func _spawn_units() -> void:
    units.clear()
    var infantry_per_team := clampi(int(match_config.get("players_per_team", 8)), 4, 16)
    var vehicles_per_team := clampi(int(match_config.get("vehicles_per_team", 2)), 0, 4)
    for team in [TEAM_RU, TEAM_UA]:
        var north_side: bool = int(team) == TEAM_RU
        var base_z := -MAP_SIZE * 0.5 + 30.0 if north_side else MAP_SIZE * 0.5 - 30.0
        var inward := 1.0 if north_side else -1.0
        for infantry_index in range(infantry_per_team):
            var column := infantry_index % 4
            var row := floori(float(infantry_index) / 4.0)
            var spawn_x := (float(column) - 1.5) * 5.5
            var spawn_z := base_z + inward * float(row) * 5.5
            _spawn_unit(team, "INFANTRY", Vector3(spawn_x, 0.0, spawn_z), "infantry-soldier.glb")
        for vehicle_index in range(vehicles_per_team):
            var side := -1.0 if vehicle_index % 2 == 0 else 1.0
            var vehicle_row := floori(float(vehicle_index) / 2.0)
            var vehicle_x := side * (28.0 + float(vehicle_row) * 10.0)
            var vehicle_z := base_z + inward * (18.0 + float(vehicle_row) * 9.0)
            var vehicle_kind := "TANK" if vehicle_index % 3 == 0 else "IFV" if vehicle_index % 3 == 1 else "APC"
            var vehicle_model := "main-battle-tank.glb" if vehicle_kind == "TANK" else "armored-carrier-8x8.glb" if vehicle_kind == "APC" else "tracked-ifv.glb"
            _spawn_unit(team, vehicle_kind, Vector3(vehicle_x, 0.0, vehicle_z), vehicle_model)

    var difficulty_index := int(match_config.get("difficulty_index", 0))
    var enemy_damage_multiplier := 1.0 if difficulty_index == 0 else 1.12 if difficulty_index == 1 else 1.25
    var enemy_spread_multiplier := 1.0 if difficulty_index == 0 else 0.90 if difficulty_index == 1 else 0.80
    for unit_index in range(units.size()):
        var unit: Dictionary = units[unit_index]
        if int(unit.team) != player_team:
            unit.weapon_damage = float(unit.weapon_damage) * enemy_damage_multiplier
            unit.base_damage = float(unit.get("base_damage", unit.weapon_damage)) * enemy_damage_multiplier
            unit.base_weapon_spread = float(unit.get("base_weapon_spread", 0.035)) * enemy_spread_multiplier
            unit.weapon_spread = float(unit.base_weapon_spread)
            units[unit_index] = unit

    selected_unit = null
    for unit in units:
        if int(unit.team) == player_team and String(unit.kind) == "INFANTRY":
            selected_unit = unit.actor
            break
    if not is_instance_valid(selected_unit):
        for unit in units:
            if int(unit.team) == player_team:
                selected_unit = unit.actor
                break

func _ensure_vehicle_collision_box(actor: CharacterBody3D, kind: String) -> void:
    if kind != "TANK":
        return
    var collision := actor.get_node_or_null("VehicleCollisionShape3D") as CollisionShape3D
    if collision == null:
        collision = CollisionShape3D.new()
        collision.name = "VehicleCollisionShape3D"
        actor.add_child(collision)
    # Dedicated gameplay collider authored independently of the imported GLB.
    # It encloses the tank hull at the requested 1.5x prototype scale.
    var tank_box := BoxShape3D.new()
    tank_box.size = Vector3(4.8, 4.2, 10.2)
    collision.shape = tank_box
    collision.position = Vector3(0.0, 2.1, 0.0)
    collision.disabled = false
    actor.set_meta("has_authored_tank_collision_box", true)


func _spawn_unit(team: int, kind: String, spawn_position: Vector3, model_file: String) -> void:
    var actor := CharacterBody3D.new()
    actor.name = ("RU_" if team == TEAM_RU else "UA_") + kind + "_" + str(units.size() + 1)
    actor.position = spawn_position
    actor.position.y = _terrain_height(spawn_position.x, spawn_position.z)
    actor.collision_layer = 2
    actor.collision_mask = 3
    add_child(actor)
    var collision := CollisionShape3D.new()
    # Use stable explicit names: imported vehicle scenes may contain their own
    # CollisionShape3D nodes, so runtime checks and vehicle systems must never
    # depend on Godot's automatic duplicate-name suffixing.
    collision.name = "InfantryCollisionShape3D" if kind == "INFANTRY" else "VehicleCollisionShape3D"
    if kind == "INFANTRY":
        var capsule := CapsuleShape3D.new()
        capsule.radius = 0.42
        capsule.height = 1.9
        collision.shape = capsule
        collision.position.y = 0.95
    else:
        var box_shape := BoxShape3D.new()
        # Tank gameplay envelope is set to the requested 1.5x prototype scale.
        # Collision, visuals and crew camera must use the same world scale.
        var vehicle_scale := 1.5 if kind == "TANK" else 1.0
        # Keep the collider aligned with the 1.5x tank visual envelope.
        box_shape.size = Vector3(3.2, 2.8, 6.8) * vehicle_scale
        collision.shape = box_shape
        collision.position.y = 1.4 * vehicle_scale
    actor.add_child(collision)
    var model := _load_child_model(actor, model_file, kind)
    # Reassert the independent tank collider after importing the visual model;
    # imported GLB hierarchy and naming cannot replace the gameplay hitbox.
    _ensure_vehicle_collision_box(actor, kind)
    if model == null:
        var fallback := MeshInstance3D.new()
        fallback.mesh = CapsuleMesh.new() if kind == "INFANTRY" else BoxMesh.new()
        fallback.position.y = 1.0
        actor.add_child(fallback)
    var animation_player: AnimationPlayer
    var idle_animation := ""
    var walk_animation := ""
    var crouch_animation := ""
    var prone_animation := ""
    if model:
        var animation_nodes := model.find_children("*", "AnimationPlayer", true, false)
        if not animation_nodes.is_empty():
            animation_player = animation_nodes[0] as AnimationPlayer
            for animation_name in animation_player.get_animation_list():
                var lower_name := animation_name.to_lower()
                if walk_animation.is_empty() and (lower_name.contains("walk") or lower_name.contains("run")):
                    walk_animation = animation_name
                if idle_animation.is_empty() and (lower_name.contains("idle") or lower_name.contains("stand")):
                    idle_animation = animation_name
                if crouch_animation.is_empty() and (lower_name.contains("crouch") or lower_name.contains("kneel")):
                    crouch_animation = animation_name
                if prone_animation.is_empty() and lower_name.contains("prone"):
                    prone_animation = animation_name
            if not idle_animation.is_empty():
                animation_player.play(idle_animation)
            elif not animation_player.get_animation_list().is_empty():
                idle_animation = animation_player.get_animation_list()[0]
                animation_player.play(idle_animation)
    var damage_visual := Node3D.new()
    damage_visual.name = "DamageState"
    damage_visual.position = Vector3(0, 7.2 if kind == "TANK" else 2.4, 0)
    damage_visual.visible = false
    actor.add_child(damage_visual)
    var smoke_particles := GPUParticles3D.new()
    var smoke_process := ParticleProcessMaterial.new()
    smoke_process.direction = Vector3(0.0, 1.0, 0.0)
    smoke_process.initial_velocity_min = 0.8
    smoke_process.initial_velocity_max = 2.2
    smoke_process.gravity = Vector3(0.0, 1.1, 0.0)
    smoke_process.scale_min = 0.22
    smoke_process.scale_max = 0.62
    smoke_process.color = Color(0.16, 0.16, 0.15, 0.72)
    smoke_particles.process_material = smoke_process
    var smoke_particle_mesh := SphereMesh.new()
    smoke_particle_mesh.radius = 0.22
    smoke_particle_mesh.height = 0.44
    smoke_particles.draw_pass_1 = smoke_particle_mesh
    smoke_particles.amount = 14
    smoke_particles.lifetime = 2.4
    smoke_particles.emitting = false
    smoke_particles.position = Vector3(0.0, 0.65, 0.0)
    damage_visual.add_child(smoke_particles)
    var fire_light := OmniLight3D.new()
    fire_light.position = Vector3(0.45, 0.0, -0.35)
    fire_light.light_color = Color(1.0, 0.28, 0.07)
    fire_light.light_energy = 0.0
    fire_light.omni_range = 5.0
    damage_visual.add_child(fire_light)
    var health_bar := Node3D.new()
    health_bar.name = "HealthBar"
    health_bar.position = Vector3(0, 2.65 if kind == "INFANTRY" else 9.45 if kind == "TANK" else 3.15, 0)
    actor.add_child(health_bar)
    var health_back := MeshInstance3D.new()
    var health_back_mesh := BoxMesh.new()
    health_back_mesh.size = Vector3(1.35 if kind == "INFANTRY" else 2.4, 0.12, 0.08)
    health_back.mesh = health_back_mesh
    health_back.material_override = _make_material(Color(0.12, 0.10, 0.09), 0.9)
    health_bar.add_child(health_back)
    var health_fill := MeshInstance3D.new()
    var health_fill_mesh := BoxMesh.new()
    health_fill_mesh.size = health_back_mesh.size
    health_fill.mesh = health_fill_mesh
    health_fill.position.z = -0.055
    health_fill.material_override = _make_material(Color(0.22, 0.78, 0.32) if team == TEAM_RU else Color(0.28, 0.62, 0.96), 0.7)
    health_bar.add_child(health_fill)
    var max_hp := 100.0 if kind == "INFANTRY" else 520.0 if kind == "TANK" else 360.0 if kind == "IFV" else 300.0
    var speed := 4.8 if kind == "INFANTRY" else 2.0 if kind == "TANK" else 3.1
    var base_damage := 16.0 if kind == "INFANTRY" else 42.0 if kind == "TANK" else 25.0 if kind == "IFV" else 18.0
    var armor := 8.0 if kind == "INFANTRY" else 70.0 if kind == "TANK" else 42.0
    var magazine_size := 30 if kind == "INFANTRY" or kind == "APC" else 20 if kind == "IFV" else 8
    var scan_phase := fposmod(float(units.size()) * ai_scan_interval / 12.0, ai_scan_interval)
    var default_infantry_weapon := "AK-12" if team == TEAM_RU else "M4A1"
    var unit_record := {"actor": actor, "team": team, "kind": kind, "hp": max_hp, "max_hp": max_hp, "armor": armor, "weapon_damage": base_damage, "weapon_radius": 1.2 if kind == "TANK" else 0.9, "armor_penetration": 28.0 if kind == "TANK" else 18.0 if kind == "IFV" else 12.0, "ammo": "标准弹", "weapon_name": default_infantry_weapon if kind == "INFANTRY" else "车载主炮", "attachments": [], "base_weapon_damage": base_damage, "weapon_range": 90.0, "base_weapon_spread": 0.035, "weapon_spread": 0.035, "base_magazine_size": magazine_size, "base_reload_duration": 2.4, "magazine_size": magazine_size, "ammo_in_mag": magazine_size, "reserve_ammo": magazine_size * 5, "reload_timer": 0.0, "speed": speed, "base_speed": speed, "base_damage": base_damage, "target": Vector3.ZERO, "has_target": false, "cooldown": rng.randf_range(0.1, 1.0), "ai_scan_timer": scan_phase, "cached_target": null, "model": model, "animation_player": animation_player, "idle_animation": idle_animation, "walk_animation": walk_animation, "crouch_animation": crouch_animation, "prone_animation": prone_animation, "animation_state": "idle", "health_fill": health_fill, "health_bar_width": health_back_mesh.size.x, "damage_visual": damage_visual, "smoke_particles": smoke_particles, "fire_light": fire_light, "mounted": false, "alive": true}
    if kind == "TANK":
        var variant := "T-90M" if team == TEAM_RU else "M1A1"
        if team == TEAM_UA:
            var allied_tank_count := 0
            for existing_unit in units:
                if int(existing_unit.team) == TEAM_UA and String(existing_unit.kind) == "TANK":
                    allied_tank_count += 1
            variant = "M1A1" if allied_tank_count % 2 == 0 else "豹2A6"
        unit_record.vehicle_variant = variant
    units.append(unit_record)
    if kind == "INFANTRY":
        _refresh_weapon_visual(actor, default_infantry_weapon, [])
    elif kind == "TANK":
        _decorate_tank_variant(actor, String(unit_record.vehicle_variant))

func _apply_tank_triplanar_materials(model: Node3D) -> void:
    if tank_triplanar_shader == null or dirt_albedo_texture == null or dirt_roughness_texture == null:
        push_error("[MODEL-TEXTURE] Tank PBR textures or triplanar shader are unavailable.")
        return
    var mesh_nodes := model.find_children("*", "MeshInstance3D", true, false)
    var overridden_surfaces := 0
    for mesh_node in mesh_nodes:
        var mesh_instance := mesh_node as MeshInstance3D
        if not is_instance_valid(mesh_instance) or mesh_instance.mesh == null:
            continue
        for surface_index in range(mesh_instance.mesh.get_surface_count()):
            var original := mesh_instance.mesh.surface_get_material(surface_index)
            var tint := Color(0.32, 0.36, 0.25, 1.0)
            var roughness_base := 0.72
            var metallic_base := 0.12
            if original is StandardMaterial3D:
                var source_material := original as StandardMaterial3D
                tint = source_material.albedo_color
                roughness_base = source_material.roughness
                metallic_base = source_material.metallic
            var textured_material := ShaderMaterial.new()
            textured_material.shader = tank_triplanar_shader
            textured_material.set_shader_parameter("albedo_tex", dirt_albedo_texture)
            textured_material.set_shader_parameter("roughness_tex", dirt_roughness_texture)
            textured_material.set_shader_parameter("tint", tint)
            textured_material.set_shader_parameter("roughness_base", roughness_base)
            textured_material.set_shader_parameter("metallic_base", metallic_base)
            textured_material.set_shader_parameter("texture_scale", 0.82)
            mesh_instance.set_surface_override_material(surface_index, textured_material)
            overridden_surfaces += 1
    if overridden_surfaces == 0:
        push_error("[MODEL-TEXTURE] Tank model contains no mesh surfaces to texture.")
    else:
        print("[MODEL-TEXTURE] Applied 4K triplanar PBR to tank surfaces: ", overridden_surfaces)


func _load_child_model(parent: Node3D, file_name: String, kind: String) -> Node3D:
    var packed := load("res://assets/models/" + file_name) as PackedScene
    if packed == null:
        return null
    var model := packed.instantiate() as Node3D
    parent.add_child(model)
    if kind == "TANK":
        _apply_tank_triplanar_materials(model)
    # Tank visual bounds are tripled relative to the old 3.2 x 2.8 x 6.8 prototype.
    # Tank dimensions use a moderate 1.5x visual enlargement over the former prototype.
    var desired := Vector3(0.9, 1.9, 0.9) if kind == "INFANTRY" else Vector3(4.8, 4.2, 10.2) if kind == "TANK" else Vector3(2.8, 2.7, 6.0)
    var combined := AABB()
    var has_bounds := false
    for visual in model.find_children("*", "VisualInstance3D", true, false):
        var visual_instance := visual as VisualInstance3D
        var bounds: AABB = visual_instance.transform * visual_instance.get_aabb()
        if not has_bounds:
            combined = bounds
            has_bounds = true
        else:
            combined = combined.merge(bounds)
    if has_bounds and combined.size.length() > 0.001:
        var factor := minf(desired.x / maxf(combined.size.x, 0.001), minf(desired.y / maxf(combined.size.y, 0.001), desired.z / maxf(combined.size.z, 0.001)))
        model.scale = Vector3.ONE * factor
        model.position.y = -combined.position.y * factor
    return model

func _select_next_unit() -> void:
    if units.is_empty():
        return
    var current_index := 0
    for i in range(units.size()):
        if units[i].actor == selected_unit:
            current_index = i
            break
    for offset in range(1, units.size() + 1):
        var candidate: Dictionary = units[(current_index + offset) % units.size()]
        if int(candidate.team) == player_team and candidate.alive and not bool(candidate.get("mounted", false)):
            selected_unit = candidate.actor
            _refresh_hud()
            return

func _refresh_hud() -> void:
    var alive_count := 0
    var ru_alive := 0
    var ua_alive := 0
    for unit in units:
        if unit.alive:
            alive_count += 1
            if int(unit.team) == TEAM_RU:
                ru_alive += 1
            else:
                ua_alive += 1
    if battle_result.is_empty() and not mission_deployment and units.size() > 0:
        if ru_alive == 0:
            battle_result = "乌军获胜"
            mission_phase = "任务失败"
        elif ua_alive == 0:
            battle_result = "俄军获胜"
            mission_phase = "任务完成"
    if ui_label:
        var player_faction_label := "俄罗斯" if player_team == TEAM_RU else "乌克兰"
        var active_map_name := String(match_config.get("map_name", "东欧城镇"))
        ui_label.text = "⚑ 我方 %s · %s | 俄军 %d : %d 乌军 | %s" % [player_faction_label, active_map_name, ru_alive, ua_alive, battle_result if not battle_result.is_empty() else "交战中" if not mission_deployment else "部署中"]
    if unit_label:
        var selected_status := ""
        for unit in units:
            if unit.actor == selected_unit and unit.alive:
                var reload_text := " · 装填中 %.1fs" % float(unit.get("reload_timer", 0.0)) if float(unit.get("reload_timer", 0.0)) > 0.0 else ""
                var health_ratio := float(unit.hp) / maxf(1.0, float(unit.max_hp))
                var condition_text := " · 重伤" if health_ratio < 0.3 else " · 受损" if health_ratio < 0.7 else " · 状态良好"
                selected_status = "   ♥ %.0f/%.0f%s   ▣ %d/%d +%d%s" % [float(unit.hp), float(unit.max_hp), condition_text, int(unit.get("ammo_in_mag", 0)), int(unit.get("magazine_size", 0)), int(unit.get("reserve_ammo", 0)), reload_text]
                break
        unit_label.text = "♟ %d/%d%s" % [alive_count, units.size(), selected_status]

func _refresh_minimap() -> void:
    if minimap_canvas == null:
        return
    for marker_index in range(minimap_markers.size()):
        var marker := minimap_markers[marker_index]
        if marker_index >= units.size():
            marker.visible = false
            continue
        var unit: Dictionary = units[marker_index]
        if not unit.alive:
            marker.visible = false
            continue
        marker.visible = true
        var actor: CharacterBody3D = unit.actor
        var map_x := clampf((actor.global_position.x + MAP_SIZE * 0.5) / MAP_SIZE * 148.0, 3.0, 145.0)
        var map_y := clampf((actor.global_position.z + MAP_SIZE * 0.5) / MAP_SIZE * 148.0, 3.0, 145.0)
        marker.position = Vector2(map_x, map_y)
        marker.color = Color(0.18, 0.52, 1.0) if int(unit.team) == TEAM_RU else Color(0.92, 0.20, 0.15)
        if actor == selected_unit:
            marker.size = Vector2(9, 9)
        else:
            marker.size = Vector2(6, 6)


func _update_camera() -> void:
    if camera == null:
        return
    var selected_id := selected_unit.get_instance_id() if is_instance_valid(selected_unit) else 0
    var visibility_signature := "%d:%d:%s:%s" % [units.size(), selected_id, str(first_person_camera), str(crew_camera)]
    if visibility_signature != camera_visibility_signature:
        camera_visibility_signature = visibility_signature
        for unit in units:
            var unit_model: Node3D = unit.get("model")
            if is_instance_valid(unit_model):
                unit_model.visible = true
            var unit_actor: CharacterBody3D = unit.get("actor")
            if is_instance_valid(unit_actor):
                var world_weapon := unit_actor.get_node_or_null("WeaponAttachmentVisual")
                if world_weapon:
                    world_weapon.visible = not (first_person_camera and unit_actor == selected_unit and String(unit.kind) == "INFANTRY")
    if first_person_reticle:
        first_person_reticle.visible = false
    if is_instance_valid(first_person_weapon_root):
        first_person_weapon_root.visible = first_person_camera and not crew_camera
    var target := Vector3.ZERO
    if is_instance_valid(selected_unit):
        target = selected_unit.global_position
    if is_instance_valid(mounted_vehicle):
        target = mounted_vehicle.global_position
    var active_distance := camera_distance
    var active_pitch := camera_pitch
    if first_person_camera and is_instance_valid(selected_unit):
        var selected_record := _find_unit_record(selected_unit)
        if not selected_record.is_empty() and String(selected_record.kind) == "INFANTRY":
            var model_node: Node3D = selected_record.get("model")
            if is_instance_valid(model_node):
                model_node.visible = false
            if first_person_reticle:
                first_person_reticle.visible = true
            camera.global_position = selected_unit.global_position + Vector3(0.0, 1.58 if not player_crouched else 1.12, 0.0)
            var effective_pitch := clampf(camera_pitch + player_recoil_pitch, -0.65, 0.78)
            var look_direction := Vector3(sin(camera_yaw) * cos(effective_pitch), sin(effective_pitch), cos(camera_yaw) * cos(effective_pitch))
            camera.look_at(camera.global_position + look_direction * 100.0, Vector3.UP)
            return
    if is_instance_valid(selected_unit):
        var active_record := _find_unit_record(selected_unit)
        if not active_record.is_empty():
            var active_model: Node3D = active_record.get("model")
            if is_instance_valid(active_model):
                active_model.visible = true
    if crew_camera and is_instance_valid(mounted_vehicle):
        _aim_vehicle_turret()
        var crew_look := Vector3(sin(camera_yaw) * cos(camera_pitch), sin(camera_pitch), cos(camera_yaw) * cos(camera_pitch))
        camera.global_position = mounted_vehicle.global_position + Vector3(0.0, 7.05, 0.0) + crew_look * 0.45
        camera.look_at(camera.global_position + crew_look * 100.0, Vector3.UP)
        return
    if crew_camera:
        active_distance = 10.5
        active_pitch = 0.16
    elif camera_mode == 1:
        active_distance = 72.0
        active_pitch = 0.38
    elif camera_mode == 2:
        active_distance = 350.0
        active_pitch = 1.18
    var horizontal := active_distance * cos(active_pitch)
    camera.position = target + Vector3(sin(camera_yaw) * horizontal, active_distance * sin(active_pitch), cos(camera_yaw) * horizontal)
    camera.look_at(target + Vector3(0, 1.5, 0), Vector3.UP)

func _begin_reload(unit_index: int) -> void:
    if unit_index < 0 or unit_index >= units.size():
        return
    var record: Dictionary = units[unit_index]
    if int(record.get("reserve_ammo", 0)) <= 0 or int(record.get("ammo_in_mag", 0)) >= int(record.get("magazine_size", 1)):
        return
    if float(record.get("reload_timer", 0.0)) > 0.0:
        return
    record.reload_timer = 3.2 if String(record.kind) == "TANK" else float(record.get("base_reload_duration", 2.4))
    units[unit_index] = record


func _update_reload_timers(delta: float) -> void:
    for i in range(units.size()):
        var record: Dictionary = units[i]
        var timer := float(record.get("reload_timer", 0.0))
        if timer <= 0.0:
            continue
        timer = maxf(0.0, timer - delta)
        record.reload_timer = timer
        if timer <= 0.0:
            var magazine_size := int(record.get("magazine_size", 1))
            var missing := magazine_size - int(record.get("ammo_in_mag", 0))
            var loaded := mini(missing, int(record.get("reserve_ammo", 0)))
            record.ammo_in_mag = int(record.get("ammo_in_mag", 0)) + loaded
            record.reserve_ammo = int(record.get("reserve_ammo", 0)) - loaded
        units[i] = record


func _process(delta: float) -> void:
    if fire_held and not paused and not mission_deployment:
        _fire_selected()
    if is_instance_valid(first_person_weapon_root):
        var reloading := false
        if is_instance_valid(selected_unit):
            var reload_record := _find_unit_record(selected_unit)
            reloading = float(reload_record.get("reload_timer", 0.0)) > 0.0
        var weapon_target_y := -0.47 if reloading else -0.30
        var weapon_target_pitch := -0.42 if reloading else 0.0
        first_person_weapon_root.position.y = lerpf(first_person_weapon_root.position.y, weapon_target_y, minf(1.0, delta * 9.0))
        first_person_weapon_root.rotation.x = lerpf(first_person_weapon_root.rotation.x, weapon_target_pitch, minf(1.0, delta * 9.0))
    if player_recoil_pitch > 0.0:
        player_recoil_pitch = move_toward(player_recoil_pitch, 0.0, delta * 1.75)
        _update_camera()
    if not match_config.is_empty():
        terrain_stream_timer += delta
        if terrain_stream_timer >= 0.45:
            terrain_stream_timer = 0.0
            _queue_visible_terrain_chunks()
        _dispatch_terrain_workers()
    minimap_refresh_timer -= delta
    if minimap_refresh_timer <= 0.0:
        minimap_refresh_timer = 0.16
        _refresh_minimap()


func _physics_process(delta: float) -> void:
    if paused or mission_deployment:
        return
    _update_reload_timers(delta)
    squad_support_timer += delta
    if squad_support_timer >= 1.0:
        squad_support_timer = 0.0
        squad_focus_target = _find_squad_focus_target() if squad_command else null
    elapsed += delta
    fire_cooldown = maxf(0.0, fire_cooldown - delta)
    unit_spatial_timer -= delta
    if unit_spatial_timer <= 0.0:
        _rebuild_unit_spatial_grid()
        unit_spatial_timer = UNIT_SPATIAL_REBUILD_INTERVAL
    for unit in units:
        if not unit.alive:
            continue
        var actor: CharacterBody3D = unit.actor
        if bool(unit.get("mounted", false)):
            continue
        var team: int = unit.team
        var kind: String = unit.kind
        var player_controls_actor := direct_control and (actor == selected_unit or (is_instance_valid(mounted_vehicle) and actor == mounted_vehicle))
        var target: CharacterBody3D
        if not player_controls_actor:
            var scan_timer := float(unit.get("ai_scan_timer", 0.0)) - delta
            var cached_target := unit.get("cached_target") as CharacterBody3D
            # Keep scans staggered across frames. A missing/dead target gets a
            # short retry delay instead of triggering an expensive scan every frame.
            if scan_timer <= 0.0:
                cached_target = _find_enemy_target(actor, team, 42.0, kind)
                scan_timer = ai_scan_interval
                unit.cached_target = cached_target
            elif not is_instance_valid(cached_target):
                scan_timer = minf(scan_timer, 0.08)
            unit.ai_scan_timer = scan_timer
            target = cached_target
            if squad_command and is_instance_valid(squad_focus_target) and actor != selected_unit:
                var focus_distance_sq := actor.global_position.distance_squared_to(squad_focus_target.global_position)
                if focus_distance_sq < 58.0 * 58.0:
                    # Cache the expensive physics ray test briefly per soldier.
                    # Squad focus remains responsive while avoiding one LOS ray per
                    # soldier on every physics tick.
                    var focus_los_timer := float(unit.get("squad_focus_los_timer", 0.0)) - delta
                    var focus_has_los := bool(unit.get("squad_focus_has_los", false))
                    if focus_los_timer <= 0.0 or unit.get("squad_focus_target_id", 0) != squad_focus_target.get_instance_id():
                        focus_has_los = _has_line_of_sight(actor, squad_focus_target)
                        focus_los_timer = 0.22
                        unit.squad_focus_has_los = focus_has_los
                        unit.squad_focus_target_id = squad_focus_target.get_instance_id()
                    unit.squad_focus_los_timer = focus_los_timer
                    if focus_has_los:
                        target = squad_focus_target
        var input_direction := Vector3.ZERO
        if direct_control and actor == selected_unit and kind == "INFANTRY":
            var raw := Vector3(-move_vector.x, 0, -move_vector.y)
            if raw.length() > 0.05:
                input_direction = (Basis(Vector3.UP, camera_yaw) * raw).normalized()
            unit.has_target = false
        elif direct_control and actor == selected_unit and kind != "INFANTRY" and move_vector.length() > 0.05:
            var raw_vehicle := Vector3(-move_vector.x, 0, -move_vector.y)
            input_direction = (Basis(Vector3.UP, camera_yaw) * raw_vehicle).normalized()
            unit.has_target = false
        elif target:
            var distance := actor.global_position.distance_to(target.global_position)
            var engage_distance := 18.0 if kind == "TANK" else 13.0
            if squad_stance == 1:
                engage_distance = 26.0 if kind == "INFANTRY" else 42.0
            var cover_target := Vector3.ZERO
            if kind == "INFANTRY" and float(unit.hp) < float(unit.max_hp) * 0.72:
                var cover_scan_timer := float(unit.get("cover_scan_timer", 0.0)) - delta
                if cover_scan_timer <= 0.0 or not unit.has("cover_target"):
                    cover_target = _find_cover_position(actor, target)
                    unit.cover_target = cover_target
                    cover_scan_timer = 0.85
                else:
                    cover_target = unit.get("cover_target", Vector3.ZERO)
                unit.cover_scan_timer = cover_scan_timer
            if cover_target != Vector3.ZERO and actor.global_position.distance_to(cover_target) > 2.0:
                input_direction = (cover_target - actor.global_position).normalized()
                input_direction.y = 0
            elif squad_stance == 2 and distance < (24.0 if kind == "INFANTRY" else 42.0):
                input_direction = (actor.global_position - target.global_position).normalized()
                input_direction.y = 0
            elif distance > engage_distance:
                if squad_stance != 1:
                    input_direction = (target.global_position - actor.global_position).normalized()
                    input_direction.y = 0
            else:
                unit.cooldown = float(unit.cooldown) - delta
                if unit.cooldown <= 0.0:
                    _launch_projectile(unit, target)
                    unit.cooldown = 1.8 if kind == "TANK" else 1.1 if kind == "IFV" else 2.4
        elif bool(unit.has_target):
            var to_goal: Vector3 = unit.target - actor.global_position
            to_goal.y = 0
            if to_goal.length() > 1.0:
                input_direction = to_goal.normalized()
            else:
                unit.has_target = false
        if input_direction.length() > 0.01:
            input_direction = _apply_unit_avoidance(actor, input_direction, kind)
        var moving := input_direction.length() > 0.01
        if moving:
            if kind == "INFANTRY":
                actor.rotation.y = lerp_angle(actor.rotation.y, atan2(input_direction.x, input_direction.z), minf(1.0, delta * 7.0))
                var player_speed := float(unit.speed)
                if actor == selected_unit:
                    if player_crouched:
                        player_speed *= 0.48
                    elif player_sprinting and not aiming_down_sights:
                        player_speed *= 1.55
                actor.velocity.x = input_direction.x * player_speed
                actor.velocity.z = input_direction.z * player_speed
            else:
                var desired_yaw := atan2(input_direction.x, input_direction.z)
                var turn_rate := 1.15 if kind == "TANK" else 1.65
                actor.rotation.y = rotate_toward(actor.rotation.y, desired_yaw, turn_rate * delta)
                var vehicle_forward := Vector3(sin(actor.rotation.y), 0.0, cos(actor.rotation.y))
                var alignment := maxf(0.22, cos(angle_difference(actor.rotation.y, desired_yaw)))
                var target_velocity := vehicle_forward * float(unit.speed) * alignment
                actor.velocity.x = move_toward(actor.velocity.x, target_velocity.x, float(unit.speed) * delta * 1.8)
                actor.velocity.z = move_toward(actor.velocity.z, target_velocity.z, float(unit.speed) * delta * 1.8)
            if kind == "INFANTRY" and actor == selected_unit:
                player_vertical_speed -= 22.0 * delta
                actor.velocity.y = player_vertical_speed
            actor.move_and_slide()
            if kind == "INFANTRY" and actor == selected_unit:
                var floor_y := _cached_unit_ground_height(unit, actor, delta)
                if actor.global_position.y <= floor_y + 0.04:
                    actor.global_position.y = floor_y
                    player_vertical_speed = 0.0
            if kind != "INFANTRY" and actor.get_slide_collision_count() > 0:
                actor.velocity.x *= 0.35
                actor.velocity.z *= 0.35
        else:
            actor.velocity.x = move_toward(actor.velocity.x, 0.0, float(unit.speed) * delta * 2.5)
            actor.velocity.z = move_toward(actor.velocity.z, 0.0, float(unit.speed) * delta * 2.5)
            if actor.velocity.length() < 0.08:
                actor.velocity.x = 0.0
                actor.velocity.z = 0.0
            if kind == "INFANTRY" and actor == selected_unit:
                player_vertical_speed -= 22.0 * delta
                actor.velocity.y = player_vertical_speed
                actor.move_and_slide()
                var idle_floor_y := _cached_unit_ground_height(unit, actor, delta)
                if actor.global_position.y <= idle_floor_y + 0.04:
                    actor.global_position.y = idle_floor_y
                    player_vertical_speed = 0.0
        var animation_player: AnimationPlayer = unit.animation_player
        if animation_player:
            var next_animation := "walk" if moving and not String(unit.walk_animation).is_empty() else "idle"
            if kind == "INFANTRY" and float(unit.hp) < float(unit.max_hp) * 0.32 and not String(unit.get("prone_animation", "")).is_empty():
                next_animation = "prone"
            elif kind == "INFANTRY" and actor == selected_unit and player_crouched and not String(unit.get("crouch_animation", "")).is_empty():
                next_animation = "crouch"
            elif not moving and kind == "INFANTRY" and squad_stance == 1 and not String(unit.get("crouch_animation", "")).is_empty():
                next_animation = "crouch"
            if next_animation != String(unit.animation_state):
                var animation_name := String(unit.walk_animation) if next_animation == "walk" else String(unit.get("crouch_animation", "")) if next_animation == "crouch" else String(unit.get("prone_animation", "")) if next_animation == "prone" else String(unit.idle_animation)
                if not animation_name.is_empty():
                    animation_player.play(animation_name, 0.2)
                unit.animation_state = next_animation
        var health_ratio := clampf(float(unit.hp) / maxf(1.0, float(unit.max_hp)), 0.0, 1.0)
        if String(unit.kind) != "INFANTRY":
            var damage_visual: Node3D = unit.get("damage_visual") as Node3D
            var fire_light: OmniLight3D = unit.get("fire_light") as OmniLight3D
            var damaged := health_ratio < 0.62
            if bool(unit.get("damage_state", false)) != damaged:
                if is_instance_valid(damage_visual):
                    damage_visual.visible = damaged
                var smoke_particles: GPUParticles3D = unit.get("smoke_particles") as GPUParticles3D
                if is_instance_valid(smoke_particles):
                    smoke_particles.emitting = damaged
                unit.damage_state = damaged
            if is_instance_valid(fire_light):
                fire_light.light_energy = 0.0 if health_ratio >= 0.38 else 0.7 + 0.35 * sin(elapsed * 13.0)
            if health_ratio < 0.15:
                unit.speed = float(unit.get("base_speed", unit.speed)) * 0.35
                unit.weapon_damage = float(unit.get("base_damage", unit.weapon_damage)) * 0.45
            elif health_ratio < 0.4:
                unit.speed = float(unit.get("base_speed", unit.speed)) * 0.65
                unit.weapon_damage = float(unit.get("base_damage", unit.weapon_damage)) * 0.75
            else:
                unit.speed = float(unit.get("base_speed", unit.speed))
                unit.weapon_damage = float(unit.get("base_damage", unit.weapon_damage))
        var previous_health_ratio := float(unit.get("last_health_ratio", -1.0))
        if absf(previous_health_ratio - health_ratio) > 0.005:
            var health_fill: MeshInstance3D = unit.get("health_fill") as MeshInstance3D
            if is_instance_valid(health_fill):
                health_fill.scale.x = maxf(0.015, health_ratio)
                health_fill.position.x = -float(unit.get("health_bar_width", 1.35)) * (1.0 - health_ratio) * 0.5
                var health_material := health_fill.material_override as StandardMaterial3D
                if health_material:
                    health_material.albedo_color = Color(0.24, 0.78, 0.32) if health_ratio > 0.65 else Color(0.95, 0.68, 0.18) if health_ratio > 0.3 else Color(0.92, 0.20, 0.16)
            unit.last_health_ratio = health_ratio
        var ground_y := _cached_unit_ground_height(unit, actor, delta)
        if not (actor == selected_unit and kind == "INFANTRY"):
            actor.position.y = lerpf(actor.position.y, ground_y, minf(1.0, delta * 8.0))
        actor.position.x = clampf(actor.position.x, -350, 350)
        actor.position.z = clampf(actor.position.z, -350, 350)
    _update_projectiles(delta)
    _update_camera()
    hud_refresh_timer -= delta
    if hud_refresh_timer <= 0.0:
        hud_refresh_timer = 0.12
        _refresh_hud()

func _find_squad_focus_target() -> CharacterBody3D:
    if not is_instance_valid(selected_unit):
        return null
    var leader_record := _find_unit_record(selected_unit)
    if leader_record.is_empty():
        return null
    return _find_enemy_target(selected_unit, int(leader_record.team), 75.0, String(leader_record.kind))


func _rebuild_unit_spatial_grid() -> void:
    unit_spatial_grid.clear()
    for unit_index in range(units.size()):
        var record: Dictionary = units[unit_index]
        if not bool(record.get("alive", false)) or bool(record.get("mounted", false)):
            continue
        var actor := record.get("actor") as CharacterBody3D
        if not is_instance_valid(actor):
            continue
        var position := actor.global_position
        var cell := Vector2i(floori(position.x / UNIT_SPATIAL_CELL_SIZE), floori(position.z / UNIT_SPATIAL_CELL_SIZE))
        if not unit_spatial_grid.has(cell):
            unit_spatial_grid[cell] = []
        unit_spatial_grid[cell].append(unit_index)


func _nearby_unit_indices(center: Vector3, radius: float) -> Array[int]:
    var result: Array[int] = []
    var min_cell_x := floori((center.x - radius) / UNIT_SPATIAL_CELL_SIZE)
    var max_cell_x := floori((center.x + radius) / UNIT_SPATIAL_CELL_SIZE)
    var min_cell_z := floori((center.z - radius) / UNIT_SPATIAL_CELL_SIZE)
    var max_cell_z := floori((center.z + radius) / UNIT_SPATIAL_CELL_SIZE)
    for cell_z in range(min_cell_z, max_cell_z + 1):
        for cell_x in range(min_cell_x, max_cell_x + 1):
            var bucket: Array = unit_spatial_grid.get(Vector2i(cell_x, cell_z), [])
            for unit_index in bucket:
                result.append(int(unit_index))
    return result


func _apply_unit_avoidance(actor: CharacterBody3D, desired_direction: Vector3, kind: String) -> Vector3:
    var separation := Vector3.ZERO
    var minimum_distance := 7.0 if kind != "INFANTRY" else 2.8
    for other_index in _nearby_unit_indices(actor.global_position, minimum_distance):
        if other_index < 0 or other_index >= units.size():
            continue
        var other_record: Dictionary = units[other_index]
        if not bool(other_record.get("alive", false)) or bool(other_record.get("mounted", false)) or other_record.get("actor") == actor:
            continue
        var other := other_record.get("actor") as CharacterBody3D
        if not is_instance_valid(other):
            continue
        var offset := actor.global_position - other.global_position
        offset.y = 0.0
        var distance_sq := offset.length_squared()
        if distance_sq > 0.0001 and distance_sq < minimum_distance * minimum_distance:
            var distance := sqrt(distance_sq)
            var strength := (minimum_distance - distance) / minimum_distance
            separation += offset * (strength / distance)
    if separation.length() < 0.01:
        return desired_direction.normalized()
    return (desired_direction.normalized() + separation.normalized() * 0.85).normalized()


func _recall_selected_unit() -> void:
    if not is_instance_valid(selected_unit):
        if loadout_status:
            loadout_status.text = "先选择要回收的单位"
        return
    if selected_unit == mounted_vehicle or selected_unit == mounted_soldier:
        if loadout_status:
            loadout_status.text = "请先退出载具乘员状态，再回收单位"
        return
    for i in range(units.size()):
        var record: Dictionary = units[i]
        if record.actor != selected_unit:
            continue
        var removed_actor: CharacterBody3D = record.actor
        units.remove_at(i)
        removed_actor.queue_free()
        selected_unit = null
        for remaining in units:
            if int(remaining.team) == player_team and remaining.alive and not bool(remaining.get("mounted", false)):
                selected_unit = remaining.actor
                break
        if loadout_status:
            loadout_status.text = "单位已从战场回收"
        _refresh_hud()
        return


func _repair_selected_unit() -> void:
    if not is_instance_valid(selected_unit):
        if loadout_status:
            loadout_status.text = "先选择需要维修/补给的单位"
        return
    for i in range(units.size()):
        var record: Dictionary = units[i]
        if record.actor != selected_unit or not record.alive:
            continue
        record.hp = record.max_hp
        record.ammo_in_mag = record.magazine_size
        record.reserve_ammo = int(record.magazine_size) * 5
        record.reload_timer = 0.0
        units[i] = record
        if loadout_status:
            loadout_status.text = "维修与补给完成：%s" % selected_unit.name
        _refresh_hud()
        return


func _find_cover_position(actor: CharacterBody3D, threat: CharacterBody3D) -> Vector3:
    var best_position := Vector3.ZERO
    var best_distance := 38.0
    var threat_point := threat.global_position + Vector3(0, 1.1, 0)
    var actor_position := actor.global_position
    var best_distance_sq := best_distance * best_distance
    for candidate in cover_positions:
        var distance_sq := actor_position.distance_squared_to(candidate)
        if distance_sq < 4.0 or distance_sq >= best_distance_sq:
            continue
        var distance := sqrt(distance_sq)
        var cover_point := candidate + Vector3(0, 1.1, 0)
        var query := PhysicsRayQueryParameters3D.create(threat_point, cover_point)
        query.collision_mask = 1
        if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
            best_distance = distance
            best_position = candidate
    return best_position


func _has_line_of_sight(actor: CharacterBody3D, target: CharacterBody3D) -> bool:
    if not is_instance_valid(actor) or not is_instance_valid(target):
        return false
    var from := actor.global_position + Vector3(0, 1.1, 0)
    var to := target.global_position + Vector3(0, 1.0, 0)
    var query := PhysicsRayQueryParameters3D.create(from, to)
    query.collision_mask = 1 # Static world geometry only; unit bodies are on layer 2.
    query.exclude = [actor.get_rid(), target.get_rid()]
    return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _cached_target_line_of_sight(actor: CharacterBody3D, target: CharacterBody3D) -> bool:
    if not is_instance_valid(actor) or not is_instance_valid(target):
        return false
    var cache: Dictionary = actor.get_meta("target_los_cache", {})
    var target_id := target.get_instance_id()
    var now := elapsed
    var source_position := actor.global_position
    var target_position := target.global_position
    var cached: Dictionary = cache.get(target_id, {})
    if not cached.is_empty():
        var age := now - float(cached.get("checked_at", -1.0))
        var source_delta: Vector3 = source_position - cached.get("source_position", source_position)
        var target_delta: Vector3 = target_position - cached.get("target_position", target_position)
        # Recheck frequently, and immediately when either actor moves enough
        # to plausibly change whether nearby cover blocks the shot.
        if age < 0.28 and source_delta.length_squared() < 2.25 and target_delta.length_squared() < 2.25:
            return bool(cached.get("visible", false))
    var visible := _has_line_of_sight(actor, target)
    cache[target_id] = {
        "visible": visible,
        "checked_at": now,
        "source_position": source_position,
        "target_position": target_position
    }
    # Keep the per-actor cache bounded as units and targets are removed.
    if cache.size() > 24:
        var oldest_id = null
        var oldest_time := INF
        for key in cache:
            var checked := float(cache[key].get("checked_at", -1.0))
            if checked < oldest_time:
                oldest_time = checked
                oldest_id = key
        if oldest_id != null:
            cache.erase(oldest_id)
    actor.set_meta("target_los_cache", cache)
    return visible


func _find_enemy_target(actor: CharacterBody3D, team: int, max_distance: float, source_kind: String = "") -> CharacterBody3D:
    var best: CharacterBody3D
    var best_score_sq := pow(max_distance * 1.5, 2.0)
    var origin := actor.global_position
    var max_distance_sq := max_distance * max_distance
    for unit_index in _nearby_unit_indices(origin, max_distance):
        if unit_index < 0 or unit_index >= units.size():
            continue
        var unit: Dictionary = units[unit_index]
        if not bool(unit.get("alive", false)) or bool(unit.get("mounted", false)) or int(unit.get("team", -1)) == team:
            continue
        var other := unit.get("actor") as CharacterBody3D
        if not is_instance_valid(other):
            continue
        var distance_sq := origin.distance_squared_to(other.global_position)
        if distance_sq > max_distance_sq:
            continue
        var target_kind := String(unit.kind)
        var role_weight := 1.0
        if source_kind == "TANK" or source_kind == "IFV":
            role_weight = 0.78 if target_kind == "TANK" or target_kind == "IFV" or target_kind == "APC" else 1.18
        elif source_kind == "INFANTRY":
            role_weight = 0.82 if target_kind == "INFANTRY" else 1.12
        var weighted_distance_sq := distance_sq * role_weight * role_weight
        if weighted_distance_sq < best_score_sq and _cached_target_line_of_sight(actor, other):
            best_score_sq = weighted_distance_sq
            best = other
    return best
func _launch_projectile(source: Dictionary, target: CharacterBody3D) -> void:
    var actor: CharacterBody3D = source.actor
    var source_index := -1
    for unit_index in range(units.size()):
        if units[unit_index].actor == actor:
            source_index = unit_index
            break
    if source_index < 0:
        return
    var source_record: Dictionary = units[source_index]
    if float(source_record.get("reload_timer", 0.0)) > 0.0:
        return
    if int(source_record.get("ammo_in_mag", 0)) <= 0:
        _begin_reload(source_index)
        return
    source_record.ammo_in_mag = int(source_record.ammo_in_mag) - 1
    units[source_index] = source_record
    source = source_record
    var origin := actor.global_position + Vector3(0, 1.25 if source.kind == "INFANTRY" else 2.0, 0)
    var aim_point := target.global_position + Vector3(0, 1.0, 0)
    var spread := maxf(0.001, float(source_record.get("weapon_spread", 0.035)))
    aim_point += Vector3(rng.randf_range(-spread, spread), rng.randf_range(-spread * 0.55, spread * 0.55), rng.randf_range(-spread, spread)) * actor.global_position.distance_to(aim_point)
    var direction := (aim_point - origin).normalized()
    var projectile := MeshInstance3D.new()
    var sphere := SphereMesh.new()
    sphere.radius = 0.10 if source.kind == "INFANTRY" else 0.25
    sphere.height = sphere.radius * 2.0
    projectile.mesh = sphere
    var ammo_name := String(source.get("ammo", "标准弹"))
    var projectile_color := Color(1.0, 0.62, 0.24)
    if ammo_name == "穿甲弹" or ammo_name == "反装甲火箭":
        projectile_color = Color(1.0, 0.88, 0.48)
    elif ammo_name == "高爆弹":
        projectile_color = Color(1.0, 0.30, 0.12)
    projectile.material_override = _make_material(projectile_color, 0.35)
    projectile.position = origin
    add_child(projectile)
    var projectile_speed := 95.0
    var projectile_damage := 42.0
    var impact_radius := 2.5
    match String(source.kind):
        "INFANTRY":
            projectile_speed = 58.0
            projectile_damage = 16.0
            impact_radius = 0.9
        "IFV":
            projectile_speed = 72.0
            projectile_damage = 25.0
            impact_radius = 1.5
        "APC":
            projectile_speed = 64.0
            projectile_damage = 18.0
            impact_radius = 1.2
    projectile_damage = float(source.get("weapon_damage", projectile_damage))
    impact_radius = float(source.get("weapon_radius", impact_radius))
    projectiles.append({"node": projectile, "direction": direction, "speed": projectile_speed, "damage": projectile_damage, "penetration": float(source.get("armor_penetration", 12.0)), "ammo": ammo_name, "team": source.team, "ttl": 2.0, "radius": impact_radius})

func _reload_selected() -> void:
    if paused or not is_instance_valid(selected_unit):
        return
    for i in range(units.size()):
        if units[i].actor == selected_unit and units[i].alive:
            _begin_reload(i)
            _refresh_hud()
            return


func _fire_selected() -> void:
    if paused or fire_cooldown > 0.0 or not is_instance_valid(selected_unit):
        return
    for unit_index in range(units.size()):
        var unit: Dictionary = units[unit_index]
        if unit.actor != selected_unit or not unit.alive:
            continue
        # In first-person mode, bullets follow the center-screen aim ray.
        # No enemy auto-selection or magnetic lock-on is used for player fire.
        if (first_person_camera and String(unit.kind) == "INFANTRY") or (crew_camera and String(unit.kind) != "INFANTRY"):
            if float(unit.get("reload_timer", 0.0)) > 0.0:
                return
            if int(unit.get("ammo_in_mag", 0)) <= 0:
                _begin_reload(unit_index)
                if ui_label:
                    ui_label.text = "弹匣已空，正在装填"
                return
            unit.ammo_in_mag = int(unit.ammo_in_mag) - 1
            units[unit_index] = unit
            var direction := -camera.global_transform.basis.z.normalized()
            var origin := camera.global_position + direction * 0.72
            var tracer := MeshInstance3D.new()
            var tracer_mesh := SphereMesh.new()
            tracer_mesh.radius = 0.12 if String(unit.kind) != "INFANTRY" else 0.035
            tracer_mesh.height = tracer_mesh.radius * 2.0
            tracer.mesh = tracer_mesh
            tracer.material_override = _make_material(Color(1.0, 0.72, 0.30), 0.28)
            add_child(tracer)
            tracer.global_position = origin
            projectiles.append({
                "node": tracer,
                "direction": direction,
                "speed": 190.0 if String(unit.kind) == "INFANTRY" else 105.0,
                "damage": float(unit.get("weapon_damage", 16.0)) * (1.0 if String(unit.kind) == "INFANTRY" else 2.6),
                "penetration": float(unit.get("armor_penetration", 12.0)),
                "ammo": String(unit.get("ammo", "标准弹")),
                "team": int(unit.team),
                "ttl": 1.7,
                "radius": 0.58 if String(unit.kind) == "INFANTRY" else float(unit.get("weapon_radius", 2.8))
            })
            fire_cooldown = 0.105 if String(unit.kind) == "INFANTRY" else 1.15
            if String(unit.kind) == "INFANTRY":
                # Positive camera pitch looks upward in this FPS camera convention.
                # Recoil is a separate transient offset; it must never drag the view downward.
                player_recoil_pitch = minf(0.22, player_recoil_pitch + (0.012 if aiming_down_sights else 0.026))
            _refresh_hud()
            return
        var target := _find_enemy_target(selected_unit, int(unit.team), float(unit.get("weapon_range", 90.0)), String(unit.kind))
        if target:
            _launch_projectile(unit, target)
            fire_cooldown = 0.5 if unit.kind == "INFANTRY" else 1.0
        elif ui_label:
            ui_label.text = "附近没有可攻击的敌方单位"
        return

func _spawn_impact_effect(position_value: Vector3, radius: float) -> void:
    var flash := MeshInstance3D.new()
    var sphere := SphereMesh.new()
    sphere.radius = 0.35
    sphere.height = 0.7
    flash.mesh = sphere
    var material := StandardMaterial3D.new()
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.albedo_color = Color(1.0, 0.52, 0.18, 0.92)
    material.emission_enabled = true
    material.emission = Color(1.0, 0.22, 0.04)
    material.emission_energy_multiplier = 2.8
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    flash.material_override = material
    add_child(flash)
    flash.global_position = position_value
    # A short-lived debris burst and a rising soot plume give impacts volume and scale.
    var debris := GPUParticles3D.new()
    debris.name = "ImpactDebris"
    debris.amount = 22 if radius > 1.5 else 10
    debris.lifetime = 0.72
    debris.one_shot = true
    debris.explosiveness = 0.96
    var debris_process := ParticleProcessMaterial.new()
    debris_process.direction = Vector3(0.0, 1.0, 0.0)
    debris_process.spread = 68.0
    debris_process.initial_velocity_min = 2.0
    debris_process.initial_velocity_max = 7.0 if radius > 1.5 else 4.0
    debris_process.gravity = Vector3(0.0, -9.8, 0.0)
    debris_process.scale_min = 0.08
    debris_process.scale_max = 0.28
    debris.process_material = debris_process
    var debris_mesh := BoxMesh.new()
    debris_mesh.size = Vector3(0.16, 0.12, 0.16)
    debris.draw_pass_1 = debris_mesh
    flash.add_child(debris)
    debris.emitting = true
    var soot := GPUParticles3D.new()
    soot.name = "ImpactSoot"
    soot.amount = 12
    soot.lifetime = 1.25
    soot.one_shot = true
    soot.explosiveness = 0.82
    var soot_process := ParticleProcessMaterial.new()
    soot_process.direction = Vector3(0.0, 1.0, 0.0)
    soot_process.spread = 24.0
    soot_process.initial_velocity_min = 0.6
    soot_process.initial_velocity_max = 1.8
    soot_process.gravity = Vector3(0.0, -0.45, 0.0)
    soot_process.scale_min = 0.18
    soot_process.scale_max = 0.58
    soot_process.color = Color(0.12, 0.115, 0.10, 0.62)
    soot.process_material = soot_process
    var soot_mesh := SphereMesh.new()
    soot_mesh.radius = 0.28
    soot_mesh.height = 0.56
    soot.draw_pass_1 = soot_mesh
    flash.add_child(soot)
    soot.emitting = true
    impact_effects.append({
        "node": flash,
        "age": 0.0,
        "duration": 1.30,
        "radius": clampf(radius, 0.6, 4.0),
        "position": position_value,
        "creates_crater": radius >= 1.6
    })

func _create_runtime_crater(impact_position: Vector3, blast_radius: float) -> void:
    # The persistent crater is created only after the flash/debris phase ends.
    var radius := clampf(blast_radius * 1.75, 3.0, 7.5)
    var crater := {
        "x": impact_position.x,
        "z": impact_position.z,
        "r": radius,
        "depth": clampf(blast_radius * 0.38, 0.75, 1.45)
    }
    crater_data.append(crater)
    var reach := radius * 1.28
    var min_cell := Vector2i(floori((impact_position.x - reach) / 32.0), floori((impact_position.z - reach) / 32.0))
    var max_cell := Vector2i(floori((impact_position.x + reach) / 32.0), floori((impact_position.z + reach) / 32.0))
    for cell_z in range(min_cell.y, max_cell.y + 1):
        for cell_x in range(min_cell.x, max_cell.x + 1):
            var cell := Vector2i(cell_x, cell_z)
            if not crater_spatial_index.has(cell):
                crater_spatial_index[cell] = []
            crater_spatial_index[cell].append(crater)
    var min_chunk_x := clampi(floori((impact_position.x - radius + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1)
    var max_chunk_x := clampi(floori((impact_position.x + radius + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1)
    var min_chunk_z := clampi(floori((impact_position.z - radius + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1)
    var max_chunk_z := clampi(floori((impact_position.z + radius + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1)
    for chunk_z in range(min_chunk_z, max_chunk_z + 1):
        for chunk_x in range(min_chunk_x, max_chunk_x + 1):
            if terrain_chunks_built.has(Vector2i(chunk_x, chunk_z)):
                _rebuild_terrain_chunk_surface(chunk_x, chunk_z)
    var center_chunk := Vector2i(
        clampi(floori((impact_position.x + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1),
        clampi(floori((impact_position.z + MAP_SIZE * 0.5) / CHUNK_SIZE), 0, CHUNKS_PER_AXIS - 1)
    )
    if terrain_chunks_built.has(center_chunk):
        _add_runtime_crater_visual(impact_position.x, impact_position.z, radius)

func _rebuild_terrain_chunk_surface(cx: int, cz: int) -> void:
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
    var chunk_name := "TerrainChunk_%d_%d" % [cx, cz]
    var existing := get_node_or_null(NodePath(chunk_name)) as MeshInstance3D
    if is_instance_valid(existing):
        existing.mesh = surface.commit()

func _add_runtime_crater_visual(x: float, z: float, radius: float) -> void:
    var scorched := _make_material(Color(0.13, 0.12, 0.105), 1.0)
    var rubble := _make_material(Color(0.27, 0.24, 0.19), 1.0)
    var bowl_surface := SurfaceTool.new()
    bowl_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var center := Vector3(x, _terrain_height(x, z) + 0.025, z)
    for segment in range(28):
        var a0 := TAU * float(segment) / 28.0
        var a1 := TAU * float(segment + 1) / 28.0
        var p0x := x + cos(a0) * radius * 0.78
        var p0z := z + sin(a0) * radius * 0.78
        var p1x := x + cos(a1) * radius * 0.78
        var p1z := z + sin(a1) * radius * 0.78
        bowl_surface.add_vertex(center)
        bowl_surface.add_vertex(Vector3(p1x, _terrain_height(p1x, p1z) + 0.035, p1z))
        bowl_surface.add_vertex(Vector3(p0x, _terrain_height(p0x, p0z) + 0.035, p0z))
    bowl_surface.generate_normals()
    var bowl := MeshInstance3D.new()
    bowl.name = "FreshExplosionCraterBowl"
    bowl.mesh = bowl_surface.commit()
    bowl.material_override = scorched
    add_child(bowl)
    for piece_index in range(10):
        var angle := TAU * float(piece_index) / 10.0 + rng.randf_range(-0.18, 0.18)
        var distance := radius * rng.randf_range(0.82, 1.16)
        var px := x + cos(angle) * distance
        var pz := z + sin(angle) * distance
        var size := rng.randf_range(0.35, 0.95)
        var debris := _add_box_mesh(self, Vector3(size, size * 0.28, size * 0.72), Vector3(px, _terrain_height(px, pz) + 0.10, pz), rubble)
        debris.rotation.y = angle

func _update_impact_effects(delta: float) -> void:
    for i in range(impact_effects.size() - 1, -1, -1):
        var effect: Dictionary = impact_effects[i]
        var node: MeshInstance3D = effect.node
        effect.age = float(effect.age) + delta
        var progress := clampf(float(effect.age) / float(effect.duration), 0.0, 1.0)
        var scale_value := lerpf(0.35, float(effect.radius), progress)
        node.scale = Vector3.ONE * scale_value
        var material := node.material_override as StandardMaterial3D
        if material:
            material.albedo_color.a = 1.0 - progress
        if progress >= 1.0:
            if bool(effect.get("creates_crater", false)):
                _create_runtime_crater(effect.get("position", node.global_position), float(effect.radius))
            node.queue_free()
            impact_effects.remove_at(i)
        else:
            impact_effects[i] = effect

func _update_projectiles(delta: float) -> void:
    _update_impact_effects(delta)
    for i in range(projectiles.size() - 1, -1, -1):
        var shot: Dictionary = projectiles[i]
        var node: MeshInstance3D = shot.node
        var previous_position := node.global_position
        node.position += shot.direction * float(shot.speed) * delta
        var current_position := node.global_position
        var travel_segment := current_position - previous_position
        var segment_length_sq := maxf(travel_segment.length_squared(), 0.0001)
        shot.ttl = float(shot.ttl) - delta
        var impact := false
        # Buildings and other static battlefield geometry stop projectiles.
        var obstacle_query := PhysicsRayQueryParameters3D.create(previous_position, current_position)
        obstacle_query.collision_mask = 1
        var obstacle_hit := get_world_3d().direct_space_state.intersect_ray(obstacle_query)
        if not obstacle_hit.is_empty():
            var obstacle := obstacle_hit.get("collider") as StaticBody3D
            if is_instance_valid(obstacle) and obstacle.has_meta("building_hp"):
                _damage_building(obstacle, float(shot.damage), float(shot.radius))
            _spawn_impact_effect(obstacle_hit.position, float(shot.radius))
            impact = true
        var blast_radius := float(shot.radius)
        var segment_midpoint := (previous_position + current_position) * 0.5
        var candidate_radius := travel_segment.length() * 0.5 + maxf(0.8, blast_radius)
        for unit_index in _nearby_unit_indices(segment_midpoint, candidate_radius):
            if impact:
                break
            if unit_index < 0 or unit_index >= units.size():
                continue
            var unit: Dictionary = units[unit_index]
            if not bool(unit.get("alive", false)) or bool(unit.get("mounted", false)) or int(unit.get("team", -1)) == int(shot.team):
                continue
            var actor := unit.get("actor") as CharacterBody3D
            if not is_instance_valid(actor):
                continue
            var target_center := actor.global_position + Vector3(0, 1.0, 0)
            var closest_t := clampf((target_center - previous_position).dot(travel_segment) / segment_length_sq, 0.0, 1.0)
            var blast_center := previous_position + travel_segment * closest_t
            var hit_radius := maxf(0.8, blast_radius)
            if blast_center.distance_squared_to(target_center) < hit_radius * hit_radius:
                _spawn_impact_effect(blast_center, blast_radius)
                var blast_radius_sq := blast_radius * blast_radius
                for victim_index in _nearby_unit_indices(blast_center, blast_radius):
                    if victim_index < 0 or victim_index >= units.size():
                        continue
                    var victim: Dictionary = units[victim_index]
                    if not bool(victim.get("alive", false)) or bool(victim.get("mounted", false)) or int(victim.get("team", -1)) == int(shot.team):
                        continue
                    var victim_actor := victim.get("actor") as CharacterBody3D
                    if not is_instance_valid(victim_actor):
                        continue
                    var distance_sq := blast_center.distance_squared_to(victim_actor.global_position + Vector3(0, 1.0, 0))
                    if distance_sq > blast_radius_sq:
                        continue
                    var distance := sqrt(distance_sq)
                    var falloff := 1.0 - 0.55 * clampf(distance / maxf(blast_radius, 0.1), 0.0, 1.0)
                    var remaining_armor := maxf(0.0, float(victim.get("armor", 0.0)) - float(shot.get("penetration", 0.0)))
                    var armor_reduction := clampf(remaining_armor * 0.12, 0.0, 20.0)
                    var final_damage := maxf(1.0, float(shot.damage) * falloff - armor_reduction)
                    victim.hp = maxf(0.0, float(victim.hp) - final_damage)
                    if float(victim.hp) <= 0.0:
                        victim.alive = false
                        victim_actor.queue_free()
                    units[victim_index] = victim
                impact = true
                break
        if impact or float(shot.ttl) <= 0.0:
            node.queue_free()
            projectiles.remove_at(i)
        else:
            projectiles[i] = shot

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventScreenTouch:
        var viewport_size := get_viewport().get_visible_rect().size
        var in_move_stick: bool = event.position.x >= 0.0 and event.position.x <= 210.0 and event.position.y >= viewport_size.y - 220.0 and event.position.y <= viewport_size.y - 24.0
        if event.pressed:
            if in_move_stick:
                move_stick_active = true
                move_stick_origin = Vector2(103.0, viewport_size.y - 123.0)
                camera_dragging = false
                _update_move_stick(event.position)
            else:
                camera_dragging = true
                touch_moved = false
                last_pointer = event.position
        else:
            if move_stick_active:
                move_stick_active = false
                move_vector = Vector2.ZERO
                if is_instance_valid(move_stick_knob):
                    move_stick_knob.position = Vector2(50, 50)
            camera_dragging = false
            if not touch_moved and not first_person_camera and not in_move_stick:
                if not _select_unit_at_screen_position(event.position):
                    _issue_move_order(event.position)
    elif event is InputEventScreenDrag and move_stick_active:
        _update_move_stick(event.position)
    elif event is InputEventScreenDrag and camera_dragging:
        var drag_delta: Vector2 = event.position - last_pointer
        if drag_delta.length() > 2.0:
            touch_moved = true
        last_pointer = event.position
        camera_yaw -= drag_delta.x * mobile_look_sensitivity
        camera_pitch = clampf(camera_pitch - drag_delta.y * mobile_look_sensitivity * 0.78, -0.65, 0.65)
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP:
            camera_distance = maxf(35.0, camera_distance - 18.0)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            camera_distance = minf(420.0, camera_distance + 18.0)
        elif event.button_index == MOUSE_BUTTON_LEFT and not first_person_camera:
            if not _select_unit_at_screen_position(event.position):
                _issue_move_order(event.position)
    elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        camera_yaw -= event.relative.x * 0.004
        camera_pitch = clampf(camera_pitch - event.relative.y * 0.003, -0.65, 0.65)
    elif event is InputEventKey and event.pressed:
        match event.keycode:
            KEY_ESCAPE:
                _toggle_pause()
            KEY_SPACE:
                _request_jump()
            KEY_SHIFT:
                _set_sprint(true)
            KEY_CTRL:
                _set_crouch(not player_crouched)
            KEY_R:
                _reload_selected()
            KEY_1, KEY_2, KEY_3, KEY_4:
                _cycle_player_weapon()
    elif event is InputEventKey and not event.pressed and event.keycode == KEY_SHIFT:
        _set_sprint(false)

func _select_unit_at_screen_position(screen_position: Vector2) -> bool:
    if camera == null:
        return false
    var ray_origin := camera.project_ray_origin(screen_position)
    var ray_end := ray_origin + camera.project_ray_normal(screen_position) * 600.0
    var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
    query.collision_mask = 2
    var hit := get_world_3d().direct_space_state.intersect_ray(query)
    if hit.is_empty():
        return false
    var collider := hit.get("collider") as CharacterBody3D
    if collider == null:
        return false
    for unit in units:
        if int(unit.team) == player_team and unit.alive and unit.actor == collider:
            selected_unit = collider
            _refresh_hud()
            _refresh_loadout_status()
            return true
    return false

func _issue_move_order(screen_position: Vector2) -> void:
    if not is_instance_valid(selected_unit):
        return
    var origin := camera.project_ray_origin(screen_position)
    var direction := camera.project_ray_normal(screen_position)
    var plane := Plane(Vector3.UP, 0.0)
    var hit = plane.intersects_ray(origin, direction)
    if hit == null:
        return
    var point: Vector3 = hit
    point.x = clampf(point.x, -350, 350)
    point.z = clampf(point.z, -350, 350)
    _issue_move_target(point)

func _issue_move_target(destination: Vector3) -> void:
    if not is_instance_valid(selected_unit):
        return
    var selected_record := _find_unit_record(selected_unit)
    if selected_record.is_empty():
        return
    var selected_team := int(selected_record.team)
    var selected_position := selected_unit.global_position
    var formation_index := 0
    for i in range(units.size()):
        var unit: Dictionary = units[i]
        if not unit.alive or int(unit.team) != selected_team or bool(unit.get("mounted", false)):
            continue
        var actor: CharacterBody3D = unit.actor
        if not squad_command and actor != selected_unit:
            continue
        if squad_command and actor.global_position.distance_to(selected_position) > 42.0:
            continue
        var target_position := destination
        if squad_command:
            var column := float(formation_index % 3) - 1.0
            var row := float(formation_index / 3)
            target_position += Vector3(column * 4.0, 0.0, (row + 1.0) * 4.5)
            formation_index += 1
        target_position.x = clampf(target_position.x, -350.0, 350.0)
        target_position.z = clampf(target_position.z, -350.0, 350.0)
        target_position.y = _terrain_height(target_position.x, target_position.z)
        unit.target = target_position
        unit.has_target = true
        units[i] = unit


func _cached_detail_material(key: String, color: Color, roughness_value: float = 0.9) -> StandardMaterial3D:
    if detail_material_cache.has(key):
        return detail_material_cache[key] as StandardMaterial3D
    var material := _make_material(color, roughness_value)
    detail_material_cache[key] = material
    return material


func _make_material(color: Color, roughness_value: float = 0.9) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = clampf(roughness_value, 0.0, 1.0)
    material.metallic = 0.0
    return material
