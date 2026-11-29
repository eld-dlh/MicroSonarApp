# MicroSonar — Project Status, Limitations & Mobile Release Report

**Date:** 2026-11-28  
**Projects Covered:**
- **MicroSonarApp** (`c:\Users\TECQNIO\OneDrive\Documents\GitHub\MicroSonarApp`) — Android / Kotlin acoustic sensing engine & JSON contract
- **MicroSonarGame** (`c:\Users\TECQNIO\OneDrive\Documents\GitHub\MicroSonarApp\MicroSonarGame`) — Godot 4.7.2 (`GDScript`) 2D top-down procedural dungeon game

---

## 1. Executive Summary

Both projects have been structured as **separate, decoupled systems** connected conceptually by a versioned JSON data contract (`v1.0.0`):

1. **MicroSonarApp** handles native Android acoustic emission (`18–22 kHz` log-chirp), microphone capture, matched-filter impulse-response extraction, Schroeder T20 RT60 estimation, quality/failure checks, and experimental ONNX inference.
2. **MicroSonarGame** consumes v1.0.0 payloads from the native Android plugin on Android, or explicitly selected mock profiles during development; it interprets signal quality into provisional gameplay categories and generates seeded dungeons.

The native Android-to-Godot Plugin v2 adapter and AAR packaging are implemented and build. A Godot Android export and physical-device scan have not succeeded in this environment, so the end-to-end bridge is not yet verified.

---

## 2. System Architecture & Data Flow

```text
[MicroSonarApp (Android / Kotlin)]          [MicroSonarGame (Godot 4.x / GDScript)]
  SonarEngine.kt                              MockAcousticProvider.gd (data/acoustic_profiles.json)
        │                                                   │
        ▼                                                   ▼
  GameAcousticApi.kt                          AcousticData.gd (contract v1.0.0 Resource)
        │                                                   │
  ScanSerializer.kt ──JSON──▶ Godot Plugin v2 ──▶ AcousticManager.gd
                                                       │
                                                       ▼
                                              AcousticInterpreter.gd
                                                ├─ Quality & confidence scoring
                                                └─ Provisional category (Reflective / Dampened /
                                                   Open-Weak / Uncertain)
                                                            │
                                                            ▼
                                              DungeonProfile.gd (pure generation parameters)
                                                            │
                                                            ▼
                                              DungeonGenerator.gd ──▶ DungeonMapData.gd
                                                                            │
                                                      ┌─────────────────────┴─────────────────────┐
                                                      ▼                                           ▼
                                              DungeonRenderer.gd                         ResourceSpawner.gd
                                              (TileMapLayer + Theme)                     (data/materials.json)
                                                                                                  │
                                                                                                  ▼
                                              StoryManager.gd ◀── QuestManager.gd ◀── InventoryManager.gd ◀── CraftingManager.gd
                                              (data/story.json)   (active objective)   (materials + crafted)   (data/recipes.json)
```

---

## 3. What Is Done — `MicroSonarApp` (Android Acoustic Engine)

### 3.1 Acoustic Pipeline Reliability
- **Synchronization, Buffer & Audio Effects** (`app/src/main/java/com/example/microsonarapp/SonarEngine.kt`):
  - Playback/recording synchronization improvements and explicit buffer management.
  - Explicit inspection and release of Android audio effects (`AcousticEchoCanceler`, `AutomaticGainControl`, `NoiseSuppressor`) without `AutoCloseable` assumptions.
- **Failure & Quality Gates:**
  - `ScanFailureException` for `SILENT_MIC` (`maxAmp < 0.002f`) and `NO_REFLECTION` (matched-filter peak `< 1e-6`).
  - Quality flags on `RoomMetrics`: `dimsPlausible` (`0.5–50.0 m`), `warnings: List<String>`, `clipping_percent` (`CLIP_WARNING_PERCENT = 1.0f`), `PEAK_AT_START_GUARD_MS = 2.0f` (96 samples at 48 kHz), and `RT60Result.Reliable.rt60Clipped` (`RT60_TAIL_CLIP_MARGIN_MS = 20.0f`).
  - Impulse-response array trimmed from IR peak onwards (`impulseResponse`).
- **Contract Preservation:**
  - `GameAcousticApi.kt` (`GameAcousticProfile`, `EnvironmentTier`) was preserved without breaking changes.

