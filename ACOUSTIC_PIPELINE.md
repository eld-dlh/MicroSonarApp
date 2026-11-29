# MicroSonarApp — Acoustic Pipeline

All signal processing and ML inference is implemented in `SonarEngine.kt`
(`com.example.microsonarapp.SonarEngine`). This document traces every step in
the order they execute inside `runSweep()`.

---

## Audio Constants

| Constant | Value | Notes |
|---|---|---|
| `sampleRate` | 48 000 Hz | All audio I/O |
| `chirpDuration` | 0.1 s | 4 800 samples |
| `fStart` | 18 000 Hz | Chirp start frequency |
| `fEnd` | 22 000 Hz | Chirp end frequency |
| `nFft` | 2 048 | Mel spectrogram FFT size |
| `hopLength` | 512 | Mel spectrogram hop (defined, not used directly in computeMelSpectrogram) |
| `nMels` | 128 | Mel filter count |
| `fMin` | 17 000 Hz | Mel filterbank lower edge |
| `fMax` | 23 000 Hz | Mel filterbank upper edge |

---

## Step 0 — Entry Point

```
suspend fun runSweep(isDiagnostic: Boolean = false): RoomMetrics
    — called from MainActivity on Dispatchers.Default via withContext
    — isDiagnostic = false → 0.6 s recording
    — isDiagnostic = true  → 1.5 s recording
    — scan ID and UTC start timestamp are passed into the result for diagnostics
```

---

## Step 1 — Chirp Generation

**Function:** `generateLogChirp(): FloatArray`

Produces a **logarithmic (exponential) frequency sweep** from `fStart` to `fEnd`.

**Algorithm:**

```
nSamples = chirpDuration × sampleRate  →  4 800 samples

For each sample i (0 … nSamples−1):
    t = i / sampleRate
    logRatio = ln(fEnd / fStart)
    phase = 2π × fStart × chirpDuration / logRatio × (exp(t/chirpDuration × logRatio) − 1)
    window = 0.5 × (1 − cos(2π × i / nSamples))    ← Hann window
    chirp[i] = 0.85 × sin(phase) × window
```

The Hann window tapers both ends to prevent broadband click artefacts when the
speaker starts and stops. Amplitude is capped at 0.85 (not full scale).

---

## Step 2 — Simultaneous Audio I/O

### Playback — `AudioTrack`

| Setting | Value |
|---|---|
| Content type | `CONTENT_TYPE_SONIFICATION` |
| Usage | `USAGE_ASSISTANCE_SONIFICATION` |
| Encoding | `ENCODING_PCM_FLOAT` |
| Sample rate | 48 000 Hz |
| Channel mask | `CHANNEL_OUT_MONO` |
| Transfer mode | `MODE_STATIC` |
| Buffer size | `chirp.size × 4` bytes |

The chirp is written with `AudioTrack.WRITE_BLOCKING`. `AudioRecord` is started,
a best-effort pre-roll is drained, and then `track.play()` is called. The two
devices are not hardware-synchronised.

### Capture — `AudioRecord`

| Setting | Value |
|---|---|
| Audio source | `MediaRecorder.AudioSource.MIC` |
| Sample rate | 48 000 Hz |
| Channel config | `CHANNEL_IN_MONO` |
| Encoding | `ENCODING_PCM_16BIT` |
| Buffer size | `max(minBufferSize × 2, totalRecordSamples × 2)` |

Reads are blocking (`AudioRecord.READ_BLOCKING`) in a loop until
`totalRecordSamples` are accumulated.

### Audio Effects State Logging

Before recording, `SonarEngine` checks availability and enabled state of:
- `AcousticEchoCanceler` (AEC)
- `AutomaticGainControl` (AGC)
- `NoiseSuppressor` (NS)

The engine attempts to disable enabled AEC, AGC, and NS instances for its
AudioRecord session and records availability, prior enabled state, and whether
disable succeeded. OEM audio processing may still affect the result.

### Post-capture Metrics

```
Per sample i:
    sample = shortBuffer[i] / 32768.0f      ← normalise to [-1, 1]
    recordedBuffer[i] = sample

maxAmp        = max(abs(sample)) over all samples
clipCount     = count of abs(sample) >= 0.999
rms           = sqrt( sum(sample²) / totalRecordSamples )
clipPercentage = clipCount / totalRecordSamples × 100
```

