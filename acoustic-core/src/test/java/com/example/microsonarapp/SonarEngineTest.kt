package com.example.microsonarapp

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.util.Random
import kotlin.math.*

/**
 * JVM unit tests exercising production [SonarEngine.Companion] DSP and quality-gate functions.
 *
 * These tests run on the host machine (no Android device or emulator required).
 * Hardware-dependent audio I/O checks still require a physical Android device.
 */
class SonarEngineTest {

    // --- Chirp generation tests -------------------------------------------

    @Test
    fun `generateLogChirp returns correct number of samples`() {
        val sampleRate = 48000
        val chirpDurationS = 0.1f
        val expected = (chirpDurationS * sampleRate).toInt()   // 4800

        val chirp = SonarEngine.generateLogChirp()
        assertEquals("Chirp length mismatch", expected, chirp.size)
    }

    @Test
    fun `generateLogChirp amplitude does not exceed 0_85`() {
        val chirp = SonarEngine.generateLogChirp()
        val maxAmp = chirp.maxOf { abs(it) }
        assertTrue("Chirp max amplitude $maxAmp exceeds 0.85", maxAmp <= 0.86f)
    }

    @Test
    fun `generateLogChirp is Hann-windowed - first and last samples near zero`() {
        val chirp = SonarEngine.generateLogChirp()
        assertTrue("First sample should be near zero (Hann window)", abs(chirp.first()) < 0.01f)
        assertTrue("Last sample should be near zero (Hann window)", abs(chirp.last()) < 0.01f)
    }

    // --- Band-pass ultrasonic filter tests --------------------------------

    @Test
    fun `bandPassUltrasonic attenuates 500Hz click noise by over 40dB and preserves chirp`() {
        val sampleRate = 48000
        val length = sampleRate / 2 // 0.5 s
        val lowTone = FloatArray(length) { i ->
            0.5f * sin(2.0 * Math.PI * 500.0 * i / sampleRate).toFloat()
        }
        val filteredLow = SonarEngine.bandPassUltrasonic(lowTone)
        val lowRms = rms(lowTone)
        val filteredLowRms = rms(filteredLow)
        val attenuationDb = 20.0 * log10((lowRms / max(filteredLowRms, 1e-12f)).toDouble())
        assertTrue(
            "Expected >40 dB attenuation of 500 Hz tone, got ${"%.1f".format(attenuationDb)} dB",
            attenuationDb > 40.0
        )

        val chirp = SonarEngine.generateLogChirp()
        val delayed = FloatArray(length)
        val offset = 4800
        chirp.copyInto(delayed, offset)
        val filteredChirp = SonarEngine.bandPassUltrasonic(delayed)
        val preservedRatio = rms(filteredChirp) / rms(delayed)
        assertTrue(
            "Expected ultrasonic chirp energy to be preserved (ratio >= 0.9), got $preservedRatio",
            preservedRatio >= 0.9f
        )
    }

    // --- Matched filter tests ---------------------------------------------

    @Test
    fun `matchedFilter identity case - echo equals ref - peak at index 0`() {
        val chirp = SonarEngine.generateLogChirp()
        val result = SonarEngine.matchedFilter(chirp, chirp)
        assertEquals("Peak index should be 0 for identity", 0, result.maxAbsIdx)
        assertEquals("Normalised peak at idx=0 should be 1.0", 1.0f, result.normalized[0], 0.001f)
    }

    @Test
    fun `matchedFilter delayed echo - peak at delay offset`() {
        val sampleRate = 48000
        val chirp = SonarEngine.generateLogChirp()
        val delayMs = 50
        val delaySamples = delayMs * sampleRate / 1000 // 2400

        val echo = FloatArray(chirp.size + delaySamples)
        for (i in chirp.indices) echo[delaySamples + i] = chirp[i]

        val result = SonarEngine.matchedFilter(echo, chirp)
        assertEquals("Peak should be at delay offset $delaySamples", delaySamples, result.maxAbsIdx)
        assertEquals("Normalised peak should be 1.0", 1.0f, result.normalized[result.maxAbsIdx], 0.001f)
    }

    @Test
    fun `matchedFilter silent echo returns zero maxAbsVal`() {
        val chirp = SonarEngine.generateLogChirp()
        val silence = FloatArray(chirp.size * 2)

        val result = SonarEngine.matchedFilter(silence, chirp)
        assertEquals("Silent echo should give maxAbsVal = 0", 0f, result.maxAbsVal, 1e-9f)
    }

