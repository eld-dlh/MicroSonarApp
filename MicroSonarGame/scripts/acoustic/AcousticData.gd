## AcousticData.gd
## Resource class holding a single acoustic scan result.
## Matches the MicroSonarApp JSON data contract v1.0.0.
## This resource travels through the game: AcousticManager → DungeonProfile → DungeonGenerator.
##
## Device scans are deserialised from the Android bridge; mock profiles use the
## same v1 contract but are never presented as microphone measurements.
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

## Empty string means that the payload satisfies the v1.0.0 contract.
static func validation_error(d: Dictionary) -> String:
	var root_required := [
		"contract_version", "scan_id", "timestamp_utc", "scan_mode",
		"scan_status", "device_audio_config"
	]
	var root_optional := [
		"_fixture_description", "signal_quality", "dsp_features",
		"acoustic_characteristics", "ml_estimates", "game_profile", "debug"
	]
	if not _has_only_keys(d, root_required, root_optional):
		return "Unexpected or missing top-level contract fields."
	if d.get("contract_version") != "1.0.0":
		return "Unsupported contract version."
	if typeof(d.get("scan_id")) != TYPE_STRING or not _matches(str(d["scan_id"]), "^\\d{8}_\\d{6}$"):
		return "Invalid scan_id."
	if typeof(d.get("timestamp_utc")) != TYPE_STRING or not _matches(str(d["timestamp_utc"]), "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}(\\.\\d+)?Z$"):
		return "Invalid UTC timestamp."
	if d.has("_fixture_description") and typeof(d["_fixture_description"]) != TYPE_STRING:
		return "Invalid fixture description."
	if not ["normal", "diagnostic"].has(d.get("scan_mode")):
		return "Invalid scan_mode."

	var status_value: Variant = d.get("scan_status")
	if typeof(status_value) != TYPE_DICTIONARY:
		return "Invalid scan_status."
	var status: Dictionary = status_value
	if not _has_only_keys(status, ["outcome", "failure_reason", "failure_message"]):
		return "Invalid scan_status."
	if not ["success", "failure"].has(status.get("outcome")):
		return "Invalid scan outcome."
	var outcome: String = status["outcome"]
	var failure_reason: Variant = status["failure_reason"]
	var failure_message: Variant = status["failure_message"]
	if failure_reason != null and not [
		"SILENT_MIC", "NO_REFLECTION", "HARDWARE_INIT_FAILED",
		"AUDIO_READ_ERROR", "HARDWARE_UNSUPPORTED", "UNKNOWN_ERROR"
	].has(failure_reason):
		return "Invalid failure_reason."
	if failure_message != null and typeof(failure_message) != TYPE_STRING:
		return "Invalid failure_message."
	if outcome == "success" and (failure_reason != null or failure_message != null):
		return "Successful scans cannot contain failure details."

	var device_value: Variant = d.get("device_audio_config")
	var device_keys := [
		"sample_rate_hz", "chirp_frequency_start_hz", "chirp_frequency_end_hz",
		"chirp_duration_ms", "recording_duration_ms", "aec_available",
		"aec_was_enabled_before_scan", "aec_disabled_by_app", "agc_available",
		"agc_was_enabled_before_scan", "agc_disabled_by_app", "ns_available",
		"ns_was_enabled_before_scan", "ns_disabled_by_app"
	]
	if typeof(device_value) != TYPE_DICTIONARY:
		return "Invalid device_audio_config."
	var device: Dictionary = device_value
	if not _has_only_keys(device, device_keys):
		return "Invalid device_audio_config."
	for config in [
		["sample_rate_hz", 48000], ["chirp_frequency_start_hz", 18000],
		["chirp_frequency_end_hz", 22000], ["chirp_duration_ms", 100]
	]:
		if not _is_whole_int(device[config[0]]) or int(device[config[0]]) != int(config[1]):
			return "Invalid device audio configuration."
	if not _is_whole_int(device["recording_duration_ms"]) or not [600, 1500].has(int(device["recording_duration_ms"])):
		return "Invalid recording duration."
	for index in range(5, device_keys.size()):
		var key: String = device_keys[index]
		if typeof(device[key]) != TYPE_BOOL:
			return "Invalid audio effect configuration."

	for section in ["signal_quality", "dsp_features", "acoustic_characteristics", "ml_estimates", "game_profile"]:
		if outcome == "success" and not d.has(section):
			return "Successful scans must contain %s." % section
		var valid_section := true
		if d.has(section):
			if not (outcome == "failure" and d[section] == null):
				match section:
					"signal_quality":
						valid_section = _validate_signal_quality(d[section])
					"dsp_features":
						valid_section = _validate_dsp_features(d[section])
					"acoustic_characteristics":
						valid_section = _validate_acoustic_characteristics(d[section])
					"ml_estimates":
						valid_section = _validate_ml_estimates(d[section])
					"game_profile":
						valid_section = _validate_game_profile(d[section])
		if not valid_section:
			return "Invalid %s section." % section
	if d.has("debug") and not _validate_debug(d["debug"]):
		return "Invalid debug section."
	return ""

static func _validate_signal_quality(value: Variant) -> bool:
	if value == null:
		return false
	var required := [
		"mic_peak_amplitude", "mic_rms_amplitude", "clipping_percent", "ir_peak_sample_index",
		"ir_peak_time_ms", "correlation_peak_amplitude", "peak_is_at_start", "warnings"
	]
	if typeof(value) != TYPE_DICTIONARY or not _has_only_keys(value, required):
		return false
	return _number_in(value["mic_peak_amplitude"], 0.0, 1.0) \
		and _number_in(value["mic_rms_amplitude"], 0.0, 1.0) \
		and _number_in(value["clipping_percent"], 0.0, 100.0) \
		and _integer_at_least(value["ir_peak_sample_index"], 0) \
		and _number_in(value["ir_peak_time_ms"], 0.0, INF) \
		and _number_in(value["correlation_peak_amplitude"], 0.0, INF) \
		and typeof(value["peak_is_at_start"]) == TYPE_BOOL \
		and _all_strings(value["warnings"])

