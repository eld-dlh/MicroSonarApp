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

	# 5. MainMenu Story Hub, Craft & Inventory icon buttons
	var mm := (load("res://scenes/MainMenu.tscn") as PackedScene).instantiate()
	root.add_child(mm)
	await process_frame
	_assert(mm.get_node_or_null("TopBar/InventoryIconButton") != null, "MainMenu missing TopBar/InventoryIconButton")
	_assert(mm.get_node_or_null("TopBar/CraftIconButton") != null, "MainMenu missing TopBar/CraftIconButton")
	_assert(mm.get_node_or_null("InventoryPanel") != null, "MainMenu missing InventoryPanel")
	_assert(mm.get_node_or_null("CraftingPanel") != null, "MainMenu missing CraftingPanel")
	_assert(mm.get_node_or_null("StoryHubPanel") != null, "MainMenu missing StoryHubPanel")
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
	dg.queue_free()
	await process_frame

	print("=== Person 4 UI Checks run: %d | Failures: %d ===" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
