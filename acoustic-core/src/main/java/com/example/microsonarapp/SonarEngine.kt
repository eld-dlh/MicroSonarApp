package com.example.microsonarapp

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.os.Build
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.util.Log
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jtransforms.fft.FloatFFT_1D
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.FloatBuffer
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.*

// ---------------------------------------------------------------------------
// Exceptions
// ---------------------------------------------------------------------------

/** Typed acquisition failure with optional signal measurements collected before the failure. */
data class PartialSignalQuality(
    val peakAmplitude: Float,
    val rmsAmplitude: Float,
    val clippingPercent: Float,
    val peakIndex: Int = 0,
    val correlationPeakAmplitude: Float = 0f,
    val peakIsAtStart: Boolean = false,
    val warnings: List<String> = emptyList(),
    val correlationPeakToSidelobeRmsRatio: Float? = null
)

class ScanFailureException(
    message: String,
    val failureReason: String = "UNKNOWN_ERROR",
    val signalQuality: PartialSignalQuality? = null,
    val audioCaptureConfiguration: AudioCaptureConfiguration? = null,
    val audioEffectsStatus: AudioEffectsStatus? = null
) : Exception(message)

data class AudioCaptureConfiguration(
    val requestedSampleRateHz: Int = 48_000,
    val actualInputSampleRateHz: Int? = null,
    val requestedInputChannelCount: Int = 1,
    val actualInputChannelCount: Int? = null,
    val inputEncoding: String = "PCM_16BIT",
    val audioSource: String = "MIC",
    val minimumInputBufferBytes: Int? = null,
    val allocatedInputBufferBytes: Int? = null,
    val actualOutputSampleRateHz: Int? = null,
    val outputChannelCount: Int? = null,
    val outputEncoding: String = "PCM_FLOAT",
    val allocatedOutputBufferBytes: Int? = null
)

data class AudioEffectsStatus(
    val aecAvailable: Boolean,
    val aecWasEnabled: Boolean,
    val aecDisabledByApp: Boolean,
    val agcAvailable: Boolean,
    val agcWasEnabled: Boolean,
    val agcDisabledByApp: Boolean,
    val nsAvailable: Boolean,
    val nsWasEnabled: Boolean,
    val nsDisabledByApp: Boolean
)

data class ScanRunIdentity(
    val scanId: String,
    val timestampUtc: String
)

// ---------------------------------------------------------------------------
// RT60 result — sealed hierarchy (unchanged contract)
// ---------------------------------------------------------------------------

sealed class RT60Result {
    abstract val peakIndex: Int
    abstract val tailMs: Float
    abstract val has5dB: Boolean
    abstract val has25dB: Boolean
    abstract val maxDecayDb: Float

    data class Reliable(
        val rt60: Float,
        /** True when idx25 was within RT60_TAIL_CLIP_MARGIN_MS of the recording end. */
        val rt60Clipped: Boolean,
        override val peakIndex: Int,
        override val tailMs: Float,
        override val has5dB: Boolean,
        override val has25dB: Boolean,
        override val maxDecayDb: Float
    ) : RT60Result()

    data class InsufficientDecayRange(
        override val peakIndex: Int,
        override val tailMs: Float,
        override val has5dB: Boolean,
        override val has25dB: Boolean,
        override val maxDecayDb: Float
    ) : RT60Result()

    data class RecordingTooShort(
        override val peakIndex: Int,
        override val tailMs: Float,
        override val has5dB: Boolean,
        override val has25dB: Boolean,
        override val maxDecayDb: Float
    ) : RT60Result()

    data class InvalidSignal(
        override val peakIndex: Int = 0,
        override val tailMs: Float = 0f,
        override val has5dB: Boolean = false,
        override val has25dB: Boolean = false,
        override val maxDecayDb: Float = 0f
    ) : RT60Result()
}

// ---------------------------------------------------------------------------
// Matched-filter output
// ---------------------------------------------------------------------------

class MatchedFilterResult(
    val normalized: FloatArray,
    val raw: FloatArray,
    val maxAbsVal: Float,
    val maxAbsIdx: Int,
    val validFullWindowLength: Int,
    /**
     * True when the correlation peak falls within the first
     * [SonarEngine.PEAK_AT_START_GUARD_MS] ms of the recording.
     * This strongly suggests no room reflection was captured — the peak is
     * either electronic bleed-through or the first chirp onset, not an echo.
     */
    val peakIsAtStart: Boolean,
    val peakToSidelobeRmsRatio: Float? = null
)

// ---------------------------------------------------------------------------
// RoomMetrics — full output bundle
// ---------------------------------------------------------------------------

data class RoomMetrics(
    val width: Float,
    val length: Float,
    val height: Float,
    val volume: Float,
    val material: String,
    val confidence: Float,
    val maxMicLevel: Float,
    val rt60: Float,
    val rt60StatusText: String,
    val roomType: String,
    val impulseResponse: FloatArray,  // Normalised IR starting from IR peak, for visualisation
    val melSpectrogram: FloatArray,   // ML spectrogram input (128×128)
    val rawSpectrogram: FloatArray,   // Raw mic STFT heatmap (128×128)
    val rawSpecFrames: Int,
    val rawSpecBins: Int,
    val rt60Result: RT60Result,
    /**
     * True only when all three ONNX-estimated dimensions are within the
     * physical plausibility range [MIN_DIM_M, MAX_DIM_M].
     * When false, dimension and volume displays should be marked unreliable.
     */
    val dimsPlausible: Boolean,
    /**
     * Non-fatal quality warnings accumulated during the scan.
     * Empty list = no warnings. Displayed in the UI and written to the summary log.
     */
    val warnings: List<String>,
    // Contract serialization metadata; defaults preserve existing callers.
    val micRmsAmplitude: Float = 0f,
    val clippingPercent: Float = 0f,
    val correlationPeakAmplitude: Float = 0f,
    val irPeakSampleIndex: Int = rt60Result.peakIndex,
    val peakIsAtStart: Boolean = false,
    val diagnosticScan: Boolean = false,
    val aecAvailable: Boolean = false, val aecWasEnabled: Boolean = false, val aecDisabledByApp: Boolean = false,
    val agcAvailable: Boolean = false, val agcWasEnabled: Boolean = false, val agcDisabledByApp: Boolean = false,
    val nsAvailable: Boolean = false, val nsWasEnabled: Boolean = false, val nsDisabledByApp: Boolean = false,
    val irPeakAmplitude: Float = 0f,
    val validWindowLengthSamples: Int = 0,
    val onnxModelSizeBytes: Int = 0,
    val scanId: String = "",
    val scanTimestampUtc: String = "",
    val correlationPeakToSidelobeRmsRatio: Float? = null,
    val audioCaptureConfiguration: AudioCaptureConfiguration? = null
)

// ---------------------------------------------------------------------------
// SonarEngine
// ---------------------------------------------------------------------------

class SonarEngine(private val context: Context) {

    companion object {
        private const val TAG = "SonarEngine"

        // Audio constants
        private const val SAMPLE_RATE = 48000
        private const val CHIRP_DURATION_S = 0.1f    // 100 ms
        private const val F_START = 18000f
        private const val F_END   = 22000f

        // Mel spectrogram constants
        private const val N_FFT    = 2048
        private const val N_MELS   = 128
        private const val F_MIN    = 17000f
        private const val F_MAX    = 23000f

        // Quality gates
        /** Minimum peak microphone amplitude to consider a recording usable. */
        private const val MIN_MIC_THRESHOLD = 0.002f
        /** Minimum band-passed 18-22 kHz peak amplitude required to confirm chirp energy. */
        private const val MIN_ULTRASONIC_PEAK = 0.0003f
        /** Minimum matched-filter correlation peak when SNR is also weak. */
        private const val MIN_CORRELATION_PEAK = 0.02f
        /** Minimum matched-filter peak-to-sidelobe RMS ratio when correlation peak is weak. */
        private const val MIN_CORRELATION_SNR = 4.5f
        /** Early-exit thresholds for selecting an AudioSource without falling through. */
        private const val CLEAN_CAPTURE_CORRELATION_PEAK = 1.0f
        private const val CLEAN_CAPTURE_SNR = 6.0f
        /** Delay between AudioSource attempts so echoes decay and AudioFlinger releases handles. */
        private const val SOURCE_SWITCH_SETTLE_MS = 150L
        /** Trailing silence appended in MODE_STREAM so AudioFlinger flushes the entire chirp. */
        private const val STREAM_TRAILING_SILENCE_SAMPLES = 2400
        /** Clipping warning threshold (percentage of samples at or above 0.999). */
        private const val CLIP_WARNING_PERCENT = 1.0f
        /**
         * If the matched-filter peak falls within this many milliseconds of the
         * start of the recording, flag it as "peak at start" (no echo detected).
         */
        const val PEAK_AT_START_GUARD_MS = 2.0f   // 2 ms = 96 samples at 48 kHz
        /**
         * If the −25 dB crossing falls within this many milliseconds of the end
         * of the valid tail, the RT60 may be truncated by the recording window.
         */
        private const val RT60_TAIL_CLIP_MARGIN_MS = 20.0f
        // Pre-peak noise estimation & direct-path exclusion constants
        private const val PRE_PEAK_NOISE_MIN_SAMPLES = 960   // 20 ms pre-peak silence
        private const val PRE_PEAK_GUARD_SAMPLES = 480       // 10 ms guard before direct peak
        private const val DIRECT_PATH_EXCLUSION_MS = 6.0f    // 6 ms = 288 samples (~2 m round-trip)
        private const val NOISE_WINDOW_SAMPLES = 480         // 10 ms moving window for tail truncation
        private const val NOISE_TRUNCATION_FACTOR = 2.0      // stop when smoothed power <= 2x noise floor

        // Dimension plausibility bounds (metres)
        private const val MIN_DIM_M = 0.5f
        private const val MAX_DIM_M = 50.0f

        // Material labels (must match ONNX output index order)
        val MATERIALS = arrayOf("Concrete", "Drywall", "Wood", "Carpet", "Glass")

        fun createScanIdentity(): ScanRunIdentity {
            val now = Date()
            val scanId = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US)
                .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(now)
            val timestamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
                .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(now)
            return ScanRunIdentity(scanId, timestamp)
        }

