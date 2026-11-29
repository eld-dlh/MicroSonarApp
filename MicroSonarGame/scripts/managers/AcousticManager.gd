## Routes native device scans and explicitly selected mock profiles.
## Native JSON is validated before it reaches AcousticInterpreter or game logic.
extends Node

const BRIDGE_SINGLETON := "MicroSonarAcousticBridge"

signal scan_completed(data: AcousticData)
signal scan_failed(reason: String, message: String)
signal scan_started()
signal native_scan_started()
signal mock_profile_changed(profile_key: String)
signal permission_result(granted: bool)
signal device_scan_idle()

var current_data: AcousticData = null
var current_source: String = "NONE"
var is_mock_mode: bool = false
var active_mock_profile: String = "standard_room"

var _bridge: Object = null
var _bridge_available: bool = false
var _permission_pending: bool = false
var _device_request_active: bool = false
var _native_scan_busy: bool = false

func _ready() -> void:
	if OS.get_name() == "Android" and Engine.has_singleton(BRIDGE_SINGLETON):
		_bridge = Engine.get_singleton(BRIDGE_SINGLETON)
		_connect_bridge_signals()
		_bridge_available = bool(_bridge.call("initialize"))
		if not _bridge_available:
			push_warning("[AcousticManager] Native acoustic bridge failed to initialize.")
	else:
		push_warning("[AcousticManager] Android acoustic bridge unavailable; mock scans remain available.")
	print("[AcousticManager] Initialised — device_bridge=%s" % _bridge_available)

func has_device_provider() -> bool:
	return _bridge_available

func can_request_device_scan() -> bool:
	return _bridge_available and not _permission_pending and not _device_request_active and not _native_scan_busy

func current_source_label() -> String:
	match current_source:
		"REAL":
			return "REAL MICROPHONE MEASUREMENT"
		"MOCK":
			return "MOCK PROFILE — SIMULATED, NOT MEASURED"
		_:
			return "NO COMPLETED MEASUREMENT"

## Requests RECORD_AUDIO; the native permission callback starts the scan only
## after the user grants access. A denial never switches providers silently.
func request_microphone_permission() -> bool:
	if not _bridge_available:
		scan_failed.emit("PLUGIN_UNAVAILABLE", "Real microphone scanning is unavailable. Choose a mock profile to continue.")
		return false
	if not can_request_device_scan():
		scan_failed.emit("SCAN_BUSY", "A microphone permission request or scan is already active.")
		return false

	_permission_pending = true
	_device_request_active = true
	current_data = null
	current_source = "NONE"
	is_mock_mode = false
	var accepted := bool(_bridge.call("request_microphone_permission"))
	if not accepted:
		_permission_pending = false
		_device_request_active = false
		scan_failed.emit(
			"PERMISSION_REQUEST_FAILED",
			"The Android plugin could not start a microphone permission request."
		)
	return accepted

## Run a named development profile. Its provenance remains MOCK throughout.
func run_mock_scan(profile_key: String = active_mock_profile) -> void:
	if _permission_pending or (_native_scan_busy and _device_request_active):
		scan_failed.emit("SCAN_BUSY", "The microphone scan must finish or be denied before starting a mock scan.")
		return
	active_mock_profile = profile_key
	is_mock_mode = true
	current_source = "MOCK"
	scan_started.emit()
	_apply_mock_profile(profile_key)

## Load an already parsed contract dictionary with its origin stated explicitly.
## Returns false and emits an explicit error if the source, contract, or parsing is invalid.
func load_from_dict(payload: Dictionary, source: String) -> bool:
	if source != "REAL" and source != "MOCK":
		scan_failed.emit("INVALID_SOURCE", "Acoustic payload source must be explicitly REAL or MOCK.")
		return false
	current_data = null
	current_source = "NONE"
	is_mock_mode = false
	scan_started.emit()
	var validation_error := AcousticData.validation_error(payload)
	if not validation_error.is_empty():
		scan_failed.emit("CONTRACT_INVALID", validation_error)
		return false
	var data := AcousticData.new()
	if not data.from_dict(payload):
		scan_failed.emit("CONTRACT_INVALID", "Validated acoustic payload could not be loaded.")
		return false
	current_data = data
	if data.is_failed():
		if source == "MOCK":
			current_source = "MOCK"
			is_mock_mode = true
		scan_failed.emit(data.failure_reason, data.failure_message)
	else:
		current_source = source
		is_mock_mode = source == "MOCK"
		scan_completed.emit(data)
	return true