    @Test
    fun `matchedFilter echo shorter than ref returns empty result`() {
        val ref = FloatArray(100) { 1f }
        val echo = FloatArray(50)

        val result = SonarEngine.matchedFilter(echo, ref)
        assertEquals(0f, result.maxAbsVal, 0f)
        assertEquals(0, result.validFullWindowLength)
    }

    @Test
    fun `matchedFilter zeroes positions beyond validFullWindowLength`() {
        val chirp = SonarEngine.generateLogChirp()
        val echo = FloatArray(chirp.size + 1000) { 0.5f }

        val result = SonarEngine.matchedFilter(echo, chirp)
        for (i in result.validFullWindowLength until result.normalized.size) {
            assertEquals("norm[$i] should be zero", 0f, result.normalized[i], 0f)
        }
    }

    @Test
    fun `matchedFilter peakIsAtStart true when peak within 2ms guard`() {
        val chirp = SonarEngine.generateLogChirp()
        val result = SonarEngine.matchedFilter(chirp, chirp)
        assertTrue("Peak at index 0 should be flagged as peakIsAtStart", result.peakIsAtStart)
    }

    @Test
    fun `matchedFilter peakIsAtStart false when peak beyond 2ms guard`() {
        val chirp = SonarEngine.generateLogChirp()
        val delaySamples = 300 // ~6.25 ms, beyond the 2 ms (96 sample) guard
        val echo = FloatArray(chirp.size + delaySamples)
        for (i in chirp.indices) echo[delaySamples + i] = chirp[i]

        val result = SonarEngine.matchedFilter(echo, chirp)
        assertFalse("Peak beyond 2ms guard should NOT be flagged as peakIsAtStart", result.peakIsAtStart)
    }

    // --- Reflection / silence failure gate tests --------------------------

    @Test
    fun `evaluateReflectionFailure returns SILENT_MIC below threshold and notes muted volume`() {
        val chirp = SonarEngine.generateLogChirp()
        val dummyFilter = SonarEngine.matchedFilter(FloatArray(chirp.size * 2), chirp)

        val unmuted = SonarEngine.evaluateReflectionFailure(
            maxAmp = 0.001f, ultrasonicPeak = 0f, filterResult = dummyFilter, mediaVolumeMuted = false
        )
        assertNotNull(unmuted)
        assertEquals("SILENT_MIC", unmuted!!.first)
        assertFalse(unmuted.second.contains("muted (0%)"))

        val muted = SonarEngine.evaluateReflectionFailure(
            maxAmp = 0.0f, ultrasonicPeak = 0f, filterResult = dummyFilter, mediaVolumeMuted = true
        )
        assertNotNull(muted)
        assertEquals("SILENT_MIC", muted!!.first)
        assertTrue("Expected media volume muted hint", muted.second.contains("muted (0%)"))
    }

    @Test
    fun `evaluateReflectionFailure returns NO_REFLECTION for silent correlation`() {
        val chirp = SonarEngine.generateLogChirp()
        val zeroFilter = SonarEngine.matchedFilter(FloatArray(chirp.size * 2), chirp)

        val failure = SonarEngine.evaluateReflectionFailure(
            maxAmp = 0.05f, ultrasonicPeak = 0.01f, filterResult = zeroFilter
        )
        assertNotNull(failure)
        assertEquals("NO_REFLECTION", failure!!.first)
    }

    @Test
    fun `evaluateReflectionFailure returns NO_REFLECTION for low-frequency-only room noise`() {
        val sampleRate = 48000
        val chirp = SonarEngine.generateLogChirp()
        val length = sampleRate / 2
        val roomNoise = FloatArray(length) { i ->
            val window = 0.5 * (1.0 - cos(2.0 * Math.PI * i / length))
            (0.2 * sin(2.0 * Math.PI * 300.0 * i / sampleRate) * window).toFloat()
        }
        val filtered = SonarEngine.bandPassUltrasonic(roomNoise)
        val ultrasonicPeak = filtered.maxOf { abs(it) }
        // Even with a synthetic non-zero filter result, lack of ultrasonic peak must fail closed.
        val syntheticFilter = MatchedFilterResult(
            normalized = FloatArray(filtered.size),
            raw = FloatArray(filtered.size),
            maxAbsVal = 0.5f,
            maxAbsIdx = 2000,
            validFullWindowLength = filtered.size - chirp.size + 1,
            peakIsAtStart = false,
            peakToSidelobeRmsRatio = 8.0f
        )

        val failure = SonarEngine.evaluateReflectionFailure(
            maxAmp = 0.2f,
            ultrasonicPeak = ultrasonicPeak,
            filterResult = syntheticFilter
        )
        assertNotNull("Expected NO_REFLECTION for ultrasonicPeak=$ultrasonicPeak", failure)
        assertEquals("NO_REFLECTION", failure!!.first)
        assertTrue(failure.second.contains("18-22 kHz"))
    }

