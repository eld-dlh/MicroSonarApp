## MainMenuUI.gd
## Controller for MainMenu.tscn.
extends Control

func _ready() -> void:
	$VBox/PlayButton.pressed.connect(_on_play_pressed)
	$VBox/QuickPlayButton.pressed.connect(_on_quick_play_pressed)
	$VBox/QuitButton.pressed.connect(_on_quit_pressed)

func _on_play_pressed() -> void:
	GameManager.go_to_scan_screen()

func _on_quick_play_pressed() -> void:
	# Use default mock profile and go straight to dungeon
	AcousticManager.run_mock_scan("standard_room")
	var data: AcousticData = AcousticManager.get_current_data()
	if data == null:
		push_error("[MainMenuUI] The explicit quick-play mock profile could not be loaded.")
		return
	var profile := DungeonProfile.from_acoustic_data(data)
	GameManager.start_dungeon({"profile": profile})

func _on_quit_pressed() -> void:
	GameManager.quit_game()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameManager.quit_game()
