# MicroSonar physical validation and calibration report

> **Do not treat this report as evidence of standard architectural RT60,
> room-dimension, or material-identification accuracy without suitable
> independent validation. Thresholds are provisional and must remain frozen
> during data collection.**

## 1. Experiment overview

- Study/report ID:
- Date range (UTC):
- Responsible operator(s):
- App commit/build variant:
- Android contract version:
- Physical validation protocol version:
- Objective and preregistered questions:
- Deviations from protocol:

## 2. Experimental setup

- Room/environment aliases (no address/GPS):
- Room dimensions and independent measurement method:
- Main reflecting surface and its location:
- Phone support/mounting arrangement:
- Phone position and orientation definition:
- Phone-to-reference distance(s):
- Door, window, furniture, occupancy, and HVAC state:
- Background-noise conditions and measurement instrument:
- Device volume/settings and how held constant:
- Scan mode and chirp/recording configuration:
- Number of scans planned per condition:

## 3. Device information

| Alias | Device model | Android release/API | App build | Audio effects reported | Notes |
|---|---|---|---|---|---|
| D1 | | | | | |

Do not record serial numbers, Android IDs, account identifiers, or location.

## 4. Ground-truth/reference method

- Reference instrument(s), model and calibration status/date:
- Reference source and measurement procedure:
- Reference frequency range/bands:
- Measurement positions and orientations:
- Geometry measurement instrument and uncertainty:
- Surface/material labels and independent evidence:
- Known incompatibilities between reference and phone measurements:
- If no suitable reference was available, state: **repeatability/exploratory
  results only; no absolute accuracy claim**.

## 5. Results

### Scan accounting

| Device | Environment | Condition | Attempts | Successes | Failures | Unreliable decay | Clipped | Warnings |
|---|---|---|---:|---:|---:|---:|---:|---:|
| | | | | | | | | |

Include failure rates with denominators and failure reasons; do not summarize
successful scans alone.

### Measurement summary

| Device | Environment | Condition | Metric | N | Median | IQR | Mean | SD/CV | Reference result/uncertainty |
|---|---|---|---|---:|---:|---:|---:|---:|---|
| | | | Mic peak/RMS | | | | | | |
| | | | Clipping % | | | | | | |
| | | | Matched-filter peak | | | | | | |
| | | | Peak-to-sidelobe RMS ratio | | | | | | |
| | | | IR peak index/time | | | | | | |
| | | | Decay estimate/status | | | | | | |
| | | | Gameplay category/confidence | | | | | | |

- Export file(s) and schema validation result:
- Confidence intervals and method:
- Missing/unavailable measurements and reasons:
- Any invalid or duplicate records and handling:

## 6. Repeatability

- Fixed-position/orientation repetition count:
- Within-condition variability:
- Start/end baseline drift:
- Orientation effect:
- Distance effect:
- Background-noise effect:
- Device-model effect:
- Environment effect:
- Device × environment interaction:
- Failed and unreliable scan rates:

## 7. Sources of error

Consider phone speaker/microphone frequency response, Android OEM AEC/AGC/NS
behavior, output/input latency, sequential AudioRecord/AudioTrack start,
sample-rate/resampling behavior, mounting and placement uncertainty, changing
background noise, clipping, temperature/humidity if measured, reference
instrument uncertainty, and limited recording/decay window.

Observed sources and estimated impact:

## 8. Limitations

- The chirp is near-ultrasonic (18–22 kHz); device transducer response varies.
- No pre-chirp ambient recording exists, so ambient noise floor is unavailable.
- AEC/AGC/NS status is observed/attempted, but OEM processing may remain.
- Current JVM tests do not exercise physical AudioTrack/AudioRecord hardware.
- The game categories and confidence thresholds are provisional heuristics.
- ONNX dimension and material estimates are experimental, not validated
  physical measurements.
- The current short capture and frequency range do not establish standard
  architectural RT60 accuracy.
- Additional project-specific limitations:

## 9. Conclusions and decisions

- Evidence supported by the reference measurements:
- Evidence limited to repeatability:
- Claims not supported:
- Thresholds changed? **No** / If yes, link a separately approved,
  preregistered threshold study and held-out validation:
- Recommended next experiment:
- Hardware validation status: **Incomplete** until the required physical-device
  scans and reference comparisons have actually been run.

