extends CanvasLayer

signal setup_confirmed(config: Dictionary)
signal faction_selected(team: int)
signal deploy_requested(weapon_name: String, attachments: Array)

const TEAM_RU := 0
const TEAM_UA := 1
const RU_WEAPONS := ["AK-12", "AK-74M", "RPK-16", "SVD", "VSS", "PKM"]
const UA_WEAPONS := ["M4A1", "HK416", "SCAR-L", "M249", "M110", "G36", "AUG"]
const ATTACHMENTS := [
    {"id": "optic_1x", "label": "红点/全息"},
    {"id": "optic_4x", "label": "4倍瞄准镜"},
    {"id": "suppressor", "label": "消音器"},
    {"id": "vertical_grip", "label": "垂直握把"},
    {"id": "extended_mag", "label": "扩容弹匣"},
    {"id": "laser", "label": "激光指示器"},
    {"id": "bipod", "label": "两脚架"},
    {"id": "compensator", "label": "枪口制退器"}
]

var page_root: VBoxContainer
var footer_root: VBoxContainer
var selected_team := TEAM_RU
var selected_weapon := ""
var selected_attachments: Array[String] = []
var weapon_buttons: Array[Button] = []
var setup_players: OptionButton
var setup_vehicles: OptionButton
var setup_map: OptionButton
var setup_difficulty: OptionButton
var weapon_status: Label

func _ready() -> void:
    layer = 30
    _show_setup_page()

func _create_shell(title_text: String, subtitle_text: String) -> void:
    for child in get_children():
        child.queue_free()
    var background := ColorRect.new()
    background.color = Color(0.025, 0.035, 0.04, 0.97)
    background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(background)

    var accent := ColorRect.new()
    accent.color = Color(0.72, 0.16, 0.12, 0.95)
    accent.anchor_left = 0.0
    accent.anchor_right = 1.0
    accent.offset_bottom = 5.0
    add_child(accent)

    var panel := PanelContainer.new()
    panel.anchor_left = 0.5
    panel.anchor_right = 0.5
    panel.anchor_top = 0.5
    panel.anchor_bottom = 0.5
    panel.offset_left = -285.0
    panel.offset_right = 285.0
    panel.offset_top = -305.0
    panel.offset_bottom = 305.0
    panel.custom_minimum_size = Vector2(570.0, 610.0)
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.075, 0.09, 0.095, 0.98)
    panel_style.border_color = Color(0.40, 0.46, 0.43, 0.95)
    panel_style.set_border_width_all(2)
    panel_style.set_corner_radius_all(12)
    panel_style.content_margin_left = 22
    panel_style.content_margin_right = 22
    panel_style.content_margin_top = 20
    panel_style.content_margin_bottom = 20
    panel.add_theme_stylebox_override("panel", panel_style)
    add_child(panel)

    var panel_content := VBoxContainer.new()
    panel_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    panel_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
    panel_content.add_theme_constant_override("separation", 8)
    panel.add_child(panel_content)
    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    panel_content.add_child(scroll)
    page_root = VBoxContainer.new()
    page_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    page_root.add_theme_constant_override("separation", 12)
    scroll.add_child(page_root)
    footer_root = VBoxContainer.new()
    footer_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    footer_root.add_theme_constant_override("separation", 6)
    panel_content.add_child(footer_root)

    var title := Label.new()
    title.text = title_text
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size", 30)
    title.add_theme_color_override("font_color", Color(0.91, 0.92, 0.87))
    page_root.add_child(title)
    var subtitle := Label.new()
    subtitle.text = subtitle_text
    subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    subtitle.add_theme_color_override("font_color", Color(0.68, 0.73, 0.70))
    page_root.add_child(subtitle)

func _add_section_label(caption: String) -> void:
    var label := Label.new()
    label.text = caption
    label.add_theme_font_size_override("font_size", 19)
    label.add_theme_color_override("font_color", Color(0.82, 0.86, 0.81))
    page_root.add_child(label)