        fun createScanId(): String = createScanIdentity().scanId

        fun createTimestampUtc(): String = createScanIdentity().timestampUtc

        // Pure DSP helpers exposed on Companion so JVM tests exercise production code directly.
        internal fun generateLogChirp(): FloatArray {
            val nSamples = (CHIRP_DURATION_S * SAMPLE_RATE).toInt()
            val chirp = FloatArray(nSamples)
            val logRatio = ln(F_END / F_START)
            for (i in 0 until nSamples) {
                val t = i.toFloat() / SAMPLE_RATE
                val phase = 2.0 * Math.PI * F_START * CHIRP_DURATION_S / logRatio *
                            (exp(t / CHIRP_DURATION_S * logRatio) - 1.0)
                val window = 0.5 * (1.0 - cos(2.0 * Math.PI * i / nSamples))
                chirp[i] = (0.85 * sin(phase) * window).toFloat()
            }
            return chirp
        }

        internal fun bandPassUltrasonic(
            signal: FloatArray,
            fLowHz: Float = 16500f,
            fHighHz: Float = 23200f
        ): FloatArray {
            if (signal.isEmpty()) return signal
            var nFft = 1
            while (nFft < signal.size) nFft = nFft shl 1

            val fft = FloatFFT_1D(nFft.toLong())
            val spec = FloatArray(nFft * 2)
            for (i in signal.indices) spec[2 * i] = signal[i]

            fft.complexForward(spec)

            val minBin = ((fLowHz / SAMPLE_RATE) * nFft).toInt().coerceIn(1, nFft / 2)
            val maxBin = ((fHighHz / SAMPLE_RATE) * nFft).toInt().coerceIn(minBin, nFft / 2)

            // Zero DC, Nyquist, and out-of-band bins while preserving conjugate symmetry.
            spec[0] = 0f
            spec[1] = 0f
            for (k in 1 until minBin) {
                spec[2 * k] = 0f
                spec[2 * k + 1] = 0f
                val sym = nFft - k
                spec[2 * sym] = 0f
                spec[2 * sym + 1] = 0f
            }
            for (k in (maxBin + 1)..(nFft / 2)) {
                spec[2 * k] = 0f
                spec[2 * k + 1] = 0f
                if (k < nFft / 2) {
                    val sym = nFft - k
                    spec[2 * sym] = 0f
                    spec[2 * sym + 1] = 0f
                }
            }

            fft.complexInverse(spec, true)
            return FloatArray(signal.size) { i -> spec[2 * i] }
        }

        internal fun matchedFilter(echo: FloatArray, ref: FloatArray): MatchedFilterResult {
            val outRaw  = FloatArray(echo.size)
            val outNorm = FloatArray(echo.size)

            if (echo.isEmpty() || ref.isEmpty() || echo.size < ref.size) {
                return MatchedFilterResult(outNorm, outRaw, 0f, 0, 0, peakIsAtStart = false)
            }

            val validFullWindowLen = echo.size - ref.size + 1
            // FFT-accelerated cross-correlation: O(N log N) instead of O(N * M).
            var nFft = 1
            while (nFft < echo.size + ref.size) nFft = nFft shl 1

            val fft = FloatFFT_1D(nFft.toLong())
            val echoSpec = FloatArray(nFft * 2)
            val refSpec = FloatArray(nFft * 2)
            for (i in echo.indices) echoSpec[2 * i] = echo[i]
            for (i in ref.indices) refSpec[2 * i] = ref[i]

            fft.complexForward(echoSpec)
            fft.complexForward(refSpec)

            // Cross-correlation spectrum: E[k] * conj(R[k])
            for (k in 0 until nFft) {
                val reE = echoSpec[2 * k]
                val imE = echoSpec[2 * k + 1]
                val reR = refSpec[2 * k]
                val imR = refSpec[2 * k + 1]
                echoSpec[2 * k]     = reE * reR + imE * imR
                echoSpec[2 * k + 1] = imE * reR - reE * imR
            }
            fft.complexInverse(echoSpec, true)

            var maxVal = 0f
            var maxIdx = 0
            for (i in 0 until validFullWindowLen) {
                val sum = echoSpec[2 * i]
                outRaw[i] = sum
                val absSum = abs(sum)
                if (absSum > maxVal) {
                    maxVal = absSum
                    maxIdx = i
                }
            }

            // If the entire correlation is below the noise floor, return zeroed result.
            if (maxVal < 1e-6f) {
                return MatchedFilterResult(outNorm, outRaw, 0f, 0, validFullWindowLen, peakIsAtStart = false)
            }

            for (i in 0 until validFullWindowLen) {
                outNorm[i] = outRaw[i] / maxVal
            }
            // Explicitly zero beyond the valid window
            for (i in validFullWindowLen until echo.size) {
                outNorm[i] = 0f
                outRaw[i]  = 0f
            }

            // Detect if the peak is suspiciously early (direct bleed-through vs. echo)
            val peakAtStartGuardSamples = (PEAK_AT_START_GUARD_MS / 1000f * SAMPLE_RATE).toInt()
            val peakIsAtStart = maxIdx < peakAtStartGuardSamples

            return MatchedFilterResult(
                outNorm, outRaw, maxVal, maxIdx, validFullWindowLen, peakIsAtStart,
                CorrelationQuality.peakToSidelobeRmsRatio(
                    outRaw, validFullWindowLen, maxIdx, maxVal, SAMPLE_RATE, PEAK_AT_START_GUARD_MS
                )
            )
        }

        internal fun evaluateReflectionFailure(
            maxAmp: Float,
            ultrasonicPeak: Float,
            filterResult: MatchedFilterResult,
            mediaVolumeMuted: Boolean = false
        ): Pair<String, String>? {
            if (maxAmp < MIN_MIC_THRESHOLD) {
                val muteHint = if (mediaVolumeMuted) " Device media volume is muted (0%)." else ""
                return "SILENT_MIC" to (
                    "Microphone signal is silent (peak=${"%.4f".format(Locale.US, maxAmp)} < threshold $MIN_MIC_THRESHOLD).$muteHint " +
                        "Check microphone permission, volume, and that the device speaker is not blocked."
                    )
            }
            if (filterResult.maxAbsVal < 1e-6f) {
                return "NO_REFLECTION" to (
                    "Matched filter produced no detectable peak. " +
                        "The microphone may not have captured the chirp reflection."
                    )
            }
            if (ultrasonicPeak < MIN_ULTRASONIC_PEAK) {
                val muteHint = if (mediaVolumeMuted) " Device media volume is muted (0%)." else ""
                return "NO_REFLECTION" to (
                    "No ultrasonic 18-22 kHz chirp energy reached the microphone " +
                        "(ultrasonicPeak=${"%.5f".format(Locale.US, ultrasonicPeak)} < threshold $MIN_ULTRASONIC_PEAK).$muteHint " +
                        "Only lower-frequency sound was captured."
                    )
            }
            val snr = filterResult.peakToSidelobeRmsRatio ?: 0f
            if (filterResult.maxAbsVal < MIN_CORRELATION_PEAK && snr < MIN_CORRELATION_SNR) {
                return "NO_REFLECTION" to (
                    "Ultrasonic signal contained no detectable chirp reflection peak " +
                        "(corr=${"%.4f".format(Locale.US, filterResult.maxAbsVal)}, snr=${"%.2f".format(Locale.US, snr)})."
                    )
            }
            return null
        }

