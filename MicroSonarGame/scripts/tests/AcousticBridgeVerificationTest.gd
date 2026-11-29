## Headless checks for the native payload contract boundary.
## Run with Godot 4.7.2: --headless --path <project> --script res://scripts/tests/AcousticBridgeVerificationTest.gd
extends SceneTree

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var file := FileAccess.open("res://data/acoustic_profiles.json", FileAccess.READ)
	_assert(file != null, "Mock contract profiles should be available")
	if file == null:
		_finish()
		return

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	_assert(typeof(parsed) == TYPE_DICTIONARY, "Mock profile JSON should have an object root")
	if typeof(parsed) != TYPE_DICTIONARY:
		_finish()
		return

	var profiles: Dictionary = parsed.get("profiles", {})
	for key in profiles:
		_assert(
			AcousticData.validation_error(profiles[key]).is_empty(),
			"Mock profile '%s' should satisfy contract v1.0.0" % key
		)

	var manager: Object = load("res://scripts/managers/AcousticManager.gd").new()
	_assert(manager.call("get_current_data") == null, "Missing scan data must not silently return a mock profile")
	var standard_mock: Dictionary = profiles["standard_room"].duplicate(true)
	_assert(not manager.call("load_from_dict", standard_mock, ""), "Dictionary loads must require an explicit source")
	_assert(manager.call("load_from_dict", standard_mock, "MOCK"), "An explicitly marked mock payload should load")
	_assert(manager.get("current_source") == "MOCK", "Mock payload provenance must remain MOCK")
	_assert(bool(manager.get("is_mock_mode")), "Mock payload provenance must keep mock mode enabled")
	manager.free()

	var valid: Dictionary = profiles.get("standard_room", {}).duplicate(true)
	var invalid_version := valid.duplicate(true)
	invalid_version["contract_version"] = "2.0.0"
	_assert(not AcousticData.validation_error(invalid_version).is_empty(), "Unsupported major contract versions must fail")

	var invalid_measurement := valid.duplicate(true)
	invalid_measurement["signal_quality"]["mic_peak_amplitude"] = "loud"
	_assert(not AcousticData.validation_error(invalid_measurement).is_empty(), "Wrong measurement types must fail")

	var extra_field := valid.duplicate(true)
	extra_field["game_profile"]["unexpected"] = true
	_assert(not AcousticData.validation_error(extra_field).is_empty(), "Unknown nested fields must fail")
	_finish()

func _assert(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		printerr("[FAIL] %s" % message)

func _finish() -> void:
	if _failures.is_empty():
		print("[PASS] %d acoustic bridge checks passed." % _checks)
		quit(0)
	else:
		printerr("[FAIL] %d of %d acoustic bridge checks failed." % [_failures.size(), _checks])
		quit(1)
