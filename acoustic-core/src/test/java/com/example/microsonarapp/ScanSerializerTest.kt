package com.example.microsonarapp

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import org.everit.json.schema.loader.SchemaLoader

class ScanSerializerTest {
    private fun assertSchemaValid(json: JSONObject) {
        val schemaFile = File("../contract/acoustic_data_contract.schema.json")
        assertTrue("existing v1 schema should be available", schemaFile.isFile)
        val schema = SchemaLoader.load(JSONObject(schemaFile.readText()))
        schema.validate(json)
    }

    private fun metrics(result: RT60Result = RT60Result.Reliable(.42f, false, 2880, 475f, true, true, 34.7f), clipped: Boolean = false) =
        RoomMetrics(3.2f, 4.8f, 2.5f, 38.4f, "Drywall", .72f, if (clipped) .9992f else .31f,
            if (result is RT60Result.Reliable) result.rt60 else 0f, "0.42 s", "Medium Standard Room (Bedroom)",
            floatArrayOf(.1f), floatArrayOf(.2f), floatArrayOf(.3f), 128, 128, result, true,
            if (clipped) listOf("clipping") else emptyList(), .047f, if (clipped) 3.2f else 0f, 142.73f,
            if (clipped) 48 else result.peakIndex, clipped, clipped, true, true, false, true, false, false, false, false, false, 0f, 24001, 0,
            "20261128_083914")

    @Test fun `normal result follows v1 contract shape and carries gameplay profile`() {
        val json = JSONObject(ScanSerializer.serialize(metrics()))
        assertEquals("1.0.0", json.getString("contract_version"))
        assertEquals("success", json.getJSONObject("scan_status").getString("outcome"))
        assertEquals(.047, json.getJSONObject("signal_quality").getDouble("mic_rms_amplitude"), .0001)
        assertEquals("2026-11-28T08:39:14Z", json.getString("timestamp_utc"))
        assertEquals(38.4, json.getJSONObject("ml_estimates").getDouble("volume_m3"), .001)
        assertEquals("STANDARD_ROOM", json.getJSONObject("game_profile").getString("environment_tier"))
        assertTrue(json.getJSONObject("ml_estimates").getString("experimental_disclaimer").contains("experimental"))
        assertFalse(json.has("_fixture_description"))
        assertTrue(ScanSerializer.isValidSuccessPayload(json.toString()))
        assertSchemaValid(json)
    }

    @Test fun `bridge validator rejects malformed or incompatible successful payloads`() {
        val valid = ScanSerializer.serialize(metrics())
        assertTrue(ScanSerializer.isValidSuccessPayload(valid))
        assertFalse(ScanSerializer.isValidSuccessPayload(
            JSONObject(valid).put("contract_version", "2.0.0").toString()
        ))
        assertFalse(ScanSerializer.isValidSuccessPayload(
            JSONObject(valid).put("signal_quality", JSONObject().put("mic_peak_amplitude", "loud")).toString()
        ))
        val extraField = JSONObject(valid)
        extraField.getJSONObject("device_audio_config").put("unexpected", true)
        assertFalse(ScanSerializer.isValidSuccessPayload(extraField.toString()))
        assertFalse(ScanSerializer.isValidSuccessPayload(
            ScanSerializer.serializeFailure(ScanSerializer.Failure("SILENT_MIC"))
        ))
    }

    @Test fun `clipped result keeps warnings and clipping metadata`() {
        val json = JSONObject(ScanSerializer.serialize(metrics(clipped = true)))
        assertEquals(3.2, json.getJSONObject("signal_quality").getDouble("clipping_percent"), .001)
        assertTrue(json.getJSONObject("signal_quality").getBoolean("peak_is_at_start"))
        assertTrue(json.getJSONObject("signal_quality").getJSONArray("warnings").length() > 0)
        assertSchemaValid(json)
    }

    @Test fun `weak but completed response is successful and profile is unreliable`() {
        val json = JSONObject(ScanSerializer.serialize(metrics(RT60Result.InsufficientDecayRange(2592, 487.5f, true, false, 8.3f))))
        assertEquals("success", json.getJSONObject("scan_status").getString("outcome"))
        assertEquals("insufficient_decay", json.getJSONObject("dsp_features").getString("rt60_status"))
        assertFalse(json.getJSONObject("game_profile").getBoolean("is_reliable"))
        assertSchemaValid(json)
    }

    @Test fun `failed scan does not masquerade as weak success`() {
        val json = JSONObject(ScanSerializer.serializeFailure(ScanSerializer.Failure("SILENT_MIC", "silent")))
        assertEquals("failure", json.getJSONObject("scan_status").getString("outcome"))
        assertEquals("SILENT_MIC", json.getJSONObject("scan_status").getString("failure_reason"))
        assertTrue(json.isNull("dsp_features"))
        assertTrue(json.isNull("game_profile"))
        assertSchemaValid(json)
    }

