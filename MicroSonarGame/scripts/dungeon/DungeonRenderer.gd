## DungeonRenderer.gd
## Translates abstract DungeonMapData into Godot TileMapLayer tiles
## and applies profile-driven visual themes (tile variations & layer tints).
class_name DungeonRenderer
extends Node

# ---------------------------------------------------------------------------
# Exports (wired in Dungeon.tscn)
# ---------------------------------------------------------------------------
@export var floor_layer: TileMapLayer = null
@export var wall_layer: TileMapLayer = null
@export var decoration_layer: TileMapLayer = null

# ---------------------------------------------------------------------------
# TileSet Atlas Mapping (matches resources/dungeon_tileset.tres)
# ---------------------------------------------------------------------------
const SOURCE_WALLS_FLOOR: int = 0
const SOURCE_CRACKS:      int = 1
const SOURCE_OBJECTS:     int = 2

const TILE_FLOOR_ROOM:     Vector2i = Vector2i(1, 6)
const TILE_FLOOR_CORRIDOR: Vector2i = Vector2i(1, 10)
const TILE_FLOOR_BRICK:    Vector2i = Vector2i(1, 22)
const TILE_WALL_FACE:      Vector2i = Vector2i(1, 3)
const TILE_WALL_TOP:       Vector2i = Vector2i(1, 0)
const TILE_EXIT_STAIRS:    Vector2i = Vector2i(0, 0)

const TAG_TO_TILE: Dictionary = {
	"crack":  [SOURCE_CRACKS,  Vector2i(0, 0)],
	"sack":   [SOURCE_OBJECTS, Vector2i(12, 4)],
	"crate":  [SOURCE_OBJECTS, Vector2i(2, 4)],
	"barrel": [SOURCE_OBJECTS, Vector2i(6, 4)],
}

const THEME_FLOOR_TINTS: Dictionary = {
	"reflective": Color(0.90, 0.96, 1.08, 1.0),
	"dampened":   Color(1.04, 0.94, 0.86, 1.0),
	"open_weak":  Color(0.95, 1.02, 1.02, 1.0),
	"uncertain":  Color(1.00, 1.00, 1.00, 1.0),
}

const THEME_WALL_TINTS: Dictionary = {
	"reflective": Color(0.86, 0.94, 1.12, 1.0),
	"dampened":   Color(1.05, 0.92, 0.84, 1.0),
	"open_weak":  Color(0.94, 1.00, 1.02, 1.0),
	"uncertain":  Color(1.00, 1.00, 1.00, 1.0),
}

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func render(data: DungeonMapData) -> void:
	if floor_layer == null or wall_layer == null or decoration_layer == null:
		push_error("[DungeonRenderer] TileMapLayer references are not assigned")
		return

	floor_layer.clear()
	wall_layer.clear()
	decoration_layer.clear()

	# Apply visual theme tinting
	floor_layer.modulate = THEME_FLOOR_TINTS.get(data.visual_theme, Color.WHITE)
	wall_layer.modulate  = THEME_WALL_TINTS.get(data.visual_theme, Color.WHITE)

	# 1. Base corridor/floor pass
	for cell in data.floor_cells:
		floor_layer.set_cell(cell, SOURCE_WALLS_FLOOR, TILE_FLOOR_CORRIDOR)

	var brick_mod: int = 3 if data.visual_theme == "reflective" else (11 if data.visual_theme == "dampened" else 7)
	for room in data.rooms:
		for x in range(room.position.x, room.end.x):
			for y in range(room.position.y, room.end.y):
				var cell := Vector2i(x, y)
				if not data.floor_cells.has(cell):
					continue
				var tile: Vector2i = TILE_FLOOR_BRICK if ((x + y) % brick_mod == 0) else TILE_FLOOR_ROOM
				floor_layer.set_cell(cell, SOURCE_WALLS_FLOOR, tile)

	# 2. Walls (wall face when there is walkable floor directly below, wall top otherwise)
	for cell in data.wall_cells:
		var has_floor_below: bool = data.floor_cells.has(cell + Vector2i.DOWN)
		var wall_tile: Vector2i = TILE_WALL_FACE if has_floor_below else TILE_WALL_TOP
		wall_layer.set_cell(cell, SOURCE_WALLS_FLOOR, wall_tile)

	# 3. Walkable floor decorations
	for cell in data.decorations:
		var tag: String = data.decorations[cell]
		if TAG_TO_TILE.has(tag):
			var spec: Array = TAG_TO_TILE[tag]
			decoration_layer.set_cell(cell, spec[0], spec[1])

	# 4. Solid obstacles
	for cell in data.obstacles:
		var tag: String = data.obstacles[cell]
		if TAG_TO_TILE.has(tag):
			var spec: Array = TAG_TO_TILE[tag]
			decoration_layer.set_cell(cell, spec[0], spec[1])

	# 5. Exit stairs marker
	if not data.rooms.is_empty():
		decoration_layer.set_cell(data.exit_cell, SOURCE_OBJECTS, TILE_EXIT_STAIRS)
