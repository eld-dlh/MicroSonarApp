## DungeonMapData.gd
## Pure abstract representation of a generated dungeon layout.
## Completely independent of Godot TileSet assets, filenames, or scene nodes.
## Produced by DungeonGenerator.build_map_data() and consumed by DungeonRenderer.
class_name DungeonMapData
extends RefCounted

var seed_value: int = 0
var width: int = 80
var height: int = 60
var visual_theme: String = "uncertain"
var surface_material: String = "Drywall"

var rooms: Array[Rect2i] = []
var corridors: Array[Rect2i] = []

## Tile coordinate sets (Vector2i -> true)
var floor_cells: Dictionary = {}
var wall_cells: Dictionary = {}

## Abstract navigation anchors (tile coordinates)
var entrance_cell: Vector2i = Vector2i.ZERO
var exit_cell: Vector2i = Vector2i.ZERO
var exit_door_cell: Vector2i = Vector2i(-1, -1)  ## Left wall cell of the 2x2 north-wall wooden exit door

## Optional decorations & solid obstacles (Vector2i -> semantic tag string)
## Tags: "crack", "sack" (walkable decorations) | "crate", "barrel" (solid obstacles)
var decorations: Dictionary = {}
var obstacles: Dictionary = {}

## True if a 2x2 north-wall wooden exit door anchor has been resolved.
func has_exit_door() -> bool:
	return exit_door_cell.x >= 0 and exit_door_cell.y >= 0

## True if cell is a walkable floor tile with no wall and no solid obstacle.
func is_walkable(cell: Vector2i) -> bool:
	return floor_cells.has(cell) and not wall_cells.has(cell) and not obstacles.has(cell)

## Locate a valid 2-wide north wall for the 2x2 wooden exit door, anchor exit_door_cell
## and exit_cell to its walkable threshold, and clear any blocking props/decorations.
static func resolve_exit_door(data: DungeonMapData) -> void:
	if data == null or data.rooms.is_empty():
		return
	var distances: Dictionary = data.find_reachable_cells(data.entrance_cell)
	var entrance_room_idx: int = -1
	var exit_room_idx: int = -1
	for i in range(data.rooms.size()):
		var r: Rect2i = data.rooms[i]
		if entrance_room_idx == -1 and r.has_point(data.entrance_cell):
			entrance_room_idx = i
		if exit_room_idx == -1 and r.has_point(data.exit_cell):
			exit_room_idx = i

	var candidate_indices: Array[int] = []
	if exit_room_idx != -1 and (exit_room_idx != entrance_room_idx or data.rooms.size() == 1):
		candidate_indices.append(exit_room_idx)

	var other_rooms: Array[Dictionary] = []
	for i in range(data.rooms.size()):
		if i == exit_room_idx or i == entrance_room_idx:
			continue
		var center: Vector2i = data.rooms[i].get_center()
		var dist: int = int(distances.get(center, -1))
		other_rooms.append({"idx": i, "dist": dist})
	other_rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["dist"]) != int(b["dist"]):
			return int(a["dist"]) > int(b["dist"])
		return int(a["idx"]) < int(b["idx"])
	)
	for entry in other_rooms:
		candidate_indices.append(int(entry["idx"]))

	if entrance_room_idx != -1 and not candidate_indices.has(entrance_room_idx):
		candidate_indices.append(entrance_room_idx)

	for room_idx in candidate_indices:
		var door_cell: Vector2i = _find_room_north_door_cell(data, data.rooms[room_idx], distances)
		if door_cell.x >= 0:
			data.exit_door_cell = door_cell
			data.exit_cell = door_cell + Vector2i.DOWN
			var threshold_r: Vector2i = data.exit_cell + Vector2i.RIGHT
			data.obstacles.erase(data.exit_cell)
			data.obstacles.erase(threshold_r)
			data.decorations.erase(data.exit_cell)
			data.decorations.erase(threshold_r)
			# Keep the deterministic shortest route to the relocated exit door clear of set dressing.
			var route_cell: Vector2i = data.exit_cell
			while route_cell != data.entrance_cell and distances.has(route_cell):
				data.decorations.erase(route_cell)
				var previous := route_cell
				for dir in [Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN]:
					var candidate: Vector2i = route_cell + dir
					if distances.has(candidate) and int(distances[candidate]) == int(distances[route_cell]) - 1:
						previous = candidate
						break
				if previous == route_cell:
					break
				route_cell = previous
			return

static func _find_room_north_door_cell(data: DungeonMapData, room: Rect2i, distances: Dictionary) -> Vector2i:
	var wy: int = room.position.y - 1
	var center_x: float = float(room.position.x) + float(room.size.x) * 0.5 - 0.5
	var best_wx: int = -1
	var best_diff: float = 1e9
	for wx in range(room.position.x, room.end.x - 1):
		var wl := Vector2i(wx, wy)
		var wr := Vector2i(wx + 1, wy)
		var fl := Vector2i(wx, wy + 1)
		var fr := Vector2i(wx + 1, wy + 1)
		var cl := Vector2i(wx, wy - 1)
		var cr := Vector2i(wx + 1, wy - 1)
		if not (data.wall_cells.has(wl) and data.wall_cells.has(wr)):
			continue
		if not (data.floor_cells.has(fl) and data.floor_cells.has(fr)):
			continue
		if not distances.has(fl) or fl == data.entrance_cell or fr == data.entrance_cell:
			continue
		if data.floor_cells.has(cl) or data.floor_cells.has(cr) or data.wall_cells.has(cl) or data.wall_cells.has(cr):
			continue
		var diff: float = absf(float(wx) - center_x)
		if diff < best_diff - 0.001 or (is_equal_approx(diff, best_diff) and wx < best_wx):
			best_diff = diff
			best_wx = wx
	return Vector2i(best_wx, wy) if best_wx >= 0 else Vector2i(-1, -1)

## Breadth-first flood-fill from start_cell over walkable 4-connected tiles.
## Returns Dictionary of reachable Vector2i -> distance (int steps).
func find_reachable_cells(start_cell: Vector2i) -> Dictionary:
	var distances: Dictionary = {}
	if not is_walkable(start_cell):
		return distances

	var queue: Array[Vector2i] = [start_cell]
	distances[start_cell] = 0
	var head: int = 0
	const DIRS: Array[Vector2i] = [
		Vector2i.RIGHT,
		Vector2i.LEFT,
		Vector2i.DOWN,
		Vector2i.UP,
	]

	while head < queue.size():
		var current: Vector2i = queue[head]
		head += 1
		var next_dist: int = distances[current] + 1
		for dir in DIRS:
			var nb: Vector2i = current + dir
			if not distances.has(nb) and is_walkable(nb):
				distances[nb] = next_dist
				queue.append(nb)

	return distances
