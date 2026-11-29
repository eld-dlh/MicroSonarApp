package com.example.microsonarapp

import kotlin.math.abs
import kotlin.math.sqrt

internal object CorrelationQuality {
    fun peakToSidelobeRmsRatio(
        correlation: FloatArray,
        validLength: Int,
        peakIndex: Int,
        peakAmplitude: Float,
        sampleRate: Int = 48_000,
        exclusionRadiusMs: Float = 2.0f
    ): Float? {
        val safeLength = validLength.coerceIn(0, correlation.size)
        if (safeLength == 0 || peakIndex !in 0 until safeLength ||
            !peakAmplitude.isFinite() || peakAmplitude < 0f || sampleRate <= 0 ||
            !exclusionRadiusMs.isFinite() || exclusionRadiusMs < 0f
        ) return null

        val exclusionSamples = (exclusionRadiusMs / 1000f * sampleRate).toInt()
        var energy = 0.0
        var count = 0
        for (index in 0 until safeLength) {
            if (abs(index - peakIndex) <= exclusionSamples) continue
            val value = correlation[index].toDouble()
            if (!value.isFinite()) return null
            energy += value * value
            count++
        }
        if (count == 0) return null
        val sidelobeRms = sqrt(energy / count)
        if (!sidelobeRms.isFinite() || sidelobeRms <= 0.0) return null
        return (peakAmplitude.toDouble() / sidelobeRms).toFloat()
            .takeIf { it.isFinite() && it >= 0f }
    }
}
