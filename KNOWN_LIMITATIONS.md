# MicroSonarApp — Known Limitations

All limitations listed here are based on direct inspection of the source code.
Each entry identifies the specific file, function, or design decision that is
the root cause.

---

## Signal Processing Limitations

### 1. Matched Filter is O(N × M) — No FFT Acceleration

**Location:** `SonarEngine.kt` → `matchedFilter()`

The cross-correlation is implemented as a direct sliding dot-product:

```kotlin
for (i in 0 until validFullWindowLen step step) {
    var sum = 0f
    for (j in 0 until maxRefLen) {
        sum += echo[i + j] * ref[j]
    }
    outRaw[i] = sum
}
```

For a 0.6 s recording (`echo.size = 28 800`) and 100 ms chirp (`ref.size = 4 800`),
this is approximately **115 million multiply-accumulate operations** per scan.
FFT-based cross-correlation (O(N log N)) would be significantly faster.
The current implementation runs on `Dispatchers.Default` and is functional, but
this is a performance ceiling for longer recordings or higher sample rates.

---

### 2. Mel Spectrogram Uses a Direct DFT Sum, Not FFT

**Location:** `SonarEngine.kt` → `computeMelSpectrogram()`

```kotlin
for (k in binIdx.first() until min(binIdx.last() + 1, nFft / 2)) {
    var re = 0f; var im = 0f
    val omega = 2.0 * Math.PI * k / nFft
    for (n in 0 until nFft) {
        val sample = signal[start + n] * window[n]
        re += (sample * cos(omega * n)).toFloat()
        im -= (sample * sin(omega * n)).toFloat()
    }
    power[k] = re * re + im * im
}
```

Each DFT bin is evaluated independently with a full inner loop of `nFft = 2048`
iterations. With 128 frames and roughly 60–70 bins in the Mel band this is
compute-intensive. JTransforms is available in the project (and used in
`computeRawSpectrogram`) but is not used here.

---

### 3. RT60 Requires Meaningful Echo Tail — Fails in Anechoic or Noisy Conditions

**Location:** `SonarEngine.kt` → `computeRT60()`

Strict reliability gates mean RT60 returns `RT60Result.InsufficientDecayRange`
or `RT60Result.RecordingTooShort` in many real-world conditions:

- Recording duration of 0.6 s (normal scan) leaves at most `~0.5 s` of tail
  after the direct-path peak, but the matched-filter's valid range further
  reduces this: `validFullWindowLen = 28800 − 4800 + 1 = 24001` samples
  (~0.5 s), capping the available decay window.
- Quiet rooms, carpeted spaces, or outdoor locations may not achieve 20 dB of
  measurable decay in the available window.
- The 1.5 s diagnostic mode provides more tail but `runSweep` with
  `isDiagnostic = false` always uses 0.6 s.

There is **no fallback estimate** when `RT60Result` is not `Reliable`. The
`roomType` string becomes `"Uncertain Environment (Scan Rejected)"` and
`rt60` in `RoomMetrics` is `0.0f`.

---

### 4. Recording Duration Is Fixed

**Location:** `SonarEngine.kt` → `runSweep()`

```kotlin
val durationSec = if (isDiagnostic) 1.5f else 0.6f
```

There is no adaptive duration. A larger room with a longer RT60 may require
more than 0.6 s of recording to achieve a reliable T20 measurement.

---

### 5. No Silence / Ambient Noise Measurement Before Chirp

**Location:** `SonarEngine.kt` → `runSweep()`

Recording and playback begin simultaneously (`recorder.startRecording()` then
`track.play()`). There is no pre-chirp silent period to estimate the ambient
noise floor. The app cannot distinguish between:
- Genuine echo signal in the microphone recording
- Background noise that was present before the chirp

The engine attempts to disable enabled AEC/AGC/NS instances for the AudioRecord
session and records whether each attempt succeeds. Device firmware or other
OEM processing can still alter the captured signal.

---

### 6. Speaker / Microphone Delay Is Not Measured or Compensated

The matched filter's `maxAbsIdx` identifies the peak of the cross-correlation,
but this index includes the inherent device-specific audio round-trip latency
(output buffer → DAC → speaker → microphone → ADC → input buffer). This
latency is not subtracted before RT60 or geometry estimation. On devices with
high output latency this will shift the apparent IR peak forward in time.

---

## ML Model Limitations

### 7. ONNX Model Is a Black Box — Training Data Unknown

**Location:** `app/src/main/assets/sonar_model.onnx`

The model file is bundled as a binary asset. No training data, training code,
model architecture description, or validation metrics are present in the
repository. It is not possible to verify:

- What room sizes, materials, or acoustic conditions the model was trained on
- Whether the model generalises beyond its training distribution
- What the expected accuracy or error bounds are for dimension regression

The UI explicitly notes `"(Experimental ML Estimate)"` for volume and material.

---

### 8. Five Material Classes Only

**Location:** `SonarEngine.kt`

```kotlin
private val materials = arrayOf("Concrete", "Drywall", "Wood", "Carpet", "Glass")
```

Mixed-material rooms, fabric, brick, tile, and all other surfaces are not
represented. The model will always classify into one of these five categories.

---

### 9. ML Dimensions Have No Validation or Physical Plausibility Check

**Location:** `SonarEngine.kt` → `runSweep()`

```kotlin
val dims = (output[0].value as Array<FloatArray>)[0]
// dims[0]=width, dims[1]=length, dims[2]=height — directly used, no bounds check
```

