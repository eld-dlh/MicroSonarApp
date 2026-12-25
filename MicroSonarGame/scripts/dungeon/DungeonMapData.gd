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

## Optional decorations & solid obstacles (Vector2i -> semantic tag string)
## Tags: "crack", "sack" (walkable decorations) | "crate", "barrel" (solid obstacles)
var decorations: Dictionary = {}
var obstacles: Dictionary = {}

## True if cell is a walkable floor tile with no wall and no solid obstacle.
func is_walkable(cell: Vector2i) -> bool:
	return floor_cells.has(cell) and not wall_cells.has(cell) and not obstacles.has(cell)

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
