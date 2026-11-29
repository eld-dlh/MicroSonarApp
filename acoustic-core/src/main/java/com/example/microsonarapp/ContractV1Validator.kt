package com.example.microsonarapp

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant

/** Strict success-payload validation at the Kotlin-to-Godot boundary. */
internal object ContractV1Validator {
    private const val VERSION = "1.0.0"
    private const val DISCLAIMER =
        "ML dimension and material estimates are experimental. No scientific validation has been performed. Do not use for safety-critical or engineering decisions."

    private val materials = setOf("Concrete", "Drywall", "Wood", "Carpet", "Glass")
    private val roomLabels = setOf(
        "Small Damped Room (Office / Closet)",
        "Medium Standard Room (Bedroom)",
        "Large Echoey Space (Hallway / Tile)",
        "Vast Acoustic Environment (Hall / Cave)",
        "Uncertain Environment (Scan Rejected)"
    )
    private val rt60Statuses = setOf("reliable", "insufficient_decay", "recording_too_short", "invalid_signal")
    private val environmentTiers = setOf("TIGHT_CORRIDOR", "STANDARD_ROOM", "LARGE_HALL", "VAST_CAVERN", "UNKNOWN")
    private val deviceConfigKeys = setOf(
        "sample_rate_hz", "chirp_frequency_start_hz", "chirp_frequency_end_hz", "chirp_duration_ms",
        "recording_duration_ms", "aec_available", "aec_was_enabled_before_scan", "aec_disabled_by_app",
        "agc_available", "agc_was_enabled_before_scan", "agc_disabled_by_app",
        "ns_available", "ns_was_enabled_before_scan", "ns_disabled_by_app"
    )
    private val signalKeys = setOf(
        "mic_peak_amplitude", "mic_rms_amplitude", "clipping_percent", "ir_peak_sample_index",
        "ir_peak_time_ms", "correlation_peak_amplitude", "peak_is_at_start", "warnings"
    )
    private val dspKeys = setOf(
        "rt60_status", "rt60_seconds", "rt60_clipped", "ir_tail_ms",
        "has_minus_5db_crossing", "has_minus_25db_crossing", "max_decay_db"
    )
    private val acousticKeys = setOf("room_type_label", "rt60_seconds", "rt60_status_text")
    private val mlKeys = setOf(
        "dims_plausible", "width_m", "length_m", "height_m", "volume_m3", "dominant_material",
        "material_confidence", "experimental_disclaimer"
    )
    private val gameProfileKeys = setOf(
        "environment_tier", "reverb_time_sec", "suggested_map_scale",
        "suggested_audio_reverb_level", "is_reliable"
    )
    private val debugKeys = setOf(
        "impulse_response_trimmed_length_samples", "valid_window_length_samples", "onnx_model_size_bytes"
    )

