# MicroSonarApp — Current Implementation

This document describes **only what is confirmed to exist in the source code**
as of the current commit. Nothing in this document is proposed or speculative.

---

## Application Entry Point

**File:** `app/src/main/java/com/example/microsonarapp/MainActivity.kt`
**Class:** `MainActivity : AppCompatActivity()`

### `onCreate(savedInstanceState: Bundle?)`

1. Calls `setContentView(R.layout.activity_main)`
2. Binds views by ID: `tvDimensions`, `tvVolume`, `tvMaterial`, `tvRT60`,
   `tvRoomType`, `tvConfidence`, `tvMicLevel`, `btnPing`, `btnDiagnostic`,
   `waveformChart`
3. Calls `setupChart()`
4. Checks `RECORD_AUDIO` permission via `ContextCompat.checkSelfPermission`;
   if not granted, calls `ActivityCompat.requestPermissions(..., 101)`
5. Instantiates `SonarEngine(this)`
6. Registers click listeners on both buttons

---

## Buttons

### `btnPing` — "PULSE SONAR"

- Disables both buttons; sets label to `"LISTENING..."`
- Launches `lifecycleScope.launch { ... }` on main dispatcher:
  - Calls `sonarEngine.runSweep()` (0.6 s, non-diagnostic)
  - Populates all 7 TextViews with `RoomMetrics` values
  - Calls `GameAcousticApi.translateMetricsToGameProfile(metrics)`
  - Calls `renderWaveform(metrics.impulseResponse)`
  - Shows a `Toast`:
    - If `gameProfile.isReliable`: `"Game API: Triggering Map Scale x<scale>"`
    - Else: `"Game API: Unreliable scan. Mic signal too low."`
  - On exception: shows error `Toast`
  - `finally`: re-enables both buttons, resets label to `"PULSE SONAR"`

### `btnDiagnostic` — "RUN DIAGNOSTIC SCAN"

- Disables both buttons; sets label to `"DIAGNOSTIC RUNNING..."`
- Launches `lifecycleScope.launch { ... }`:
  - Calls `sonarEngine.runSweep(isDiagnostic = true)` (1.5 s)
  - Populates all 7 TextViews
  - Calls `renderWaveform(metrics.impulseResponse)`
  - Shows `Toast`: `"Diagnostic scan complete. Check Cache directory."`
  - On exception: shows error `Toast`
  - `finally`: re-enables buttons, resets label

---

## Chart

### `setupChart()`

Configures `waveformChart: LineChart` (MPAndroidChart):

| Property | Value |
|---|---|
| Description | disabled |
| Legend | disabled |
| Touch / drag / scale / pinch-zoom | enabled |
| X-axis position | BOTTOM |
| X-axis grid lines | disabled |
| X-axis text colour | `Color.LTGRAY` |
| Left Y-axis grid lines | disabled |
| Left Y-axis range | −1.0 to +1.0 |
| Left Y-axis text colour | `Color.LTGRAY` |
| Right Y-axis | disabled |

### `renderWaveform(ir: FloatArray)`

1. Downsamples `ir` to max 1 000 points: `step = max(1, ir.size / 1000)`
2. Maps each sample `i` to `Entry(timeMillis, amplitude)` where
   `timeMillis = (i / 48000.0) × 1000`
3. Creates `LineDataSet` with:
   - Colour `#00E5FF` (cyan)
   - Line width 1.5 px
   - No circles, no values
   - `Mode.CUBIC_BEZIER`
4. Wraps in `LineData` and sets on `waveformChart`; calls `invalidate()`

---

## SonarEngine

**File:** `app/src/main/java/com/example/microsonarapp/SonarEngine.kt`
**Class:** `SonarEngine(private val context: Context)`

### Initialisation (`init` block)

```kotlin
val modelBytes = context.assets.open("sonar_model.onnx").readBytes()
ortSession = ortEnv.createSession(modelBytes)
```

`OrtEnvironment` is created at field declaration time:
```kotlin
private val ortEnv = OrtEnvironment.getEnvironment()
```

