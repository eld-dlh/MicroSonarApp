## IntroScene.gd
## Two-phase intro:
## 1) Black-screen Chronicle prologue with centered text & voice-over.
## 2) Dark pause -> slow fade-in reveal of the Blacksmith scene & DialogueBox.
class_name IntroScene
extends Control

const INTRO_FLAG_PATH: String = "user://intro_seen.cfg"

@export var chars_per_second: float = 36.0
@export var dark_pause_seconds: float = 0.85
@export var reveal_duration_seconds: float = 1.8

@onready var previous_stage: Control = $PreviousStage
@onready var chapter_label: Label = $PreviousStage/CenterVBox/ChapterLabel
@onready var title_label: Label = $PreviousStage/CenterVBox/TitleLabel
@onready var portrait_frame: PanelContainer = $PreviousStage/CenterVBox/PortraitFrame
@onready var hero_portrait: TextureRect = $PreviousStage/CenterVBox/PortraitFrame/HeroPortrait
@onready var dialogue_box: DialogueBox = $PreviousStage/DialogueBox

@onready var chronicle_layer: Control = $ChronicleLayer
@onready var speaker_label: Label = $ChronicleLayer/TextContainer/TextVBox/SpeakerLabel
@onready var story_text_label: Label = $ChronicleLayer/TextContainer/TextVBox/StoryTextLabel
@onready var hint_label: Label = $ChronicleLayer/HintLabel
@onready var skip_button: Button = $SkipButton

var _voice_player: AudioStreamPlayer
var _chronicle_lines: Array[Dictionary] = []
var _blacksmith_lines: Array[Dictionary] = []
var _index: int = 0
var _full_text: String = ""
var _visible_chars: float = 0.0
var _is_typing: bool = false
var _in_chronicle: bool = true
var _is_transitioning: bool = false
var _fade_tween: Tween

static func has_seen_intro() -> bool:
	return FileAccess.file_exists(INTRO_FLAG_PATH)

