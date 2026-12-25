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
const MAX_DUNGEON_LEVELS: int = 3

var _profile: DungeonProfile = null
var _player: CharacterBody2D = null
var _exit_locked: bool = false
var current_level: int = 1
var _player_light: PointLight2D = null
var _light_texture: GradientTexture2D = null
var _minimap: DungeonMinimap = null
var _minimap_panel: PanelContainer = null
var _health_panel: PanelContainer = null
var _health_bar: ProgressBar = null
var _health_label: Label = null
var _kills_label: Label = null
var _defeat_panel: PanelContainer = null
var _defeat_summary_label: Label = null
var _enemies_defeated: int = 0
var _flicker_time: float = 0.0

func _ready() -> void:
	RPGTheme.apply_to($UI/SafeArea/Content)
	_light_texture = _create_radial_light_texture()
	_setup_health_bar()
	_setup_minimap()
	_setup_defeat_overlay()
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

	current_level = 1
	_enemies_defeated = 0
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
		if _player.has_signal("health_changed"):
			_player.health_changed.connect(_update_health_ui)
		if _player.has_signal("player_died"):
			_player.player_died.connect(_on_player_died)
	if _player.has_method("revive") and bool(_player.get("is_dead")):
		_player.call("revive")
	_update_health_ui(int(_player.get("health")), int(_player.get("max_health")))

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
		_connect_enemy_signals()

	hud_label.text = "%s  |  Floor %d/%d  |  Rooms: %d" % [
		_profile.environment_label if _profile else "Dungeon",
		current_level,
		MAX_DUNGEON_LEVELS,
		room_count
	]
	_update_exit_door_label()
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

func _setup_health_bar() -> void:
	var content: Control = $UI/SafeArea/Content
	if content == null:
		return
	_health_panel = PanelContainer.new()
	_health_panel.name = "HealthPanel"
	_health_panel.offset_left = 10.0
	_health_panel.offset_right = 276.0
	_health_panel.offset_top = 74.0
	_health_panel.offset_bottom = 136.0
	_health_panel.add_theme_stylebox_override("panel", RPGTheme.create_dark_panel_style(RPGTheme.COLOR_WOOD_MID, 10.0, 6.0))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_health_panel.add_child(row)

	var portrait := TextureRect.new()
	portrait.texture = RPGTheme.get_hero_portrait(true)
	portrait.custom_minimum_size = Vector2(38, 38)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	row.add_child(portrait)

	var bar_col := VBoxContainer.new()
	bar_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_col.add_theme_constant_override("separation", 4)
	row.add_child(bar_col)

	var meta_row := HBoxContainer.new()
	bar_col.add_child(meta_row)

	_health_label = Label.new()
	_health_label.name = "HealthValueLabel"
	_health_label.text = "100 / 100 HP"
	_health_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_health_label.add_theme_font_size_override("font_size", 15)
	_health_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
	_health_label.add_theme_constant_override("outline_size", 0)
	meta_row.add_child(_health_label)

	_kills_label = Label.new()
	_kills_label.name = "KillsLabel"
	_kills_label.text = "Orcs: 0"
	_kills_label.add_theme_font_size_override("font_size", 15)
	_kills_label.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
	_kills_label.add_theme_constant_override("outline_size", 0)
	meta_row.add_child(_kills_label)

	_health_bar = ProgressBar.new()
	_health_bar.name = "HealthBar"
	_health_bar.min_value = 0.0
	_health_bar.max_value = 100.0
	_health_bar.value = 100.0
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(180, 14)
	_health_bar.add_theme_stylebox_override("background", RPGTheme.create_progress_bg_style())
	_health_bar.add_theme_stylebox_override("fill", RPGTheme.create_progress_fill_style(RPGTheme.COLOR_EMERALD_BRIGHT))
	bar_col.add_child(_health_bar)

	content.add_child(_health_panel)

