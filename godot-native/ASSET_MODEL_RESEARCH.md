# Vehicle and weapon model assets — 2026-12-26

This file distinguishes models now included in the Android build pipeline from real-world vehicle candidates that remain pending. The asset downloader runs on GitHub Actions; binary models are included in generated project ZIP/APK artifacts rather than committed directly to Git.

## Integrated in the build pipeline

### Dedicated real-world tank models selected for runtime
The previous generic Tevy MBT is no longer accepted as a tank visual and has been removed from the tank build pipeline. Each tank variant now resolves to its own external GLB:
- T-72B3 → `t72b3.glb`, MartusMartus7878, CC BY 4.0: https://sketchfab.com/3d-models/t-72b3-f1b3dae02bd1442b94df4c389bc45beb
- T-90M → `t90m.glb`, Quasar, CC BY 4.0: https://sketchfab.com/3d-models/t-90m-with-interior-free-f465e873d8d0468abd5d84b1ecc22f19
- M1A1 → `abrams_m1a1_free.glb`, Quasar, CC BY 4.0: https://sketchfab.com/3d-models/abrams-m1a1-free-1b4a0b196df14e67bce38ed6fef7d944
- Leopard 2A6 → `leopard_2_a6.glb`, buh, CC BY 4.0: https://sketchfab.com/3d-models/leopard-2-a6-7cb23d5322df4b409a880de635826067

The M1A1 and Leopard GLBs were previously received as Gmail attachments, but the current file connector cannot expose their binary bytes for repository import. The two Russian tank model binaries also still need to be supplied/downloaded. The build now hard-fails if any of the four GLBs is missing; it will not fall back to the generic tank or a procedural primitive.

### Additional vehicle library
- Vinish.dev 8x8 armoured carrier, 4x4 patrol vehicle and 6x6 cargo truck.
- Original generic designs, not replicas of real military models.
- CC BY 4.0; attribution is recorded in assets/ASSET_CREDITS.md.
- The 8x8 carrier is assigned to APC deployment; the patrol vehicle and truck are packaged as additional assets.

### Weapon library
- Vinish.dev pistol, assault rifle, submachine gun, pump shotgun, sniper rifle, rocket launcher, hand grenade and combat knife.
- Generic original designs, not copies of named real firearms.
- CC BY 4.0; attribution is recorded in assets/ASSET_CREDITS.md.
- Included in the project asset library and imported by Godot CI. Existing faction weapon profiles and procedural first-person viewmodels remain active until each GLB has passed hand alignment, animation, sight alignment and firing/reload visual tests.

## Real-world tank candidates still pending

### M1A1 Abrams
- User emailed abrams_m1a1_free.glb; Gmail attachment existence was confirmed, but the connector cannot extract this GLB attachment.
- Public candidate: https://sketchfab.com/3d-models/abrams-m1a1-free-1b4a0b196df14e67bce38ed6fef7d944 (Quasar, about 29k triangles, CC BY).
- Not yet obtained or imported.

### Leopard 2A6
- User emailed leopard_2_a6 (1).glb; Gmail attachment existence was confirmed, but the connector cannot extract this GLB attachment.
- Public candidate: https://sketchfab.com/3d-models/leopard-2-a6-7cb23d5322df4b409a880de635826067 (buh, about 119.8k triangles, CC BY).
- Alternative download page: https://aizity.com/assets/free-3d-model-download/leopard-2-a-6-3d-model (GLB advertised at 14 MB; page notes editorial/personal use and separate brand permission for commercial games).
- Alternative FBX/Blender package: https://nekis5-3d.itch.io/leopard-2a6-3d-model (3.9 MB ZIP, no textures; page states personal and commercial use allowed).
- Not yet obtained or imported.

## Integration gates
1. Keep the current tank collision shape independent from imported visual meshes.
2. Validate hull bounds, node names, pivots, orientation and scale after Godot import.
3. Test turret traverse, gun elevation, tracks/wheels, hatches and crew camera separately.
4. Preserve the requested moderate 1.5x visual scale; do not apply the earlier rejected 3x enlargement.
5. Run Godot headless import/runtime tests and Android export before distributing a new APK.
6. Do not claim an emailed or public model has been integrated until its binary file is downloaded, validated and present in the build artifact.


## Preferred real tank models selected for the next import pass

These are the preferred candidates after comparing model identity, polygon count and stated license. They are selected for compatibility testing, not yet integrated binaries.

### M1A1 Abrams — preferred: Quasar
- Model: https://sketchfab.com/3d-models/abrams-m1a1-free-1b4a0b196df14e67bce38ed6fef7d944
- Exact model label: Abrams M1A1 [Free], by Quasar.
- About 29,000 triangles; CC BY attribution license.
- Why selected: correct M1A1 identity and moderate triangle count, making it a better mobile candidate than multi-million-polygon PBR scans.
- Import checks still required: downloadable archive access, texture completeness, hull/turret/gun node pivots, scale and Godot GLB conversion.

### Leopard 2A6 — preferred: buh
- Model: https://sketchfab.com/3d-models/leopard-2-a6-7cb23d5322df4b409a880de635826067
- Exact model label: Leopard 2 A6, by buh.
- About 119,800 triangles; CC BY attribution license.
- Why selected: correct Leopard 2A6 identity, game-oriented mesh and moderate texture guidance (author recommends 2K maps).
- Import checks still required: downloadable archive access, texture completeness, separate turret/gun pivots, scale and Godot GLB conversion.

The two candidates above are preferred over the AiZity converted Leopard download for a game build because the Sketchfab source is explicitly CC BY 4.0; AiZity's page also carries editorial/personal-use wording and asks for separate brand permission for commercial games. Do not substitute the AiZity copy into a distributable build without resolving that restriction.


## Weapon GLB integration status — 2026-12-26

The following imported weapon models are now selected by the live infantry weapon profile and attached to the soldier's right-hand bone socket. The left support hand is driven by SkeletonIK3D toward a per-model fore-end anchor.

| In-game profiles | Imported model | Calibration |
|---|---|---|
| AK-12, AK-74M, M4A1, HK416, SCAR-L, RPK-16, VSS, G36, AUG | `weapon-assault-rifle.glb` | 1.00×; right grip near (0, 0.12, -0.075); support near (0, 0.22, 0.28) |
| MP5 | `weapon-submachine-gun.glb` | 1.00×; right grip near (0, 0.105, -0.065); support near (0, 0.17, 0.17) |
| SVD, M110 | `weapon-sniper-rifle.glb` | 0.86×; right grip near (0, 0.075, -0.18); support near (0, 0.17, 0.30) |

- GLB axis inspection confirms these selected long guns have the barrel along local +Z; the game mount rotates them so the muzzle points forward along the soldier/camera -Z axis.
- Third-person right-hand fingers use a closed grip pose and are transformed from the actual weapon grip anchor. Left support hand uses a model-specific IK target.
- First-person viewmodels now instantiate the same imported GLBs and include matching right/left hands and forearms.
- The smoke test now requires the imported model, right-hand grip anchor, closed-grip metadata, active left-arm IK and first-person two-hand viewmodel nodes.
- This is a structural and coordinate-calibration pass. Headless tests cannot prove pixel-perfect hand/mesh clearance on a physical phone; final visual confirmation still requires an in-game screenshot or device capture.
- PKM, M249 and MG3 still use the generic assault-rifle GLB as a temporary visual placeholder; the current asset set has no dedicated LMG model, so these profiles are not yet visually accurate machine guns.
- Pistol, pump shotgun, rocket launcher, grenade and knife GLBs remain packaged library assets; the current faction loadout does not yet expose those as selectable profiles.
