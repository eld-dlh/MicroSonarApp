## Headless checks for Person 4 RPG UI, theme, font, DialogueBox, IntroScene, and story.json.
extends SceneTree

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	call_deferred("_run")

func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)

func _run() -> void:
	# 1. RPGTheme & pixel font
	_assert(RPGTheme.get_font() != null, "Planes_ValMore.ttf failed to load")
	var theme := RPGTheme.get_theme()
	_assert(theme != null and theme.default_font != null, "RPGTheme.get_theme() missing default_font")
	_assert(RPGTheme.get_hero_portrait(true) != null, "Hero portrait atlas failed to load")
	_assert(RPGTheme.get_inventory_icon() != null, "Inventory chest icon atlas failed to load")
	_assert(RPGTheme.get_craft_anvil_icon() != null, "Craft anvil icon atlas failed to load")
	_assert(RPGTheme.get_craft_frame("anvil") != null, "Craft anvil frame atlas failed to load")
	_assert(RPGTheme.get_craft_frame("mortar") != null, "Craft mortar frame atlas failed to load")
	_assert(RPGTheme.get_craft_frame("spool") != null, "Craft spool frame atlas failed to load")
	_assert(RPGTheme.get_craft_station_icon("anvil") != null, "Craft anvil station icon failed to load")
	_assert(RPGTheme.get_craft_station_icon("mortar") != null, "Craft mortar station icon failed to load")
	_assert(RPGTheme.get_craft_station_icon("spool") != null, "Craft spool station icon failed to load")
	_assert(RPGTheme.get_crafted_item_icon("resonance_prism") != null, "Crafted item icon for resonance_prism failed to load")
	_assert(RPGTheme.get_craft_hammer_icon(true) != null, "Craft hammer icon atlas failed to load")

	# 2. Expanded story.json
	var intro_lines := StoryProgression.get_intro_dialogue()
	_assert(intro_lines.size() >= 3, "Expected at least 3 intro_dialogue lines in story.json")
	var stages := StoryProgression.get_stages()
	_assert(stages.size() == 5, "Expected 5 story stages preserved in story.json")
	for st in stages:
		_assert(st.has("stage_id") and st.has("objective") and st.has("dialogue_lines") and st.has("outro_dialogue"),
			"Story stage '%s' missing expanded fields" % st.get("stage_id", "?"))

	# 3. All Person 4 scenes instantiate cleanly
	for path in [
		"res://scenes/MainMenu.tscn",
		"res://scenes/IntroScene.tscn",
		"res://scenes/UI/DialogueBox.tscn",
		"res://scenes/ScanScreen.tscn",
		"res://scenes/UI/InventoryPanel.tscn",
		"res://scenes/UI/CraftingPanel.tscn",
		"res://scenes/UI/PauseMenu.tscn",
		"res://scenes/UI/HUD.tscn",
	]:
		var packed := load(path) as PackedScene
		_assert(packed != null, "Failed to load scene: %s" % path)
		if packed != null:
			var inst := packed.instantiate()
			root.add_child(inst)
			await process_frame
			_assert(inst != null, "Failed to instantiate: %s" % path)
			inst.queue_free()
			await process_frame

	# 4. DialogueBox reveal, advance, finish signal
	var dlg := (load("res://scenes/UI/DialogueBox.tscn") as PackedScene).instantiate() as DialogueBox
	root.add_child(dlg)
	await process_frame
	var finished_flag := [false]
	dlg.dialogue_finished.connect(func(): finished_flag[0] = true)
	dlg.start_dialogue([
		{"speaker": "Echo Seeker", "portrait": "hero", "text": "Line one."},
		{"speaker": "Chronicle", "portrait": "", "text": "Line two."},
	])
	_assert(dlg.visible and dlg.is_active(), "DialogueBox should be visible and active")
	_assert(dlg.portrait_slot.visible, "Hero portrait should show for portrait='hero'")
	dlg.call("_on_next_pressed") # reveal line 1
	_assert(dlg.body_label.visible_characters == -1, "First press while typing should reveal full line")
	dlg.call("_on_next_pressed") # advance to line 2
	_assert(not dlg.portrait_slot.visible, "Portrait should hide when portrait=''")
	dlg.call("_on_next_pressed") # reveal line 2
	dlg.call("_on_next_pressed") # finish
	_assert(finished_flag[0] and not dlg.visible, "DialogueBox should emit dialogue_finished and hide")
	dlg.queue_free()

	# 5. MainMenu Story Hub, animated Blacksmith background, 10 edge feature icons, Settings & modals
	var mm := (load("res://scenes/MainMenu.tscn") as PackedScene).instantiate()
	root.add_child(mm)
	await process_frame
	var bg_tex := mm.get_node_or_null("BlacksmithBackdrop") as TextureRect
	_assert(bg_tex != null and bg_tex.texture != null, "MainMenu missing animated BlacksmithBackdrop texture")
	_assert(mm.get("_bg_frames").size() == 12, "MainMenu should load all 12 Blacksmith GIF frames")
	var left_rail := mm.get_node_or_null("LeftRail") as VBoxContainer
	var right_rail := mm.get_node_or_null("RightRail") as VBoxContainer
	_assert(left_rail != null and left_rail.get_child_count() == 5, "LeftRail should have 5 feature buttons")
	_assert(right_rail != null and right_rail.get_child_count() == 5, "RightRail should have 5 feature buttons")
	_assert(mm.get_node_or_null("VBox/PlayButton") != null, "MainMenu missing VBox/PlayButton")
	_assert(mm.get_node_or_null("TopBar/InventoryIconButton") != null, "MainMenu missing TopBar/InventoryIconButton")
	_assert(mm.get_node_or_null("TopBar/CraftIconButton") != null, "MainMenu missing TopBar/CraftIconButton")
	_assert(mm.get_node_or_null("InventoryPanel") != null, "MainMenu missing InventoryPanel")
	_assert(mm.get_node_or_null("CraftingPanel") != null, "MainMenu missing CraftingPanel")
	_assert(mm.get_node_or_null("StoryHubPanel") != null, "MainMenu missing StoryHubPanel")
	mm.call("_on_feature_clicked", "settings")
	var settings_panel := mm.get_node_or_null("SettingsPanel") as PanelContainer
	_assert(settings_panel != null and settings_panel.visible, "Settings button should open SettingsPanel")
	var master_slider := settings_panel.find_child("MasterSlider", true, false) as HSlider
	_assert(master_slider != null, "SettingsPanel missing MasterSlider")
	if master_slider != null:
		master_slider.value = 50.0
		_assert(AudioServer.get_bus_volume_db(0) < -1.0, "MasterSlider should update Master bus volume")
		master_slider.value = 100.0
	mm.call("_on_feature_clicked", "shop")
	var feat_panel := mm.get_node_or_null("FeatureModalPanel") as PanelContainer
	_assert(feat_panel != null and feat_panel.visible and not settings_panel.visible, "Shop should open FeatureModalPanel and close SettingsPanel")
	mm.call("_close_all_modals")
	_assert(not feat_panel.visible, "Close should hide FeatureModalPanel")
	mm.call("_show_story_hub")
	_assert(mm.get_node("StoryHubPanel").visible and not mm.get_node("MenuCard").visible, "StoryHubPanel should show when entering Story Mode")
	mm.call("_toggle_crafting")
	_assert(mm.get_node("CraftingPanel").visible and not mm.get_node("InventoryPanel").visible, "Forge toggle should show CraftingPanel and hide InventoryPanel")
	mm.call("_toggle_inventory")
	_assert(mm.get_node("InventoryPanel").visible and not mm.get_node("CraftingPanel").visible, "Inventory toggle should show InventoryPanel and hide CraftingPanel")
	mm.queue_free()
	await process_frame

	# 6. Dungeon has NO crafting, has Inventory icon button, hides bottom bar, matches outer wall color
	var dg := (load("res://scenes/Dungeon.tscn") as PackedScene).instantiate()
	root.add_child(dg)
	await process_frame
	await physics_frame
	_assert(dg.get_node_or_null("UI/SafeArea/Content/CraftButton") == null, "Dungeon should NOT contain CraftButton")
	_assert(dg.get_node_or_null("UI/SafeArea/Content/CraftingPanel") == null, "Dungeon should NOT contain CraftingPanel")
	_assert(dg.get_node_or_null("UI/SafeArea/Content/InventoryButton") != null, "Dungeon missing InventoryButton")
	_assert(dg.get_node_or_null("UI/SafeArea/Content/InventoryPanel") != null, "Dungeon missing InventoryPanel")
	_assert(not dg.get_node("UI/SafeArea/Content/InventoryLabel").visible, "Bottom InventoryLabel must be hidden in dungeon")
	var enemy_spawner := dg.get_node_or_null("EnemySpawner")
	var enemies_node := dg.get_node_or_null("Enemies") as Node2D
	_assert(enemy_spawner != null, "Dungeon missing EnemySpawner")
	_assert(enemies_node != null and enemies_node.y_sort_enabled, "Dungeon missing y-sorted Enemies container")
	var entities_node := dg.get_node_or_null("Entities")
	if entities_node != null:
		var player_node := entities_node.get_child(0) if entities_node.get_child_count() > 0 else null
		if player_node != null:
			var light_count: int = 0
			for child in player_node.get_children():
				if child is PointLight2D:
					light_count += 1
			_assert(light_count <= 1, "Player should have at most 1 PointLight2D, found %d" % light_count)
	var backdrop := dg.get_node_or_null("WallVoidBackdrop") as Polygon2D
	_assert(backdrop != null, "Dungeon missing WallVoidBackdrop")
	if backdrop != null:
		var wall_layer := dg.get_node("WallLayer") as TileMapLayer
		var expected := Color8(29, 28, 43, 255) * wall_layer.modulate
		_assert(backdrop.color.is_equal_approx(expected), "WallVoidBackdrop color %s does not match outer wall %s" % [backdrop.color, expected])
	# Verify 3-level cap and Exit Door label transitions (Floor 1 -> 2 -> 3)
	var exit_label := dg.get_node_or_null("ExitPortal/ExitLabel") as Label
	_assert(dg.current_level == 1 and dg.MAX_DUNGEON_LEVELS == 3, "Dungeon should start on level 1 with MAX_DUNGEON_LEVELS=3")
	_assert(exit_label != null and exit_label.text == "FLOOR 2", "Floor 1 ExitLabel should read 'FLOOR 2'")
	await dg.advance_or_exit_dungeon()
	_assert(dg.current_level == 2 and exit_label != null and exit_label.text == "FLOOR 3", "Floor 2 ExitLabel should read 'FLOOR 3'")
	await dg.advance_or_exit_dungeon()
	_assert(dg.current_level == 3 and exit_label != null and exit_label.text == "EXIT OUTSIDE", "Floor 3 ExitLabel should read 'EXIT OUTSIDE'")

	# Verify Combat loop: OrcEnemy, Swordsman animations, AttackButton, HealthPanel, DefeatPanel & Retry
	var mobile_controls := dg.get_node_or_null("UI/SafeArea/Content/MobileDungeonControls")
	_assert(mobile_controls != null and mobile_controls.get_node_or_null("AttackButton") != null, "MobileDungeonControls missing AttackButton")
	_assert(mobile_controls != null and mobile_controls.get_node_or_null("LungeButton") != null, "MobileDungeonControls missing LungeButton")
	_assert(mobile_controls != null and mobile_controls.get_node_or_null("SpinButton") != null, "MobileDungeonControls missing SpinButton")
	_assert(mobile_controls != null and mobile_controls.get_node_or_null("CollectButton") != null, "MobileDungeonControls missing CollectButton")
	_assert(dg.get_node_or_null("UI/SafeArea/Content/HealthPanel") != null, "Dungeon missing HealthPanel")
	var defeat_panel := dg.get_node_or_null("UI/SafeArea/Content/DefeatPanel") as PanelContainer
	_assert(defeat_panel != null and not defeat_panel.visible, "Dungeon DefeatPanel should exist and start hidden")

	if entities_node != null and entities_node.get_child_count() > 0:
		var combat_player := entities_node.get_child(0) as CharacterBody2D
		var p_spr := combat_player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		_assert(p_spr != null and p_spr.sprite_frames != null and p_spr.sprite_frames.has_animation("attack_down"), "Player missing Swordsman attack_down animation")
		_assert(p_spr != null and p_spr.sprite_frames != null and p_spr.sprite_frames.has_animation("run_attack_down"), "Player missing Swordsman run_attack_down animation")
		_assert(p_spr != null and p_spr.sprite_frames != null and p_spr.sprite_frames.has_animation("hurt_down"), "Player missing Swordsman hurt_down animation")
		_assert(p_spr != null and p_spr.sprite_frames != null and p_spr.sprite_frames.has_animation("death_down"), "Player missing Swordsman death_down animation")
		_assert(p_spr != null and p_spr.sprite_frames != null and p_spr.sprite_frames.get_frame_count("idle_up") == 4, "Player idle_up should have exactly 4 frames")

		if enemies_node != null and enemies_node.get_child_count() > 0:
			var orc := enemies_node.get_child(0) as CharacterBody2D
			var o_spr := orc.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
			_assert(orc.get_script() != null and str(orc.get_script().resource_path).ends_with("OrcEnemy.gd"), "Spawned enemy should be OrcEnemy")
			_assert(o_spr != null and o_spr.sprite_frames != null and o_spr.sprite_frames.has_animation("attack_down"), "OrcEnemy missing attack_down animation")
			_assert(o_spr != null and o_spr.sprite_frames != null and o_spr.sprite_frames.has_animation("run_attack_down"), "OrcEnemy missing run_attack_down animation")
			_assert(o_spr != null and o_spr.sprite_frames != null and o_spr.sprite_frames.has_animation("hurt_down"), "OrcEnemy missing hurt_down animation")
			_assert(o_spr != null and o_spr.sprite_frames != null and o_spr.sprite_frames.has_animation("death_down"), "OrcEnemy missing death_down animation")
			_assert(float(orc.get("radar_radius")) <= 65.0 and float(orc.get("disengage_radius")) <= 95.0, "OrcEnemy proximity radii should be tightly bounded")
			# Limited proximity: an Orc far beyond radar_radius stays IDLE
			orc.set("state", 0)
			orc.global_position = combat_player.global_position + Vector2(110, 0)
			orc.call("_physics_process", 0.016)
			orc.call("_physics_process", 0.016)
			_assert(int(orc.get("state")) == 0, "OrcEnemy outside radar_radius should remain IDLE")
			# Spin Cleave hits an Orc BEHIND the player (360° AoE)
			combat_player.set("_facing", "down")
			combat_player.set("_attack_timer", 0.0)
			combat_player.set("_spin_cooldown_timer", 0.0)
			orc.set("max_health", 250)
			orc.set("health", 250)
			orc.global_position = combat_player.global_position + Vector2(0, -24)
			var spin_ok: bool = bool(combat_player.call("perform_spin_attack"))
			_assert(spin_ok and int(orc.get("health")) < 250, "Spin Cleave should hit OrcEnemy behind player")
			_assert(not bool(combat_player.call("perform_spin_attack")), "Spin Cleave should enforce cooldown")
			# Lunge Strike deals more damage than base slash
			var hp_after_spin: int = int(orc.get("health"))
			combat_player.set("_attack_timer", 0.0)
			combat_player.set("_lunge_cooldown_timer", 0.0)
			orc.global_position = combat_player.global_position + Vector2(0, 22)
			var lunge_ok: bool = bool(combat_player.call("perform_lunge_attack"))
			var lunge_dmg: int = hp_after_spin - int(orc.get("health"))
			var base_dmg: int = int(combat_player.call("get_effective_damage"))
			_assert(lunge_ok and lunge_dmg > base_dmg, "Lunge Strike should deal more than base slash damage (%d vs %d)" % [lunge_dmg, base_dmg])
			_assert(not bool(combat_player.call("perform_lunge_attack")), "Lunge Strike should enforce cooldown")
			# Quick Slash kills OrcEnemy and emits enemy_died
			combat_player.set("_attack_timer", 0.0)
			combat_player.set("_attack_cooldown_timer", 0.0)
			orc.global_position = combat_player.global_position + Vector2(0, 14)
			var orc_hp_before: int = int(orc.get("health"))
			var attacked: bool = bool(combat_player.call("perform_attack"))
			_assert(attacked and int(orc.get("health")) < orc_hp_before, "Player attack should damage nearby OrcEnemy")
			var killed_flag := [false]
			orc.connect("enemy_died", func(_e, _pos): killed_flag[0] = true)
			for _hit in range(10):
				if bool(orc.call("is_dead")):
					break
				combat_player.set("_attack_timer", 0.0)
				combat_player.set("_attack_cooldown_timer", 0.0)
				combat_player.call("perform_attack")
			_assert(bool(orc.call("is_dead")) and killed_flag[0], "Repeated attacks should kill OrcEnemy and emit enemy_died")

		_assert(bool(combat_player.call("take_damage", 30)), "Player should take 30 damage")
		_assert(int(combat_player.get("health")) == 70, "Player HP should drop to 70 after taking 30 damage")
		combat_player.set("_invuln_timer", 0.0)
		combat_player.call("take_damage", 200)
		_assert(bool(combat_player.get("is_dead")) and defeat_panel != null and defeat_panel.visible, "Lethal damage should kill Player and show DefeatPanel")
		dg.call("_on_retry_floor_pressed")
		_assert(not bool(combat_player.get("is_dead")) and int(combat_player.get("health")) == 100 and defeat_panel != null and not defeat_panel.visible, "Retry Floor should revive Player to 100 HP and hide DefeatPanel")

	dg.queue_free()
	await process_frame

	# 7. CraftingPanel 3-column Craft.png bench, station tabs, and CREATE button
	var cp := (load("res://scenes/UI/CraftingPanel.tscn") as PackedScene).instantiate() as PanelContainer
	root.add_child(cp)
	await process_frame
	var craft_frame := cp.get_node_or_null("Layout/CraftFrame") as TextureRect
	var mat_grid := cp.get_node_or_null("Layout/MaterialGrid") as GridContainer
	var bench_grid := cp.get_node_or_null("Layout/CraftingGrid") as GridContainer
	var create_btn := cp.get_node_or_null("Layout/CreateButton") as Button
	var station_icon := cp.get_node_or_null("Layout/StationIcon") as TextureRect
	var output_slot := cp.get_node_or_null("Layout/OutputSlot") as PanelContainer
	var recipe_list := cp.get_node_or_null("Margin/VBox/Scroll/RecipeList") as VBoxContainer
	_assert(craft_frame != null and craft_frame.texture != null, "CraftingPanel missing Layout/CraftFrame texture")
	_assert(mat_grid != null and mat_grid.get_child_count() == 15, "CraftingPanel MaterialGrid must have 15 (3x5) slots")
	_assert(bench_grid != null and bench_grid.get_child_count() == 9, "CraftingPanel CraftingGrid must have 9 (3x3) slots")
	_assert(create_btn != null, "CraftingPanel missing Layout/CreateButton")
	_assert(station_icon != null and station_icon.texture != null, "CraftingPanel missing Layout/StationIcon texture")
	_assert(output_slot != null, "CraftingPanel missing Layout/OutputSlot")
	_assert(recipe_list != null and recipe_list.get_child_count() >= 4, "CraftingPanel RecipeList should show all 4 recipes on anvil tab")
	cp.call("_set_station", "mortar")
	_assert(craft_frame != null and craft_frame.texture != null and station_icon != null and station_icon.texture != null, "Mortar station switch failed")
	cp.call("_set_station", "spool")
	_assert(craft_frame != null and craft_frame.texture != null and station_icon != null and station_icon.texture != null, "Spool station switch failed")
	cp.call("_set_station", "anvil")
	var inv_mgr: Node = root.get_node_or_null("InventoryManager")
	if inv_mgr != null and create_btn != null:
		var orig_save_path: String = inv_mgr.save_path
		var orig_items: Dictionary = inv_mgr.items.duplicate()
		var orig_crafted: Dictionary = inv_mgr.crafted_items.duplicate()
		inv_mgr.save_path = "user://test_person4_craft_save.json"
		inv_mgr.add_item("echo_quartz", 2)
		inv_mgr.add_item("glass_shard", 1)
		cp.call("_select_recipe", "resonance_prism")
		var before_qty: int = inv_mgr.get_crafted_quantity("resonance_prism")
		_assert(not create_btn.disabled, "CreateButton should be enabled for resonance_prism with sufficient materials")
		create_btn.pressed.emit()
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == before_qty + 1, "CreateButton did not craft resonance_prism")
		inv_mgr.clear_all(false)
		inv_mgr.items = orig_items
		inv_mgr.crafted_items = orig_crafted
		inv_mgr.save_path = orig_save_path
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_person4_craft_save.json"))
	cp.free()
	await process_frame

	print("=== Person 4 UI Checks run: %d | Failures: %d ===" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
