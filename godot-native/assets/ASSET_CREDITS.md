# Third-party model asset credits

This project downloads these model files during the Android build. The source model files are packaged in the generated project ZIP/APK build, not committed as opaque binary blobs to Git.

## CC0 1.0
- Main Battle Tank (generic modern MBT), by tevy.dev. CC0 1.0. Source: https://tevy.dev/models/main-battle-tank

## CC BY 4.0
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
