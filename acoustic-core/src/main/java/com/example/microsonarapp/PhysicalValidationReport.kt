package com.example.microsonarapp

import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.abs

data class ValidationDeviceInfo(
    val model: String,
    val androidRelease: String,
    val apiLevel: Int
) {
    companion object {
        fun current(): ValidationDeviceInfo = ValidationDeviceInfo(
            model = Build.MODEL.orEmpty(),
            androidRelease = Build.VERSION.RELEASE.orEmpty(),
            apiLevel = Build.VERSION.SDK_INT
        )
    }
}

data class ValidationTestLabels(
    val deviceAlias: String = "",
    val environmentAlias: String = "",
    val conditionAlias: String = ""
)

/** Diagnostic export kept separate from the strict game-facing acoustic contract. */
object PhysicalValidationReport {
    const val SCHEMA_VERSION = "1.0.0"
    private const val NOISE_FLOOR_UNAVAILABLE_REASON =
        "No pre-chirp ambient recording is captured by the current acquisition pipeline."
    private const val CORRELATION_RATIO_METHOD =
        "Peak amplitude divided by RMS correlation outside plus/minus 2 ms of the peak; descriptive only."

    fun success(
        metrics: RoomMetrics,
        device: ValidationDeviceInfo,
        labels: ValidationTestLabels = ValidationTestLabels()
    ): JSONObject {
        val config = metrics.audioCaptureConfiguration ?: AudioCaptureConfiguration()
        val rt60 = metrics.rt60Result
        return root(
            scanId = metrics.scanId,
            timestampUtc = metrics.scanTimestampUtc,
            diagnostic = metrics.diagnosticScan,
            device = device,
            configuration = config,
            effects = effects(metrics),
            outcome = "success",
            labels = labels
        ).put("failure_reason", JSONObject.NULL)
            .put("failure_message", JSONObject.NULL)
            .put("signal_quality", signalQuality(
                metrics.maxMicLevel,
                metrics.micRmsAmplitude,
                metrics.clippingPercent,
                metrics.correlationPeakAmplitude,
                metrics.correlationPeakToSidelobeRmsRatio,
                metrics.irPeakSampleIndex,
                metrics.peakIsAtStart,
                metrics.warnings
            ))
            .put("impulse_response_quality", JSONObject()
                .put("status", if (metrics.peakIsAtStart) "peak_near_start" else "captured")
                .put("peak_sample_index", metrics.irPeakSampleIndex)
                .put("valid_window_length_samples", metrics.validWindowLengthSamples)
                .put("trimmed_length_samples", metrics.impulseResponse.size)
                .put("peak_is_at_start", metrics.peakIsAtStart)
                .put("peak_time_includes_uncompensated_device_latency", true))
            .put("decay_estimate", decay(rt60))
            .put("warnings", JSONArray(metrics.warnings))
            .put("gameplay_interpretation", gameplayInterpretation(metrics))
            .put("experimental_estimates_included", false)
    }

    fun failure(
        scanId: String,
        timestampUtc: String,
        diagnostic: Boolean,
        device: ValidationDeviceInfo,
        error: Throwable,
        failureReasonOverride: String? = null,
        labels: ValidationTestLabels = ValidationTestLabels()
    ): JSONObject {
        val scanFailure = error as? ScanFailureException
        val failure = ScanSerializer.failureFrom(error)
        val partial = scanFailure?.signalQuality
        val config = scanFailure?.audioCaptureConfiguration ?: AudioCaptureConfiguration()
        val warnings = partial?.warnings.orEmpty()
        return root(
            scanId = scanId,
            timestampUtc = timestampUtc,
            diagnostic = diagnostic,
            device = device,
            configuration = config,
            effects = scanFailure?.audioEffectsStatus?.let(::effects),
            outcome = "failure",
            labels = labels
        ).put("failure_reason", failureReasonOverride ?: failure.reason)
            .put("failure_message", failure.message?.take(MAX_FAILURE_MESSAGE_LENGTH).orNull())
            .put("signal_quality", partial?.let {
                signalQuality(
                    it.peakAmplitude,
                    it.rmsAmplitude,
                    it.clippingPercent,
                    it.correlationPeakAmplitude,
                    it.correlationPeakToSidelobeRmsRatio,
                    it.peakIndex,
                    it.peakIsAtStart,
                    it.warnings
                )
            }.orNull())
            .put("impulse_response_quality", partial?.let {
                JSONObject()
                    .put("status", if (it.peakIsAtStart) "peak_near_start" else "partial")
                    .put("peak_sample_index", it.peakIndex)
                    .put("valid_window_length_samples", JSONObject.NULL)
                    .put("trimmed_length_samples", JSONObject.NULL)
                    .put("peak_is_at_start", it.peakIsAtStart)
                    .put("peak_time_includes_uncompensated_device_latency", true)
            }.orNull())
            .put("decay_estimate", JSONObject()
                .put("status", "not_computed")
                .put("estimate_seconds", JSONObject.NULL)
                .put("reliability_status", "unavailable")
                .put("tail_duration_ms", JSONObject.NULL)
                .put("has_minus_5db_crossing", JSONObject.NULL)
                .put("has_minus_25db_crossing", JSONObject.NULL)
                .put("maximum_decay_db", JSONObject.NULL)
                .put("clipped", JSONObject.NULL))
            .put("warnings", JSONArray(warnings))
            .put("gameplay_interpretation", uncertainGameplayInterpretation())
            .put("experimental_estimates_included", false)
    }

