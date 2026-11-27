# MicroSonarApp — Architecture

## Overview

MicroSonarApp is a single-module Android application that performs **active acoustic room mapping** entirely on-device. It emits an ultrasonic log-chirp through the device speaker, records the room's echo response with the microphone, processes the resulting signal through a physics-based DSP pipeline, and feeds a Mel spectrogram into an on-device ONNX neural network to infer room geometry and wall material.

There is no network dependency, no cloud backend, and no native (C++) layer currently in use.

---

## Module Structure

```
MicroSonarApp/                    ← root project
├── build.gradle.kts              ← top-level AGP config (AGP 9.4.1)
├── gradle/
│   ├── libs.versions.toml        ← version catalog
│   └── wrapper/                  ← Gradle 9.6.0 wrapper
└── app/                          ← sole application module
    ├── build.gradle.kts
    └── src/main/
        ├── AndroidManifest.xml
        ├── assets/
        │   └── sonar_model.onnx  ← bundled ONNX model (~176 KB)
        ├── java/com/example/microsonarapp/
        │   ├── MainActivity.kt
        │   ├── SonarEngine.kt
        │   ├── SpectrogramView.kt
        │   └── api/
        │       └── GameAcousticApi.kt
        └── res/
            ├── layout/activity_main.xml
            ├── values/{colors,strings,themes}.xml
            ├── values-night/themes.xml
            ├── mipmap-*/          ← launcher icons (webp, adaptive XML)
            ├── drawable/          ← ic_launcher adaptive icon XML
            └── xml/               ← backup_rules, data_extraction_rules
```

---

## Layer Diagram

```
┌─────────────────────────────────────────────────────┐
│                    UI Layer                         │
│  MainActivity.kt                                    │
│  · Two buttons (PULSE SONAR, RUN DIAGNOSTIC SCAN)  │
│  · 7 TextViews for metrics display                 │
│  · MPAndroidChart LineChart (waveform)              │
└───────────────────────┬─────────────────────────────┘
                        │ coroutine (lifecycleScope)
                        ▼
┌─────────────────────────────────────────────────────┐
│               Signal Processing Layer               │
│  SonarEngine.kt                                     │
│  · Chirp generation                                 │
│  · Audio I/O (AudioTrack + AudioRecord)             │
│  · Matched-filter cross-correlation                 │
│  · RT60 (Schroeder T20 method)                      │
│  · Raw STFT spectrogram                             │
│  · Mel spectrogram                                  │
│  · ONNX inference                                   │
│  · WAV serialisation / diagnostic file dump         │
└───────────────┬────────────────────┬────────────────┘
                │ RoomMetrics        │ RoomMetrics
                ▼                   ▼
┌───────────────────┐  ┌──────────────────────────────┐
│  Visualisation    │  │   Game Adapter Layer          │
│  SpectrogramView  │  │   GameAcousticApi.kt          │
│  (defined, not    │  │   · translateMetricsTo        │
│   wired to UI)    │  │     GameProfile()             │
└───────────────────┘  └──────────────────────────────┘
```

---

## Source File Responsibilities

### `MainActivity.kt`
- **Package:** `com.example.microsonarapp`
- **Extends:** `AppCompatActivity`
- **Responsibilities:**
  - Binds all UI views from `activity_main.xml`
  - Requests `RECORD_AUDIO` permission at runtime
  - Instantiates `SonarEngine`
  - Triggers `sonarEngine.runSweep()` and `sonarEngine.runSweep(isDiagnostic = true)` on `lifecycleScope`
  - Updates all TextViews with `RoomMetrics` values
  - Calls `GameAcousticApi.translateMetricsToGameProfile()` on normal scans
  - Renders the impulse response via `renderWaveform(FloatArray)`
  - Configures the `LineChart` via `setupChart()`

### `SonarEngine.kt`
- **Package:** `com.example.microsonarapp`
- **Responsibilities:** All acoustic signal processing and ML inference (see [ACOUSTIC_PIPELINE.md](ACOUSTIC_PIPELINE.md))
- **Key public surface:**
  - `suspend fun runSweep(isDiagnostic: Boolean = false): RoomMetrics`
- **Key data types defined here:**
  - `data class RoomMetrics(...)` — full output bundle
  - `sealed class RT60Result` — typed RT60 outcome
  - `class MatchedFilterResult(...)` — matched-filter output

### `SpectrogramView.kt`
- **Package:** `com.example.microsonarapp`
- **Extends:** `View`
- **Status:** Fully implemented, **not referenced in `activity_main.xml`** — not currently displayed in the running app.
- **Responsibilities:**
  - Renders a `FloatArray` as a 2-D heatmap on `Canvas`
  - Supports two colour maps: cyan (Mel / ML input) and orange/red (raw mic STFT)
  - Draws frequency and time axis labels as overlaid text

