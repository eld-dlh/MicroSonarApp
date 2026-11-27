# MicroSonarApp — Development Roadmap

This document lists improvements that address the gaps and limitations
identified in [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md) and traces each
to the specific code location it would change. All items are proposed —
**none of the work below exists in the current codebase.**

Items are grouped by area and ordered by dependency (earlier items may be
prerequisites for later ones).

---

## 1. Signal Processing

### 1.1 Replace matched-filter with FFT-based cross-correlation

**Addresses:** Limitation #1 (O(N×M) complexity)
**Files to change:** `SonarEngine.kt` → `matchedFilter()`

Replace the sliding dot-product with circular convolution:
1. Zero-pad both `echo` and time-reversed `chirp` to the next power-of-two ≥ `echo.size + chirp.size − 1`
2. Forward FFT both signals (JTransforms `FloatFFT_1D` is already a dependency)
3. Multiply spectra element-wise (complex multiply)
4. Inverse FFT to obtain cross-correlation
5. Normalise as today

This reduces the dominant inner loop from O(N×M) to O(N log N).

---

### 1.2 Replace manual DFT in Mel spectrogram with windowed FFT

**Addresses:** Limitation #2 (direct DFT in `computeMelSpectrogram`)
**Files to change:** `SonarEngine.kt` → `computeMelSpectrogram()`

Replace the per-bin manual DFT sum with a full `nFft`-point FFT per frame using
the already-imported `org.jtransforms.fft.FloatFFT_1D`. Then apply the
precomputed Mel filterbank as a matrix-vector multiply. This matches standard
librosa/torchaudio Mel spectrogram behaviour more precisely and runs faster.

---

### 1.3 Pre-scan ambient noise measurement

**Addresses:** Limitation #5 (no noise floor baseline)
**Files to change:** `SonarEngine.kt` → `runSweep()`

Add a silent recording window (~200 ms) before chirp playback. Compute RMS
noise floor from that window. Use it to:
- Set a minimum acceptable `maxMicLevel` threshold scaled to the actual noise floor
- Include `noiseFloorRms` in `RoomMetrics` for display and diagnostic JSON

---

### 1.4 Adaptive recording duration based on expected RT60

**Addresses:** Limitation #4 (fixed 0.6 s duration)
**Files to change:** `SonarEngine.kt` → `runSweep()`

After a first short scan (0.3 s) to get an initial RT60 estimate, re-run with
`durationSec = max(0.6f, rt60Estimate × 2.5f)` capped at a device-safe
maximum (e.g. 3.0 s). This would allow `RT60Result.InsufficientDecayRange`
conditions to self-correct on the second attempt.

---

### 1.5 Device audio round-trip latency calibration

**Addresses:** Limitation #6 (speaker/mic delay not compensated)
**Files to change:** `SonarEngine.kt` → `runSweep()`, new `calibrate()` function

Add a one-time calibration scan that plays a known impulse and measures the
time between playback start and the correlated peak. Store this as a device
offset (e.g. in `SharedPreferences`) and subtract it from `matchedFilter`'s
`maxAbsIdx` before RT60 and dimension calculations.

---

### 1.6 Switch `AudioRecord` capture to `PCM_FLOAT`

**Addresses:** Limitation #12 (16-bit capture vs. float playback)
**Files to change:** `SonarEngine.kt` → `runSweep()`

Change `AudioFormat.ENCODING_PCM_16BIT` to `ENCODING_PCM_FLOAT` and update the
read loop to use `recorder.read(floatBuffer, ...)` directly, removing the
`/ 32768.0f` normalisation step.

---

## 2. Audio Hardware

### 2.1 Activate Oboe for low-latency audio I/O

**Addresses:** Limitation #10 (Oboe declared but unused)
**Files to add:** `app/src/main/cpp/sonar_audio.cpp`, `CMakeLists.txt`
**Files to change:** `app/build.gradle.kts` (add `externalNativeBuild`), `SonarEngine.kt` (JNI calls)

