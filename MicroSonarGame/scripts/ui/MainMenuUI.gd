## MainMenuUI.gd
## Controller for MainMenu.tscn with pixel-art RPG theming, top-right Inventory & Forge
## icon buttons, and the Story Mode Hub (Echo Smithy) where crafting happens between delves.
extends Control

@onready var menu_card: PanelContainer = $MenuCard
@onready var title_vbox: VBoxContainer = $VBox
@onready var hero_emblem: TextureRect = $VBox/PortraitRow/HeroEmblem
@onready var title_label: Label = $VBox/TitleLabel
@onready var subtitle_label: Label = $VBox/SubtitleLabel

@onready var inventory_icon_btn: Button = $TopBar/InventoryIconButton
@onready var inventory_count_badge: Label = $TopBar/InventoryIconButton/CountBadge
@onready var craft_icon_btn: Button = $TopBar/CraftIconButton
@onready var inventory_panel: PanelContainer = $InventoryPanel
@onready var crafting_panel: PanelContainer = $CraftingPanel

@onready var story_hub_panel: PanelContainer = $StoryHubPanel
@onready var hub_portrait: TextureRect = $StoryHubPanel/Margin/HubVBox/HeaderRow/HubPortrait
@onready var hub_title: Label = $StoryHubPanel/Margin/HubVBox/HeaderRow/TitleBox/HubTitle
@onready var hub_subtitle: Label = $StoryHubPanel/Margin/HubVBox/HeaderRow/TitleBox/HubSubtitle
@onready var stage_card: PanelContainer = $StoryHubPanel/Margin/HubVBox/StageCard
@onready var stage_title_label: Label = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/StageTitleLabel
@onready var stage_story_label: Label = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/StageStoryLabel
@onready var stage_objective_label: Label = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/StageObjectiveLabel
@onready var submit_obj_btn: Button = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/SubmitObjectiveButton
@onready var enter_scan_btn: Button = $StoryHubPanel/Margin/HubVBox/EnterScanButton
@onready var open_forge_btn: Button = $StoryHubPanel/Margin/HubVBox/HubActionRow/OpenForgeButton
@onready var open_inv_btn: Button = $StoryHubPanel/Margin/HubVBox/HubActionRow/OpenInventoryButton
@onready var replay_intro_btn: Button = $StoryHubPanel/Margin/HubVBox/SecondaryRow/ReplayIntroButton
@onready var back_to_title_btn: Button = $StoryHubPanel/Margin/HubVBox/SecondaryRow/BackToTitleButton

func _ready() -> void:
	RPGTheme.apply_to(self)
	RPGTheme.add_dungeon_backdrop(self, Color(0.28, 0.30, 0.40, 1.0))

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

	# Top-right CraftPix pixel-art icon buttons
	if inventory_icon_btn != null:
		RPGTheme.apply_icon_button_style(inventory_icon_btn)
		inventory_icon_btn.icon = RPGTheme.get_inventory_icon()
		inventory_icon_btn.pressed.connect(_toggle_inventory)
	if inventory_count_badge != null:
		inventory_count_badge.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		inventory_count_badge.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.04, 0.95))
		inventory_count_badge.add_theme_constant_override("outline_size", 3)
	if craft_icon_btn != null:
		RPGTheme.apply_icon_button_style(craft_icon_btn)
		craft_icon_btn.icon = RPGTheme.get_craft_anvil_icon()
		craft_icon_btn.pressed.connect(_toggle_crafting)

	# Story Mode Hub styling
	if story_hub_panel != null:
		story_hub_panel.add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(24.0, 20.0))
	if hub_portrait != null:
		hub_portrait.texture = RPGTheme.get_hero_portrait(true)
	if hub_title != null:
		hub_title.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		hub_title.add_theme_color_override("font_outline_color", RPGTheme.COLOR_GOLD)
		hub_title.add_theme_constant_override("outline_size", 3)
	if hub_subtitle != null:
		hub_subtitle.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
		hub_subtitle.add_theme_constant_override("outline_size", 0)
	if stage_card != null:
		stage_card.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(true, 16.0))
	if stage_title_label != null:
		stage_title_label.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		stage_title_label.add_theme_constant_override("outline_size", 0)
	if stage_story_label != null:
		stage_story_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
		stage_story_label.add_theme_constant_override("outline_size", 0)
	if stage_objective_label != null:
		stage_objective_label.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
		stage_objective_label.add_theme_constant_override("outline_size", 0)
	if open_forge_btn != null:
		open_forge_btn.icon = RPGTheme.get_craft_anvil_icon()
		open_forge_btn.expand_icon = true
		open_forge_btn.pressed.connect(_toggle_crafting)
	if open_inv_btn != null:
		open_inv_btn.icon = RPGTheme.get_inventory_icon()
		open_inv_btn.expand_icon = true
		open_inv_btn.pressed.connect(_toggle_inventory)

	$VBox/PlayButton.pressed.connect(_on_play_pressed)
	$VBox/QuickPlayButton.pressed.connect(_on_quick_play_pressed)
	$VBox/QuitButton.pressed.connect(_on_quit_pressed)
	if enter_scan_btn != null:
		enter_scan_btn.pressed.connect(func(): GameManager.go_to_scan_screen())
	if submit_obj_btn != null:
		submit_obj_btn.pressed.connect(_on_submit_objective_pressed)
	if replay_intro_btn != null:
		replay_intro_btn.pressed.connect(_on_replay_intro_pressed)
	if back_to_title_btn != null:
		back_to_title_btn.pressed.connect(_show_title_screen)

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and not inv.inventory_changed.is_connected(_refresh_inventory_counts):
		inv.inventory_changed.connect(_refresh_inventory_counts)
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		if not qm.objective_updated.is_connected(_on_objective_updated):
			qm.objective_updated.connect(_on_objective_updated)
		if not qm.quest_started.is_connected(_on_quest_changed):
			qm.quest_started.connect(_on_quest_changed)
		if not qm.quest_completed.is_connected(_on_quest_changed):
			qm.quest_completed.connect(_on_quest_changed)
	var sm: Node = get_node_or_null("/root/StoryManager")
	if sm != null and not sm.story_stage_changed.is_connected(_on_story_stage_changed):
		sm.story_stage_changed.connect(_on_story_stage_changed)

	_refresh_inventory_counts()
	_refresh_story_hub()

	if GameManager.has_meta("open_story_hub") and bool(GameManager.get_meta("open_story_hub")):
		GameManager.remove_meta("open_story_hub")
		_show_story_hub()
	else:
		_show_title_screen()

