# MicroSonarGame — Godot Implementation Summary

**Project Path:** `MicroSonarGame/`  
**Engine & Renderer:** Godot `4.x` (`config/features = PackedStringArray("4.7", "Mobile")`, `renderer/rendering_method = "mobile"`)  
**Target Viewport:** `1080 × 1920` portrait (`canvas_items` stretch, nearest-neighbour texture filter `default_texture_filter = 0`)  
**Integration Mode:** Standalone mock-driven development (Android native plugin bridge intentionally deferred)

---

## 1. Architecture & Scene Flow

`MicroSonarGame` is structured around **6 AutoLoad singletons** (`project.godot`), modular scene controllers, and a strict separation between **acoustic sensing data**, **gameplay interpretation**, **abstract map generation**, and **tilemap rendering**:

```text
AcousticData (v1.0.0 contract Resource)
   ▲
   │ MockAcousticProvider (10 profiles in data/acoustic_profiles.json)
   │ [Future: Android GodotPlugin JSON payload -> AcousticManager.load_from_dict()]
   ▼
AcousticManager (AutoLoad)
   ▼
AcousticInterpreter.to_dungeon_params()
   ├── Computes confidence_score (0.0–1.0) & confidence_tier (low/medium/high)
   ├── Assigns provisional category (REFLECTIVE | DAMPENED | OPEN_WEAK | UNCERTAIN)
   └── Blends parameters toward neutral defaults by confidence
   ▼
DungeonProfile (Resource)
   ▼
DungeonGenerator.build_map_data()  ──▶  DungeonMapData (pure data, tile-set agnostic)
   │                                           │
   ├── RoomGenerator (non-overlapping rooms)   ├── DungeonRenderer (TileMapLayer + theme tints)
   └── CorridorGenerator (Prim's MST + loops)  └── ResourceSpawner (profile-weighted pickups)
```

### AutoLoad Singletons (`scripts/managers/`)
| Singleton | Script | Responsibility |
|---|---|---|
| `GameManager` | `scripts/managers/GameManager.gd` | Central state machine (`MAIN_MENU`, `SCAN_SCREEN`, `GENERATING_DUNGEON`, `IN_DUNGEON`, `PAUSED`, `GAME_OVER`) and scene transitions |
| `AcousticManager` | `scripts/managers/AcousticManager.gd` | Holds active `AcousticData`, runs mock scans (`run_mock_scan`), and exposes `load_from_dict(payload)` for future Android JSON input |
| `InventoryManager` | `scripts/managers/InventoryManager.gd` | Tracks raw materials (`items`) and crafted items (`crafted_items`) separately; persists to `user://inventory_save.json` |
| `CraftingManager` | `scripts/managers/CraftingManager.gd` | Validates recipe ingredients, deducts raw materials, and stores crafted outputs |
| `QuestManager` | `scripts/managers/QuestManager.gd` | Tracks the active objective, listens to `InventoryManager.inventory_changed`, and consumes required items on `submit_current_objective()` |
| `StoryManager` | `scripts/managers/StoryManager.gd` | Drives 5 sequential story stages (`data/story.json`), advancing on `quest_completed` and saving to `user://story_save.json` |

### Scenes (`scenes/`)
- `Main.tscn` (`scripts/Main.gd`) — Entry scene redirecting deferred to `MainMenu.tscn`.
- `MainMenu.tscn` (`scripts/ui/MainMenuUI.gd`) — Title screen (**Scan Room & Play**, **Quick Play (Mock Scan)**, **Quit**).
- `ScanScreen.tscn` (`scripts/ui/ScanScreenUI.gd`) — Profile selector dropdown populated from `MockAcousticProvider`, executes mock scan, displays `AcousticInterpreter.environment_description()`, and transitions into `Dungeon.tscn`.
- `Dungeon.tscn` (`scripts/dungeon/DungeonScene.gd`) — Hosts `FloorLayer`, `WallLayer`, `DecorationLayer` (`TileMapLayer`), `DungeonGenerator`, `ResourceSpawner`, `Resources`, `ExitPortal` (`Area2D`), `Entities`, and UI overlays (`HUDLabel`, `DebugPanel`, `ObjectivePanel`, `InventoryLabel`, `CraftingPanel`, buttons).
- `Player.tscn` (`scripts/player/Player.gd`) — `CharacterBody2D` (`speed = 96.0`, `max_health = 100`), 4-directional idle/walk animations (`Swordsman_lvl1`), 8-directional movement (`WASD` / arrow keys), pickup interaction (`E` / `ui_accept`), and `Camera2D`.
- `ResourceNode.tscn` (`scripts/resources/ResourcePickup.gd`) — Collectible `Area2D` pickup with proximity interaction.
- `scenes/UI/` — `HUD.tscn`, `PauseMenu.tscn`, `CraftingPanel.tscn`.

