## ScanScreenUI.gd
## Controller for ScanScreen.tscn.
## Populates the profile picker from MockAcousticProvider, runs mock scans,
## shows results, and launches the dungeon when ready.
extends Control

@onready var profile_option: OptionButton = $VBox/ProfileOptionButton
@onready var status_label: Label = $VBox/StatusLabel
@onready var result_panel: PanelContainer = $VBox/ResultPanel
@onready var result_label: Label = $VBox/ResultPanel/ResultLabel
@onready var start_btn: Button = $VBox/ButtonRow/StartDungeonButton

var _last_data: AcousticData = null

func _ready() -> void:
	# Populate the profile dropdown
	var profiles: Array[String] = AcousticManager.available_mock_profiles()
	profile_option.clear()
	for key in profiles:
		profile_option.add_item(key.replace("_", " ").capitalize())
		# Store key as metadata on the item index
		profile_option.set_item_metadata(profile_option.item_count - 1, key)

	# Default selection
	_select_profile_by_key("standard_room")

	$VBox/ButtonRow/ScanButton.pressed.connect(_on_scan_pressed)
	start_btn.pressed.connect(_on_start_dungeon_pressed)
	$VBox/BackButton.pressed.connect(_on_back_pressed)

	AcousticManager.scan_completed.connect(_on_scan_completed)
	AcousticManager.scan_failed.connect(_on_scan_failed)

func _select_profile_by_key(key: String) -> void:
	for i in profile_option.item_count:
		if profile_option.get_item_metadata(i) == key:
			profile_option.select(i)
			return

func _on_scan_pressed() -> void:
	var idx: int = profile_option.selected
	var key: String = str(profile_option.get_item_metadata(idx))
	status_label.text = "Scanning with profile: '%s'…" % key
	start_btn.disabled = true
	result_panel.visible = false
	AcousticManager.run_mock_scan(key)

func _on_scan_completed(data: AcousticData) -> void:
	_last_data = data
	status_label.text = "Scan complete."
	result_label.text = AcousticInterpreter.environment_description(data)
	result_panel.visible = true
	start_btn.disabled = false

func _on_scan_failed(reason: String, message: String) -> void:
	_last_data = AcousticManager.get_current_data()
	status_label.text = "Scan failed: %s" % reason
	result_label.text = message
	result_panel.visible = true
	# Allow entering with fallback defaults
	start_btn.disabled = false

func _on_start_dungeon_pressed() -> void:
	var data: AcousticData = _last_data if _last_data != null else AcousticManager.get_current_data()
	var profile := DungeonProfile.from_acoustic_data(data)
	GameManager.start_dungeon({"profile": profile})

func _on_back_pressed() -> void:
	GameManager.go_to_main_menu()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameManager.go_to_main_menu()
