## Controller for the guided mobile scan and explicitly identified mock preview.
extends Control

@onready var profile_option: OptionButton = $SafeArea/ScrollContainer/VBox/ProfileOptionButton
@onready var title_label: Label = $SafeArea/ScrollContainer/VBox/TitleLabel
@onready var instruction_panel: PanelContainer = $SafeArea/ScrollContainer/VBox/InstructionPanel
@onready var instruction_label: Label = $SafeArea/ScrollContainer/VBox/InstructionPanel/InstructionLabel
@onready var source_label: Label = $SafeArea/ScrollContainer/VBox/SourceLabel
@onready var status_label: Label = $SafeArea/ScrollContainer/VBox/StatusLabel
@onready var progress_bar: ProgressBar = $SafeArea/ScrollContainer/VBox/ProgressBar
@onready var result_panel: PanelContainer = $SafeArea/ScrollContainer/VBox/ResultPanel
@onready var result_heading: Label = $SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ResultHeading
@onready var category_label: Label = $SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/CategoryLabel
@onready var confidence_label: Label = $SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ConfidenceLabel
@onready var result_explanation: Label = $SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/ResultExplanationLabel
@onready var warnings_label: Label = $SafeArea/ScrollContainer/VBox/ResultPanel/ResultContent/WarningsLabel
@onready var device_scan_btn: Button = $SafeArea/ScrollContainer/VBox/DeviceScanButton
@onready var mock_scan_btn: Button = $SafeArea/ScrollContainer/VBox/ScanButton
@onready var start_btn: Button = $SafeArea/ScrollContainer/VBox/StartDungeonButton
@onready var back_btn: Button = $SafeArea/ScrollContainer/VBox/BackButton
@onready var inventory_icon_btn: Button = get_node_or_null("TopBar/InventoryIconButton")
@onready var inventory_count_badge: Label = get_node_or_null("TopBar/InventoryIconButton/CountBadge")
@onready var craft_icon_btn: Button = get_node_or_null("TopBar/CraftIconButton")
@onready var inventory_panel: PanelContainer = get_node_or_null("InventoryPanel")
@onready var crafting_panel: PanelContainer = get_node_or_null("CraftingPanel")

var _last_data: AcousticData = null
var _attempted_device_scan: bool = false
var _scan_in_progress: bool = false
var _device_retry_text: bool = false
var _progress_tween: Tween

func _ready() -> void:
	_apply_rpg_style()
	for key in AcousticManager.available_mock_profiles():
		profile_option.add_item(key.replace("_", " ").capitalize())
		profile_option.set_item_metadata(profile_option.item_count - 1, key)
	_select_profile_by_key("standard_room")

	device_scan_btn.pressed.connect(_on_device_scan_pressed)
	mock_scan_btn.pressed.connect(_on_mock_scan_pressed)
	start_btn.pressed.connect(_on_start_dungeon_pressed)
	back_btn.pressed.connect(_on_back_pressed)
	if inventory_icon_btn != null:
		inventory_icon_btn.pressed.connect(_toggle_inventory)
	if craft_icon_btn != null:
		craft_icon_btn.pressed.connect(_toggle_crafting)
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and not inv.inventory_changed.is_connected(_refresh_inventory_badge):
		inv.inventory_changed.connect(_refresh_inventory_badge)
	_refresh_inventory_badge()

	AcousticManager.scan_completed.connect(_on_scan_completed)
	AcousticManager.scan_failed.connect(_on_scan_failed)
	AcousticManager.scan_started.connect(_on_scan_started)
	AcousticManager.permission_result.connect(_on_permission_result)
	AcousticManager.device_scan_idle.connect(_on_device_scan_idle)

	if not AcousticManager.has_device_provider():
		status_label.text = "Android scanning is unavailable in this build. You can still preview simulated profiles."
	source_label.text = AcousticManager.current_source_label()
	_set_source_style(AcousticManager.current_source)
	_refresh_controls()

func _exit_tree() -> void:
	_stop_progress()
	if AcousticManager.scan_completed.is_connected(_on_scan_completed):
		AcousticManager.scan_completed.disconnect(_on_scan_completed)
	if AcousticManager.scan_failed.is_connected(_on_scan_failed):
		AcousticManager.scan_failed.disconnect(_on_scan_failed)
	if AcousticManager.scan_started.is_connected(_on_scan_started):
		AcousticManager.scan_started.disconnect(_on_scan_started)
	if AcousticManager.permission_result.is_connected(_on_permission_result):
		AcousticManager.permission_result.disconnect(_on_permission_result)
	if AcousticManager.device_scan_idle.is_connected(_on_device_scan_idle):
		AcousticManager.device_scan_idle.disconnect(_on_device_scan_idle)
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and inv.inventory_changed.is_connected(_refresh_inventory_badge):
		inv.inventory_changed.disconnect(_refresh_inventory_badge)

