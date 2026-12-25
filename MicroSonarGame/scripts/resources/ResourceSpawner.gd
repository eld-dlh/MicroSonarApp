## ResourceSpawner.gd
## Spawns collectible ResourceNode instances inside reachable walkable room cells
## using weights driven by the active DungeonProfile's acoustic category and confidence.
## Material definitions are loaded from MaterialDatabase (data/materials.json).
class_name ResourceSpawner
extends Node

const RESOURCE_NODE_SCENE: PackedScene = preload("res://scenes/ResourceNode.tscn")
const TILE_SIZE: int = 16

## Experimental ONNX surface material spawn weight multipliers (scaled by material_confidence).
const ML_MATERIAL_BOOSTS: Dictionary = {
	"Concrete": {"stone_shard": 1.6, "iron_ore": 1.4},
	"Glass":    {"glass_shard": 1.8, "echo_quartz": 1.4},
	"Wood":     {"timber_scrap": 1.8, "amber_resin": 1.4},
	"Carpet":   {"damp_moss": 1.8},
	"Drywall":  {"stone_shard": 1.2, "copper_ore": 1.2},
}

signal resources_spawned(count: int)

## Pure planning method: returns an Array of Dictionaries:
## { "cell": Vector2i, "material": MaterialData, "quantity": int }
## Guarantees every spawn cell is walkable, reachable from entrance_cell,
## and not on entrance_cell, exit_cell, or an obstacle.
func plan_spawns(map_data: DungeonMapData, profile: DungeonProfile, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var plans: Array[Dictionary] = []
	if map_data == null or map_data.rooms.is_empty():
		return plans

	var materials: Array[MaterialData] = MaterialDatabase.get_all()
	if materials.is_empty():
		return plans

	var reachable: Dictionary = map_data.find_reachable_cells(map_data.entrance_cell)
	var used_cells: Dictionary = {
		map_data.entrance_cell: true,
		map_data.exit_cell: true,
	}
	if map_data.has_exit_door():
		used_cells[map_data.exit_cell + Vector2i.RIGHT] = true

	var weights: Array[float] = []
	var total_weight: float = 0.0
	var ml_boost_map: Dictionary = ML_MATERIAL_BOOSTS.get(profile.surface_material, {}) if profile.use_ml_material else {}
	var ml_conf: float = clampf(profile.material_confidence, 0.0, 1.0)
	for mat in materials:
		var w: float = mat.get_spawn_weight(profile.interpreted_category, profile.confidence_score)
		if ml_boost_map.has(mat.id):
			w *= lerpf(1.0, float(ml_boost_map[mat.id]), ml_conf)
		weights.append(w)
		total_weight += w

	if total_weight <= 0.0:
		return plans

	for room_idx in range(map_data.rooms.size()):
		var room: Rect2i = map_data.rooms[room_idx]
		var candidates: Array[Vector2i] = []
		for x in range(room.position.x, room.end.x):
			for y in range(room.position.y, room.end.y):
				var cell := Vector2i(x, y)
				if used_cells.has(cell):
					continue
				if absi(cell.x - map_data.entrance_cell.x) + absi(cell.y - map_data.entrance_cell.y) <= 1:
					continue
				# Keep solid and walkable set dressing visually separate from pickups.
				if map_data.decorations.has(cell):
					continue
				if map_data.is_walkable(cell) and reachable.has(cell):
					candidates.append(cell)

		if candidates.is_empty():
			continue

		# Starting room gets at most 1 node; other rooms get 1..2 nodes
		var spawn_count: int = 1 if room_idx == 0 else rng.randi_range(1, mini(2, candidates.size()))
		for _s in range(spawn_count):
			if candidates.is_empty():
				break
			var pick_idx: int = rng.randi() % candidates.size()
			var chosen_cell: Vector2i = candidates[pick_idx]
			candidates.remove_at(pick_idx)
			used_cells[chosen_cell] = true

			var mat: MaterialData = _pick_weighted_material(materials, weights, total_weight, rng)
			var qty: int = rng.randi_range(mat.min_quantity, mat.max_quantity)
			plans.append({
				"cell": chosen_cell,
				"material": mat,
				"quantity": qty,
			})

	return plans

## Instantiate ResourceNode pickups inside container_parent from DungeonMapData + DungeonProfile.
func spawn_for_dungeon(map_data: DungeonMapData, profile: DungeonProfile, container_parent: Node2D, seed_val: int = 0) -> Array[ResourcePickup]:
	var spawned: Array[ResourcePickup] = []
	if container_parent == null:
		push_error("[ResourceSpawner] container_parent is null")
		return spawned

	for child in container_parent.get_children():
		container_parent.remove_child(child)
		child.queue_free()

	var rng := RandomNumberGenerator.new()
	rng.seed = (seed_val if seed_val != 0 else profile.random_seed) ^ 0x517CC1B7

	var plans: Array[Dictionary] = plan_spawns(map_data, profile, rng)
	for entry in plans:
		var pickup: ResourcePickup = RESOURCE_NODE_SCENE.instantiate()
		var cell: Vector2i = entry["cell"]
		pickup.position = Vector2(cell.x * TILE_SIZE + TILE_SIZE * 0.5, cell.y * TILE_SIZE + TILE_SIZE * 0.5)
		pickup.setup(entry["material"], entry["quantity"])
		container_parent.add_child(pickup)
		spawned.append(pickup)

	resources_spawned.emit(spawned.size())
	print("[ResourceSpawner] Spawned %d resource nodes for category '%s'" % [spawned.size(), profile.interpreted_category])
	return spawned

func _pick_weighted_material(materials: Array[MaterialData], weights: Array[float], total_weight: float, rng: RandomNumberGenerator) -> MaterialData:
	var roll: float = rng.randf() * total_weight
	var acc: float = 0.0
	for i in range(materials.size()):
		acc += weights[i]
		if roll <= acc:
			return materials[i]
	return materials[materials.size() - 1]
