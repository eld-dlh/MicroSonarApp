# MicroSonarGame Android installation and build

This guide targets the Godot **4.7.2** project in `MicroSonarGame/`. Android
exports use Godot's Gradle build because the acoustic bridge contributes local
AARs and Maven dependencies.

## Project export settings

The project is configured for portrait play at a 1080 × 1920 design size,
`canvas_items` stretching, and an expanding aspect ratio. Android safe-area
insets are applied to the scan screen and dungeon HUD using
`DisplayServer.get_display_safe_area()`. The application package ID is
`io.github.eld_dlh.microsonargame`, the display name is `MicroSonarGame`, and the
project icon is `res://assets/sprites/icon.svg`.

Two presets are provided in `MicroSonarGame/export_presets.example.cfg`:

- **Android Debug APK** — arm64-v8a, minimum SDK 28, RECORD_AUDIO permission,
  Godot's debug signing, and the development mock profiles.
- **Android Release APK** — the same app identity and architecture, with empty
  release-keystore fields that must be filled using your own signing
  configuration before release export.

The target SDK field is left at Godot's default. All project resources are
selected for export; mock profiles are not filtered out. The Android launcher
icon falls back to the configured project icon. For store publication, provide
dedicated 192 × 192 main and 432 × 432 adaptive icons in the Android preset.

## Install the toolchain

1. Install the standard **Godot 4.7.2** editor and matching export templates.
   In Godot, use **Editor > Manage Export Templates** and install the templates
   for that exact editor version.
2. Install **OpenJDK 17**.
3. Install Android Studio and these Android SDK packages from SDK Manager:
   - Android SDK Platform-Tools 35.0.0 or later
   - Android SDK Build-Tools 35.0.1
   - Android SDK Platform 35
   - Android SDK Command-line Tools (latest)
   - Android NDK `28.1.13356709` (r28b)
   - CMake `3.10.2.4988404`
4. In **Editor > Editor Settings > Export > Android**, set **Java SDK Path** to
   the JDK 17 directory and **Android SDK Path** to the SDK root (the directory
   containing `platform-tools/adb`). Use the same values for `JAVA_HOME` and
   `ANDROID_HOME`/`ANDROID_SDK_ROOT` when running Gradle commands. Keep
   machine-specific paths in local environment/editor settings, not in this
   repository.
5. In the Godot project, install the Android Gradle build template through
   **Project > Install Android Build Template**.

The export uses Android API 28 as its minimum to match the acoustic-core AAR.
The Godot 4.7.2 editor/template, Java SDK, Android SDK, and Android build
packages must be configured before attempting an export.

## Prepare the bridge and presets

From the repository root, package debug and release bridge AARs:

```powershell
.\gradlew.bat :godot-android-plugin:packageGodotDebugAars :godot-android-plugin:packageGodotReleaseAars
```

The export plugin reads the AARs under
`MicroSonarGame/addons/MicroSonarAcousticBridge/bin/{debug,release}` and adds
ONNX Runtime, Kotlin coroutines, and JTransforms. Gradle must be able to access
the configured Maven repositories. Do not remove the plugin addon from the
Godot project or exclude the mock profile data from the export.

From `MicroSonarGame/`, copy the example preset if a local preset does not
already exist. The local file is ignored by Git so release signing information
is not committed:

```powershell
Copy-Item export_presets.example.cfg export_presets.cfg
```

The example config has no release key or password. Set the release keystore
path, alias, and password in the local **Android Release APK** preset in Godot,
or provide them through Godot's documented
`GODOT_ANDROID_KEYSTORE_RELEASE_PATH`,
`GODOT_ANDROID_KEYSTORE_RELEASE_USER`, and
`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` environment variables. Use a
keystore supplied by the release owner. Never commit the keystore, passwords,
or signing environment file. Do not reuse a production key as a debug key.

## Build a debug APK

From `MicroSonarGame/`, create the output directory and export:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
godot --headless --path . --export-debug "Android Debug APK" build/MicroSonarGame-debug.apk
```

The expected output is `MicroSonarGame/build/MicroSonarGame-debug.apk`.
Install/debug it using Android Studio or `adb install`. The debug preset uses
the development signing configuration; it does not need the production
keystore.

## Build a release APK

Fill in the user-provided release signing settings first, then export from
`MicroSonarGame/`:

```powershell
godot --headless --path . --export-release "Android Release APK" build/MicroSonarGame-release.apk
```

Increment `version/code` for every distributable update. Verify signing and
test the release build on a device before distribution. Store requirements
may require an AAB instead of an APK; change the export format only after
reviewing the current store requirements.