### 3.2 Documentation & Versioned Data Contract (`v1.0.0`)
- **Technical Docs (repo root):**
  - `ARCHITECTURE.md`
  - `ACOUSTIC_PIPELINE.md`
  - `CURRENT_IMPLEMENTATION.md`
  - `KNOWN_LIMITATIONS.md` (20 documented limitations)
  - `DEVELOPMENT_ROADMAP.md`
  - `ACOUSTIC_DATA_CONTRACT.md`
- **Contract Validation (`contract/`):**
  - `contract/acoustic_data_contract.schema.json` — JSON Schema Draft-07 specification.
  - `contract/validate_fixtures.py` — Standalone Python validator.
  - `contract/README.md` — Versioning rules, validation guide, and fixture index.
  - `contract/fixtures/` — 5 validated JSON fixtures (`01_normal_reliable_scan.json` through `05_diagnostic_clipping_warnings.json`).

---

## 4. What Is Done — `MicroSonarGame` (Godot 4.x)

### 4.1 Project Configuration & Scenes
- **`project.godot`**:
  - Godot 4.7.2 target (`config/features` uses the 4.7 feature tag), `mobile` renderer, `1080×1920` portrait viewport (`canvas_items` stretch), and nearest-neighbour texture filtering.
- **Scenes (`scenes/`):**
  - `Main.tscn` (`scripts/Main.gd`) — Deferred boot redirect to `MainMenu.tscn`.
  - `MainMenu.tscn` (`scripts/ui/MainMenuUI.gd`) — Scan Room & Play, Quick Play (Mock Scan), Quit.
  - `ScanScreen.tscn` (`scripts/ui/ScanScreenUI.gd`) — Scrollable mobile scan flow with acoustic-scan explanation, progress, permission/retry states, explicit real/mock provenance, gameplay category/confidence, neutral fallback for unreliable results, and Continue to Dungeon.
  - `Dungeon.tscn` (`scripts/dungeon/DungeonScene.gd`) — `FloorLayer`, `WallLayer`, `DecorationLayer` (`TileMapLayer`), `DungeonRenderer`, `DungeonGenerator`, `ResourceSpawner`, `Resources`, `ExitPortal` (`Area2D`), `Entities`, and UI overlays (`HUDLabel`, `DebugPanel`, `ObjectivePanel`, `InventoryLabel`, `CraftingPanel`, `Debug (F3)`, `Craft (C)`, `New Seed (R)`, `Pause`).
  - `Player.tscn` (`scripts/player/Player.gd`) — `CharacterBody2D`, `12×12` `RectangleShape2D`, `AnimatedSprite2D` (`Swordsman_lvl1` 4-directional idle/walk), `Camera2D` (`3×` zoom, position smoothing).
  - `ResourceNode.tscn` (`scripts/resources/ResourcePickup.gd`) — Collectible `Area2D` with icon sprite and proximity `[E]` prompt.
  - `scenes/UI/HUD.tscn`, `scenes/UI/PauseMenu.tscn`, `scenes/UI/CraftingPanel.tscn` — Modular UI scenes.

### 4.2 Assets Imported (`assets/`)
- `assets/dungeon_tileset/pixel_dungeon/` — `16×16` top-down dungeon sheets (`walls_floor.png`, `Objects.png`, `decorative_cracks_floor.png`, etc.).
- `assets/dungeon_tileset/ruins/` — Standalone ruin props (kept separate from `pixel_dungeon` for style consistency).
- `assets/crystals/` — Crystal prop sprites.
- `assets/materials/crafting/` & `assets/materials/rocks/` — `32×32` material icons and rock props.
- `assets/effects/magic/` & `assets/effects/godot_pixel_effects/` — Sprite effect animations.
- `assets/characters/player/` — `Swordsman_lvl1–3` spritesheets (`64×64` frames).
- `assets/characters/enemies/` — `Slime1–3` spritesheets.
- `assets/ui/` — Pixel-art RPG UI sheets (`Inventory.png`, `Craft.png`, `Buttons.png`, `Icons.png`, etc.).

