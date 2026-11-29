package com.example.microsonarapp

import com.example.microsonarapp.api.GameAcousticApi
import com.example.microsonarapp.api.GameAcousticProfile
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs

/** Serializes scan results using the existing acoustic contract v1.0.0. */
object ScanSerializer {
    const val CONTRACT_VERSION = "1.0.0"
    private const val SAMPLE_RATE = 48_000
    private const val EXPERIMENTAL_DISCLAIMER = "ML dimension and material estimates are experimental. No scientific validation has been performed. Do not use for safety-critical or engineering decisions."

    /** Optional acquisition metadata unavailable from legacy RoomMetrics callers. */
    data class Metadata(
        val scanId: String = utcScanId(),
        val timestampUtc: String = "",
        val diagnostic: Boolean = false,
        val aecAvailable: Boolean = false, val aecWasEnabled: Boolean = false, val aecDisabledByApp: Boolean = false,
        val agcAvailable: Boolean = false, val agcWasEnabled: Boolean = false, val agcDisabledByApp: Boolean = false,
        val nsAvailable: Boolean = false, val nsWasEnabled: Boolean = false, val nsDisabledByApp: Boolean = false,
        val correlationPeakAmplitude: Float? = null,
        val irPeakSampleIndex: Int? = null,
        val debug: Debug? = null
    )
    data class Debug(val trimmedLength: Int? = null, val validWindowLength: Int? = null, val onnxModelSizeBytes: Int? = null)

    /** Failure payload. A failure remains distinct from a successful scan with weak RT60. */
    data class Failure(
        val reason: String = "UNKNOWN_ERROR",
        val message: String? = null,
        val signal: SignalQuality? = null
    )
    data class SignalQuality(
        val peak: Float, val rms: Float, val clippingPercent: Float,
        val peakIndex: Int, val correlationPeakAmplitude: Float, val peakIsAtStart: Boolean, val warnings: List<String> = emptyList()
    )

    /** Maps scan failures to existing contract codes and preserves measured partial quality when available. */
    fun failureFrom(error: Throwable): Failure {
        val text = error.message.orEmpty()
        val scanFailure = error as? ScanFailureException
        val reason = when {
            scanFailure != null && scanFailure.failureReason in FAILURE_REASONS -> scanFailure.failureReason
            text.contains("signal is silent", ignoreCase = true) -> "SILENT_MIC"
            text.contains("matched filter", ignoreCase = true) || text.contains("reflection", ignoreCase = true) -> "NO_REFLECTION"
            text.contains("not supported", ignoreCase = true) || text.contains("unsupported", ignoreCase = true) -> "HARDWARE_UNSUPPORTED"
            text.contains("read failed", ignoreCase = true) || text.contains("dead object", ignoreCase = true) -> "AUDIO_READ_ERROR"
            text.contains("initialise", ignoreCase = true) || text.contains("initialize", ignoreCase = true) ||
                text.contains("AudioRecord", ignoreCase = true) || text.contains("AudioTrack", ignoreCase = true) -> "HARDWARE_INIT_FAILED"
            else -> "UNKNOWN_ERROR"
        }
        val partialSignal = scanFailure?.signalQuality?.let {
            SignalQuality(it.peakAmplitude, it.rmsAmplitude, it.clippingPercent, it.peakIndex,
                it.correlationPeakAmplitude, it.peakIsAtStart, it.warnings)
        }
        return Failure(reason, text.takeIf { it.isNotBlank() }, partialSignal)
    }