    fun export(records: List<JSONObject>, exportedAtUtc: String): JSONObject =
        JSONObject()
            .put("format", "microsonar_physical_validation")
            .put("schema_version", SCHEMA_VERSION)
            .put("exported_at_utc", exportedAtUtc)
            .put("record_count", records.size)
            .put("records", JSONArray(records))

    private fun root(
        scanId: String,
        timestampUtc: String,
        diagnostic: Boolean,
        device: ValidationDeviceInfo,
        configuration: AudioCaptureConfiguration,
        effects: JSONObject?,
        outcome: String,
        labels: ValidationTestLabels
    ): JSONObject {
        val deviceModel = sanitize(device.model)
        val androidRelease = sanitize(device.androidRelease)
        return JSONObject()
            .put("record_id", UUID.randomUUID().toString())
            .put("schema_version", SCHEMA_VERSION)
            .put("scan_id", scanId)
            .put("scan_timestamp_utc", timestampUtc)
            .put("scan_mode", if (diagnostic) "diagnostic" else "normal")
            .put("outcome", outcome)
            .put("device", JSONObject()
                .put("model", deviceModel.orNull())
                .put("android_release", androidRelease.orNull())
                .put("api_level", device.apiLevel))
            .put("test_labels", JSONObject()
                .put("device_alias", sanitize(labels.deviceAlias).orNull())
                .put("environment_alias", sanitize(labels.environmentAlias).orNull())
                .put("condition_alias", sanitize(labels.conditionAlias).orNull()))
            .put("recording_configuration", configuration(configuration, diagnostic, effects))
    }

    private fun configuration(
        config: AudioCaptureConfiguration,
        diagnostic: Boolean,
        effects: JSONObject?
    ) = JSONObject()
        .put(
            "actual_hardware_configuration_available",
            config.actualInputSampleRateHz != null || config.actualOutputSampleRateHz != null
        )
        .put("input", JSONObject()
            .put("requested_sample_rate_hz", config.requestedSampleRateHz)
            .put("actual_sample_rate_hz", config.actualInputSampleRateHz.jsonNumber())
            .put("requested_channel_count", config.requestedInputChannelCount)
            .put("actual_channel_count", config.actualInputChannelCount.jsonNumber())
            .put("audio_source", config.audioSource)
            .put("encoding", config.inputEncoding)
            .put("minimum_buffer_size_bytes", config.minimumInputBufferBytes.jsonNumber())
            .put("allocated_buffer_size_bytes", config.allocatedInputBufferBytes.jsonNumber()))
        .put("output", JSONObject()
            .put("actual_sample_rate_hz", config.actualOutputSampleRateHz.jsonNumber())
            .put("channel_count", config.outputChannelCount.jsonNumber())
            .put("encoding", config.outputEncoding)
            .put("allocated_buffer_size_bytes", config.allocatedOutputBufferBytes.jsonNumber()))
        .put("recording_duration_ms", if (diagnostic) 1_500 else 600)
        .put("chirp", JSONObject()
            .put("frequency_start_hz", 18_000)
            .put("frequency_end_hz", 22_000)
            .put("sample_rate_hz", 48_000)
            .put("duration_ms", 100)
            .put("waveform", "logarithmic_sweep")
            .put("window", "hann")
            .put("nominal_amplitude_factor", 0.85))
        .put("audio_effects", effects.orNull())

    private fun effects(metrics: RoomMetrics) = JSONObject()
        .put("aec_available", metrics.aecAvailable)
        .put("aec_was_enabled_before_scan", metrics.aecWasEnabled)
        .put("aec_disabled_by_app", metrics.aecDisabledByApp)
        .put("agc_available", metrics.agcAvailable)
        .put("agc_was_enabled_before_scan", metrics.agcWasEnabled)
        .put("agc_disabled_by_app", metrics.agcDisabledByApp)
        .put("ns_available", metrics.nsAvailable)
        .put("ns_was_enabled_before_scan", metrics.nsWasEnabled)
        .put("ns_disabled_by_app", metrics.nsDisabledByApp)

    private fun effects(status: AudioEffectsStatus) = JSONObject()
        .put("aec_available", status.aecAvailable)
        .put("aec_was_enabled_before_scan", status.aecWasEnabled)
        .put("aec_disabled_by_app", status.aecDisabledByApp)
        .put("agc_available", status.agcAvailable)
        .put("agc_was_enabled_before_scan", status.agcWasEnabled)
        .put("agc_disabled_by_app", status.agcDisabledByApp)
        .put("ns_available", status.nsAvailable)
        .put("ns_was_enabled_before_scan", status.nsWasEnabled)
        .put("ns_disabled_by_app", status.nsDisabledByApp)

