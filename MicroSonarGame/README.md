# MicroSonarGame

A procedural 2D top-down dungeon game whose layout and atmosphere adapt to
acoustic characteristics measured by **MicroSonarApp** (a companion Android app).

## Project layout

```
MicroSonarGame/
├── project.godot           Godot 4.x project file
├── scenes/                 All .tscn scene files
│   ├── Main.tscn           Boot entry point
│   ├── MainMenu.tscn       Title screen
│   ├── ScanScreen.tscn     Mock / real scan flow
│   ├── Dungeon.tscn        Generated dungeon host
│   ├── Player.tscn         Player character
│   └── UI/                 HUD, PauseMenu
├── scripts/
│   ├── managers/           AutoLoad singletons (GameManager, AcousticManager, …)
│   ├── acoustic/           AcousticData, AcousticInterpreter, MockAcousticProvider
│   ├── dungeon/            DungeonGenerator, DungeonProfile, RoomGenerator, CorridorGenerator
│   ├── player/             Player controller
│   ├── ui/                 UI controllers
│   ├── resources/          MaterialData, ResourceSpawner (stubs)
│   ├── crafting/           RecipeData, CraftingSystem (stubs)
│   └── story/              StoryProgression (stub)
├── assets/
│   ├── sprites/            Player and item sprites (placeholder icon included)
│   ├── tiles/              TileSet assets
│   ├── characters/         NPC sprites
│   └── audio/              SFX and music
├── data/
│   ├── acoustic_profiles.json   Ten v1.0.0 mock profiles
│   └── test_scans/              Copy real scan JSON fixtures here for manual testing
└── addons/
    └── MicroSonarAcousticBridge/ Godot Android Plugin v2 export integration
```

## Getting started

1. Install **Godot 4.7.2** for the Android bridge target (download from https://godotengine.org).
2. Open Godot → **Import** → select this folder's `project.godot`.
3. Press **F5** to run. The main menu appears immediately.
4. Click **Quick Play (Mock Scan — Simulated)** to generate a dungeon with the
   default `standard_room` profile; this is not a microphone measurement.
5. Click **Scan Room & Play** to open the scan screen. Android builds with the
   plugin can request a real microphone scan; **Run Mock Scan** explicitly
   selects one of the bundled simulated profiles.

## Android bridge build

From the repository root, build the shared core tests and package both plugin
AARs with:

```powershell
.\gradlew.bat :acoustic-core:test :godot-android-plugin:packageGodotDebugAars :godot-android-plugin:packageGodotReleaseAars
```

Build the standalone Android app independently with
`.\gradlew.bat :app:assembleDebug`.
The Godot Android export requires Godot 4.7.2, its Android Gradle export
template, the Android SDK, and the Android preset in `export_presets.cfg`.
The preset targets Android API 28+, matching the acoustic-core AAR minimum SDK.
Because Godot export presets are ignored locally, copy
`export_presets.example.cfg` to `export_presets.cfg` before exporting.
See [`../INSTALLATION_AND_BUILD.md`](../INSTALLATION_AND_BUILD.md) for SDK setup,
debug/release signing, and export commands.
Building the plugin AARs does not verify a Godot export or a device scan. See
[`ANDROID_BRIDGE_PLAN.md`](./ANDROID_BRIDGE_PLAN.md) for the integration test
matrix and current verification limits.

## Mock acoustic profiles

| Key | Tier | RT60 | Dungeon effect |
|---|---|---|---|
| `tight_corridor` | TIGHT_CORRIDOR | 0.18 s | 4 rooms, narrow corridors, dense obstacles |
| `standard_room` | STANDARD_ROOM | 0.42 s | 7 rooms, medium corridors |
| `large_hall` | LARGE_HALL | 0.95 s | 12 rooms, wide corridors, sparse obstacles |
| `vast_cavern` | VAST_CAVERN | 1.31 s | 18 rooms, very wide corridors |
| `failed_scan` | — | — | Fallback dungeon (default params) |
| `low_confidence` | STANDARD_ROOM | 0.58 s | Standard dungeon, low ML material confidence |

The dropdown also includes `reflective`, `dampened`, `open_weak`, and `uncertain`
profiles for gameplay-category verification.

## Architecture

- **MicroSonarApp** (Android / Kotlin) — acoustic sensing and versioned JSON.
- **MicroSonarGame** (Godot 4 / GDScript) — game logic/rendering and the v2
  Android plugin adapter; Kotlin remains the measurement source.
- Communication follows the v1.0.0 JSON schema in
  [`../contract/acoustic_data_contract.schema.json`](../contract/acoustic_data_contract.schema.json).

## Development status

| Module | Status |
|---|---|
| Project structure | ✅ Complete |
| Main menu | ✅ Functional |
| Scan screen (device + explicit mock) | ✅ Implemented; Android export/device scan not yet verified |
| Dungeon generation | ✅ Functional (BSP-lite rooms + L-shaped corridors) |
| Player movement | ✅ Functional (8-directional, WASD / arrows) |
| AcousticData resource | ✅ Strict v1.0.0 payload validation |
| MockAcousticProvider | ✅ Complete (10 profiles) |
| AcousticInterpreter | ✅ Complete |
| Inventory / Crafting / Quest / Story | 🔲 Stubbed only |
| Tileset / sprites | 🔲 Placeholder icon only |
| Android plugin bridge | ✅ Plugin/core AARs build; Godot export and physical-device scan remain unverified |
| Combat / AI | 🔲 Not started |

## Next steps

1. Complete Godot 4.7.2 Android export and physical-device scan verification.
2. Verify permission denial, interruption, timeout, and mock fallback on device.
3. Implement basic enemy AI/patrols and remaining gameplay polish.
