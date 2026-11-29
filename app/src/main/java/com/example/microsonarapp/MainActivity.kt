package com.example.microsonarapp

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import android.widget.Button
import android.widget.EditText
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.lifecycleScope
import android.graphics.Color
import com.github.mikephil.charting.charts.LineChart
import com.github.mikephil.charting.components.XAxis
import com.github.mikephil.charting.data.Entry
import com.github.mikephil.charting.data.LineData
import com.github.mikephil.charting.data.LineDataSet
import com.example.microsonarapp.api.GameAcousticApi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

class MainActivity : AppCompatActivity() {

    private lateinit var sonarEngine: SonarEngine
    private lateinit var validationStore: PhysicalValidationStore
    private lateinit var tvDimensions: TextView
    private lateinit var tvVolume: TextView
    private lateinit var tvMaterial: TextView
    private lateinit var tvRT60: TextView
    private lateinit var tvRoomType: TextView
    private lateinit var tvConfidence: TextView
    private lateinit var tvMicLevel: TextView
    private lateinit var btnPing: Button
    private lateinit var btnDiagnostic: Button
    private lateinit var btnExportDiagnostics: Button
    private lateinit var etDeviceAlias: EditText
    private lateinit var etEnvironmentAlias: EditText
    private lateinit var etConditionAlias: EditText
    private lateinit var waveformChart: LineChart
    private val createDiagnosticDocument = registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/json")
    ) { uri ->
        if (uri != null) {
            lifecycleScope.launch {
                try {
                    val content = withContext(Dispatchers.IO) {
                        validationStore.export(SonarEngine.createTimestampUtc()).toString(2)
                    }
                    val output = contentResolver.openOutputStream(uri)
                        ?: throw IOException("The selected document could not be opened for writing.")
                    output.bufferedWriter(Charsets.UTF_8).use { it.write(content) }
                    Toast.makeText(this@MainActivity, "Validation report exported.", Toast.LENGTH_LONG).show()
                } catch (error: Exception) {
                    Toast.makeText(
                        this@MainActivity,
                        "Could not export validation report: ${error.message ?: "unknown error"}",
                        Toast.LENGTH_LONG
                    ).show()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        validationStore = PhysicalValidationStore(applicationContext)

        tvDimensions = findViewById(R.id.tvDimensions)
        tvVolume     = findViewById(R.id.tvVolume)
        tvMaterial   = findViewById(R.id.tvMaterial)
        tvRT60       = findViewById(R.id.tvRT60)
        tvRoomType   = findViewById(R.id.tvRoomType)
        tvConfidence = findViewById(R.id.tvConfidence)
        tvMicLevel   = findViewById(R.id.tvMicLevel)
        btnPing      = findViewById(R.id.btnPing)
        btnDiagnostic = findViewById(R.id.btnDiagnostic)
        btnExportDiagnostics = findViewById(R.id.btnExportDiagnostics)
        etDeviceAlias = findViewById(R.id.etDeviceAlias)
        etEnvironmentAlias = findViewById(R.id.etEnvironmentAlias)
        etConditionAlias = findViewById(R.id.etConditionAlias)
        waveformChart = findViewById(R.id.waveformChart)
        btnExportDiagnostics.isEnabled = validationStore.hasRecords()
        btnExportDiagnostics.setOnClickListener {
            if (!validationStore.hasRecords()) {
                Toast.makeText(this, "No validation scans have been recorded yet.", Toast.LENGTH_SHORT).show()
            } else {
                createDiagnosticDocument.launch("microsonar-validation-${SonarEngine.createScanIdentity().scanId}.json")
            }
        }

        setupChart()

        // Request Audio Recording Permission
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.RECORD_AUDIO), 101
            )
        }

        sonarEngine = SonarEngine(this)

        // ------------------------------------------------------------------ //
        // DIAGNOSTIC button                                                   //
        // ------------------------------------------------------------------ //
        btnDiagnostic.setOnClickListener {
            val scanIdentity = SonarEngine.createScanIdentity()
            val scanId = scanIdentity.scanId
            val scanTimestampUtc = scanIdentity.timestampUtc
            val labels = currentValidationLabels()
            btnDiagnostic.isEnabled = false
            btnPing.isEnabled = false
            btnDiagnostic.text = "DIAGNOSTIC RUNNING..."

            lifecycleScope.launch {
                try {
                    val metrics = sonarEngine.runSweep(
                        isDiagnostic = true,
                        scanId = scanId,
                        scanTimestampUtc = scanTimestampUtc
                    )
                    val persistenceError = persistValidationRecord(
                        PhysicalValidationReport.success(metrics, ValidationDeviceInfo.current(), labels)
                    )
                    displayMetrics(metrics)
                    renderWaveform(metrics.impulseResponse)

                    val msg = buildString {
                        append("Diagnostic scan complete. Validation record saved.")
                        if (metrics.warnings.isNotEmpty()) {
                            append("\n${metrics.warnings.size} warning(s) recorded.")
                        }
                        if (persistenceError != null) append("\nRecord save failed: $persistenceError")
                    }
                    Toast.makeText(this@MainActivity, msg, Toast.LENGTH_LONG).show()

                } catch (e: ScanFailureException) {
                    val persistenceError = persistValidationRecord(
                        PhysicalValidationReport.failure(
                            scanId, scanTimestampUtc, true, ValidationDeviceInfo.current(), e, labels = labels
                        )
                    )
                    showFailureToast(e, persistenceError)
                } catch (e: CancellationException) {
                    persistValidationRecord(
                        PhysicalValidationReport.failure(
                            scanId, scanTimestampUtc, true, ValidationDeviceInfo.current(), e,
                            "CANCELLED", labels
                        )
                    )
                    throw e
                } catch (e: Exception) {
                    val persistenceError = persistValidationRecord(
                        PhysicalValidationReport.failure(
                            scanId, scanTimestampUtc, true, ValidationDeviceInfo.current(), e, labels = labels
                        )
                    )
                    showFailureToast(e, persistenceError)
                } finally {
                    btnDiagnostic.isEnabled = true
                    btnPing.isEnabled = true
                    btnDiagnostic.text = "RUN DIAGNOSTIC SCAN"
                }
            }
        }

        // ------------------------------------------------------------------ //
        // PING button                                                         //
        // ------------------------------------------------------------------ //
        btnPing.setOnClickListener {
            val scanIdentity = SonarEngine.createScanIdentity()
            val scanId = scanIdentity.scanId
            val scanTimestampUtc = scanIdentity.timestampUtc
            val labels = currentValidationLabels()
            btnPing.isEnabled = false
            btnDiagnostic.isEnabled = false
            btnPing.text = "LISTENING..."

            lifecycleScope.launch {
                try {
                    val metrics = sonarEngine.runSweep(
                        scanId = scanId,
                        scanTimestampUtc = scanTimestampUtc
                    )
                    val persistenceError = persistValidationRecord(
                        PhysicalValidationReport.success(metrics, ValidationDeviceInfo.current(), labels)
                    )
                    displayMetrics(metrics)
                    renderWaveform(metrics.impulseResponse)

                    // Translate for Game Engine
                    val gameProfile = GameAcousticApi.translateMetricsToGameProfile(metrics)

                    if (gameProfile.isReliable) {
                        Toast.makeText(
                            this@MainActivity,
                            "Game API: Triggering Map Scale x${gameProfile.suggestedMapScale}",
                            Toast.LENGTH_SHORT
                        ).show()
                    } else {
                        Toast.makeText(
                            this@MainActivity,
                            "Game API: Unreliable scan. Mic signal too low.",
                            Toast.LENGTH_LONG
                        ).show()
                    }
                    if (persistenceError != null) {
                        Toast.makeText(
                            this@MainActivity,
                            "Scan completed, but its validation record was not saved: $persistenceError",
                            Toast.LENGTH_LONG
                        ).show()
                    }

                } catch (e: ScanFailureException) {
                    val persistenceError = persistValidationRecord(
                        PhysicalValidationReport.failure(
                            scanId, scanTimestampUtc, false, ValidationDeviceInfo.current(), e, labels = labels
                        )
                    )
                    showFailureToast(e, persistenceError)
                } catch (e: CancellationException) {
                    persistValidationRecord(
                        PhysicalValidationReport.failure(
                            scanId, scanTimestampUtc, false, ValidationDeviceInfo.current(), e,
                            "CANCELLED", labels
                        )
                    )
                    throw e
                } catch (e: Exception) {
                    val persistenceError = persistValidationRecord(
                        PhysicalValidationReport.failure(
                            scanId, scanTimestampUtc, false, ValidationDeviceInfo.current(), e, labels = labels
                        )
                    )
                    showFailureToast(e, persistenceError)
                } finally {
                    btnPing.isEnabled = true
                    btnDiagnostic.isEnabled = true
                    btnPing.text = "PULSE SONAR"
                }
            }
        }
    }

    private fun persistValidationRecord(record: org.json.JSONObject): String? {
        return try {
            validationStore.append(record)
            btnExportDiagnostics.isEnabled = true
            null
        } catch (error: Exception) {
            android.util.Log.e("MainActivity", "Could not persist physical-validation record.", error)
            error.message ?: "storage error"
        }
    }

    private fun currentValidationLabels() = ValidationTestLabels(
        deviceAlias = etDeviceAlias.text.toString(),
        environmentAlias = etEnvironmentAlias.text.toString(),
        conditionAlias = etConditionAlias.text.toString()
    )

    private fun showFailureToast(error: Exception, persistenceError: String?) {
        val message = buildString {
            append("Scan failed: ${error.message ?: "unknown error"}")
            if (persistenceError != null) append("\nCould not save validation record: $persistenceError")
        }
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    }

    // ----------------------------------------------------------------------- //
    // Shared metric display — applies dimension plausibility badge             //
    // ----------------------------------------------------------------------- //

    private fun displayMetrics(metrics: RoomMetrics) {
        // Dimensions: prefix with [Measurement Unreliable] when ONNX output is
        // outside plausible physical bounds.
        if (metrics.dimsPlausible) {
            tvDimensions.text = String.format(
                "%.2fm × %.2fm × %.2fm", metrics.width, metrics.length, metrics.height
            )
            tvVolume.text = String.format(
                "Room Volume: %.1f m³\n(Experimental ML Estimate)", metrics.volume
            )
        } else {
            tvDimensions.text = String.format(
                "[Measurement Unreliable]\n%.2fm × %.2fm × %.2fm",
                metrics.width, metrics.length, metrics.height
            )
            tvVolume.text = String.format(
                "Room Volume: %.1f m³\n(ML Estimate — Implausible)", metrics.volume
            )
        }

        tvMaterial.text   = "Material: ${metrics.material}\n(Experimental ML Estimate)"
        tvRT60.text       = "Reverb Time (RT60): ${metrics.rt60StatusText}"
        tvRoomType.text   = metrics.roomType
        tvConfidence.text = String.format("Confidence: %.1f%%", metrics.confidence * 100f)
        tvMicLevel.text   = String.format("Mic Peak Signal: %.3f", metrics.maxMicLevel)
    }

    // ----------------------------------------------------------------------- //
    // Chart setup                                                               //
    // ----------------------------------------------------------------------- //

    private fun setupChart() {
        waveformChart.apply {
            description.isEnabled = false
            legend.isEnabled      = false
            setTouchEnabled(true)
            isDragEnabled         = true
            setScaleEnabled(true)
            setPinchZoom(true)

            xAxis.apply {
                position = XAxis.XAxisPosition.BOTTOM
                setDrawGridLines(false)
                textColor = Color.LTGRAY
            }

            axisLeft.apply {
                setDrawGridLines(false)
                textColor    = Color.LTGRAY
                axisMaximum  =  1.0f
                axisMinimum  = -1.0f
            }
            axisRight.isEnabled = false
        }
    }

    // ----------------------------------------------------------------------- //
    // Waveform renderer                                                         //
    // ----------------------------------------------------------------------- //

    private fun renderWaveform(ir: FloatArray) {
        // Downsample the impulse response to 1000 points to prevent chart lag.
        // The IR is now trimmed to start from the detected direct-path peak,
        // so x-axis time is relative to the peak rather than the recording start.
        val targetPoints = 1000
        val step = (ir.size / targetPoints).coerceAtLeast(1)

        val entries = ArrayList<Entry>()
        for (i in ir.indices step step) {
            val timeMillis = (i.toFloat() / 48000f) * 1000f
            entries.add(Entry(timeMillis, ir[i]))
        }

        val dataSet = LineDataSet(entries, "Impulse Response").apply {
            color     = Color.parseColor("#00E5FF")
            lineWidth = 1.5f
            setDrawCircles(false)
            setDrawValues(false)
            mode      = LineDataSet.Mode.CUBIC_BEZIER
        }

        waveformChart.data = LineData(dataSet)
        waveformChart.invalidate()
    }
}