        internal fun computeRT60(rir: FloatArray, validLen: Int): RT60Result {
            val safeValidLen = min(validLen, rir.size)
            if (safeValidLen <= 0) return RT60Result.InvalidSignal()

            // Find the absolute peak within the valid window
            var maxIdx = 0
            var maxVal = 0f
            for (i in 0 until safeValidLen) {
                val absVal = abs(rir[i])
                if (absVal > maxVal) { maxVal = absVal; maxIdx = i }
            }
            if (maxVal < 1e-6f) return RT60Result.InvalidSignal()

            val validTailLen = safeValidLen - maxIdx
            val tailMs = (validTailLen.toFloat() / SAMPLE_RATE) * 1000f
            val minTailSamples = SAMPLE_RATE / 10  // 100 ms minimum

            if (validTailLen < minTailSamples) {
                return RT60Result.RecordingTooShort(
                    peakIndex = maxIdx, tailMs = tailMs,
                    has5dB = false, has25dB = false, maxDecayDb = 0f
                )
            }

            // Real device captures contain pre-chirp silence followed by a loud speaker->mic direct blast.
            // Exclude the first DIRECT_PATH_EXCLUSION_MS and subtract pre-peak noise power so RT60
            // reflects the room reverberation tail rather than the direct pulse.
            if (maxIdx >= PRE_PEAK_NOISE_MIN_SAMPLES) {
                val noiseEnd = maxIdx - PRE_PEAK_GUARD_SAMPLES
                var noiseSumSq = 0.0
                for (i in 0 until noiseEnd) {
                    val s = rir[i].toDouble()
                    noiseSumSq += s * s
                }
                val noisePower = if (noiseEnd > 0) noiseSumSq / noiseEnd else 0.0
                val echoStart = maxIdx + (DIRECT_PATH_EXCLUSION_MS / 1000f * SAMPLE_RATE).toInt()

                if (safeValidLen - echoStart >= minTailSamples) {
                    val earlyEnd = min(echoStart + 2400, safeValidLen) // first 50 ms after direct path
                    var earlySumSq = 0.0
                    for (i in echoStart until earlyEnd) {
                        val s = rir[i].toDouble()
                        earlySumSq += s * s
                    }
                    val earlyEchoPower = if (earlyEnd > echoStart) earlySumSq / (earlyEnd - echoStart) else 0.0
                    val hasGenuineEcho = noisePower <= 1e-12 || earlyEchoPower > noisePower * 3.0

                    if (hasGenuineEcho) {
                        val truncEnd = if (noisePower <= 1e-12) {
                            safeValidLen
                        } else {
                            var lastActiveEnd = echoStart
                            var winStart = echoStart
                            while (winStart < safeValidLen) {
                                val winEnd = min(winStart + NOISE_WINDOW_SAMPLES, safeValidLen)
                                var winSumSq = 0.0
                                for (i in winStart until winEnd) {
                                    val s = rir[i].toDouble()
                                    winSumSq += s * s
                                }
                                val winMean = winSumSq / (winEnd - winStart)
                                if (winMean > noisePower * NOISE_TRUNCATION_FACTOR) {
                                    lastActiveEnd = winEnd
                                }
                                winStart = winEnd
                            }
                            lastActiveEnd
                        }

                        if (truncEnd - echoStart >= minTailSamples) {
                            val echoResult = computeSchroederT20(
                                rir = rir,
                                startIdx = echoStart,
                                endIdx = truncEnd,
                                noisePower = noisePower,
                                reportedPeakIdx = maxIdx,
                                reportedTailMs = tailMs
                            )
                            if (echoResult is RT60Result.Reliable) {
                                return echoResult
                            }
                        }
                    }
                }
            }

            // Fallback (synthetic IRs starting near index 0, or very short/heavily damped rooms).
            return computeSchroederT20(
                rir = rir,
                startIdx = maxIdx,
                endIdx = safeValidLen,
                noisePower = 0.0,
                reportedPeakIdx = maxIdx,
                reportedTailMs = tailMs
            )
        }

        private fun computeSchroederT20(
            rir: FloatArray,
            startIdx: Int,
            endIdx: Int,
            noisePower: Double,
            reportedPeakIdx: Int,
            reportedTailMs: Float
        ): RT60Result {
            val validTailLen = endIdx - startIdx
            val minTailSamples = SAMPLE_RATE / 10  // 100 ms minimum
            if (validTailLen < minTailSamples) {
                return RT60Result.RecordingTooShort(
                    peakIndex = reportedPeakIdx, tailMs = reportedTailMs,
                    has5dB = false, has25dB = false, maxDecayDb = 0f
                )
            }

            // Schroeder backward energy integral (double precision for accuracy)
            val energy = DoubleArray(validTailLen)
            var cumulative = 0.0
            for (i in validTailLen - 1 downTo 0) {
                val sample = rir[startIdx + i].toDouble()
                val netPower = max(0.0, sample * sample - noisePower)
                cumulative += netPower
                energy[i] = cumulative
            }

            val maxEnergy = energy.maxOrNull() ?: 0.0
            if (maxEnergy <= 1e-12) return RT60Result.InvalidSignal(peakIndex = reportedPeakIdx, tailMs = reportedTailMs)

            val dbEnergy = FloatArray(validTailLen)
            var minDb = 0f
            for (i in 0 until validTailLen) {
                val norm = energy[i] / maxEnergy
                val db = (10.0 * log10(max(norm, 1e-10))).toFloat()
                dbEnergy[i] = db
                if (db < minDb) minDb = db
            }
            val maxDecayDb = abs(minDb)

            var idx5  = -1
            var idx25 = -1
            for (i in 0 until validTailLen) {
                if (idx5  == -1 && dbEnergy[i] <= -5.0f)  idx5  = i
                if (idx25 == -1 && dbEnergy[i] <= -25.0f) idx25 = i
            }

            val has5dB  = idx5  != -1
            val has25dB = idx25 != -1

            // T20: measure time for 20 dB drop (from −5 dB to −25 dB), scale ×3 → RT60
            if (has5dB && has25dB && idx25 > idx5) {
                val samplesFor20dB = (idx25 - idx5).toFloat()
                val timeFor20dB    = samplesFor20dB / SAMPLE_RATE
                val rt60           = timeFor20dB * 3.0f

                // Check whether idx25 is dangerously close to the end of the tail
                val tailClipMarginSamples = (RT60_TAIL_CLIP_MARGIN_MS / 1000f * SAMPLE_RATE).toInt()
                val rt60Clipped = idx25 >= (validTailLen - tailClipMarginSamples)

                return RT60Result.Reliable(
                    rt60 = rt60, rt60Clipped = rt60Clipped,
                    peakIndex = reportedPeakIdx, tailMs = reportedTailMs,
                    has5dB = true, has25dB = true, maxDecayDb = maxDecayDb
                )
            }

            return RT60Result.InsufficientDecayRange(
                peakIndex = reportedPeakIdx, tailMs = reportedTailMs,
                has5dB = has5dB, has25dB = has25dB, maxDecayDb = maxDecayDb
            )
        }

        private fun logIrTailDiagnostics(
            scanTs: String,
            rir: FloatArray,
            validLen: Int,
            peakIdx: Int,
            echoResult: RT60Result
        ) {
            val safeValidLen = min(validLen, rir.size)
            val tailMs = if (safeValidLen > peakIdx) ((safeValidLen - peakIdx).toFloat() / SAMPLE_RATE) * 1000f else 0f
            val rawResult = if (safeValidLen > peakIdx) {
                computeSchroederT20(rir, peakIdx, safeValidLen, 0.0, peakIdx, tailMs)
            } else {
                RT60Result.InvalidSignal()
            }
            val rawLabel = when (rawResult) {
                is RT60Result.Reliable -> "${"%.3f".format(Locale.US, rawResult.rt60)}s"
                else -> rawResult.javaClass.simpleName
            }
            val echoLabel = when (echoResult) {
                is RT60Result.Reliable -> "${"%.3f".format(Locale.US, echoResult.rt60)}s(clip=${echoResult.rt60Clipped})"
                else -> echoResult.javaClass.simpleName
            }
            val noiseEnd = (peakIdx - PRE_PEAK_GUARD_SAMPLES).coerceAtLeast(0)
            var noiseSumSq = 0.0
            for (i in 0 until noiseEnd) {
                val s = rir[i].toDouble()
                noiseSumSq += s * s
            }
            val prePeakNoiseRms = if (noiseEnd > 0) sqrt(noiseSumSq / noiseEnd).toFloat() else 0f
            val echoStart = (peakIdx + (DIRECT_PATH_EXCLUSION_MS / 1000f * SAMPLE_RATE).toInt()).coerceAtMost(safeValidLen)
            var echoPeakAfter6ms = 0f
            for (i in echoStart until safeValidLen) {
                val a = abs(rir[i])
                if (a > echoPeakAfter6ms) echoPeakAfter6ms = a
            }
            fun bandDb(startMs: Int, endMs: Int): String {
                val s = (peakIdx + startMs * SAMPLE_RATE / 1000).coerceIn(0, safeValidLen)
                val e = (peakIdx + endMs * SAMPLE_RATE / 1000).coerceIn(s, safeValidLen)
                if (e <= s) return "n/a"
                var sumSq = 0.0
                for (i in s until e) {
                    val v = rir[i].toDouble()
                    sumSq += v * v
                }
                val rms = sqrt(sumSq / (e - s))
                return "${"%.1f".format(Locale.US, 20.0 * log10(max(rms, 1e-10)))}dB"
            }
            Log.i(
                TAG,
                "[$scanTs] IR tail diag: rawRt60=$rawLabel echoRt60=$echoLabel " +
                    "prePeakNoiseRms=${"%.5f".format(Locale.US, prePeakNoiseRms)} " +
                    "echoPeakAfter6ms=${"%.4f".format(Locale.US, echoPeakAfter6ms)} " +
                    "relRms[6-20=${bandDb(6, 20)}, 20-50=${bandDb(20, 50)}, " +
                    "50-100=${bandDb(50, 100)}, 100-200=${bandDb(100, 200)}, 200-300=${bandDb(200, 300)}]"
            )
        }

