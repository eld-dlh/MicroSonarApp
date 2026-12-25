## PauseMenu.gd
## Pause overlay controller with pixel-art RPG styling.
extends Control

@onready var panel: PanelContainer = $Panel
@onready var mute_button: CheckButton = $VBox/MuteAudioButton
@onready var master_slider: HSlider = $VBox/MasterVolumeSlider
@onready var sfx_slider: HSlider = $VBox/SfxVolumeSlider
@onready var ambience_slider: HSlider = $VBox/AmbienceVolumeSlider

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	RPGTheme.apply_to(self)
	if panel != null:
		panel.add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(24.0, 24.0))
	for child in $VBox.get_children():
		if child is Label:
			(child as Label).add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
			(child as Label).add_theme_constant_override("outline_size", 0)

	$VBox/ResumeButton.pressed.connect(_on_resume)
	$VBox/MainMenuButton.pressed.connect(_on_main_menu)
	GameManager.game_paused.connect(_on_game_paused)
	mute_button.button_pressed = AudioManager.is_muted
	master_slider.value = AudioManager.master_volume
	sfx_slider.value = AudioManager.sfx_volume
	ambience_slider.value = AudioManager.ambience_volume
	mute_button.toggled.connect(AudioManager.set_muted)
	master_slider.value_changed.connect(AudioManager.set_master_volume)
	sfx_slider.value_changed.connect(AudioManager.set_sfx_volume)
	ambience_slider.value_changed.connect(AudioManager.set_ambience_volume)
	visible = false

func _on_game_paused(is_paused: bool) -> void:
	visible = is_paused

func _on_resume() -> void:
	GameManager.toggle_pause()

func _on_main_menu() -> void:
	get_tree().paused = false
	GameManager.go_to_main_menu()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameManager.toggle_pause()
