# MicroSonarApp — Acoustic Data Contract

**Contract version:** `1.0.0`
**Schema file:** [`contract/acoustic_data_contract.schema.json`](contract/acoustic_data_contract.schema.json)
**Source engines:** `SonarEngine.kt` · `GameAcousticApi.kt`
**Consumer:** Godot game engine (GDScript JSON dictionary)

---

## Purpose

This document defines the versioned JSON data contract produced by the MicroSonarApp acoustic engine and consumed by a Godot game. It specifies every field, its type, units, valid range, and origin in the Kotlin source code.

The contract is designed so the Godot side can be fully implemented and tested against fixtures before the Android integration exists.

---

## Versioning Policy

The contract version follows **Semantic Versioning 2.0.0** (`MAJOR.MINOR.PATCH`).

| Increment | Trigger |
|---|---|
| `MAJOR` | A field is removed, renamed, or its semantic meaning changes; a new required field is added; a type changes incompatibly |
| `MINOR` | A new **optional** field is added; a new enum value is added to an existing field |
| `PATCH` | Documentation fix only; no structural change |

The Godot consumer **must** reject payloads whose `contract_version` MAJOR differs from its own. It **should** accept and ignore unknown fields introduced in a higher MINOR version.

---

## Failure vs. Success Shape

The top-level `scan_status.outcome` field is the discriminator:

- `"success"` — The scan completed. All sections below `device_audio_config` are present and non-null.
- `"failure"` — `ScanFailureException` was thrown before DSP ran. Sections `dsp_features`, `acoustic_characteristics`, `ml_estimates`, and `game_profile` are `null`. `signal_quality` is populated if the microphone completed recording before the failure (e.g., `SILENT_MIC`); it is `null` for hardware initialisation failures.

> [!IMPORTANT]
> A `"success"` outcome does **not** mean the measurements are reliable. Always check `dsp_features.rt60_status`, `ml_estimates.dims_plausible`, and `game_profile.is_reliable` independently.

---

## Top-Level Envelope

| Field | Type | Description |
|---|---|---|
| `contract_version` | `string` | Semantic version of this contract spec. Currently `"1.0.0"` |
| `scan_id` | `string` | Timestamp-based identifier in `yyyyMMdd_HHmmss` format (UTC). Unique per scan. Source: `SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())` |
| `timestamp_utc` | `string` | ISO 8601 UTC timestamp of scan start |
| `scan_mode` | `string` | `"normal"` (0.6 s recording) or `"diagnostic"` (1.5 s recording) |

---

## `scan_status` — always present

| Field | Type | Description |
|---|---|---|
| `outcome` | `string` | `"success"` or `"failure"` |
| `failure_reason` | `string \| null` | Machine-readable failure code when `outcome = "failure"`. See table below. `null` on success. |
| `failure_message` | `string \| null` | Human-readable failure description from `ScanFailureException.message`. `null` on success. |

### `failure_reason` values

| Value | Trigger | Source location |
|---|---|---|
| `"SILENT_MIC"` | `maxAmp < 0.002` after full recording | `SonarEngine.runSweep()` line ~348 |
| `"NO_REFLECTION"` | Matched-filter `maxAbsVal < 1e-6` on non-silent recording | `SonarEngine.runSweep()` line ~374 |
| `"HARDWARE_INIT_FAILED"` | `recorder.state != STATE_INITIALIZED` | `SonarEngine.runSweep()` line ~272 |
| `"AUDIO_READ_ERROR"` | `AudioRecord.read` returned `ERROR_DEAD_OBJECT` or unrecoverable error | `SonarEngine.runSweep()` read loop |
| `"HARDWARE_UNSUPPORTED"` | `AudioRecord.getMinBufferSize` returned ≤ 0 | `SonarEngine.runSweep()` line ~254 |
| `"UNKNOWN_ERROR"` | Any other uncaught exception | Catch-all in serialisation layer |

---

## `device_audio_config` — always present

Fixed hardware parameters used for this scan. All values are constants from `SonarEngine.companion object`.