---

## 2. Data Contract Integration (`v1.0.0`)

`MicroSonarGame` implements the Android-to-Godot JSON schema defined in `ACOUSTIC_DATA_CONTRACT.md` and `contract/acoustic_data_contract.schema.json`:

- **`AcousticData.gd`** (`scripts/acoustic/AcousticData.gd`): Maps every section of contract `v1.0.0` (`scan_status`, `signal_quality`, `dsp_features`, `acoustic_characteristics`, `ml_estimates`, and `game_profile`) via `from_dict(d: Dictionary) -> bool`.
- **Reliability & Safety Gates**:
  - `is_failed()` checks `outcome == "failure"` (e.g., `SILENT_MIC`, `NO_REFLECTION`).
  - `is_valid()` checks `outcome == "success" and is_reliable`.
  - `dims_plausible` gates ML dimension trust, and `ML_DISCLAIMER` is preserved in code.
- **Mock Acoustic Profiles (`data/acoustic_profiles.json`)**: Loaded by `MockAcousticProvider.gd`, containing 10 contract-compliant profiles (`tight_corridor`, `standard_room`, `large_hall`, `vast_cavern`, `failed_scan`, `low_confidence`, `reflective`, `dampened`, `open_weak`, `uncertain`).

---

## 3. Acoustic Interpretation & Procedural Dungeon Generation

### `AcousticInterpreter.gd`
1. **Confidence Scoring (`_compute_confidence_score`)**: Starts at `1.0` and applies penalties for clipping (`clipping_percent > 1.0`), direct-path bleed-through (`peak_is_at_start`), truncated RT60 tail (`rt60_clipped`), weak mic peak (`< 0.05` / `< 0.02`), and scan warnings.
2. **Provisional Gameplay Categories**:
   - `REFLECTIVE` (`rt60_seconds >= 0.70`, adequate signal): `11` rooms, `1.25×` map scale, `corridor_width = 2`, `room_shape_variation = 0.65`, `extra_loop_chance = 0.40`, `geometric` crate obstacles, cool slate tint (`reflective` theme).
   - `DAMPENED` (`rt60_seconds < 0.70`, adequate signal): `6` rooms, `0.90×` map scale, `corridor_width = 2`, `extra_loop_chance = 0.05`, `obstacle_density = 0.34`, `organic` barrel obstacles, warm muted tint (`dampened` theme).
   - `OPEN_WEAK` (`mic_peak_amplitude < 0.08` or `correlation_peak_amplitude < 35.0`): `8` rooms, `corridor_width = 4`, `extra_loop_chance = 0.55`, `obstacle_density = 0.08`, `sparse` obstacles (`open_weak` theme) — avoids inferring a large physical space from a weak microphone signal.
   - `UNCERTAIN` (failed scan, unreliable RT60, or `confidence_score < 0.40`): neutral defaults (`7` rooms, `corridor_width = 3`, `1.0×` scale, `uncertain` theme).
3. **Confidence Blending (`to_dungeon_params`)**: Blends target parameters toward neutral defaults via `lerpf` weighted by `clampf((confidence - 0.35) / 0.65, 0.25, 1.0)`.

### Dungeon Generation Pipeline (`scripts/dungeon/`)
- **`RoomGenerator.gd`**: Places non-overlapping rectangular rooms within `80 × 60` tile bounds (`ROOM_PADDING = 2`, up to `50` attempts per room).
- **`CorridorGenerator.gd`**: Connects all room centers using **Prim's Minimum Spanning Tree** with L-shaped corridors (`_h_segment` / `_v_segment`), then adds optional loop corridors based on `extra_loop_chance`.
- **`DungeonGenerator.gd`**:
  - Carves optional `2 × 2` room corner alcoves when `room_shape_variation > 0.0` (never erasing room centers).
  - Builds 8-connected wall borders around all walkable floor cells.
  - Sets `entrance_cell` at Room `0` center and `exit_cell` at the farthest BFS-reachable room center (`DungeonMapData.find_reachable_cells()`).
  - Places walkable decorations (`crack`, `sack`) and solid obstacles (`crate`, `barrel`) while keeping room centers, entrance, and exit clear.
