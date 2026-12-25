## DungeonScene.gd
## Root controller for Dungeon.tscn.
## Receives DungeonProfile from GameManager params, runs DungeonGenerator,
## places Player at entrance_cell and ExitPortal at exit_cell, and supports regeneration.
extends Node2D

@onready var generator: DungeonGenerator = $DungeonGenerator
@onready var resource_spawner: ResourceSpawner = $ResourceSpawner
@onready var enemy_spawner: Node = get_node_or_null("EnemySpawner")
@onready var resources_container: Node2D = $Resources
@onready var enemies_container: Node2D = get_node_or_null("Enemies")
@onready var dungeon_modulate: CanvasModulate = get_node_or_null("DungeonModulate")
@onready var atmosphere: Node2D = get_node_or_null("Atmosphere")
@onready var exit_portal: Area2D = $ExitPortal
@onready var hud_label: Label = $UI/SafeArea/Content/HUDLabel
@onready var debug_panel: PanelContainer = $UI/SafeArea/Content/DebugPanel
@onready var debug_label: Label = $UI/SafeArea/Content/DebugPanel/DebugLabel
@onready var objective_panel: PanelContainer = $UI/SafeArea/Content/ObjectivePanel
@onready var inventory_label: Label = $UI/SafeArea/Content/InventoryLabel
@onready var story_title_label: Label = $UI/SafeArea/Content/ObjectivePanel/VBox/StoryTitleLabel
@onready var story_text_label: Label = $UI/SafeArea/Content/ObjectivePanel/VBox/StoryTextLabel
@onready var objective_label: Label = $UI/SafeArea/Content/ObjectivePanel/VBox/ObjectiveLabel
@onready var submit_obj_btn: Button = $UI/SafeArea/Content/ObjectivePanel/VBox/SubmitObjectiveButton
@onready var inventory_btn: Button = $UI/SafeArea/Content/InventoryButton
@onready var inventory_count_badge: Label = get_node_or_null("UI/SafeArea/Content/InventoryButton/CountBadge")
@onready var inventory_panel: PanelContainer = $UI/SafeArea/Content/InventoryPanel
@onready var debug_btn: Button = $UI/SafeArea/Content/DebugButton
@onready var regen_btn: Button = $UI/SafeArea/Content/RegenerateButton
@onready var pause_btn: Button = $UI/SafeArea/Content/PauseButton

const PLAYER_SCENE: PackedScene = preload("res://scenes/Player.tscn")
const TILE_SIZE: int = 16   ## pixels per tile

var _profile: DungeonProfile = null
var _player: CharacterBody2D = null
var _exit_locked: bool = false
var _player_light: PointLight2D = null
var _light_texture: GradientTexture2D = null
var _minimap: DungeonMinimap = null
var _minimap_panel: PanelContainer = null
var _flicker_time: float = 0.0

func _ready() -> void:
	RPGTheme.apply_to($UI/SafeArea/Content)
	_light_texture = _create_radial_light_texture()
	_setup_minimap()
	_style_dungeon_ui()
	call_deferred("_layout_dungeon_ui")
	$UI/SafeArea/Content.resized.connect(_layout_dungeon_ui)
	var mobile_controls := get_node_or_null("UI/SafeArea/Content/MobileDungeonControls")
	if mobile_controls != null and mobile_controls.has_signal("controls_visibility_changed"):
		mobile_controls.controls_visibility_changed.connect(func(_shown): _layout_dungeon_ui.call_deferred())
	_profile = _get_profile_from_params()

	generator.generation_finished.connect(_on_generation_finished)
	exit_portal.body_entered.connect(_on_exit_body_entered)
	debug_btn.pressed.connect(_toggle_debug_panel)
	if inventory_btn != null:
		inventory_btn.pressed.connect(func(): inventory_panel.toggle())
	regen_btn.pressed.connect(regenerate_new_seed)
	pause_btn.pressed.connect(_on_pause_pressed)

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null:
		inv.inventory_changed.connect(_update_inventory_label)
		_update_inventory_label()

	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		qm.objective_updated.connect(_on_objective_updated)
		qm.quest_started.connect(func(_id): _update_objective_ui())
		qm.quest_completed.connect(func(_id): _update_objective_ui())
	var sm: Node = get_node_or_null("/root/StoryManager")
	if sm != null:
		sm.story_stage_changed.connect(func(_idx, _stage): _update_objective_ui())
	submit_obj_btn.pressed.connect(_on_submit_objective_pressed)
	_update_objective_ui()

	generator.generate(_profile)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			regenerate_new_seed()
		elif event.keycode == KEY_F3:
			_toggle_debug_panel()
		elif event.keycode == KEY_I or event.keycode == KEY_TAB:
			if inventory_panel != null:
				inventory_panel.toggle()

