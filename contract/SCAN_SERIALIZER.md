# ScanSerializer implementation notes

`ScanSerializer` emits the existing v1.0.0 field names and enum values. The schema
requires a few values that were previously computed in `SonarEngine` and then
discarded from `RoomMetrics`: recording RMS/clipping, correlation peak/index,
audio-effect availability/state, and scan mode/id. These were added as trailing
defaulted `RoomMetrics` properties, keeping existing Kotlin call sites compatible;
the real scan path fills them from its already-computed values.

`ScanFailureException` now has defaulted failure-code and partial-quality
properties. The silent-microphone and no-reflection paths populate them from
measurements already available in `runSweep()`, preserving compatibility with
existing `ScanFailureException(message)` callers and the unchanged JSON
contract.

`RoomMetrics` contains non-null primitive measurement fields, and several
trailing metadata values default to zero for legacy callers. Those defaults
cannot distinguish an unavailable value from an actual zero. The real
`SonarEngine.runSweep()` path populates these values; the serializer should not
silently convert non-finite required quality measurements to zero. The minimal
contract-compatible policy is to fail serialization explicitly when required
measurements are invalid. Zero RMS paired with a non-zero peak is rejected as
an incomplete legacy `RoomMetrics` value; finite zero remains valid where the
acquisition semantics permit it.

`GameAcousticProfile` assumes a `Reliable` RT60 is a finite, non-negative value,
but its current translator does not validate that assumption. The serializer
handles this without changing `GameAcousticApi`: an invalid
`RT60Result.Reliable` is normalized to the existing `InvalidSignal` state for
serialization and the safe `UNKNOWN` game profile is derived from that
normalized result.

The contract requires finite numeric ONNX outputs even when implausible, with
an explicit experimental disclaimer. Finite out-of-range dimensions remain raw
experimental outputs and are never described as validated measurements. If a
required ONNX numeric result is non-finite, serialization rejects it rather
than inventing a physical value or emitting invalid JSON. Optional RT60 values
are emitted as JSON `null` when unavailable.

`serializeFailure()` always emits all top-level v1.0.0 keys, nulls measurement
sections, and emits a `failure` outcome. A weak-but-completed RT60 is emitted as
`success` with the appropriate unreliable status and game profile.

Non-finite or out-of-range required signal and ML measurements are rejected
instead of being clamped or replaced with zero. A finite peak below the
contract's silence threshold raises a typed `SILENT_MIC` failure; a
zero/undetectable correlation peak raises `NO_REFLECTION`. `failureFrom()` keeps
these codes and the partial signal quality for a failure payload. The scan ID is generated in UTC by
`SonarEngine`, and `timestamp_utc` is derived from that scan ID unless explicitly
provided. The serialized volume is derived from the three raw dimension outputs,
and `dims_plausible` is only true when all dimensions are in the schema's
plausible range.