Implement the chirp playback and microphone capture in a C++ audio callback
using Oboe's `AudioStream` with `PerformanceMode::LowLatency` and
`SharingMode::Exclusive`. Expose the recorded buffer to Kotlin via JNI. This
would reduce round-trip latency and improve timing precision.

### 2.2 Hardware-synchronised play/record start

**Addresses:** Limitation #11 (sequential, unsynchronised start)

If Oboe is adopted (2.1), use a shared `oboe::AudioStream` with duplex mode
or coordinate start timestamps using `AudioTimestamp` to align playback and
capture to the same hardware clock.

---

## 3. ML Model

### 3.1 Add dimension plausibility validation

**Addresses:** Limitation #9 (no bounds check on ONNX output)
**Files to change:** `SonarEngine.kt` → `runSweep()`

After ONNX inference, apply guards:
```kotlin
val minDim = 0.5f   // 50 cm minimum axis
val maxDim = 50.0f  // 50 m maximum axis

val validDims = dims[0] in minDim..maxDim
             && dims[1] in minDim..maxDim
             && dims[2] in minDim..maxDim
```

Add a `dimValid: Boolean` field to `RoomMetrics` and display a warning in the
UI when the ONNX output is physically implausible.

### 3.2 Document and version-track the ONNX model

**Addresses:** Limitation #7 (model is a black box)
**Files to add:** `app/src/main/assets/sonar_model_card.json` (or `MODEL.md`)

Add a model card describing training dataset summary, architecture type,
input preprocessing requirements, output ranges, and known accuracy bounds.
Version the model file (e.g. `sonar_model_v2.onnx`) so changes are trackable.

### 3.3 Expand material classification

**Addresses:** Limitation #8 (only 5 material classes)

Retrain or fine-tune the model to include additional materials (tile, brick,
fabric, mixed). Update `materials` array in `SonarEngine.kt` to match.

---

## 4. UI / UX

### 4.1 Wire `SpectrogramView` into the layout

**Addresses:** Limitation #14 (`SpectrogramView` unused)
**Files to change:** `res/layout/activity_main.xml`, `MainActivity.kt`

Add two `SpectrogramView` instances to `activity_main.xml` (one for the Mel
spectrogram, one for the raw mic STFT). In `MainActivity`, after each scan:
```kotlin
melSpectrogramView.setSpectrogram(metrics.melSpectrogram, 128, 128, melColorMap = true)
rawSpectrogramView.setSpectrogram(metrics.rawSpectrogram, 128, 128, melColorMap = false)
```

### 4.2 Handle `RECORD_AUDIO` permission denial

**Addresses:** Limitation #15 (no `onRequestPermissionsResult`)
**Files to change:** `MainActivity.kt`

Override `onRequestPermissionsResult` to disable both buttons and show a
persistent explanation if `RECORD_AUDIO` is denied. Consider using the
AndroidX `ActivityResultContracts.RequestPermission` API instead.

### 4.3 Expose diagnostic files to the user

**Addresses:** Limitation #16 (files not surfaced)
**Files to change:** `MainActivity.kt`, `AndroidManifest.xml` (add `FileProvider`)

Add a `FileProvider` authority and use `Intent.ACTION_SEND` with
`ClipData` to share the diagnostic archive via the system share sheet after
each diagnostic scan completes.

### 4.4 Add scan cancellation

**Addresses:** Limitation #18 (no cancellation path)
**Files to change:** `SonarEngine.kt`, `MainActivity.kt`

Pass a `Job` reference to `runSweep()` or use `coroutineContext.ensureActive()`
checkpoints after each major step. Surface a "Cancel" button in the UI during
an active scan. Ensure `AudioRecord` and `AudioTrack` are released in a
`finally` block even when the coroutine is cancelled.

### 4.5 Introduce `ViewModel` and UI state management

