# Native Android acoustic bridge plan

## Findings

- The game project opts into Godot 4.7 (`config/features`); its verification
  scripts and project report explicitly target Godot 4.7.2. No Godot executable
  or installed Android Gradle export template is available in this environment.
- Godot 4.7 supports Android Plugin v2: an Android library extending
  `GodotPlugin`, signal declarations through `getPluginSignals()`, and
  `@UsedByGodot` on callable methods. The editor discovers/packages the AAR
  through an enabled `@tool` `EditorExportPlugin` declared in `plugin.cfg`.
  The Godot 4.7.2 API source confirms the permission callback and pause/resume/
  destroy hooks used by the adapter. v2 requires Gradle-based Android export;
  there is no v1 `.gdap` file.
- The exact Android dependency `org.godotengine:godot:4.7.2.stable` is published
  on Maven Central. The repo's `config/features` says 4.7 (patch-level export
  settings are not present), so the plugin will pin 4.7.2 to match the stated
  game/test target. The Android preset selects Gradle export,
  requests RECORD_AUDIO, and sets `gradle_build/min_sdk` to 28 to match the
  acoustic-core/plugin AARs. Its package ID has been corrected to
  `com.microsonargame`; a sanitized `export_presets.example.cfg` is checked in
  because Godot's local `export_presets.cfg` is ignored. The Android Gradle
  template is not installed.
- The existing Kotlin sources and `sonar_model.onnx` have already been moved
  into the reusable `:acoustic-core` Android library. Both `:app` and the
  Godot plugin depend on that module, keeping a single measurement engine.
- `:acoustic-core` and `:godot-android-plugin` already exist. The missing
  `android-library` version-catalog alias has been added. The Godot export
  addon now packages the bridge and core AARs separately and resolves their
  runtime Maven dependencies.
- `AcousticManager` now selects device or mock scans explicitly, validates the
  v1.0.0 payload before interpretation, and records the result source. The scan
  screen distinguishes real microphone results from simulated profiles and
  leaves mock mode available after permission denial or device errors.
- `AcousticManager.load_from_dict()` requires an explicit `REAL` or `MOCK`
  source, and `get_current_data()` no longer substitutes a mock when no result
  exists. The headless bridge test covers those provenance guarantees.
- The Kotlin plugin validates every success payload before `scan_completed`.
  The engine still uses a bounded blocking AudioRecord capture; cancellation
  remains unsupported, and recorder/player resources now release on both
  success and exceptional paths.

## Current validation status

- `:acoustic-core:test` passed: 35 tests (12 serializer and 23 engine tests),
  including schema/fixture validation and strict contract-boundary rejection.
- `:godot-android-plugin:assembleDebug` compiled against the pinned
  `org.godotengine:godot:4.7.2.stable` API.
- `:app:assembleDebug`, `:godot-android-plugin:packageGodotDebugAars`, and
  `:godot-android-plugin:packageGodotReleaseAars` succeeded.
- The game export preset has Gradle export enabled, requests `RECORD_AUDIO`,
  targets arm64, and sets minimum Android API 28 to match the AARs.
- The standalone app APK contains `RECORD_AUDIO`. The packaged bridge AAR
  contains `AcousticBridgePlugin`; the core AAR contains
  `assets/sonar_model.onnx`. Debug/release AARs are under
  `addons/MicroSonarAcousticBridge/bin/{debug,release}/`.
- Godot itself and its Android Gradle export template are not installed, so
  neither the GDScript verification script nor an Android Godot export has
  been run. No `adb` executable or connected device is available. No
  end-to-end bridge or physical-scan success is claimed.

## Bridge architecture

`Android acoustic-core library (existing Kotlin sources + model asset)`
`→ ScanSerializer v1.0.0`
`→ Godot Android Plugin v2 (asynchronous worker, permission and lifecycle)`
`→ AcousticManager.gd (explicit REAL / MOCK source)`
`→ AcousticInterpreter.gd`
`→ DungeonProfile.gd`
`→ DungeonGenerator.gd`

1. The existing acoustic Kotlin sources and model asset are in reusable
   `:acoustic-core`; `:app` and the Godot plugin depend on it, keeping DSP and
   serialization single-sourced.
2. The Godot v2 Android library is pinned to
   `org.godotengine:godot:4.7.2.stable`. Run microphone acquisition and DSP off
   the Godot main thread. Validate the serialized success payload against
   contract v1.0.0 before `scan_completed`, enforce one in-flight scan, and
   report timeout while keeping the engine busy until its blocking AudioRecord
   worker actually exits. Do not expose cancellation; `stop_scan()` returns
   unsupported.
3. Request Android `RECORD_AUDIO` permission through the Godot host activity and
   forward the result as `permission_result`. A denial is explicit and leaves
   a visible user choice to continue in mock mode.
4. Package the plugin and core debug/release AARs under
   `MicroSonarGame/addons/MicroSonarAcousticBridge/`, with `plugin.cfg` and the
   Godot `EditorExportPlugin` script. Android exports must use the Gradle build
   preset; desktop/editor play remains mock-capable without the AAR. Include
   the core AAR and the core's runtime Maven dependencies because local AAR
   dependencies are not transitively embedded into another AAR.
5. Update `AcousticManager` to select a provider explicitly and label every
   result (`REAL DEVICE SCAN` or `MOCK PROFILE`). Do not infer REAL from parse
   success. Validate contract version, required keys, types, enums, numeric
   finiteness/ranges and success/failure section shape before exposing data to
   `AcousticInterpreter`.
6. On pause/background, block new scans; let an in-progress bounded engine run
   finish and discard stale callbacks after teardown. Release the ONNX session
   and worker resources after completion. Handle missing plugin/hardware,
   permission denial, malformed JSON, timeout and interruption with stable
   failure codes.

## Independent build and integration verification

- `:app` continues to build as the native acoustic Android application.
- `:acoustic-core` is a reusable Android library with no Godot dependency.
- `:godot-android-plugin` is a Gradle Android library and emits a v2 plugin
  AAR. The Godot project's ordinary desktop/mock flow does not require it.
- Godot Android export: Godot 4.7.2, installed Android Gradle template, Gradle
  export preset enabled, plugin enabled, and permission in merged manifest.
- Automated checks: Kotlin serializer/schema tests plus strict bridge-payload
  rejection tests; Godot `AcousticBridgeVerificationTest.gd` validates every
  bundled mock profile and rejects wrong versions, types and extra fields.
- Device integration matrix: plugin discovery/signal signatures; permission
  grant, denial and permanent denial; repeated requests; scan exclusivity;
  success, clipped, weak and engine-failure payloads; invalid JSON; missing
  model/audio hardware; timeout; background/foreground interruption; explicit
  mock labeling; Gradle Android export; and a physical-device microphone scan.
- The Godot test script and Android export cannot be run until Godot 4.7.2 and
  its Android Gradle export template are installed. A physical-device scan also
  remains a required manual gate; no bridge/device success is claimed here.

## Official API/package references checked before implementation

- Godot 4.7 Android Plugin v2 docs:
  https://docs.godotengine.org/en/4.7/tutorials/platform/android/android_plugin.html
- Godot 4.7 Gradle Android build docs:
  https://docs.godotengine.org/en/4.7/tutorials/export/android_gradle_build.html
- Exact Godot Android library artifact:
  https://central.sonatype.com/artifact/org.godotengine/godot/4.7.2.stable