func get_current_data() -> AcousticData:
	if current_data == null:
		push_warning("[AcousticManager] No scan result is available; select a device scan or mock profile explicitly.")
	return current_data

func available_mock_profiles() -> Array[String]:
	return MockAcousticProvider.available_profiles()

func set_mock_profile(profile_key: String) -> void:
	active_mock_profile = profile_key
	is_mock_mode = true
	current_source = "MOCK"
	_apply_mock_profile(profile_key)
	mock_profile_changed.emit(profile_key)

func _connect_bridge_signals() -> void:
	var callbacks := {
		"scan_started": Callable(self, "_on_bridge_scan_started"),
		"scan_completed": Callable(self, "_on_bridge_scan_completed"),
		"scan_failed": Callable(self, "_on_bridge_scan_failed"),
		"permission_result": Callable(self, "_on_bridge_permission_result"),
		"scan_idle": Callable(self, "_on_bridge_scan_idle"),
	}
	for signal_name in callbacks:
		var callback: Callable = callbacks[signal_name]
		if _bridge.has_signal(signal_name) and not _bridge.is_connected(signal_name, callback):
			_bridge.connect(signal_name, callback)

func _on_bridge_permission_result(granted: bool) -> void:
	if not _permission_pending:
		permission_result.emit(granted)
		return
	if not granted:
		_permission_pending = false
		_device_request_active = false
		permission_result.emit(false)
		return
	_permission_pending = false
	permission_result.emit(true)
	if not bool(_bridge.call("start_scan")):
		_device_request_active = false
		scan_failed.emit(
			"SCAN_START_FAILED",
			"The Android plugin could not start the microphone scan."
		)

func _on_bridge_scan_started() -> void:
	if not _device_request_active:
		return
	_native_scan_busy = true
	native_scan_started.emit()
	scan_started.emit()

func _on_bridge_scan_completed(payload: String) -> void:
	if not _device_request_active:
		return
	var parser := JSON.new()
	if parser.parse(payload) != OK or typeof(parser.data) != TYPE_DICTIONARY:
		_finish_device_failure("INVALID_JSON", "The Android bridge returned malformed JSON.")
		return
	var data: Dictionary = parser.data
	var validation_error := AcousticData.validation_error(data)
	if not validation_error.is_empty():
		_finish_device_failure("CONTRACT_INVALID", validation_error)
		return
	var result := AcousticData.new()
	if not result.from_dict(data):
		_finish_device_failure("CONTRACT_INVALID", "The v1 payload could not be converted to acoustic data.")
		return
	if result.is_failed():
		_finish_device_failure(result.failure_reason, result.failure_message)
		return

	current_data = result
	current_source = "REAL"
	is_mock_mode = false
	_device_request_active = false
	scan_completed.emit(result)

func _on_bridge_scan_failed(reason: String, message: String) -> void:
	if reason != "SCAN_TIMEOUT" and reason != "SCAN_BUSY":
		_native_scan_busy = false
	_device_request_active = false
	_permission_pending = false
	scan_failed.emit(reason, message)

func _on_bridge_scan_idle() -> void:
	_native_scan_busy = false
	device_scan_idle.emit()

func _finish_device_failure(reason: String, message: String) -> void:
	_device_request_active = false
	scan_failed.emit(reason, message)

func _apply_mock_profile(profile_key: String) -> void:
	current_data = MockAcousticProvider.get_profile(profile_key)
	if current_data.is_failed():
		scan_failed.emit(current_data.failure_reason, current_data.failure_message)
	else:
		scan_completed.emit(current_data)
