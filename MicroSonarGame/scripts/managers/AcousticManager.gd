## AcousticManager.gd  (AutoLoad singleton)
## Manages the lifecycle of acoustic scan data throughout the game session.
## In development mode, delegates to MockAcousticProvider.
## In production mode (future), will receive JSON from the Android layer
## via the platform bridge (not implemented yet — no plugin required at this stage).
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------
signal scan_completed(data: AcousticData)
signal scan_failed(reason: String, message: String)
signal mock_profile_changed(profile_key: String)

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
var current_data: AcousticData = null
var is_mock_mode: bool = true        ## Always true until Android plugin is added
var active_mock_profile: String = "standard_room"

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------
func _ready() -> void:
	print("[AcousticManager] Initialised — mock_mode=%s" % is_mock_mode)
	# Pre-load the default mock profile so the dungeon can start immediately.
	_apply_mock_profile(active_mock_profile)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Trigger a mock scan (instant, no hardware required).
func run_mock_scan(profile_key: String = active_mock_profile) -> void:
	print("[AcousticManager] Running mock scan: '%s'" % profile_key)
	active_mock_profile = profile_key
	_apply_mock_profile(profile_key)

## Load acoustic data directly from a JSON dictionary (e.g., received from Android).
## Returns false if the payload is malformed.
func load_from_dict(payload: Dictionary) -> bool:
	var data := AcousticData.new()
	if not data.from_dict(payload):
		scan_failed.emit("PARSE_ERROR", "Could not parse acoustic payload")
		return false
	current_data = data
	if data.is_failed():
		scan_failed.emit(data.failure_reason, data.failure_message)
	else:
		scan_completed.emit(data)
	return true

## Return the current acoustic data, or a safe fallback if none is loaded.
func get_current_data() -> AcousticData:
	if current_data == null:
		push_warning("[AcousticManager] No acoustic data — returning fallback")
		return MockAcousticProvider.get_profile("standard_room")
	return current_data

## List all available mock profiles.
func available_mock_profiles() -> Array[String]:
	return MockAcousticProvider.available_profiles()

## Switch the active mock profile without re-running the full scan flow.
func set_mock_profile(profile_key: String) -> void:
	active_mock_profile = profile_key
	_apply_mock_profile(profile_key)
	mock_profile_changed.emit(profile_key)

# ---------------------------------------------------------------------------
# Private
# ---------------------------------------------------------------------------
func _apply_mock_profile(profile_key: String) -> void:
	current_data = MockAcousticProvider.get_profile(profile_key)
	if current_data.is_failed():
		scan_failed.emit(current_data.failure_reason, current_data.failure_message)
	else:
		scan_completed.emit(current_data)