| Field | Type | Unit | Value (current) | Description |
|---|---|---|---|---|
| `sample_rate_hz` | `integer` | Hz | `48000` | ADC and DAC sample rate. `AudioFormat.ENCODING_PCM_16BIT` capture; `ENCODING_PCM_FLOAT` playback |
| `chirp_frequency_start_hz` | `integer` | Hz | `18000` | Log-chirp start frequency (`F_START`) |
| `chirp_frequency_end_hz` | `integer` | Hz | `22000` | Log-chirp end frequency (`F_END`) |
| `chirp_duration_ms` | `integer` | ms | `100` | Chirp duration = `CHIRP_DURATION_S × 1000` |
| `recording_duration_ms` | `integer` | ms | `600` or `1500` | Total microphone capture window. `600` for normal; `1500` for diagnostic |
| `aec_available` | `boolean` | — | device-dependent | Whether `AcousticEchoCanceler.isAvailable()` returned true |
| `aec_was_enabled_before_scan` | `boolean` | — | device-dependent | Whether AEC was enabled on the session before the app touched it |
| `aec_disabled_by_app` | `boolean` | — | device-dependent | Whether the app successfully disabled AEC. `false` if AEC was already off or unavailable |
| `agc_available` | `boolean` | — | device-dependent | Whether `AutomaticGainControl.isAvailable()` returned true |
| `agc_was_enabled_before_scan` | `boolean` | — | device-dependent | Whether AGC was enabled before the scan |
| `agc_disabled_by_app` | `boolean` | — | device-dependent | Whether the app successfully disabled AGC |
| `ns_available` | `boolean` | — | device-dependent | Whether `NoiseSuppressor.isAvailable()` returned true |
| `ns_was_enabled_before_scan` | `boolean` | — | device-dependent | Whether NS was enabled before the scan |
| `ns_disabled_by_app` | `boolean` | — | device-dependent | Whether the app successfully disabled NS |

> [!NOTE]
> AEC, AGC, and NS are disabled because they corrupt the echo signal needed for RT60 measurement. AEC specifically subtracts the speaker output from the microphone — exactly the signal the sonar relies on. If `aec_disabled_by_app` is `false` while `aec_available` and `aec_was_enabled_before_scan` are both `true`, the RT60 measurement quality may be degraded.

---

## `signal_quality` — present on success; present on `SILENT_MIC` failure; `null` on hardware failures

Describes the raw microphone recording quality before any DSP.

| Field | Type | Unit | Range | Description |
|---|---|---|---|---|
| `mic_peak_amplitude` | `number` | normalised (0.0–1.0 FS) | [0.0, 1.0] | Maximum absolute sample value across the recording. Computed as `max(abs(shortBuffer[i] / 32768.0f))`. Values below `0.002` trigger `SILENT_MIC` failure. Values at `1.0` indicate hardware clipping. |
| `mic_rms_amplitude` | `number` | normalised (0.0–1.0 FS) | [0.0, 1.0] | Root-mean-square amplitude of the full recording. `sqrt(sum(sample²) / N)`. Provides a measure of average signal energy. |
| `clipping_percent` | `number` | % | [0.0, 100.0] | Percentage of samples at or above `abs = 0.999` (within one quantisation step of PCM_16BIT full scale). Values above `1.0%` trigger a clipping warning. |
| `ir_peak_sample_index` | `integer` | samples | ≥ 0 | Index of the matched-filter peak in the full-length correlation output. Equivalent to the detected round-trip delay in samples. |
| `ir_peak_time_ms` | `number` | ms | ≥ 0.0 | `ir_peak_sample_index / 48000 × 1000`. Includes device audio round-trip latency (not calibrated). |
| `correlation_peak_amplitude` | `number` | normalised | > 0.0 | Absolute peak of the raw (un-normalised) cross-correlation. Indicates how strongly the reference chirp was detected in the recording. Low values relative to the noise floor suggest weak or absent reflections. |
| `peak_is_at_start` | `boolean` | — | — | `true` when `ir_peak_sample_index < 96` (2 ms at 48 kHz). Indicates the peak likely represents electronic bleed-through or the direct-path chirp onset rather than a room reflection. |
| `warnings` | `array of string` | — | — | Non-fatal quality warning messages accumulated during the scan. Empty array `[]` = no warnings. Each string is human-readable. Possible entries: clipping warning, peak-at-start warning, RT60 tail-clip warning, dimension plausibility warning. |

---

## `dsp_features` — present on success; `null` on failure

Physics-based digital signal processing features derived from the cross-correlation of the recording with the reference chirp.

