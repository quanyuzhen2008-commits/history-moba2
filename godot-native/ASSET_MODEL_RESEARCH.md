# Vehicle model asset research — 2026-12-26

This is a candidate list, not a claim that these files have already been imported into the game. Verify the current download, license, texture package, hierarchy, pivot/origin, and Android performance before replacing runtime assets.

## M1A1 Abrams

- Sketchfab: https://sketchfab.com/3d-models/abrams-m1a1-free-1b4a0b196df14e67bce38ed6fef7d944
- Creator: Quasar.
- Search listing reports 29k triangles and a Creative Commons Attribution license.
- This is the first low-cost candidate to inspect. Download/import is still pending; preserve creator attribution in ASSET_CREDITS.md if used.
- Alternative: https://www.artstation.com/marketplace/p/Bn9Mx/tank-m1a1-base-mesh-free-free-low-poly-3d-model (FBX/OBJ listed; standard-use license terms apply).

## Leopard 2A6

- Sketchfab: https://sketchfab.com/3d-models/leopard-2-a6-7cb23d5322df4b409a880de635826067
- Creator: buh.
- Search listing reports 119.8k triangles and a Creative Commons Attribution license; creator notes game optimization and recommends reducing textures to 2048px.
- Free itch.io candidate: https://nekis5-3d.itch.io/leopard-2a6-3d-model
- The itch.io package is listed as a 3.9 MB ZIP containing Blender and FBX files, optimized geometry, but no textures; its page states personal and commercial use allowed.
- Download/import is still pending. The no-texture model needs project PBR materials before it can replace the current vehicle.

## Integration gates

1. Keep the current runtime GLB as a fallback until each candidate passes import.
2. Check hull, turret, gun, tracks, road wheels, hatches, optics, and all material slots separately.
3. Confirm turret and gun pivots are independent and animate correctly.
4. Normalize model units/origin and keep the requested 3x prototype size consistent with collision and crew attachment points.
5. Verify infantry hand sockets and support-hand IK on the imported soldier skeleton.
6. Run Godot headless import/runtime smoke tests and Android export before shipping.

No third-party model is copied into the repository by this research note. Attribution and the exact license text must be included before any asset is shipped.