static func _validate_dsp_features(value: Variant) -> bool:
	if value == null:
		return false
	var required := [
		"rt60_status", "rt60_seconds", "rt60_clipped", "ir_tail_ms",
		"has_minus_5db_crossing", "has_minus_25db_crossing", "max_decay_db"
	]
	if typeof(value) != TYPE_DICTIONARY or not _has_only_keys(value, required):
		return false
	if not ["reliable", "insufficient_decay", "recording_too_short", "invalid_signal"].has(value["rt60_status"]):
		return false
	var rt60: Variant = value["rt60_seconds"]
	if (rt60 != null and not _number_in(rt60, 0.0, INF)) \
		or (value["rt60_status"] == "reliable") != (rt60 != null):
		return false
	return typeof(value["rt60_clipped"]) == TYPE_BOOL \
		and _number_in(value["ir_tail_ms"], 0.0, INF) \
		and typeof(value["has_minus_5db_crossing"]) == TYPE_BOOL \
		and typeof(value["has_minus_25db_crossing"]) == TYPE_BOOL \
		and _number_in(value["max_decay_db"], 0.0, INF)

static func _validate_acoustic_characteristics(value: Variant) -> bool:
	if value == null:
		return false
	var required := ["room_type_label", "rt60_seconds", "rt60_status_text"]
	if typeof(value) != TYPE_DICTIONARY or not _has_only_keys(value, required):
		return false
	var rt60: Variant = value["rt60_seconds"]
	return [
		"Small Damped Room (Office / Closet)", "Medium Standard Room (Bedroom)",
		"Large Echoey Space (Hallway / Tile)", "Vast Acoustic Environment (Hall / Cave)",
		"Uncertain Environment (Scan Rejected)"
	].has(value["room_type_label"]) \
		and (rt60 == null or _number_in(rt60, 0.0, INF)) \
		and typeof(value["rt60_status_text"]) == TYPE_STRING

static func _validate_ml_estimates(value: Variant) -> bool:
	if value == null:
		return false
	var required := [
		"dims_plausible", "width_m", "length_m", "height_m", "volume_m3",
		"dominant_material", "material_confidence", "experimental_disclaimer"
	]
	if typeof(value) != TYPE_DICTIONARY or not _has_only_keys(value, required):
		return false
	return typeof(value["dims_plausible"]) == TYPE_BOOL \
		and _is_finite_number(value["width_m"]) \
		and _is_finite_number(value["length_m"]) \
		and _is_finite_number(value["height_m"]) \
		and _is_finite_number(value["volume_m3"]) \
		and ["Concrete", "Drywall", "Wood", "Carpet", "Glass"].has(value["dominant_material"]) \
		and _number_in(value["material_confidence"], 0.0, 1.0) \
		and value["experimental_disclaimer"] == ML_DISCLAIMER

static func _validate_game_profile(value: Variant) -> bool:
	if value == null:
		return false
	var required := [
		"environment_tier", "reverb_time_sec", "suggested_map_scale",
		"suggested_audio_reverb_level", "is_reliable"
	]
	if typeof(value) != TYPE_DICTIONARY or not _has_only_keys(value, required):
		return false
	return ["TIGHT_CORRIDOR", "STANDARD_ROOM", "LARGE_HALL", "VAST_CAVERN", "UNKNOWN"].has(value["environment_tier"]) \
		and _number_in(value["reverb_time_sec"], 0.0, INF) \
		and [0.75, 1.0, 1.5, 2.5].has(value["suggested_map_scale"]) \
		and _number_in(value["suggested_audio_reverb_level"], 0.0, 1.0) \
		and typeof(value["is_reliable"]) == TYPE_BOOL

static func _validate_debug(value: Variant) -> bool:
	if value == null:
		return true
	var allowed := [
		"impulse_response_trimmed_length_samples", "valid_window_length_samples",
		"onnx_model_size_bytes"
	]
	if typeof(value) != TYPE_DICTIONARY or not _has_only_keys(value, [], allowed):
		return false
	for key in value:
		if not _integer_at_least(value[key], 0):
			return false
	return true

static func _has_only_keys(value: Variant, required: Array, optional: Array = []) -> bool:
	if typeof(value) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = value
	for key in required:
		if not data.has(key):
			return false
	for key in data:
		if not required.has(key) and not optional.has(key):
			return false
	return true

static func _is_finite_number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))

static func _number_in(value: Variant, minimum: float, maximum: float) -> bool:
	return _is_finite_number(value) and float(value) >= minimum and float(value) <= maximum

static func _is_whole_int(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var f := float(value)
		return is_finite(f) and is_equal_approx(f, round(f))
	return false

static func _integer_at_least(value: Variant, minimum: int) -> bool:
	return _is_whole_int(value) and int(value) >= minimum

static func _all_strings(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY:
		return false
	for item in value:
		if typeof(item) != TYPE_STRING:
			return false
	return true

static func _matches(value: String, pattern: String) -> bool:
	var regex := RegEx.new()
	if regex.compile(pattern) != OK:
		return false
	return regex.search(value) != null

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
	var invalid_reason := validation_error(d)
	if not invalid_reason.is_empty():
		push_warning("AcousticData.from_dict: %s" % invalid_reason)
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
	warnings.clear()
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