### `GameAcousticApi.kt`
- **Package:** `com.example.microsonarapp.api`
- **Type:** `object` (Kotlin singleton)
- **Responsibilities:**
  - Consumes `RoomMetrics`; produces `GameAcousticProfile`
  - Maps RT60 to `EnvironmentTier` enum
  - Provides suggested map scale multiplier and audio reverb level

---

## Data Types

### `RoomMetrics`
Defined in `SonarEngine.kt`. Returned by `runSweep()`.

| Field | Type | Source |
|---|---|---|
| `width` | `Float` | ONNX output[0][0] |
| `length` | `Float` | ONNX output[0][1] |
| `height` | `Float` | ONNX output[0][2] |
| `volume` | `Float` | `width × length × height` |
| `material` | `String` | `materials[argmax(logits)]` |
| `confidence` | `Float` | `softmax(logits)[bestIdx]` |
| `maxMicLevel` | `Float` | `max(abs(recordedBuffer))` |
| `rt60` | `Float` | From `RT60Result.Reliable.rt60`, else `0.0f` |
| `rt60StatusText` | `String` | Human-readable RT60 outcome |
| `roomType` | `String` | Rule-based string from RT60 range |
| `impulseResponse` | `FloatArray` | Normalised matched-filter output |
| `melSpectrogram` | `FloatArray` | 128×128 Mel spectrogram fed to ONNX |
| `rawSpectrogram` | `FloatArray` | 128×128 STFT heatmap (visualisation only) |
| `rawSpecFrames` | `Int` | 128 |
| `rawSpecBins` | `Int` | 128 |
| `rt60Result` | `RT60Result` | Full typed RT60 result |

### `RT60Result` (sealed class)
| Subclass | Meaning |
|---|---|
| `Reliable(rt60, ...)` | Valid T20 measurement |
| `InsufficientDecayRange(...)` | < 20 dB decay available in tail |
| `RecordingTooShort(...)` | Valid tail < 100 ms |
| `InvalidSignal(...)` | Signal below noise floor or empty |

### `GameAcousticProfile`
| Field | Type |
|---|---|
| `environmentTier` | `EnvironmentTier` |
| `reverbTimeSec` | `Float` |
| `suggestedMapScale` | `Float` |
| `suggestedAudioReverbLevel` | `Float` |
| `isReliable` | `Boolean` |

---

## Threading Model

| Context | Used for |
|---|---|
| `Main` (UI thread) | View binding, button click handlers |
| `lifecycleScope` | Launches coroutines, cancels on Activity destroy |
| `Dispatchers.Default` | All `SonarEngine.runSweep()` work via `withContext` |

Audio I/O (`AudioTrack.play()`, `AudioRecord.startRecording()`, blocking `recorder.read()`) all run on `Dispatchers.Default`.

---

## Build Configuration

| Property | Value |
|---|---|
| `compileSdk` | 34 |
| `minSdk` | 28 (Android 9 Pie) |
| `targetSdk` | 34 |
| `versionCode` | 1 |
| `versionName` | 1.0 |
| `applicationId` | `com.example.microsonarapp` |
| NDK ABI filters | `arm64-v8a`, `armeabi-v7a` |
| Java compatibility | VERSION_11 |

---

## Permissions

```xml
<!-- AndroidManifest.xml -->
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
<uses-feature android:name="android.hardware.audio.low_latency" android:required="true" />
<uses-feature android:name="android.hardware.microphone" android:required="true" />
```

`RECORD_AUDIO` is also requested at runtime in `MainActivity.onCreate()` (request code `101`).

---

## Dependencies

| Artifact | Version | Purpose |
|---|---|---|
| `androidx.core:core-ktx` | 1.12.0 | Kotlin Android extensions |
| `androidx.appcompat:appcompat` | 1.6.1 | `AppCompatActivity` |
| `com.google.android.material:material` | 1.11.0 | Material3 theme |
| `androidx.constraintlayout:constraintlayout` | 2.1.4 | Layout engine |
| `com.microsoft.onnxruntime:onnxruntime-android` | 1.17.0 | On-device ONNX inference |
| `com.google.oboe:oboe` | 1.9.0 | Low-latency audio (declared; no C++ usage present) |
| `com.github.PhilJay:MPAndroidChart` | v3.1.0 | Waveform `LineChart` |
| `com.github.wendykierp:JTransforms` | 3.1 | FFT for raw STFT spectrogram |

---

## Assets

| File | Size | Description |
|---|---|---|
| `app/src/main/assets/sonar_model.onnx` | ~176 KB | Bundled ONNX CNN; loaded at `SonarEngine` init via `OrtEnvironment.getEnvironment().createSession(bytes)` |

---

## Theme

- Base: `Theme.Material3.DayNight.NoActionBar`
- Defined in `res/values/themes.xml` and `res/values-night/themes.xml`
- Layout background is hard-coded `#121212` in `activity_main.xml`