Material labels array:
```kotlin
private val materials = arrayOf("Concrete", "Drywall", "Wood", "Carpet", "Glass")
```

### Public API

```kotlin
suspend fun runSweep(isDiagnostic: Boolean = false): RoomMetrics
```

Runs entirely on `Dispatchers.Default` via `withContext`.

### Private Functions

| Function | Signature | Purpose |
|---|---|---|
| `generateLogChirp` | `(): FloatArray` | 100 ms 18–22 kHz Hann-windowed log sweep |
| `matchedFilter` | `(echo, ref): MatchedFilterResult` | Sliding dot-product cross-correlation |
| `computeRT60` | `(rir, validLen): RT60Result` | Schroeder backward integral T20 |
| `computeRawSpectrogram` | `(signal, nFrames, nBins): FloatArray` | 1024-pt STFT via JTransforms |
| `computeMelSpectrogram` | `(signal): FloatArray` | 128-mel × 128-frame manual DFT |
| `saveWav` | `(filename, data, sampleRate)` | Writes RIFF WAV to `context.cacheDir` |

---

## Scan Flow — Normal (`isDiagnostic = false`)

1. `generateLogChirp()` → 4 800-sample chirp
2. Build `AudioTrack` (STATIC, PCM_FLOAT, 48 kHz, mono)
3. `track.write(chirp, ...)` with `WRITE_BLOCKING`
4. Build `AudioRecord` (MIC, 16-bit, 48 kHz, mono)
5. Check AEC / AGC / NS availability (state only logged internally, not modified)
6. `recorder.startRecording()`; `track.play()`
7. Blocking read loop fills `shortBuffer[28 800]` (0.6 s)
8. Convert to float, compute `maxAmp`, `rms`, `clipCount`
9. `recorder.stop()` and `recorder.release()`; `track.release()`
10. `saveWav("raw_recording.wav", recordedBuffer, 48000)`
11. `matchedFilter(recordedBuffer, chirp)` → `MatchedFilterResult`
12. `computeRT60(rir, validFullWindowLength)` → `RT60Result`
13. Build `rt60StatusText` and `roomType` strings from `RT60Result`
14. `computeRawSpectrogram(recordedBuffer, 128, 128)` → 128×128 `FloatArray`
15. `computeMelSpectrogram(rir)` → 128×128 `FloatArray`
16. ONNX inference on mel spectrogram → `dims[3]`, `logits[5]`
17. Argmax + softmax over `logits` → material and confidence
18. `maxMicLevel = recordedBuffer.maxOf { abs(it) }`
19. Return `RoomMetrics`

## Scan Flow — Diagnostic (`isDiagnostic = true`)

Identical to normal up to step 10, except:
- **Step 10 is skipped** (no `raw_recording.wav` written in diagnostic mode)
- After step 11 (matched filter), additional diagnostic data is computed and
  written **before** steps 14–19:
  - `saveWav("diag_<ts>_mic.wav", recordedBuffer, 48000)`
  - `saveWav("diag_<ts>_chirp.wav", chirp, 48000)`
  - `diag_<ts>_correlation.csv` — full IR as `time_sec,amplitude`
  - `diag_<ts>_meta.json` — structured metadata (see ACOUSTIC_PIPELINE.md)

Steps 14–19 (spectrograms, ONNX, final metrics) execute identically in both modes.

---

## SpectrogramView

**File:** `app/src/main/java/com/example/microsonarapp/SpectrogramView.kt`
**Class:** `SpectrogramView : View`

### Implemented

- Constructor: `@JvmOverloads constructor(context, attrs, defStyleAttr)`
- `fun setSpectrogram(data: FloatArray, frames: Int, bins: Int, melColorMap: Boolean, durationSec: Float = 0.6f)`
  - Validates `data.size == bins × frames` before accepting
  - Calls `invalidate()` to trigger redraw
