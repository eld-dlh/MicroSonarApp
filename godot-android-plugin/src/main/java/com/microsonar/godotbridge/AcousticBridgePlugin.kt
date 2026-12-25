package com.microsonar.godotbridge

import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioRecord
import android.os.SystemClock
import android.util.Log
import com.example.microsonarapp.ScanSerializer
import com.example.microsonarapp.SonarEngine
import kotlinx.coroutines.runBlocking
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** Godot Android Plugin v2 adapter. Measurement and DSP stay in SonarEngine. */
class AcousticBridgePlugin(godot: Godot) : GodotPlugin(godot) {
    companion object {
        private const val TAG = "MicroSonarBridge"
        private const val PERMISSION_REQUEST = 43182
        private const val SCAN_TIMEOUT_SECONDS = 30L
        private const val AUDIO_SETTLE_DELAY_MS = 150L
        private const val AUDIO_SETTLE_POLL_MS = 25L
        private val SIGNALS = setOf(
            SignalInfo("scan_started"),
            SignalInfo("scan_completed", String::class.java),
            SignalInfo("scan_failed", String::class.java, String::class.java),
            SignalInfo("permission_result", Boolean::class.javaObjectType),
            SignalInfo("scan_idle")
        )
    }

    override fun getPluginName() = "MicroSonarAcousticBridge"
    override fun getPluginSignals() = SIGNALS

    private val worker = Executors.newSingleThreadExecutor { r -> Thread(r, "MicroSonarScanWorker") }
    private val timer: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor { r -> Thread(r, "MicroSonarScanTimeout") }
    private val busy = AtomicBoolean(false)
    private val permissionPending = AtomicBoolean(false)
    private val destroyed = AtomicBoolean(false)
    @Volatile private var foreground = true
    @Volatile private var interrupted = false
    @Volatile private var engine: SonarEngine? = null

    @UsedByGodot
    fun initialize(): Boolean {
        if (destroyed.get() || getActivity() == null) {
            Log.w(TAG, "initialize() rejected (destroyed=${destroyed.get()}, activity=${getActivity() != null})")
            return false
        }
        Log.i(TAG, "initialize() accepted; pre-warming SonarEngine")
        // Pre-warm the ONNX Runtime session in the background so the first scan is fast.
        if (engine == null) {
            try {
                worker.execute {
                    if (!destroyed.get()) {
                        try {
                            engine()
                            Log.i(TAG, "SonarEngine pre-warm succeeded")
                        } catch (error: Exception) {
                            Log.w(TAG, "Background SonarEngine pre-warm failed", error)
                        }
                    }
                }
            } catch (_: RuntimeException) {
            }
        }
        return true
    }

    @UsedByGodot
    fun has_microphone_permission(): Boolean {
        val host = getActivity() ?: return false
        return host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
    }