    fun isValidSuccessPayload(text: String): Boolean {
        return try {
            val root = JSONObject(text)
            val requiredRootKeys = setOf(
                "contract_version", "scan_id", "timestamp_utc", "scan_mode",
                "scan_status", "device_audio_config", "signal_quality", "dsp_features",
                "acoustic_characteristics", "ml_estimates", "game_profile"
            )
            if (!root.hasOnlyKeys(requiredRootKeys, requiredRootKeys + "debug") ||
                !root.stringIs("contract_version", setOf(VERSION)) ||
                !root.stringMatches("scan_id", Regex("\\d{8}_\\d{6}")) ||
                !root.stringIs("scan_mode", setOf("normal", "diagnostic"))
            ) return false

            val timestamp = root.opt("timestamp_utc") as? String ?: return false
            if (!timestamp.endsWith("Z")) return false
            Instant.parse(timestamp)

            val status = root.optJSONObject("scan_status") ?: return false
            if (!status.hasOnlyKeys(setOf("outcome", "failure_reason", "failure_message")) ||
                !status.stringIs("outcome", setOf("success")) ||
                !status.isNull("failure_reason") || !status.isNull("failure_message")
            ) return false

            val device = root.optJSONObject("device_audio_config") ?: return false
            if (!device.hasOnlyKeys(deviceConfigKeys) ||
                !device.numberIs("sample_rate_hz", 48_000.0, 48_000.0) ||
                !device.numberIs("chirp_frequency_start_hz", 18_000.0, 18_000.0) ||
                !device.numberIs("chirp_frequency_end_hz", 22_000.0, 22_000.0) ||
                !device.numberIs("chirp_duration_ms", 100.0, 100.0) ||
                !device.numberIs("recording_duration_ms", 600.0, 1_500.0) ||
                device.optDouble("recording_duration_ms") !in setOf(600.0, 1_500.0) ||
                deviceConfigKeys.filter { it.startsWith("aec_") || it.startsWith("agc_") || it.startsWith("ns_") }
                    .any { !device.hasBoolean(it) }
            ) return false

            val signal = root.optJSONObject("signal_quality") ?: return false
            if (!signal.hasOnlyKeys(signalKeys) ||
                !signal.numberIs("mic_peak_amplitude", 0.0, 1.0) ||
                !signal.numberIs("mic_rms_amplitude", 0.0, 1.0) ||
                !signal.numberIs("clipping_percent", 0.0, 100.0) ||
                !signal.numberIs("ir_peak_sample_index", 0.0, Double.MAX_VALUE, integer = true) ||
                !signal.numberIs("ir_peak_time_ms", 0.0, Double.MAX_VALUE) ||
                !signal.numberIs("correlation_peak_amplitude", 0.0, Double.MAX_VALUE) ||
                !signal.hasBoolean("peak_is_at_start") ||
                !signal.optJSONArray("warnings").allStrings()
            ) return false

            val dsp = root.optJSONObject("dsp_features") ?: return false
            val rt60Status = dsp.opt("rt60_status") as? String ?: return false
            val rt60 = dsp.opt("rt60_seconds")
            val hasRt60 = rt60 is Number && rt60.toDouble().isFinite() && rt60.toDouble() >= 0.0
            if (!dsp.hasOnlyKeys(dspKeys) ||
                rt60Status !in rt60Statuses ||
                (rt60Status == "reliable") != hasRt60 ||
                (rt60 !== JSONObject.NULL && !hasRt60) ||
                !dsp.hasBoolean("rt60_clipped") ||
                !dsp.numberIs("ir_tail_ms", 0.0, Double.MAX_VALUE) ||
                !dsp.hasBoolean("has_minus_5db_crossing") ||
                !dsp.hasBoolean("has_minus_25db_crossing") ||
                !dsp.numberIs("max_decay_db", 0.0, Double.MAX_VALUE)
            ) return false

            val acoustic = root.optJSONObject("acoustic_characteristics") ?: return false
            val acousticRt60 = acoustic.opt("rt60_seconds")
            if (!acoustic.hasOnlyKeys(acousticKeys) ||
                !acoustic.stringIs("room_type_label", roomLabels) ||
                (acousticRt60 !== JSONObject.NULL &&
                    (acousticRt60 !is Number || !acousticRt60.toDouble().isFinite() || acousticRt60.toDouble() < 0.0)) ||
                !acoustic.hasString("rt60_status_text")
            ) return false

            val estimates = root.optJSONObject("ml_estimates") ?: return false
            if (!estimates.hasOnlyKeys(mlKeys) ||
                !estimates.hasBoolean("dims_plausible") ||
                listOf("width_m", "length_m", "height_m", "volume_m3")
                    .any { !estimates.numberIs(it, -Double.MAX_VALUE, Double.MAX_VALUE) } ||
                !estimates.stringIs("dominant_material", materials) ||
                !estimates.numberIs("material_confidence", 0.0, 1.0) ||
                !estimates.stringIs("experimental_disclaimer", setOf(DISCLAIMER))
            ) return false

            val profile = root.optJSONObject("game_profile") ?: return false
            if (!profile.hasOnlyKeys(gameProfileKeys) ||
                !profile.stringIs("environment_tier", environmentTiers) ||
                !profile.numberIs("reverb_time_sec", 0.0, Double.MAX_VALUE) ||
                !profile.numberIs("suggested_map_scale", 0.75, 2.5) ||
                profile.optDouble("suggested_map_scale") !in setOf(0.75, 1.0, 1.5, 2.5) ||
                !profile.numberIs("suggested_audio_reverb_level", 0.0, 1.0) ||
                !profile.hasBoolean("is_reliable")
            ) return false

            if (root.has("debug")) {
                val debugValue = root.opt("debug")
                if (debugValue !== JSONObject.NULL) {
                    val debug = debugValue as? JSONObject ?: return false
                    if (!debug.hasOnlyKeys(emptySet(), debugKeys) ||
                        debugKeys.any { debug.has(it) && !debug.numberIs(it, 0.0, Double.MAX_VALUE, integer = true) }
                    ) return false
                }
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun JSONObject.hasOnlyKeys(required: Set<String>, allowed: Set<String> = required): Boolean {
        val keys = keys().asSequence().toSet()
        return keys.containsAll(required) && keys.all { it in allowed }
    }

    private fun JSONObject.hasString(key: String): Boolean = opt(key) is String

    private fun JSONObject.stringIs(key: String, allowed: Set<String>): Boolean =
        (opt(key) as? String)?.let { it in allowed } ?: false

    private fun JSONObject.stringMatches(key: String, pattern: Regex): Boolean =
        (opt(key) as? String)?.let { pattern.matches(it) } ?: false

    private fun JSONObject.hasBoolean(key: String): Boolean = opt(key) is Boolean

    private fun JSONObject.numberIs(key: String, min: Double, max: Double, integer: Boolean = false): Boolean {
        val value = opt(key) as? Number ?: return false
        val number = value.toDouble()
        return number.isFinite() && number in min..max && (!integer || number % 1.0 == 0.0)
    }

    private fun JSONArray?.allStrings(): Boolean {
        val array = this ?: return false
        return (0 until array.length()).all { array.opt(it) is String }
    }
}
