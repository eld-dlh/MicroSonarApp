@tool
extends EditorPlugin

var _android_export: EditorExportPlugin

func _enter_tree() -> void:
	_android_export = AndroidBridgeExport.new()
	add_export_plugin(_android_export)

func _exit_tree() -> void:
	if _android_export != null:
		remove_export_plugin(_android_export)
		_android_export = null

class AndroidBridgeExport extends EditorExportPlugin:
	const PLUGIN_NAME := "MicroSonarAcousticBridge"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_name() -> String:
		return PLUGIN_NAME

	func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var variant := "debug" if debug else "release"
		return PackedStringArray([
			"MicroSonarAcousticBridge/bin/%s/MicroSonarAcousticBridge-%s.aar" % [variant, variant],
			"MicroSonarAcousticBridge/bin/%s/MicroSonarAcousticCore-%s.aar" % [variant, variant],
		])

	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"com.microsoft.onnxruntime:onnxruntime-android:1.17.0",
			"org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1",
			"com.github.wendykierp:JTransforms:3.1",
		])

	func _get_android_dependencies_maven_repos(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["https://jitpack.io"])