### 4.3 Acoustic Interpretation & Procedural Dungeon Generation
- **`data/acoustic_profiles.json`:** 10 schema-validated mock profiles (`tight_corridor`, `standard_room`, `large_hall`, `vast_cavern`, `failed_scan`, `low_confidence`, `reflective`, `dampened`, `open_weak`, `uncertain`).
- **`AcousticInterpreter.gd`:**
  - Evaluates measurement quality (`is_valid()`, `clipping_percent`, `peak_is_at_start`, `rt60_clipped`, `mic_peak_amplitude`, `warnings`) to compute `confidence_score` (`0.0–1.0`) and `confidence_tier` (`high`, `medium`, `low`).
  - Maps scans to 4 provisional gameplay categories:
    - `REFLECTIVE` — Higher room count, geometric room shape variation, extra loop corridors, geometric crate pillars, cool slate tint.
    - `DAMPENED` — Fewer compact rooms, tree-like corridors, organic barrel/sack arrangements, warm muted tint.
    - `OPEN_WEAK` — Wider corridors, high loop connectivity, sparse obstacles (explicitly **not** claiming a large physical room from weak signal).
    - `UNCERTAIN` — Neutral default parameters and tint on failed/unreliable/low-confidence scans.
  - Blends parameter shifts toward neutral defaults based on `confidence_score`.
- **`DungeonGenerator.gd` + `DungeonMapData.gd` + `RoomGenerator.gd` + `CorridorGenerator.gd`:**
  - Completely decoupled from `AcousticData` and asset filenames.
  - Non-overlapping room placement (`ROOM_PADDING = 2`), Prim's MST corridor connectivity + optional `extra_loop_chance`, optional `2×2` room corner carving, `entrance_cell` in Room `0`, `exit_cell` in the farthest BFS-reachable room, and safe interior obstacles (never blocking room centers, entrance, or exit).
- **`resources/dungeon_tileset.tres` + `DungeonRenderer.gd`:**
  - `16×16` `TileSet` with physics collision polygons on walls, crates, and barrels.

### 4.4 Resource Collection, Crafting & Continuous Story
- **Resource System:**
  - `data/materials.json` + `MaterialData.gd` + `MaterialDatabase.gd` — 8 placeholder materials (`stone_shard`, `iron_ore`, `echo_quartz`, `glass_shard`, `damp_moss`, `timber_scrap`, `copper_ore`, `amber_resin`) with base weights and per-profile multipliers.
  - `ResourceSpawner.gd` spawns pickups strictly on walkable, BFS-reachable room cells.
  - Player collects nearby pickups via `E` or `ui_accept`.
- **Crafting & Inventory Persistence:**
  - `data/recipes.json` + `RecipeData.gd` + `RecipeDatabase.gd` — 4 placeholder craftable objects (`resonance_prism`, `insulated_charm`, `echo_beacon`, `harmonic_core`).
  - `InventoryManager.gd` separates raw `items` from `crafted_items` and persists both to `user://inventory_save.json`.
  - `CraftingManager.gd` validates ingredients, deducts raw materials, and adds crafted objects to `crafted_items`.
  - `CraftingPanel.tscn` / `CraftingPanelUI.gd` displays recipes, `available / required` counts, and craftability state.
- **Continuous Story & Objectives:**
  - `data/story.json` + `StoryProgression.gd` — 5 sequential stages (`step_1_gather_stone` through `step_5_craft_core`).
  - `QuestManager.gd` tracks the active objective, listens to `InventoryManager.inventory_changed`, and consumes crafted objects on `submit_current_objective()`.
  - `StoryManager.gd` advances stages automatically on `QuestManager.quest_completed` and persists progress to `user://story_save.json`.

---

## 5. Verification & Test Results

| Suite / Command | Scope | Result |
|---|---|---|
| `.\gradlew.bat :acoustic-core:test` | 23 engine tests + 12 serializer/schema tests | **35/35 passed** |
| `.\gradlew.bat :godot-android-plugin:assembleDebug` | Godot 4.7.2 Android Plugin v2 API compilation | **BUILD SUCCESSFUL** |
| `.\gradlew.bat :app:assembleDebug` | Standalone Android app with shared `acoustic-core` | **BUILD SUCCESSFUL** |
| `:godot-android-plugin:packageGodotDebugAars` / `packageGodotReleaseAars` | Bridge + core AARs, including model asset | **BUILD SUCCESSFUL** |
| `python contract/validate_fixtures.py` (`MicroSonarApp`) | 5 contract fixtures vs Draft-07 schema | **5/5 OK (exit 0)** |
| `acoustic_profiles.json` schema check (`MicroSonarGame`) | 10 mock profiles vs Draft-07 schema | **10/10 OK** |
| Godot `v4.7.2.stable` `--headless --import --quit` | Project + all imported assets | **IMPORT_EXIT=0** |
| `DungeonVerificationTest.gd` (Godot headless) | 20+ seeds, 4+1 mock profiles, determinism, BFS reachability, wall physics collision, 5x live regen, 25-seed resource distribution, crafting/deduction/save-load, story progression/save-load | **5452 / 5452 checks passed, 0 failures (`TEST_EXIT=0`)** |