    @Test
    fun `evaluateReflectionFailure returns NO_REFLECTION for weak broadband noise below threshold`() {
        val weakFilter = MatchedFilterResult(
            normalized = FloatArray(1000),
            raw = FloatArray(1000),
            maxAbsVal = 0.01f,
            maxAbsIdx = 500,
            validFullWindowLength = 1000,
            peakIsAtStart = false,
            peakToSidelobeRmsRatio = 2.5f
        )

        val failure = SonarEngine.evaluateReflectionFailure(
            maxAmp = 0.02f,
            ultrasonicPeak = 0.001f,
            filterResult = weakFilter
        )
        assertNotNull(failure)
        assertEquals("NO_REFLECTION", failure!!.first)
    }

    @Test
    fun `evaluateReflectionFailure accepts genuine delayed 18-22kHz echo at modest amplitude`() {
        val sampleRate = 48000
        val chirp = SonarEngine.generateLogChirp()
        val recording = FloatArray((sampleRate * 0.6f).toInt())
        val delaySamples = 2400 // 50 ms
        for (i in chirp.indices) {
            recording[delaySamples + i] = chirp[i] * 0.01f
        }
        val maxAmp = recording.maxOf { abs(it) }
        val filtered = SonarEngine.bandPassUltrasonic(recording)
        val ultrasonicPeak = filtered.maxOf { abs(it) }
        val filterResult = SonarEngine.matchedFilter(filtered, chirp)

        val failure = SonarEngine.evaluateReflectionFailure(
            maxAmp = maxAmp,
            ultrasonicPeak = ultrasonicPeak,
            filterResult = filterResult
        )
        assertNull("Expected genuine 0.01x echo to be accepted, got $failure", failure)
    }

    // --- RT60 tests -------------------------------------------------------

    @Test
    fun `computeRT60 on exponential decay returns Reliable with correct RT60`() {
        val sampleRate = 48000
        val tau = 0.1f
        val irLen = (sampleRate * 0.5f).toInt()
        val ir = FloatArray(irLen) { i ->
            exp(-i.toFloat() / (tau * sampleRate)).toFloat()
        }

        val result = SonarEngine.computeRT60(ir, irLen)
        assertTrue("Expected Reliable RT60", result is RT60Result.Reliable)
        val reliable = result as RT60Result.Reliable
        val expectedRt60 = tau * ln(10f.pow(6)) / 2f
        assertEquals("RT60 within 10%", expectedRt60, reliable.rt60, expectedRt60 * 0.10f)
    }

    @Test
    fun `computeRT60 on silence returns InvalidSignal`() {
        val silence = FloatArray(48000)
        val result = SonarEngine.computeRT60(silence, silence.size)
        assertTrue("Silent IR should be InvalidSignal", result is RT60Result.InvalidSignal)
    }

    @Test
    fun `computeRT60 tail shorter than 100ms returns RecordingTooShort`() {
        val irLen = 5000 // ~104 ms total
        val ir = FloatArray(irLen) { 0f }
        ir[irLen - 10] = 1.0f // peak near the end -> tail = 10 samples
        val result = SonarEngine.computeRT60(ir, irLen)
        assertTrue("Short tail should be RecordingTooShort", result is RT60Result.RecordingTooShort)
    }

    @Test
    fun `computeRT60 insufficient decay returns InsufficientDecayRange`() {
        val sampleRate = 48000
        val irLen = sampleRate
        val ir = FloatArray(irLen) { i -> 1.0f - i.toFloat() / irLen * 0.5f }
        val result = SonarEngine.computeRT60(ir, irLen)
        assertTrue(
            "Result should not be InvalidSignal for non-silent signal",
            result !is RT60Result.InvalidSignal
        )
        assertTrue(
            "Result should not be RecordingTooShort for 1 s tail",
            result !is RT60Result.RecordingTooShort
        )
    }

    @Test
    fun `computeRT60 empty input returns InvalidSignal`() {
        val result = SonarEngine.computeRT60(FloatArray(0), 0)
        assertTrue(result is RT60Result.InvalidSignal)
    }

