# 普通前线 v0.101 — Godot Native FPS

This is a separate native-engine migration branch. The existing Three.js/WebView project remains preserved on `frontline3d-prototype`.

## Migration source map

| Existing Three.js feature | Native Godot target |
|---|---|
| GLB models | Imported Godot `.glb` scenes |
| Poly Haven PBR JPG textures | Godot StandardMaterial3D |
| Procedural 720m battlefield | Chunked ArrayMesh/SurfaceTool terrain |
| Crater and trench height functions | GDScript terrain generator |
| Units, movement, selection, combat | Godot Node3D units and native gameplay scripts |
| Strategic / follow / first-person cameras | Camera3D rigs |
| Touch joystick and fire controls | Native Control UI / touch input |

## Current prototype scope

The first migration milestone is a native rendering and startup proof: Godot project, Android export preset, chunked terrain, local GLB imports, camera orbit/zoom, and basic touch movement controls. It is not yet feature-complete: the full Three.js unit AI, combat simulation, loadout, vehicle garage, projectile effects, and all map dressing still need to be ported and tested.

The build workflow downloads the same openly credited GLB/PBR source assets as the WebView project. See `../frontline3d/ASSET_CREDITS.md`.

## Version

Current test version: v0.101. This branch is an independent native Godot FPS test build; the stable Godot branch remains preserved. A successful CI build is not the same as on-device verification.
