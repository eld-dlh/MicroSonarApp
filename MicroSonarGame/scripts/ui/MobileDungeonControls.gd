## Builds a small virtual D-pad and Collect button on touch-capable devices.
extends Control

@export var force_visible: bool = false
signal attack_pressed

var _direction_buttons: Dictionary = {}
var _interact_button: Button
var _attack_button: Button
var _dpad: GridContainer
var _touch_controls_available: bool = false

func _ready() -> void:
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

func _build_controls() -> void:
	_dpad = GridContainer.new()
	_dpad.name = "VirtualDPad"
	_dpad.columns = 3
	_dpad.add_theme_constant_override("h_separation", 6)
	_dpad.add_theme_constant_override("v_separation", 6)
	add_child(_dpad)
	_add_spacer()
	_add_direction_button("↑", "move_up")
	_add_spacer()
	_add_direction_button("←", "move_left")
	_add_spacer()
	_add_direction_button("→", "move_right")
	_add_spacer()
	_add_direction_button("↓", "move_down")
	_add_spacer()

	_interact_button = Button.new()
	_interact_button.name = "CollectButton"
	_interact_button.text = "Collect"
	_interact_button.custom_minimum_size = Vector2(142, 86)
	_interact_button.focus_mode = Control.FOCUS_NONE
	_interact_button.add_theme_font_size_override("font_size", 22)
	_interact_button.pressed.connect(_interact_nearest_pickup)
	add_child(_interact_button)

	_attack_button = Button.new()
	_attack_button.name = "AttackButton"
	_attack_button.text = "Attack"
	_attack_button.custom_minimum_size = Vector2(142, 86)
	_attack_button.focus_mode = Control.FOCUS_NONE
	_attack_button.add_theme_font_size_override("font_size", 22)
	_attack_button.pressed.connect(func(): attack_pressed.emit())
	add_child(_attack_button)

func _add_spacer() -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(72, 72)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dpad.add_child(spacer)

func _add_direction_button(caption: String, action: String) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(72, 72)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 30)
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
	if _dpad == null or _interact_button == null or _attack_button == null:
		return
	var viewport_size := size
	_dpad.position = Vector2(28, viewport_size.y - 280)
	_interact_button.position = Vector2(viewport_size.x - 174, viewport_size.y - 142)
	_attack_button.position = Vector2(viewport_size.x - 174, viewport_size.y - 244)

func bind_player_combat(player_combat: Node) -> void:
	if player_combat != null and player_combat.has_method("request_attack"):
		if not attack_pressed.is_connected(player_combat.request_attack):
			attack_pressed.connect(player_combat.request_attack)

func _on_game_paused(paused: bool) -> void:
	for action in _direction_buttons:
		Input.action_release(str(action))
	visible = _touch_controls_available and not paused
