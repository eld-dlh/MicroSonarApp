## HUD.gd
## In-dungeon HUD controller. Updates labels from AcousticManager data.
extends Control

@onready var env_label: Label = $TopBar/EnvironmentLabel
@onready var rt60_label: Label = $TopBar/RT60Label

func _ready() -> void:
	var data: AcousticData = AcousticManager.get_current_data()
	_update_labels(data)
	AcousticManager.scan_completed.connect(_on_scan_completed)

func _on_scan_completed(data: AcousticData) -> void:
	_update_labels(data)

func _update_labels(data: AcousticData) -> void:
	if data == null or not data.is_valid():
		env_label.text = "Environment: Unknown"
		rt60_label.text = "RT60: —"
		return
	env_label.text = "Env: %s" % data.environment_tier
	rt60_label.text = "RT60: %.2f s" % data.rt60_seconds