func _toggle_debug_panel() -> void:
	debug_panel.visible = not debug_panel.visible

func regenerate_new_seed() -> void:
	if _exit_locked:
		return
	_exit_locked = true
	_profile.random_seed = randi()
	generator.generate(_profile)
	# Re-enable exit trigger on the next physics frame after player repositions
	await get_tree().physics_frame
	_exit_locked = false

func _on_generation_finished(room_count: int, _corridor_count: int) -> void:
	var map_data: DungeonMapData = generator.get_last_map_data()
	if map_data == null or map_data.rooms.is_empty():
		push_error("[DungeonScene] No rooms generated")
		return
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.set_dungeon_profile(_profile)
		audio.start_dungeon_ambience()

	var entrance_px: Vector2 = _cell_to_world_center(map_data.entrance_cell)
	var exit_px: Vector2 = _cell_to_world_center(map_data.exit_cell)

	if _player == null:
		_player = PLAYER_SCENE.instantiate()
		$Entities.add_child(_player)
		_attach_player_light()

	_player.velocity = Vector2.ZERO
	_player.global_position = entrance_px
	exit_portal.global_position = exit_px
	if _minimap != null:
		_minimap.reset_for_map(map_data)

	if resource_spawner != null and resources_container != null:
		resource_spawner.spawn_for_dungeon(map_data, _profile, resources_container, map_data.seed_value)
	if atmosphere != null:
		atmosphere.populate(map_data, _profile, dungeon_modulate, map_data.seed_value, resources_container)
	if enemy_spawner != null and enemies_container != null:
		enemy_spawner.spawn_for_dungeon(map_data, _profile, enemies_container, map_data.seed_value, resources_container, atmosphere)

	hud_label.text = "%s  |  Seed: %d  |  Rooms: %d" % [
		_profile.environment_label if _profile else "Dungeon",
		map_data.seed_value,
		room_count
	]
	if _profile != null:
		debug_label.text = "%s\nNotes: %s" % [_profile.describe(), _profile.quality_notes]
	_layout_dungeon_ui.call_deferred()
	print("[DungeonScene] Player at %s (cell %s), Exit at %s (cell %s)" % [
		entrance_px, map_data.entrance_cell, exit_px, map_data.exit_cell
	])

func _process(delta: float) -> void:
	_flicker_time += delta
	if _player_light != null:
		_player_light.energy = 0.84 + sin(_flicker_time * 5.2) * 0.04 + cos(_flicker_time * 9.7) * 0.02
	if _player != null and _minimap != null:
		var cell := Vector2i(
			floori(_player.global_position.x / float(TILE_SIZE)),
			floori(_player.global_position.y / float(TILE_SIZE))
		)
		_minimap.reveal_around(cell, 6)

func _create_radial_light_texture() -> GradientTexture2D:
	# 256x256 smooth quadratic radial falloff reaching alpha=0.0 at 0.86 so the light
	# circle never clips against the square texture boundary (zero rectangular edges).
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.45, 0.68, 0.86, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(0.92, 0.92, 0.92, 0.78),
		Color(0.68, 0.68, 0.68, 0.45),
		Color(0.32, 0.32, 0.32, 0.16),
		Color(0.0, 0.0, 0.0, 0.0),
		Color(0.0, 0.0, 0.0, 0.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 256
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	return tex

func _attach_player_light() -> void:
	if _player == null:
		return
	var existing_light := _player.get_node_or_null("TorchLight") as PointLight2D
	if existing_light != null:
		_player_light = existing_light
		return
	if _light_texture == null:
		return
	_player_light = PointLight2D.new()
	_player_light.name = "PlayerLantern"
	_player_light.texture = _light_texture
	_player_light.texture_scale = 2.4
	_player_light.color = Color(1.0, 0.86, 0.66, 1.0)
	_player_light.energy = 0.84
	_player.add_child(_player_light)

func _setup_minimap() -> void:
	var content: Control = $UI/SafeArea/Content
	if content == null:
		return
	_minimap_panel = PanelContainer.new()
	_minimap_panel.name = "MinimapPanel"
	_minimap_panel.offset_left = 10.0
	_minimap_panel.offset_top = 74.0
	_minimap_panel.offset_right = 204.0
	_minimap_panel.offset_bottom = 266.0
	_minimap_panel.add_theme_stylebox_override("panel", RPGTheme.create_dark_panel_style(RPGTheme.COLOR_WOOD_MID, 8.0, 6.0))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_minimap_panel.add_child(vbox)

	var title := Label.new()
	title.text = "MAP"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
	vbox.add_child(title)

	_minimap = DungeonMinimap.new()
	_minimap.name = "DungeonMinimap"
	_minimap.custom_minimum_size = Vector2(174, 152)
	_minimap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_minimap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_minimap)

	content.add_child(_minimap_panel)

