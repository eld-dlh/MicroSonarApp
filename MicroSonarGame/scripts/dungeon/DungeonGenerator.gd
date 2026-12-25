## DungeonGenerator.gd
## Top-level dungeon orchestrator.
## Produces an abstract DungeonMapData solely from DungeonProfile parameters
## (never reading raw AcousticData) and hands it to DungeonRenderer.
class_name DungeonGenerator
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------
signal generation_started()
signal generation_finished(room_count: int, corridor_count: int)

# ---------------------------------------------------------------------------
# Exports
# ---------------------------------------------------------------------------
@export var renderer: DungeonRenderer = null
@export var use_preset_layouts: bool = true
@export var preferred_size_tier: String = ""
@export var preferred_shape_archetype: String = ""

# ---------------------------------------------------------------------------
# Internal state
# ---------------------------------------------------------------------------
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_map_data: DungeonMapData = null
var _profile: DungeonProfile = null

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Build abstract dungeon layout data without touching any rendering nodes.
func build_map_data(profile: DungeonProfile) -> DungeonMapData:
	if use_preset_layouts:
		var preset_data: DungeonMapData = LayoutLoader.build_map_data_for_profile(
			profile,
			preferred_size_tier,
			preferred_shape_archetype
		)
		if preset_data != null:
			preset_data.surface_material = profile.surface_material
			_last_map_data = preset_data
			return preset_data

	var data := DungeonMapData.new()
	data.seed_value = profile.random_seed
	data.width = RoomGenerator.MAP_WIDTH
	data.height = RoomGenerator.MAP_HEIGHT
	data.visual_theme = profile.visual_theme
	data.surface_material = profile.surface_material

	_rng.seed = profile.random_seed

	# 1. Generate non-overlapping rooms
	var room_gen := RoomGenerator.new()
	room_gen.rng = _rng
	data.rooms = room_gen.generate_rooms(profile)

	# 2. Connect rooms with MST + optional extra loops
	var corridor_gen := CorridorGenerator.new()
	corridor_gen.rng = _rng
	data.corridors = corridor_gen.connect_rooms(data.rooms, profile.corridor_width, profile.extra_loop_chance)

	# 3. Populate walkable floor cells
	for room in data.rooms:
		_add_rect_cells(room, data.floor_cells)

	# 4. Apply room shape variation (corner cutouts on larger rooms before corridors stamp over)
	if profile.room_shape_variation > 0.0:
		_carve_room_corners(data, profile.room_shape_variation)

	for corridor in data.corridors:
		_add_rect_cells(corridor, data.floor_cells)

	# 5. Surround all floor cells with wall cells (8-connected border)
	for cell in data.floor_cells:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var nb := Vector2i(cell.x + dx, cell.y + dy)
				if not data.floor_cells.has(nb):
					data.wall_cells[nb] = true

	# 6. Place entrance in Room 0 and exit in the farthest reachable room
	if not data.rooms.is_empty():
		data.entrance_cell = data.rooms[0].get_center()
		var distances: Dictionary = data.find_reachable_cells(data.entrance_cell)

		var best_exit: Vector2i = data.entrance_cell
		var best_dist: int = -1
		for i in range(1, data.rooms.size()):
			var center: Vector2i = data.rooms[i].get_center()
			if distances.has(center) and distances[center] > best_dist:
				best_dist = distances[center]
				best_exit = center
		data.exit_cell = best_exit
		DungeonMapData.resolve_exit_door(data)

		# 7. Place profile-styled floor decorations and safe interior obstacles
		_populate_decorations_and_obstacles(data, profile.obstacle_density, profile.obstacle_style)

	_last_map_data = data
	return data

## Generate and render the dungeon. Must be called after the scene is ready.
func generate(profile: DungeonProfile) -> void:
	_profile = profile
	generation_started.emit()
	print("[DungeonGenerator] Generating — %s" % profile.describe())

	var data: DungeonMapData = build_map_data(profile)

	if renderer != null:
		renderer.render(data)
	else:
		push_warning("[DungeonGenerator] renderer not assigned; skipping visual render")

	generation_finished.emit(data.rooms.size(), data.corridors.size())
	print("[DungeonGenerator] Done — %d rooms, %d corridors, entrance=%s, exit=%s" % [
		data.rooms.size(), data.corridors.size(), data.entrance_cell, data.exit_cell
	])

	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.notify_dungeon_ready()

func get_last_map_data() -> DungeonMapData:
	return _last_map_data

# ---------------------------------------------------------------------------
# Private
# ---------------------------------------------------------------------------

func _add_rect_cells(rect: Rect2i, target: Dictionary) -> void:
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			target[Vector2i(x, y)] = true

