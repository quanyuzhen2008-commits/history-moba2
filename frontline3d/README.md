# FRONTLINE 3D — Prototype 0.1

A mobile-friendly, browser-based 3D tactical battlefield prototype.

## Run
Open `index.html` in a modern browser with internet access. Three.js is loaded from jsDelivr CDN.

## Current prototype
- Orbit camera: drag to rotate, pinch / wheel to zoom.
- Procedural terrain, roads, ruined buildings, sandbag barriers, trees and craters.
- Procedurally assembled 3D infantry and armored vehicles for RU, UA and international volunteer factions.
- Select units from the field list; tap the terrain to issue movement orders.
- Switch to engagement mode and tap an opposing unit for a simple game-only hit/damage demonstration.
- Pause / resume and camera reset.

## Scope and limitations
This is a first visual/gameplay spike, not a finished RTS. Models are primitive procedural stand-ins, not scanned or detailed real-world assets. The factions and setting are represented in a fictional training scenario; no live front-line data is included. Combat is abstract game logic.

## Project isolation
This work lives on branch `frontline3d-prototype` under `/frontline3d/`.
The existing `main` branch and its MOBA 0.10 archive are not modified.
