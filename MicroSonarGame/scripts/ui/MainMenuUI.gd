## MainMenuUI.gd
## Controller for MainMenu.tscn with pixel-art RPG theming.
extends Control

@onready var menu_card: PanelContainer = $MenuCard
@onready var hero_emblem: TextureRect = $VBox/PortraitRow/HeroEmblem
@onready var title_label: Label = $VBox/TitleLabel
@onready var subtitle_label: Label = $VBox/SubtitleLabel

func _ready() -> void:
	RPGTheme.apply_to(self)
	RPGTheme.add_dungeon_backdrop(self, Color(0.32, 0.36, 0.44, 1.0))

	if menu_card != null:
		menu_card.add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(28.0, 28.0))
	if hero_emblem != null:
		hero_emblem.texture = RPGTheme.get_hero_portrait(true)
	if title_label != null:
		title_label.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		title_label.add_theme_color_override("font_outline_color", RPGTheme.COLOR_GOLD)
		title_label.add_theme_constant_override("outline_size", 4)
	if subtitle_label != null:
		subtitle_label.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
		subtitle_label.add_theme_constant_override("outline_size", 0)

	$VBox/PlayButton.pressed.connect(_on_play_pressed)
	$VBox/QuickPlayButton.pressed.connect(_on_quick_play_pressed)
	$VBox/QuitButton.pressed.connect(_on_quit_pressed)

func _on_play_pressed() -> void:
	if not IntroScene.has_seen_intro() and ResourceLoader.exists("res://scenes/IntroScene.tscn"):
		get_tree().change_scene_to_file("res://scenes/IntroScene.tscn")
	else:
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
