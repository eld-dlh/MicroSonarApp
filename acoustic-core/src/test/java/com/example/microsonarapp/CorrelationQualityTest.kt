package com.example.microsonarapp

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CorrelationQualityTest {
    @Test
    fun `peak to sidelobe ratio excludes the configured peak neighborhood`() {
        val correlation = FloatArray(101) { 1f }
        for (index in 48..52) correlation[index] = 100f

        val ratio = CorrelationQuality.peakToSidelobeRmsRatio(
            correlation, correlation.size, peakIndex = 50, peakAmplitude = 10f,
            sampleRate = 1_000, exclusionRadiusMs = 2f
        )

        assertEquals(10f, ratio ?: 0f, 0.0001f)
    }

    @Test
    fun `ratio is unavailable when no finite sidelobe rms can be measured`() {
        assertNull(CorrelationQuality.peakToSidelobeRmsRatio(
            floatArrayOf(0f, 1f, 0f), 3, peakIndex = 1, peakAmplitude = 1f,
            sampleRate = 1_000, exclusionRadiusMs = 2f
        ))
        assertNull(CorrelationQuality.peakToSidelobeRmsRatio(
            floatArrayOf(0f, Float.NaN, 1f, 0f), 4, peakIndex = 2, peakAmplitude = 1f,
            sampleRate = 1_000, exclusionRadiusMs = 0f
        ))
    }
}
