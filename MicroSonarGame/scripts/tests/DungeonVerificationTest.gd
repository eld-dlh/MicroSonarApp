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

	# 1c. Test MaterialDatabase & ResourceSpawner across all 4 acoustic profiles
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
				counts[mat.id] = counts.get(mat.id, 0) + 1
				total_nodes += 1
		spawn_stats[key] = counts
		print("[ResourceStats] %-10s (total=%d) -> %s" % [key, total_nodes, counts])

	_assert(spawn_stats["reflective"].get("echo_quartz", 0) > spawn_stats["dampened"].get("echo_quartz", 0), "echo_quartz should spawn more in reflective than dampened")
	_assert(spawn_stats["dampened"].get("damp_moss", 0) > spawn_stats["reflective"].get("damp_moss", 0), "damp_moss should spawn more in dampened than reflective")
	_assert(spawn_stats["open_weak"].get("copper_ore", 0) > spawn_stats["dampened"].get("copper_ore", 0), "copper_ore should spawn more in open_weak than dampened")

	# 1d. Test CraftingManager, material deduction, separate crafted category & save/load persistence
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

		# Save / load persistence
		_assert(inv_mgr.save_state(test_save), "save_state() failed")
		inv_mgr.clear_all(false)
		_assert(inv_mgr.get_quantity("echo_quartz") == 0 and inv_mgr.get_crafted_quantity("resonance_prism") == 0, "clear_all() failed")
		_assert(inv_mgr.load_state(test_save), "load_state() failed")
		_assert(inv_mgr.get_quantity("echo_quartz") == 1, "load_state() did not restore echo_quartz")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 1, "load_state() did not restore crafted resonance_prism")

		# Clean up test save and restore default state
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_save))
		inv_mgr.clear_all(false)
		inv_mgr.save_path = orig_save_path

	# 1e. Test continuous StoryManager + QuestManager progression & persistence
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
		_assert(quest_mgr.submit_current_objective(), "Stage 1 submit_current_objective() failed")
		_assert(inv_mgr.get_crafted_quantity("resonance_prism") == 0, "Submitting crafted object should consume it")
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
				var inv: Node = root.get_node_or_null("InventoryManager")
				var before_qty: int = inv.get_quantity(first_pickup.material_id) if inv != null else 0
				var expected_qty: int = first_pickup.quantity
				var collected_ok: bool = first_pickup.collect()
				_assert(collected_ok, "ResourcePickup.collect() returned false")
				if inv != null:
					_assert(inv.get_quantity(first_pickup.material_id) == before_qty + expected_qty, "InventoryManager did not update after collect()")

			# Verify regeneration across 5 consecutive calls
			for r in range(5):
				var prev_seed: int = dgen.get_last_map_data().seed_value
				await inst.regenerate_new_seed()
				var new_data: DungeonMapData = dgen.get_last_map_data()
				_assert(new_data != null and not new_data.rooms.is_empty(), "Regeneration %d produced empty map" % r)
				_assert(new_data.seed_value != prev_seed, "Regeneration %d did not change seed" % r)
				_verify_map_data(new_data, new_data.seed_value)
				var new_spawn := Vector2(new_data.entrance_cell.x * 16 + 8, new_data.entrance_cell.y * 16 + 8)
				_assert(player.global_position.is_equal_approx(new_spawn), "Player did not move to new spawn after regen %d (got %s, expected %s)" % [r, player.global_position, new_spawn])

		inst.free()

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

func _find_floor_adjacent_to_wall(data: DungeonMapData) -> Vector2i:
	for cell in data.floor_cells:
		if not data.is_walkable(cell):
			continue
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if data.wall_cells.has(cell + d):
				return cell
	return Vector2i(-1, -1)
