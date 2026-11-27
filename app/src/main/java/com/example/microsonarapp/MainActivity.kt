package com.example.microsonarapp

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import android.widget.Button
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import android.graphics.Color
import com.github.mikephil.charting.charts.LineChart
import com.github.mikephil.charting.components.XAxis
import com.github.mikephil.charting.data.Entry
import com.github.mikephil.charting.data.LineData
import com.github.mikephil.charting.data.LineDataSet
import com.example.microsonarapp.api.GameAcousticApi
import kotlinx.coroutines.launch

class MainActivity : AppCompatActivity() {

    private lateinit var sonarEngine: SonarEngine
    private lateinit var tvDimensions: TextView
    private lateinit var tvVolume: TextView
    private lateinit var tvMaterial: TextView
    private lateinit var tvRT60: TextView
    private lateinit var tvRoomType: TextView
    private lateinit var tvConfidence: TextView
    private lateinit var tvMicLevel: TextView
    private lateinit var btnPing: Button
    private lateinit var btnDiagnostic: Button
    private lateinit var waveformChart: LineChart

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        tvDimensions = findViewById(R.id.tvDimensions)
        tvVolume     = findViewById(R.id.tvVolume)
        tvMaterial   = findViewById(R.id.tvMaterial)
        tvRT60       = findViewById(R.id.tvRT60)
        tvRoomType   = findViewById(R.id.tvRoomType)
        tvConfidence = findViewById(R.id.tvConfidence)
        tvMicLevel   = findViewById(R.id.tvMicLevel)
        btnPing      = findViewById(R.id.btnPing)
        btnDiagnostic = findViewById(R.id.btnDiagnostic)
        waveformChart = findViewById(R.id.waveformChart)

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
            btnDiagnostic.isEnabled = false
            btnPing.isEnabled = false
            btnDiagnostic.text = "DIAGNOSTIC RUNNING..."

            lifecycleScope.launch {
                try {
                    val metrics = sonarEngine.runSweep(isDiagnostic = true)
                    displayMetrics(metrics)
                    renderWaveform(metrics.impulseResponse)

                    val msg = buildString {
                        append("Diagnostic scan complete. Check Cache directory.")
                        if (metrics.warnings.isNotEmpty()) {
                            append("\n⚠ ${metrics.warnings.size} warning(s) — see logcat/summary.")
                        }
                    }
                    Toast.makeText(this@MainActivity, msg, Toast.LENGTH_LONG).show()

                } catch (e: ScanFailureException) {
                    Toast.makeText(this@MainActivity, "Scan failed: ${e.message}", Toast.LENGTH_LONG).show()
                } catch (e: Exception) {
                    Toast.makeText(this@MainActivity, "Error: ${e.message}", Toast.LENGTH_SHORT).show()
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
            btnPing.isEnabled = false
            btnDiagnostic.isEnabled = false
            btnPing.text = "LISTENING..."

            lifecycleScope.launch {
                try {
                    val metrics = sonarEngine.runSweep()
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

                } catch (e: ScanFailureException) {
                    Toast.makeText(this@MainActivity, "Scan failed: ${e.message}", Toast.LENGTH_LONG).show()
                } catch (e: Exception) {
                    Toast.makeText(this@MainActivity, "Error: ${e.message}", Toast.LENGTH_SHORT).show()
                } finally {
                    btnPing.isEnabled = true
                    btnDiagnostic.isEnabled = true
                    btnPing.text = "PULSE SONAR"
                }
            }
        }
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