    @UsedByGodot
    fun request_microphone_permission(): Boolean {
        if (destroyed.get()) return emitFailure("PLUGIN_UNAVAILABLE", "The acoustic plugin is shutting down.")
        val host = getActivity() ?: run {
            emitFailure("ACTIVITY_UNAVAILABLE", "Android activity is not available.")
            return false
        }
        if (host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            Log.i(TAG, "request_microphone_permission(): already granted")
            emitSignal("permission_result", true)
            return true
        }
        if (!permissionPending.compareAndSet(false, true)) {
            Log.w(TAG, "request_microphone_permission(): request already pending")
            return emitFailure("PERMISSION_PENDING", "A microphone permission request is already in progress.")
        }
        Log.i(TAG, "request_microphone_permission(): showing runtime permission prompt")
        try {
            host.runOnUiThread {
                if (destroyed.get()) {
                    permissionPending.set(false)
                    emitFailure("PLUGIN_UNAVAILABLE", "The acoustic plugin is shutting down.")
                } else {
                    try {
                        host.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST)
                    } catch (error: RuntimeException) {
                        permissionPending.set(false)
                        emitFailure("PERMISSION_REQUEST_FAILED", error.message ?: "Android could not show the microphone permission prompt.")
                    }
                }
            }
        } catch (error: RuntimeException) {
            permissionPending.set(false)
            return emitFailure("PERMISSION_REQUEST_FAILED", error.message ?: "Android could not show the microphone permission prompt.")
        }
        return true
    }

    @UsedByGodot
    fun start_scan(): Boolean {
        if (destroyed.get()) return emitFailure("PLUGIN_UNAVAILABLE", "The acoustic plugin is shutting down.")
        if (!foreground) return emitFailure("APP_INACTIVE", "Return to the game before starting a scan.")
        val host = getActivity() ?: return emitFailure("ACTIVITY_UNAVAILABLE", "Android activity is not available.")
        if (host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            emitFailure("PERMISSION_REQUIRED", "Microphone permission is required. You can continue in mock mode.")
            return false
        }
        if (!busy.compareAndSet(false, true)) return emitFailure("SCAN_BUSY", "A scan is already running.")

        interrupted = false
        Log.i(TAG, "start_scan(): scan_started emitted, scheduling worker (timeout=${SCAN_TIMEOUT_SECONDS}s, settle=${AUDIO_SETTLE_DELAY_MS}ms)")
        emitSignal("scan_started")
        val beganAt = SystemClock.elapsedRealtime()
        val didTimeout = AtomicBoolean(false)
        val timeoutTask = try {
            timer.schedule({
                didTimeout.set(true)
                Log.w(TAG, "SCAN_TIMEOUT triggered after ${SystemClock.elapsedRealtime() - beganAt} ms")
                emitFailure("SCAN_TIMEOUT", "The scan took too long. Wait for the audio engine to finish before retrying.")
            }, SCAN_TIMEOUT_SECONDS, TimeUnit.SECONDS)
        } catch (error: RuntimeException) {
            busy.set(false)
            if (!destroyed.get()) emitSignal("scan_idle")
            return emitFailure("PLUGIN_UNAVAILABLE", error.message ?: "Could not start the scan timeout.")
        }

        try {
            worker.execute {
                try {
                    // Let Godot process scan_started, mute buses, and drain any in-flight UI click audio.
                    if (!waitForAudioSettle(didTimeout)) {
                        if (!destroyed.get() && !didTimeout.get() && (interrupted || !foreground)) {
                            emitFailure("SCAN_INTERRUPTED", "The app was backgrounded during the scan. Please retry in the foreground.")
                        }
                        return@execute
                    }
                    Log.i(TAG, "Audio settle complete after ${SystemClock.elapsedRealtime() - beganAt} ms; starting SonarEngine.runSweep")

                    val metrics = runBlocking {
                        engine().runSweep(isDiagnostic = false, includeVisualSpectrogram = false)
                    }
                    val elapsedMs = SystemClock.elapsedRealtime() - beganAt
                    Log.i(
                        TAG,
                        "Sweep complete: scanId=${metrics.scanId} source=${metrics.audioCaptureConfiguration?.audioSource ?: "unknown"} " +
                            "maxMicLevel=${"%.4f".format(metrics.maxMicLevel)} corrPeak=${"%.4f".format(metrics.correlationPeakAmplitude)} " +
                            "rt60Status=${metrics.rt60StatusText} roomType=${metrics.roomType} elapsedMs=$elapsedMs"
                    )
                    val payload = ScanSerializer.serialize(metrics)
                    if (!ScanSerializer.isValidSuccessPayload(payload)) {
                        throw ContractValidationException()
                    }
                    when {
                        destroyed.get() -> Unit
                        didTimeout.get() -> Unit
                        interrupted || !foreground -> emitFailure("SCAN_INTERRUPTED", "The app was backgrounded during the scan. Please retry in the foreground.")
                        else -> {
                            Log.i(TAG, "Emitting scan_completed (payloadBytes=${payload.length})")
                            emitSignal("scan_completed", payload)
                        }
                    }
                } catch (error: Exception) {
                    Log.e(TAG, "Acoustic scan failed", error)
                    if (!destroyed.get() && !didTimeout.get()) {
                        if (error is ContractValidationException) {
                            emitFailure("CONTRACT_INVALID", error.message ?: "The serialized scan did not match contract v1.0.0.")
                        } else if (error is SecurityException) {
                            emitFailure("PERMISSION_DENIED", "Microphone permission became unavailable during the scan.")
                        } else {
                            val failure = ScanSerializer.failureFrom(error)
                            emitFailure(failure.reason, failure.message ?: "The acoustic scan could not be completed.")
                        }
                    }
                } finally {
                    timeoutTask.cancel(false)
                    busy.set(false)
                    if (!destroyed.get()) emitSignal("scan_idle")
                    if (destroyed.get()) closeEngine()
                    Log.d(TAG, "Scan worker completed after ${SystemClock.elapsedRealtime() - beganAt} ms")
                }
            }
        } catch (error: RuntimeException) {
            timeoutTask.cancel(false)
            busy.set(false)
            if (!destroyed.get()) emitSignal("scan_idle")
            return emitFailure("PLUGIN_UNAVAILABLE", error.message ?: "Could not start the acoustic scan worker.")
        }
        return true
    }

    /** AudioRecord.read is blocking in the current engine; cancellation is deliberately unsupported. */
    @UsedByGodot
    fun stop_scan(): Boolean = false

    override fun onMainRequestPermissionsResult(requestCode: Int, permissions: Array<out String>?, grantResults: IntArray?) {
        super.onMainRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST) return
        permissionPending.set(false)
        val granted = grantResults?.firstOrNull() == PackageManager.PERMISSION_GRANTED
        Log.i(TAG, "onMainRequestPermissionsResult(): granted=$granted")
        emitSignal("permission_result", granted)
        if (!granted) emitFailure("PERMISSION_DENIED", "Microphone permission was denied. You can continue in mock mode.")
    }

    override fun onMainPause() {
        foreground = false
        if (busy.get()) interrupted = true
    }

    override fun onMainResume() {
        foreground = true
    }

    override fun onMainDestroy() {
        destroyed.set(true)
        foreground = false
        permissionPending.set(false)
        timer.shutdownNow()
        worker.shutdown() // Do not interrupt AudioRecord.read; worker closes the engine on exit.
        if (!busy.get()) closeEngine()
    }

    private fun engine(): SonarEngine {
        engine?.let { return it }
        synchronized(this) {
            engine?.let { return it }
            val appContext = getActivity()?.applicationContext
                ?: throw IllegalStateException("Android host context is unavailable")
            return SonarEngine(appContext).also { engine = it }
        }
    }

    private fun closeEngine() {
        synchronized(this) {
            engine?.close()
            engine = null
        }
    }

    private fun waitForAudioSettle(didTimeout: AtomicBoolean): Boolean {
        val deadline = SystemClock.elapsedRealtime() + AUDIO_SETTLE_DELAY_MS
        while (SystemClock.elapsedRealtime() < deadline) {
            if (destroyed.get() || didTimeout.get() || interrupted || !foreground) return false
            val remaining = (deadline - SystemClock.elapsedRealtime()).coerceIn(1L, AUDIO_SETTLE_POLL_MS)
            try {
                Thread.sleep(remaining)
            } catch (_: InterruptedException) {
                return false
            }
        }
        return !(destroyed.get() || didTimeout.get() || interrupted || !foreground)
    }

    private fun emitFailure(code: String, message: String): Boolean {
        Log.w(TAG, "emitFailure code=$code message=$message")
        if (!destroyed.get()) emitSignal("scan_failed", code, message)
        return false
    }

    private class ContractValidationException :
        IllegalStateException("Serializer output failed contract v1.0.0 validation.")
}