---

## 6. Current Limitations

### Acoustic & Hardware Limitations
1. **Unvalidated acoustic heuristics:** `AcousticInterpreter` thresholds and `SonarEngine` ONNX outputs (`width/length/height`, `material`) are provisional/experimental and not calibrated against ground-truth room measurements.
2. **No physical-device audio tests run yet:** `SonarEngineTest.kt` tests DSP logic on the JVM; real `AudioTrack`/`AudioRecord` latency, OEM AEC/AGC/NS behavior, and speaker-to-mic bleed-through vary by phone and require physical Android testing.
3. **Bridge end-to-end verification pending:** The Godot v2 plugin, serializer, strict payload validation, and explicit mock/device UI now build. No Godot Android export or physical-device scan has succeeded in this environment, so permission and hardware behavior remain unverified.

### Gameplay, UI & Mobile Limitations
1. **Desktop-only controls:** Movement (`WASD`/Arrows), collect (`E`), craft (`C`), regen (`R`), and debug (`F3`) have **no touch UI** (no virtual joystick or mobile action buttons).
2. **No combat, enemies, or hazards:** Slime sprites (`assets/characters/enemies/`) and VFX (`assets/effects/`) are imported but unused; `Player` health/death are stubs.
3. **Basic tile rendering:** `DungeonRenderer` uses 2 wall tiles (`wall_face`, `wall_top`) with color `modulate` tints rather than 16-bit autotiling or biome-specific tilesets.
4. **No audio:** `assets/audio/` is empty; `DungeonProfile.reverb_level` is not yet wired to a Godot `AudioEffectReverb`.
5. **Default Godot UI styling & unwired scenes:** `HUD.tscn` and `PauseMenu.tscn` exist as standalone scenes and are not yet instanced into `Dungeon.tscn`; UI panels do not yet use the Craftpix `assets/ui/` textures.
6. **Placeholder content:** Storyline, 8 materials, and 4 recipes are placeholders; no post-story endgame loop exists.
7. **Headless-only Godot verification:** Interactive windowed playtesting and Android APK testing have not been run yet.

---

## 7. Requirements Remaining to Finish as a Mobile (Android) App

### Phase A — Native Android ↔ Godot Bridge
- [x] Serialize native `RoomMetrics` + `GameAcousticProfile` using contract v1.0.0 and validate successful payloads before emission.
- [x] Build the Godot Android Plugin v2 and `EditorExportPlugin` AAR packaging integration; keep the Godot game independent of acoustic DSP.
- [x] Add runtime microphone permission handling, lifecycle/interruption handling, and an explicitly labeled mock fallback.
- [ ] Install Godot 4.7.2 and its Android Gradle template, complete an Android export, and run the permission/scan flow on a physical device.

### Phase B — Mobile UX & Touch Controls
- [ ] Add a touch virtual joystick / D-pad for player movement on `1080×1920` portrait screens.
- [ ] Add large touch-friendly action buttons for **Collect**, **Craft**, **Submit Objective**, and **Pause**, plus safe-area / notch margins.
- [ ] Theme `MainMenu`, `ScanScreen`, `CraftingPanel`, `ObjectivePanel`, and `PauseMenu` using `assets/ui/` and instance `PauseMenu.tscn` into `Dungeon.tscn`.

### Phase C — Core Gameplay & Audio Polish
- [ ] Implement basic enemy AI/patrols (`Slime1–3`) or environmental hazards so `Player` health, combat, and game-over states are functional.
- [ ] Add SFX (sonar ping, footsteps, pickup, craft, UI clicks) and wire `DungeonProfile.reverb_level` to a Godot `AudioBus` `AudioEffectReverb`.
- [ ] Upgrade `DungeonRenderer` with full wall/corner autotiling and richer room decorations.

### Phase D — Content Finalization & Physical Device Calibration
- [ ] Replace placeholder storyline, materials, and recipes with final game content.
- [ ] Calibrate `AcousticInterpreter` thresholds against real scans recorded across multiple physical Android devices and room types.

### Phase E — Android Export & Release
- [ ] Install Godot 4.7.2 and its Android Gradle export template; configure Godot to use the available Android SDK and JDK.
- [x] Configure the basic Android Gradle preset (package ID, `arm64-v8a`, `RECORD_AUDIO`, and API 28 minimum); a sanitized example is checked in.
- [ ] Complete the Godot export, configure release signing/icons, and run end-to-end playtests on physical Android devices.