func _update_health_ui(cur_hp: int, max_hp: int) -> void:
	var safe_max: int = maxi(max_hp, 1)
	var ratio: float = clampf(float(cur_hp) / float(safe_max), 0.0, 1.0)
	if _health_bar != null:
		_health_bar.max_value = float(safe_max)
		_health_bar.value = float(clampi(cur_hp, 0, safe_max))
		var fill_col: Color = RPGTheme.COLOR_EMERALD_BRIGHT if ratio > 0.5 else (RPGTheme.COLOR_GOLD if ratio > 0.25 else RPGTheme.COLOR_DANGER)
		_health_bar.add_theme_stylebox_override("fill", RPGTheme.create_progress_fill_style(fill_col))
	if _health_label != null:
		_health_label.text = "%d / %d HP" % [maxi(cur_hp, 0), safe_max]

func _connect_enemy_signals() -> void:
	if enemies_container == null:
		return
	for child in enemies_container.get_children():
		if child.has_signal("enemy_died") and not child.is_connected("enemy_died", _on_enemy_died):
			child.connect("enemy_died", _on_enemy_died)

func _on_enemy_died(_enemy: Node, _world_pos: Vector2) -> void:
	_enemies_defeated += 1
	if _kills_label != null:
		_kills_label.text = "Orcs: %d" % _enemies_defeated

func _setup_defeat_overlay() -> void:
	var content: Control = $UI/SafeArea/Content
	if content == null:
		return
	_defeat_panel = PanelContainer.new()
	_defeat_panel.name = "DefeatPanel"
	_defeat_panel.visible = false
	_defeat_panel.z_index = 40
	_defeat_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_defeat_panel.offset_left = -270.0
	_defeat_panel.offset_right = 270.0
	_defeat_panel.offset_top = -155.0
	_defeat_panel.offset_bottom = 155.0
	_defeat_panel.add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(24.0, 20.0))

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	_defeat_panel.add_child(vbox)

	var title := Label.new()
	title.text = "FALLEN IN THE ECHO VAULTS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.68, 0.14, 0.12))
	title.add_theme_constant_override("outline_size", 0)
	vbox.add_child(title)

	_defeat_summary_label = Label.new()
	_defeat_summary_label.text = "Reached Floor 1/3  |  Orcs Defeated: 0\nYour collected materials remain safe in your pouch."
	_defeat_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_defeat_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_defeat_summary_label.add_theme_font_size_override("font_size", 18)
	_defeat_summary_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
	_defeat_summary_label.add_theme_constant_override("outline_size", 0)
	vbox.add_child(_defeat_summary_label)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var retry_btn := Button.new()
	retry_btn.name = "RetryFloorButton"
	retry_btn.text = "Retry Floor"
	retry_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	retry_btn.custom_minimum_size = Vector2(0, 56)
	retry_btn.pressed.connect(_on_retry_floor_pressed)
	btn_row.add_child(retry_btn)

	var hub_btn := Button.new()
	hub_btn.name = "ReturnHubButton"
	hub_btn.text = "Return to Story Hub"
	hub_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hub_btn.custom_minimum_size = Vector2(0, 56)
	hub_btn.pressed.connect(func():
		var gm: Node = get_node_or_null("/root/GameManager")
		if gm != null:
			gm.go_to_story_hub()
	)
	btn_row.add_child(hub_btn)

	content.add_child(_defeat_panel)

func _on_player_died() -> void:
	_exit_locked = true
	if _defeat_summary_label != null:
		_defeat_summary_label.text = "Reached Floor %d/%d  |  Orcs Defeated: %d\nYour collected materials remain safe in your pouch." % [
			current_level, MAX_DUNGEON_LEVELS, _enemies_defeated
		]
	if DisplayServer.get_name() == "headless":
		if _defeat_panel != null:
			_defeat_panel.visible = true
		return
	var timer := get_tree().create_timer(0.65)
	timer.timeout.connect(func():
		if is_instance_valid(_defeat_panel) and _player != null and bool(_player.get("is_dead")):
			_defeat_panel.visible = true
	)