        internal fun computeMelSpectrogram(signal: FloatArray): FloatArray {
            val nFrames = 128
            // Guard: if the trimmed IR is shorter than nFft, pad with zeros.
            val paddedSignal = if (signal.size < N_FFT) {
                signal.copyOf(N_FFT)
            } else {
                signal
            }
            val hop = max(1, (paddedSignal.size - N_FFT) / nFrames)
            val spec2D = Array(N_MELS) { FloatArray(nFrames) }

            val window = FloatArray(N_FFT) {
                0.5f * (1.0f - cos(2.0f * Math.PI.toFloat() * it / N_FFT))
            }

            val melMin = 2595.0f * log10(1.0f + F_MIN / 700.0f)
            val melMax = 2595.0f * log10(1.0f + F_MAX / 700.0f)
            val melBins = FloatArray(N_MELS + 2) {
                val m = melMin + (melMax - melMin) * it / (N_MELS + 1)
                700.0f * (10.0f.pow(m / 2595.0f) - 1.0f)
            }
            val binIdx = IntArray(N_MELS + 2) {
                ((N_FFT + 1) * melBins[it] / SAMPLE_RATE).toInt().coerceIn(0, N_FFT / 2)
            }

            var sMin = Float.MAX_VALUE
            var sMax = -Float.MAX_VALUE
            val fft = FloatFFT_1D(N_FFT.toLong())
            val fftBuf = FloatArray(N_FFT * 2)
            val minBin = binIdx.first()
            val maxBin = min(binIdx.last() + 1, N_FFT / 2)

            for (f in 0 until nFrames) {
                val start = (f * hop).coerceIn(0, paddedSignal.size - N_FFT)
                fftBuf.fill(0f)
                for (n in 0 until N_FFT) {
                    fftBuf[2 * n] = paddedSignal[start + n] * window[n]
                }
                fft.complexForward(fftBuf)
                val power = FloatArray(N_FFT / 2 + 1)
                for (k in minBin until maxBin) {
                    val re = fftBuf[2 * k]
                    val im = fftBuf[2 * k + 1]
                    power[k] = re * re + im * im
                }
                for (m in 0 until N_MELS) {
                    val fLeft   = binIdx[m]
                    val fCenter = binIdx[m + 1]
                    val fRight  = binIdx[m + 2]
                    var melEnergy = 0f
                    for (k in fLeft until fCenter) {
                        if (fCenter > fLeft) melEnergy += power[k] * (k - fLeft).toFloat() / (fCenter - fLeft)
                    }
                    for (k in fCenter until fRight) {
                        if (fRight > fCenter) melEnergy += power[k] * (fRight - k).toFloat() / (fRight - fCenter)
                    }
                    val logMel = 10.0f * log10(melEnergy + 1e-9f)
                    spec2D[m][f] = logMel
                    if (logMel < sMin) sMin = logMel
                    if (logMel > sMax) sMax = logMel
                }
            }

            val range = if (sMax > sMin) sMax - sMin else 1f
            val outTensor = FloatArray(N_MELS * nFrames)
            var p = 0
            for (m in 0 until N_MELS) for (f in 0 until nFrames) {
                outTensor[p++] = 2.0f * (spec2D[m][f] - sMin) / range - 1.0f
            }
            return outTensor
        }
    }

    // Provided for the unused `hopLength` field that was present in the
    // original constants block — preserved so nothing outside breaks.
    @Suppress("unused")
    private val hopLength = 512

    private val ortEnv = OrtEnvironment.getEnvironment()
    private val ortSession: OrtSession
    private val onnxModelSizeBytes: Int

    /** Release the per-engine ONNX session when the hosting app/plugin exits. */
    fun close() {
        try {
            ortSession.close()
        } catch (error: Exception) {
            Log.w(TAG, "Could not close the ONNX session", error)
        }
    }

    init {
        val modelBytes = context.assets.open("sonar_model.onnx").readBytes()
        onnxModelSizeBytes = modelBytes.size
        ortSession = ortEnv.createSession(modelBytes)
        Log.i(TAG, "ONNX session initialised (model ${modelBytes.size} bytes)")
    }

    // -----------------------------------------------------------------------
    // Chirp generation (delegates to Companion for pure-JVM testing)
    // -----------------------------------------------------------------------

    internal fun generateLogChirp(): FloatArray = Companion.generateLogChirp()

    // -----------------------------------------------------------------------
    // Main sweep entry point
    // -----------------------------------------------------------------------

    suspend fun runSweep(
        isDiagnostic: Boolean = false,
        scanId: String = createScanId(),
        scanTimestampUtc: String = createTimestampUtc(),
        includeVisualSpectrogram: Boolean = true
    ): RoomMetrics =
        withContext(Dispatchers.Default) {

        val scanTs = scanId
        val durationSec = if (isDiagnostic) 1.5f else 0.6f
        val chirp = generateLogChirp()
        val totalRecordSamples = (durationSec * SAMPLE_RATE).toInt()
        val warnings = mutableListOf<String>()

        Log.i(TAG, "[$scanTs] runSweep isDiagnostic=$isDiagnostic duration=${durationSec}s")

        // Inspect media volume and audio mode before acquiring audio hardware.
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val mediaVolumeMuted = inspectAudioEnvironment(audioManager, scanTs, warnings)

        // Request transient exclusive audio focus so Godot/system audio backs off during the chirp.
        val focusRequest = buildScanAudioFocusRequest()
        var focusAcquired = false
        val captureResult = try {
            if (audioManager != null) {
                try {
                    val result = audioManager.requestAudioFocus(focusRequest)
                    focusAcquired = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
                    Log.i(TAG, "[$scanTs] AudioFocus request result=$result granted=$focusAcquired")
                } catch (error: Exception) {
                    Log.w(TAG, "[$scanTs] Could not request audio focus: ${error.message}")
                }
            }
            captureSweepWithFallback(chirp, totalRecordSamples, scanTs, audioManager)
        } finally {
            if (focusAcquired && audioManager != null) {
                try {
                    audioManager.abandonAudioFocusRequest(focusRequest)
                    Log.d(TAG, "[$scanTs] AudioFocus abandoned")
                } catch (error: Exception) {
                    Log.w(TAG, "[$scanTs] Could not abandon audio focus: ${error.message}")
                }
            }
        }

        val recordedBuffer = captureResult.recordedBuffer
        val maxAmp = captureResult.maxAmp
        val rms = captureResult.rms
        val clipPercentage = captureResult.clipPercentage
        val ultrasonicPeak = captureResult.ultrasonicPeak
        val captureConfiguration = captureResult.captureConfiguration
        val effectsLog = captureResult.effectsLog

        Log.i(
            TAG,
            "[$scanTs] source=${captureResult.sourceName} encoding=${captureConfiguration.outputEncoding} " +
                "isStream=${captureResult.isStream} playbackHead=${captureResult.playbackHeadFrames} " +
                "Mic peak=${"%.4f".format(Locale.US, maxAmp)} ultrasonicPeak=${"%.5f".format(Locale.US, ultrasonicPeak)} " +
                "rms=${"%.4f".format(Locale.US, rms)} clip=${"%.2f".format(Locale.US, clipPercentage)}%"
        )

        // --- Priority-4: early exit on silent recording --------------------
        if (maxAmp < MIN_MIC_THRESHOLD) {
            val muteHint = if (mediaVolumeMuted) " Device media volume is muted (0%)." else ""
            throw ScanFailureException(
                "Microphone signal is silent (peak=${"%.4f".format(Locale.US, maxAmp)} < threshold $MIN_MIC_THRESHOLD).$muteHint " +
                    "Check microphone permission, volume, and that the device speaker is not blocked.",
                failureReason = "SILENT_MIC",
                signalQuality = PartialSignalQuality(maxAmp, rms, clipPercentage, warnings = warnings.toList()),
                audioCaptureConfiguration = captureConfiguration,
                audioEffectsStatus = effectsLog.toDiagnosticStatus()
            )
        }

        if (clipPercentage > CLIP_WARNING_PERCENT) {
            val msg = "Signal clipping detected: ${"%.1f".format(Locale.US, clipPercentage)}% of samples are at full scale. " +
                      "Move the device further from reflective surfaces or lower media volume."
            warnings.add(msg)
            Log.w(TAG, "[$scanTs] $msg")
        }

        // --- Priority-6: Matched filter (already computed during source selection) ---
        val filterResult = captureResult.filterResult ?: matchedFilter(bandPassUltrasonic(recordedBuffer), chirp)

        val reflectionFailure = evaluateReflectionFailure(maxAmp, ultrasonicPeak, filterResult, mediaVolumeMuted)
        if (reflectionFailure != null) {
            val (reason, message) = reflectionFailure
            throw ScanFailureException(
                message,
                failureReason = reason,
                signalQuality = PartialSignalQuality(
                    maxAmp, rms, clipPercentage, filterResult.maxAbsIdx,
                    filterResult.maxAbsVal, filterResult.peakIsAtStart, warnings.toList(),
                    filterResult.peakToSidelobeRmsRatio
                ),
                audioCaptureConfiguration = captureConfiguration,
                audioEffectsStatus = effectsLog.toDiagnosticStatus()
            )
        }

        if (filterResult.peakIsAtStart) {
            val msg = "Correlation peak is within ${PEAK_AT_START_GUARD_MS.toInt()} ms of recording start — " +
                      "this may be electronic bleed-through rather than a room reflection."
            warnings.add(msg)
            Log.w(TAG, "[$scanTs] $msg")
        }

        // --- Priority-7: Trim IR to actual reflection content --------------
        // Slice the normalised IR from the detected direct-path peak onwards.
        // This aligns Mel spectrogram frames to the room IR rather than to
        // silence/pre-chirp content.
        val peakIdx = filterResult.maxAbsIdx
        val validEnd = filterResult.validFullWindowLength
        val trimmedIr = filterResult.normalized.copyOfRange(peakIdx, validEnd)
        Log.d(TAG, "[$scanTs] IR trimmed: peakIdx=$peakIdx validEnd=$validEnd trimLen=${trimmedIr.size}")

        // --- Priority-8: RT60 on the full valid correlation range ----------
        // computeRT60 excludes the direct-path blast when pre-peak silence is present.
        val rt60Result = computeRT60(filterResult.normalized, filterResult.validFullWindowLength)
        logIrTailDiagnostics(scanTs, filterResult.normalized, filterResult.validFullWindowLength, peakIdx, rt60Result)

        val rt60Float = when (rt60Result) {
            is RT60Result.Reliable -> rt60Result.rt60
            else -> 0.0f
        }

        val rt60StatusText = buildRT60StatusText(rt60Result)
        val roomType = buildRoomType(rt60Result)

        if (rt60Result is RT60Result.Reliable && rt60Result.rt60Clipped) {
            val msg = "RT60 tail may be truncated by the recording window. " +
                      "The reverberation time could be longer than measured."
            warnings.add(msg)
            Log.w(TAG, "[$scanTs] $msg")
        }

        // --- Raw mic STFT spectrogram (visualisation only — skipped for game scans) ---
        val rawSpecFrames = 128
        val rawSpecBins   = 128
        val rawSpectrogram = if (includeVisualSpectrogram) {
            computeRawSpectrogram(recordedBuffer, rawSpecFrames, rawSpecBins)
        } else {
            FloatArray(0)
        }

        // --- Mel spectrogram on TRIMMED IR for ONNX input ------------------
        val melSpec = computeMelSpectrogram(trimmedIr)

        // --- ONNX inference (close native tensor & result immediately) -----
        val (dims, logits) = OnnxTensor.createTensor(
            ortEnv, FloatBuffer.wrap(melSpec), longArrayOf(1, 1, 128, 128)
        ).use { tensor ->
            ortSession.run(mapOf("mel_spectrogram" to tensor)).use { output ->
                @Suppress("UNCHECKED_CAST")
                val d = (output[0].value as Array<FloatArray>)[0]
                @Suppress("UNCHECKED_CAST")
                val l = (output[1].value as Array<FloatArray>)[0]
                d.copyOf() to l.copyOf()
            }
        }

        // Argmax + softmax
        var maxLogit = logits[0]
        var bestIdx  = 0
        for (i in 1 until logits.size) {
            if (logits[i] > maxLogit) { maxLogit = logits[i]; bestIdx = i }
        }
        var sumExp = 0.0
        for (v in logits) sumExp += exp(v.toDouble())
        val confidence = (exp(maxLogit.toDouble()) / sumExp).toFloat()

        // --- Priority-5: dimension plausibility check ----------------------
        val dimsPlausible = dims.size >= 3 &&
            dims[0] in MIN_DIM_M..MAX_DIM_M &&
            dims[1] in MIN_DIM_M..MAX_DIM_M &&
            dims[2] in MIN_DIM_M..MAX_DIM_M

        if (!dimsPlausible) {
            val msg = "ONNX dimension output is implausible " +
                      "(${dims.getOrElse(0){Float.NaN}}, ${dims.getOrElse(1){Float.NaN}}, " +
                      "${dims.getOrElse(2){Float.NaN}} m). ML estimate should not be trusted."
            warnings.add(msg)
            Log.w(TAG, "[$scanTs] $msg")
        }

        val maxMicLevel = maxAmp   // already computed above

        Log.i(TAG, "[$scanTs] Scan complete: RT60=$rt60Float dimsPlausible=$dimsPlausible " +
                   "material=${MATERIALS[bestIdx]} conf=${"%.2f".format(confidence)} warnings=${warnings.size}")

        RoomMetrics(
            width  = dims[0],
            length = dims[1],
            height = dims[2],
            volume = dims[0] * dims[1] * dims[2],
            material   = MATERIALS[bestIdx],
            confidence = confidence,
            maxMicLevel    = maxMicLevel,
            rt60           = rt60Float,
            rt60StatusText = rt60StatusText,
            roomType       = roomType,
            impulseResponse = trimmedIr,   // trimmed IR for visualisation
            melSpectrogram  = melSpec,
            rawSpectrogram  = rawSpectrogram,
            rawSpecFrames   = rawSpecFrames,
            rawSpecBins     = rawSpecBins,
            rt60Result      = rt60Result,
            dimsPlausible   = dimsPlausible,
            warnings        = warnings.toList(),
            micRmsAmplitude = rms,
            clippingPercent = clipPercentage,
            correlationPeakAmplitude = filterResult.maxAbsVal,
            irPeakSampleIndex = filterResult.maxAbsIdx,
            peakIsAtStart = filterResult.peakIsAtStart,
            diagnosticScan = isDiagnostic,
            aecAvailable = effectsLog.aecAvailable, aecWasEnabled = effectsLog.aecWasEnabled, aecDisabledByApp = effectsLog.aecDisabledByApp,
            agcAvailable = effectsLog.agcAvailable, agcWasEnabled = effectsLog.agcWasEnabled, agcDisabledByApp = effectsLog.agcDisabledByApp,
            nsAvailable = effectsLog.nsAvailable, nsWasEnabled = effectsLog.nsWasEnabled, nsDisabledByApp = effectsLog.nsDisabledByApp,
            irPeakAmplitude = filterResult.maxAbsVal,
            validWindowLengthSamples = filterResult.validFullWindowLength,
            onnxModelSizeBytes = onnxModelSizeBytes,
            scanId = scanTs,
            scanTimestampUtc = scanTimestampUtc,
            correlationPeakToSidelobeRmsRatio = filterResult.peakToSidelobeRmsRatio,
            audioCaptureConfiguration = captureConfiguration
        )
    }

    private fun buildScanAudioAttributes(): AudioAttributes {
        val attributesBuilder = AudioAttributes.Builder()
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .setUsage(AudioAttributes.USAGE_MEDIA)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            attributesBuilder.setAllowedCapturePolicy(AudioAttributes.ALLOW_CAPTURE_BY_NONE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S_V2) {
            // Prevent Samsung Dolby Atmos / Android Spatializer from phase-distorting 18-22 kHz chirps.
            attributesBuilder.setSpatializationBehavior(AudioAttributes.SPATIALIZATION_BEHAVIOR_NEVER)
        }
        return attributesBuilder.build()
    }

    private fun buildScanAudioFocusRequest(): AudioFocusRequest =
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
            .setAudioAttributes(buildScanAudioAttributes())
            .setWillPauseWhenDucked(false)
            .build()

    private fun inspectAudioEnvironment(
        audioManager: AudioManager?,
        scanTs: String,
        warnings: MutableList<String>
    ): Boolean {
        if (audioManager == null) return false
        val streamVolume = try {
            audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
        } catch (_: Exception) {
            -1
        }
        val streamMaxVolume = try {
            audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        } catch (_: Exception) {
            -1
        }
        val audioMode = try {
            audioManager.mode
        } catch (_: Exception) {
            AudioManager.MODE_NORMAL
        }
        Log.i(TAG, "[$scanTs] AudioManager state: mediaVol=$streamVolume/$streamMaxVolume mode=$audioMode")
        val muted = streamMaxVolume > 0 && streamVolume == 0
        if (muted) {
            val msg = "Device media volume is 0% — turn up media volume so the ultrasonic chirp can play."
            warnings.add(msg)
            Log.w(TAG, "[$scanTs] $msg")
        }
        if (audioMode != AudioManager.MODE_NORMAL) {
            val msg = "Device audio mode is $audioMode (expected MODE_NORMAL); ultrasonic capture may be degraded."
            warnings.add(msg)
            Log.w(TAG, "[$scanTs] $msg")
        }
        return muted
    }

    private fun findBuiltInAudioDevice(audioManager: AudioManager?, isOutput: Boolean): AudioDeviceInfo? {
        if (audioManager == null) return null
        val flags = if (isOutput) AudioManager.GET_DEVICES_OUTPUTS else AudioManager.GET_DEVICES_INPUTS
        val targetType = if (isOutput) AudioDeviceInfo.TYPE_BUILTIN_SPEAKER else AudioDeviceInfo.TYPE_BUILTIN_MIC
        return try {
            audioManager.getDevices(flags).firstOrNull { it.type == targetType }
        } catch (error: Exception) {
            Log.w(TAG, "Could not query built-in audio devices (isOutput=$isOutput): ${error.message}")
            null
        }
    }

    // -----------------------------------------------------------------------
    // AudioTrack initialisation with PCM_16BIT STATIC / STREAM & PCM_FLOAT fallback
    // -----------------------------------------------------------------------

    private data class PreparedChirpTrack(
        val track: AudioTrack,
        val encodingName: String,
        val bufferBytes: Int,
        val isStream: Boolean,
        val remainingPcm16: ShortArray?,
        val remainingOffset: Int
    )

    private fun prepareChirpTrack(
        chirp: FloatArray,
        audioManager: AudioManager? = null,
        forceStreamMode: Boolean = false
    ): PreparedChirpTrack {
        val attributes = buildScanAudioAttributes()
        val preferredSpeaker = findBuiltInAudioDevice(audioManager, isOutput = true)

        val attemptLogs = mutableListOf<String>()
        val candidates = if (forceStreamMode) {
            listOf(Triple(AudioFormat.ENCODING_PCM_16BIT, "PCM_16BIT", AudioTrack.MODE_STREAM))
        } else {
            listOf(
                Triple(AudioFormat.ENCODING_PCM_16BIT, "PCM_16BIT", AudioTrack.MODE_STATIC),
                Triple(AudioFormat.ENCODING_PCM_16BIT, "PCM_16BIT", AudioTrack.MODE_STREAM),
                Triple(AudioFormat.ENCODING_PCM_FLOAT, "PCM_FLOAT", AudioTrack.MODE_STATIC)
            )
        }

        for ((encoding, encodingName, mode) in candidates) {
            val bytesPerSample = if (encoding == AudioFormat.ENCODING_PCM_FLOAT) 4 else 2
            val minBuf = AudioTrack.getMinBufferSize(
                SAMPLE_RATE, AudioFormat.CHANNEL_OUT_MONO, encoding
            )
            if (minBuf <= 0) {
                attemptLogs.add("$encodingName/$mode: minBuf=$minBuf")
                continue
            }
            val rawBufBytes = max(chirp.size * bytesPerSample, minBuf)
            val bufferBytes = ((rawBufBytes + bytesPerSample - 1) / bytesPerSample) * bytesPerSample

            var candidateTrack: AudioTrack? = null
            try {
                candidateTrack = AudioTrack.Builder()
                    .setAudioAttributes(attributes)
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(encoding)
                            .setSampleRate(SAMPLE_RATE)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(bufferBytes)
                    .setTransferMode(mode)
                    .build()

                if (candidateTrack.state != AudioTrack.STATE_INITIALIZED) {
                    attemptLogs.add("$encodingName/$mode: state=${candidateTrack.state} buf=$bufferBytes")
                    candidateTrack.release()
                    continue
                }

                if (preferredSpeaker != null) {
                    val routed = candidateTrack.setPreferredDevice(preferredSpeaker)
                    Log.i(TAG, "AudioTrack preferred speaker set=$routed (id=${preferredSpeaker.id})")
                }

                if (mode == AudioTrack.MODE_STATIC) {
                    val sampleCount = bufferBytes / bytesPerSample
                    val written = if (encoding == AudioFormat.ENCODING_PCM_FLOAT) {
                        val padded = if (sampleCount > chirp.size) chirp.copyOf(sampleCount) else chirp
                        candidateTrack.write(padded, 0, padded.size, AudioTrack.WRITE_BLOCKING)
                    } else {
                        val padded = floatToPcm16(chirp, sampleCount)
                        candidateTrack.write(padded, 0, padded.size, AudioTrack.WRITE_BLOCKING)
                    }
                    if (written != sampleCount) {
                        attemptLogs.add("$encodingName/$mode: write=$written/$sampleCount")
                        candidateTrack.release()
                        continue
                    }
                    Log.i(TAG, "AudioTrack initialised ($encodingName, MODE_STATIC, buf=$bufferBytes)")
                    candidateTrack.setVolume(AudioTrack.getMaxVolume())
                    return PreparedChirpTrack(candidateTrack, encodingName, bufferBytes, false, null, 0)
                } else {
                    // Append trailing silence so AudioFlinger flushes the entire chirp cleanly.
                    val pcm16 = floatToPcm16(chirp, chirp.size + STREAM_TRAILING_SILENCE_SAMPLES)
                    val preWritten = candidateTrack.write(pcm16, 0, pcm16.size, AudioTrack.WRITE_NON_BLOCKING)
                    if (preWritten < 0) {
                        attemptLogs.add("$encodingName/$mode: preWrite=$preWritten")
                        candidateTrack.release()
                        continue
                    }
                    Log.i(
                        TAG,
                        "AudioTrack initialised ($encodingName, MODE_STREAM, buf=$bufferBytes, " +
                            "preWritten=$preWritten/${pcm16.size} incl. ${STREAM_TRAILING_SILENCE_SAMPLES} silence samples)"
                    )
                    candidateTrack.setVolume(AudioTrack.getMaxVolume())
                    return PreparedChirpTrack(candidateTrack, encodingName, bufferBytes, true, pcm16, preWritten)
                }
            } catch (error: RuntimeException) {
                attemptLogs.add("$encodingName/$mode: ${error.javaClass.simpleName}(${error.message})")
                try {
                    candidateTrack?.release()
                } catch (_: Exception) {
                }
            }
        }

        throw IllegalStateException(
            "AudioTrack hardware failed to initialise (${attemptLogs.joinToString("; ")})"
        )
    }

    private fun playPreparedTrack(prepared: PreparedChirpTrack) {
        prepared.track.play()
        val pcm16 = prepared.remainingPcm16
        if (prepared.isStream && pcm16 != null && prepared.remainingOffset < pcm16.size) {
            val remaining = pcm16.size - prepared.remainingOffset
            val written = prepared.track.write(
                pcm16, prepared.remainingOffset, remaining, AudioTrack.WRITE_BLOCKING
            )
            if (written < 0) {
                throw IllegalStateException("AudioTrack stream write failed with code $written")
            }
        }
    }

    private data class CaptureSweepResult(
        val recordedBuffer: FloatArray,
        val maxAmp: Float,
        val rms: Float,
        val clipPercentage: Float,
        val captureConfiguration: AudioCaptureConfiguration,
        val effectsLog: EffectsLog,
        val sourceName: String,
        val isStream: Boolean = false,
        val playbackHeadFrames: Int = 0,
        val ultrasonicPeak: Float = 0f,
        val filterResult: MatchedFilterResult? = null
    )

    private fun buildPreferredAudioSources(audioManager: AudioManager?): List<Int> {
        val supportsUnprocessed =
            audioManager?.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"
        // VOICE_RECOGNITION is Android CDD's flat-response, normal-gain path with AEC/NS/AGC off
        // (essential on Samsung S24 Ultra where MIC applies ultrasonic roll-off/NS and UNPROCESSED
        // can have -24 dB raw gain). Fall back to UNPROCESSED and MIC if chirp SNR is weak.
        return if (supportsUnprocessed) {
            listOf(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                MediaRecorder.AudioSource.UNPROCESSED,
                MediaRecorder.AudioSource.MIC
            )
        } else {
            listOf(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                MediaRecorder.AudioSource.MIC
            )
        }
    }

    private fun sourceLabel(audioSource: Int): String = when (audioSource) {
        MediaRecorder.AudioSource.VOICE_RECOGNITION -> "VOICE_RECOGNITION"
        MediaRecorder.AudioSource.UNPROCESSED -> "UNPROCESSED"
        else -> "MIC"
    }

    private fun captureSweepWithFallback(
        chirp: FloatArray,
        totalRecordSamples: Int,
        scanTs: String,
        audioManager: AudioManager?
    ): CaptureSweepResult {
        val sources = buildPreferredAudioSources(audioManager)
        var lastError: Exception? = null
        var bestResult: CaptureSweepResult? = null
        var bestScore = -1f

        for ((idx, source) in sources.withIndex()) {
            if (idx > 0) {
                try {
                    Thread.sleep(SOURCE_SWITCH_SETTLE_MS)
                } catch (_: InterruptedException) {
                }
            }
            try {
                var rawResult = captureSweepWithSource(
                    chirp, totalRecordSamples, source, scanTs, audioManager, forceStreamMode = false
                )
                // If a MODE_STATIC AudioTrack silently failed to advance playback frames, retry in MODE_STREAM.
                if (!rawResult.isStream && rawResult.playbackHeadFrames == 0) {
                    Log.w(
                        TAG,
                        "[$scanTs] AudioTrack MODE_STATIC playbackHeadPosition=0 on ${rawResult.sourceName}; " +
                            "retrying with MODE_STREAM after ${SOURCE_SWITCH_SETTLE_MS} ms"
                    )
                    try {
                        Thread.sleep(SOURCE_SWITCH_SETTLE_MS)
                    } catch (_: InterruptedException) {
                    }
                    rawResult = captureSweepWithSource(
                        chirp, totalRecordSamples, source, scanTs, audioManager, forceStreamMode = true
                    )
                }

                val filteredBuf = bandPassUltrasonic(rawResult.recordedBuffer)
                var ultrasonicPeak = 0f
                for (sample in filteredBuf) {
                    val absVal = abs(sample)
                    if (absVal > ultrasonicPeak) ultrasonicPeak = absVal
                }
                val filter = matchedFilter(filteredBuf, chirp)
                val evaluated = rawResult.copy(ultrasonicPeak = ultrasonicPeak, filterResult = filter)
                val snr = filter.peakToSidelobeRmsRatio ?: 0f
                val score = if (rawResult.maxAmp < MIN_MIC_THRESHOLD || ultrasonicPeak < MIN_ULTRASONIC_PEAK) {
                    0f
                } else {
                    val reflectionFactor = if (filter.peakIsAtStart) 0.35f else 1.0f
                    snr * reflectionFactor + min(filter.maxAbsVal, 5f)
                }

                if (score > bestScore) {
                    bestScore = score
                    bestResult = evaluated
                }

                val cleanChirpCaptured =
                    rawResult.maxAmp >= MIN_MIC_THRESHOLD &&
                    ultrasonicPeak >= MIN_ULTRASONIC_PEAK &&
                    filter.maxAbsVal >= CLEAN_CAPTURE_CORRELATION_PEAK &&
                    !filter.peakIsAtStart &&
                    snr >= CLEAN_CAPTURE_SNR

                if (cleanChirpCaptured || idx == sources.lastIndex) {
                    return bestResult ?: evaluated
                }
                Log.w(
                    TAG,
                    "[$scanTs] AudioSource ${rawResult.sourceName} weak chirp capture " +
                        "(maxAmp=${"%.4f".format(Locale.US, rawResult.maxAmp)}, " +
                        "ultrasonicPeak=${"%.5f".format(Locale.US, ultrasonicPeak)}, " +
                        "corr=${"%.4f".format(Locale.US, filter.maxAbsVal)}, " +
                        "snr=${"%.2f".format(Locale.US, snr)}, peakAtStart=${filter.peakIsAtStart}); " +
                        "trying ${sourceLabel(sources[idx + 1])}"
                )
            } catch (error: Exception) {
                lastError = error
                Log.w(
                    TAG,
                    "[$scanTs] AudioSource ${sourceLabel(source)} failed: ${error.message}"
                )
                if (idx == sources.lastIndex && bestResult == null) {
                    throw error
                }
            }
        }
        return bestResult ?: throw (lastError ?: IllegalStateException("Microphone hardware failed to initialise"))
    }

    private fun captureSweepWithSource(
        chirp: FloatArray,
        totalRecordSamples: Int,
        audioSource: Int,
        scanTs: String,
        audioManager: AudioManager?,
        forceStreamMode: Boolean = false
    ): CaptureSweepResult {
        val srcName = sourceLabel(audioSource)
        val preparedTrack = prepareChirpTrack(chirp, audioManager, forceStreamMode)
        val track = preparedTrack.track
        var recorder: AudioRecord? = null
        try {
            val minBuf = AudioRecord.getMinBufferSize(
                SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT
            )
            if (minBuf <= 0) {
                throw IllegalStateException(
                    "AudioRecord configuration not supported on this device (minBuf=$minBuf)"
                )
            }

            val recBufBytes = max(minBuf * 2, totalRecordSamples * 2)
            val activeRecorder = AudioRecord(
                audioSource,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                recBufBytes
            )
            recorder = activeRecorder
            if (activeRecorder.state != AudioRecord.STATE_INITIALIZED) {
                throw IllegalStateException("Microphone hardware failed to initialise ($srcName)")
            }

            val preferredMic = findBuiltInAudioDevice(audioManager, isOutput = false)
            if (preferredMic != null) {
                val routed = activeRecorder.setPreferredDevice(preferredMic)
                Log.i(TAG, "[$scanTs] AudioRecord preferred mic set=$routed (id=${preferredMic.id})")
            }

            val captureConfiguration = AudioCaptureConfiguration(
                actualInputSampleRateHz = activeRecorder.sampleRate,
                actualInputChannelCount = activeRecorder.channelCount,
                audioSource = srcName,
                minimumInputBufferBytes = minBuf,
                allocatedInputBufferBytes = recBufBytes,
                actualOutputSampleRateHz = track.sampleRate,
                outputChannelCount = track.channelCount,
                outputEncoding = preparedTrack.encodingName,
                allocatedOutputBufferBytes = preparedTrack.bufferBytes
            )

            val effectsLog = disableHarmfulAudioEffects(activeRecorder.audioSessionId)
            Log.i(TAG, "[$scanTs] source=$srcName Audio effects: $effectsLog")

            val shortBuffer = ShortArray(totalRecordSamples)
            activeRecorder.startRecording()
            // Drain ~60 ms pre-roll so OEM mics (e.g. Samsung S24 Ultra) finish startup mute/ramp before chirp plays.
            val preRollSamples = max(minBuf / 2, (SAMPLE_RATE * 0.06f).toInt())
            drainPreRoll(activeRecorder, preRollSamples)
            playPreparedTrack(preparedTrack)
            Log.d(TAG, "[$scanTs] track.play() fired ($srcName, ${preparedTrack.encodingName}, isStream=${preparedTrack.isStream})")

            var readTotal = 0
            var firstReadAttempts = 0
            while (readTotal < totalRecordSamples) {
                val read = activeRecorder.read(
                    shortBuffer, readTotal, totalRecordSamples - readTotal,
                    AudioRecord.READ_BLOCKING
                )
                when {
                    read > 0 -> readTotal += read
                    read == AudioRecord.ERROR_INVALID_OPERATION && readTotal == 0 && firstReadAttempts < 3 -> {
                        firstReadAttempts++
                        Log.w(TAG, "[$scanTs] First read returned ERROR_INVALID_OPERATION, retry $firstReadAttempts/3")
                        Thread.sleep(5)
                    }
                    read == AudioRecord.ERROR_DEAD_OBJECT ->
                        throw IllegalStateException("AudioRecord dead object — hardware disconnected")
                    else -> throw IllegalStateException("AudioRecord.read failed with code $read")
                }
            }

            val headFrames = try {
                track.playbackHeadPosition
            } catch (_: Exception) {
                -1
            }
            val playState = try {
                track.playState
            } catch (_: Exception) {
                -1
            }

            val recordedBuffer = FloatArray(totalRecordSamples)
            var maxAmp = 0f
            var sumSquares = 0.0
            var clipCount = 0
            for (i in 0 until totalRecordSamples) {
                val sample = shortBuffer[i] / 32768.0f
                recordedBuffer[i] = sample
                val absVal = abs(sample)
                if (absVal > maxAmp) maxAmp = absVal
                if (absVal >= 0.999f) clipCount++
                sumSquares += sample.toDouble() * sample.toDouble()
            }
            val rms = sqrt(sumSquares / totalRecordSamples).toFloat()
            val clipPercentage = (clipCount.toFloat() / totalRecordSamples) * 100f

            Log.i(
                TAG,
                "[$scanTs] Sweep captured: source=$srcName encoding=${preparedTrack.encodingName} " +
                    "isStream=${preparedTrack.isStream} playbackHead=$headFrames playState=$playState " +
                    "maxAmp=${"%.4f".format(Locale.US, maxAmp)}"
            )

            return CaptureSweepResult(
                recordedBuffer, maxAmp, rms, clipPercentage, captureConfiguration, effectsLog, srcName,
                isStream = preparedTrack.isStream,
                playbackHeadFrames = headFrames
            )
        } finally {
            try {
                recorder?.let {
                    try {
                        if (it.recordingState == AudioRecord.RECORDSTATE_RECORDING) it.stop()
                    } catch (error: Exception) {
                        Log.w(TAG, "Could not stop AudioRecord cleanly", error)
                    }
                    try {
                        it.release()
                    } catch (error: Exception) {
                        Log.w(TAG, "Could not release AudioRecord cleanly", error)
                    }
                }
            } finally {
                try {
                    if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                        track.stop()
                        track.flush()
                    }
                } catch (error: Exception) {
                    Log.w(TAG, "Could not stop/flush AudioTrack cleanly", error)
                }
                try {
                    track.release()
                } catch (error: Exception) {
                    Log.w(TAG, "Could not release AudioTrack cleanly", error)
                }
            }
            Log.d(TAG, "[$scanTs] Audio hardware released ($srcName)")
        }
    }

    private fun floatToPcm16(samples: FloatArray, targetSize: Int): ShortArray {
        val out = ShortArray(targetSize)
        val count = min(samples.size, targetSize)
        for (i in 0 until count) {
            out[i] = (samples[i].coerceIn(-1f, 1f) * 32767f).roundToInt().toShort()
        }
        return out
    }

    // -----------------------------------------------------------------------
    // Priority-3: Disable audio effects that corrupt the echo recording
    // -----------------------------------------------------------------------

    private data class EffectsLog(
        val aecAvailable: Boolean = false, val aecWasEnabled: Boolean = false, val aecDisabledByApp: Boolean = false,
        val agcAvailable: Boolean = false, val agcWasEnabled: Boolean = false, val agcDisabledByApp: Boolean = false,
        val nsAvailable: Boolean = false, val nsWasEnabled: Boolean = false, val nsDisabledByApp: Boolean = false
    )

    private fun EffectsLog.toDiagnosticStatus() = AudioEffectsStatus(
        aecAvailable, aecWasEnabled, aecDisabledByApp,
        agcAvailable, agcWasEnabled, agcDisabledByApp,
        nsAvailable, nsWasEnabled, nsDisabledByApp
    )

    private fun disableHarmfulAudioEffects(sessionId: Int): EffectsLog {
        // AEC (Acoustic Echo Canceller) — subtracts the speaker from the mic,
        // which is exactly the signal we need.  Must be disabled.
        val aecAvail  = AcousticEchoCanceler.isAvailable()
        var aecWasOn  = false
        var aecDisabled = false
        if (aecAvail) {
            try {
                val aec = AcousticEchoCanceler.create(sessionId)
                if (aec != null) {
                    aecWasOn = aec.enabled
                    if (aecWasOn) { aec.enabled = false; aecDisabled = true }
                    aec.release()
                }
            } catch (e: Exception) {
                Log.w(TAG, "Could not inspect/disable AEC: ${e.message}")
            }
        }

        // AGC (Automatic Gain Control) — dynamically adjusts mic gain,
        // corrupting the amplitude envelope needed for RT60.  Must be disabled.
        val agcAvail  = AutomaticGainControl.isAvailable()
        var agcWasOn  = false
        var agcDisabled = false
        if (agcAvail) {
            try {
                val agc = AutomaticGainControl.create(sessionId)
                if (agc != null) {
                    agcWasOn = agc.enabled
                    if (agcWasOn) { agc.enabled = false; agcDisabled = true }
                    agc.release()
                }
            } catch (e: Exception) {
                Log.w(TAG, "Could not inspect/disable AGC: ${e.message}")
            }
        }

        // NS (Noise Suppressor) — attenuates low-energy tails, destroying the
        // decay curve.  Must be disabled.
        val nsAvail   = NoiseSuppressor.isAvailable()
        var nsWasOn   = false
        var nsDisabled = false
        if (nsAvail) {
            try {
                val ns = NoiseSuppressor.create(sessionId)
                if (ns != null) {
                    nsWasOn = ns.enabled
                    if (nsWasOn) { ns.enabled = false; nsDisabled = true }
                    ns.release()
                }
            } catch (e: Exception) {
                Log.w(TAG, "Could not inspect/disable NS: ${e.message}")
            }
        }

        return EffectsLog(
            aecAvailable = aecAvail, aecWasEnabled = aecWasOn, aecDisabledByApp = aecDisabled,
            agcAvailable = agcAvail, agcWasEnabled = agcWasOn, agcDisabledByApp = agcDisabled,
            nsAvailable  = nsAvail,  nsWasEnabled  = nsWasOn,  nsDisabledByApp  = nsDisabled
        )
    }

    // -----------------------------------------------------------------------
    // Priority-1: Pre-roll drain — confirm recorder is live before playback
    // -----------------------------------------------------------------------

    private fun drainPreRoll(recorder: AudioRecord, targetSamples: Int) {
        if (targetSamples <= 0) return
        val chunk = ShortArray(min(targetSamples, 1024))
        var drained = 0
        var attempts = 0
        try {
            while (drained < targetSamples && attempts < 12) {
                val read = recorder.read(chunk, 0, min(chunk.size, targetSamples - drained), AudioRecord.READ_BLOCKING)
                if (read > 0) {
                    drained += read
                } else {
                    attempts++
                    Thread.sleep(3)
                }
            }
        } catch (e: Exception) {
            Log.d(TAG, "Pre-roll drain exception (non-fatal): ${e.message}")
        }
    }

    /**
     * Zero-phase FFT band-pass filter retaining [16.5 kHz .. 23.2 kHz] around the 18-22 kHz chirp.
     * Rejects low-frequency room/HVAC/handling noise that otherwise masks weak ultrasonic echoes on phones.
     */
    internal fun bandPassUltrasonic(
        signal: FloatArray,
        fLowHz: Float = 16500f,
        fHighHz: Float = 23200f
    ): FloatArray = Companion.bandPassUltrasonic(signal, fLowHz, fHighHz)

    // -----------------------------------------------------------------------
    // Priority-6: Matched filter
    // -----------------------------------------------------------------------

    internal fun matchedFilter(echo: FloatArray, ref: FloatArray): MatchedFilterResult =
        Companion.matchedFilter(echo, ref)

    // -----------------------------------------------------------------------
    // Priority-8: RT60 — Schroeder backward-integral T20 method
    // -----------------------------------------------------------------------

    internal fun computeRT60(rir: FloatArray, validLen: Int): RT60Result =
        Companion.computeRT60(rir, validLen)

    // -----------------------------------------------------------------------
    // Status / room-type text builders
    // -----------------------------------------------------------------------

    private fun buildRT60StatusText(rt60Result: RT60Result): String = when (rt60Result) {
        is RT60Result.Reliable ->
            if (rt60Result.rt60Clipped)
                String.format(Locale.US, "%.2f s (may be truncated)", rt60Result.rt60)
            else
                String.format(Locale.US, "%.2f s", rt60Result.rt60)
        is RT60Result.InsufficientDecayRange ->
            String.format(Locale.US, "Unreliable (Max Decay: -%.1f dB)", rt60Result.maxDecayDb)
        is RT60Result.RecordingTooShort ->
            String.format(Locale.US, "Unreliable (Tail < 100ms: %.0fms)", rt60Result.tailMs)
        is RT60Result.InvalidSignal ->
            "Unreliable (Invalid / Silent Signal)"
    }

    private fun buildRoomType(rt60Result: RT60Result): String = when (rt60Result) {
        is RT60Result.Reliable -> when {
            rt60Result.rt60 < 0.35f           -> "Small Damped Room (Office / Closet)"
            rt60Result.rt60 in 0.35f..0.75f   -> "Medium Standard Room (Bedroom)"
            rt60Result.rt60 in 0.75f..1.2f    -> "Large Echoey Space (Hallway / Tile)"
            else                               -> "Vast Acoustic Environment (Hall / Cave)"
        }
        else -> "Uncertain Environment (Scan Rejected)"
    }

    // -----------------------------------------------------------------------
    // Raw STFT spectrogram (visualisation — unchanged logic)
    // -----------------------------------------------------------------------

    private fun computeRawSpectrogram(signal: FloatArray, nFrames: Int, nBins: Int): FloatArray {
        val rawFftSize = 1024
        val maxStart = signal.size - rawFftSize
        val spec2D = Array(nBins) { FloatArray(nFrames) }
        val window = FloatArray(rawFftSize) {
            0.5f * (1.0f - cos(2.0f * Math.PI.toFloat() * it / rawFftSize))
        }
        val windowSum = window.sum()
        val fft1D = FloatFFT_1D(rawFftSize.toLong())

        for (f in 0 until nFrames) {
            val start = if (nFrames <= 1) 0
                        else ((f.toDouble() / (nFrames - 1)) * maxStart).toInt()
            val fftBuffer = FloatArray(rawFftSize * 2)
            for (n in 0 until rawFftSize) {
                fftBuffer[2 * n]     = signal[start + n] * window[n]
                fftBuffer[2 * n + 1] = 0f
            }
            fft1D.complexForward(fftBuffer)
            for (k in 0 until nBins) {
                val binIndex = k * 4
                val re = fftBuffer[2 * binIndex]
                val im = fftBuffer[2 * binIndex + 1]
                val power = (re * re + im * im) / (windowSum * windowSum)
                val db = 10f * log10(power + 1e-12f)
                spec2D[k][f] = db.coerceIn(-80f, 0f)
            }
        }

        val outTensor = FloatArray(nBins * nFrames)
        var p = 0
        for (k in 0 until nBins) for (f in 0 until nFrames) outTensor[p++] = spec2D[k][f]
        return outTensor
    }

    // -----------------------------------------------------------------------
    // Mel spectrogram (unchanged algorithm, now receives trimmed IR)
    // -----------------------------------------------------------------------

    internal fun computeMelSpectrogram(signal: FloatArray): FloatArray =
        Companion.computeMelSpectrogram(signal)

    // -----------------------------------------------------------------------
    // Priority-9: Diagnostic file writer
    // -----------------------------------------------------------------------

    private fun writeDiagnosticFiles(
        ts: String, recordedBuffer: FloatArray, chirp: FloatArray, rir: FloatArray,
        maxAmp: Float, rms: Float, clipPercentage: Float,
        filterResult: MatchedFilterResult, rt60Result: RT60Result,
        rt60StatusText: String, effectsLog: EffectsLog, durationSec: Float
    ) {
        try {
            File(context.cacheDir, "diag_${ts}_correlation.csv").printWriter().use { out ->
                out.println("time_sec,amplitude")
                for (i in rir.indices) out.println("${i.toFloat() / SAMPLE_RATE},${rir[i]}")
            }

            val corrMaxIdx  = filterResult.maxAbsIdx
            val corrMaxVal  = filterResult.maxAbsVal
            val corrPeakTimeMs   = corrMaxIdx.toFloat() / SAMPLE_RATE * 1000f
            val postPeakSamples  = filterResult.validFullWindowLength - corrMaxIdx
            val postPeakTimeMs   = max(0, postPeakSamples).toFloat() / SAMPLE_RATE * 1000f

            val json = JSONObject().apply {
                put("scan_id",                ts)
                put("sample_rate",            SAMPLE_RATE)
                put("recording_duration_sec", durationSec)
                put("chirp_duration_sec",     CHIRP_DURATION_S)
                put("mic_metrics", JSONObject().apply {
                    put("peak_amplitude",    maxAmp)
                    put("rms_amplitude",     rms)
                    put("clipping_percentage", clipPercentage)
                })
                put("correlation_metrics", JSONObject().apply {
                    put("peak_index",             corrMaxIdx)
                    put("peak_time_ms",           corrPeakTimeMs)
                    put("peak_amplitude",         corrMaxVal)
                    put("peak_is_at_start",       filterResult.peakIsAtStart)
                    put("available_tail_samples", postPeakSamples)
                    put("available_tail_ms",      postPeakTimeMs)
                })
                put("audio_effects", JSONObject().apply {
                    put("aec_available",        effectsLog.aecAvailable)
                    put("aec_was_enabled",      effectsLog.aecWasEnabled)
                    put("aec_disabled_by_app",  effectsLog.aecDisabledByApp)
                    put("agc_available",        effectsLog.agcAvailable)
                    put("agc_was_enabled",      effectsLog.agcWasEnabled)
                    put("agc_disabled_by_app",  effectsLog.agcDisabledByApp)
                    put("ns_available",         effectsLog.nsAvailable)
                    put("ns_was_enabled",       effectsLog.nsWasEnabled)
                    put("ns_disabled_by_app",   effectsLog.nsDisabledByApp)
                })
                put("rt60_diagnostics", JSONObject().apply {
                    put("is_reliable",             rt60Result is RT60Result.Reliable)
                    put("rt60_clipped",            (rt60Result as? RT60Result.Reliable)?.rt60Clipped ?: false)
                    put("peak_index",              rt60Result.peakIndex)
                    put("tail_duration_ms",        rt60Result.tailMs)
                    put("has_minus_5db_crossing",  rt60Result.has5dB)
                    put("has_minus_25db_crossing", rt60Result.has25dB)
                    put("available_decay_range_db",rt60Result.maxDecayDb)
                    put("status_description",      rt60StatusText)
                })
            }
            File(context.cacheDir, "diag_${ts}_meta.json").writeText(json.toString(2))
            Log.i(TAG, "Diagnostic files written for scan $ts")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to write diagnostic files: ${e.message}", e)
        }
    }

    // -----------------------------------------------------------------------
    // Priority-9: Lightweight scan summary (written after every scan)
    // -----------------------------------------------------------------------

    private fun writeScanSummary(
        ts: String, isDiagnostic: Boolean, durationSec: Float,
        maxAmp: Float, rms: Float, clipPercentage: Float,
        filterResult: MatchedFilterResult, rt60Result: RT60Result,
        rt60StatusText: String, dimsPlausible: Boolean, warnings: List<String>
    ) {
        try {
            val json = JSONObject().apply {
                put("scan_id",             ts)
                put("is_diagnostic",       isDiagnostic)
                put("duration_sec",        durationSec)
                put("mic_peak",            maxAmp)
                put("mic_rms",             rms)
                put("clip_percent",        clipPercentage)
                put("ir_peak_sample",      filterResult.maxAbsIdx)
                put("ir_peak_ms",          filterResult.maxAbsIdx.toFloat() / SAMPLE_RATE * 1000f)
                put("peak_is_at_start",    filterResult.peakIsAtStart)
                put("rt60_status",         rt60StatusText)
                put("rt60_reliable",       rt60Result is RT60Result.Reliable)
                put("rt60_clipped",        (rt60Result as? RT60Result.Reliable)?.rt60Clipped ?: false)
                put("dims_plausible",      dimsPlausible)
                put("warnings", JSONArray().also { arr ->
                    warnings.forEach { arr.put(it) }
                })
            }
            File(context.cacheDir, "scan_${ts}_summary.json").writeText(json.toString(2))
        } catch (e: Exception) {
            Log.w(TAG, "Failed to write scan summary: ${e.message}")
        }
    }
}
