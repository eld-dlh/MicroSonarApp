## AcousticData.gd
## Resource class holding a single acoustic scan result.
## Matches the MicroSonarApp JSON data contract v1.0.0.
## This resource travels through the game: AcousticManager → DungeonProfile → DungeonGenerator.
##
## Production use: deserialise from real scan JSON produced by MicroSonarApp.
## Development use: populated by MockAcousticProvider from data/acoustic_profiles.json.
class_name AcousticData
extends Resource

# ---------------------------------------------------------------------------
# Scan identification
# ---------------------------------------------------------------------------
@export var contract_version: String = "1.0.0"
@export var scan_id: String = ""          ## yyyyMMdd_HHmmss format
@export var timestamp_utc: String = ""    ## ISO 8601
@export var scan_mode: String = "normal"  ## "normal" | "diagnostic"

# ---------------------------------------------------------------------------
# Scan status
# ---------------------------------------------------------------------------
@export var outcome: String = "success"       ## "success" | "failure"
@export var failure_reason: String = ""       ## empty on success
@export var failure_message: String = ""      ## empty on success

# ---------------------------------------------------------------------------
# Signal quality  (always populated on success; populated on SILENT_MIC failure)
# ---------------------------------------------------------------------------
@export var mic_peak_amplitude: float = 0.0
@export var mic_rms_amplitude: float = 0.0
@export var clipping_percent: float = 0.0
@export var ir_peak_sample_index: int = 0
@export var ir_peak_time_ms: float = 0.0
@export var correlation_peak_amplitude: float = 0.0
@export var peak_is_at_start: bool = false
@export var warnings: Array[String] = []

# ---------------------------------------------------------------------------
# DSP features  (null on failure — represented by default values + is_valid)
# ---------------------------------------------------------------------------
@export var rt60_status: String = "invalid_signal"
## "reliable" | "insufficient_decay" | "recording_too_short" | "invalid_signal"
@export var rt60_seconds: float = 0.0        ## 0.0 when status != "reliable"
@export var rt60_clipped: bool = false
@export var ir_tail_ms: float = 0.0
@export var has_minus_5db_crossing: bool = false
@export var has_minus_25db_crossing: bool = false
@export var max_decay_db: float = 0.0

# ---------------------------------------------------------------------------
# Acoustic characteristics
# ---------------------------------------------------------------------------
@export var room_type_label: String = "Uncertain Environment (Scan Rejected)"
@export var rt60_status_text: String = ""

# ---------------------------------------------------------------------------
# ML estimates  (experimental — always carry the disclaimer)
# ---------------------------------------------------------------------------
@export var dims_plausible: bool = false
@export var width_m: float = 0.0
@export var length_m: float = 0.0
@export var height_m: float = 0.0
@export var volume_m3: float = 0.0
@export var dominant_material: String = "Drywall"
@export var material_confidence: float = 0.0
const ML_DISCLAIMER: String = "ML dimension and material estimates are experimental. No scientific validation has been performed. Do not use for safety-critical or engineering decisions."

# ---------------------------------------------------------------------------
# Game profile  (from GameAcousticApi — primary input to dungeon generation)
# ---------------------------------------------------------------------------
@export var environment_tier: String = "UNKNOWN"
## "TIGHT_CORRIDOR" | "STANDARD_ROOM" | "LARGE_HALL" | "VAST_CAVERN" | "UNKNOWN"
@export var reverb_time_sec: float = 0.0
@export var suggested_map_scale: float = 1.0
@export var suggested_audio_reverb_level: float = 0.0
@export var is_reliable: bool = false

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## True when this instance holds a valid successful scan.
func is_valid() -> bool:
	return outcome == "success" and is_reliable

## True when outcome is failure (ScanFailureException was thrown).
func is_failed() -> bool:
	return outcome == "failure"

## Human-readable one-liner for UI display.
func summary() -> String:
	if is_failed():
		return "Scan failed: %s" % failure_reason
	if not is_reliable:
		return "Scan unreliable — %s" % rt60_status_text
	return "RT60 %.2f s | %s | %s" % [rt60_seconds, environment_tier, room_type_label]

## Populate from a Dictionary parsed from the JSON contract payload.
## Returns true on success, false if the payload is malformed.
func from_dict(d: Dictionary) -> bool:
	if not d.has("contract_version") or not d.has("scan_status"):
		push_warning("AcousticData.from_dict: missing required fields")
		return false

	contract_version = d.get("contract_version", "")
	scan_id = d.get("scan_id", "")
	timestamp_utc = d.get("timestamp_utc", "")
	scan_mode = d.get("scan_mode", "normal")

	var status: Dictionary = d.get("scan_status", {})
	outcome = status.get("outcome", "failure")
	var raw_reason: Variant = status.get("failure_reason", null)
	failure_reason = str(raw_reason) if raw_reason != null else ""
	var raw_msg: Variant = status.get("failure_message", null)
	failure_message = str(raw_msg) if raw_msg != null else ""

	var sq: Variant = d.get("signal_quality", null)
	if sq is Dictionary:
		mic_peak_amplitude = sq.get("mic_peak_amplitude", 0.0)
		mic_rms_amplitude = sq.get("mic_rms_amplitude", 0.0)
		clipping_percent = sq.get("clipping_percent", 0.0)
		ir_peak_sample_index = sq.get("ir_peak_sample_index", 0)
		ir_peak_time_ms = sq.get("ir_peak_time_ms", 0.0)
		correlation_peak_amplitude = sq.get("correlation_peak_amplitude", 0.0)
		peak_is_at_start = sq.get("peak_is_at_start", false)
		for w in sq.get("warnings", []):
			warnings.append(str(w))

	var dsp: Variant = d.get("dsp_features", null)
	if dsp is Dictionary:
		rt60_status = dsp.get("rt60_status", "invalid_signal")
		rt60_seconds = dsp.get("rt60_seconds", 0.0) if dsp.get("rt60_seconds") != null else 0.0
		rt60_clipped = dsp.get("rt60_clipped", false)
		ir_tail_ms = dsp.get("ir_tail_ms", 0.0)
		has_minus_5db_crossing = dsp.get("has_minus_5db_crossing", false)
		has_minus_25db_crossing = dsp.get("has_minus_25db_crossing", false)
		max_decay_db = dsp.get("max_decay_db", 0.0)

	var ac: Variant = d.get("acoustic_characteristics", null)
	if ac is Dictionary:
		room_type_label = ac.get("room_type_label", "Uncertain Environment (Scan Rejected)")
		rt60_status_text = ac.get("rt60_status_text", "")

	var ml: Variant = d.get("ml_estimates", null)
	if ml is Dictionary:
		dims_plausible = ml.get("dims_plausible", false)
		width_m = ml.get("width_m", 0.0)
		length_m = ml.get("length_m", 0.0)
		height_m = ml.get("height_m", 0.0)
		volume_m3 = ml.get("volume_m3", 0.0)
		dominant_material = ml.get("dominant_material", "Drywall")
		material_confidence = ml.get("material_confidence", 0.0)

	var gp: Variant = d.get("game_profile", null)
	if gp is Dictionary:
		environment_tier = gp.get("environment_tier", "UNKNOWN")
		reverb_time_sec = gp.get("reverb_time_sec", 0.0)
		suggested_map_scale = gp.get("suggested_map_scale", 1.0)
		suggested_audio_reverb_level = gp.get("suggested_audio_reverb_level", 0.0)
		is_reliable = gp.get("is_reliable", false)

	return true