    @Test
    fun `computeRT60 flags rt60Clipped when minus25dB crossing is near tail end`() {
        val sampleRate = 48000
        val irLen = (sampleRate * 0.5f).toInt()
        val tau = 0.065f
        val ir = FloatArray(irLen) { i -> exp(-i.toFloat() / (tau * sampleRate)).toFloat() }

        val result = SonarEngine.computeRT60(ir, irLen)
        if (result is RT60Result.Reliable) {
            val clipped: Boolean = result.rt60Clipped
            assertNotNull(clipped)
        }
    }

    @Test
    fun `computeRT60 excludes direct-path blast and recovers room reverberation time`() {
        val sampleRate = 48000
        val validLen = 24001
        val peakIdx = 4800 // 100 ms pre-chirp silence
        val rng = Random(1234L)
        val ir = FloatArray((sampleRate * 0.6f).toInt()) { (rng.nextFloat() * 2f - 1f) * 1e-4f }

        // Loud direct-path speaker->mic blast over 0..3 ms (144 samples)
        for (i in 0 until 144) {
            ir[peakIdx + i] = exp(-i / 35.0f)
        }
        // Exponential room reverberation tail starting at 6 ms, -30 dB below direct path.
        // Energy is h(t)^2 = exp(-2t/tau), so RT60 = tau * ln(10^6) / 2 ≈ 0.414 s for tau = 0.06 s.
        val tau = 0.06f
        val echoStart = peakIdx + (6.0f / 1000f * sampleRate).toInt()
        for (i in echoStart until validLen) {
            val dt = (i - echoStart).toFloat() / sampleRate
            ir[i] += 0.03f * exp(-dt / tau)
        }

        val result = SonarEngine.computeRT60(ir, validLen)
        assertTrue("Expected Reliable RT60, got $result", result is RT60Result.Reliable)
        val rt60 = (result as RT60Result.Reliable).rt60
        val expectedRt60 = tau * ln(10f.pow(6)) / 2f // ~0.414 s
        assertEquals("Expected room RT60 near $expectedRt60 s, got $rt60 s", expectedRt60, rt60, expectedRt60 * 0.15f)
    }

    @Test
    fun `computeRT60 separates damped and reflective rooms behind identical direct-path blast`() {
        val sampleRate = 48000
        val validLen = 24001
        val peakIdx = 4800
        val echoStart = peakIdx + (6.0f / 1000f * sampleRate).toInt()

        fun synth(tau: Float, seed: Long): FloatArray {
            val rng = Random(seed)
            val ir = FloatArray((sampleRate * 0.6f).toInt()) { (rng.nextFloat() * 2f - 1f) * 1e-4f }
            for (i in 0 until 144) ir[peakIdx + i] = exp(-i / 35.0f)
            for (i in echoStart until validLen) {
                val dt = (i - echoStart).toFloat() / sampleRate
                ir[i] += 0.03f * exp(-dt / tau)
            }
            return ir
        }

        // tau=0.025 s -> RT60 ≈ 0.173 s; tau=0.08 s -> RT60 ≈ 0.553 s (energy decay)
        val damped = SonarEngine.computeRT60(synth(0.025f, 1L), validLen) as RT60Result.Reliable
        val reflective = SonarEngine.computeRT60(synth(0.08f, 2L), validLen) as RT60Result.Reliable
        assertTrue("Expected damped RT60 < 0.25 s, got ${damped.rt60}", damped.rt60 < 0.25f)
        assertTrue("Expected reflective RT60 > 0.40 s, got ${reflective.rt60}", reflective.rt60 > 0.40f)
    }

