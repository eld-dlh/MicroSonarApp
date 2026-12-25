## DungeonScene.gd
## Root controller for Dungeon.tscn.
## Receives DungeonProfile from GameManager params, runs DungeonGenerator,
## places Player at entrance_cell and ExitPortal at exit_cell, and supports regeneration.
extends Node2D

@onready var generator: DungeonGenerator = $DungeonGenerator
@onready var resource_spawner: ResourceSpawner = $ResourceSpawner
@onready var resources_container: Node2D = $Resources
@onready var exit_portal: Area2D = $ExitPortal
@onready var hud_label: Label = $UI/SafeArea/Content/HUDLabel
@onready var debug_panel: PanelContainer = $UI/SafeArea/Content/DebugPanel
@onready var debug_label: Label = $UI/SafeArea/Content/DebugPanel/DebugLabel
@onready var inventory_label: Label = $UI/SafeArea/Content/InventoryLabel
@onready var story_title_label: Label = $UI/SafeArea/Content/ObjectivePanel/VBox/StoryTitleLabel
@onready var story_text_label: Label = $UI/SafeArea/Content/ObjectivePanel/VBox/StoryTextLabel
@onready var objective_label: Label = $UI/SafeArea/Content/ObjectivePanel/VBox/ObjectiveLabel
@onready var submit_obj_btn: Button = $UI/SafeArea/Content/ObjectivePanel/VBox/SubmitObjectiveButton
@onready var debug_btn: Button = $UI/SafeArea/Content/DebugButton
@onready var craft_btn: Button = $UI/SafeArea/Content/CraftButton
@onready var crafting_panel: PanelContainer = $UI/SafeArea/Content/CraftingPanel
@onready var regen_btn: Button = $UI/SafeArea/Content/RegenerateButton
@onready var pause_btn: Button = $UI/SafeArea/Content/PauseButton

const PLAYER_SCENE: PackedScene = preload("res://scenes/Player.tscn")
const COMBAT_HUD_SCENE: PackedScene = preload("res://Combat_Death_System/scenes/CombatHUD.tscn")
const ENEMY_SPAWNER_SCENE: PackedScene = preload("res://Combat_Death_System/scenes/EnemySpawner.tscn")
const TILE_SIZE: int = 16   ## pixels per tile

var _profile: DungeonProfile = null
var _player: CharacterBody2D = null
var _exit_locked: bool = false
var _combat_hud: Node
var _enemy_spawner: Node

func _ready() -> void:
	_profile = _get_profile_from_params()

	generator.generation_finished.connect(_on_generation_finished)
	exit_portal.body_entered.connect(_on_exit_body_entered)
	debug_btn.pressed.connect(_toggle_debug_panel)
	craft_btn.pressed.connect(func(): crafting_panel.toggle())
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
		elif event.keycode == KEY_C:
			crafting_panel.toggle()

func _toggle_debug_panel() -> void:
	debug_panel.visible = not debug_panel.visible

func regenerate_new_seed() -> void:
	if _exit_locked:
		return
	_exit_locked = true
	if _enemy_spawner != null and _enemy_spawner.has_method("clear_enemies"):
		_enemy_spawner.call("clear_enemies")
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
		if _combat_hud == null:
			_combat_hud = COMBAT_HUD_SCENE.instantiate()
			$UI.add_child(_combat_hud)
		$UI/SafeArea/Content/MobileDungeonControls.call("bind_player_combat", _player.get_node("PlayerCombat"))
		var combat: Node = _player.get_node("PlayerCombat")
		if not combat.is_connected("died", _on_player_combat_died):
			combat.connect("died", _on_player_combat_died)
	if _enemy_spawner == null:
		_enemy_spawner = ENEMY_SPAWNER_SCENE.instantiate()
		_enemy_spawner.set("spawn_on_start", false)
		$Entities.add_child(_enemy_spawner)
	var valid_spawn_positions: Array[Vector2] = []
	for cell in map_data.floor_cells:
		if cell == map_data.entrance_cell or cell == map_data.exit_cell or map_data.obstacles.has(cell):
			continue
		valid_spawn_positions.append(_cell_to_world_center(cell))
	_enemy_spawner.call("set_spawn_positions", valid_spawn_positions)
	if _combat_hud != null:
		_combat_hud.call("bind_combat", _player.get_node("PlayerCombat"), _enemy_spawner)
	if not _enemy_spawner.get("spawning_enabled"):
		_enemy_spawner.call("start_spawning")

	_player.global_position = entrance_px
	exit_portal.global_position = exit_px

	if resource_spawner != null and resources_container != null:
		resource_spawner.spawn_for_dungeon(map_data, _profile, resources_container, map_data.seed_value)

	hud_label.text = "%s  |  Seed: %d  |  Rooms: %d" % [
		_profile.environment_label if _profile else "Dungeon",
		map_data.seed_value,
		room_count
	]
	if _profile != null:
		debug_label.text = "%s\nNotes: %s" % [_profile.describe(), _profile.quality_notes]
	print("[DungeonScene] Player at %s (cell %s), Exit at %s (cell %s)" % [
		entrance_px, map_data.entrance_cell, exit_px, map_data.exit_cell
	])
func _on_player_combat_died() -> void:
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.notify_player_died()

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
	if inv == null or (inv.items.is_empty() and inv.crafted_items.is_empty()):
		inventory_label.text = "Inventory: (empty) — [E] Collect | [C] Craft"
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
		story_text_label.text = "All placeholder acoustic milestones stabilized."
		objective_label.text = "No active objective."
		submit_obj_btn.disabled = true
		submit_obj_btn.text = "Completed"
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
