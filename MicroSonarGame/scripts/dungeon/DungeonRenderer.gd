## Converts abstract dungeon cells into the supplied pixel-art atlas.
## Visual only: this class does not inspect acoustic data or alter map topology.
class_name DungeonRenderer
extends Node

@export var floor_layer: TileMapLayer = null
@export var wall_layer: TileMapLayer = null
@export var decoration_layer: TileMapLayer = null

const SOURCE_WALLS_FLOOR := 0
const SOURCE_CRACKS := 1
const SOURCE_OBJECTS := 2

const TILE_FLOOR_ROOM := Vector2i(0, 0)
const TILE_FLOOR_CORRIDOR := Vector2i(1, 0)
const TILE_FLOOR_BRICK := Vector2i(3, 0)
const TILE_FLOOR_VARIANT := Vector2i(2, 0)
const TILE_WALL_FACE := Vector2i(1, 1)
const TILE_WALL_TOP := Vector2i(0, 1)
const TILE_WALL_EDGE_LEFT := Vector2i(3, 1)
const TILE_WALL_EDGE_RIGHT := Vector2i(4, 1)
const TILE_WALL_CORNER_LEFT := Vector2i(3, 1)
const TILE_WALL_CORNER_RIGHT := Vector2i(4, 1)
const TILE_EXIT_STAIRS := Vector2i(0, 0)

const TAG_TO_TILE: Dictionary = {
	"crack": [SOURCE_CRACKS, Vector2i(0, 0)],
	"crack_1": [SOURCE_CRACKS, Vector2i(1, 0)],
	"crack_2": [SOURCE_CRACKS, Vector2i(2, 0)],
	"sack": [SOURCE_OBJECTS, Vector2i(3, 0)],
	"crate": [SOURCE_OBJECTS, Vector2i(1, 0)],
	"barrel": [SOURCE_OBJECTS, Vector2i(2, 0)],
	"crystal": [SOURCE_OBJECTS, Vector2i(4, 0)],
}

# The themes describe a provisional visual mood only. They do not represent
# measured or inferred physical materials.
const THEME_FLOOR_TINTS: Dictionary = {
	"reflective": Color(0.88, 0.91, 1.0, 1.0),
	"dampened": Color(0.94, 0.91, 0.86, 1.0),
	"open_weak": Color(0.91, 0.96, 0.93, 1.0),
	"uncertain": Color(0.96, 0.94, 0.91, 1.0),
}
const THEME_WALL_TINTS: Dictionary = {
	"reflective": Color(0.84, 0.88, 1.0, 1.0),
	"dampened": Color(0.92, 0.88, 0.82, 1.0),
	"open_weak": Color(0.88, 0.94, 0.91, 1.0),
	"uncertain": Color(0.93, 0.91, 0.88, 1.0),
}
const MATERIAL_TINTS: Dictionary = {
	"Concrete": Color(0.92, 0.95, 1.02, 1.0),
	"Wood": Color(1.06, 0.94, 0.84, 1.0),
	"Carpet": Color(1.02, 0.92, 1.02, 1.0),
	"Glass": Color(0.88, 1.04, 1.10, 1.0),
	"Drywall": Color(1.00, 1.00, 1.00, 1.0),
}

func render(data: DungeonMapData) -> void:
	if floor_layer == null or wall_layer == null or decoration_layer == null:
		push_error("[DungeonRenderer] TileMapLayer references are not assigned")
		return

	floor_layer.clear()
	wall_layer.clear()
	decoration_layer.clear()
	var use_mat_tint: bool = data.visual_theme != "uncertain" or data.surface_material != "Drywall"
	var mat_tint: Color = MATERIAL_TINTS.get(data.surface_material, Color.WHITE) if use_mat_tint else Color.WHITE
	floor_layer.modulate = THEME_FLOOR_TINTS.get(data.visual_theme, Color.WHITE).lerp(mat_tint, 0.35)
	wall_layer.modulate = THEME_WALL_TINTS.get(data.visual_theme, Color.WHITE).lerp(mat_tint, 0.25)
	decoration_layer.modulate = Color.WHITE

	var room_cells: Dictionary = {}
	for room in data.rooms:
		for x in range(room.position.x, room.end.x):
			for y in range(room.position.y, room.end.y):
				var cell := Vector2i(x, y)
				if data.floor_cells.has(cell):
					room_cells[cell] = true

	# Keep room/corridor junctions covered, and use the seed only for subtle
	# choices among existing floor stones.
	for cell in data.floor_cells:
		var in_room: bool = room_cells.has(cell)
		var tile := TILE_FLOOR_ROOM if in_room else TILE_FLOOR_CORRIDOR
		var hash_value: int = absi(cell.x * 92837111 + cell.y * 689287499 + data.seed_value)
		var at_room_threshold := _touches_room_transition(cell, in_room, data.floor_cells, room_cells)
		if at_room_threshold:
			tile = TILE_FLOOR_BRICK
		elif in_room and hash_value % 13 == 0:
			tile = TILE_FLOOR_VARIANT
		elif not in_room and hash_value % 19 == 0:
			tile = TILE_FLOOR_ROOM
		floor_layer.set_cell(cell, SOURCE_WALLS_FLOOR, tile)

	# Select front, edge and corner pieces from the local floor mask. The map
	# builder supplies a continuous eight-connected wall border around floors.
	for cell in data.wall_cells:
		wall_layer.set_cell(cell, SOURCE_WALLS_FLOOR, _wall_tile_for_cell(cell, data.floor_cells))

	# Decoration coordinates come from seeded map data, so the spawner can
	# reserve those cells too. Keep entrance and exit cells clear.
	for cell in data.decorations:
		if cell != data.entrance_cell and cell != data.exit_cell:
			_place_tag(cell, str(data.decorations[cell]))
	for cell in data.obstacles:
		if cell != data.entrance_cell and cell != data.exit_cell:
			_place_tag(cell, str(data.obstacles[cell]))

	if not data.rooms.is_empty():
		decoration_layer.set_cell(data.exit_cell, SOURCE_OBJECTS, TILE_EXIT_STAIRS)

func _touches_room_transition(cell: Vector2i, in_room: bool, floor_cells: Dictionary, room_cells: Dictionary) -> bool:
	for dir in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var neighbor: Vector2i = cell + dir
		if floor_cells.has(neighbor) and room_cells.has(neighbor) != in_room:
			return true
	return false

func _wall_tile_for_cell(cell: Vector2i, floor_cells: Dictionary) -> Vector2i:
	var below: bool = floor_cells.has(cell + Vector2i.DOWN)
	var left: bool = floor_cells.has(cell + Vector2i.LEFT)
	var right: bool = floor_cells.has(cell + Vector2i.RIGHT)
	var below_left: bool = floor_cells.has(cell + Vector2i(-1, 1))
	var below_right: bool = floor_cells.has(cell + Vector2i(1, 1))

	if below:
		if left != right:
			return TILE_WALL_EDGE_LEFT if left else TILE_WALL_EDGE_RIGHT
		return TILE_WALL_FACE
	if right:
		return TILE_WALL_EDGE_LEFT
	if left:
		return TILE_WALL_EDGE_RIGHT
	if below_left != below_right:
		return TILE_WALL_CORNER_RIGHT if below_left else TILE_WALL_CORNER_LEFT
	return TILE_WALL_TOP

func _place_tag(cell: Vector2i, tag: String) -> void:
	if TAG_TO_TILE.has(tag):
		var spec: Array = TAG_TO_TILE[tag]
		decoration_layer.set_cell(cell, int(spec[0]), spec[1])