**Addresses:** Limitation #17 (no architecture beyond Activity)
**Files to add:** `SonarViewModel.kt`

Move `SonarEngine` ownership and scan state into an `AndroidViewModel`. Use
`StateFlow` or `LiveData` to push `RoomMetrics` to `MainActivity`. This
survives configuration changes (rotation) without re-triggering a scan.

### 4.6 Settings screen

Add a `PreferenceFragmentCompat`-based settings screen for:
- Chirp frequency range (currently hard-coded to 18–22 kHz)
- Recording duration override
- Diagnostic mode toggle
- Disabling/enabling the Game Acoustic API layer

---

## 5. Testing

### 5.1 Unit tests for `SonarEngine` DSP functions

**Addresses:** Limitation #20 (no tests)
**Files to add:** `app/src/test/.../SonarEngineTest.kt`

Minimum test cases:
- `generateLogChirp()`: verify length, frequency endpoints, amplitude ≤ 0.85, boundary values → 0
- `matchedFilter()`: verify identity case (echo = chirp → peak at index 0), verify normalised peak = 1.0, verify zeroing beyond `validFullWindowLen`
- `computeRT60()`: synthesise a known exponentially-decaying signal and assert `RT60Result.Reliable` with expected RT60 within tolerance; test `InvalidSignal` for silence; test `RecordingTooShort` for sub-100 ms tails
- `computeMelSpectrogram()`: verify output size is 128×128, all values in [−1, +1]

### 5.2 Unit tests for `GameAcousticApi`

**Files to add:** `app/src/test/.../GameAcousticApiTest.kt`

Test each `EnvironmentTier` branch, the reliability gate (`maxMicLevel ≤ 0.005`),
and boundary RT60 values (e.g. exactly 0.2 s, 0.6 s, 1.2 s).

### 5.3 Instrumented tests for `MainActivity`

**Files to add:** `app/src/androidTest/.../MainActivityTest.kt`

- Espresso test: permission granted → buttons enabled on launch
- Espresso test: tap PULSE SONAR → buttons disabled while running → re-enabled
- Mock `SonarEngine` to return a known `RoomMetrics` and assert all TextViews
  display the expected formatted strings

---

## 6. Release / Distribution

### 6.1 Enable minification for release builds

**Addresses:** `build.gradle.kts` has `isMinifyEnabled = false`

Enable R8 / ProGuard for release builds and add keep rules for ONNX Runtime
and JTransforms.

### 6.2 Review `uses-feature required="true"` for low-latency audio

**Addresses:** Limitation #13

Consider changing `android:required="true"` to `android:required="false"` for
`android.hardware.audio.low_latency` and implementing a runtime check with a
user-facing warning if the feature is absent, to widen device compatibility.

---

## Priority Summary

| Priority | Item | Limitation addressed |
|---|---|---|
| High | 1.2 — FFT-based Mel spectrogram | #2 |
| High | 1.1 — FFT cross-correlation | #1 |
| High | 4.2 — Permission denial handling | #15 |
| High | 4.4 — Scan cancellation | #18 |
| High | 3.1 — Dimension plausibility check | #9 |
| High | 5.1 — DSP unit tests | #20 |
| Medium | 1.3 — Pre-scan noise measurement | #5 |
| Medium | 4.1 — Wire `SpectrogramView` | #14 |
| Medium | 4.3 — Share diagnostic files | #16 |
| Medium | 4.5 — ViewModel architecture | #17 |
| Medium | 1.6 — PCM_FLOAT capture | #12 |
| Medium | 3.2 — Model card / versioning | #7 |
| Low | 2.1 — Oboe JNI integration | #10 |
| Low | 1.4 — Adaptive recording duration | #4 |
| Low | 1.5 — Device latency calibration | #6 |
| Low | 4.6 — Settings screen | #17 |
| Low | 6.2 — `uses-feature` softening | #13 |