func _add_option_row(caption: String, options: Array[String], default_index: int = 0) -> OptionButton:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    page_root.add_child(row)
    var label := Label.new()
    label.text = caption
    label.custom_minimum_size = Vector2(170, 42)
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    row.add_child(label)
    var selector := OptionButton.new()
    selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    selector.custom_minimum_size = Vector2(220, 46)
    for index in range(options.size()):
        selector.add_item(options[index], index)
    selector.select(clampi(default_index, 0, maxi(0, options.size() - 1)))
    row.add_child(selector)
    return selector

func _add_action_button(caption: String, action: Callable) -> Button:
    var button := Button.new()
    button.text = caption
    button.custom_minimum_size = Vector2(0, 52)
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    button.add_theme_font_size_override("font_size", 19)
    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.45, 0.12, 0.10, 1.0)
    normal.border_color = Color(0.78, 0.34, 0.24, 1.0)
    normal.set_border_width_all(1)
    normal.set_corner_radius_all(7)
    button.add_theme_stylebox_override("normal", normal)
    var hover := normal.duplicate() as StyleBoxFlat
    hover.bg_color = Color(0.62, 0.17, 0.13, 1.0)
    button.add_theme_stylebox_override("hover", hover)
    button.pressed.connect(action)
    page_root.add_child(button)
    return button

func _add_footer_action_button(caption: String, action: Callable) -> Button:
    var button := Button.new()
    button.text = caption
    button.custom_minimum_size = Vector2(0, 64)
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    button.add_theme_font_size_override("font_size", 22)
    button.focus_mode = Control.FOCUS_ALL
    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.12, 0.48, 0.24, 1.0)
    normal.border_color = Color(0.42, 0.82, 0.48, 1.0)
    normal.set_border_width_all(2)
    normal.set_corner_radius_all(8)
    button.add_theme_stylebox_override("normal", normal)
    var hover := normal.duplicate() as StyleBoxFlat
    hover.bg_color = Color(0.16, 0.60, 0.30, 1.0)
    button.add_theme_stylebox_override("hover", hover)
    button.pressed.connect(action)
    footer_root.add_child(button)
    return button

func _show_setup_page() -> void:
    _create_shell("普通前线 · 战前部署", "先确定本局规模、战场和难度。地图加载完成后，再选择阵营与专属枪械。")
    _add_section_label("对战人数（每队步兵）")
    setup_players = _add_option_row("双方人数", ["4 人 / 队", "8 人 / 队", "12 人 / 队", "16 人 / 队"], 1)
    setup_vehicles = _add_option_row("载具数量", ["0 辆 / 队", "2 辆 / 队", "4 辆 / 队"], 1)
    setup_map = _add_option_row("战场地图", ["东欧城镇", "边境村庄", "工业区废墟"], 0)
    setup_difficulty = _add_option_row("AI 难度", ["普通", "困难", "极难"], 0)
    var note := Label.new()
    note.text = "阵营出生点位于地图最北端与最南端。人数和载具数量会影响本局实际部署单位。地图预设会改变战场随机布局。"
    note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    note.add_theme_color_override("font_color", Color(0.66, 0.72, 0.68))
    page_root.add_child(note)
    _add_action_button("加载地图并继续", _confirm_setup)

func _confirm_setup() -> void:
    var config := {
        "players_per_team": [4, 8, 12, 16][setup_players.selected],
        "vehicles_per_team": [0, 2, 4][setup_vehicles.selected],
        "map_index": setup_map.selected,
        "map_name": setup_map.get_item_text(setup_map.selected),
        "difficulty_index": setup_difficulty.selected,
        "difficulty_name": setup_difficulty.get_item_text(setup_difficulty.selected)
    }
    show_loading("正在生成 " + String(config.map_name) + " …")
    setup_confirmed.emit(config)

func show_loading(message: String) -> void:
    _create_shell("正在部署战场", message)
    var status := Label.new()
    status.text = "正在准备地形、道路、建筑、战壕与单位资源。"
    status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    page_root.add_child(status)

