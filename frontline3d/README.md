# FRONTLINE 3D — Prototype 0.4

Android-first Three.js battlefield prototype. The previous MOBA project is isolated and untouched.

## 0.4 world and gameplay pass
- Battlefield ground is 720 × 720 world units, 16× the 180 × 180 ground area in 0.3. The camera far plane, orbit range, fog and shadow bounds are sized for the larger terrain.
- Added stylized zig-zag trench scenery with earthen cuts, layered sandbags, timber revetments and dugout props. These are visual game assets, not construction instructions.
- Added crop-stubble fields (instanced for mobile performance), burnt trees, 240 shell craters and several blast-damaged rural houses.
- Added direct control for the selected infantry or vehicle using on-screen directional controls or WASD, plus a firing button with muzzle flash/tracer/hit feedback.
- Added a tank-crew entry shortcut: selects a friendly tank and switches direct control to the vehicle. A visible tank crew avatar can be switched into separately controllable crew mode while the vehicle stays still; switching back controls the whole vehicle. Independent turret/track animation remains future work.
- Added a loadout panel for light/heavy armor appearance, light/heavy helmet appearance, weapon silhouette and kit style. Armor choice changes abstract game HP only; it is not a real-world protection rating.
- Combat is abstract game logic in a fictional scenario. No live-frontline data or real-world tactical instructions are included.

## Android build and bundled assets
Three.js and GLB assets are bundled locally. GitHub Actions validates model assets and inspects the APK after build.