func _select_profile_by_key(key: String) -> void:
	for i in profile_option.item_count:
		if profile_option.get_item_metadata(i) == key:
			profile_option.select(i)
			return

func _on_device_scan_pressed() -> void:
	if _scan_in_progress:
		return
	if not AcousticManager.can_request_device_scan():
		status_label.text = "Android scanning is unavailable or still finishing. You can use the mock preview meanwhile."
		return

	_attempted_device_scan = true
	_device_retry_text = false
	_clear_previous_result()
	_set_scan_in_progress(true, "Requesting microphone permission. The scan starts only after you allow access.")
	source_label.text = "WAITING FOR PERMISSION — NO NEW RESULT"
	_set_source_style("NONE")
	AcousticManager.request_microphone_permission()

func _on_mock_scan_pressed() -> void:
	if _scan_in_progress:
		return
	var idx := profile_option.selected
	if idx < 0:
		_show_scan_failure("MOCK_PROFILE_MISSING", "Choose a simulated profile, then try again.", false)
		return
	var key := str(profile_option.get_item_metadata(idx))
	_attempted_device_scan = false
	_device_retry_text = false
	_clear_previous_result()
	_set_scan_in_progress(true, "Loading MOCK profile '%s'. This is simulated, not measured." % key)
	source_label.text = "MOCK PROFILE — SIMULATED, NOT MEASURED"
	_set_source_style("MOCK")
	AcousticManager.run_mock_scan(key)

func _on_scan_started() -> void:
	source_label.text = AcousticManager.current_source_label()
	_set_source_style(AcousticManager.current_source)
	if _attempted_device_scan:
		_set_scan_in_progress(true, "Listening for reflections from the Android microphone scan…")
	else:
		_set_scan_in_progress(true, "Preparing the selected MOCK preview…")

func _on_scan_completed(data: AcousticData) -> void:
	if data == null or data.is_failed():
		_show_scan_failure("INVALID_RESULT", "The scan did not produce a usable result. You can retry or use a mock preview.", _attempted_device_scan)
		return

	_last_data = data
	_scan_in_progress = false
	_stop_progress()
	_device_retry_text = false
	source_label.text = AcousticManager.current_source_label()
	_set_source_style(AcousticManager.current_source)
	status_label.text = "Scan complete. This gameplay profile will influence the generated dungeon."
	_show_gameplay_profile(data)
	result_panel.visible = true
	_refresh_controls()

func _on_scan_failed(reason: String, message: String) -> void:
	var is_device_scan := _attempted_device_scan
	var explanation := _friendly_failure(reason, message, is_device_scan)
	_show_scan_failure(reason, explanation, is_device_scan)

func _on_permission_result(granted: bool) -> void:
	if granted:
		status_label.text = "Permission granted. Starting the scan…"
		return

	_attempted_device_scan = true
	_device_retry_text = true
	_show_scan_failure(
		"PERMISSION_DENIED",
		"Microphone access was denied, so no real scan was made. You can try again or continue with a clearly marked mock preview.",
		true
	)

func _on_device_scan_idle() -> void:
	_refresh_controls()

func _on_start_dungeon_pressed() -> void:
	if _last_data == null or _last_data.is_failed():
		return
	var profile := DungeonProfile.from_acoustic_data(_last_data)
	GameManager.start_dungeon({"profile": profile})

func _on_back_pressed() -> void:
	GameManager.go_to_story_hub()

func _toggle_inventory() -> void:
	if _scan_in_progress:
		return
	if crafting_panel != null:
		crafting_panel.visible = false
	if inventory_panel != null:
		inventory_panel.toggle()

func _toggle_crafting() -> void:
	if _scan_in_progress:
		return
	if inventory_panel != null:
		inventory_panel.visible = false
	if crafting_panel != null:
		crafting_panel.toggle()

func _refresh_inventory_badge() -> void:
	if inventory_count_badge == null:
		return
	var total: int = 0
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null:
		for k in inv.items:
			total += int(inv.items[k])
		for k in inv.crafted_items:
			total += int(inv.crafted_items[k])
	inventory_count_badge.text = str(total)
	inventory_count_badge.visible = total > 0

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if inventory_panel != null and inventory_panel.visible:
			inventory_panel.visible = false
		elif crafting_panel != null and crafting_panel.visible:
			crafting_panel.visible = false
		else:
			GameManager.go_to_story_hub()

