extends SceneTree

func _initialize() -> void:
    call_deferred("_run_prebattle_test")

func _run_prebattle_test() -> void:
    var packed := load("res://scenes/main.tscn") as PackedScene
    if packed == null:
        push_error("[PREBATTLE-SMOKE] Could not load main scene")
        quit(1)
        return
    var battlefield := packed.instantiate()
    root.add_child(battlefield)
    await process_frame

    var config := {
        "players_per_team": 4,
        "vehicles_per_team": 2,
        "map_index": 1,
        "map_name": "边境村庄",
        "difficulty_index": 2,
        "difficulty_name": "极难"
    }
    await battlefield.call("_on_prebattle_setup_confirmed", config)
    var menu := battlefield.get_node("PreBattleMenu") as CanvasLayer
    menu.call("_choose_russian")
    await process_frame

    var spawned_units: Array = battlefield.get("units")
    if spawned_units.size() != 12:
        push_error("[PREBATTLE-SMOKE] Expected 12 units for 4 infantry + 2 vehicles per side, got %d" % spawned_units.size())
        quit(1)
        return

    # The runtime actor-ID index must map every live actor to its exact stable
    # unit-array slot; this protects the hot-path lookup optimization.
    var actor_lookup: Dictionary = battlefield.get("unit_index_by_actor_id")
    for unit_index in range(spawned_units.size()):
        var indexed_actor := spawned_units[unit_index].get("actor") as Node3D
        var mapped_index := int(actor_lookup.get(indexed_actor.get_instance_id(), -1))
        if mapped_index != unit_index:
            push_error("[PREBATTLE-SMOKE] Actor-ID lookup index mismatch at unit %d: %d" % [unit_index, mapped_index])
            quit(1)
            return
        var indexed_record: Dictionary = battlefield.call("_find_unit_record", indexed_actor)
        if indexed_record.get("actor") != indexed_actor:
            push_error("[PREBATTLE-SMOKE] Actor-ID lookup did not return the expected unit record")
            quit(1)
            return

    var north_count := 0
    var south_count := 0
    for record in spawned_units:
        var actor := record.get("actor") as Node3D
        var team := int(record.get("team", -1))
        if team == 0 and actor.global_position.z < -250.0:
            north_count += 1
        elif team == 1 and actor.global_position.z > 250.0:
            south_count += 1
        else:
            push_error("[PREBATTLE-SMOKE] A team unit did not spawn at its north/south map edge")
            quit(1)
            return
    if north_count != 6 or south_count != 6:
        push_error("[PREBATTLE-SMOKE] Incorrect north/south spawn totals: %d / %d" % [north_count, south_count])
        quit(1)
        return
    var checked_grips := 0
    var checked_skeleton_rigs := 0
    var checked_tanks := {}
    for record in spawned_units:
        var actor := record.get("actor") as Node3D
        if int(record.get("team", -1)) == 1 and String(record.get("kind", "")) == "INFANTRY" and String(record.get("weapon_name", "")) != "M4A1":
            push_error("[PREBATTLE-SMOKE] Ukrainian AI infantry did not receive its faction rifle")
            quit(1)
            return
        if String(record.get("kind", "")) == "INFANTRY":
            var rifle_visual := actor.find_child("WeaponAttachmentVisual", true, false) as Node3D
            if rifle_visual == null or not bool(rifle_visual.get_meta("two_hand_grip", false)):
                push_error("[PREBATTLE-SMOKE] AI infantry rifle is missing its two-hand grip rig")
                quit(1)
                return
            if rifle_visual.get_node_or_null("ImportedWeaponModel") == null or not bool(rifle_visual.get_meta("uses_imported_weapon_model", false)):
                push_error("[PREBATTLE-SMOKE] AI infantry is not using its imported weapon GLB")
                quit(1)
                return
            var imported_weapon := rifle_visual.get_node_or_null("ImportedWeaponModel") as Node3D
            if imported_weapon == null or imported_weapon.find_children("*", "MeshInstance3D", true, false).is_empty():
                push_error("[PREBATTLE-SMOKE] Imported rifle GLB has no renderable mesh components")
                quit(1)
                return
            var rig_mode := String(actor.get_meta("weapon_rig_mode", ""))
            if rig_mode == "bone_attachment_skeleton_ik":
                var skeletons := actor.find_children("*", "Skeleton3D", true, false)
                if skeletons.is_empty() or skeletons[0].get_node_or_null("WeaponRightHandAttachment") == null or skeletons[0].get_node_or_null("WeaponLeftArmSkeletonIK") == null:
                    push_error("[PREBATTLE-SMOKE] Skeleton-bound weapon or left-arm IK node is missing")
                    quit(1)
                    return
                var right_socket := skeletons[0].get_node("WeaponRightHandAttachment") as BoneAttachment3D
                var left_finger_socket := skeletons[0].get_node_or_null("WeaponLeftHandFingerAttachment") as BoneAttachment3D
                if right_socket.get_node_or_null("FingerDetail_Right") == null or left_finger_socket == null or left_finger_socket.get_node_or_null("FingerDetail_Left") == null:
                    push_error("[PREBATTLE-SMOKE] Rigged soldier is missing individual fingers on one or both hands")
                    quit(1)
                    return
                var right_fingers := right_socket.get_node("FingerDetail_Right") as Node3D
                if not bool(right_fingers.get_meta("has_closed_grip_pose", false)) or not bool(right_fingers.get_meta("aligned_to_weapon_grip", false)) or not bool(rifle_visual.get_meta("right_hand_aligned_to_grip", false)):
                    push_error("[PREBATTLE-SMOKE] Right hand is not using the closed, weapon-grip-aligned pose")
                    quit(1)
                    return
                if rifle_visual.find_child("WeaponRightGripAnchor", true, false) == null:
                    push_error("[PREBATTLE-SMOKE] Weapon is missing its authored right-hand grip anchor")
                    quit(1)
                    return
                var right_ik := skeletons[0].get_node("WeaponRightHandAttachment") as BoneAttachment3D
                var left_ik := skeletons[0].get_node("WeaponLeftArmSkeletonIK") as SkeletonIK3D
                if right_socket.bone_name.is_empty() or not left_ik.is_running() or rifle_visual.find_child("WeaponLeftGripTarget", true, false) == null:
                    push_error("[PREBATTLE-SMOKE] Hand socket, active support-arm IK, or weapon grip target is not connected")
                    quit(1)
                    return
                checked_skeleton_rigs += 1
            else:
                if rifle_visual.get_node_or_null("LeftGlovedHand") == null or rifle_visual.get_node_or_null("RightGlovedHand") == null:
                    push_error("[PREBATTLE-SMOKE] Fallback rifle grip is missing visible hands")
                    quit(1)
                    return
                if rifle_visual.get_node_or_null("LeftFallbackFingerAnchor/FingerDetail_LeftFallback") == null or rifle_visual.get_node_or_null("RightFallbackFingerAnchor/FingerDetail_RightFallback") == null:
                    push_error("[PREBATTLE-SMOKE] Fallback soldier is missing individual fingers")
                    quit(1)
                    return
            checked_grips += 1
        elif String(record.get("kind", "")) == "TANK":
            var variant := String(record.get("vehicle_variant", ""))
            if not ["T-72B3", "T-90M", "M1A1", "豹2A6"].has(variant):
                push_error("[PREBATTLE-SMOKE] Battlefield tank has an unknown vehicle profile")
                quit(1)
                return
            var expected_tank_files := {
                "T-72B3": "main-battle-tank.glb",
                "T-90M": "main-battle-tank.glb",
                "M1A1": "main-battle-tank.glb",
                "豹2A6": "main-battle-tank.glb"
            }
            var expected_file := String(expected_tank_files.get(variant, ""))
            if String(record.get("model_file", "")) != expected_file:
                push_error("[PREBATTLE-SMOKE] %s is not using its dedicated model file: %s" % [variant, String(record.get("model_file", ""))])
                quit(1)
                return
            var tank_model := record.get("model") as Node3D
            if tank_model == null or tank_model.find_children("*", "MeshInstance3D", true, false).is_empty():
                push_error("[PREBATTLE-SMOKE] Tank is missing its imported external GLB mesh")
                quit(1)
                return
            if tank_model.find_children("*", "MeshInstance3D", true, false).size() < 1:
                push_error("[PREBATTLE-SMOKE] Tank has no authored renderable external geometry")
                quit(1)
                return
            if not bool(actor.get_meta("tank_has_authored_turret_pivot", false)):
                push_error("[PREBATTLE-SMOKE] External tank model has no authored turret pivot")
                quit(1)
                return
            if not bool(actor.get_meta("tank_has_authored_gun_pivot", false)):
                push_error("[PREBATTLE-SMOKE] External tank model has no authored gun/barrel pivot")
                quit(1)
                return
            if tank_model.name.to_lower().contains("fallback") or actor.find_child("TankFallback", true, false) != null:
                push_error("[PREBATTLE-SMOKE] Procedural tank fallback geometry must not exist")
                quit(1)
                return
            var tank_collision := actor.get_node_or_null("VehicleCollisionShape3D") as CollisionShape3D
            var tank_box := tank_collision.shape as BoxShape3D if tank_collision != null else null
            if not bool(actor.get_meta("has_authored_tank_collision_box", false)):
                push_error("[PREBATTLE-SMOKE] Tank did not receive the independently authored collision box")
                quit(1)
                return
            if tank_box == null:
                push_error("[PREBATTLE-SMOKE] Tank collision shape is missing or is not a BoxShape3D")
                quit(1)
                return
            print("[PREBATTLE-SMOKE] Tank %s collision size: %s" % [variant, str(tank_box.size)])
            if not tank_box.size.is_equal_approx(Vector3(4.8, 4.2, 10.2)):
                push_error("[PREBATTLE-SMOKE] Tank collision bounds expected (4.8, 4.2, 10.2), got %s" % str(tank_box.size))
                quit(1)
                return
                quit(1)
                return
            checked_tanks[variant] = true
    # Exercise every tank variant explicitly, not just the two selected by the
    # default match roster. This proves all four external GLBs import and expose
    # the authored turret and barrel pivots used by the runtime aiming code.
    var tank_model_cases := [
        {"team": 0, "variant": "T-72B3", "file": "main-battle-tank.glb"},
        {"team": 0, "variant": "T-90M", "file": "main-battle-tank.glb"},
        {"team": 1, "variant": "M1A1", "file": "main-battle-tank.glb"},
        {"team": 1, "variant": "豹2A6", "file": "main-battle-tank.glb"}
    ]
    for tank_case in tank_model_cases:
        var before_tank_count := spawned_units.size()
        battlefield.call("_spawn_unit", int(tank_case.team), "TANK", Vector3(40.0 + float(before_tank_count), 0.0, 20.0), String(tank_case.file), String(tank_case.variant))
        spawned_units = battlefield.get("units")
        if spawned_units.size() != before_tank_count + 1:
            push_error("[PREBATTLE-SMOKE] Could not spawn external tank model: " + String(tank_case.variant))
            quit(1)
            return
        var tank_record: Dictionary = spawned_units[-1]
        var tank_actor := tank_record.get("actor") as Node3D
        var tank_model := tank_record.get("model") as Node3D
        if String(tank_record.get("model_file", "")) != String(tank_case.file) or tank_model == null or tank_model.find_children("*", "MeshInstance3D", true, false).is_empty():
            push_error("[PREBATTLE-SMOKE] Tank variant did not load its dedicated GLB: " + String(tank_case.variant))
            quit(1)
            return
        if not bool(tank_actor.get_meta("tank_has_authored_turret_pivot", false)) or not bool(tank_actor.get_meta("tank_has_authored_gun_pivot", false)):
            push_error("[PREBATTLE-SMOKE] Tank model is missing its authored turret or barrel pivot: " + String(tank_case.variant))
            quit(1)
            return
        checked_tanks[String(tank_case.variant)] = true
    if checked_tanks.size() != 4:
        push_error("[PREBATTLE-SMOKE] Expected four tank profiles backed by the existing complete MBT model, got %d" % checked_tanks.size())
        quit(1)
        return

    if checked_grips != 8:
        push_error("[PREBATTLE-SMOKE] Expected two-hand grip visuals on all 8 AI infantry, got %d" % checked_grips)
        quit(1)
        return
    if checked_skeleton_rigs == 0:
        push_error("[PREBATTLE-SMOKE] No AI soldier was bound to the actual humanoid skeleton IK rig")
        quit(1)
        return

    # Exercise all three imported long-gun families on one live rig and ensure
    # switching models does not accumulate duplicate hand sockets or IK solvers.
    var rig_test_actor: Node3D = null
    for record in spawned_units:
        if int(record.get("team", -1)) == 0 and String(record.get("kind", "")) == "INFANTRY":
            rig_test_actor = record.get("actor") as Node3D
            break
    if rig_test_actor == null:
        push_error("[PREBATTLE-SMOKE] No Russian infantry actor available for weapon-family test")
        quit(1)
        return
    for test_profile in ["AK-12", "MP5", "SVD", "M110"]:
        battlefield.call("_refresh_weapon_visual", rig_test_actor, test_profile, [])
        battlefield.call("_refresh_first_person_weapon", test_profile, [])
        await process_frame
        var test_visual := rig_test_actor.find_child("WeaponAttachmentVisual", true, false) as Node3D
        var test_model := test_visual.get_node_or_null("ImportedWeaponModel") as Node3D if test_visual != null else null
        if test_model == null:
            push_error("[PREBATTLE-SMOKE] Imported GLB missing for profile: " + test_profile)
            quit(1)
            return
        var expected_scale := float(battlefield.call("_weapon_model_scale_for_profile", test_profile))
        if not test_model.scale.is_equal_approx(Vector3.ONE * expected_scale):
            push_error("[PREBATTLE-SMOKE] Imported weapon scale mismatch for profile: " + test_profile)
            quit(1)
            return
        var test_skeletons := rig_test_actor.find_children("*", "Skeleton3D", true, false)
        if test_skeletons.is_empty():
            push_error("[PREBATTLE-SMOKE] Weapon-family test actor lost its Skeleton3D")
            quit(1)
            return
        var right_sockets := test_skeletons[0].find_children("WeaponRightHandAttachment", "BoneAttachment3D", true, false)
        var left_solvers := test_skeletons[0].find_children("WeaponLeftArmSkeletonIK", "SkeletonIK3D", true, false)
        if right_sockets.size() != 1 or left_solvers.size() != 1:
            push_error("[PREBATTLE-SMOKE] Weapon switching accumulated duplicate hand sockets or IK solvers")
            quit(1)
            return
        var test_fp_root := battlefield.get("first_person_weapon_root") as Node3D
        if not bool(test_fp_root.get_meta("uses_imported_weapon_model", false)) or test_fp_root.find_child("FP_RightHand", true, false) == null or test_fp_root.find_child("FP_LeftHand", true, false) == null:
            push_error("[PREBATTLE-SMOKE] First-person weapon-family viewmodel is missing its imported model or hands")
            quit(1)
            return

    var fp_weapon_root := battlefield.get("first_person_weapon_root") as Node3D
    if fp_weapon_root == null or not bool(fp_weapon_root.get_meta("has_two_hand_viewmodel_grip", false)) or not bool(fp_weapon_root.get_meta("uses_imported_weapon_model", false)):
        push_error("[PREBATTLE-SMOKE] First-person weapon is missing its imported two-hand viewmodel grip")
        quit(1)
        return
    for fp_node in ["FP_RightHand", "FP_LeftHand", "FP_RightForearm", "FP_LeftForearm"]:
        if fp_weapon_root.find_child(fp_node, true, false) == null:
            push_error("[PREBATTLE-SMOKE] First-person grip component missing: " + fp_node)
            quit(1)
            return

    var selected := battlefield.get("selected_unit") as Node3D
    if selected == null or int(battlefield.get("player_team")) != 0:
        push_error("[PREBATTLE-SMOKE] Russian faction selection did not select a Russian unit")
        quit(1)
        return
    battlefield.call("_select_next_unit")
    selected = battlefield.get("selected_unit") as Node3D
    var selected_after_switch: Dictionary = battlefield.call("_find_unit_record", selected)
    if int(selected_after_switch.get("team", -1)) != 0:
        push_error("[PREBATTLE-SMOKE] Unit switching crossed into the opposing faction")
        quit(1)
        return
    menu.call("_select_weapon", "AK-12")
    menu.call("_toggle_attachment", true, "optic_1x")
    menu.call("_toggle_attachment", true, "vertical_grip")
    menu.call("_confirm_deploy")
    var selected_record: Dictionary = battlefield.call("_find_unit_record", selected)
    if String(selected_record.get("weapon_name", "")) != "AK-12":
        push_error("[PREBATTLE-SMOKE] Faction weapon was not applied")
        quit(1)
        return
    var attachments: Array = selected_record.get("attachments", [])
    if not attachments.has("optic_1x") or not attachments.has("vertical_grip"):
        push_error("[PREBATTLE-SMOKE] Weapon attachments were not applied")
        quit(1)
        return
    if bool(battlefield.get("mission_deployment")):
        push_error("[PREBATTLE-SMOKE] Deployment did not transition into active battle")
        quit(1)
        return
    if not battlefield.call("_allowed_weapons_for_team", 0).has("AK-12") or battlefield.call("_allowed_weapons_for_team", 0).has("M4A1"):
        push_error("[PREBATTLE-SMOKE] Russian faction weapon restrictions are incorrect")
        quit(1)
        return
    if not battlefield.call("_allowed_weapons_for_team", 1).has("M4A1") or battlefield.call("_allowed_weapons_for_team", 1).has("AK-12"):
        push_error("[PREBATTLE-SMOKE] Ukrainian faction weapon restrictions are incorrect")
        quit(1)
        return
    if menu.visible:
        push_error("[PREBATTLE-SMOKE] Pre-battle menu remained visible after deployment")
        quit(1)
        return

    print("[PREBATTLE-SMOKE] PASS: setup, 4v4 + 2 vehicles per side, north/south spawns, faction weapons, attachments and battle transition")
    battlefield.queue_free()
    quit(0)
