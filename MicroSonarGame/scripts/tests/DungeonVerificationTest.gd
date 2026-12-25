## DungeonVerificationTest.gd
## Headless verification suite for Phase 6.
## Run with:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <project> --script res://scripts/tests/DungeonVerificationTest.gd
extends SceneTree

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	call_deferred("_run_all")

func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)

func _run_all() -> void:
	print("=== MicroSonarGame Phase 6 Dungeon Verification ===")

	# 1. Test abstract generation across 20 seeds & varying room counts
	var gen := DungeonGenerator.new()
	var seeds: Array[int] = [101, 202, 303, 404, 505, 606, 707, 808, 909, 1010,
		1337, 2026, 4242, 7777, 8888, 9999, 12345, 54321, 98765, 314159]
	var room_counts: Array[int] = [4, 7, 12, 18]

	for idx in range(seeds.size()):
		var profile := DungeonProfile.new()
		profile.random_seed = seeds[idx]
		profile.room_count = room_counts[idx % room_counts.size()]
		profile.corridor_width = 2 + (idx % 3)
		profile.obstacle_density = 0.25

		var data: DungeonMapData = gen.build_map_data(profile)
		_verify_map_data(data, profile.random_seed)

	# 1b. Test acoustic profile interpretation, differentiation, determinism & neutral fallback
	var profile_keys: Array[String] = ["reflective", "dampened", "open_weak", "uncertain", "failed_scan"]
	var expected_cats: Dictionary = {
		"reflective":  "REFLECTIVE",
		"dampened":    "DAMPENED",
		"open_weak":   "OPEN_WEAK",
		"uncertain":   "UNCERTAIN",
		"failed_scan": "UNCERTAIN",
	}
	var layouts_at_4242: Dictionary = {}
	for key in profile_keys:
		var ac_data: AcousticData = MockAcousticProvider.get_profile(key)
		var interp: Dictionary = AcousticInterpreter.interpret(ac_data)
		_assert(interp["category"] == expected_cats[key], "Profile '%s' mapped to '%s', expected '%s'" % [key, interp["category"], expected_cats[key]])

		var dp_a: DungeonProfile = DungeonProfile.from_acoustic_data(ac_data, 4242)
		var dp_b: DungeonProfile = DungeonProfile.from_acoustic_data(ac_data, 4242)
		var map_a: DungeonMapData = gen.build_map_data(dp_a)
		var map_b: DungeonMapData = gen.build_map_data(dp_b)
		_verify_map_data(map_a, 4242)

		# Reproducibility check (same seed + same profile = identical dungeon)
		_assert(map_a.rooms == map_b.rooms, "Profile '%s' not deterministic on rooms" % key)
		_assert(map_a.corridors == map_b.corridors, "Profile '%s' not deterministic on corridors" % key)
		_assert(map_a.floor_cells.size() == map_b.floor_cells.size(), "Profile '%s' not deterministic on floor_cells" % key)
		_assert(map_a.entrance_cell == map_b.entrance_cell and map_a.exit_cell == map_b.exit_cell, "Profile '%s' not deterministic on entrance/exit" % key)
		_assert(map_a.obstacles.size() == map_b.obstacles.size(), "Profile '%s' not deterministic on obstacles" % key)
		_assert(map_a.decorations == map_b.decorations, "Profile '%s' not deterministic on decorations" % key)

		# Exercise each provisional category on several fixed seeds, including
		# its reachable route and protected entrance/exit cells.
		for extra_seed in [7777, 314159]:
			var seeded_profile: DungeonProfile = DungeonProfile.from_acoustic_data(ac_data, extra_seed)
			var seeded_map: DungeonMapData = gen.build_map_data(seeded_profile)
			_verify_map_data(seeded_map, extra_seed)

		layouts_at_4242[key] = {
			"rooms": map_a.rooms.size(),
			"corridors": map_a.corridors.size(),
			"floors": map_a.floor_cells.size(),
			"obstacles": map_a.obstacles.size(),
			"theme": map_a.visual_theme,
			"corridor_w": dp_a.corridor_width,
		}
		print("[ProfileComparison] %-12s -> %s" % [key, layouts_at_4242[key]])

	# Uncertain & failed_scan must use neutral defaults
	_assert(layouts_at_4242["uncertain"]["theme"] == "uncertain", "Uncertain profile did not use neutral theme")
	_assert(layouts_at_4242["uncertain"]["corridor_w"] == 3, "Uncertain profile did not use neutral corridor_w")
	_assert(layouts_at_4242["failed_scan"]["theme"] == "uncertain", "Failed scan did not use neutral theme")

	# Reflective, Dampened, and Open/Weak must differ from each other
	_assert(layouts_at_4242["reflective"]["theme"] != layouts_at_4242["dampened"]["theme"], "Reflective and Dampened themes must differ")
	_assert(layouts_at_4242["reflective"]["rooms"] != layouts_at_4242["dampened"]["rooms"], "Reflective and Dampened room counts must differ")
	_assert(layouts_at_4242["open_weak"]["corridor_w"] > layouts_at_4242["dampened"]["corridor_w"], "Open/Weak should have wider corridors than Dampened")

	# 1c. Exercise actual tile rendering for every provisional theme and several seeds.
	var visual_tileset: TileSet = load("res://resources/dungeon_tileset.tres")
	_assert(visual_tileset != null, "Dungeon TileSet failed to load")
	if visual_tileset != null:
		var visual_floor := TileMapLayer.new()
		var visual_walls := TileMapLayer.new()
		var visual_decorations := TileMapLayer.new()
		visual_floor.tile_set = visual_tileset
		visual_walls.tile_set = visual_tileset
		visual_decorations.tile_set = visual_tileset
		root.add_child(visual_floor)
		root.add_child(visual_walls)
		root.add_child(visual_decorations)
		var visual_renderer := DungeonRenderer.new()
		visual_renderer.floor_layer = visual_floor
		visual_renderer.wall_layer = visual_walls
		visual_renderer.decoration_layer = visual_decorations
		var visual_spawner := ResourceSpawner.new()
		var seen_theme_tints: Dictionary = {}

		for key in ["reflective", "dampened", "open_weak", "uncertain"]:
			var acoustic_data: AcousticData = MockAcousticProvider.get_profile(key)
			for visual_seed in [101, 2026, 314159]:
				var visual_profile: DungeonProfile = DungeonProfile.from_acoustic_data(acoustic_data, visual_seed)
				var visual_data: DungeonMapData = gen.build_map_data(visual_profile)
				_verify_map_data(visual_data, visual_seed)
				visual_renderer.render(visual_data)
				_assert(visual_floor.get_used_cells().size() == visual_data.floor_cells.size(), "%s seed %d: rendered floor-cell count differs" % [key, visual_seed])
				_assert(visual_walls.get_used_cells().size() == visual_data.wall_cells.size(), "%s seed %d: rendered wall-cell count differs" % [key, visual_seed])

				for cell in visual_data.floor_cells:
					_assert(visual_floor.get_cell_source_id(cell) != -1, "%s seed %d: missing floor tile at %s" % [key, visual_seed, cell])
					_assert(visual_walls.get_cell_source_id(cell) == -1, "%s seed %d: wall overlaps floor at %s" % [key, visual_seed, cell])
				for cell in visual_data.wall_cells:
					_assert(visual_walls.get_cell_source_id(cell) != -1, "%s seed %d: missing wall tile at %s" % [key, visual_seed, cell])
					_assert(visual_floor.get_cell_source_id(cell) == -1, "%s seed %d: floor overlaps wall at %s" % [key, visual_seed, cell])
					var wall_tile: TileData = visual_walls.get_cell_tile_data(cell)
					_assert(wall_tile != null and wall_tile.get_collision_polygons_count(0) > 0, "%s seed %d: wall tile has no collision at %s" % [key, visual_seed, cell])

				_assert(visual_decorations.get_cell_source_id(visual_data.entrance_cell) == -1, "%s seed %d: entrance is covered" % [key, visual_seed])
				_assert(visual_decorations.get_cell_source_id(visual_data.exit_cell) == -1, "%s seed %d: old exit stairs should be removed" % [key, visual_seed])
				_assert(visual_data.has_exit_door(), "%s seed %d: missing north-wall exit_door_cell" % [key, visual_seed])
				if visual_data.has_exit_door():
					_assert(visual_walls.get_cell_source_id(visual_data.exit_door_cell) == 0, "%s seed %d: exit door left tile missing" % [key, visual_seed])
					_assert(visual_walls.get_cell_atlas_coords(visual_data.exit_door_cell) == Vector2i(7, 22), "%s seed %d: exit door left tile wrong coords" % [key, visual_seed])
					_assert(visual_walls.get_cell_atlas_coords(visual_data.exit_door_cell + Vector2i.RIGHT) == Vector2i(8, 22), "%s seed %d: exit door right tile wrong coords" % [key, visual_seed])

				var pickup_rng := RandomNumberGenerator.new()
				pickup_rng.seed = visual_seed ^ 0x517CC1B7
				var pickup_plans: Array[Dictionary] = visual_spawner.plan_spawns(visual_data, visual_profile, pickup_rng)
				_assert(not pickup_plans.is_empty(), "%s seed %d: no pickups available for overlap checks" % [key, visual_seed])
				for plan in pickup_plans:
					var pickup_cell: Vector2i = plan["cell"]
					_assert(visual_data.is_walkable(pickup_cell), "%s seed %d: pickup is not walkable at %s" % [key, visual_seed, pickup_cell])
					_assert(visual_decorations.get_cell_source_id(pickup_cell) == -1, "%s seed %d: decoration covers pickup at %s" % [key, visual_seed, pickup_cell])

				_assert_layer_tiles_defined(visual_floor, visual_tileset, "%s seed %d floor" % [key, visual_seed])
				_assert_layer_tiles_defined(visual_walls, visual_tileset, "%s seed %d wall" % [key, visual_seed])
				_assert_layer_tiles_defined(visual_decorations, visual_tileset, "%s seed %d decoration" % [key, visual_seed])

				var first_floor_snapshot: Dictionary = _tile_layer_snapshot(visual_floor)
				var first_wall_snapshot: Dictionary = _tile_layer_snapshot(visual_walls)
				var first_decoration_snapshot: Dictionary = _tile_layer_snapshot(visual_decorations)
				visual_renderer.render(visual_data)
				_assert(_tile_layer_snapshot(visual_floor) == first_floor_snapshot, "%s seed %d: rendered floor layout is not deterministic" % [key, visual_seed])
				_assert(_tile_layer_snapshot(visual_walls) == first_wall_snapshot, "%s seed %d: rendered wall layout is not deterministic" % [key, visual_seed])
				_assert(_tile_layer_snapshot(visual_decorations) == first_decoration_snapshot, "%s seed %d: rendered decoration layout is not deterministic" % [key, visual_seed])
			var tint_key: String = visual_floor.modulate.to_html()
			_assert(not seen_theme_tints.has(tint_key), "%s visual theme does not have a distinct palette treatment" % key)
			seen_theme_tints[tint_key] = true

		visual_floor.free()
		visual_walls.free()
		visual_decorations.free()
		visual_renderer.free()

	# 1d. Test MaterialDatabase & ResourceSpawner across all 4 acoustic profiles
	var all_mats: Array[MaterialData] = MaterialDatabase.get_all()
	_assert(all_mats.size() >= 6, "Expected >= 6 materials in MaterialDatabase, got %d" % all_mats.size())
	for m in all_mats:
		_assert(not m.id.is_empty() and not m.display_name.is_empty(), "Material missing id/name")
		_assert(m.get_icon() != null, "Material '%s' icon failed to load: %s" % [m.id, m.icon_path])

	var spawner := ResourceSpawner.new()
	var spawn_stats: Dictionary = {}
	for key in ["reflective", "dampened", "open_weak", "uncertain"]:
		var ac_data: AcousticData = MockAcousticProvider.get_profile(key)
		var counts: Dictionary = {}
		var total_nodes: int = 0
		for s in range(25):
			var dp: DungeonProfile = DungeonProfile.from_acoustic_data(ac_data, 1000 + s)
			var mdata: DungeonMapData = gen.build_map_data(dp)
			var reach: Dictionary = mdata.find_reachable_cells(mdata.entrance_cell)
			var rng := RandomNumberGenerator.new()
			rng.seed = 9000 + s
			var plans: Array[Dictionary] = spawner.plan_spawns(mdata, dp, rng)
			_assert(not plans.is_empty(), "No resources planned for '%s' seed %d" % [key, s])
			for entry in plans:
				var cell: Vector2i = entry["cell"]
				var mat: MaterialData = entry["material"]
				_assert(mdata.is_walkable(cell), "Spawned on non-walkable cell %s" % cell)
				_assert(reach.has(cell), "Spawned on unreachable cell %s" % cell)
				_assert(cell != mdata.entrance_cell and cell != mdata.exit_cell, "Spawned on entrance/exit")
				_assert(not mdata.decorations.has(cell) and not mdata.obstacles.has(cell), "Spawned beneath set dressing at %s" % cell)
				counts[mat.id] = counts.get(mat.id, 0) + 1
				total_nodes += 1
		spawn_stats[key] = counts
		print("[ResourceStats] %-10s (total=%d) -> %s" % [key, total_nodes, counts])

	_assert(spawn_stats["reflective"].get("echo_quartz", 0) > spawn_stats["dampened"].get("echo_quartz", 0), "echo_quartz should spawn more in reflective than dampened")
	_assert(spawn_stats["dampened"].get("damp_moss", 0) > spawn_stats["reflective"].get("damp_moss", 0), "damp_moss should spawn more in dampened than reflective")
	_assert(spawn_stats["open_weak"].get("copper_ore", 0) > spawn_stats["dampened"].get("copper_ore", 0), "copper_ore should spawn more in open_weak than dampened")

	# 1d-ml. Verify experimental ML dimension & material integration
	var ml_ref_dp: DungeonProfile = DungeonProfile.from_acoustic_data(MockAcousticProvider.get_profile("reflective"), 4242)
	_assert(ml_ref_dp.use_ml_dims, "Reflective profile should enable experimental ML dims")
	_assert(ml_ref_dp.use_ml_material, "Reflective profile should enable experimental ML material")
	_assert(ml_ref_dp.ml_aspect_ratio < 1.0, "Reflective profile (4.2x6.8m) should skew ml_aspect_ratio < 1.0")
	_assert(ml_ref_dp.surface_material == "Concrete", "Reflective profile should pass Concrete surface_material")

	var ml_off_dp: DungeonProfile = DungeonProfile.from_acoustic_data(MockAcousticProvider.get_profile("open_weak"), 4242)
	_assert(not ml_off_dp.use_ml_dims, "Open/Weak profile (dims_plausible=false) should not enable ML dims")
	_assert(not ml_off_dp.use_ml_material, "Open/Weak profile (0.34 conf) should not enable ML material")
	_assert(is_equal_approx(ml_off_dp.ml_aspect_ratio, 1.0), "Disabled ML dims must keep ml_aspect_ratio at 1.0")

	var weak_rt60_ml: AcousticData = MockAcousticProvider.get_profile("uncertain")
	weak_rt60_ml.dims_plausible = true
	weak_rt60_ml.width_m = 6.5
	weak_rt60_ml.length_m = 3.0
	weak_rt60_ml.height_m = 2.8
	weak_rt60_ml.dominant_material = "Glass"
	weak_rt60_ml.material_confidence = 0.80
	weak_rt60_ml.mic_peak_amplitude = 0.08
	var ml_unc_dp: DungeonProfile = DungeonProfile.from_acoustic_data(weak_rt60_ml, 4242)
	_assert(ml_unc_dp.use_ml_dims, "Weak-RT60 scan with plausible ONNX dims should still apply ML dims")
	_assert(ml_unc_dp.use_ml_material, "Weak-RT60 scan with confident ONNX material should still apply ML material")
	_assert(ml_unc_dp.ml_aspect_ratio > 1.0, "6.5x3.0m ONNX dims should produce ml_aspect_ratio > 1.0")
	_assert(ml_unc_dp.surface_material == "Glass", "Weak-RT60 scan should still pass Glass surface_material")

	var wide_dp := DungeonProfile.default_profile(5151)
	wide_dp.ml_aspect_ratio = 1.5
	var prev_use_presets: bool = gen.use_preset_layouts
	gen.use_preset_layouts = false
	var tall_dp := DungeonProfile.default_profile(5151)
	tall_dp.ml_aspect_ratio = 0.65
	var wide_map: DungeonMapData = gen.build_map_data(wide_dp)
	var tall_map: DungeonMapData = gen.build_map_data(tall_dp)
	gen.use_preset_layouts = prev_use_presets
	_verify_map_data(wide_map, 5151)
	_verify_map_data(tall_map, 5151)
	var wide_sum: int = 0
	for r in wide_map.rooms:
		wide_sum += r.size.x - r.size.y
	var tall_sum: int = 0
	for r in tall_map.rooms:
		tall_sum += r.size.x - r.size.y
	_assert(wide_sum > tall_sum, "Higher ml_aspect_ratio should produce wider rooms than lower ml_aspect_ratio")

	# Replacing a resource set must detach old pickups before adding the new set.
	var replacement_parent := Node2D.new()
	root.add_child(replacement_parent)
	var replacement_profile := DungeonProfile.default_profile(80808)
	var replacement_map := gen.build_map_data(replacement_profile)
	var first_wave := spawner.spawn_for_dungeon(replacement_map, replacement_profile, replacement_parent, replacement_map.seed_value)
	var second_wave := spawner.spawn_for_dungeon(replacement_map, replacement_profile, replacement_parent, replacement_map.seed_value)
	_assert(first_wave.size() == second_wave.size(), "Same-seed resource replacement changed pickup count")
	_assert(replacement_parent.get_child_count() == second_wave.size(), "Regeneration left old pickups active beside replacements")
	if not first_wave.is_empty():
		_assert(first_wave[0].get_parent() == null and first_wave[0].is_queued_for_deletion(), "Replaced pickup remained active in the dungeon")
	replacement_parent.free()

	# 1e. Test CraftingManager, material deduction, separate crafted category & save/load persistence
	var inv_mgr: Node = root.get_node_or_null("InventoryManager")
	var craft_mgr: Node = root.get_node_or_null("CraftingManager")
	_assert(inv_mgr != null and craft_mgr != null, "InventoryManager or CraftingManager AutoLoad missing")
	if inv_mgr != null and craft_mgr != null:
		var test_save: String = "user://test_inventory_save.json"
		var orig_save_path: String = inv_mgr.save_path
		inv_mgr.save_path = test_save
		inv_mgr.clear_all(false)

		# Insufficient materials
		_assert(not craft_mgr.can_craft("resonance_prism"), "Should not be able to craft with empty inventory")
		_assert(not craft_mgr.craft("resonance_prism"), "craft() should fail with insufficient materials")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 0, "crafted_items should remain 0 after failed craft")

		# Successful craft & deduction
		inv_mgr.add_item("echo_quartz", 3)
		inv_mgr.add_item("glass_shard", 1)
		_assert(craft_mgr.can_craft("resonance_prism"), "Should be able to craft resonance_prism")
		_assert(craft_mgr.craft("resonance_prism"), "craft() should succeed when ingredients are present")
		_assert(inv_mgr.get_quantity("echo_quartz") == 1, "echo_quartz should be deducted from 3 to 1")
		_assert(inv_mgr.get_quantity("glass_shard") == 0, "glass_shard should be deducted from 1 to 0")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 1, "resonance_prism should be in crafted_items")
		_assert(inv_mgr.get_quantity("resonance_prism") == 0, "resonance_prism must NOT be in raw materials dict")
		_assert(not craft_mgr.craft("resonance_prism"), "Repeated craft should fail when ingredients were consumed")
		inv_mgr.add_item("echo_quartz", 2)
		inv_mgr.add_item("glass_shard", 1)
		_assert(craft_mgr.craft("resonance_prism"), "Repeated craft should succeed when new ingredients are supplied")
		_assert(inv_mgr.get_quantity("echo_quartz") == 1 and inv_mgr.get_quantity("glass_shard") == 0, "Second craft did not deduct exactly its ingredients")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 2, "Repeated craft did not store both results separately")
		_assert(not craft_mgr.craft("resonance_prism"), "Crafting with insufficient materials should fail again")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 2, "Failed craft changed crafted inventory")

		# Save / load persistence
		_assert(inv_mgr.save_state(test_save), "save_state() failed")
		inv_mgr.clear_all(false)
		_assert(inv_mgr.get_quantity("echo_quartz") == 0 and inv_mgr.get_crafted_quantity("resonance_prism") == 0, "clear_all() failed")
		_assert(inv_mgr.load_state(test_save), "load_state() failed")
		_assert(inv_mgr.get_quantity("echo_quartz") == 1, "load_state() did not restore echo_quartz")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 2, "load_state() did not restore crafted resonance_prism")

		# The visible recipe button must invoke the recipe it belongs to.
		var crafting_panel_scene: PackedScene = load("res://scenes/UI/CraftingPanel.tscn")
		_assert(crafting_panel_scene != null, "CraftingPanel.tscn failed to load")
		if crafting_panel_scene != null:
			var crafting_panel := crafting_panel_scene.instantiate() as PanelContainer
			root.add_child(crafting_panel)
			inv_mgr.add_item("echo_quartz", 2)
			inv_mgr.add_item("glass_shard", 1)
			await process_frame
			var recipe_list: VBoxContainer = crafting_panel.get_node("Margin/VBox/Scroll/RecipeList")
			var prism_button: Button = null
			for btn in recipe_list.find_children("*", "Button", true, false):
				if btn is Button and btn.text == "Craft Resonance Prism":
					prism_button = btn
					break
			_assert(prism_button != null and not prism_button.disabled, "Resonance Prism UI button was unavailable with sufficient materials")
			var crafted_before_ui: int = inv_mgr.get_crafted_quantity("resonance_prism")
			if prism_button != null:
				prism_button.pressed.emit()
				_assert(inv_mgr.get_crafted_quantity("resonance_prism") == crafted_before_ui + 1, "Crafting UI button did not craft its displayed recipe")
			crafting_panel.free()

		# Clean up test save and restore default state
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_save))
		inv_mgr.clear_all(false)
		inv_mgr.save_path = orig_save_path

	# 1f. Test continuous StoryManager + QuestManager progression & persistence
	var story_mgr: Node = root.get_node_or_null("StoryManager")
	var quest_mgr: Node = root.get_node_or_null("QuestManager")
	_assert(story_mgr != null and quest_mgr != null, "StoryManager or QuestManager AutoLoad missing")
	if story_mgr != null and quest_mgr != null and inv_mgr != null and craft_mgr != null:
		var test_story_save: String = "user://test_story_save.json"
		var orig_story_path: String = story_mgr.save_path
		var test_inv_save: String = "user://test_inv_story_save.json"
		var orig_inv_path: String = inv_mgr.save_path

		story_mgr.save_path = test_story_save
		inv_mgr.save_path = test_inv_save
		inv_mgr.clear_all(false)
		story_mgr.reset_story(false)

		# Stage 0: Collect 2 Stone Shards
		_assert(story_mgr.current_stage_index == 0, "Expected stage 0 at start")
		_assert(not quest_mgr.is_objective_ready(), "Stage 0 objective should not be ready yet")
		inv_mgr.add_item("stone_shard", 2)
		_assert(quest_mgr.is_objective_ready(), "Stage 0 objective should be ready after collecting 2 stone_shard")
		_assert(quest_mgr.submit_current_objective(), "Stage 0 submit_current_objective() failed")

		# Automatically unlocked Stage 1: Craft & Submit 1 Resonance Prism
		_assert(story_mgr.current_stage_index == 1, "StoryManager did not advance to stage 1")
		_assert(quest_mgr.current_quest_id == "step_2_craft_prism", "QuestManager did not receive stage 1 objective")
		inv_mgr.add_item("echo_quartz", 2)
		inv_mgr.add_item("glass_shard", 1)
		_assert(craft_mgr.craft("resonance_prism"), "Failed to craft resonance_prism for stage 1")
		_assert(quest_mgr.is_objective_ready(), "Stage 1 objective should be ready after crafting resonance_prism")
		inv_mgr.add_crafted_item("resonance_prism", 1)
		_assert(quest_mgr.submit_current_objective(), "Stage 1 submit_current_objective() failed")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 1, "Submission should consume only the required crafted quantity")
		_assert(quest_mgr.is_completed("step_2_craft_prism"), "Submitted quest was not recorded as completed")
		_assert(not quest_mgr.submit_current_objective(), "Repeated objective submission should fail")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 1, "Repeated submission consumed an extra crafted object")
		inv_mgr.remove_crafted_item("resonance_prism", 1)
		_assert(story_mgr.current_stage_index == 2, "StoryManager did not advance to stage 2")

		# Save & reload story progress
		_assert(story_mgr.save_state(test_story_save), "StoryManager.save_state() failed")
		story_mgr.reset_story(false)
		_assert(story_mgr.current_stage_index == 0, "reset_story() did not reset index")
		_assert(story_mgr.load_state(test_story_save), "StoryManager.load_state() failed")
		_assert(story_mgr.current_stage_index == 2, "load_state() did not restore stage 2")
		_assert(quest_mgr.current_quest_id == "step_3_craft_charm", "load_state() did not restore stage 2 objective")

		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_story_save))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_inv_save))
		inv_mgr.clear_all(false)
		inv_mgr.save_path = orig_inv_path
		story_mgr.save_path = orig_story_path
		story_mgr.reset_story(false)

	# 2. Test live Dungeon.tscn + TileMapLayer + Collision + Regeneration
	var dungeon_scene: PackedScene = load("res://scenes/Dungeon.tscn")
	_assert(dungeon_scene != null, "Dungeon.tscn failed to load")
	if dungeon_scene != null:
		var live_inv: Node = root.get_node_or_null("InventoryManager")
		var inv: Node = live_inv
		var live_story: Node = root.get_node_or_null("StoryManager")
		var saved_story_index: int = live_story.current_stage_index if live_story != null else 0
		var saved_completed_stages: Array[String] = live_story.completed_stages.duplicate() if live_story != null else []
		var saved_story_complete: bool = live_story.is_story_complete if live_story != null else false
		var saved_story_autosave: bool = live_story.auto_save if live_story != null else true
		var original_items: Dictionary = live_inv.items.duplicate(true) if live_inv != null else {}
		var original_crafted: Dictionary = live_inv.crafted_items.duplicate(true) if live_inv != null else {}
		var original_inv_path: String = live_inv.save_path if live_inv != null else ""
		var live_test_save := "user://test_live_dungeon_inventory.json"
		if live_inv != null:
			live_inv.save_path = live_test_save
			live_inv.clear_all(false)
		if live_story != null:
			live_story.auto_save = false
			live_story.reset_story(false)
		var inst: Node2D = dungeon_scene.instantiate()
		root.add_child(inst)
		await process_frame
		await physics_frame

		var floor_layer: TileMapLayer = inst.get_node("FloorLayer")
		var wall_layer: TileMapLayer = inst.get_node("WallLayer")
		var deco_layer: TileMapLayer = inst.get_node("DecorationLayer")
		var dgen: DungeonGenerator = inst.get_node("DungeonGenerator")
		var exit_portal: Area2D = inst.get_node("ExitPortal")
		var entities: Node2D = inst.get_node("Entities")

		_assert(floor_layer.tile_set != null, "FloorLayer tile_set is null")
		_assert(wall_layer.tile_set != null, "WallLayer tile_set is null")
		_assert(floor_layer.tile_set.tile_size == Vector2i(16, 16), "Tile size must be 16x16")

		var map_data: DungeonMapData = dgen.get_last_map_data()
		_assert(map_data != null, "DungeonGenerator.get_last_map_data() is null")
		_assert(entities.get_child_count() == 1, "Expected 1 Player in Entities")

		if map_data != null and entities.get_child_count() == 1:
			var player: CharacterBody2D = entities.get_child(0)
			var objective_label: Label = inst.get_node("UI/SafeArea/Content/ObjectivePanel/VBox/ObjectiveLabel")
			var submit_button: Button = inst.get_node("UI/SafeArea/Content/ObjectivePanel/VBox/SubmitObjectiveButton")
			_assert(objective_label.text.contains("Collect 2 Stone Shards"), "Initial objective UI did not show the active story objective")
			_assert(submit_button.disabled, "Objective submit button should start disabled")
			inv.add_item("stone_shard", 2)
			_assert(not submit_button.disabled, "Objective submit button did not enable when ready")
			inst.call("_on_submit_objective_pressed")
			_assert(live_story.current_stage_index == 1, "Objective submission did not advance storyline")
			_assert(objective_label.text.contains("Craft & Submit 1 Resonance Prism"), "Objective UI did not refresh for the next story stage")
			_assert(submit_button.disabled, "Next objective button should remain disabled until ready")
			var expected_spawn := Vector2(map_data.entrance_cell.x * 16 + 8, map_data.entrance_cell.y * 16 + 8)
			var expected_exit := Vector2(map_data.exit_cell.x * 16 + 8, map_data.exit_cell.y * 16 + 8)
			_assert(player.global_position.is_equal_approx(expected_spawn), "Player not at entrance_cell center")
			_assert(exit_portal.global_position.is_equal_approx(expected_exit), "ExitPortal not at exit_cell center")

			# Verify entrance cell has floor and no wall
			_assert(floor_layer.get_cell_source_id(map_data.entrance_cell) != -1, "No floor tile at player spawn")
			_assert(wall_layer.get_cell_source_id(map_data.entrance_cell) == -1, "Wall tile at player spawn")
			_assert(not map_data.obstacles.has(map_data.entrance_cell), "Obstacle at player spawn")

			# Verify wall tile has physics collision polygon
			var any_wall_cell: Vector2i = map_data.wall_cells.keys()[0]
			var wall_td: TileData = wall_layer.get_cell_tile_data(any_wall_cell)
			_assert(wall_td != null, "Wall TileData is null at %s" % any_wall_cell)
			if wall_td != null:
				_assert(wall_td.get_collision_polygons_count(0) > 0, "Wall tile missing physics collision polygon")

			# Verify physics collision: move player straight into an adjacent wall cell
			var wall_adj: Vector2i = _find_floor_adjacent_to_wall(map_data)
			if wall_adj != Vector2i(-1, -1):
				player.global_position = Vector2(wall_adj.x * 16 + 8, wall_adj.y * 16 + 8)
				await physics_frame
				var dir := Vector2.ZERO
				for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
					if map_data.wall_cells.has(wall_adj + d):
						dir = Vector2(d)
						break
				var collision: KinematicCollision2D = player.move_and_collide(dir * 32.0)
				_assert(collision != null, "Player did not collide with adjacent wall")

			# Verify ResourceNode spawning & collection into InventoryManager
			var resources_node: Node2D = inst.get_node("Resources")
			_assert(resources_node.get_child_count() > 0, "Expected spawned ResourceNode pickups in Dungeon.tscn")
			if resources_node.get_child_count() > 0:
				var first_pickup: ResourcePickup = resources_node.get_child(0)
				var before_qty: int = inv.get_quantity(first_pickup.material_id) if inv != null else 0
				var expected_qty: int = first_pickup.quantity
				var player_for_pickup: Node = entities.get_child(0)
				player_for_pickup.set("global_position", first_pickup.global_position)
				await physics_frame
				await physics_frame
				var mobile_controls: Control = inst.get_node("UI/SafeArea/Content/MobileDungeonControls")
				mobile_controls.call("_interact_nearest_pickup")
				var collected_ok: bool = first_pickup.is_queued_for_deletion()
				_assert(collected_ok, "Mobile Collect control did not collect the nearest pickup")
				if inv != null:
					_assert(inv.get_quantity(first_pickup.material_id) == before_qty + expected_qty, "InventoryManager did not update after collect()")
					_assert(not first_pickup.collect(), "Collected pickup could be collected twice")
					_assert(inv.get_quantity(first_pickup.material_id) == before_qty + expected_qty, "Repeated pickup changed inventory")
					var mat: MaterialData = MaterialDatabase.get_by_id(first_pickup.material_id)
					var inventory_label: Label = inst.get_node("UI/SafeArea/Content/InventoryLabel")
					_assert(inventory_label.text.contains(mat.display_name), "Inventory UI did not update immediately after collection")

				# Desktop E interaction uses the same nearest-pickup path.
				var keyboard_pickup: ResourcePickup = (load("res://scenes/ResourceNode.tscn") as PackedScene).instantiate()
				keyboard_pickup.position = player_for_pickup.get("global_position")
				keyboard_pickup.setup(MaterialDatabase.get_by_id(first_pickup.material_id), 1)
				resources_node.add_child(keyboard_pickup)
				await physics_frame
				var pickup_key := InputEventKey.new()
				pickup_key.keycode = KEY_E
				pickup_key.pressed = true
				var before_keyboard_qty: int = inv.get_quantity(keyboard_pickup.material_id)
				player_for_pickup.call("_unhandled_input", pickup_key)
				_assert(keyboard_pickup.is_queued_for_deletion(), "Desktop E key did not collect a nearby pickup")
				_assert(inv.get_quantity(keyboard_pickup.material_id) == before_keyboard_qty + 1, "Desktop collection did not update inventory")
				player_for_pickup.call("_unhandled_input", pickup_key)
				_assert(inv.get_quantity(keyboard_pickup.material_id) == before_keyboard_qty + 1, "Repeated E input duplicated a pickup")
				var stale_pickup: ResourcePickup = (load("res://scenes/ResourceNode.tscn") as PackedScene).instantiate()
				stale_pickup.setup(MaterialDatabase.get_by_id(keyboard_pickup.material_id), 1)
				resources_node.add_child(stale_pickup)
				player_for_pickup.call("register_nearby_pickup", stale_pickup)
				stale_pickup.queue_free()
				var before_stale_interaction: int = inv.get_quantity(stale_pickup.material_id)
				var stale_collected: bool = bool(player_for_pickup.call("interact_nearest_pickup"))
				_assert(not stale_collected, "Queued pickup was collected while a dungeon was being replaced")
				_assert(inv.get_quantity(stale_pickup.material_id) == before_stale_interaction, "Queued pickup duplicated inventory")

			# Verify regeneration across 5 consecutive calls
			for r in range(5):
				var prev_seed: int = dgen.get_last_map_data().seed_value
				var items_before_regen: Dictionary = inv.items.duplicate(true) if inv != null else {}
				var crafted_before_regen: Dictionary = inv.crafted_items.duplicate(true) if inv != null else {}
				var story_stage_before_regen: int = live_story.current_stage_index if live_story != null else -1
				await inst.regenerate_new_seed()
				var new_data: DungeonMapData = dgen.get_last_map_data()
				_assert(new_data != null and not new_data.rooms.is_empty(), "Regeneration %d produced empty map" % r)
				_assert(new_data.seed_value != prev_seed, "Regeneration %d did not change seed" % r)
				_verify_map_data(new_data, new_data.seed_value)
				var new_spawn := Vector2(new_data.entrance_cell.x * 16 + 8, new_data.entrance_cell.y * 16 + 8)
				_assert(player.global_position.is_equal_approx(new_spawn), "Player did not move to new spawn after regen %d (got %s, expected %s)" % [r, player.global_position, new_spawn])
				if inv != null:
					_assert(inv.items == items_before_regen and inv.crafted_items == crafted_before_regen, "Dungeon regeneration reset or duplicated persistent inventory")
				if live_story != null:
					_assert(live_story.current_stage_index == story_stage_before_regen, "Dungeon regeneration reset story progress")
				var pickup_positions: Dictionary = {}
				for regen_pickup in inst.get_node("Resources").get_children():
					var cell := Vector2i(roundi(regen_pickup.position.x / 16.0 - 0.5), roundi(regen_pickup.position.y / 16.0 - 0.5))
					_assert(not pickup_positions.has(cell), "Regenerated dungeon spawned duplicate pickups at %s" % cell)
					pickup_positions[cell] = true

		var items_before_reentry: Dictionary = inv.items.duplicate(true) if inv != null else {}
		var crafted_before_reentry: Dictionary = inv.crafted_items.duplicate(true) if inv != null else {}
		var story_before_reentry: int = live_story.current_stage_index if live_story != null else -1
		inst.free()
		await process_frame
		var reentered: Node2D = dungeon_scene.instantiate()
		root.add_child(reentered)
		await process_frame
		await physics_frame
		if inv != null:
			_assert(inv.items == items_before_reentry and inv.crafted_items == crafted_before_reentry, "Leaving and re-entering reset or duplicated saved inventory")
		if live_story != null:
			_assert(live_story.current_stage_index == story_before_reentry, "Leaving and re-entering reset story progress")
		var reentered_resources: Node2D = reentered.get_node("Resources")
		var reentered_cells: Dictionary = {}
		for reentry_pickup in reentered_resources.get_children():
			var cell := Vector2i(roundi(reentry_pickup.position.x / 16.0 - 0.5), roundi(reentry_pickup.position.y / 16.0 - 0.5))
			_assert(not reentered_cells.has(cell), "Re-entered dungeon contains duplicate pickups at %s" % cell)
			reentered_cells[cell] = true
		reentered.free()
		await process_frame
		if live_inv != null:
			live_inv.clear_all(false)
			for item_id in original_items:
				live_inv.items[item_id] = original_items[item_id]
			for object_id in original_crafted:
				live_inv.crafted_items[object_id] = original_crafted[object_id]
			live_inv.save_path = original_inv_path
			DirAccess.remove_absolute(ProjectSettings.globalize_path(live_test_save))
		if live_story != null:
			live_story.current_stage_index = saved_story_index
			live_story.completed_stages = saved_completed_stages
			live_story.is_story_complete = saved_story_complete
			live_story.auto_save = saved_story_autosave
			var quest_manager: Node = root.get_node_or_null("QuestManager")
			if quest_manager != null:
				quest_manager.completed_quests = saved_completed_stages.duplicate()
			live_story.call("_activate_current_stage")

	print("=== Checks run: %d | Failures: %d ===" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)