func _show_gameplay_profile(data: AcousticData) -> void:
	var interpretation := AcousticInterpreter.interpret(data)
	var category := str(interpretation.get("category_label", "Uncertain / Low-confidence"))
	var tier := str(interpretation.get("confidence_tier", "low")).capitalize()
	var score := float(interpretation.get("confidence_score", 0.0))
	var uncertain: bool = interpretation.get("category", AcousticInterpreter.CATEGORY_UNCERTAIN) == AcousticInterpreter.CATEGORY_UNCERTAIN

	result_heading.text = "GAMEPLAY CATEGORY"
	category_label.text = category
	confidence_label.text = "Confidence: %s (%d%%)" % [tier, roundi(score * 100.0)]
	if uncertain:
		result_explanation.text = "Echo unclear — continuing uses neutral generation settings."
		category_label.add_theme_color_override("font_color", Color(0.66, 0.36, 0.08))
	else:
		result_explanation.text = "Shapes dungeon layout and mood only; does not identify physical room dimensions."
		category_label.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)

	var notes := _friendly_warnings(data)
	warnings_label.text = "Signal note: " + "; ".join(notes) if not notes.is_empty() else ""
	warnings_label.visible = not notes.is_empty()

func _show_scan_failure(reason: String, explanation: String, is_device_scan: bool) -> void:
	_last_data = null
	_scan_in_progress = false
	_stop_progress()
	_device_retry_text = is_device_scan
	if is_device_scan:
		source_label.text = "ANDROID SCAN FAILED — NO RESULT"
		_set_source_style("FAILED")
		status_label.text = "No microphone result was used. Retry the Android scan or choose the simulated preview."
	else:
		source_label.text = "MOCK PREVIEW UNAVAILABLE"
		_set_source_style("MOCK")
		status_label.text = "The selected simulation did not load. Choose another profile or retry."
	result_heading.text = "SCAN NOT COMPLETE (%s)" % reason.replace("_", " ")
	category_label.text = "No gameplay category"
	category_label.add_theme_color_override("font_color", Color(0.68, 0.18, 0.14))
	confidence_label.text = "No result generated"
	result_explanation.text = explanation
	warnings_label.text = ""
	warnings_label.visible = false
	result_panel.visible = true
	_refresh_controls()

func _friendly_failure(reason: String, native_message: String, is_device_scan: bool) -> String:
	match reason:
		"PERMISSION_DENIED":
			return "Microphone access was denied. No real scan was made; retry permission or use a mock preview."
		"SCAN_TIMEOUT":
			return "The scan took too long. Wait briefly for the microphone to become available, then retry or use a mock preview."
		"SCAN_BUSY":
			return "Another scan is still finishing. Wait a moment, or use a mock preview."
		"INVALID_JSON", "CONTRACT_INVALID":
			return "The Android result could not be verified, so it was not used. Retry the scan or use a mock preview."
		"SILENT_MIC", "NO_REFLECTION":
			return "The microphone did not capture a usable reflection. Try again in a quieter setting, or use a mock preview."
		"HARDWARE_INIT_FAILED", "HARDWARE_UNSUPPORTED", "PLUGIN_UNAVAILABLE", "PERMISSION_REQUEST_FAILED", "SCAN_START_FAILED":
			return "Android audio scanning could not start on this device. You can retry or use a mock preview."
		_:
			if native_message.strip_edges().is_empty():
				return "The scan could not be completed. You can retry or use a mock preview."
			if is_device_scan:
				return "The scan could not be completed. %s" % native_message
			return "The selected mock preview could not be loaded."