- **`DungeonRenderer.gd`**: Renders `DungeonMapData` onto `FloorLayer`, `WallLayer`, and `DecorationLayer` using `resources/dungeon_tileset.tres` (`16 × 16` tiles with physics collision polygons on walls and obstacles).

---

## 4. Resources, Crafting, Story & Assets

- **Materials (`data/materials.json`, `MaterialData.gd`, `MaterialDatabase.gd`, `ResourceSpawner.gd`)**: 8 materials (`stone_shard`, `iron_ore`, `echo_quartz`, `glass_shard`, `damp_moss`, `timber_scrap`, `copper_ore`, `amber_resin`) spawned strictly on walkable, BFS-reachable tiles with profile-weighted probabilities.
- **Crafting (`data/recipes.json`, `RecipeData.gd`, `RecipeDatabase.gd`, `CraftingSystem.gd`, `CraftingPanelUI.gd`)**: 4 craftable items (`resonance_prism`, `insulated_charm`, `echo_beacon`, `harmonic_core`).
- **Story (`data/story.json`, `StoryProgression.gd`)**: 5 sequential objectives (`step_1_gather_stone` through `step_5_craft_core`).
- **Assets (`assets/`)**: Pixel-art tilesets (`pixel_dungeon`, `ruins`), crystals, crafting materials, rock props, `Swordsman_lvl1–3` player spritesheets, `Slime1–3` enemy spritesheets, magic/pixel VFX, and RPG UI sheets (`assets/audio/` is currently empty except `.gitkeep`).

---

## 5. Test & Verification Status

### Recorded in Repository (`MicroSonarGame/PROJECT_REPORT.md` & `scripts/tests/DungeonVerificationTest.gd`)
- **`DungeonVerificationTest.gd`** covers:
  - 20 seeds across varying room counts (`4, 7, 12, 18`) verifying non-overlapping rooms, walkable entrance/exit, and full BFS reachability.
  - Profile interpretation, layout differentiation, determinism, and neutral fallbacks across `reflective`, `dampened`, `open_weak`, `uncertain`, and `failed_scan`.
  - `MaterialDatabase` icon loading and 25-seed `ResourceSpawner` reachability/distribution assertions across all 4 profile categories.
  - `InventoryManager` + `CraftingManager` ingredient checks, material deduction, separate `crafted_items` storage, and save/load persistence.
  - `StoryManager` + `QuestManager` stage advancement and persistence.
  - Live `Dungeon.tscn` instantiation, `16×16` tileset check, wall physics collision (`move_and_collide`), resource pickup collection, and 5× consecutive `regenerate_new_seed()` runs.
- `MicroSonarGame/PROJECT_REPORT.md` records `5452 / 5452` checks passed (`TEST_EXIT=0` on Godot `v4.7.2.stable`), `IMPORT_EXIT=0`, and `10/10` schema validation on `acoustic_profiles.json`. *(Note: Godot CLI was not installed/run in the packaging environment itself.)*

---

## 6. Known Gaps Before Android Release

1. **Android ↔ Godot Plugin Bridge:** `ScanSerializer.kt` and the Godot 4 Android plugin (`.aar` + `.gdap` in `addons/`) are not implemented yet.
2. **Mobile Touch Controls:** Gameplay currently relies on keyboard inputs (`WASD`/Arrows, `E`, `C`, `R`, `F3`); virtual joystick and touch action buttons are needed for portrait mobile play.
3. **Gameplay & Audio Polish:** Enemy AI (`Slime1–3`), combat/health mechanics, SFX/music (`assets/audio/`), and `AudioEffectReverb` integration with `DungeonProfile.reverb_level` are pending.
4. **UI Integration & Export:** `HUD.tscn` and `PauseMenu.tscn` need wiring into `Dungeon.tscn`, UI theming with `assets/ui/`, and Android export preset + keystore configuration.