- `override fun onDraw(canvas: Canvas)`
  - Draws each cell as a filled rectangle scaled to view dimensions
  - Mel mode: cyan — `Color.rgb(0, intensity, intensity)`, normalised from [−1, +1]
  - Raw mode: orange — `Color.rgb(intensity, intensity×0.5, 0)`, normalised from [−80, 0] dB
  - Draws axis labels: frequency (top-left and bottom-left) and time (bottom-right)

### Not Implemented / Not Connected

- `SpectrogramView` has **no ID in `activity_main.xml`** and is **not instantiated**
  in `MainActivity`. The class is complete but unused at runtime.

---

## GameAcousticApi

**File:** `app/src/main/java/com/example/microsonarapp/api/GameAcousticApi.kt`
**Type:** `object GameAcousticApi` (Kotlin singleton)

### `translateMetricsToGameProfile(metrics: RoomMetrics): GameAcousticProfile`

Reliability gate:
```kotlin
val isReliable = metrics.maxMicLevel > 0.005f && metrics.rt60Result is RT60Result.Reliable
```

Environment tier classification:
```kotlin
val tier = when {
    !isReliable      -> EnvironmentTier.UNKNOWN
    rt60 < 0.2f      -> EnvironmentTier.TIGHT_CORRIDOR
    rt60 in 0.2..0.6 -> EnvironmentTier.STANDARD_ROOM
    rt60 in 0.6..1.2 -> EnvironmentTier.LARGE_HALL
    else             -> EnvironmentTier.VAST_CAVERN
}
```

Map scale:
```kotlin
val mapScale = when (tier) {
    TIGHT_CORRIDOR -> 0.75f
    STANDARD_ROOM  -> 1.0f
    LARGE_HALL     -> 1.5f
    VAST_CAVERN    -> 2.5f
    UNKNOWN        -> 1.0f
}
```

Audio reverb:
```kotlin
val audioReverb = (rt60 / 2.0f).coerceIn(0.0f, 1.0f)
```

---

## UI Layout — `activity_main.xml`

**Root:** `LinearLayout` (vertical, centre gravity, 24 dp padding, background `#121212`)

| View | ID | Type | Display |
|---|---|---|---|
| Title | — | `TextView` | "Micro-Sonar", 28 sp bold white |
| Subtitle | — | `TextView` | "Active Acoustic Spatial Mapper", 14 sp #888 |
| Waveform | `waveformChart` | `LineChart` | 180 dp tall |
| Dimensions | `tvDimensions` | `TextView` | 32 sp bold cyan #00E5FF |
| Volume | `tvVolume` | `TextView` | 18 sp #CCCCCC |
| Material | `tvMaterial` | `TextView` | 18 sp green #00E676 |
| RT60 | `tvRT60` | `TextView` | 18 sp bold orange #FF9100 |
| Room type | `tvRoomType` | `TextView` | 14 sp #E0E0E0 |
| Confidence | `tvConfidence` | `TextView` | 16 sp yellow #FFCA28 |
| Mic level | `tvMicLevel` | `TextView` | 14 sp #888888 |
| Ping button | `btnPing` | `Button` | 220×60 dp, cyan bg, black text |
| Diagnostic button | `btnDiagnostic` | `Button` | 220×60 dp, amber bg, black text |

---

## Tests

| File | Type | Test |
|---|---|---|
| `ExampleUnitTest.kt` | JVM unit test | `addition_isCorrect`: asserts `2 + 2 == 4` |

No instrumented UI tests are written. The instrumentation runner
(`androidx.test.runner.AndroidJUnitRunner`) is configured but no test classes
exist in `androidTest/`.

---

## File Output (Runtime)

All files are written to `context.cacheDir` (app-private cache, no storage permission required).

| File | Mode | Description |
|---|---|---|
| `raw_recording.wav` | Normal scan only | Full 0.6 s mic capture |
| `diag_<ts>_mic.wav` | Diagnostic only | Full 1.5 s mic capture |
| `diag_<ts>_chirp.wav` | Diagnostic only | Reference chirp |
| `diag_<ts>_correlation.csv` | Diagnostic only | Full normalised IR |
| `diag_<ts>_meta.json` | Diagnostic only | Structured scan metadata |