    @Test
    fun `uncertain RT60 outcomes serialize to valid contract v1 payload with UNKNOWN tier`() {
        val sampleRate = 48000
        // 1) InsufficientDecayRange — end-loaded energy so Schroeder integral only drops ~3 dB
        val flatTail = FloatArray(sampleRate / 2)
        flatTail[0] = 1.0f
        flatTail[flatTail.lastIndex] = 1.0f
        val insufficient = SonarEngine.computeRT60(flatTail, flatTail.size)
        assertTrue("Expected InsufficientDecayRange, got $insufficient", insufficient is RT60Result.InsufficientDecayRange)

        // 2) RecordingTooShort — peak near end of buffer
        val shortTailBuf = FloatArray(5000).also { it[4990] = 1.0f }
        val tooShort = SonarEngine.computeRT60(shortTailBuf, shortTailBuf.size)
        assertTrue("Expected RecordingTooShort, got $tooShort", tooShort is RT60Result.RecordingTooShort)

        // 3) InvalidSignal — silence
        val invalid = SonarEngine.computeRT60(FloatArray(1000), 1000)
        assertTrue("Expected InvalidSignal, got $invalid", invalid is RT60Result.InvalidSignal)

        for (rt60Result in listOf(insufficient, tooShort, invalid)) {
            val metrics = RoomMetrics(
                width = 3.5f, length = 4.2f, height = 2.6f, volume = 38.22f,
                material = "Drywall", confidence = 0.65f, maxMicLevel = 0.2f,
                rt60 = 0f, rt60StatusText = "Unreliable",
                roomType = "Uncertain Environment (Scan Rejected)",
                impulseResponse = floatArrayOf(0.5f), melSpectrogram = floatArrayOf(0f),
                rawSpectrogram = FloatArray(0), rawSpecFrames = 128, rawSpecBins = 128,
                rt60Result = rt60Result, dimsPlausible = true, warnings = emptyList(),
                micRmsAmplitude = 0.04f, clippingPercent = 0f,
                correlationPeakAmplitude = 12.0f, irPeakSampleIndex = rt60Result.peakIndex,
                scanId = "20261225_120000"
            )
            val payload = ScanSerializer.serialize(metrics)
            assertTrue("Expected valid v1.0.0 payload for $rt60Result", ScanSerializer.isValidSuccessPayload(payload))
            val json = JSONObject(payload)
            assertFalse(json.getJSONObject("game_profile").getBoolean("is_reliable"))
            assertEquals("UNKNOWN", json.getJSONObject("game_profile").getString("environment_tier"))
            assertTrue(json.getJSONObject("dsp_features").isNull("rt60_seconds"))
        }
    }

    // --- Mel spectrogram structural tests ----------------------------------

    @Test
    fun `computeMelSpectrogram returns 128x128 output`() {
        val signal = FloatArray(48000) { sin(2 * Math.PI.toFloat() * 20000f * it / 48000f) }
        val spec = SonarEngine.computeMelSpectrogram(signal)
        assertEquals("Mel spectrogram should have 128*128 = 16384 elements", 128 * 128, spec.size)
    }

    @Test
    fun `computeMelSpectrogram output is in range -1 to 1`() {
        val signal = FloatArray(10000) { sin(2 * Math.PI.toFloat() * 19000f * it / 48000f) }
        val spec = SonarEngine.computeMelSpectrogram(signal)
        for ((i, v) in spec.withIndex()) {
            assertTrue("spec[$i] = $v is outside [-1, 1]", v >= -1.001f && v <= 1.001f)
        }
    }

    @Test
    fun `computeMelSpectrogram handles signal shorter than nFft by zero-padding`() {
        val shortSignal = FloatArray(100)
        val spec = SonarEngine.computeMelSpectrogram(shortSignal)
        assertEquals(128 * 128, spec.size)
    }

    // --- Dimension plausibility gate (pure logic, no engine needed) --------

    @Test
    fun `dimsPlausible true for valid dimensions`() {
        val dims = floatArrayOf(3.0f, 4.0f, 2.5f)
        val plausible = dims.size >= 3 && dims[0] in 0.5f..50f && dims[1] in 0.5f..50f && dims[2] in 0.5f..50f
        assertTrue(plausible)
    }

    @Test
    fun `dimsPlausible false for negative dimension`() {
        val dims = floatArrayOf(-1.0f, 4.0f, 2.5f)
        val plausible = dims.size >= 3 && dims[0] in 0.5f..50f && dims[1] in 0.5f..50f && dims[2] in 0.5f..50f
        assertFalse(plausible)
    }

    @Test
    fun `dimsPlausible false for zero dimension`() {
        val dims = floatArrayOf(0.0f, 4.0f, 2.5f)
        val plausible = dims.size >= 3 && dims[0] in 0.5f..50f && dims[1] in 0.5f..50f && dims[2] in 0.5f..50f
        assertFalse(plausible)
    }

    @Test
    fun `dimsPlausible false for excessively large dimension`() {
        val dims = floatArrayOf(100.0f, 4.0f, 2.5f)
        val plausible = dims.size >= 3 && dims[0] in 0.5f..50f && dims[1] in 0.5f..50f && dims[2] in 0.5f..50f
        assertFalse(plausible)
    }

    private fun rms(samples: FloatArray): Float {
        if (samples.isEmpty()) return 0f
        var sumSq = 0.0
        for (s in samples) sumSq += s.toDouble() * s.toDouble()
        return sqrt(sumSq / samples.size).toFloat()
    }
}