Microphone and chirp waveforms are not persisted. Per-scan summaries are stored
without raw audio and can be exported from the Android app as a versioned JSON
report. The current pipeline has no pre-chirp silence interval, so ambient
noise-floor RMS is explicitly unavailable.

---

## Step 3 — Matched Filter (Cross-Correlation)

**Function:** `matchedFilter(echo: FloatArray, ref: FloatArray): MatchedFilterResult`

Computes the **sliding dot-product cross-correlation** between the recorded
signal and the reference chirp. This is equivalent to passing the recording
through a matched filter tuned to the chirp, maximising the signal-to-noise
ratio for detecting the chirp's reflection.

```
validFullWindowLen = echo.size − ref.size + 1

For i in 0 until validFullWindowLen:
    outRaw[i] = Σ(j=0..ref.size−1)  echo[i+j] × ref[j]

maxVal = max(abs(outRaw[i]))   tracked during above loop
maxIdx = index of maxVal

outNorm[i] = outRaw[i] / maxVal    ← normalise to [-1, +1] peak = 1

Positions i ≥ validFullWindowLen are explicitly zeroed in both outRaw and outNorm.
```

**Output: `MatchedFilterResult`**

| Field | Meaning |
|---|---|
| `normalized` | Normalised impulse response (RIR), used downstream |
| `raw` | Raw correlation values |
| `maxAbsVal` | Peak absolute correlation value |
| `maxAbsIdx` | Index (sample) of the peak |
| `validFullWindowLength` | Upper bound of valid correlation data |
| `peakToSidelobeRmsRatio` | Peak divided by correlation RMS outside ±2 ms of the peak; descriptive, not calibrated |

---

## Step 4 — RT60 Computation

**Function:** `computeRT60(rir: FloatArray, validLen: Int): RT60Result`

Implements the **Schroeder backward-integration method** (T20 variant) on the
normalised impulse response.

### Sub-steps

**4a. Find IR peak**
```
maxVal, maxIdx = argmax(abs(rir[0..validLen−1]))
If maxVal < 1e−6  →  return RT60Result.InvalidSignal
```

**4b. Minimum tail check**
```
validTailLen = validLen − maxIdx
tailMs       = validTailLen / sampleRate × 1000
minTailSamples = sampleRate / 10  →  4 800 samples  (100 ms)

If validTailLen < minTailSamples  →  return RT60Result.RecordingTooShort
```

**4c. Schroeder backward energy integral**
```
energy[i] = Σ(k=i..validTailLen−1)  rir[maxIdx + k]²
            (computed right-to-left for efficiency)

Normalise:  norm[i] = energy[i] / energy[0]
Convert:    dbEnergy[i] = 10 × log10(max(norm[i], 1e−10))
Track:      maxDecayDb = abs(min(dbEnergy))
```

**4d. Find −5 dB and −25 dB crossings**
```
idx5  = first i where dbEnergy[i] ≤ −5.0 dB
idx25 = first i where dbEnergy[i] ≤ −25.0 dB
```

**4e. T20 → RT60 extrapolation**
```
If both idx5 and idx25 are found AND idx25 > idx5:
    samplesFor20dB = idx25 − idx5
    timeFor20dB    = samplesFor20dB / sampleRate
    rt60           = timeFor20dB × 3.0      ← T20 × 3 = RT60 estimate

    return RT60Result.Reliable(rt60, ...)

Else:
    return RT60Result.InsufficientDecayRange(...)
```

> **Note:** There is no fallback multiplier. If the available decay range is
> insufficient, the result is `InsufficientDecayRange`, not an extrapolated
> value.

### RT60 to Room-Type Mapping (in `runSweep`)

| RT60 (Reliable) | Room type string |
|---|---|
| < 0.35 s | "Small Damped Room (Office / Closet)" |
| 0.35 – 0.75 s | "Medium Standard Room (Bedroom)" |
| 0.75 – 1.2 s | "Large Echoey Space (Hallway / Tile)" |
| > 1.2 s | "Vast Acoustic Environment (Hall / Cave)" |
| Any non-Reliable | "Uncertain Environment (Scan Rejected)" |