    fun serialize(metrics: RoomMetrics, metadata: Metadata = Metadata()): String {
        val scanId = metrics.scanId.takeIf(::isValidScanId) ?: metadata.scanId
        val md = metadata.copy(
            scanId = scanId,
            timestampUtc = metadata.timestampUtc.takeIf(::isUtcTimestamp)
                ?: timestampFromScanId(scanId) ?: utcTimestamp(),
            diagnostic = metrics.diagnosticScan,
            aecAvailable = metrics.aecAvailable, aecWasEnabled = metrics.aecWasEnabled, aecDisabledByApp = metrics.aecDisabledByApp,
            agcAvailable = metrics.agcAvailable, agcWasEnabled = metrics.agcWasEnabled, agcDisabledByApp = metrics.agcDisabledByApp,
            nsAvailable = metrics.nsAvailable, nsWasEnabled = metrics.nsWasEnabled, nsDisabledByApp = metrics.nsDisabledByApp,
            correlationPeakAmplitude = metadata.correlationPeakAmplitude ?: metrics.correlationPeakAmplitude,
            irPeakSampleIndex = metadata.irPeakSampleIndex ?: metrics.irPeakSampleIndex,
            debug = metadata.debug ?: Debug(metrics.impulseResponse.size, metrics.validWindowLengthSamples, metrics.onnxModelSizeBytes.takeIf { it > 0 })
        )
        validateSignalQuality(metrics, md)
        val quality = signalQuality(metrics, md)
        if (quality.peak < MIN_MIC_THRESHOLD) {
            throw ScanFailureException(
                "Microphone signal is below the silent-scan threshold.",
                failureReason = "SILENT_MIC",
                signalQuality = quality.toPartialSignalQuality()
            )
        }
        if (quality.correlationPeakAmplitude < MIN_CORRELATION_PEAK) {
            throw ScanFailureException(
                "Matched filter produced no detectable reflection peak.",
                failureReason = "NO_REFLECTION",
                signalQuality = quality.toPartialSignalQuality()
            )
        }
        val normalizedMetrics = normalizeRt60(metrics)
        validateRt60(normalizedMetrics.rt60Result)
        return serializeSuccess(normalizedMetrics, md).toString()
    }

    fun isValidSuccessPayload(text: String): Boolean = ContractV1Validator.isValidSuccessPayload(text)

    fun serializeFailure(failure: Failure, metadata: Metadata = Metadata()): String {
        val normalizedMetadata = normalizeMetadata(metadata)
        val usableSignal = failure.signal?.takeIf(::isValidSignalQuality)
        return root(normalizedMetadata)
        .put("scan_status", JSONObject().put("outcome", "failure").put("failure_reason", failure.reason.takeIf { it in FAILURE_REASONS } ?: "UNKNOWN_ERROR")
            .put("failure_message", failure.message.orNull()))
        .put("device_audio_config", deviceConfig(normalizedMetadata))
        .put("signal_quality", usableSignal?.let(::signal).orNull())
        .put("dsp_features", JSONObject.NULL).put("acoustic_characteristics", JSONObject.NULL)
        .put("ml_estimates", JSONObject.NULL).put("game_profile", JSONObject.NULL).put("debug", debug(normalizedMetadata)).toString()
    }

    private fun serializeSuccess(m: RoomMetrics, md: Metadata): JSONObject {
        val profile = GameAcousticApi.translateMetricsToGameProfile(m)
        val rt = m.rt60Result
        val q = signalQuality(m, md)
        val rtValue: Float? = (rt as? RT60Result.Reliable)?.rt60
        val dims = listOf(m.width, m.length, m.height, m.confidence)
        require(dims.all { it.isFinite() }) { "Contract v1.0.0 requires finite ONNX outputs; invalid ML output cannot be represented." }
        require(m.confidence in 0f..1f) { "Material confidence must be in the contract range [0, 1]." }
        require(m.material in MATERIALS) { "Material '${m.material}' is outside contract v1.0.0." }
        val volume = m.width * m.length * m.height
        require(volume.isFinite()) { "Derived ONNX volume is non-finite and cannot be represented by contract v1.0.0." }
        val dimensionsPlausible = m.dimsPlausible && listOf(m.width, m.length, m.height).all { it in MIN_PLAUSIBLE_DIMENSION..MAX_PLAUSIBLE_DIMENSION }
        val rtSec = rtValue
        return root(md)
            .put("scan_status", JSONObject().put("outcome", "success").put("failure_reason", JSONObject.NULL).put("failure_message", JSONObject.NULL))
            .put("device_audio_config", deviceConfig(md))
            .put("signal_quality", signal(q))
            .put("dsp_features", dsp(rt, rtSec))
            .put("acoustic_characteristics", JSONObject().put("room_type_label", safeRoomLabel(m.roomType))
                .put("rt60_seconds", rtSec.jsonNumber()).put("rt60_status_text", m.rt60StatusText))
            .put("ml_estimates", JSONObject().put("dims_plausible", dimensionsPlausible)
                .put("width_m", m.width).put("length_m", m.length).put("height_m", m.height).put("volume_m3", volume)
                .put("dominant_material", m.material).put("material_confidence", m.confidence)
                .put("experimental_disclaimer", EXPERIMENTAL_DISCLAIMER))
            .put("game_profile", gameProfile(profile))
            .put("debug", debug(md))
    }