| Field | Type | Unit | Description |
|---|---|---|---|
| `rt60_status` | `string` | — | Outcome of the RT60 (Reverberation Time) calculation. See status table below. |
| `rt60_seconds` | `number \| null` | seconds | RT60 value in seconds. **Present only when `rt60_status = "reliable"`**. `null` for all other statuses. Computed by the T20 method: time for energy to drop from −5 dB to −25 dB (Schroeder backward integral), multiplied by 3. |
| `rt60_clipped` | `boolean` | — | `true` when the −25 dB energy crossing was detected within 20 ms of the end of the valid recording window. When `true`, the actual RT60 may be longer than the measured value because the decay tail was cut off. Only meaningful when `rt60_status = "reliable"`. |
| `ir_tail_ms` | `number` | ms | Available tail length after the IR peak = `(validWindowLength − peakIndex) / 48000 × 1000`. Minimum of 100 ms is required for a T20 measurement. |
| `has_minus_5db_crossing` | `boolean` | — | Whether the Schroeder backward-integral energy decay crossed −5 dB within the available tail. Required for a reliable RT60. |
| `has_minus_25db_crossing` | `boolean` | — | Whether the decay crossed −25 dB. Required for a reliable RT60. |
| `max_decay_db` | `number` | dB | ≥ 0.0 | Maximum decay achieved in the backward-integral. `abs(minDb)` over the tail. Values below 20 dB indicate `rt60_status = "insufficient_decay"`. |

### `rt60_status` values

| Value | Kotlin type | Meaning |
|---|---|---|
| `"reliable"` | `RT60Result.Reliable` | Both −5 dB and −25 dB crossings found; `rt60_seconds` is valid |
| `"insufficient_decay"` | `RT60Result.InsufficientDecayRange` | Tail exists but energy did not decay 20 dB; room may be anechoic or recording duration too short |
| `"recording_too_short"` | `RT60Result.RecordingTooShort` | Tail after IR peak is shorter than 100 ms (4 800 samples); no meaningful decay measurement possible |
| `"invalid_signal"` | `RT60Result.InvalidSignal` | IR peak is below `1e-6` or the backward-integral energy is effectively zero; signal is unusable |

---

## `acoustic_characteristics` — present on success; `null` on failure

Human-readable interpretation of the DSP features. Derived entirely from `rt60_status` and `rt60_seconds`. **No machine learning is involved in this section.**

| Field | Type | Description |
|---|---|---|
| `room_type_label` | `string` | Rule-based environment description derived from `rt60_seconds`. See table below. |
| `rt60_seconds` | `number \| null` | Convenience copy of `dsp_features.rt60_seconds`. `null` when RT60 is not reliable. |
| `rt60_status_text` | `string` | Human-readable status string shown in the app UI. Examples: `"0.42 s"`, `"Unreliable (Max Decay: -8.3 dB)"`, `"0.73 s (may be truncated)"`. |

### `room_type_label` values

| RT60 range | Label |
|---|---|
| `< 0.35 s` | `"Small Damped Room (Office / Closet)"` |
| `0.35 – 0.75 s` | `"Medium Standard Room (Bedroom)"` |
| `0.75 – 1.2 s` | `"Large Echoey Space (Hallway / Tile)"` |
| `> 1.2 s` | `"Vast Acoustic Environment (Hall / Cave)"` |
| RT60 not reliable | `"Uncertain Environment (Scan Rejected)"` |

> [!CAUTION]
> These labels are coarse heuristics derived from a single RT60 measurement under uncontrolled conditions. They are not scientifically calibrated room classifications.

---

## `ml_estimates` — present on success; `null` on failure

Outputs from the ONNX neural network (`sonar_model.onnx`). **All values in this section are experimental estimates.** See disclaimer below.

| Field | Type | Unit | Description |
|---|---|---|---|
| `dims_plausible` | `boolean` | — | `true` if all three ONNX dimension outputs lie within the plausibility range [0.5 m, 50.0 m]. `false` does not suppress the values — they are still included for inspection. The Godot consumer **must not use dimensions for gameplay logic when `dims_plausible = false`.** |
| `width_m` | `number` | metres | ONNX regression output[0][0]. Raw model prediction, unvalidated. |
| `length_m` | `number` | metres | ONNX regression output[0][1]. Raw model prediction, unvalidated. |
| `height_m` | `number` | metres | ONNX regression output[0][2]. Raw model prediction, unvalidated. |
| `volume_m3` | `number` | m³ | `width_m × length_m × height_m`. Derived. Not independently measured. |
| `dominant_material` | `string` | — | The material class with the highest logit. One of: `"Concrete"`, `"Drywall"`, `"Wood"`, `"Carpet"`, `"Glass"`. Corresponds to `argmax(logits)` over the 5-class ONNX output. |
| `material_confidence` | `number` | probability | Softmax probability of the dominant material. Range [0.0, 1.0]. A value of `0.2` means the model assigns 20% probability to the winning class — close to random (1/5 = 0.2 for 5 classes). Values below `0.4` should be treated as low-confidence. |
| `experimental_disclaimer` | `string` | — | Fixed string: `"ML dimension and material estimates are experimental. No scientific validation has been performed. Do not use for safety-critical or engineering decisions."` |

