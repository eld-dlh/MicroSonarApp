package com.example.microsonarapp

import android.content.Context
import org.json.JSONObject
import java.io.File

/** Private append-only JSONL storage for scan summaries; raw audio is never stored here. */
internal class PhysicalValidationStore(context: Context) {
    private val directory = File(context.filesDir, "physical-validation")
    private val recordsFile = File(directory, "scan-records.jsonl")

    @Synchronized
    fun append(record: JSONObject) {
        require(record.optString("schema_version") == PhysicalValidationReport.SCHEMA_VERSION) {
            "Refusing to persist an unsupported physical-validation record."
        }
        if (!directory.exists() && !directory.mkdirs()) {
            throw IllegalStateException("Could not create the private physical-validation directory.")
        }
        recordsFile.appendText(record.toString() + "\n", Charsets.UTF_8)
    }

    @Synchronized
    fun hasRecords(): Boolean = recordsFile.isFile && recordsFile.length() > 0

    @Synchronized
    fun export(exportedAtUtc: String): JSONObject {
        val records = mutableListOf<JSONObject>()
        if (recordsFile.isFile) {
            recordsFile.useLines(Charsets.UTF_8) { lines ->
                lines.forEachIndexed { index, line ->
                    if (line.isNotBlank()) {
                        val record = try {
                            JSONObject(line)
                        } catch (error: Exception) {
                            throw IllegalStateException(
                                "Physical-validation record ${index + 1} is malformed; export was stopped.",
                                error
                            )
                        }
                        require(record.optString("schema_version") == PhysicalValidationReport.SCHEMA_VERSION) {
                            "Physical-validation record ${index + 1} has an unsupported schema version."
                        }
                        records.add(record)
                    }
                }
            }
        }
        return PhysicalValidationReport.export(records, exportedAtUtc)
    }
}