    @Test fun `unavailable failure measurements are null and invalid measured values are rejected`() {
        val failure = JSONObject(ScanSerializer.serializeFailure(ScanSerializer.Failure("AUDIO_READ_ERROR")))
        assertTrue(failure.isNull("signal_quality"))
        assertEquals("UNKNOWN_ERROR", JSONObject(ScanSerializer.serializeFailure(ScanSerializer.Failure("not-a-contract-code")))
            .getJSONObject("scan_status").getString("failure_reason"))
        assertSerializationRejected(metrics().copy(micRmsAmplitude = Float.NaN))
        assertSerializationRejected(metrics().copy(micRmsAmplitude = 0f))
        assertSerializationRejected(metrics().copy(clippingPercent = Float.POSITIVE_INFINITY))
        val nonFiniteFailure = JSONObject(ScanSerializer.serializeFailure(ScanSerializer.Failure(
            "AUDIO_READ_ERROR", signal = ScanSerializer.SignalQuality(
                Float.NaN, .1f, 0f, 0, 0f, false
            )
        )))
        assertTrue(nonFiniteFailure.isNull("signal_quality"))
        assertSchemaValid(nonFiniteFailure)
    }

    @Test fun `invalid required ML values are rejected rather than emitted as invalid JSON`() {
        assertSerializationRejected(metrics().copy(width = Float.POSITIVE_INFINITY))
        assertSerializationRejected(metrics().copy(confidence = 1.1f))
    }

    @Test fun `silent scans become failures and retain finite partial signal quality`() {
        val silent = metrics().copy(maxMicLevel = .001f, micRmsAmplitude = .0005f)
        val json = JSONObject(serializeFailedMetrics(silent))
        assertEquals("failure", json.getJSONObject("scan_status").getString("outcome"))
        assertEquals("SILENT_MIC", json.getJSONObject("scan_status").getString("failure_reason"))
        assertEquals(.001, json.getJSONObject("signal_quality").getDouble("mic_peak_amplitude"), .00001)
        assertTrue(json.isNull("dsp_features"))
        assertSchemaValid(json)
    }

    @Test fun `missing correlation measurement fails closed instead of appearing as a completed scan`() {
        val incomplete = metrics().copy(correlationPeakAmplitude = 0f)
        val json = JSONObject(serializeFailedMetrics(incomplete))
        assertEquals("failure", json.getJSONObject("scan_status").getString("outcome"))
        assertEquals("NO_REFLECTION", json.getJSONObject("scan_status").getString("failure_reason"))
        assertSchemaValid(json)
    }

    @Test fun `malformed reliable RT60 becomes an unreliable profile`() {
        val malformed = metrics(RT60Result.Reliable(Float.NaN, false, 2880, 475f, true, true, 34.7f))
        val json = JSONObject(ScanSerializer.serialize(malformed))
        assertEquals("invalid_signal", json.getJSONObject("dsp_features").getString("rt60_status"))
        assertTrue(json.getJSONObject("dsp_features").isNull("rt60_seconds"))
        assertEquals("UNKNOWN", json.getJSONObject("game_profile").getString("environment_tier"))
        assertFalse(json.getJSONObject("game_profile").getBoolean("is_reliable"))
        assertSchemaValid(json)
    }

    @Test fun `failure mapper retains engine failure code and partial measurements`() {
        val exception = ScanFailureException(
            "Microphone signal is silent",
            "SILENT_MIC",
            PartialSignalQuality(.001f, .0002f, 0f)
        )
        val failure = ScanSerializer.failureFrom(exception)
        assertEquals("SILENT_MIC", failure.reason)
        assertEquals(.001f, failure.signal?.peak ?: -1f)
        val json = JSONObject(ScanSerializer.serializeFailure(failure))
        assertSchemaValid(json)
    }

    @Test fun `Godot contract fixtures parse with expected v1 envelope`() {
        val fixtures = File("../contract/fixtures").listFiles { file -> file.extension == "json" }
        assertNotNull("contract fixtures should be available from the app module", fixtures)
        assertEquals(5, fixtures!!.size)
        fixtures.forEach { file ->
            val payload = JSONObject(file.readText())
            assertSchemaValid(payload)
            assertEquals("1.0.0", payload.getString("contract_version"))
            assertTrue(payload.getJSONObject("scan_status").getString("outcome") in setOf("success", "failure"))
            if (payload.getJSONObject("scan_status").getString("outcome") == "success") {
                assertTrue(payload.getJSONObject("game_profile").has("environment_tier"))
            }
        }
    }

    private fun assertSerializationRejected(metrics: RoomMetrics) {
        try {
            ScanSerializer.serialize(metrics)
            fail("invalid required measurement must not be serialized")
        } catch (_: IllegalArgumentException) { }
    }

    private fun serializeFailedMetrics(metrics: RoomMetrics): String {
        val failure = try {
            ScanSerializer.serialize(metrics)
            throw AssertionError("failed acquisition must not be serialized as success")
        } catch (error: ScanFailureException) {
            error
        }
        return ScanSerializer.serializeFailure(ScanSerializer.failureFrom(failure))
    }
}
