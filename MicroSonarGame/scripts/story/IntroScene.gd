## IntroScene.gd
## Plays the data-driven story intro before transitioning to ScanScreen.
class_name IntroScene
extends Control

const INTRO_FLAG_PATH: String = "user://intro_seen.cfg"

@onready var chapter_label: Label = $CenterVBox/ChapterLabel
@onready var title_label: Label = $CenterVBox/TitleLabel
@onready var portrait_frame: PanelContainer = $CenterVBox/PortraitFrame
@onready var hero_portrait: TextureRect = $CenterVBox/PortraitFrame/HeroPortrait
@onready var dialogue_box: DialogueBox = $DialogueBox

static func has_seen_intro() -> bool:
	return FileAccess.file_exists(INTRO_FLAG_PATH)

static func mark_intro_seen() -> void:
	var file := FileAccess.open(INTRO_FLAG_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string("seen=true\n")
		file.close()

func _ready() -> void:
	RPGTheme.apply_to(self)
	RPGTheme.add_dungeon_backdrop(self, Color(0.26, 0.30, 0.42, 1.0))

	if chapter_label != null:
		chapter_label.add_theme_color_override("font_color", RPGTheme.COLOR_ECHO_CYAN)
	if title_label != null:
		title_label.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		title_label.add_theme_color_override("font_outline_color", RPGTheme.COLOR_WOOD_DARK)
		title_label.add_theme_constant_override("outline_size", 4)
	if portrait_frame != null:
		portrait_frame.add_theme_stylebox_override("panel", RPGTheme.create_parchment_panel_style(16.0, 16.0))
	if hero_portrait != null:
		hero_portrait.texture = RPGTheme.get_hero_portrait(true)

	dialogue_box.dialogue_finished.connect(_on_intro_finished)
	var lines: Array[Dictionary] = StoryProgression.get_intro_dialogue()
	if lines.is_empty():
		lines = [
			{"speaker": "Echo Seeker", "portrait": "hero", "text": "The caverns answer every sound. My Resonator turns echoes into maps."},
			{"speaker": "Echo Seeker", "portrait": "hero", "text": "Let us sound this chamber and step into the depths."}
		]
	dialogue_box.start_dialogue(lines)

func _on_intro_finished() -> void:
	mark_intro_seen()
	GameManager.go_to_scan_screen()