    private fun root(md: Metadata): JSONObject {
        val normalized = normalizeMetadata(md)
        return JSONObject().put("contract_version", CONTRACT_VERSION).put("scan_id", normalized.scanId)
            .put("timestamp_utc", normalized.timestampUtc).put("scan_mode", if (normalized.diagnostic) "diagnostic" else "normal")
    }

    private fun deviceConfig(m: Metadata) = JSONObject().put("sample_rate_hz", SAMPLE_RATE)
        .put("chirp_frequency_start_hz", 18000).put("chirp_frequency_end_hz", 22000).put("chirp_duration_ms", 100)
        .put("recording_duration_ms", if (m.diagnostic) 1500 else 600)
        .put("aec_available", m.aecAvailable).put("aec_was_enabled_before_scan", m.aecWasEnabled).put("aec_disabled_by_app", m.aecDisabledByApp)
        .put("agc_available", m.agcAvailable).put("agc_was_enabled_before_scan", m.agcWasEnabled).put("agc_disabled_by_app", m.agcDisabledByApp)
        .put("ns_available", m.nsAvailable).put("ns_was_enabled_before_scan", m.nsWasEnabled).put("ns_disabled_by_app", m.nsDisabledByApp)

    private fun signal(q: SignalQuality) = JSONObject().put("mic_peak_amplitude", q.peak)
        .put("mic_rms_amplitude", q.rms).put("clipping_percent", q.clippingPercent)
        .put("ir_peak_sample_index", q.peakIndex).put("ir_peak_time_ms", q.peakIndex * 1000.0 / SAMPLE_RATE)
        .put("correlation_peak_amplitude", q.correlationPeakAmplitude)
        .put("peak_is_at_start", q.peakIsAtStart).put("warnings", JSONArray(q.warnings))

    private fun dsp(r: RT60Result, rt: Float?) = JSONObject().put("rt60_status", when (r) {
        is RT60Result.Reliable -> "reliable"; is RT60Result.InsufficientDecayRange -> "insufficient_decay"
        is RT60Result.RecordingTooShort -> "recording_too_short"; is RT60Result.InvalidSignal -> "invalid_signal"
    }).put("rt60_seconds", rt.jsonNumber()).put("rt60_clipped", (r as? RT60Result.Reliable)?.rt60Clipped ?: false)
        .put("ir_tail_ms", r.tailMs).put("has_minus_5db_crossing", r.has5dB)
        .put("has_minus_25db_crossing", r.has25dB).put("max_decay_db", abs(r.maxDecayDb))

    private fun gameProfile(p: GameAcousticProfile) = JSONObject().put("environment_tier", p.environmentTier.name)
        .put("reverb_time_sec", p.reverbTimeSec).put("suggested_map_scale", p.suggestedMapScale)
        .put("suggested_audio_reverb_level", p.suggestedAudioReverbLevel).put("is_reliable", p.isReliable)

    private fun debug(md: Metadata): Any = md.debug?.let { d -> JSONObject().apply {
        d.trimmedLength?.takeIf { it >= 0 }?.let { put("impulse_response_trimmed_length_samples", it) }
        d.validWindowLength?.takeIf { it >= 0 }?.let { put("valid_window_length_samples", it) }
        d.onnxModelSizeBytes?.takeIf { it >= 0 }?.let { put("onnx_model_size_bytes", it) }
    } } ?: JSONObject.NULL

    private fun safeRoomLabel(label: String) = label.takeIf { it in ROOM_LABELS } ?: "Uncertain Environment (Scan Rejected)"
    private fun signalQuality(m: RoomMetrics, md: Metadata) = SignalQuality(
        m.maxMicLevel, m.micRmsAmplitude, m.clippingPercent,
        md.irPeakSampleIndex ?: m.irPeakSampleIndex,
        md.correlationPeakAmplitude ?: m.correlationPeakAmplitude,
        m.peakIsAtStart, m.warnings
    )

    private fun validateSignalQuality(m: RoomMetrics, md: Metadata) {
        val q = signalQuality(m, md)
        require(q.peak.isFinite() && q.peak in 0f..1f) { "Microphone peak must be finite and in [0, 1]." }
        require(q.rms.isFinite() && q.rms in 0f..1f) { "Microphone RMS must be finite and in [0, 1]." }
        require(q.rms <= q.peak && (q.peak == 0f || q.rms > 0f)) {
            "Microphone RMS must be consistent with the measured peak; zero RMS with a non-zero peak indicates incomplete data."
        }
        require(q.clippingPercent.isFinite() && q.clippingPercent in 0f..100f) { "Clipping percentage must be finite and in [0, 100]." }
        require(q.peakIndex >= 0) { "IR peak sample index must be non-negative." }
        require(q.correlationPeakAmplitude.isFinite() && q.correlationPeakAmplitude >= 0f) {
            "Correlation peak amplitude must be finite and non-negative."
        }
    }

