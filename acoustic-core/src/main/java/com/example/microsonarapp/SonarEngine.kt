package com.example.microsonarapp

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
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
    }

    // Provided for the unused `hopLength` field that was present in the
    // original constants block — preserved so nothing outside breaks.
    @Suppress("unused")
    private val hopLength = 512

    private val ortEnv = OrtEnvironment.getEnvironment()
    private val ortSession: OrtSession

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
        ortSession = ortEnv.createSession(modelBytes)
        Log.i(TAG, "ONNX session initialised (model ${modelBytes.size} bytes)")
    }

    // -----------------------------------------------------------------------
    // Chirp generation
    // -----------------------------------------------------------------------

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

    // -----------------------------------------------------------------------
    // Main sweep entry point
    // -----------------------------------------------------------------------

    suspend fun runSweep(
        isDiagnostic: Boolean = false,
        scanId: String = createScanId(),
        scanTimestampUtc: String = createTimestampUtc()
    ): RoomMetrics =
        withContext(Dispatchers.Default) {

        val scanTs = scanId
        val durationSec = if (isDiagnostic) 1.5f else 0.6f
        val chirp = generateLogChirp()
        val totalRecordSamples = (durationSec * SAMPLE_RATE).toInt()
        val recordedBuffer = FloatArray(totalRecordSamples)
        val warnings = mutableListOf<String>()

        Log.i(TAG, "[$scanTs] runSweep isDiagnostic=$isDiagnostic duration=${durationSec}s")

        var maxAmp = 0f
        var rms = 0f
        var clipPercentage = 0f

        // --- Build AudioTrack (write chirp while recorder initialises) ------
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                    .setSampleRate(SAMPLE_RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setBufferSizeInBytes(chirp.size * 4)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build()

        var recorder: AudioRecord? = null
        var captureConfiguration: AudioCaptureConfiguration? = null
        var effectsLog = EffectsLog()
        try {
            if (track.state != AudioTrack.STATE_INITIALIZED) {
                throw IllegalStateException("AudioTrack hardware failed to initialise")
            }
            captureConfiguration = AudioCaptureConfiguration(
                actualOutputSampleRateHz = track.sampleRate,
                outputChannelCount = track.channelCount,
                allocatedOutputBufferBytes = chirp.size * 4
            )
            val written = track.write(chirp, 0, chirp.size, AudioTrack.WRITE_BLOCKING)
            if (written != chirp.size) {
                throw IllegalStateException("AudioTrack write failed with code $written")
            }

            // --- Build AudioRecord ------------------------------------------
            val minBuf = AudioRecord.getMinBufferSize(
                SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT
            )
            if (minBuf <= 0) {
                throw IllegalStateException(
                    "AudioRecord configuration not supported on this device (minBuf=$minBuf)"
                )
            }

            // Buffer must hold at least the full recording; use at least 2× minBuf
            val recBufBytes = max(minBuf * 2, totalRecordSamples * 2 /* shorts */)
            val activeRecorder = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                recBufBytes
            )
            recorder = activeRecorder
            if (activeRecorder.state != AudioRecord.STATE_INITIALIZED) {
                throw IllegalStateException("Microphone hardware failed to initialise")
            }
            captureConfiguration = captureConfiguration?.copy(
                actualInputSampleRateHz = activeRecorder.sampleRate,
                actualInputChannelCount = activeRecorder.channelCount,
                minimumInputBufferBytes = minBuf,
                allocatedInputBufferBytes = recBufBytes
            ) ?: AudioCaptureConfiguration(
                actualInputSampleRateHz = activeRecorder.sampleRate,
                actualInputChannelCount = activeRecorder.channelCount,
                minimumInputBufferBytes = minBuf,
                allocatedInputBufferBytes = recBufBytes,
                actualOutputSampleRateHz = track.sampleRate,
                outputChannelCount = track.channelCount,
                allocatedOutputBufferBytes = chirp.size * 4
            )

            // --- Inspect and DISABLE audio effects that corrupt echo data ---
            val sessionId = activeRecorder.audioSessionId
            effectsLog = disableHarmfulAudioEffects(sessionId)
            Log.i(TAG, "[$scanTs] Audio effects: $effectsLog")

            // Start the recorder before playback, then drain a pre-roll buffer.
            val shortBuffer = ShortArray(totalRecordSamples)
            activeRecorder.startRecording()
            val preRollBuf = ShortArray(minBuf / 2)
            drainPreRoll(activeRecorder, preRollBuf)
            track.play()
            Log.d(TAG, "[$scanTs] track.play() fired after recorder pre-roll")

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
            rms = sqrt(sumSquares / totalRecordSamples).toFloat()
            clipPercentage = (clipCount.toFloat() / totalRecordSamples) * 100f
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
                    track.release()
                } catch (error: Exception) {
                    Log.w(TAG, "Could not release AudioTrack cleanly", error)
                }
            }
            Log.d(TAG, "[$scanTs] Audio hardware released")
        }

        Log.i(TAG, "[$scanTs] Mic peak=${"%.4f".format(maxAmp)} rms=${"%.4f".format(rms)} clip=${"%.2f".format(clipPercentage)}%")

        // --- Priority-4: early exit on silent recording --------------------
        if (maxAmp < MIN_MIC_THRESHOLD) {
            throw ScanFailureException(
                "Microphone signal is silent (peak=${"%.4f".format(maxAmp)} < threshold $MIN_MIC_THRESHOLD). " +
                "Check microphone permission, volume, and that the device speaker is not blocked.",
                failureReason = "SILENT_MIC",
                signalQuality = PartialSignalQuality(maxAmp, rms, clipPercentage, warnings = warnings.toList()),
                audioCaptureConfiguration = captureConfiguration,
                audioEffectsStatus = effectsLog.toDiagnosticStatus()
            )
        }

        if (clipPercentage > CLIP_WARNING_PERCENT) {
            val msg = "Signal clipping detected: ${"%.1f".format(clipPercentage)}% of samples are at full scale. " +
                      "Move the device further from reflective surfaces or lower media volume."
            warnings.add(msg)
            Log.w(TAG, "[$scanTs] $msg")
        }

        // --- Priority-6: Matched filter ------------------------------------
        val filterResult = matchedFilter(recordedBuffer, chirp)

        if (filterResult.maxAbsVal < 1e-6f) {
            throw ScanFailureException(
                "Matched filter produced no detectable peak. " +
                "The microphone may not have captured the chirp reflection.",
                failureReason = "NO_REFLECTION",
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
        // computeRT60 re-finds its own peak so it is unaffected by trimming.
        val rt60Result = computeRT60(filterResult.normalized, filterResult.validFullWindowLength)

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

        // --- Raw mic STFT spectrogram (visualisation only) -----------------
        val rawSpecFrames = 128
        val rawSpecBins   = 128
        val rawSpectrogram = computeRawSpectrogram(recordedBuffer, rawSpecFrames, rawSpecBins)

        // --- Mel spectrogram on TRIMMED IR for ONNX input ------------------
        val melSpec = computeMelSpectrogram(trimmedIr)

        // --- ONNX inference ------------------------------------------------
        val tensor = OnnxTensor.createTensor(
            ortEnv, FloatBuffer.wrap(melSpec), longArrayOf(1, 1, 128, 128)
        )
        val output  = ortSession.run(mapOf("mel_spectrogram" to tensor))
        val dims    = (output[0].value as Array<FloatArray>)[0]
        val logits  = (output[1].value as Array<FloatArray>)[0]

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
            onnxModelSizeBytes = 0,
            scanId = scanTs,
            scanTimestampUtc = scanTimestampUtc,
            correlationPeakToSidelobeRmsRatio = filterResult.peakToSidelobeRmsRatio,
            audioCaptureConfiguration = captureConfiguration
        )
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

    private fun drainPreRoll(recorder: AudioRecord, buf: ShortArray) {
        // Read one chunk non-blockingly; ignore errors — this is a best-effort
        // hardware warm-up drain, not a data collection step.
        try {
            recorder.read(buf, 0, buf.size)
        } catch (e: Exception) {
            Log.d(TAG, "Pre-roll drain exception (non-fatal): ${e.message}")
        }
    }

    // -----------------------------------------------------------------------
    // Priority-6: Matched filter
    // -----------------------------------------------------------------------

    internal fun matchedFilter(echo: FloatArray, ref: FloatArray): MatchedFilterResult {
        val outRaw  = FloatArray(echo.size)
        val outNorm = FloatArray(echo.size)

        if (echo.isEmpty() || ref.isEmpty() || echo.size < ref.size) {
            return MatchedFilterResult(outNorm, outRaw, 0f, 0, 0, peakIsAtStart = false)
        }

        val maxRefLen = ref.size
        val validFullWindowLen = echo.size - ref.size + 1
        // Seed at 0f — a genuine peak detection must exceed this.
        var maxVal = 0f
        var maxIdx = 0

        for (i in 0 until validFullWindowLen) {
            var sum = 0f
            for (j in 0 until maxRefLen) {
                sum += echo[i + j] * ref[j]
            }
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

    // -----------------------------------------------------------------------
    // Priority-8: RT60 — Schroeder backward-integral T20 method
    // -----------------------------------------------------------------------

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

        // Schroeder backward energy integral (double precision for accuracy)
        val energy = DoubleArray(validTailLen)
        var cumulative = 0.0
        for (i in validTailLen - 1 downTo 0) {
            val sample = rir[maxIdx + i].toDouble()
            cumulative += sample * sample
            energy[i] = cumulative
        }

        // Priority-8 fix: use the actual maximum of the integral rather than
        // assuming energy[0] is always the peak (defensive against noisy IRs).
        val maxEnergy = energy.maxOrNull() ?: 0.0
        if (maxEnergy <= 1e-12) return RT60Result.InvalidSignal(peakIndex = maxIdx, tailMs = tailMs)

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
                peakIndex = maxIdx, tailMs = tailMs,
                has5dB = true, has25dB = true, maxDecayDb = maxDecayDb
            )
        }

        return RT60Result.InsufficientDecayRange(
            peakIndex = maxIdx, tailMs = tailMs,
            has5dB = has5dB, has25dB = has25dB, maxDecayDb = maxDecayDb
        )
    }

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

        for (f in 0 until nFrames) {
            val start = (f * hop).coerceIn(0, paddedSignal.size - N_FFT)
            val power = FloatArray(N_FFT / 2 + 1)
            for (k in binIdx.first() until min(binIdx.last() + 1, N_FFT / 2)) {
                var re = 0f; var im = 0f
                val omega = 2.0 * Math.PI * k / N_FFT
                for (n in 0 until N_FFT) {
                    val sample = paddedSignal[start + n] * window[n]
                    re += (sample * cos(omega * n)).toFloat()
                    im -= (sample * sin(omega * n)).toFloat()
                }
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