    private fun signalQuality(
        peak: Float,
        rms: Float,
        clippingPercent: Float,
        correlationPeak: Float,
        peakToSidelobe: Float?,
        peakIndex: Int,
        peakIsAtStart: Boolean,
        warnings: List<String>
    ) = JSONObject()
        .put("microphone_peak_amplitude", peak.jsonNumber())
        .put("microphone_rms_amplitude", rms.jsonNumber())
        .put("clipping_percent", clippingPercent.jsonNumber())
        .put("matched_filter_peak_amplitude", correlationPeak.jsonNumber())
        .put("peak_to_sidelobe_rms_ratio", peakToSidelobe.jsonNumber())
        .put("correlation_ratio_method", CORRELATION_RATIO_METHOD)
        .put("correlation_quality_status", if (peakIsAtStart) "peak_near_start" else "peak_detected")
        .put("impulse_response_peak_sample_index", peakIndex)
        .put("noise_floor", JSONObject()
            .put("status", "not_measured")
            .put("rms_amplitude", JSONObject.NULL)
            .put("reason", NOISE_FLOOR_UNAVAILABLE_REASON))
        .put("warnings", JSONArray(warnings))

    private fun decay(result: RT60Result): JSONObject {
        val reliable = result as? RT60Result.Reliable
        val estimate = reliable?.rt60?.takeIf { it.isFinite() && it >= 0f }
        val isReliable = estimate != null
        return JSONObject()
            .put("status", if (reliable != null && !isReliable) "invalid_signal" else status(result))
            .put("estimate_seconds", estimate.jsonNumber())
            .put("reliability_status", if (isReliable) "reliable" else "unreliable")
            .put("tail_duration_ms", result.tailMs.jsonNumber())
            .put("has_minus_5db_crossing", result.has5dB)
            .put("has_minus_25db_crossing", result.has25dB)
            .put("maximum_decay_db", abs(result.maxDecayDb).jsonNumber())
            .put("clipped", reliable?.rt60Clipped.orNull())
    }

    private fun status(result: RT60Result): String = when (result) {
        is RT60Result.Reliable -> "reliable"
        is RT60Result.InsufficientDecayRange -> "insufficient_decay"
        is RT60Result.RecordingTooShort -> "recording_too_short"
        is RT60Result.InvalidSignal -> "invalid_signal"
    }

    private fun gameplayInterpretation(metrics: RoomMetrics): JSONObject {
        val rt60 = (metrics.rt60Result as? RT60Result.Reliable)?.rt60
            ?.takeIf { it.isFinite() && it >= 0f } ?: return uncertainGameplayInterpretation()
        if (metrics.maxMicLevel <= 0.005f || !metrics.maxMicLevel.isFinite()) {
            return uncertainGameplayInterpretation()
        }

        var score = 1.0f
        if (metrics.clippingPercent > 1.0f) {
            score -= (metrics.clippingPercent * 0.08f).coerceIn(0.10f, 0.45f)
        }
        if (metrics.peakIsAtStart) score -= 0.35f
        if ((metrics.rt60Result as RT60Result.Reliable).rt60Clipped) score -= 0.20f
        if (metrics.maxMicLevel < 0.02f) score -= 0.25f
        else if (metrics.maxMicLevel < 0.05f) score -= 0.10f
        score = (score - (metrics.warnings.size * 0.10f).coerceAtMost(0.30f)).coerceIn(0.0f, 1.0f)

        val category = when {
            score < 0.40f -> "UNCERTAIN"
            metrics.maxMicLevel < 0.08f || metrics.correlationPeakAmplitude < 35.0f -> "OPEN_WEAK"
            rt60 >= 0.70f -> "REFLECTIVE"
            else -> "DAMPENED"
        }
        return JSONObject()
            .put("consumer", "MicroSonarGame AcousticInterpreter.gd")
            .put("category", category)
            .put("confidence_score", score)
            .put("confidence_tier", confidenceTier(score))
            .put("confidence_basis", "Existing provisional signal-quality heuristic; not calibrated.")
    }

    private fun uncertainGameplayInterpretation() = JSONObject()
        .put("consumer", "MicroSonarGame AcousticInterpreter.gd")
        .put("category", "UNCERTAIN")
        .put("confidence_score", 0.0)
        .put("confidence_tier", "low")
        .put("confidence_basis", "No reliable scan result; not calibrated.")

    private fun confidenceTier(score: Float): String =
        if (score >= 0.75f) "high" else if (score >= 0.40f) "medium" else "low"

    private fun sanitize(value: String): String? =
        value.filter { it >= ' ' && it != '\u007f' }.trim().take(80).takeIf { it.isNotEmpty() }

    private fun Float?.jsonNumber(): Any =
        this?.takeIf { it.isFinite() }?.toDouble() ?: JSONObject.NULL

    private fun Int?.jsonNumber(): Any = this ?: JSONObject.NULL

    private fun Any?.orNull(): Any = this ?: JSONObject.NULL

    private fun String?.orNull(): Any = this ?: JSONObject.NULL

    private const val MAX_FAILURE_MESSAGE_LENGTH = 512
}