    private fun isValidSignalQuality(q: SignalQuality): Boolean =
        q.peak.isFinite() && q.peak in 0f..1f &&
            q.rms.isFinite() && q.rms in 0f..1f &&
            q.clippingPercent.isFinite() && q.clippingPercent in 0f..100f &&
            q.peakIndex >= 0 &&
            q.correlationPeakAmplitude.isFinite() && q.correlationPeakAmplitude >= 0f

    private fun SignalQuality.toPartialSignalQuality() = PartialSignalQuality(
        peak, rms, clippingPercent, peakIndex, correlationPeakAmplitude, peakIsAtStart, warnings
    )

    private fun normalizeRt60(metrics: RoomMetrics): RoomMetrics {
        val reliable = metrics.rt60Result as? RT60Result.Reliable ?: return metrics
        if (reliable.rt60.isFinite() && reliable.rt60 >= 0f) return metrics
        return metrics.copy(
            rt60 = 0f,
            rt60Result = RT60Result.InvalidSignal(
                reliable.peakIndex, reliable.tailMs, reliable.has5dB, reliable.has25dB, reliable.maxDecayDb
            ),
            rt60StatusText = "Unreliable (invalid RT60 value)",
            roomType = "Uncertain Environment (Scan Rejected)"
        )
    }

    private fun validateRt60(result: RT60Result) {
        require(result.peakIndex >= 0) { "RT60 peak sample index must be non-negative." }
        require(result.tailMs.isFinite() && result.tailMs >= 0f) { "RT60 tail duration must be finite and non-negative." }
        require(result.maxDecayDb.isFinite()) { "Maximum decay must be finite." }
    }

    private fun normalizeMetadata(metadata: Metadata): Metadata {
        val scanId = metadata.scanId.takeIf(::isValidScanId) ?: utcScanId()
        val timestamp = metadata.timestampUtc.takeIf(::isUtcTimestamp) ?: timestampFromScanId(scanId) ?: utcTimestamp()
        return metadata.copy(scanId = scanId, timestampUtc = timestamp)
    }

    private fun Float?.jsonNumber(): Any = this?.takeIf { it.isFinite() && it >= 0f } ?: JSONObject.NULL
    private fun Any?.orNull(): Any = this ?: JSONObject.NULL

    private val FAILURE_REASONS = setOf("SILENT_MIC", "NO_REFLECTION", "HARDWARE_INIT_FAILED", "AUDIO_READ_ERROR", "HARDWARE_UNSUPPORTED", "UNKNOWN_ERROR")
    private val MATERIALS = setOf("Concrete", "Drywall", "Wood", "Carpet", "Glass")
    private val ROOM_LABELS = setOf("Small Damped Room (Office / Closet)", "Medium Standard Room (Bedroom)", "Large Echoey Space (Hallway / Tile)", "Vast Acoustic Environment (Hall / Cave)", "Uncertain Environment (Scan Rejected)")
    private val SCAN_ID_PATTERN = Regex("\\d{8}_\\d{6}")
    private const val MIN_MIC_THRESHOLD = 0.002f
    private const val MIN_CORRELATION_PEAK = 1e-6f
    private const val MIN_PLAUSIBLE_DIMENSION = 0.5f
    private const val MAX_PLAUSIBLE_DIMENSION = 50f

    private fun utcTimestamp(): String = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
    private fun utcScanId(): String = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
    private fun isUtcTimestamp(value: String): Boolean {
        if (!UTC_TIMESTAMP_PATTERN.matches(value)) return false
        val datePart = value.substring(0, 19)
        return SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).apply {
            isLenient = false
            timeZone = TimeZone.getTimeZone("UTC")
        }.parse(datePart) != null
    }

    private fun isValidScanId(value: String): Boolean = value.matches(SCAN_ID_PATTERN) && timestampFromScanId(value) != null

    private fun timestampFromScanId(scanId: String): String? {
        if (!scanId.matches(SCAN_ID_PATTERN)) return null
        val parsed = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).apply {
            isLenient = false
            timeZone = TimeZone.getTimeZone("UTC")
        }.parse(scanId) ?: return null
        return SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(parsed)
    }

    private val UTC_TIMESTAMP_PATTERN = Regex("\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}(?:\\.\\d+)?Z")
}
