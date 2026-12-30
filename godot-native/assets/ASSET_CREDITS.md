# Third-party model asset credits

This project downloads these model files during the Android build. The source model files are packaged in the generated project ZIP/APK build, not committed as opaque binary blobs to Git.

## CC0 1.0
- Main Battle Tank (generic modern MBT), by tevy.dev. CC0 1.0. Source: https://tevy.dev/models/main-battle-tank

## CC BY 4.0

### Dedicated real-world tank models (pending binary import)
- T-72B3 by MartusMartus7878. Source: https://sketchfab.com/3d-models/t-72b3-f1b3dae02bd1442b94df4c389bc45beb. CC BY 4.0.
- T-90M (With interior) by Quasar. Source: https://sketchfab.com/3d-models/t-90m-with-interior-free-f465e873d8d0468abd5d84b1ecc22f19. CC BY 4.0.
- M1A1 Abrams by Quasar. Source: https://sketchfab.com/3d-models/abrams-m1a1-free-1b4a0b196df14e67bce38ed6fef7d944. CC BY 4.0. User's emailed GLB is the preferred binary.
- Leopard 2A6 by buh. Source: https://sketchfab.com/3d-models/leopard-2-a6-7cb23d5322df4b409a880de635826067. CC BY 4.0. User's emailed GLB is the preferred binary.

These source pages identify the models and their attribution licenses; the corresponding binary GLBs must be present in the repository before the Android build can pass. Do not substitute the previous generic MBT or any procedural tank mesh.

The following are original generic designs by vinish.dev, not copies of real-world vehicle or firearm models. Credit: "Model name" by vinish.dev (https://vinish.dev/free-3d-models/), CC BY 4.0.
- Armoured Carrier 8x8
- Patrol Vehicle 4x4
- Cargo Truck 6x6
- Pistol
- Assault Rifle
- Submachine Gun
- Pump Shotgun
- Sniper Rifle
- Rocket Launcher
- Hand Grenade
- Combat Knife

## Integration notes
- The generic Tevy MBT replaces the previous generic main-battle-tank build input. It is not an M1A1 Abrams or Leopard 2A6.
- Vehicle and weapon GLBs are imported and validated by the Godot build. Weapon GLBs are currently packaged as an asset library; existing in-game weapon viewmodels and faction weapon profiles remain in use until each imported model has passed visual alignment and hand/animation checks.
- The emailed M1A1 Abrams and Leopard 2A6 attachments have not yet been extracted from Gmail, so they are not included here.
