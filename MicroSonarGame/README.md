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
│   ├── acoustic_profiles.json   Six mock profiles (tight_corridor → failed_scan)
│   └── test_scans/              Copy real scan JSON fixtures here for manual testing
└── addons/                 Reserved for future Godot plugins
```

## Getting started

1. Install **Godot 4.3** or later (download from https://godotengine.org).
2. Open Godot → **Import** → select this folder's `project.godot`.
3. Press **F5** to run. The main menu appears immediately.
4. Click **Quick Play (Mock Scan)** to generate a dungeon with the default
   `standard_room` acoustic profile.
5. Click **Scan Room & Play** to open the scan screen and choose any of the
   six built-in mock profiles.

## Mock acoustic profiles

| Key | Tier | RT60 | Dungeon effect |
|---|---|---|---|
| `tight_corridor` | TIGHT_CORRIDOR | 0.18 s | 4 rooms, narrow corridors, dense obstacles |
| `standard_room` | STANDARD_ROOM | 0.42 s | 7 rooms, medium corridors |
| `large_hall` | LARGE_HALL | 0.95 s | 12 rooms, wide corridors, sparse obstacles |
| `vast_cavern` | VAST_CAVERN | 1.31 s | 18 rooms, very wide corridors |
| `failed_scan` | — | — | Fallback dungeon (default params) |
| `low_confidence` | STANDARD_ROOM | 0.58 s | Standard dungeon, low ML material confidence |

## Architecture

- **MicroSonarApp** (Android / Kotlin) — acoustic sensing only. Not modified here.
- **MicroSonarGame** (Godot 4 / GDScript) — game only. No Android plugin yet.
- Communication will use the JSON data contract defined in
  `MicroSonarApp/ACOUSTIC_DATA_CONTRACT.md`.

## Development status

| Module | Status |
|---|---|
| Project structure | ✅ Complete |
| Main menu | ✅ Functional |
| Scan screen (mock) | ✅ Functional |
| Dungeon generation | ✅ Functional (BSP-lite rooms + L-shaped corridors) |
| Player movement | ✅ Functional (8-directional, WASD / arrows) |
| AcousticData resource | ✅ Complete (matches contract v1.0.0) |
| MockAcousticProvider | ✅ Complete (6 profiles) |
| AcousticInterpreter | ✅ Complete |
| Inventory / Crafting / Quest / Story | 🔲 Stubbed only |
| Tileset / sprites | 🔲 Placeholder icon only |
| Android plugin bridge | 🔲 Not started (intentional) |
| Combat / AI | 🔲 Not started |

## Next steps

1. Add a TileSet to Dungeon.tscn so rooms are visible in-engine.
2. Add a player sprite sheet to Player.tscn.
3. Implement `ResourceSpawner` to scatter pickups in rooms.
4. Implement `InventoryManager` UI panel.
5. Create the Android bridge plugin to receive real scan JSON.
