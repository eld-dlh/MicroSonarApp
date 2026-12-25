## DialogueBox.gd
## Reusable data-driven typewriter dialogue box with optional portrait & speaker.
class_name DialogueBox
extends Control

signal line_started(index: int, entry: Dictionary)
signal dialogue_finished()

@export var chars_per_second: float = 42.0

@onready var frame: PanelContainer = $Frame
@onready var portrait_slot: PanelContainer = $Frame/RootHBox/PortraitSlot
@onready var portrait_rect: TextureRect = $Frame/RootHBox/PortraitSlot/Portrait
@onready var speaker_label: Label = $Frame/RootHBox/TextVBox/SpeakerLabel
@onready var body_label: Label = $Frame/RootHBox/TextVBox/BodyLabel
@onready var skip_button: Button = $Frame/RootHBox/TextVBox/ButtonRow/SkipButton
@onready var next_button: Button = $Frame/RootHBox/TextVBox/ButtonRow/NextButton

var _lines: Array[Dictionary] = []
var _index: int = 0
var _full_text: String = ""
var _visible_chars: float = 0.0
var _is_typing: bool = false
var _active: bool = false

func _ready() -> void:
	RPGTheme.apply_to(self)
	if frame != null:
		frame.add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(24.0, 20.0))
	if portrait_slot != null:
		portrait_slot.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(false, 8.0))
	if speaker_label != null:
		speaker_label.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		speaker_label.add_theme_constant_override("outline_size", 0)
	if body_label != null:
		body_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
		body_label.add_theme_constant_override("outline_size", 0)

	next_button.pressed.connect(_on_next_pressed)
	skip_button.pressed.connect(_on_skip_pressed)
	visible = false

func start_dialogue(entries: Array) -> void:
	_lines.clear()
	for entry in entries:
		if entry is Dictionary:
			_lines.append(entry)
		elif entry is String:
			_lines.append({"speaker": "", "portrait": "", "text": entry})

	if _lines.is_empty():
		visible = false
		_active = false
		dialogue_finished.emit()
		return

	_index = 0
	_active = true
	visible = true
	_show_current_line()

func is_active() -> bool:
	return _active

func _process(delta: float) -> void:
	if not _active or not _is_typing:
		return
	_visible_chars += chars_per_second * delta
	var count := int(_visible_chars)
	if count >= _full_text.length():
		body_label.visible_characters = -1
		_is_typing = false
		_refresh_button_text()
	else:
		body_label.visible_characters = count

func _show_current_line() -> void:
	var entry: Dictionary = _lines[_index]
	var speaker := str(entry.get("speaker", ""))
	var portrait_id := str(entry.get("portrait", ""))
	_full_text = str(entry.get("text", ""))

	speaker_label.text = speaker
	speaker_label.visible = not speaker.is_empty()

	if portrait_id == "hero":
		portrait_rect.texture = RPGTheme.get_hero_portrait(true)
		portrait_slot.visible = true
	else:
		portrait_rect.texture = null
		portrait_slot.visible = false

	body_label.text = _full_text
	body_label.visible_characters = 0
	_visible_chars = 0.0
	_is_typing = true
	_refresh_button_text()
	line_started.emit(_index, entry)

func _refresh_button_text() -> void:
	if _is_typing:
		next_button.text = "Reveal"
	elif _index + 1 >= _lines.size():
		next_button.text = "Begin >"
	else:
		next_button.text = "Next >"

func _on_next_pressed() -> void:
	if not _active:
		return
	if _is_typing:
		body_label.visible_characters = -1
		_is_typing = false
		_refresh_button_text()
		return

	_index += 1
	if _index >= _lines.size():
		_active = false
		visible = false
		dialogue_finished.emit()
	else:
		_show_current_line()

func _on_skip_pressed() -> void:
	if not _active:
		return
	_active = false
	_is_typing = false
	visible = false
	dialogue_finished.emit()
