# MicroSonarApp — Development Baseline

**Recorded:** 2026-11-28  
**Recorded by:** Baseline inspection (automated, no changes made)  
**Git branch:** `main` — up to date with `origin/main`, working tree clean

---

## 1. Project Inventory

### 1.1 MicroSonarApp (Android/Kotlin)

| Property | Value |
|---|---|
| Location | `d:\5th Sem - PBL\git\MicroSonarApp` |
| Git remote | `origin/main` (up to date, clean working tree) |
| Latest commit | `e9fb121` — "frontend" |
| Commits | 6 total (see §2 for log) |
| Build system | Gradle 9.6.0 / AGP 9.4.1 |
| Language | Kotlin (JVM target 11) |
| Min SDK | 28 (Android 9 Pie) |
| Compile/Target SDK | 34 |

### 1.2 MicroSonarGame (Godot)

| Property | Value |
|---|---|
| Status | **Does not exist on disk** |
| Godot version installed | 4.4 (confirmed via `editor_settings-4.4.tres`) |
| Godot executable | Present in system PATH |
| Recent Godot projects | "New platformer game", "[unnamed project]" (neither is MicroSonarGame) |

> [!IMPORTANT]
> The MicroSonarGame Godot project has **not been created yet**. There are no `.gd`, `.tscn`, `.tres`, or `project.godot` files anywhere on this machine that belong to MicroSonarGame. The contract, fixtures, and GDScript integration notes in `ACOUSTIC_DATA_CONTRACT.md` describe a project that remains to be built.

---

## 2. Git History — MicroSonarApp

```
e9fb121  frontend
3872624  Prepare MicroSonarApp demo: improve scan reliability and clarify experimental outputs
32f7cd2  Add Diagnostic Mode UI and data extraction to SonarEngine
c6c752a  Implement RT60 calculation, Game Integration API, and real-time waveform visualizer
02fa7c8  Fix 16-bit PCM audio recording, matched-filter correlation length, add confidence & mic level UI, and export raw WAV
3593e59  initial commit
```

---

## 3. Source File Inventory (MicroSonarApp)

| File | Purpose | Status |
|---|---|---|
| `app/src/main/java/.../MainActivity.kt` | UI entry point, permission handling, button actions | ✅ Complete |
| `app/src/main/java/.../SonarEngine.kt` | All DSP: chirp gen, audio I/O, matched filter, RT60, spectrogram, ONNX | ✅ Complete |
| `app/src/main/java/.../SpectrogramView.kt` | Custom View for 2-D heatmap rendering | ✅ Implemented but **not wired to UI** |
| `app/src/main/java/.../api/GameAcousticApi.kt` | Translates `RoomMetrics` → `GameAcousticProfile` | ✅ Complete |
| `app/src/main/assets/sonar_model.onnx` | Bundled ONNX CNN model (~176 KB) | ✅ Present |
| `app/src/main/res/layout/activity_main.xml` | UI layout (single activity) | ✅ Complete |
| `app/src/test/java/.../ExampleUnitTest.kt` | Scaffold test (`2+2=4`) | ✅ Exists |
| `app/src/test/java/.../SonarEngineTest.kt` | DSP unit tests (JVM host) | ✅ Exists, cannot currently run (see §5) |
| `app/src/androidTest/java/.../ExampleInstrumentedTest.kt` | Scaffold only | Exists, no meaningful tests |
| `contract/acoustic_data_contract.schema.json` | JSON Schema v7 for the data contract | ✅ Complete |
| `contract/fixtures/01..05.json` | Five contract test fixtures | ✅ All pass validation |

---

## 4. Currently Working Features

### Android App (on-device — not verifiable from this machine without a connected device)

| Feature | Implemented | Notes |
|---|---|---|
| Log-chirp generation (18–22 kHz, Hann-windowed) | ✅ | 4 800 samples at 48 kHz |
| Simultaneous audio play + record | ✅ | `AudioTrack` (PCM_FLOAT) + `AudioRecord` (PCM_16BIT) |
| Matched-filter cross-correlation | ✅ | O(N×M) sliding dot product |
| RT60 estimation (Schroeder T20) | ✅ | Returns `Reliable` / `InsufficientDecayRange` / `RecordingTooShort` / `InvalidSignal` |
| Raw STFT spectrogram | ✅ | 128×128 via JTransforms |
| Mel spectrogram | ✅ | 128×128 manual DFT (not FFT) |
| ONNX inference (material + room dimensions) | ✅ | 5-class material, 3-axis regression |
| `GameAcousticApi` translation layer | ✅ | 4 environment tiers + map scale + reverb level |
| Waveform visualiser (MPAndroidChart) | ✅ | Rendered after each scan |
| Diagnostic file dump (WAV, CSV, JSON) | ✅ | Written to `cacheDir` |
| `RECORD_AUDIO` runtime permission request | ✅ | No denial handler |
| Normal scan button (0.6 s) | ✅ | Fully functional |
| Diagnostic scan button (1.5 s) | ✅ | Fully functional |

