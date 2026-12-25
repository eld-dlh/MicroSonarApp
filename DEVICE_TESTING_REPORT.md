# MicroSonarApp — Person 1 Device Testing & Android Integration Report

**Date:** 2026-12-25  
**Scope:** Person 1 (Android, Acoustic Engine & Godot Integration)  
**Target APK:** `MicroSonarGame/build/MicroSonarGame-debug.apk` (`io.github.eld_dlh.microsonargame`, v0.1.0, `arm64-v8a`, `minSdk=28`, `targetSdk=36`)  
**Comparison Standalone APK:** `app/build/outputs/apk/debug/app-debug.apk`  
**Physical device status:** **PENDING — no Android device was connected via `adb devices -l` during this session.**

No physical-device results have been fabricated or assumed. All root-cause fixes, automated JVM/Godot checks, AAR integrity checks, and Godot Android APK export verification passed as documented below.

---

## 1. Root-Cause Fixes Applied

### `acoustic-core/src/main/java/com/example/microsonarapp/SonarEngine.kt`
- **Godot audio driver coexistence (Audio Focus):** Requests `AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE` (`USAGE_MEDIA`, `CONTENT_TYPE_MUSIC`, `setWillPauseWhenDucked(false)`) before capture and abandons focus in `finally`.
- **Media volume & audio mode diagnostics:** Logs `STREAM_MUSIC` volume (`mediaVol=x/max`) and `AudioManager.mode`. Adds explicit warnings when media volume is `0%` or audio mode is not `MODE_NORMAL`, and appends a muted-volume hint to `SILENT_MIC` / `NO_REFLECTION` failures.
- **Built-in transducer routing:** Prefers `AudioDeviceInfo.TYPE_BUILTIN_SPEAKER` for `AudioTrack` and `AudioDeviceInfo.TYPE_BUILTIN_MIC` for `AudioRecord` to avoid Bluetooth A2DP/SCO low-pass filtering or latency.
- **Chirp playback reliability & `MODE_STREAM` fallback:** Reordered `prepareChirpTrack()` candidates to try `PCM_16BIT/MODE_STATIC` first (avoiding `PCM_FLOAT` static-track HAL glitches alongside Godot's audio stream), then `PCM_16BIT/MODE_STREAM`, then `PCM_FLOAT/MODE_STATIC`. Appends 2,400 trailing zero samples (50 ms at 48 kHz) in `MODE_STREAM` so AudioFlinger flushes the entire 100 ms 18–22 kHz chirp cleanly.
- **Playback verification (`playbackHeadPosition`):** Logs `playbackHeadPosition` and `playState` after recording finishes; stops/flushes playing tracks before `release()`. If a `MODE_STATIC` track ends with `playbackHeadPosition == 0`, automatically retries the same `AudioSource` with `forceStreamMode = true` after 150 ms.
- **Source fallback & settle:** Sleeps 150 ms (`SOURCE_SWITCH_SETTLE_MS`) between `AudioSource` attempts so previous echoes decay and AudioFlinger finishes releasing handles. Tightened early-exit thresholds (`CLEAN_CAPTURE_CORRELATION_PEAK = 1.0f`, `CLEAN_CAPTURE_SNR = 6.0f`, `ultrasonicPeak >= 0.0003f`) so weak/low-passed captures try alternate sources (`VOICE_RECOGNITION` → `UNPROCESSED` → `MIC`).
- **Stronger `SILENT_MIC` / `NO_REFLECTION` gates:** Added `evaluateReflectionFailure()` checking `maxAmp < 0.002f` (`SILENT_MIC`), `filterResult.maxAbsVal < 1e-6f` (`NO_REFLECTION`), `ultrasonicPeak < 0.0003f` (`NO_REFLECTION` — rejects low-frequency-only room noise), and `corr < 0.02f && snr < 4.5f` (`NO_REFLECTION`).
- **ONNX resource hygiene & metadata:** Closed `OnnxTensor` and `OrtSession.Result` via `.use { ... }` (copying `dims`/`logits` arrays before close) and populated real `onnxModelSizeBytes` in `RoomMetrics`.
- **Testable production DSP:** Exposed `generateLogChirp`, `bandPassUltrasonic`, `matchedFilter`, `computeRT60`, `computeMelSpectrogram`, and `evaluateReflectionFailure` on `SonarEngine.Companion` so JVM unit tests exercise production code directly.

### `godot-android-plugin/src/main/java/com/microsonar/godotbridge/AcousticBridgePlugin.kt` & `AndroidManifest.xml`
- Added `<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />` to plugin manifest alongside `RECORD_AUDIO`.
- Added 150 ms settle wait (`AUDIO_SETTLE_DELAY_MS`, polled in 25 ms increments checking `destroyed`/`didTimeout`/`interrupted`/`foreground`) inside `start_scan()` worker before calling `SonarEngine.runSweep(...)` so Godot processes `scan_started`, mutes audio buses, and drains any in-flight UI click audio.
- Added non-breaking `@UsedByGodot fun has_microphone_permission(): Boolean`.
- Added structured `Log.i` telemetry (`TAG = "MicroSonarBridge"`) across `initialize()`, permission requests/results, `start_scan()`, settle completion, sweep metrics (`scanId`, `source`, `maxMicLevel`, `corrPeak`, `rt60Status`, `roomType`, `elapsedMs`), `scan_completed`, `scan_failed`, and `SCAN_TIMEOUT`.
- Preserved all 5 signals (`scan_started`, `scan_completed`, `scan_failed`, `permission_result`, `scan_idle`), existing `@UsedByGodot` signatures, and `SCAN_TIMEOUT` → `scan_idle` ordering.

### `MicroSonarGame/scripts/managers/AudioManager.gd`
- Excluded scan trigger buttons (`node.name == "DeviceScanButton"` or `suppress_ui_click` metadata) from auto-connecting `_on_ui_pressed` so tapping **Scan With Microphone** does not fire a UI click right as capture begins. Normal buttons remain connected to `_on_ui_pressed` without `.bind(...)`.
- Connected `AcousticManager.permission_result`: granting permission immediately calls `begin_acoustic_scan()` before `start_scan()` is invoked; denial calls `end_acoustic_scan()` if no native scan is active.
- Muted the `Master` bus alongside `SFX`, `Dungeon`, and `Ambience` whenever `_scan_suppressed` is `true`, and restored all buses cleanly on `end_acoustic_scan()`.

### `MicroSonarGame/project.godot` (Android Export Pipeline Fix)
- Enabled `textures/vram_compression/import_etc2_astc=true` under `[rendering]`. Without this setting, Godot 4.7.2 aborted Android export with:
  `ERROR: Cannot export project with preset "Android Debug APK" due to configuration errors: ETC2/ASTC texture compression is required for Android export.`

---

## 2. Automated Verification Evidence

### JVM Unit Tests (`:acoustic-core:testDebugUnitTest`, `:app:testDebugUnitTest`)
Tooling: JDK 25 (`C:\Program Files\Android\Android Studio\jbr`), Android SDK (`C:\Users\TECQNIO\AppData\Local\Android\Sdk`).  
Result: **`BUILD SUCCESSFUL` — 50 tests, 0 failures, 0 errors, 0 skipped.**

| Suite | Tests | Failures | Errors | Skipped |
|---|---:|---:|---:|---:|
| `CorrelationQualityTest` | 2 | 0 | 0 | 0 |
| `PhysicalValidationReportTest` | 5 | 0 | 0 | 0 |
| `ScanSerializerTest` | 12 | 0 | 0 | 0 |
| `SonarEngineTest` (production `SonarEngine.Companion`) | 30 | 0 | 0 | 0 |
| `ExampleUnitTest` (`:app`) | 1 | 0 | 0 | 0 |
| **Total** | **50** | **0** | **0** | **0** |

New edge-case tests verified in `SonarEngineTest.kt`:
- `bandPassUltrasonic` attenuates 500 Hz click noise by >40 dB while preserving 18–22 kHz chirp energy (≥90%).
- `evaluateReflectionFailure` returns `SILENT_MIC` below `0.002` and includes the `muted (0%)` hint when media volume is muted.
- `evaluateReflectionFailure` returns `NO_REFLECTION` for silent correlation, Hann-tapered 300 Hz room noise with no 18–22 kHz energy, and weak broadband noise below threshold.
- `evaluateReflectionFailure` accepts a genuine delayed 18–22 kHz echo at `0.01` amplitude.
- `InsufficientDecayRange`, `RecordingTooShort`, and `InvalidSignal` from `SonarEngine.computeRT60` serialize to valid contract v1.0.0 JSON with `is_reliable = false`, `environment_tier = "UNKNOWN"`, and `rt60_seconds = null`.

### Godot 4.7.2 Headless Verification Tests
Binary: `Godot_v4.7.2-stable_win64_console.exe`

| Script | Result | Exit Code |
|---|---|---:|
| `res://scripts/tests/AcousticBridgeVerificationTest.gd` | `[PASS] 20 acoustic bridge checks passed.` | 0 |
| `res://scripts/tests/AudioVerificationTest.gd` | `Audio verification: 0 failure(s)` (includes new `DeviceScanButton`, `suppress_ui_click`, `permission_result`, and `Master` mute checks; re-verified after `project.godot` edit) | 0 |
| `res://scripts/tests/ScanScreenVerificationTest.gd` | `[PASS] 25 scan-screen checks passed.` (re-verified after `project.godot` edit) | 0 |
| `res://scripts/tests/DungeonVerificationTest.gd` | `Checks run: 48559 | Failures: 0` | 0 |

### Packaged AAR Integrity Verification
Command: `.\gradlew.bat :godot-android-plugin:packageGodotDebugAars :godot-android-plugin:packageGodotReleaseAars :app:assembleDebug`  
Result: **`BUILD SUCCESSFUL`**. All 4 AARs in `MicroSonarGame/addons/MicroSonarAcousticBridge/bin/` match Gradle outputs by SHA-256:

| Addon AAR | Size | SHA-256 (first 16 hex) | Matches Build Output |
|---|---:|---|---|
| `bin/debug/MicroSonarAcousticBridge-debug.aar` | 13,382 B | `43AEDAEAAC5C3757` | `True` |
| `bin/debug/MicroSonarAcousticCore-debug.aar` | 293,757 B | `D519A7EB4B26C1CF` | `True` |
| `bin/release/MicroSonarAcousticBridge-release.aar` | 12,783 B | `C97D69084F7086BC` | `True` |
| `bin/release/MicroSonarAcousticCore-release.aar` | 287,141 B | `46EDCDD90692BF72` | `True` |

Verified archive contents:
- `MicroSonarAcousticBridge-debug.aar` `AndroidManifest.xml`: `minSdkVersion="28"`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, and `org.godotengine.plugin.v2.MicroSonarAcousticBridge = com.microsonar.godotbridge.AcousticBridgePlugin`.
- `MicroSonarAcousticCore-debug.aar`: `classes.jar` (136,371 B) and `assets/sonar_model.onnx` (180,210 B).

### Exported Godot Android Debug APK Verification
Command (with `JAVA_HOME=C:\Program Files\Java\jdk-23`):
```powershell
Godot_v4.7.2-stable_win64_console.exe --headless --path "MicroSonarGame" --export-debug "Android Debug APK" "build/MicroSonarGame-debug.apk"
```
- **Output file:** `MicroSonarGame/build/MicroSonarGame-debug.apk` (**49,058,053 B**, built `2026-12-25 19:55:53`).
- **`aapt2 dump badging` / `dump xmltree`:**
  - `package='io.github.eld_dlh.microsonargame'`, `versionCode='1'`, `versionName='0.1.0'`
  - `minSdkVersion='28'`, `targetSdkVersion='36'`, `native-code='arm64-v8a'`
  - Permissions: `android.permission.MODIFY_AUDIO_SETTINGS`, `android.permission.RECORD_AUDIO`
  - Meta-data: `org.godotengine.plugin.v2.MicroSonarAcousticBridge = com.microsonar.godotbridge.AcousticBridgePlugin`
- **`manifest-merger-standard-debug-report.txt`:** Confirms both `MicroSonarAcousticBridge-debug.aar` (including `MODIFY_AUDIO_SETTINGS`) and `MicroSonarAcousticCore-debug.aar` were merged during this build.
- **APK zip entries:**
  - `assets/sonar_model.onnx` (180,210 B)
  - `lib/arm64-v8a/libgodot_android.so` (76,181,608 B)
  - `lib/arm64-v8a/libonnxruntime.so` (16,033,728 B)
  - `lib/arm64-v8a/libonnxruntime4j_jni.so` (760,104 B)
- **`dexdump` on `classes.dex`:** Confirmed `SonarEngine`, `SonarEngine$Companion`, `SonarEngine$CaptureSweepResult`, `SonarEngine$PreparedChirpTrack`, `ScanSerializer`, and `AcousticBridgePlugin` are packaged.
- **`apksigner verify --print-certs`:** **`VERIFY_EXIT=0`** (Godot debug keystore).

> **Note:** On Windows, Godot's headless Gradle export finished writing and signing `MicroSonarGame/build/MicroSonarGame-debug.apk`, after which the spawned background process kept stdout open; the task was stopped after verifying APK integrity and signature.

---

## 3. Physical Android Device Testing Matrix (Ready to Run)

No physical phone was connected (`adb devices -l` returned an empty list). Connect a physical Android phone with USB debugging enabled and run:

```powershell
$adb = "C:\Users\TECQNIO\AppData\Local\Android\Sdk\platform-tools\adb.exe"
& $adb devices -l
& $adb install -r "MicroSonarGame\build\MicroSonarGame-debug.apk"
& $adb logcat -c
& $adb logcat -s MicroSonarBridge SonarEngine godot
```

To compare side-by-side with the standalone app:
```powershell
& $adb install -r "app\build\outputs\apk\debug\app-debug.apk"
```

| # | Test Case | Steps | Expected Logcat / UI Evidence | Status |
|---:|---|---|---|---|
| 1 | Permission grant & first scan | Launch game → tap **Scan With Microphone** → tap **Allow** | `MicroSonarBridge: onMainRequestPermissionsResult(): granted=true`; no UI click audio played; Godot mutes `Master`/`SFX`/`Dungeon`; 150 ms settle completes; `AudioFocus request ... granted=true`; `playbackHead > 0`; `scan_completed` emitted with contract v1.0.0 JSON | NOT RUN (no device) |
| 2 | Permission denial | Revoke `RECORD_AUDIO` → tap **Scan With Microphone** → tap **Deny** | `PERMISSION_DENIED` shown on ScanScreen; buses unmuted; mock preview remains enabled | NOT RUN (no device) |
| 3 | Normal room scan (Godot) | Media volume ~70–80%, phone held still facing open room | `source=VOICE_RECOGNITION` (or fallback), `maxAmp >= 0.002`, `ultrasonicPeak >= 0.0003`, `corrPeak >= 0.02`, `scan_completed` delivered to Godot, **Enter Dungeon** enabled | NOT RUN (no device) |
| 4 | Standalone vs Godot comparison | Run same room scan in `app-debug.apk` and `MicroSonarGame-debug.apk` | Compare `source`, `encoding`, `isStream`, `playbackHead`, `maxAmp`, `ultrasonicPeak`, `corrPeak`, `snr`, `rt60Status` | NOT RUN (no device) |
| 5 | `SILENT_MIC` (media muted / mic blocked) | Set media volume to `0%` and cover mic | Warning logged (`Device media volume is 0%`), `scan_failed` with `SILENT_MIC` (or `NO_REFLECTION` if room noise > 0.002) and muted-volume hint | NOT RUN (no device) |
| 6 | `NO_REFLECTION` (speaker covered / LF noise) | Cover speaker and play/speak low-frequency noise during scan | `ultrasonicPeak < 0.0003`, `scan_failed` with `NO_REFLECTION`, retry & mock fallback available | NOT RUN (no device) |
| 7 | `Uncertain` scan (heavily damped / close soft surface) | Aim into pillow/carpet or quiet damped room | `scan_completed` with `rt60_status != reliable`, `is_reliable=false`, `environment_tier=UNKNOWN`; ScanScreen displays **Uncertain / Low-confidence** and still allows dungeon entry with neutral settings | NOT RUN (no device) |
| 8 | Repeated scans & backgrounding / timeout | Run 3 scans back-to-back; background app during 4th scan | No native ONNX memory leak / crash; backgrounded scan emits `SCAN_INTERRUPTED`; `scan_idle` restores buses; `SCAN_TIMEOUT` (30 s) keeps buses muted until `scan_idle` | NOT RUN (no device) |

---

## 4. Environment / Known Notes
- `MicroSonarGame/build/MicroSonarGame-debug.apk` is built and signed with Godot's debug key (for development/device testing only).
- `MicroSonarGame/project.godot` remains on `config/features=PackedStringArray("4.8", "Mobile")`; Godot 4.7.2 exported successfully without requiring a change to that line.
- Local Gradle build in `MicroSonarGame/android/build` succeeded using `JAVA_HOME=C:\Program Files\Java\jdk-23` without needing to alter `config.gradle` (`ndkVersion`).
