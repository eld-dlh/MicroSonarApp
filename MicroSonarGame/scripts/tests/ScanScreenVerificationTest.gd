## Headless checks for scan-screen states and result provenance.
## Run with Godot 4.7.2: --headless --path <project> --script res://scripts/tests/ScanScreenVerificationTest.gd
extends SceneTree

var _failures: Array[String] = []
var _checks: int = 0
var _screen: Control

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_screen = load("res://scenes/ScanScreen.tscn").instantiate()
	root.add_child(_screen)
	await process_frame

	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/InstructionPanel/InstructionLabel").text.contains("reflections"), "Initial instructions should explain the emitted sound and reflections")
	_assert(not _screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel").visible, "Results should be hidden before a scan")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/StartDungeonButton").disabled, "Continue should remain disabled before a result")

	_screen.call("_on_mock_scan_pressed")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/SourceLabel").text.contains("MOCK"), "Mock result should be visibly identified as simulated")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/CategoryLabel").text == "Dampened", "A normal profile should show its interpreted gameplay category")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ConfidenceLabel").text.contains("High"), "The result should show a confidence tier")
	_assert(not _screen.get_node("SafeArea/ScrollContainer/VBox/StartDungeonButton").disabled, "A normal mock result should allow continuing")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ResultExplanationLabel").text.contains("does not identify physical room dimensions"), "The result should explicitly avoid presenting physical dimensions as known")

	var acoustic_mgr: Node = root.get_node_or_null("AcousticManager")
	_assert(acoustic_mgr != null, "AcousticManager autoload is missing")

	acoustic_mgr.current_source = "REAL"
	_screen.call("_on_scan_completed", MockAcousticProvider.get_profile("standard_room"))
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/SourceLabel").text.contains("REAL"), "A real result should be labeled as a microphone measurement")

	acoustic_mgr.current_source = "MOCK"
	acoustic_mgr.run_mock_scan("uncertain")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/CategoryLabel").text.contains("Uncertain"), "An unreliable scan should show the neutral fallback category")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ResultExplanationLabel").text.contains("neutral generation settings"), "An unreliable result should explain the neutral dungeon fallback")
	_assert(not _screen.get_node("SafeArea/ScrollContainer/VBox/StartDungeonButton").disabled, "An unreliable success should still allow entry with neutral settings")

	_screen.set("_attempted_device_scan", true)
	_screen.call("_on_scan_failed", "NO_REFLECTION", "No usable reflection.")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/SourceLabel").text.contains("ANDROID SCAN FAILED"), "A failed Android scan should be distinguished from mock data")
	_assert(not _screen.get_node("SafeArea/ScrollContainer/VBox/ScanButton").disabled, "The mock fallback should remain available after an Android failure")

	_screen.set("_attempted_device_scan", false)
	acoustic_mgr.run_mock_scan("failed_scan")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/SourceLabel").text.contains("MOCK"), "Failed mock data should not be presented as a real result")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ResultHeading").text.contains("SCAN NOT COMPLETE"), "Failed scans should show a retry state")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/StartDungeonButton").disabled, "Failed scans must not enable dungeon entry")
	_assert(not _screen.get_node("SafeArea/ScrollContainer/VBox/ScanButton").disabled, "Mock fallback should remain available after failure")

	acoustic_mgr.set("_permission_pending", true)
	acoustic_mgr.set("_device_request_active", true)
	acoustic_mgr.call("_on_bridge_permission_result", false)
	_assert(not acoustic_mgr.get("_permission_pending"), "Permission denial should clear the pending request before updating the screen")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ResultHeading").text.contains("PERMISSION DENIED"), "Permission denial should have a distinct state")
	_assert(not _screen.get_node("SafeArea/ScrollContainer/VBox/ScanButton").disabled, "Mock fallback should remain available after permission denial")

	_screen.call("_set_scan_in_progress", true, "Testing progress")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ProgressBar").visible, "A running scan should display progress")
	_assert(_screen.get_node("SafeArea/ScrollContainer/VBox/ScanButton").disabled, "A running scan should prevent duplicate mock requests")
	_screen.call("_set_scan_in_progress", false, "")
	_assert(not _screen.get_node("SafeArea/ScrollContainer/VBox/ProgressBar").visible, "Progress should hide when scanning stops")

	_screen.queue_free()
	await process_frame
	_finish()

func _assert(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		printerr("[FAIL] %s" % message)

func _finish() -> void:
	if _failures.is_empty():
		print("[PASS] %d scan-screen checks passed." % _checks)
		quit(0)
	else:
		printerr("[FAIL] %d of %d scan-screen checks failed." % [_failures.size(), _checks])
		quit(1)
