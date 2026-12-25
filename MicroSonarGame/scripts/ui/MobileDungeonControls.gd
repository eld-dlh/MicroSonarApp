## Builds a pixel-art virtual D-pad and Collect button for mobile & touch play.
extends Control

signal controls_visibility_changed(shown: bool)

@export var force_visible: bool = true

const ARROW_RECTS: Dictionary = {
	"move_up": Rect2(32, 64, 16, 16),
	"move_down": Rect2(48, 64, 16, 16),
	"move_left": Rect2(64, 64, 16, 16),
	"move_right": Rect2(80, 64, 16, 16),
}

var _direction_buttons: Dictionary = {}
var _interact_button: Button
var _dpad: GridContainer
var _touch_controls_available: bool = false

func _ready() -> void:
	add_to_group("mobile_controls")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_controls()
	_touch_controls_available = force_visible or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
	visible = _touch_controls_available
	get_viewport().size_changed.connect(_layout_controls)
	resized.connect(_layout_controls)
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		gm.game_paused.connect(_on_game_paused)
	call_deferred("_layout_controls")

func set_controls_enabled(enabled: bool) -> void:
	_touch_controls_available = enabled
	if not enabled:
		for action in _direction_buttons:
			Input.action_release(str(action))
	var gm := get_node_or_null("/root/GameManager")
	var paused: bool = (gm != null and gm.current_state == gm.GameState.PAUSED)
	visible = _touch_controls_available and not paused
	controls_visibility_changed.emit(visible)

func is_controls_enabled() -> bool:
	return _touch_controls_available

func _build_controls() -> void:
	_dpad = GridContainer.new()
	_dpad.name = "VirtualDPad"
	_dpad.columns = 3
	_dpad.modulate = Color(1.0, 1.0, 1.0, 0.88)
	_dpad.add_theme_constant_override("h_separation", 6)
	_dpad.add_theme_constant_override("v_separation", 6)
	add_child(_dpad)
	_add_spacer()
	_add_direction_button("W", "move_up")
	_add_spacer()
	_add_direction_button("A", "move_left")
	_add_spacer()
	_add_direction_button("D", "move_right")
	_add_spacer()
	_add_direction_button("S", "move_down")
	_add_spacer()

	_interact_button = Button.new()
	_interact_button.name = "CollectButton"
	_interact_button.text = "Collect"
	_interact_button.custom_minimum_size = Vector2(164, 92)
	_interact_button.focus_mode = Control.FOCUS_NONE
	_interact_button.modulate = Color(1.0, 1.0, 1.0, 0.90)
	_interact_button.add_theme_font_size_override("font_size", 24)
	_interact_button.pressed.connect(_interact_nearest_pickup)
	add_child(_interact_button)

func _add_spacer() -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(78, 78)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dpad.add_child(spacer)

func _add_direction_button(fallback_caption: String, action: String) -> void:
	var button := Button.new()
	button.custom_minimum_size = Vector2(78, 78)
	button.focus_mode = Control.FOCUS_NONE
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var icon_tex: AtlasTexture = null
	if ARROW_RECTS.has(action):
		icon_tex = RPGTheme.make_atlas(RPGTheme.ICONS_SHEET_PATH, ARROW_RECTS[action])
	if icon_tex != null:
		button.icon = icon_tex
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.expand_icon = true
	else:
		button.text = fallback_caption
		button.add_theme_font_size_override("font_size", 26)
	button.button_down.connect(_press_direction.bind(action))
	button.button_up.connect(_release_direction.bind(action))
	_dpad.add_child(button)
	_direction_buttons[action] = button

func _press_direction(action: String) -> void:
	Input.action_press(action)

func _release_direction(action: String) -> void:
	Input.action_release(action)

func _interact_nearest_pickup() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	players[0].call("interact_nearest_pickup")

func _layout_controls() -> void:
	if _dpad == null or _interact_button == null:
		return
	var viewport_size := size
	_dpad.position = Vector2(20, viewport_size.y - 266)
	_interact_button.position = Vector2(viewport_size.x - 184, viewport_size.y - 118)

func _on_game_paused(paused: bool) -> void:
	for action in _direction_buttons:
		Input.action_release(str(action))
	visible = _touch_controls_available and not paused
	controls_visibility_changed.emit(visible)
