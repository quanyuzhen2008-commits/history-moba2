# FRONTLINE 3D — Prototype 0.2

Android-first, browser-rendered 3D tactical battlefield prototype.

## Android build
GitHub Actions downloads and bundles Three.js 0.160.0 and both GLB assets into the APK. AndroidX WebKit serves assets through an HTTPS app-assets origin, allowing ES modules and relative GLB paths to load locally. The installed app does not need to fetch models from a remote host.

## 3D assets and licences
- Infantry Soldier by vinish.dev — CC BY 4.0. Attribution: https://vinish.dev/free-3d-models/soldiers
- Main Battle Tank by 3DAssets.dev — CC0 1.0. Source: https://3dassets.dev/packs/armoured-column-and-field-camp
- Three.js 0.160.0 — MIT licence; bundled from npm.

The build fails if either GLB is missing, has an invalid GLB header, or is implausibly small. A post-build APK inspection verifies that both model files and the local Three.js runtime are packaged.

## Current limitations
- Tank geometry is static; turret/track animation is not implemented yet.
- Infantry idle/walk clips are used when present; aiming, firing and hit reactions are not yet implemented.
- Terrain, roads, ruined buildings, sandbag barriers, trees and craters remain procedural.
- This prototype has not been verified on the user's physical phone. GitHub Actions success is not proof of device runtime success.
- The scenario is fictional and combat is abstract game logic; no live front-line data is included.

## Project isolation
This work lives on branch `frontline3d-prototype` under `/frontline3d/`. The existing MOBA 0.10 project is not modified.


## 0.3 London battlefield pass
- Battlefield footprint expanded from 100 m to 180 m; road, rubble, trees and crater distribution expanded with it.
- Fog starts farther from the camera and ends beyond the expanded map edge, keeping the London skyline readable.
- Infantry are now custom-built riflemen with AK-pattern visual props and visible faction shoulder bands; the previous binocular-carrying character asset is no longer used for infantry rendering.
- Tank GLB is normalized from its measured bounds to a 7.4 m footprint instead of a fixed tiny scale; a larger detailed tank fallback remains available.
- Faction identifiers: RU red shoulder tape, UA yellow tape, IF pale tape. These are game readability markers, not claims about real-world insignia.