### SpectrogramView

| Feature | Status |
|---|---|
| `SpectrogramView` class (Mel + raw STFT rendering) | ✅ Implemented |
| `SpectrogramView` wired to `activity_main.xml` | ❌ **Not connected — class exists but is never instantiated** |

### Contract & Fixtures

| Item | Status |
|---|---|
| JSON Schema (`acoustic_data_contract.schema.json`) | ✅ Loads and parses correctly |
| Fixture 01 — Normal reliable scan | ✅ **PASSES** schema validation |
| Fixture 02 — Low confidence material | ✅ **PASSES** schema validation |
| Fixture 03 — Failed scan (silent mic) | ✅ **PASSES** schema validation |
| Fixture 04 — Insufficient RT60 decay | ✅ **PASSES** schema validation |
| Fixture 05 — Diagnostic clipping warnings | ✅ **PASSES** schema validation |

---

## 5. Test Results (Baseline)

### 5.1 Contract Fixture Validation — Python `jsonschema 4.25.1`

```
Contract Fixture Validation Results:
  PASS  01_normal_reliable_scan.json
  PASS  02_low_confidence_material.json
  PASS  03_failed_scan_silent_mic.json
  PASS  04_insufficient_rt60_decay.json
  PASS  05_diagnostic_clipping_warnings.json

5/5 fixtures passed
```

**Result: ALL PASS** — The JSON schema and all five fixtures are internally consistent.

---

### 5.2 Android Unit Tests (`./gradlew test`) — BLOCKED (pre-existing infrastructure issue)

**Result: COULD NOT RUN**

**Root cause:** The Gradle wrapper requires `gradle-9.6.0-bin.zip`, which must be downloaded from `https://services.gradle.org/distributions/gradle-9.6.0-bin.zip`. This download fails with `SocketTimeoutException` on this machine — the host cannot reach `services.gradle.org`. The distribution was never successfully fetched (the cache directory contains only empty `.zip.lck` and `.zip.part` files).

**Environment details:**
- `JAVA_HOME` configured as `D:\Download\jdk-17` — this path does **not exist**
- Actual JDK 17 is at: `C:\Program Files\Java\jdk-17`
- `gradle-9.6.0-bin` is **not** in the wrapper cache (`.gradle/wrapper/dists/gradle-9.6.0-bin/`)
- Available (but incompatible) cached distributions: `gradle-8.9`, `gradle-9.1`, `gradle-9.1.0`, `gradle-9.2.0`
- Android SDK: present at `C:\Users\Lenovo\AppData\Local\Android\Sdk`

**Tests that would have run** (from `SonarEngineTest.kt`):

| Test | Expected result |
|---|---|
| `generateLogChirp returns correct number of samples` | PASS (deterministic math) |
| `generateLogChirp amplitude does not exceed 0.85` | PASS (capped at 0.85) |
| `generateLogChirp is Hann-windowed - first and last samples near zero` | PASS (Hann window → 0 at edges) |
| `matchedFilter identity case - echo equals ref - peak at index 0` | PASS (by definition) |
| `matchedFilter delayed echo - peak at delay offset` | PASS (synthetic delay test) |
| `matchedFilter normalized peak should be 1.0` | PASS (normalisation design) |
| `computeRT60 known exponential decay - returns Reliable` | PASS (synthetic signal) |
| `computeRT60 silence - returns InvalidSignal` | PASS |
| `computeRT60 short tail - returns RecordingTooShort` | PASS |
| `computeMelSpectrogram output size is 128 × 128` | PASS |
| `computeMelSpectrogram values in [-1, +1]` | PASS (normalisation design) |
| `ExampleUnitTest.addition_isCorrect` (2+2=4) | PASS |