If the ONNX model returns physically implausible values (e.g. negative
dimensions, 0.001 m, or 500 m), they are displayed directly in the UI with no
validation, clamping, or warning.

---

## Audio Hardware Limitations

### 10. Oboe Is Declared But Not Used

**Location:** `app/build.gradle.kts`

```kotlin
implementation("com.google.oboe:oboe:1.9.0")
```

There is no JNI layer, no C++ source, and no native library in the project.
Audio I/O uses the standard Android Java `AudioTrack` / `AudioRecord` APIs,
which do not offer the same latency guarantees as Oboe via the AAudio backend.
The NDK ABI filters (`arm64-v8a`, `armeabi-v7a`) are configured but have no
corresponding native code to compile.

---

### 11. `AudioRecord` and `AudioTrack` Are Started Sequentially, Not Synchronised

**Location:** `SonarEngine.kt` → `runSweep()`

```kotlin
recorder.startRecording()
track.play()
```

These two calls execute sequentially on the same thread. The gap between them
is non-deterministic (JVM scheduling, OS scheduler). There is no hardware
timestamp or synchronisation mechanism to align the playback start with the
recording start. This introduces a variable timing offset in the recorded
signal.

---

### 12. `AudioRecord` Uses `PCM_16BIT` While `AudioTrack` Uses `PCM_FLOAT`

**Location:** `SonarEngine.kt` → `runSweep()`

The chirp is generated as `FloatArray` and played as `PCM_FLOAT`. The microphone
capture uses `PCM_16BIT` (16-bit signed integers), which provides ~96 dB of
dynamic range. This encoding mismatch means the full float-precision chirp goes
through a 16-bit ADC path on capture.

---

### 13. Requires `android.hardware.audio.low_latency` as `required="true"`

**Location:** `AndroidManifest.xml`

```xml
<uses-feature android:name="android.hardware.audio.low_latency" android:required="true" />
```

This restricts installation to devices with hardware-level low-latency audio
support. Devices without this feature (many budget Android phones) will not
receive the app from the Play Store if published.

---

## UI / UX Limitations

### 14. `SpectrogramView` Is Fully Implemented But Not Displayed

**Location:** `SpectrogramView.kt`, `activity_main.xml`

`SpectrogramView` is a complete custom `View` with Mel and raw-STFT heatmap
rendering. It is never referenced in `activity_main.xml` or instantiated in
`MainActivity`. The raw spectrogram and Mel spectrogram arrays computed in
`RoomMetrics` (`rawSpectrogram`, `melSpectrogram`) are therefore never shown to
the user.

---

### 15. No Permission-Denied Handling

**Location:** `MainActivity.kt` → `onCreate()`

```kotlin
if (ContextCompat.checkSelfPermission(...) != PERMISSION_GRANTED) {
    ActivityCompat.requestPermissions(..., 101)
}
```

`onRequestPermissionsResult` is not overridden. If the user denies `RECORD_AUDIO`,
the buttons will still be clickable and `SonarEngine.runSweep()` will throw
`IllegalStateException("Microphone hardware failed to initialize")`, which is
caught and displayed as a `Toast`.

---

### 16. Physical Validation Export Is a Summary, Not a Raw-Signal Archive

**Location:** `MainActivity.kt`, `PhysicalValidationStore.kt`

The app now keeps success and failure summaries in private app storage and
exports them through Android's document picker as versioned JSON. Raw
microphone/chirp waveforms are not persisted by new scans. This protects
ambient audio privacy, but means offline reprocessing of a waveform is not
available. Ambient noise floor remains unavailable because there is no
pre-chirp silence capture.

---

### 17. Single Activity, No Navigation, No Settings Screen

The app has one `Activity` and no `Fragment`s, `ViewModel`s, or settings.
Scan mode (normal vs. diagnostic), duration, and all constants are hard-coded
in `SonarEngine`.

---

## Concurrency Limitations

### 18. No Scan Cancellation

**Location:** `MainActivity.kt` — both button click handlers

Buttons are disabled while a scan runs but there is no mechanism to cancel an
in-progress `runSweep()`. If the Activity is destroyed mid-scan (rotation,
back press), `lifecycleScope` cancels the coroutine, but `AudioRecord` and
`AudioTrack` resources inside `SonarEngine` may not be released until the
blocking `recorder.read()` call returns.

---

### 19. No Guard Against Concurrent Scans

There is no mutex or flag preventing two rapid taps (before the button-disable
propagates) from launching two simultaneous `runSweep()` coroutines.

---

## Testing Limitations

### 20. Automated Tests Do Not Validate Physical Android Audio I/O

**Location:** `acoustic-core/src/test`, `app/src/androidTest`

The project has JVM tests for contract serialization, diagnostic report shape,
and pure DSP behavior. These tests do not exercise actual AudioTrack output,
AudioRecord capture, OEM preprocessing, speaker/microphone frequency response,
or physical room conditions. Instrumented physical-device validation remains
required.

---

## Physical Validation Limitations

### 21. No Physical Calibration Dataset Has Been Collected

**Location:** `PHYSICAL_VALIDATION_PROTOCOL.md`

The 18–22 kHz interpretation thresholds are provisional. Phone transducer
frequency responses, Android OEM audio preprocessing, placement, orientation,
distance, and environment can affect results. No physical-device repeatability
study or reference-instrument comparison is recorded in this repository.

The current short, near-ultrasonic capture does not establish standard
architectural RT60 accuracy. ONNX dimensions and material predictions remain
experimental; neither should be claimed as accurate physical identification
without independent validation. The validation report records failures and
unreliable scans but does not automatically alter thresholds.
