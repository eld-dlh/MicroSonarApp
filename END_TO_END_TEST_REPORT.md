# MicroSonar Android Game — End-to-End Test Report

**Audit date:** 2026-11-29  
**Target:** `MicroSonarGame` (Godot 4.7.2) with the Android acoustic bridge  
**Overall verdict:** **INCOMPLETE — Android/gameplay sign-off not possible**

The Godot game could not be exported or launched in this environment. The
`godot` executable is unavailable on `PATH`, no Godot game APK exists, and
`adb devices -l` returned no connected devices. Therefore, no gameplay or
device test below is marked as passed based on inspection or headless tests.

## Summary by test tier

| Tier | Result | Actual evidence and limits |
|---|---|---|
| Automated JVM tests | **PASS — 43 tests** | Re-ran Gradle unit tests with `--rerun-tasks`: 42 `acoustic-core` tests and 1 Android app unit test; 0 failures, 0 errors, 0 skipped. These do not exercise Android audio hardware or the Godot game. |
| Godot automated/headless tests | **NOT RUN** | Godot 4.7.2 is not available on `PATH`; the scan-screen, bridge, dungeon, and audio GDScript verification scripts were not executed. |
| Desktop interactive | **NOT RUN** | No Godot editor/runtime available. |
| Android emulator | **NOT RUN** | An AVD (`Medium_Phone_API_36.1`) is installed, but there is no exported Godot game APK to install. No emulator session was started. |
| Physical Android device | **BLOCKED** | `adb devices -l` returned an empty device list. No physical-device scan or gameplay run occurred. |

The separate native Android app debug APK is not a Godot game build and was not
used as a substitute.

## Workflow results

| # | Requested step | Result | Actual result |
|---:|---|---|---|
| 1 | Launch application | **NOT RUN** | No Godot game APK or Godot runtime. |
| 2 | Open main menu | **NOT RUN** | No game session. |
| 3 | Request microphone permission | **NOT RUN** | Android game permission prompt was not exercised. |
| 4 | Perform acoustic scan | **NOT RUN** | No Android `AudioRecord`/`AudioTrack` or physical scan. |
| 5 | Receive and parse Kotlin JSON payload | **PARTIAL — automated only** | Kotlin serializer/contract JVM tests ran successfully. Delivery through the Android plugin into Godot was not exercised. |
| 6 | Interpret acoustic result | **NOT RUN** | No runtime result reached the Godot interpreter. |
| 7 | Generate procedural dungeon | **NOT RUN** | No Godot runtime. |
| 8 | Move using touch controls | **NOT RUN** | No Android game session. |
| 9 | Collect materials | **NOT RUN** | No gameplay session. |
| 10 | Open inventory | **NOT RUN** | No gameplay session. |
| 11 | Craft an object | **NOT RUN** | No gameplay session. |
| 12 | Submit the required object | **NOT RUN** | No gameplay session. |
| 13 | Advance the storyline | **NOT RUN** | No gameplay session. |
| 14 | Save progress | **NOT RUN** | No gameplay session or save operation. |
| 15 | Close and relaunch | **NOT RUN** | No game process was launched. |
| 16 | Verify inventory/story persistence | **NOT RUN** | No save/relaunch cycle. |
| 17 | Scan again and generate another dungeon | **NOT RUN** | No game session or second scan. |

## Additional scenario results

All scenarios below are **NOT RUN** on the game because no exported game APK
and no running emulator/device were available. Unit tests are not substitutes
for these runtime checks.

| Scenario | Result |
|---|---|
| Permission denied and mock-mode continuation | **NOT RUN** |
| Failed scan and retry | **NOT RUN** |
| Unreliable/low-confidence scan and neutral fallback | **NOT RUN** |
| Microphone/audio hardware unavailable | **NOT RUN** |
| App backgrounded during scan; foreground recovery | **NOT RUN** |
| Screen rotation or resizing | **NOT RUN** |
| Repeated scan requests / duplicate prevention | **NOT RUN** |
| Low storage and save failure | **NOT RUN** |
| Audio interruption during scanning | **NOT RUN** |
| Different Android screen sizes | **NOT RUN** |