func _exit_tree() -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.stop_dungeon_ambience()
		audio.set_dungeon_profile(null)

func _on_exit_body_entered(body: Node2D) -> void:
	if _exit_locked:
		return
	if body == _player:
		print("[DungeonScene] Player reached exit — regenerating dungeon")
		regenerate_new_seed.call_deferred()

func _on_pause_pressed() -> void:
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.toggle_pause()

func _update_inventory_label() -> void:
	var inv: Node = get_node_or_null("/root/InventoryManager")
	var total_items: int = 0
	if inv != null:
		for item_id in inv.items:
			total_items += int(inv.items[item_id])
		for obj_id in inv.crafted_items:
			total_items += int(inv.crafted_items[obj_id])
	if inventory_count_badge != null:
		inventory_count_badge.text = str(total_items)
		inventory_count_badge.visible = total_items > 0
	if inventory_label == null:
		return
	if inv == null or (inv.items.is_empty() and inv.crafted_items.is_empty()):
		inventory_label.text = "Inventory: (empty) — [I] Inventory"
		return
	var mat_parts: Array[String] = []
	for item_id in inv.items:
		var mat: MaterialData = MaterialDatabase.get_by_id(str(item_id))
		var label: String = mat.display_name if mat != null else str(item_id)
		mat_parts.append("%s x%d" % [label, inv.items[item_id]])
	var craft_parts: Array[String] = []
	for obj_id in inv.crafted_items:
		var rec: RecipeData = RecipeDatabase.get_by_id(str(obj_id))
		var label: String = rec.display_name if rec != null else str(obj_id)
		craft_parts.append("%s x%d" % [label, inv.crafted_items[obj_id]])
	var text: String = "Materials: " + (", ".join(mat_parts) if not mat_parts.is_empty() else "none")
	if not craft_parts.is_empty():
		text += "  |  Crafted: " + ", ".join(craft_parts)
	inventory_label.text = text

func _on_objective_updated(_qid: String, _oid: String, _prog: int, _total: int) -> void:
	_update_objective_ui()

func _on_submit_objective_pressed() -> void:
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		qm.submit_current_objective()
	_update_objective_ui()

func _update_objective_ui() -> void:
	var sm: Node = get_node_or_null("/root/StoryManager")
	var qm: Node = get_node_or_null("/root/QuestManager")
	if sm == null or qm == null:
		return
	if sm.is_story_complete:
		story_title_label.text = "Story Complete"
		story_text_label.text = "All forge milestones completed!"
		objective_label.text = "No active objective."
		submit_obj_btn.disabled = true
		submit_obj_btn.text = "Completed"
		_layout_dungeon_ui.call_deferred()
		return
	var stage: Dictionary = sm.get_current_stage()
	story_title_label.text = "Stage %d: %s" % [sm.current_stage_index + 1, stage.get("title", "")]
	story_text_label.text = str(stage.get("story_text", ""))
	var obj: Dictionary = qm.current_objective
	if obj.is_empty():
		objective_label.text = "Objective: —"
		submit_obj_btn.disabled = true
	else:
		var prog: int = qm.get_progress()
		var req: int = qm.get_required()
		objective_label.text = "Objective: %s (%d / %d)" % [obj.get("description", ""), mini(prog, req), req]
		var ready: bool = qm.is_objective_ready()
		submit_obj_btn.disabled = not ready
		submit_obj_btn.text = "Complete Objective" if ready else "In Progress (%d/%d)" % [mini(prog, req), req]
	_layout_dungeon_ui.call_deferred()

func _cell_to_world_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * TILE_SIZE + TILE_SIZE * 0.5, cell.y * TILE_SIZE + TILE_SIZE * 0.5)

func _get_profile_from_params() -> DungeonProfile:
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null and gm.has_meta("pending_dungeon_params"):
		var params: Dictionary = gm.get_meta("pending_dungeon_params")
		gm.remove_meta("pending_dungeon_params")
		if params.has("profile") and params["profile"] is DungeonProfile:
			return params["profile"]
	var am: Node = get_node_or_null("/root/AcousticManager")
	if am != null:
		var data: AcousticData = am.get_current_data()
		if data != null:
			return DungeonProfile.from_acoustic_data(data)
	return DungeonProfile.default_profile()

