# FRONTLINE 3D — Prototype 0.2

A mobile-friendly, browser-based 3D tactical battlefield prototype.

## Run
Open `index.html` in a modern browser with internet access. Three.js and selected GLB assets load from public CDNs.

## Real 3D assets now integrated
- Infantry: rigged GLB by vinish.dev, with idle/walk animation clips. Team colors are tinted at runtime.
- Main battle tank: original CC0 GLB asset from 3DAssets.dev, scaled and tinted for the factions.
- If a remote asset cannot load, the previous procedural placeholder remains as a fallback.
- Terrain, roads, ruined buildings, sandbag barriers, trees and craters remain procedural.

## Asset credits and licences
- Infantry Soldier by vinish.dev — CC BY 4.0: https://vinish.dev/free-3d-models/soldiers
- Main Battle Tank, 3DAssets.dev — CC0 1.0: https://3dassets.dev/packs/armoured-column-and-field-camp

## Current limitations
- Tank geometry is static; turret/track animation is not implemented yet.
- The infantry GLB has idle/walk clips; aiming, firing, hit reactions and squad-specific gear are not yet implemented.
- Remote assets require internet access on first load. This prototype has not yet been verified on the user's phone.
- The scenario is fictional and combat is abstract game logic; no live front-line data is included.

## Project isolation
This work lives on branch `frontline3d-prototype` under `/frontline3d/`.
The existing `main` branch and its MOBA 0.10 archive are not modified.
