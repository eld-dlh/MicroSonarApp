## HUD.gd
## Standalone in-dungeon HUD controller styled with RPGTheme and character_panel.png.
extends Control

@onready var env_label: Label = $TopBar/EnvironmentLabel
@onready var rt60_label: Label = $TopBar/RT60Label

func _ready() -> void:
	RPGTheme.apply_to(self)
	var data: AcousticData = AcousticManager.get_current_data()
	_update_labels(data)
	AcousticManager.scan_completed.connect(_on_scan_completed)

func _on_scan_completed(data: AcousticData) -> void:
	_update_labels(data)

func _update_labels(data: AcousticData) -> void:
	if data == null or not data.is_valid():
		env_label.text = "Echo: Unknown"
		rt60_label.text = "RT60: —"
		return
	env_label.text = "Echo: %s" % data.environment_tier
	rt60_label.text = "RT60: %.2f s" % data.rt60_seconds
