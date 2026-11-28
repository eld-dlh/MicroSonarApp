## PauseMenu.gd
## Pause overlay controller.
extends Control

func _ready() -> void:
	$VBox/ResumeButton.pressed.connect(_on_resume)
	$VBox/MainMenuButton.pressed.connect(_on_main_menu)
	GameManager.game_paused.connect(_on_game_paused)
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
