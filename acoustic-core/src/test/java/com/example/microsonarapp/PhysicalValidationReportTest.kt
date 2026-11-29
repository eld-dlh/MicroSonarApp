package com.example.microsonarapp

import org.everit.json.schema.loader.SchemaLoader
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

class PhysicalValidationReportTest {
    private val device = ValidationDeviceInfo("Test handset", "15", 35)

    @Test
    fun `success record captures configuration quality decay and game confidence`() {
        val report = PhysicalValidationReport.success(
            metrics(),
            device,
            ValidationTestLabels("D1", "E2", "fixed_position_0deg")
        )

        assertEquals(PhysicalValidationReport.SCHEMA_VERSION, report.getString("schema_version"))
        assertEquals("success", report.getString("outcome"))
        assertEquals("2026-11-29T12:00:00.123Z", report.getString("scan_timestamp_utc"))
        assertEquals("Test handset", report.getJSONObject("device").getString("model"))
        assertFalse(report.getJSONObject("device").has("serial_number"))
        assertEquals("D1", report.getJSONObject("test_labels").getString("device_alias"))
        assertEquals("E2", report.getJSONObject("test_labels").getString("environment_alias"))
        assertEquals(48_000, report.getJSONObject("recording_configuration")
            .getJSONObject("input").getInt("actual_sample_rate_hz"))
        assertEquals(18_000, report.getJSONObject("recording_configuration")
            .getJSONObject("chirp").getInt("frequency_start_hz"))
        assertEquals(22_000, report.getJSONObject("recording_configuration")
            .getJSONObject("chirp").getInt("frequency_end_hz"))
        assertEquals("not_measured", report.getJSONObject("signal_quality")
            .getJSONObject("noise_floor").getString("status"))
        assertTrue(report.getJSONObject("signal_quality").getJSONObject("noise_floor")
            .isNull("rms_amplitude"))
        assertEquals("reliable", report.getJSONObject("decay_estimate").getString("reliability_status"))
        assertEquals("DAMPENED", report.getJSONObject("gameplay_interpretation").getString("category"))
        assertEquals(1.0, report.getJSONObject("gameplay_interpretation").getDouble("confidence_score"), 0.0001)
        assertFalse(report.getBoolean("experimental_estimates_included"))
        assertSchemaValid(PhysicalValidationReport.export(listOf(report), "2026-11-29T12:00:00Z"))
    }

    @Test
    fun `unreliable decay remains a successful scan with uncertain game interpretation`() {
        val report = PhysicalValidationReport.success(
            metrics(RT60Result.InsufficientDecayRange(2_592, 487.5f, true, false, 8.3f)),
            device
        )

        assertEquals("success", report.getString("outcome"))
        assertEquals("insufficient_decay", report.getJSONObject("decay_estimate").getString("status"))
        assertTrue(report.getJSONObject("decay_estimate").isNull("estimate_seconds"))
        assertEquals("UNCERTAIN", report.getJSONObject("gameplay_interpretation").getString("category"))
        assertEquals(0.0, report.getJSONObject("gameplay_interpretation").getDouble("confidence_score"), 0.0)
        assertSchemaValid(PhysicalValidationReport.export(listOf(report), "2026-11-29T12:00:00Z"))
    }

    @Test
    fun `gameplay category diagnostics mirror existing provisional thresholds`() {
        val reflectiveMetrics = metrics().copy(
            rt60 = 0.8f,
            rt60Result = RT60Result.Reliable(0.8f, false, 2_880, 475f, true, true, 34.7f)
        )
        val weakMetrics = metrics().copy(correlationPeakAmplitude = 20f)

        assertEquals(
            "REFLECTIVE",
            PhysicalValidationReport.success(reflectiveMetrics, device)
                .getJSONObject("gameplay_interpretation").getString("category")
        )
        assertEquals(
            "OPEN_WEAK",
            PhysicalValidationReport.success(weakMetrics, device)
                .getJSONObject("gameplay_interpretation").getString("category")
        )
    }