---

## Step 5 — Raw STFT Spectrogram

**Function:** `computeRawSpectrogram(signal: FloatArray, nFrames: Int, nBins: Int): FloatArray`

Called with the **full microphone recording** (not the IR). Parameters: 128 frames × 128 bins.
Used for visualisation only — not fed to the ONNX model.

```
rawFftSize = 1024
window[n]  = 0.5 × (1 − cos(2π × n / 1024))   ← Hann

For each frame f (0..127):
    start = (f / 127) × (signal.size − 1024)   ← evenly spaced over recording

    fftBuffer[2n]   = signal[start+n] × window[n]   ← real part
    fftBuffer[2n+1] = 0                              ← imaginary part

    JTransforms FloatFFT_1D.complexForward(fftBuffer)

    For bin k (0..127):
        binIndex = k × 4                        ← stride of 4 → maps k=127 to FFT bin 508 ≈ 23.8 kHz
        re = fftBuffer[2×binIndex]
        im = fftBuffer[2×binIndex+1]
        power = (re² + im²) / windowSum²
        db    = 10 × log10(power + 1e−12)
        spec2D[k][f] = clamp(db, −80, 0)       ← dBFS

Output tensor layout: row-major [bin][frame], size = 128 × 128
```

The stride of 4 means:
- Bin 0 ≈ 0 Hz (DC)
- Bin 96 ≈ 18 000 Hz (chirp start)
- Bin 117 ≈ 21 900 Hz (chirp end)
- Bin 127 ≈ 23 800 Hz

---

## Step 6 — Mel Spectrogram (ONNX Input)

**Function:** `computeMelSpectrogram(signal: FloatArray): FloatArray`

Called with the **normalised impulse response** (output of matched filter). This
is what the ONNX model consumes.

```
nFrames = 128
hop     = max(1, (signal.size − nFft) / nFrames)
window[n] = 0.5 × (1 − cos(2π × n / 2048))    ← Hann, length nFft=2048

Mel scale conversion:
    melMin = 2595 × log10(1 + fMin/700)
    melMax = 2595 × log10(1 + fMax/700)
    melBins[i] = 700 × (10^((melMin + (melMax−melMin)×i/(nMels+1)) / 2595) − 1)
    binIdx[i]  = round((nFft+1) × melBins[i] / sampleRate)   clamped to [0, nFft/2]

For each frame f (0..127):
    start = clamp(f × hop, 0, signal.size − nFft)

    For each FFT bin k in [binIdx[0]..binIdx[nMels]]:   ← only the Mel band
        DFT at bin k using direct sum (not FFT library):
            re += signal[start+n] × window[n] × cos(2πkn/nFft)
            im −= signal[start+n] × window[n] × sin(2πkn/nFft)
        power[k] = re² + im²

    For each mel filter m (0..127):
        Triangular filter: rising slope [binIdx[m]..binIdx[m+1]]
                           falling slope [binIdx[m+1]..binIdx[m+2]]
        melEnergy = weighted sum of power[k] over filter range
        spec2D[m][f] = 10 × log10(melEnergy + 1e−9)

Normalise entire spec2D to [−1, +1]:
    range = sMax − sMin  (or 1 if sMax == sMin)
    norm  = 2 × (value − sMin) / range − 1

Output tensor: row-major [mel][frame], size = 128×128 = 16 384 floats
```

> **Note:** The DFT is computed by a direct sum (O(N²) per bin per frame) over
> only the Mel-band bins, not a full FFT. This is intentional to avoid
> computing FFT bins outside the 17–23 kHz range of interest.

---

## Step 7 — ONNX Inference

**Runtime:** `com.microsoft.onnxruntime:onnxruntime-android:1.17.0`

```kotlin
// Initialisation (SonarEngine.init block):
val modelBytes = context.assets.open("sonar_model.onnx").readBytes()
ortSession = ortEnv.createSession(modelBytes)

// Inference (inside runSweep):
val tensor = OnnxTensor.createTensor(
    ortEnv,
    FloatBuffer.wrap(melSpec),
    longArrayOf(1, 1, 128, 128)   ← batch=1, channels=1, H=128, W=128
)
val output = ortSession.run(mapOf("mel_spectrogram" to tensor))

val dims   = (output[0].value as Array<FloatArray>)[0]   // [width, length, height]
val logits = (output[1].value as Array<FloatArray>)[0]   // [5 class logits]
```