func _verify_map_data(data: DungeonMapData, seed_val: int) -> void:
	_assert(data.rooms.size() >= 2, "Seed %d: expected >= 2 rooms, got %d" % [seed_val, data.rooms.size()])

	# No room overlaps
	for i in range(data.rooms.size()):
		for j in range(i + 1, data.rooms.size()):
			_assert(not data.rooms[i].intersects(data.rooms[j]), "Seed %d: rooms %d and %d overlap" % [seed_val, i, j])

	# Player spawn & exit are walkable
	_assert(data.is_walkable(data.entrance_cell), "Seed %d: entrance_cell not walkable" % seed_val)
	_assert(data.is_walkable(data.exit_cell), "Seed %d: exit_cell not walkable" % seed_val)
	if data.rooms.size() >= 2:
		_assert(data.exit_cell != data.entrance_cell, "Seed %d: exit_cell equals entrance_cell" % seed_val)

	# Reachability: every room center and exit_cell reachable from entrance_cell
	var dists: Dictionary = data.find_reachable_cells(data.entrance_cell)
	_assert(dists.has(data.exit_cell), "Seed %d: exit_cell unreachable from entrance_cell" % seed_val)
	for i in range(data.rooms.size()):
		var c: Vector2i = data.rooms[i].get_center()
		_assert(dists.has(c), "Seed %d: room %d center %s unreachable" % [seed_val, i, c])

	# Entrance-to-exit and entrance-to-room-center paths stay clear of all set dressing.
	var route_targets: Array[Vector2i] = [data.exit_cell]
	for room in data.rooms:
		route_targets.append(room.get_center())
	for target in route_targets:
		var route_cell: Vector2i = target
		_assert(not data.obstacles.has(route_cell) and not data.decorations.has(route_cell), "Seed %d: route target %s covered by set dressing" % [seed_val, route_cell])
		while route_cell != data.entrance_cell and dists.has(route_cell):
			var previous := route_cell
			for dir in [Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN]:
				var candidate: Vector2i = route_cell + dir
				if dists.has(candidate) and int(dists[candidate]) == int(dists[route_cell]) - 1:
					previous = candidate
					break
			_assert(not data.obstacles.has(route_cell) and not data.decorations.has(route_cell), "Seed %d: critical route blocked/decorated at %s" % [seed_val, route_cell])
			if previous == route_cell:
				break
			route_cell = previous
	_assert(not data.obstacles.has(data.entrance_cell) and not data.decorations.has(data.entrance_cell), "Seed %d: entrance covered by set dressing" % seed_val)

func _find_floor_adjacent_to_wall(data: DungeonMapData) -> Vector2i:
	for cell in data.floor_cells:
		if not data.is_walkable(cell):
			continue
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if data.wall_cells.has(cell + d):
				return cell
	return Vector2i(-1, -1)

func _tile_layer_snapshot(layer: TileMapLayer) -> Dictionary:
	var snapshot: Dictionary = {}
	for cell in layer.get_used_cells():
		snapshot[cell] = Vector3i(
			layer.get_cell_source_id(cell),
			layer.get_cell_atlas_coords(cell).x,
			layer.get_cell_atlas_coords(cell).y
		)
	return snapshot

func _assert_layer_tiles_defined(layer: TileMapLayer, tileset: TileSet, context: String) -> void:
	for cell in layer.get_used_cells():
		var source_id: int = layer.get_cell_source_id(cell)
		var atlas_coords: Vector2i = layer.get_cell_atlas_coords(cell)
		var atlas_source: TileSetAtlasSource = tileset.get_source(source_id) as TileSetAtlasSource
		_assert(atlas_source != null and atlas_source.has_tile(atlas_coords), "%s: references missing tile %s at %s" % [context, atlas_coords, cell])
