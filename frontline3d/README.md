# FRONTLINE 3D — Prototype 0.4

Android-first Three.js battlefield prototype. The previous MOBA project is isolated and untouched.

## 0.4 world and gameplay pass
- Battlefield footprint is now 600 × 600 world units (about 11.1× the previous 180 × 180 ground area); camera far plane, orbit distance, fog and shadow bounds were adjusted for the larger terrain.
- Added long zig-zag trench scenery with earthen cuts, layered sandbags, timber revetments and dugout props. These are stylized game environment assets, not construction instructions.
- Added crop stubble/straw fields, burnt trees, expanded shell craters and multiple blast-damaged rural houses.
- Added direct control for the selected infantry or vehicle using on-screen directional controls or WASD, plus a firing button with muzzle flash/tracer/hit feedback.
- Added tank-crew entry shortcut: selects a friendly tank and switches direct control to the vehicle. The current prototype controls the tank as a whole; individual crew-seat switching and independent turret/track animation remain future work.
- Added a loadout panel for light/heavy armor appearance, light/heavy helmet appearance, weapon silhouette and kit style. Armor choice changes abstract game HP only; it is not a real-world protection rating.
- Combat is abstract game logic in a fictional scenario. No live-frontline data or real-world tactical instructions are included.

## Android build and bundled assets
Three.js and GLB assets are bundled locally. GitHub Actions validates model assets and inspects the APK after build.