func show_faction_selection() -> void:
    _create_shell("选择作战阵营", "选择出生方向与所属部队。双方将在地图南北两端部署。")
    var north := Label.new()
    north.text = "北端出生 · 俄罗斯阵营"
    north.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    north.add_theme_color_override("font_color", Color(0.91, 0.43, 0.32))
    page_root.add_child(north)
    _add_action_button("选择俄罗斯阵营（北线）", _choose_russian)
    var divider := HSeparator.new()
    page_root.add_child(divider)
    var south := Label.new()
    south.text = "南端出生 · 乌克兰阵营"
    south.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    south.add_theme_color_override("font_color", Color(0.40, 0.67, 0.94))
    page_root.add_child(south)
    _add_action_button("选择乌克兰阵营（南线）", _choose_ukrainian)

func _choose_russian() -> void:
    _choose_faction(TEAM_RU)

func _choose_ukrainian() -> void:
    _choose_faction(TEAM_UA)

func _choose_faction(team: int) -> void:
    selected_team = team
    faction_selected.emit(team)
    show_loadout(team)

func show_loadout(team: int) -> void:
    selected_team = team
    selected_attachments.clear()
    var faction_name := "俄罗斯阵营" if team == TEAM_RU else "乌克兰阵营"
    var weapon_list: Array = RU_WEAPONS if team == TEAM_RU else UA_WEAPONS
    selected_weapon = String(weapon_list[0])
    _create_shell(faction_name + " · 专属枪械配置", "只能选择当前阵营的制式枪械。选枪后可装配瞄准镜、枪口和握把配件。")
    _add_section_label("阵营专属枪械")
    var weapon_grid := GridContainer.new()
    weapon_grid.columns = 2
    weapon_grid.add_theme_constant_override("h_separation", 8)
    weapon_grid.add_theme_constant_override("v_separation", 8)
    page_root.add_child(weapon_grid)
    weapon_buttons.clear()
    for profile in weapon_list:
        var button := Button.new()
        button.text = String(profile)
        button.custom_minimum_size = Vector2(0, 50)
        button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        button.toggle_mode = true
        button.button_pressed = String(profile) == selected_weapon
        button.pressed.connect(_select_weapon.bind(String(profile)))
        weapon_grid.add_child(button)
        weapon_buttons.append(button)
    weapon_status = Label.new()
    weapon_status.text = "当前枪械：" + selected_weapon
    weapon_status.add_theme_font_size_override("font_size", 17)
    page_root.add_child(weapon_status)
    _add_section_label("枪械配件")
    var attachment_grid := GridContainer.new()
    attachment_grid.columns = 2
    attachment_grid.add_theme_constant_override("h_separation", 8)
    attachment_grid.add_theme_constant_override("v_separation", 4)
    page_root.add_child(attachment_grid)
    for attachment in ATTACHMENTS:
        var check := CheckBox.new()
        check.text = String(attachment.label)
        check.custom_minimum_size = Vector2(0, 42)
        check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        check.toggled.connect(_toggle_attachment.bind(String(attachment.id)))
        attachment_grid.add_child(check)
    _add_footer_action_button("▶ 进入战场", _confirm_deploy)
    var deploy_hint := Label.new()
    deploy_hint.text = "确认枪械与配件后，点击下方绿色按钮开始战斗。"
    deploy_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    deploy_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    deploy_hint.add_theme_color_override("font_color", Color(0.72, 0.80, 0.73))
    footer_root.add_child(deploy_hint)

func _select_weapon(profile: String) -> void:
    selected_weapon = profile
    for button in weapon_buttons:
        button.button_pressed = button.text == profile
    if weapon_status:
        weapon_status.text = "当前枪械：" + profile

func _toggle_attachment(enabled: bool, attachment_id: String) -> void:
    if enabled:
        if not selected_attachments.has(attachment_id):
            selected_attachments.append(attachment_id)
    else:
        selected_attachments.erase(attachment_id)

func _confirm_deploy() -> void:
    deploy_requested.emit(selected_weapon, selected_attachments.duplicate())
    visible = false