static func mark_intro_seen() -> void:
	var file := FileAccess.open(INTRO_FLAG_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string("seen=true\n")
		file.close()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var rpg_font: Font = RPGTheme.get_font()

	_setup_previous_stage(rpg_font)
	_setup_chronicle_layer(rpg_font)

	if skip_button != null:
		if rpg_font != null:
			skip_button.add_theme_font_override("font", rpg_font)
		skip_button.add_theme_color_override("font_color", Color(0.75, 0.72, 0.64, 0.7))
		skip_button.pressed.connect(_finish_intro)

	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "IntroVoicePlayer"
	_voice_player.bus = "SFX"
	add_child(_voice_player)

	dialogue_box.line_started.connect(_on_dialogue_line_started)
	dialogue_box.dialogue_finished.connect(_finish_intro)

	var all_lines: Array[Dictionary] = StoryProgression.get_intro_dialogue()
	if all_lines.is_empty():
		all_lines = [
			{"speaker": "Blacksmith", "portrait": "hero", "text": "My anvil is cold. One pulse from my Resonance Hammer maps the vaults below."},
			{"speaker": "Blacksmith", "portrait": "hero", "text": "Let us gather the ores and forge the gear our heroes need."}
		]

	_split_lines(all_lines)

	if not _chronicle_lines.is_empty():
		_in_chronicle = true
		_index = 0
		_show_chronicle_line()
	else:
		_in_chronicle = false
		chronicle_layer.visible = false
		_reveal_previous_stage(true)

func _setup_previous_stage(rpg_font: Font) -> void:
	RPGTheme.apply_to(previous_stage)
	RPGTheme.add_dungeon_backdrop(previous_stage, Color(0.26, 0.30, 0.42, 1.0))
	previous_stage.visible = false
	previous_stage.modulate.a = 0.0

	if chapter_label != null:
		if rpg_font != null:
			chapter_label.add_theme_font_override("font", rpg_font)
		chapter_label.add_theme_color_override("font_color", RPGTheme.COLOR_ECHO_CYAN)
	if title_label != null:
		if rpg_font != null:
			title_label.add_theme_font_override("font", rpg_font)
		title_label.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		title_label.add_theme_color_override("font_outline_color", RPGTheme.COLOR_WOOD_DARK)
		title_label.add_theme_constant_override("outline_size", 4)
	if portrait_frame != null:
		portrait_frame.add_theme_stylebox_override("panel", RPGTheme.create_parchment_panel_style(16.0, 16.0))
	if hero_portrait != null:
		hero_portrait.texture = RPGTheme.get_hero_portrait(true)

func _setup_chronicle_layer(rpg_font: Font) -> void:
	if speaker_label != null:
		if rpg_font != null:
			speaker_label.add_theme_font_override("font", rpg_font)
		speaker_label.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		speaker_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
		speaker_label.add_theme_constant_override("shadow_offset_x", 2)
		speaker_label.add_theme_constant_override("shadow_offset_y", 2)
	if story_text_label != null:
		if rpg_font != null:
			story_text_label.add_theme_font_override("font", rpg_font)
		story_text_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
		story_text_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
		story_text_label.add_theme_constant_override("shadow_offset_x", 3)
		story_text_label.add_theme_constant_override("shadow_offset_y", 3)
		story_text_label.add_theme_constant_override("line_spacing", 14)
	if hint_label != null:
		if rpg_font != null:
			hint_label.add_theme_font_override("font", rpg_font)
		hint_label.add_theme_color_override("font_color", Color(0.75, 0.72, 0.64, 0.75))

func _split_lines(all_lines: Array[Dictionary]) -> void:
	_chronicle_lines.clear()
	_blacksmith_lines.clear()
	var reached_speaker := false
	for entry in all_lines:
		var speaker := str(entry.get("speaker", "")).to_lower()
		if not reached_speaker and speaker == "chronicle":
			_chronicle_lines.append(entry)
		else:
			reached_speaker = true
			_blacksmith_lines.append(entry)

func _process(delta: float) -> void:
	if not _in_chronicle or not _is_typing:
		return
	_visible_chars += chars_per_second * delta
	var count := int(_visible_chars)
	if count >= _full_text.length():
		story_text_label.visible_characters = -1
		_is_typing = false
		_update_hint()
	else:
		story_text_label.visible_characters = count

func _gui_input(event: InputEvent) -> void:
	if not _in_chronicle or _is_transitioning:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_advance_chronicle()
	elif event is InputEventScreenTouch and event.pressed:
		_advance_chronicle()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_finish_intro()
		get_viewport().set_input_as_handled()
		return
	if _in_chronicle and not _is_transitioning and event.is_action_pressed("ui_accept"):
		_advance_chronicle()
		get_viewport().set_input_as_handled()

func _show_chronicle_line() -> void:
	var entry: Dictionary = _chronicle_lines[_index]
	var speaker := str(entry.get("speaker", "")).to_upper()
	_full_text = str(entry.get("text", ""))

	speaker_label.text = ("— %s —" % speaker) if not speaker.is_empty() else ""
	speaker_label.visible = not speaker.is_empty()

	story_text_label.text = _full_text
	story_text_label.visible_characters = 0
	_visible_chars = 0.0
	_is_typing = true
	_update_hint()

	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	story_text_label.modulate.a = 0.0
	speaker_label.modulate.a = 0.0
	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	_fade_tween.tween_property(speaker_label, "modulate:a", 1.0, 0.35)
	_fade_tween.tween_property(story_text_label, "modulate:a", 1.0, 0.35)

	_play_voice(str(entry.get("voice", "")))

func _update_hint() -> void:
	if hint_label == null:
		return
	if _is_typing:
		hint_label.text = "Tap anywhere to reveal"
	else:
		hint_label.text = "Tap anywhere to continue"

func _advance_chronicle() -> void:
	if _is_typing:
		story_text_label.visible_characters = -1
		_is_typing = false
		_update_hint()
		return

	_index += 1
	if _index >= _chronicle_lines.size():
		_start_dark_transition()
		return
	_show_chronicle_line()

func _start_dark_transition() -> void:
	_in_chronicle = false
	_is_transitioning = true
	if _voice_player != null:
		_voice_player.stop()

	if _blacksmith_lines.is_empty():
		_finish_intro()
		return

	# Fade out Chronicle text to pure dark screen, pause, then slowly reveal PreviousStage.
	var tween := create_tween()
	tween.tween_property(chronicle_layer, "modulate:a", 0.0, 0.35)
	tween.tween_callback(func() -> void:
		chronicle_layer.visible = false
	)
	tween.tween_interval(dark_pause_seconds)
	tween.tween_callback(func() -> void:
		_reveal_previous_stage(false)
	)

func _reveal_previous_stage(immediate: bool) -> void:
	previous_stage.visible = true
	if immediate:
		previous_stage.modulate.a = 1.0
		_is_transitioning = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		dialogue_box.start_dialogue(_blacksmith_lines)
		return

	previous_stage.modulate.a = 0.0
	var reveal_tween := create_tween()
	reveal_tween.tween_property(previous_stage, "modulate:a", 1.0, reveal_duration_seconds)\
		.set_trans(Tween.TRANS_SINE)\
		.set_ease(Tween.EASE_IN_OUT)
	reveal_tween.tween_callback(func() -> void:
		_is_transitioning = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		dialogue_box.start_dialogue(_blacksmith_lines)
	)

func _on_dialogue_line_started(_index_val: int, entry: Dictionary) -> void:
	_play_voice(str(entry.get("voice", "")))

func _play_voice(raw_path: String) -> void:
	if _voice_player == null:
		return
	_voice_player.stop()
	var voice_path := _resolve_voice_path(raw_path)
	if voice_path.is_empty():
		return
	var stream := ResourceLoader.load(voice_path)
	if stream is AudioStream:
		_voice_player.stream = stream
		_voice_player.play()

func _resolve_voice_path(path: String) -> String:
	if path.is_empty():
		return ""
	if ResourceLoader.exists(path):
		return path
	var base := path.get_basename()
	for ext in ["mp3", "ogg", "wav"]:
		var candidate := "%s.%s" % [base, ext]
		if ResourceLoader.exists(candidate):
			return candidate
	return ""

func _finish_intro() -> void:
	if _voice_player != null:
		_voice_player.stop()
	mark_intro_seen()
	GameManager.go_to_scan_screen()