> [!WARNING]
> The training data, architecture, and accuracy of `sonar_model.onnx` are not documented in this repository. Dimension and material estimates should be treated as directional hints only. They are **not** validated measurements.

---

## `game_profile` — present on success; `null` on failure

Processed acoustic data translated for direct consumption by a game engine. Source: `GameAcousticApi.translateMetricsToGameProfile()`.

| Field | Type | Unit | Description |
|---|---|---|---|
| `environment_tier` | `string` | — | Coarse environment classification derived from RT60. See tier table below. |
| `reverb_time_sec` | `number` | seconds | Copy of `rt60_seconds`. `0.0` when RT60 is not reliable. |
| `suggested_map_scale` | `number` | multiplier | Suggested game-map scale factor relative to a 1.0× baseline. See tier table. |
| `suggested_audio_reverb_level` | `number` | normalised [0.0, 1.0] | `clamp(rt60_seconds / 2.0, 0.0, 1.0)`. Intended as a wet/dry reverb mix parameter for the game audio engine. `0.0` = dry; `1.0` = fully wet. |
| `is_reliable` | `boolean` | — | `true` only when `mic_peak_amplitude > 0.005` **and** `rt60_status = "reliable"`. When `false`, the Godot consumer should use default/fallback acoustic parameters. |

### `environment_tier` values and game parameters

| Tier | RT60 condition | `suggested_map_scale` | Notes |
|---|---|---|---|
| `"TIGHT_CORRIDOR"` | reliable and < 0.2 s | `0.75` | Heavily damped; small enclosed space |
| `"STANDARD_ROOM"` | reliable and 0.2–0.6 s | `1.0` | Typical indoor room |
| `"LARGE_HALL"` | reliable and 0.6–1.2 s | `1.5` | Open space, hard surfaces |
| `"VAST_CAVERN"` | reliable and > 1.2 s | `2.5` | Highly reverberant |
| `"UNKNOWN"` | not reliable | `1.0` | Fallback; use default game parameters |

> [!NOTE]
> `is_reliable = false` with `environment_tier = "UNKNOWN"` is the **safe fallback state**. The Godot consumer should handle this gracefully without breaking game logic.

---

## Godot Integration Notes

### Parsing

```gdscript
var result = JSON.parse_string(json_string)
if result == null:
    push_error("Invalid JSON payload")
    return

var version = result.get("contract_version", "")
var major = int(version.split(".")[0])
if major != 1:
    push_error("Incompatible contract major version: " + version)
    return

var outcome = result.scan_status.outcome
if outcome == "failure":
    handle_scan_failure(result.scan_status)
    return

var profile = result.game_profile
if not profile.is_reliable:
    apply_default_acoustic_parameters()
    return

apply_acoustic_parameters(profile)
```

### Recommended field access pattern

```gdscript
func apply_acoustic_parameters(profile: Dictionary) -> void:
    var tier = profile.get("environment_tier", "UNKNOWN")
    var map_scale = profile.get("suggested_map_scale", 1.0)
    var reverb_level = profile.get("suggested_audio_reverb_level", 0.0)
    # Apply to game systems...
```

### Delivery mechanism (not yet implemented in Android app)

The contract does not currently specify a transport mechanism. Candidate approaches:
1. **Local HTTP server on Android** — Android exposes a `GET /scan` endpoint; Godot polls or requests via `HTTPRequest`.
2. **Android Intent / Broadcast** — Godot Android plugin receives a broadcast with the JSON payload.
3. **File polling** — Android writes `scan_latest.json` to shared storage; Godot polls on a timer.
4. **Bluetooth / Wi-Fi Direct** — Android streams to a PC running Godot.

The JSON schema and fixtures in `contract/` allow Godot integration to be developed and tested independently of whichever transport is chosen.

---

## What This Contract Does NOT Claim

- **Room dimensions are not validated.** `width_m`, `length_m`, and `height_m` are raw ONNX model outputs. No ground-truth accuracy figures exist.
- **Material identification is not scientifically accurate.** It is a 5-class neural network trained on unknown data.
- **RT60 is not calibrated.** It is a physics-based estimate (T20 method) subject to the limitations documented in `KNOWN_LIMITATIONS.md`.
- **`is_reliable = true` does not guarantee accuracy.** It only means the signal was above the noise floor and the RT60 algorithm found both required dB crossings.

---

## Changelog

| Version | Date | Changes |
|---|---|---|
| `1.0.0` | 2026-11-28 | Initial release. All fields derived from `SonarEngine.kt` v2 and `GameAcousticApi.kt` v1. |
