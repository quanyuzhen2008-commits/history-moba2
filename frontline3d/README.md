# FRONTLINE 3D — Prototype 0.5: Eastern Europe Battlefield

Android-first Three.js battlefield prototype. The previous MOBA 0.10 project remains isolated and untouched.

## 0.5 battlefield and interface
- Current map name in the UI: **东欧战场地图 / Eastern Europe Battlefield**.
- Main road is straight and aligned to the map axis. Multi-storey 2–4 floor buildings line both sides; additional damaged rural blocks and blast-open buildings are distributed around the road and secondary lanes. Building facades have door openings and walkable ground-floor interiors.
- Trees are now bare, snapped or scorched trunks with broken branches; foliage was removed.
- Shell craters are actual recessed bowl geometry, instanced to reduce draw calls.
- Communication trenches now have a lowered floor, raised earth walls, sandbags on both lips, side-mounted timber revetments, and repeated 90-degree turns. Dugout props are aligned to the trench shoulders rather than the walking centre.
- Terrain presentation and building geometry are batched/instanced. Mobile render budget uses a capped pixel ratio and disables expensive real-time shadow maps; visual trade-off is softer/no dynamic shadows.
- Infantry keeps the original human-like head/torso/arms/legs silhouette and now swings arms and legs while walking.
- Added separate vehicle classes in the selection garage: T-72 main battle tank, BMP-2 infantry fighting vehicle, BTR-80 wheeled armoured personnel carrier, and MT-LB tracked utility armoured vehicle. Tank, IFV and APC are displayed as distinct classes.
- Added a touch virtual joystick for direct movement (no WASD or arrow-key movement controls), firing button, strategic battlefield camera, third-person follow camera and first-person camera.
- Loadout remains available for light/heavy armour, light/heavy helmet, weapon appearance and kit configuration.
- Weapon flash and tracer feedback retained.

## Known limitations
- The first/third-person camera is a prototype follow camera; it is not a full shooter-grade camera/aiming system yet.
- Infantry uses a procedural human rig with limb swing, not the external skeletal GLB animation clip.
- Vehicle geometry for BMP-2 and BTR-80 is a procedural visual prototype; the T-72 still uses the bundled tank model with a fallback.
- Buildings have visible door openings and open interiors, but there is no full collision/navigation system or destructible wall simulation.
- No mobile-device frame-rate test has been performed. The renderer has been simplified to reduce draw calls and GPU load, but actual FPS depends on the device.

## Android build
Three.js and GLB assets are bundled locally. GitHub Actions produces the Android APK artifact.