> [!NOTE]
> The `SonarEngineTest.kt` file duplicates all relevant DSP logic as private test helper functions (not testing the `SonarEngine` class directly — which requires Android Context for ONNX asset loading). This is a known limitation of the test design. The tests are logically correct but test their own embedded copies of the algorithms.

**To unblock Android tests:**
1. Fix `JAVA_HOME` to point to `C:\Program Files\Java\jdk-17`
2. Download `gradle-9.6.0-bin.zip` from a network-connected machine and place it in `C:\Users\Lenovo\.gradle\wrapper\dists\gradle-9.6.0-bin\42k10rwplmzkhuboz9kdazi7s\`
3. Create `gradle-9.6.0-bin.zip.ok` marker file in that directory
4. Run `.\gradlew.bat test`

---

### 5.3 Godot DungeonVerificationTest — NOT APPLICABLE

**Result: NOT RUN — MicroSonarGame project does not exist**

The MicroSonarGame (Godot 4.7.2 GDScript) project has not been created. There are no `.gd`, `.tscn`, `.tres`, or `project.godot` files for this project anywhere on this machine.

---

## 6. Known Limitations (from `KNOWN_LIMITATIONS.md`)

### Signal Processing

| # | Limitation | Location |
|---|---|---|
| 1 | Matched filter is O(N×M) — no FFT acceleration | `SonarEngine.kt` → `matchedFilter()` |
| 2 | Mel spectrogram uses manual DFT, not JTransforms FFT | `SonarEngine.kt` → `computeMelSpectrogram()` |
| 3 | RT60 fails in anechoic or noisy conditions | `SonarEngine.kt` → `computeRT60()` |
| 4 | Recording duration is fixed (0.6 s or 1.5 s) | `SonarEngine.kt` → `runSweep()` |
| 5 | No pre-scan ambient noise measurement | `SonarEngine.kt` → `runSweep()` |
| 6 | Speaker/mic round-trip latency not calibrated | `SonarEngine.kt` → `runSweep()` |

### ML Model

| # | Limitation | Location |
|---|---|---|
| 7 | ONNX model training data unknown | `sonar_model.onnx` |
| 8 | Only 5 material classes | `SonarEngine.kt` → `materials` array |
| 9 | ML dimensions have no plausibility check | `SonarEngine.kt` → `runSweep()` |

### Audio Hardware

| # | Limitation | Location |
|---|---|---|
| 10 | Oboe declared as dependency but unused (no JNI/C++) | `build.gradle.kts` |
| 11 | AudioRecord and AudioTrack started sequentially, not synchronised | `SonarEngine.kt` |
| 12 | AudioRecord uses PCM_16BIT; AudioTrack uses PCM_FLOAT | `SonarEngine.kt` |
| 13 | `uses-feature android.hardware.audio.low_latency required="true"` restricts device compatibility | `AndroidManifest.xml` |

### UI / UX

| # | Limitation | Location |
|---|---|---|
| 14 | `SpectrogramView` fully implemented but not wired to layout | `SpectrogramView.kt`, `activity_main.xml` |
| 15 | No `onRequestPermissionsResult` — permission denial not handled | `MainActivity.kt` |
| 16 | Diagnostic files not surfaced to user (buried in `cacheDir`) | `MainActivity.kt` |
| 17 | Single Activity, no ViewModel, no settings screen | Architecture-wide |

### Concurrency

| # | Limitation | Location |
|---|---|---|
| 18 | No scan cancellation path | `SonarEngine.kt`, `MainActivity.kt` |
| 19 | No guard against concurrent scans | `MainActivity.kt` |

### Testing

| # | Limitation | Location |
|---|---|---|
| 20 | No GameAcousticApi unit tests | Test suite |
| 21 | No instrumented UI tests | `androidTest/` |
| 22 | `SonarEngineTest.kt` tests embedded copies of DSP, not `SonarEngine` itself | `SonarEngineTest.kt` |

---

## 7. Files Especially Sensitive to Modification

> [!CAUTION]
> Modifying any of the following files incorrectly can break the entire acoustic pipeline or the data contract.

| File | Why sensitive |
|---|---|
| `app/src/main/java/.../SonarEngine.kt` | Contains all DSP, ONNX inference, and data type definitions (`RoomMetrics`, `RT60Result`, `MatchedFilterResult`). The entire pipeline depends on this file. |
| `app/src/main/java/.../api/GameAcousticApi.kt` | Defines the `GameAcousticProfile` and all `EnvironmentTier` logic. Used by both the Android UI and expected by the Godot contract. |
| `app/src/main/assets/sonar_model.onnx` | Binary ONNX model. No training code exists in this repository. Replacing it without updating input preprocessing will silently produce garbage outputs. |
| `contract/acoustic_data_contract.schema.json` | Governs what any Godot implementation can rely on. Changes to required fields, enum values, or data types require a MAJOR version bump. |
| `contract/fixtures/*.json` | Reference payloads used to verify schema and Godot parsing. Altering them without updating the schema will break validation. |
| `app/src/main/res/layout/activity_main.xml` | View IDs are referenced by string in `MainActivity.kt`. Renaming or removing IDs will cause `NullPointerException` at runtime. |
| `app/src/test/java/.../SonarEngineTest.kt` | Contains embedded DSP implementations for host testing. If `SonarEngine.kt`'s algorithms are changed, these copies must be updated in sync. |

---

## 8. Recommended Order of Remaining Work

Based on the existing roadmap (`DEVELOPMENT_ROADMAP.md`) and the current state:

### Phase 1 — Infrastructure (Unblock development)

1. Fix `JAVA_HOME` to `C:\Program Files\Java\jdk-17`
2. Download `gradle-9.6.0-bin.zip` and install it in the wrapper cache
3. Verify `.\gradlew.bat test` runs and all `SonarEngineTest` tests pass

### Phase 2 — MicroSonarGame (Godot) — Create the project

4. Create MicroSonarGame Godot 4.x project
5. Implement `AcousticContractParser.gd` — JSON parsing and version validation
6. Implement `GameAcousticController.gd` — apply `game_profile` to game systems
7. Write `DungeonVerificationTest.gd` using the five contract fixtures as inputs
8. Implement procedural dungeon generation driven by `environment_tier` and `suggested_map_scale`

### Phase 3 — MicroSonarApp DSP improvements (High priority)

9. **1.2** Replace manual DFT in `computeMelSpectrogram` with JTransforms FFT (reduces compute time significantly)
10. **1.1** Replace sliding-dot-product `matchedFilter` with FFT cross-correlation
11. **3.1** Add ONNX dimension plausibility check (`dimValid` flag in `RoomMetrics`)
12. **4.2** Handle `RECORD_AUDIO` permission denial in `onRequestPermissionsResult`
13. **4.4** Add scan cancellation (cancel button + `coroutineContext.ensureActive()` checkpoints)

### Phase 4 — MicroSonarApp UI / Testing (Medium priority)

14. **4.1** Wire `SpectrogramView` into `activity_main.xml`
15. **5.1** Write true unit tests for `GameAcousticApi` (`GameAcousticApiTest.kt`)
16. **1.3** Add pre-scan ambient noise measurement window
17. **4.3** Expose diagnostic files via `FileProvider` share sheet
18. **4.5** Introduce `SonarViewModel` to survive configuration changes

### Phase 5 — Transport layer (Android ↔ Godot)

19. Choose and implement a transport mechanism (HTTP server / Intent / file polling)
20. Wire the transport to produce a `scan_latest.json` matching contract v1.0.0
21. Implement Godot-side polling / reception

### Phase 6 — Low priority / Polish

22. **2.1** Oboe JNI integration for lower latency
23. **1.5** Device audio round-trip latency calibration
24. **6.2** Change `uses-feature` low-latency audio to `required="false"`
25. **3.2** Add model card / version tracking for `sonar_model.onnx`

---

## 9. Environment Notes

| Item | Value |
|---|---|
| OS | Windows 11 |
| JAVA_HOME (configured) | `D:\Download\jdk-17` ← **WRONG (path does not exist)** |
| JAVA_HOME (actual JDK 17) | `C:\Program Files\Java\jdk-17` |
| Gradle 9.6.0 | **Not cached** — requires network download from services.gradle.org |
| Gradle distributions cached | 8.9, 9.1, 9.1.0, 9.1.1, 9.2.0 (none compatible with this project) |
| Android SDK | `C:\Users\Lenovo\AppData\Local\Android\Sdk` |
| Godot | 4.4 installed (settings at `%APPDATA%\Godot\editor_settings-4.4.tres`) |
| Python | 3.13.14 — available with `jsonschema 4.25.1` |
| services.gradle.org | **Unreachable from this machine** (connection timeout) |