## Automated test evidence

Command run from the repository root:

```powershell
$env:JAVA_HOME = 'C:\Program Files\Java\jdk-17'
$env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
.\gradlew.bat :acoustic-core:testDebugUnitTest :app:testDebugUnitTest --rerun-tasks
```

**Result:** `BUILD SUCCESSFUL` (exit code 0).

| Test suite | Tests | Failures | Errors | Skipped |
|---|---:|---:|---:|---:|
| `CorrelationQualityTest` | 2 | 0 | 0 | 0 |
| `PhysicalValidationReportTest` | 5 | 0 | 0 | 0 |
| `ScanSerializerTest` | 12 | 0 | 0 | 0 |
| `SonarEngineTest` | 23 | 0 | 0 | 0 |
| Android app `ExampleUnitTest` | 1 | 0 | 0 | 0 |
| **Total** | **43** | **0** | **0** | **0** |

JUnit XML evidence is under:

- `acoustic-core/build/test-results/testDebugUnitTest/`
- `app/build/test-results/testDebugUnitTest/`

The first Gradle attempt failed before tests because Android SDK environment
variables were unset (`SDK location not found`). The retry above supplied the
locally installed SDK and JDK 17 paths and completed successfully. Kotlin
compilation emitted two unchecked-cast warnings in `SonarEngine.kt`; they did
not fail the tests.

These are JVM tests. In particular, they do not prove `AudioRecord` or
`AudioTrack` behavior, Android runtime permission handling, bridge signal
delivery, real acoustic measurements, gameplay, or persistence across app
restarts.

## Environment and evidence limitations

- `godot`, `godot4`, `adb`, and `gradle` were not available as commands on
  `PATH`. The Android SDK's `adb.exe` and emulator executable were present.
- `adb devices -l` returned no connected devices.
- A single AVD, `Medium_Phone_API_36.1`, is available but was not started.
- `MicroSonarGame/build/MicroSonarGame-debug.apk` does not exist.
- The native Android app APK at `app/build/outputs/apk/debug/app-debug.apk` is
  not the Godot game and was not treated as game evidence.
- No gameplay screenshots, device logs, scan payload captures, or persistence
  artifacts could be collected because the game was not launched.
- The existing Android instrumented test is only a package-context assertion;
  it does not cover the requested game workflow and was not run.

## Reproduction and completion steps

### Re-run automated JVM tests

From the repository root, configure JDK 17 and the installed Android SDK as
shown in the command above, then run the Gradle test command. Test counts and
JUnit XML reports should be checked after each run.

### Run the Godot checks

Install Godot 4.7.2 and matching export templates, then run from the
`MicroSonarGame` directory:

```powershell
godot --headless --path . --script res://scripts/tests/ScanScreenVerificationTest.gd
godot --headless --path . --script res://scripts/tests/AcousticBridgeVerificationTest.gd
godot --headless --path . --script res://scripts/tests/DungeonVerificationTest.gd
godot --headless --path . --script res://scripts/tests/AudioVerificationTest.gd
```

These checks are automated/headless evidence only; they do not count as
interactive desktop, emulator, or physical-device passes.

### Complete the Android game audit

1. Install Godot 4.7.2, its matching export templates, and the required Android
   SDK/NDK/JDK components; package the bridge AARs and export the Android Debug
   APK using the project build guide.
2. Connect a physical Android device with USB debugging enabled. Record its
   model, Android version, screen resolution, and app build; do not record
   device identifiers unrelated to the test.
3. Confirm `adb devices -l` lists the device, install the Godot game APK, and
   capture timestamped `adb logcat` output and screenshots for failures and
   key transitions.
4. Execute the 17 workflow steps in order. Verify inventory and story state
   before saving and after relaunch without clearing app data.
5. Execute every additional scenario in the table above, recording the exact
   action, expected and actual result, scan source (real/mock), payload or
   failure code where applicable, and evidence filename.
6. Repeat on each available Android screen size. Treat emulator results and
   physical-device results as separate test tiers.

**Sign-off remains pending** until the full workflow and edge cases are run on
an actual Android device and the results/evidence are appended to this report.