    @Test
    fun `failure record retains partial signal and reason without inventing decay`() {
        val failure = ScanFailureException(
            "Matched filter produced no detectable peak.",
            failureReason = "NO_REFLECTION",
            signalQuality = PartialSignalQuality(
                peakAmplitude = 0.03f,
                rmsAmplitude = 0.01f,
                clippingPercent = 0f,
                peakIndex = 140,
                correlationPeakAmplitude = 0f,
                peakIsAtStart = false,
                warnings = listOf("weak response")
            )
        )
        val report = PhysicalValidationReport.failure(
            "20261129_120000",
            "2026-11-29T12:00:00.123Z",
            true,
            device,
            failure
        )

        assertEquals("failure", report.getString("outcome"))
        assertEquals("NO_REFLECTION", report.getString("failure_reason"))
        assertEquals(0.03, report.getJSONObject("signal_quality").getDouble("microphone_peak_amplitude"), 0.0001)
        assertEquals("not_computed", report.getJSONObject("decay_estimate").getString("status"))
        assertEquals("UNCERTAIN", report.getJSONObject("gameplay_interpretation").getString("category"))
        assertSchemaValid(PhysicalValidationReport.export(listOf(report), "2026-11-29T12:00:00Z"))
    }

    @Test
    fun `nonfinite and unavailable measurements serialize as JSON null`() {
        val report = PhysicalValidationReport.success(
            metrics().copy(
                maxMicLevel = Float.NaN,
                micRmsAmplitude = Float.POSITIVE_INFINITY,
                clippingPercent = Float.NaN,
                correlationPeakToSidelobeRmsRatio = Float.NEGATIVE_INFINITY
            ),
            device
        )
        val signal = report.getJSONObject("signal_quality")

        assertTrue(signal.isNull("microphone_peak_amplitude"))
        assertTrue(signal.isNull("microphone_rms_amplitude"))
        assertTrue(signal.isNull("clipping_percent"))
        assertTrue(signal.isNull("peak_to_sidelobe_rms_ratio"))
        assertSchemaValid(PhysicalValidationReport.export(listOf(report), "2026-11-29T12:00:00Z"))
    }

    private fun assertSchemaValid(json: JSONObject) {
        val schemaFile = File("../validation/physical_validation_report.schema.json")
        assertTrue("physical-validation schema should exist", schemaFile.isFile)
        SchemaLoader.load(JSONObject(schemaFile.readText())).validate(json)
    }

    private fun metrics(result: RT60Result = RT60Result.Reliable(
        0.42f, false, 2_880, 475f, true, true, 34.7f
    )) = RoomMetrics(
        width = 3.2f,
        length = 4.8f,
        height = 2.5f,
        volume = 38.4f,
        material = "Drywall",
        confidence = 0.72f,
        maxMicLevel = 0.31f,
        rt60 = (result as? RT60Result.Reliable)?.rt60 ?: 0f,
        rt60StatusText = "0.42 s",
        roomType = "Medium Standard Room (Bedroom)",
        impulseResponse = floatArrayOf(0.1f, 0.2f, 0.3f),
        melSpectrogram = floatArrayOf(0.2f),
        rawSpectrogram = floatArrayOf(0.3f),
        rawSpecFrames = 128,
        rawSpecBins = 128,
        rt60Result = result,
        dimsPlausible = true,
        warnings = emptyList(),
        micRmsAmplitude = 0.047f,
        clippingPercent = 0f,
        correlationPeakAmplitude = 142.73f,
        irPeakSampleIndex = 48,
        peakIsAtStart = false,
        validWindowLengthSamples = 24_001,
        scanId = "20261129_120000",
        scanTimestampUtc = "2026-11-29T12:00:00.123Z",
        correlationPeakToSidelobeRmsRatio = 7.5f,
        audioCaptureConfiguration = AudioCaptureConfiguration(
            actualInputSampleRateHz = 48_000,
            actualInputChannelCount = 1,
            minimumInputBufferBytes = 1_920,
            allocatedInputBufferBytes = 57_600,
            actualOutputSampleRateHz = 48_000,
            outputChannelCount = 1,
            allocatedOutputBufferBytes = 19_200
        )
    )
}