func _friendly_warnings(data: AcousticData) -> Array[String]:
	var notes: Array[String] = []
	if data.clipping_percent > 1.0:
		notes.append("microphone input may have been distorted")
	for warning in data.warnings:
		if notes.size() >= 2:
			break
		var normalized := warning.to_lower()
		if normalized.contains("clip"):
			notes.append("microphone input may have been distorted")
		elif normalized.contains("decay") or normalized.contains("reflection"):
			notes.append("the reflection was too weak to interpret confidently")
		elif normalized.contains("peak"):
			notes.append("the sound was detected too soon to separate its reflection")
		elif normalized.contains("recording") or normalized.contains("tail"):
			notes.append("the listening window may have ended too early")
		else:
			notes.append("signal quality was reduced")
		if notes.size() >= 2:
			break
	if data.peak_is_at_start and not notes.has("the sound was detected too soon to separate its reflection"):
		notes.append("the sound was detected too soon to separate its reflection")
	if data.rt60_clipped and not notes.has("the listening window may have ended too early"):
		notes.append("the listening window may have ended too early")
	if data.rt60_status != "reliable" and notes.is_empty():
		notes.append("the response was not reliable enough for a confident profile")
	if data.warnings.size() > notes.size() and notes.size() < 2:
		notes.append("additional signal warnings were omitted")
	var visible_notes: Array[String] = []
	for index in range(mini(notes.size(), 2)):
		visible_notes.append(notes[index])
	return visible_notes

func _clear_previous_result() -> void:
	_last_data = null
	result_panel.visible = false
	warnings_label.text = ""

func _set_scan_in_progress(in_progress: bool, message: String) -> void:
	_scan_in_progress = in_progress
	status_label.text = message
	if in_progress:
		if inventory_panel != null:
			inventory_panel.visible = false
		if crafting_panel != null:
			crafting_panel.visible = false
		progress_bar.visible = true
		if _progress_tween == null or not _progress_tween.is_running():
			progress_bar.value = 0.0
			_progress_tween = create_tween().set_loops()
			_progress_tween.tween_property(progress_bar, "value", 100.0, 0.8)
			_progress_tween.tween_property(progress_bar, "value", 0.0, 0.8)
	else:
		_stop_progress()
	_refresh_controls()

func _stop_progress() -> void:
	if _progress_tween != null:
		_progress_tween.kill()
		_progress_tween = null
	progress_bar.value = 0.0
	progress_bar.visible = false

func _refresh_controls() -> void:
	device_scan_btn.disabled = _scan_in_progress or not AcousticManager.can_request_device_scan()
	mock_scan_btn.disabled = _scan_in_progress
	profile_option.disabled = _scan_in_progress
	if inventory_icon_btn != null:
		inventory_icon_btn.disabled = _scan_in_progress
	if craft_icon_btn != null:
		craft_icon_btn.disabled = _scan_in_progress
	start_btn.disabled = _scan_in_progress or _last_data == null or _last_data.is_failed()
	device_scan_btn.text = "Android Scan Unavailable" if not AcousticManager.has_device_provider() else ("Retry Android Scan" if _device_retry_text else "Scan With Microphone")
	mock_scan_btn.text = "Run MOCK Preview (Simulated)"

func _set_source_style(source: String) -> void:
	var color := RPGTheme.COLOR_GOLD
	if source == "REAL":
		color = RPGTheme.COLOR_ECHO_CYAN
	elif source == "FAILED":
		color = RPGTheme.COLOR_DANGER
	source_label.add_theme_color_override("font_color", color)

func _apply_rpg_style() -> void:
	RPGTheme.apply_to(self)
	RPGTheme.add_dungeon_backdrop(self, Color(0.28, 0.34, 0.44, 1.0))

	if title_label != null:
		title_label.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		title_label.add_theme_color_override("font_outline_color", RPGTheme.COLOR_WOOD_DARK)
		title_label.add_theme_constant_override("outline_size", 4)

	if instruction_panel != null:
		instruction_panel.add_theme_stylebox_override("panel", RPGTheme.create_parchment_panel_style(22.0, 18.0))
	if instruction_label != null:
		instruction_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
		instruction_label.add_theme_constant_override("outline_size", 0)

	if result_panel != null:
		result_panel.add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(22.0, 18.0))
	for lbl in [result_heading, confidence_label, result_explanation, warnings_label]:
		if lbl != null:
			lbl.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
			lbl.add_theme_constant_override("outline_size", 0)
	if category_label != null:
		category_label.add_theme_constant_override("outline_size", 0)
	if warnings_label != null:
		warnings_label.add_theme_color_override("font_color", Color(0.58, 0.28, 0.08))
	if inventory_icon_btn != null:
		RPGTheme.apply_icon_button_style(inventory_icon_btn)
		inventory_icon_btn.icon = RPGTheme.get_inventory_icon()
	if inventory_count_badge != null:
		inventory_count_badge.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		inventory_count_badge.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.04, 0.95))
		inventory_count_badge.add_theme_constant_override("outline_size", 3)
	if craft_icon_btn != null:
		RPGTheme.apply_icon_button_style(craft_icon_btn)
		craft_icon_btn.icon = RPGTheme.get_craft_anvil_icon()