func _carve_room_corners(data: DungeonMapData, shape_var: float) -> void:
	for room in data.rooms:
		if room.size.x < 6 or room.size.y < 6:
			continue
		if _rng.randf() >= shape_var:
			continue
		# Carve 1 random 2x2 corner notch (never touching room center)
		var corners: Array[Rect2i] = [
			Rect2i(room.position.x, room.position.y, 2, 2),
			Rect2i(room.end.x - 2, room.position.y, 2, 2),
			Rect2i(room.position.x, room.end.y - 2, 2, 2),
			Rect2i(room.end.x - 2, room.end.y - 2, 2, 2),
		]
		var notch: Rect2i = corners[_rng.randi() % corners.size()]
		var center: Vector2i = room.get_center()
		for x in range(notch.position.x, notch.end.x):
			for y in range(notch.position.y, notch.end.y):
				var cell := Vector2i(x, y)
				if cell != center:
					data.floor_cells.erase(cell)

func _populate_decorations_and_obstacles(data: DungeonMapData, obstacle_density: float, obstacle_style: String) -> void:
	var decor_tags: Array[String] = ["crack", "crack", "sack"]
	var critical_path: Dictionary = _critical_route_cells(data)
	var decor_prob: float = 0.06
	if obstacle_style == "organic":
		decor_tags = ["crack", "sack", "crystal"]
		decor_prob = 0.11
	elif obstacle_style == "geometric":
		decor_tags = ["crack", "crack", "crystal"]
	elif obstacle_style == "sparse":
		decor_prob = 0.03

	var exit_r: Vector2i = data.exit_cell + Vector2i.RIGHT
	for cell in data.floor_cells:
		if cell == data.entrance_cell or cell == data.exit_cell or (data.has_exit_door() and cell == exit_r):
			continue
		if critical_path.has(cell):
			continue
		if _rng.randf() < decor_prob:
			data.decorations[cell] = decor_tags[_rng.randi() % decor_tags.size()]

	var room_centers: Dictionary = {}
	for room in data.rooms:
		room_centers[room.get_center()] = true

	var obstacle_prob: float = clampf(obstacle_density * 0.28, 0.01, 0.14)
	for room in data.rooms:
		if room.size.x < 5 or room.size.y < 5:
			continue
		if obstacle_style == "geometric":
			# Place symmetric corner-interior pillars (crates) inside larger rooms
			var offsets: Array[Vector2i] = [
				Vector2i(room.position.x + 1, room.position.y + 1),
				Vector2i(room.end.x - 2, room.position.y + 1),
				Vector2i(room.position.x + 1, room.end.y - 2),
				Vector2i(room.end.x - 2, room.end.y - 2),
			]
			if _rng.randf() < clampf(obstacle_density * 2.0, 0.2, 0.85):
				for cell in offsets:
					if not data.floor_cells.has(cell) or room_centers.has(cell):
						continue
					if critical_path.has(cell):
						continue
					if _manhattan(cell, data.entrance_cell) <= 1 or _manhattan(cell, data.exit_cell) <= 1:
						continue
					data.decorations.erase(cell)
					data.obstacles[cell] = "crate"
		else:
			var tag: String = "barrel" if obstacle_style == "organic" else "crate"
			for x in range(room.position.x + 1, room.end.x - 1):
				for y in range(room.position.y + 1, room.end.y - 1):
					var cell := Vector2i(x, y)
					if not data.floor_cells.has(cell) or room_centers.has(cell):
						continue
					if critical_path.has(cell):
						continue
					if _manhattan(cell, data.entrance_cell) <= 1 or _manhattan(cell, data.exit_cell) <= 1:
						continue
					if _rng.randf() < obstacle_prob:
						data.decorations.erase(cell)
						data.obstacles[cell] = tag if obstacle_style != "neutral" else (["crate", "barrel"][_rng.randi() % 2])

func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

## Reserve one deterministic entrance-to-exit route for gameplay-critical cells.
## Visual-only floor cracks may still be drawn there, but solid props are not.
func _critical_route_cells(data: DungeonMapData) -> Dictionary:
	var route: Dictionary = {}
	var distances: Dictionary = data.find_reachable_cells(data.entrance_cell)
	var targets: Array[Vector2i] = [data.exit_cell]
	for room in data.rooms:
		targets.append(room.get_center())
	for target in targets:
		if not distances.has(target):
			continue
		var current: Vector2i = target
		route[current] = true
		while current != data.entrance_cell:
			var next_cell := current
			for dir in [Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN]:
				var candidate: Vector2i = current + dir
				if distances.has(candidate) and int(distances[candidate]) == int(distances[current]) - 1:
					next_cell = candidate
					break
			if next_cell == current:
				break
			current = next_cell
			route[current] = true
	return route