func _style_dungeon_ui() -> void:
	if hud_label != null:
		hud_label.add_theme_stylebox_override("normal", RPGTheme.create_dark_panel_style(RPGTheme.COLOR_WOOD_MID, 14.0, 8.0))
		hud_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
		hud_label.add_theme_constant_override("outline_size", 0)
	if inventory_btn != null:
		RPGTheme.apply_icon_button_style(inventory_btn)
		inventory_btn.icon = RPGTheme.get_inventory_icon()
		inventory_btn.tooltip_text = "Inventory (I)"
	if inventory_count_badge != null:
		inventory_count_badge.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		inventory_count_badge.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.04, 0.95))
		inventory_count_badge.add_theme_constant_override("outline_size", 3)
	if inventory_label != null:
		inventory_label.visible = false
	if debug_panel != null:
		debug_panel.add_theme_stylebox_override("panel", RPGTheme.create_dark_panel_style(RPGTheme.COLOR_ECHO_CYAN, 16.0, 12.0))
	if debug_label != null:
		debug_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
		debug_label.add_theme_constant_override("outline_size", 0)
	if objective_panel != null:
		objective_panel.add_theme_stylebox_override("panel", RPGTheme.create_parchment_panel_style(18.0, 14.0))
	if story_title_label != null:
		story_title_label.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		story_title_label.add_theme_constant_override("outline_size", 0)
	if story_text_label != null:
		story_text_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
		story_text_label.add_theme_constant_override("outline_size", 0)
	if objective_label != null:
		objective_label.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
		objective_label.add_theme_constant_override("outline_size", 0)
	var exit_label := get_node_or_null("ExitPortal/ExitLabel") as Label
	if exit_label != null:
		var rpg_font: Font = RPGTheme.get_font()
		if rpg_font != null:
			exit_label.add_theme_font_override("font", rpg_font)
		var exit_sb := RPGTheme.create_dark_panel_style(RPGTheme.COLOR_ECHO_CYAN, 10.0, 4.0)
		exit_sb.border_width_left = 2
		exit_sb.border_width_top = 2
		exit_sb.border_width_right = 2
		exit_sb.border_width_bottom = 2
		exit_label.add_theme_stylebox_override("normal", exit_sb)
		exit_label.add_theme_color_override("font_color", RPGTheme.COLOR_ECHO_CYAN)
		exit_label.add_theme_constant_override("outline_size", 0)
		exit_label.scale = Vector2(1.0 / 3.0, 1.0 / 3.0)
		exit_label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		exit_label.material = unshaded
		exit_label.reset_size()
		var exit_sz: Vector2 = exit_label.get_combined_minimum_size()
		exit_label.size = exit_sz
		exit_label.position = Vector2(-exit_sz.x * 0.5 * exit_label.scale.x, -12.0 - exit_sz.y * exit_label.scale.y)

func _layout_dungeon_ui() -> void:
	var buttons: Array[Button] = [pause_btn, regen_btn, debug_btn, inventory_btn]
	var right_cursor: float = -10.0
	var top_y: float = 10.0
	var max_btn_h: float = 0.0
	for btn in buttons:
		if btn == null:
			continue
		var is_icon_btn: bool = (btn == inventory_btn)
		var min_sz: Vector2 = btn.get_combined_minimum_size()
		var w: float = 64.0 if is_icon_btn else maxf(min_sz.x, 110.0)
		var h: float = 64.0 if is_icon_btn else maxf(min_sz.y, 52.0)
		max_btn_h = maxf(max_btn_h, h)
		btn.anchor_left = 1.0
		btn.anchor_right = 1.0
		btn.offset_right = right_cursor
		btn.offset_left = right_cursor - w
		btn.offset_top = top_y
		btn.offset_bottom = top_y + h
		right_cursor = btn.offset_left - 12.0

	var panel_top: float = top_y + max_btn_h + 14.0
	if objective_panel != null:
		objective_panel.anchor_left = 1.0
		objective_panel.anchor_right = 1.0
		objective_panel.offset_left = -480.0
		objective_panel.offset_right = -10.0
		objective_panel.offset_top = panel_top
		var obj_h: float = maxf(objective_panel.get_combined_minimum_size().y, 180.0)
		objective_panel.offset_bottom = panel_top + obj_h
	if _minimap_panel != null:
		_minimap_panel.offset_left = 10.0
		_minimap_panel.offset_right = 204.0
		_minimap_panel.offset_top = panel_top
		_minimap_panel.offset_bottom = panel_top + 192.0
	if debug_panel != null:
		debug_panel.offset_left = 216.0
		debug_panel.offset_right = 826.0
		debug_panel.offset_top = panel_top
		var dbg_h: float = maxf(debug_panel.get_combined_minimum_size().y, 180.0)
		debug_panel.offset_bottom = panel_top + dbg_h
	if hud_label != null:
		var hud_sz: Vector2 = hud_label.get_combined_minimum_size()
		hud_label.offset_top = top_y
		hud_label.offset_bottom = top_y + maxf(hud_sz.y, 42.0)
		var content_w: float = $UI/SafeArea/Content.size.x
		if content_w > 0.0:
			var max_hud_right: float = maxf(240.0, content_w + right_cursor - 12.0)
			hud_label.offset_right = minf(maxf(hud_sz.x + 8.0, 420.0), max_hud_right)