**Post-processing:**
```
Argmax:   bestIdx = argmax(logits)
Material: materials[bestIdx]  where materials = ["Concrete","Drywall","Wood","Carpet","Glass"]

Softmax confidence:
    sumExp    = Σ exp(logit)
    confidence = exp(logits[bestIdx]) / sumExp
```

---

## Step 8 — Physical validation report

The Android app appends a diagnostic record for every completed or failed scan
to its private JSONL store. **Export Validation JSON** produces an aggregate
report validated against
`validation/physical_validation_report.schema.json`. Each record includes
device model/Android version, optional anonymous device/environment/condition
labels, requested and reported audio configuration, chirp parameters,
signal/clipping/correlation quality, IR window, decay status, warnings/failure
reason, and the provisional Godot gameplay category and confidence heuristic.

The report deliberately does not include raw microphone or chirp audio,
location, serial number, Android ID, or ONNX dimension/material predictions.
The ambient noise floor is recorded as unavailable because no pre-chirp
ambient capture exists. See `PHYSICAL_VALIDATION_PROTOCOL.md` for the
repeatability and reference-measurement procedure.

---

## Step 9 — Game Acoustic API

**File:** `api/GameAcousticApi.kt`
**Function:** `GameAcousticApi.translateMetricsToGameProfile(metrics: RoomMetrics): GameAcousticProfile`

Called from `MainActivity` only on normal (non-diagnostic) scans.

```
isReliable = metrics.maxMicLevel > 0.005 AND metrics.rt60Result is RT60Result.Reliable

rt60 = if (RT60Result.Reliable) rt60Result.rt60 else 0.0

tier = when:
    !isReliable          → UNKNOWN
    rt60 < 0.2           → TIGHT_CORRIDOR
    rt60 in 0.2..0.6     → STANDARD_ROOM
    rt60 in 0.6..1.2     → LARGE_HALL
    rt60 > 1.2           → VAST_CAVERN

mapScale = TIGHT_CORRIDOR→0.75, STANDARD_ROOM→1.0, LARGE_HALL→1.5, VAST_CAVERN→2.5, UNKNOWN→1.0

audioReverb = clamp(rt60 / 2.0, 0.0, 1.0)
```

---

## Complete Data Flow Summary

```
generateLogChirp()
    → FloatArray[4800]  (18–22 kHz log-sweep, Hann-windowed)
           │
     ┌─────┴─────┐
     ▼           ▼
AudioTrack   AudioRecord
(play)       (capture → ShortArray → Float normalisation)
                   │
                   ├─► recordedBuffer: FloatArray[totalRecordSamples]
                   │        ├─ maxAmp, rms, clipCount (computed inline)
                   │        └─► diagnostic summary record (no raw audio)
                   │
                   └─► matchedFilter(recordedBuffer, chirp)
                               │
                        MatchedFilterResult
                               │
                        rir = filterResult.normalized
                               │
                   ┌───────────┴────────────┐
                   ▼                        ▼
           computeRT60(rir,          computeMelSpectrogram(rir)
           validLen)                        │
                   │                  FloatArray[128×128]
            RT60Result                      │
                   │               OnnxTensor(1,1,128,128)
                   │                        │
                   │               ortSession.run(...)
                   │                   │            │
                   │              dims[3]        logits[5]
                   │           width/length/     material
                   │              height         classes
                   │
           computeRawSpectrogram(recordedBuffer, 128, 128)
                   │
            FloatArray[128×128]  (visualisation, not fed to ONNX)
                   │
              ┌────┘
              ▼
         RoomMetrics  (all fields combined)
              │
     ┌────────┴────────┐
     ▼                 ▼
MainActivity      GameAcousticApi
(display UI)      (game profile)
```

The Godot game's `AcousticInterpreter.gd` applies a separate provisional
category/confidence heuristic to the versioned payload. The validation report
records that game's category and heuristic confidence without changing the
strict v1.0.0 game payload.