func _on_retry_floor_pressed() -> void:
	if _defeat_panel != null:
		_defeat_panel.visible = false
	var map_data: DungeonMapData = generator.get_last_map_data()
	if _player != null:
		if _player.has_method("revive"):
			_player.call("revive")
		if map_data != null:
			_player.velocity = Vector2.ZERO
			_player.global_position = _cell_to_world_center(map_data.entrance_cell)
	if map_data != null and enemy_spawner != null and enemies_container != null:
		enemy_spawner.spawn_for_dungeon(map_data, _profile, enemies_container, map_data.seed_value, resources_container, atmosphere)
		_connect_enemy_signals()
	_exit_locked = false
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.notify_dungeon_ready()

func _exit_tree() -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.stop_dungeon_ambience()
		audio.set_dungeon_profile(null)

func advance_or_exit_dungeon() -> void:
	if _exit_locked:
		return
	if current_level >= MAX_DUNGEON_LEVELS:
		_exit_locked = true
		print("[DungeonScene] Completed final floor (%d/%d) — exiting dungeon to Story Hub" % [current_level, MAX_DUNGEON_LEVELS])
		var gm: Node = get_node_or_null("/root/GameManager")
		if gm != null:
			if gm.has_method("go_to_story_hub"):
				gm.go_to_story_hub()
			else:
				gm.go_to_main_menu()
		return
	_exit_locked = true
	current_level += 1
	if _player != null and _player.has_method("heal"):
		_player.call("heal", 20)
	var next_seed: int = randi()
	if _profile != null:
		if next_seed == _profile.random_seed:
			next_seed += 1
		_profile.random_seed = next_seed
	generator.generate(_profile)
	# Re-enable exit trigger on the next physics frame after player repositions
	await get_tree().physics_frame
	_exit_locked = false

func _on_exit_body_entered(body: Node2D) -> void:
	if _exit_locked:
		return
	if body == _player:
		advance_or_exit_dungeon.call_deferred()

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
	_update_exit_door_label()

func _update_exit_door_label() -> void:
	var exit_label := get_node_or_null("ExitPortal/ExitLabel") as Label
	if exit_label == null:
		return
	var rpg_font: Font = RPGTheme.get_font()
	if rpg_font != null:
		exit_label.add_theme_font_override("font", rpg_font)
	var is_final_floor: bool = (current_level >= MAX_DUNGEON_LEVELS)
	var accent: Color = RPGTheme.COLOR_GOLD if is_final_floor else RPGTheme.COLOR_ECHO_CYAN
	var exit_sb := RPGTheme.create_dark_panel_style(accent, 10.0, 4.0)
	exit_sb.border_width_left = 2
	exit_sb.border_width_top = 2
	exit_sb.border_width_right = 2
	exit_sb.border_width_bottom = 2
	exit_label.add_theme_stylebox_override("normal", exit_sb)
	exit_label.add_theme_color_override("font_color", accent)
	exit_label.add_theme_constant_override("outline_size", 0)
	exit_label.text = "EXIT OUTSIDE" if is_final_floor else "FLOOR %d" % (current_level + 1)
	exit_label.scale = Vector2(1.0 / 3.0, 1.0 / 3.0)
	exit_label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	exit_label.material = unshaded
	exit_label.reset_size()
	var exit_sz: Vector2 = exit_label.get_combined_minimum_size()
	exit_label.size = exit_sz
	exit_label.position = Vector2(8.0 - exit_sz.x * 0.5 * exit_label.scale.x, -28.0 - exit_sz.y * exit_label.scale.y)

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
	if _health_panel != null:
		_health_panel.offset_left = 10.0
		_health_panel.offset_right = 276.0
		_health_panel.offset_top = panel_top
		_health_panel.offset_bottom = panel_top + 60.0
	if _minimap_panel != null:
		_minimap_panel.offset_left = 10.0
		_minimap_panel.offset_right = 204.0
		_minimap_panel.offset_top = panel_top + 68.0
		_minimap_panel.offset_bottom = panel_top + 260.0
	if debug_panel != null:
		debug_panel.offset_left = 286.0
		debug_panel.offset_right = 896.0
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
