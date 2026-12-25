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
var _attack_button: Button
var _lunge_button: Button
var _spin_button: Button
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
		if gm.has_signal("game_state_changed"):
			gm.game_state_changed.connect(_on_game_state_changed)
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

	_spin_button = Button.new()
	_spin_button.name = "SpinButton"
	_spin_button.text = "Spin"
	_spin_button.custom_minimum_size = Vector2(128, 76)
	_spin_button.focus_mode = Control.FOCUS_NONE
	_spin_button.modulate = Color(1.0, 0.96, 0.86, 0.94)
	_spin_button.add_theme_font_size_override("font_size", 20)
	var spin_tex := RPGTheme.make_atlas(RPGTheme.ICONS_SHEET_PATH, Rect2(64, 128, 16, 16))
	if spin_tex != null:
		_spin_button.icon = spin_tex
		_spin_button.expand_icon = true
		_spin_button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_spin_button.pressed.connect(_trigger_player_spin)
	add_child(_spin_button)

	_lunge_button = Button.new()
	_lunge_button.name = "LungeButton"
	_lunge_button.text = "Lunge"
	_lunge_button.custom_minimum_size = Vector2(128, 76)
	_lunge_button.focus_mode = Control.FOCUS_NONE
	_lunge_button.modulate = Color(0.92, 0.96, 1.0, 0.94)
	_lunge_button.add_theme_font_size_override("font_size", 20)
	var lunge_tex := RPGTheme.make_atlas(RPGTheme.ICONS_SHEET_PATH, Rect2(48, 128, 16, 16))
	if lunge_tex != null:
		_lunge_button.icon = lunge_tex
		_lunge_button.expand_icon = true
		_lunge_button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_lunge_button.pressed.connect(_trigger_player_lunge)
	add_child(_lunge_button)

	_attack_button = Button.new()
	_attack_button.name = "AttackButton"
	_attack_button.text = "Slash"
	_attack_button.custom_minimum_size = Vector2(128, 90)
	_attack_button.focus_mode = Control.FOCUS_NONE
	_attack_button.modulate = Color(1.0, 0.94, 0.90, 0.94)
	_attack_button.add_theme_font_size_override("font_size", 22)
	var sword_tex := RPGTheme.make_atlas(RPGTheme.ICONS_SHEET_PATH, Rect2(0, 128, 16, 16))
	if sword_tex != null:
		_attack_button.icon = sword_tex
		_attack_button.expand_icon = true
		_attack_button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_attack_button.pressed.connect(_trigger_player_attack)
	add_child(_attack_button)

	_interact_button = Button.new()
	_interact_button.name = "CollectButton"
	_interact_button.text = "Collect"
	_interact_button.custom_minimum_size = Vector2(128, 90)
	_interact_button.focus_mode = Control.FOCUS_NONE
	_interact_button.modulate = Color(1.0, 1.0, 1.0, 0.90)
	_interact_button.add_theme_font_size_override("font_size", 22)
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

func _process(_delta: float) -> void:
	if not visible:
		return
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	var p: Node = players[0]
	if _lunge_button != null and p.has_method("get_lunge_cooldown_remaining"):
		var cd: float = float(p.call("get_lunge_cooldown_remaining"))
		_lunge_button.disabled = cd > 0.0
		_lunge_button.text = "%.1fs" % cd if cd > 0.0 else "Lunge"
	if _spin_button != null and p.has_method("get_spin_cooldown_remaining"):
		var cd: float = float(p.call("get_spin_cooldown_remaining"))
		_spin_button.disabled = cd > 0.0
		_spin_button.text = "%.1fs" % cd if cd > 0.0 else "Spin"

func _trigger_player_attack() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	players[0].call("perform_attack")

func _trigger_player_lunge() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	players[0].call("perform_lunge_attack")

func _trigger_player_spin() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	players[0].call("perform_spin_attack")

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
	if _spin_button != null:
		_spin_button.position = Vector2(viewport_size.x - 280, viewport_size.y - 204)
	if _lunge_button != null:
		_lunge_button.position = Vector2(viewport_size.x - 144, viewport_size.y - 204)
	if _attack_button != null:
		_attack_button.position = Vector2(viewport_size.x - 280, viewport_size.y - 118)
	_interact_button.position = Vector2(viewport_size.x - 144, viewport_size.y - 118)

func _on_game_paused(paused: bool) -> void:
	for action in _direction_buttons:
		Input.action_release(str(action))
	visible = _touch_controls_available and not paused
	controls_visibility_changed.emit(visible)

func _on_game_state_changed(state_name: String) -> void:
	if state_name == "GAME_OVER" or state_name == "PAUSED":
		for action in _direction_buttons:
			Input.action_release(str(action))
		visible = false
		controls_visibility_changed.emit(false)
	elif state_name == "IN_DUNGEON":
		visible = _touch_controls_available
		controls_visibility_changed.emit(visible)
