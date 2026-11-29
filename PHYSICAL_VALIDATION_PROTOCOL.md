# Physical-device validation protocol

## Status and scope

This protocol is ready to run, but no physical-device measurements have been
collected as part of this change. JVM tests and Android builds do not validate
the behavior of real `AudioTrack`, `AudioRecord`, phone transducers, or OEM
audio processing.

The existing 18–22 kHz chirp and interpretation thresholds are provisional.
This workflow records observations; it does not tune thresholds or change
gameplay categories automatically. Current RT60-like decay estimates must not
be described as standard architectural RT60 measurements without independent,
frequency-appropriate validation. ONNX dimensions and material predictions
remain experimental and are excluded from the validation export.

## Diagnostic export

In the Android app, each successful or failed scan is appended to the private
validation log. Select **Export Validation JSON** to save an aggregate report.
The export uses
[`validation/physical_validation_report.schema.json`](./validation/physical_validation_report.schema.json)
and contains one record per attempt, including failures.

The export includes only the device model, Android release/API level, optional
anonymous device/environment/condition labels, requested and reported audio
configuration, scan measurements, quality status, warnings, and provisional
gameplay interpretation. It does not include serial numbers, Android IDs,
location, user accounts, or captured microphone/chirp audio.
Ambient noise floor is explicitly `not_measured`: the current engine does not
capture a pre-chirp silence interval.

Keep the raw export unchanged. Analyze a copy and retain its schema version,
app commit/build identifier, and test-condition notes alongside results.

## Experimental setup

1. Freeze the app commit, build variant, contract version, interpretation
   thresholds, scan mode, Android settings, and device volume before a run.
   Record the commit/build identifier in the report template.
2. Use a stable mount or positioning jig. Mark the phone microphone/speaker
   orientation and the reference surface; do not hand-hold repeatability runs.
3. Use a consistent chirp setup and keep people, movable objects, doors,
   curtains, HVAC state, and playback volume unchanged within a condition.
4. Enter anonymous device (`D1`), environment (`E1`), and condition labels in
   the app before each scan. Labels are optional and should not contain a
   person's name, address, or location.
5. Record basic surface/occupancy notes in the report template. Do not include
   an address or GPS coordinates.
6. Export after each test block. Include failed, timed-out, clipped, and
   unreliable scans; do not discard them from the denominator.

## Test matrix

Run at least 10 consecutive scans for each fixed-position condition as an
initial repeatability screen. Increase the count and preregister a formal
sample-size rationale before making quantitative claims.

| Block | Variables held fixed | Variable changed |
|---|---|---|
| Same-position repeatability | Device, environment, support, speaker/mic orientation, distance, volume | Scan repetition only |
| Orientation | Device, environment, marked distance, volume | Rotate device relative to the primary surface through 0°, 90°, 180°, and 270° |
| Distance | Device, environment, orientation, volume | Use documented distances such as 0.5 m, 1 m, and 2 m from the chosen reflector |
| Environment | Device, orientation, distance, volume | Quiet furnished room, more reflective room/hall, damped room, and open/outdoor condition |
| Background noise | Device, position, orientation, volume | Quiet baseline and documented safe background-noise conditions (for example fan or ordinary conversation at a measured level) |
| Cross-device | Environment, mount, orientation, distance, volume, procedure | Device model; test every model in every environment where possible |

Use the same reference geometry in the orientation and distance blocks. Avoid
changing orientation and distance in the same comparison. Repeat a baseline
condition at the beginning and end of a session to reveal drift. Record
temperature/humidity only when measured with available instruments and
relevant to the comparison; do not estimate them.

## Reference measurements

- **Geometry:** Measure room dimensions independently with a laser distance
  meter or tape. Record measurement method and uncertainty. These measurements
  are references only; the app's ONNX dimension estimates are not validated
  physical measurements.
- **Decay/acoustics:** If evaluating decay, use a calibrated measurement
  microphone and a documented reference source/acquisition chain. Record the
  reference method, calibration date, frequency response, measurement
  position, and frequency bands. Compare like-for-like frequency bands and
  report limitations; a broadband architectural RT60 reference is not
  automatically comparable to a near-ultrasonic 18–22 kHz scan.
- **Material:** Only use known, documented surfaces and a preregistered
  independent labeling method. Do not claim material identification accuracy
  from visual guesses or from the model's own predictions.
- If an appropriate reference instrument is unavailable, state that the block
  is exploratory/repeatability-only and do not report absolute accuracy.

## Analysis

1. Validate every export against the checked-in JSON Schema. Preserve every
   record and account for duplicate/invalid records explicitly.
2. Report total attempted scans, successes, failures by reason, unreliable
   decay results, clipping rate, and warning rate. Include failure rates and
   denominators alongside successful-scan summaries.
3. For each device × environment × position/orientation condition, report
   distributions (median, interquartile range, mean, standard deviation, and
   coefficient of variation where meaningful) for microphone peak/RMS,
   clipping, matched-filter peak and peak-to-sidelobe ratio, IR peak location,
   decay status/estimate, and gameplay confidence.
4. Keep raw values and interpreted categories separate. A gameplay confidence
   score is the existing provisional quality heuristic, not a probability of
   physical correctness.
5. Separate hardware and environment effects with a crossed design: run the
   same devices across the same environments and geometry. Do not attribute a
   change to the room if device, orientation, distance, volume, or audio
   effects also changed.
6. Record missing values as unavailable and explain why. In particular, do
   not substitute correlation sidelobe level for ambient noise floor.
7. Freeze thresholds during collection. Do not automatically adjust any
   threshold from these scans or from a small sample. If a later threshold
   study is approved, preregister candidate values, evaluation metrics, sample
   size, and a held-out validation set before analyzing it.

## Repeatability criteria and decision gate

Before collecting data, define acceptable within-condition variation and
failure-rate limits for the intended use. The project currently has no
validated acceptance values, so this protocol does not invent pass thresholds.
Review confidence intervals, device/environment interactions, failures, and
reference-measurement uncertainty before deciding whether a metric is fit for
use.

Do not claim standard architectural RT60 accuracy, accurate room dimensions,
or physical material identification unless independent reference testing
demonstrates those claims on representative devices and environments.

