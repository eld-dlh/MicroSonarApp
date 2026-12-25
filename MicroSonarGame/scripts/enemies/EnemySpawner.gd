## EnemySpawner.gd
## Spawns a single Orc enemy type per dungeon (no two enemy types in the same dungeon).
## Only a subset of outer rooms spawn enemies; each active room spawns 2 to 4 orcs
## scaled by the room's area (bigger rooms get more, smaller rooms get fewer).
class_name EnemySpawner
extends Node

const ENEMY_SCENE: PackedScene = preload("res://scenes/OrcEnemy.tscn")
const TILE_SIZE: int = 16
const MIN_PER_ROOM: int = 2
const MAX_PER_ROOM: int = 4

const THEME_ENEMY_MAP: Dictionary = {
	"dampened": "orc1",
	"reflective": "orc2",
	"open_weak": "orc3",
}
const ALL_VARIANTS: Array[String] = ["orc1", "orc2", "orc3"]

static func choose_variant_for_dungeon(profile: DungeonProfile, seed_val: int) -> String:
	var theme: String = profile.visual_theme if profile != null else "uncertain"
	if THEME_ENEMY_MAP.has(theme):
		return str(THEME_ENEMY_MAP[theme])
	return ALL_VARIANTS[absi(seed_val) % ALL_VARIANTS.size()]

static func target_count_for_room(room: Rect2i) -> int:
	var area: int = room.size.x * room.size.y
	if area >= 64:
		return 4
	if area >= 36:
		return 3
	return 2

func spawn_for_dungeon(
	map_data: DungeonMapData,
	profile: DungeonProfile,
	container: Node2D,
	seed_val: int,
	resources_container: Node2D = null,
	atmosphere_container: Node2D = null
) -> int:
	if container == null:
		return 0
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

	if map_data == null or map_data.rooms.size() <= 1:
		return 0

	var variant := choose_variant_for_dungeon(profile, seed_val)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val ^ 0x5EEDBEEF

	var blocked := _collect_blocked_cells(map_data, resources_container, atmosphere_container)

	var eligible_rooms: Array[Dictionary] = []
	for idx in range(1, map_data.rooms.size()):
		var room: Rect2i = map_data.rooms[idx]
		var pool := _gather_room_candidates(map_data, room, blocked)
		if pool.size() >= MIN_PER_ROOM:
			eligible_rooms.append({
				"index": idx,
				"room": room,
				"pool": pool,
				"area": room.size.x * room.size.y,
			})

	if eligible_rooms.is_empty():
		return 0

	# Shuffle eligible outer rooms, then leave some rooms enemy-free (roughly half get packs).
	_shuffle_dicts(eligible_rooms, rng)
	var outer_total: int = map_data.rooms.size() - 1
	var max_active_rooms: int = maxi(1, outer_total - 1) if outer_total >= 2 else 1
	var active_room_goal: int = clampi(ceili(float(outer_total) * 0.5), 1, max_active_rooms)

	var spawned_total := 0
	var active_rooms_used := 0
	for entry in eligible_rooms:
		if active_rooms_used >= active_room_goal:
			break
		var room: Rect2i = entry["room"]
		var pool: Array = entry["pool"]
		var desired: int = clampi(target_count_for_room(room), MIN_PER_ROOM, mini(MAX_PER_ROOM, pool.size()))
		if desired < MIN_PER_ROOM:
			continue

		var room_placed: Array[Vector2i] = []
		for _n in range(desired):
			if pool.is_empty():
				break
			var chosen := _pick_spaced_cell(pool, room_placed, rng)
			blocked[chosen] = true
			room_placed.append(chosen)
			var enemy := ENEMY_SCENE.instantiate() as CharacterBody2D
			if enemy == null:
				continue
			var pos := Vector2(chosen.x * TILE_SIZE + TILE_SIZE * 0.5, chosen.y * TILE_SIZE + TILE_SIZE * 0.5)
			container.add_child(enemy)
			enemy.call("setup", variant, pos)
			spawned_total += 1

		if room_placed.size() >= MIN_PER_ROOM:
			active_rooms_used += 1

	print("[EnemySpawner] Spawned %d %s enemy(s) across %d/%d outer rooms (theme='%s')" % [
		spawned_total, variant, active_rooms_used, outer_total,
		profile.visual_theme if profile != null else "uncertain"
	])
	return spawned_total

func _gather_room_candidates(map_data: DungeonMapData, room: Rect2i, blocked: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for x in range(room.position.x + 1, room.end.x - 1):
		for y in range(room.position.y + 1, room.end.y - 1):
			var cell := Vector2i(x, y)
			if blocked.has(cell) or not map_data.is_walkable(cell):
				continue
			if absi(cell.x - map_data.entrance_cell.x) + absi(cell.y - map_data.entrance_cell.y) <= 3:
				continue
			if absi(cell.x - map_data.exit_cell.x) + absi(cell.y - map_data.exit_cell.y) <= 1:
				continue
			cells.append(cell)
	return cells

func _pick_spaced_cell(pool: Array, placed_cells: Array[Vector2i], rng: RandomNumberGenerator) -> Vector2i:
	var spaced: Array[Vector2i] = []
	for c: Vector2i in pool:
		var ok := true
		for p in placed_cells:
			if absi(c.x - p.x) + absi(c.y - p.y) < 2:
				ok = false
				break
		if ok:
			spaced.append(c)
	var pick_from: Array = spaced if not spaced.is_empty() else pool
	var idx := rng.randi() % pick_from.size()
	var chosen: Vector2i = pick_from[idx]
	pool.erase(chosen)
	return chosen

func _shuffle_dicts(arr: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

func _collect_blocked_cells(map_data: DungeonMapData, resources_container: Node2D, atmosphere_container: Node2D) -> Dictionary:
	var blocked: Dictionary = {
		map_data.entrance_cell: true,
		map_data.exit_cell: true,
	}
	if map_data.has_exit_door():
		blocked[map_data.exit_cell + Vector2i.RIGHT] = true
	for cell in map_data.obstacles:
		blocked[cell] = true
	for cell in map_data.decorations:
		blocked[cell] = true
	for holder in [resources_container, atmosphere_container]:
		if holder == null:
			continue
		for child in holder.get_children():
			if child is Node2D and not child.is_queued_for_deletion():
				var cell := Vector2i(
					floori((child as Node2D).position.x / float(TILE_SIZE)),
					floori((child as Node2D).position.y / float(TILE_SIZE))
				)
				blocked[cell] = true
	return blocked