func _show_title_screen() -> void:
	if inventory_panel != null:
		inventory_panel.visible = false
	if crafting_panel != null:
		crafting_panel.visible = false
	if story_hub_panel != null:
		story_hub_panel.visible = false
	if menu_card != null:
		menu_card.visible = true
	if title_vbox != null:
		title_vbox.visible = true

func _show_story_hub() -> void:
	if menu_card != null:
		menu_card.visible = false
	if title_vbox != null:
		title_vbox.visible = false
	if story_hub_panel != null:
		story_hub_panel.visible = true
	_refresh_story_hub()
	_refresh_inventory_counts()

func _toggle_inventory() -> void:
	if crafting_panel != null:
		crafting_panel.visible = false
	if inventory_panel != null:
		inventory_panel.toggle()

func _toggle_crafting() -> void:
	if inventory_panel != null:
		inventory_panel.visible = false
	if crafting_panel != null:
		crafting_panel.toggle()

func _refresh_inventory_counts() -> void:
	var total: int = 0
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null:
		for k in inv.items:
			total += int(inv.items[k])
		for k in inv.crafted_items:
			total += int(inv.crafted_items[k])
	if inventory_count_badge != null:
		inventory_count_badge.text = str(total)
		inventory_count_badge.visible = total > 0
	if open_inv_btn != null:
		open_inv_btn.text = "Inventory (%d)" % total
	_refresh_story_hub()

func _on_objective_updated(_qid: String, _oid: String, _prog: int, _total: int) -> void:
	_refresh_story_hub()

func _on_quest_changed(_qid: String) -> void:
	_refresh_story_hub()

func _on_story_stage_changed(_idx: int, _stage: Dictionary) -> void:
	_refresh_story_hub()

func _on_submit_objective_pressed() -> void:
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		qm.submit_current_objective()
	_refresh_story_hub()

func _refresh_story_hub() -> void:
	if stage_title_label == null:
		return
	var sm: Node = get_node_or_null("/root/StoryManager")
	var qm: Node = get_node_or_null("/root/QuestManager")
	if sm == null or qm == null:
		return
	if sm.is_story_complete:
		stage_title_label.text = "Story Complete"
		stage_story_label.text = "All forge milestones completed!"
		stage_objective_label.text = "No active objective — keep exploring or forging."
		submit_obj_btn.disabled = true
		submit_obj_btn.text = "Completed"
		return
	var stage: Dictionary = sm.get_current_stage()
	stage_title_label.text = "Stage %d: %s" % [sm.current_stage_index + 1, stage.get("title", "")]
	stage_story_label.text = str(stage.get("story_text", ""))
	var obj: Dictionary = qm.current_objective
	if obj.is_empty():
		stage_objective_label.text = "Objective: —"
		submit_obj_btn.disabled = true
		submit_obj_btn.text = "Complete Objective"
	else:
		var prog: int = qm.get_progress()
		var req: int = qm.get_required()
		stage_objective_label.text = "Objective: %s (%d / %d)" % [obj.get("description", ""), mini(prog, req), req]
		var ready: bool = qm.is_objective_ready()
		submit_obj_btn.disabled = not ready
		submit_obj_btn.text = "Complete Objective" if ready else "In Progress (%d/%d)" % [mini(prog, req), req]

func _on_play_pressed() -> void:
	if not IntroScene.has_seen_intro() and ResourceLoader.exists("res://scenes/IntroScene.tscn"):
		get_tree().change_scene_to_file("res://scenes/IntroScene.tscn")
	else:
		_show_story_hub()

func _on_replay_intro_pressed() -> void:
	if ResourceLoader.exists("res://scenes/IntroScene.tscn"):
		get_tree().change_scene_to_file("res://scenes/IntroScene.tscn")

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

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_I or event.keycode == KEY_TAB:
			_toggle_inventory()
		elif event.keycode == KEY_C:
			_toggle_crafting()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if inventory_panel != null and inventory_panel.visible:
			inventory_panel.visible = false
		elif crafting_panel != null and crafting_panel.visible:
			crafting_panel.visible = false
		elif story_hub_panel != null and story_hub_panel.visible:
			_show_title_screen()
		else:
			GameManager.quit_game()
