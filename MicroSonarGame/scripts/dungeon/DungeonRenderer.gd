## DungeonRenderer.gd
## Converts abstract DungeonMapData cells into the verified pixel_dungeon atlas:
## - Base dark slate floor (1,10) with soft-alpha anti-clustered cracked stone (0,21)-(1,22)
## - Opaque concave room perimeter walls & corners from cols 3..5, rows 0..3 (zero black slits)
## - Convex south-corridor opening corners (2,0)/(0,0) and north/side hallway L-turns (6,1)/(6,3) & (8,1)/(8,3)
## - FloorUnderlayLayer beneath transparent wall corner rims so no black void bleeds through
## - Flush-embedded brick-padded doors/gates (5,21)-(8,22) on wide north walls
## - Y-sorted world props (DungeonProp) with grounded contact shadows & base-only collisions
class_name DungeonRenderer
extends Node

@export var floor_layer: TileMapLayer = null
@export var wall_layer: TileMapLayer = null
@export var decoration_layer: TileMapLayer = null
@export var props_parent: Node2D = null

const MAPPING_PATH := "res://data/tileset_mapping.json"
const TILE_SIZE := 16

const SOURCE_WALLS_FLOOR := 0
const SOURCE_CRACKS := 1
const SOURCE_OBJECTS := 2

# Pixel-verified coordinates from assets/dungeon_tileset/pixel_dungeon/walls_floor.png
const TILE_FLOOR_BASE := Vector2i(1, 10)
const TILE_FLOOR_CRACKS: Array[Vector2i] = [
	Vector2i(0, 21),
	Vector2i(1, 21),
	Vector2i(0, 22),
	Vector2i(1, 22),
]

# Concave room perimeter (100% opaque — zero 2px transparent slits)
const TILE_WALL_NORTH_FACE := Vector2i(4, 2)
const TILE_WALL_NORTH_CAP := Vector2i(4, 0)
const TILE_WALL_CAP_TL := Vector2i(3, 0)
const TILE_WALL_CAP_TR := Vector2i(5, 0)
const TILE_WALL_LEFT := Vector2i(3, 1)
const TILE_WALL_RIGHT := Vector2i(5, 1)
const TILE_WALL_SOUTH := Vector2i(4, 3)
const TILE_WALL_CONCAVE_BL := Vector2i(3, 3)
const TILE_WALL_CONCAVE_BR := Vector2i(5, 3)
const TILE_WALL_SOLID := Vector2i(1, 1)
const TILE_WALL_THIN_VERTICAL := Vector2i(2, 14)

# Convex corridor/hallway opening corners & L-turns
const TILE_WALL_CONVEX_BL := Vector2i(2, 0)      # south wall turning down into left corridor wall (floor UP & RIGHT)
const TILE_WALL_CONVEX_BR := Vector2i(0, 0)      # south wall turning down into right corridor wall (floor UP & LEFT)
const TILE_WALL_NORTH_END_R := Vector2i(6, 3)    # north wall ending cleanly on the right into an opening (floor DOWN & RIGHT)
const TILE_WALL_NORTH_END_L := Vector2i(8, 3)    # north wall starting cleanly on the left from an opening (floor DOWN & LEFT)
const TILE_WALL_TURN_LEFT := Vector2i(6, 1)      # left-hallway north cap turning UP into room's left wall
const TILE_WALL_TURN_RIGHT := Vector2i(8, 1)     # right-hallway north cap turning UP into room's right wall

const TAG_TO_SPEC: Dictionary = {
	"crack": [SOURCE_CRACKS, Vector2i(0, 0)],
	"crack_1": [SOURCE_CRACKS, Vector2i(1, 0)],
	"crack_2": [SOURCE_CRACKS, Vector2i(2, 0)],
	"sack": [SOURCE_OBJECTS, Vector2i(3, 0)],
	"crate": [SOURCE_OBJECTS, Vector2i(1, 0)],
	"barrel": [SOURCE_OBJECTS, Vector2i(2, 0)],
	"crystal": [SOURCE_OBJECTS, Vector2i(4, 0)],
}
# Unique 2x2 arched wooden Exit Door (walls_floor.png cols 7..8, rows 21..22)
const TILE_EXIT_DOOR_TL := Vector2i(7, 21)
const TILE_EXIT_DOOR_TR := Vector2i(8, 21)
const TILE_EXIT_DOOR_BL := Vector2i(7, 22)
const TILE_EXIT_DOOR_BR := Vector2i(8, 22)
const YSORT_PROP_TAGS := {"crate": true, "barrel": true, "sack": true, "crystal": true}

# The themes describe a provisional visual mood only. They do not represent
# measured or inferred physical materials.
const THEME_FLOOR_TINTS: Dictionary = {
	"reflective": Color(0.88, 0.92, 1.02, 1.0),
	"dampened": Color(0.95, 0.92, 0.87, 1.0),
	"open_weak": Color(0.90, 0.96, 0.93, 1.0),
	"uncertain": Color(0.94, 0.93, 0.90, 1.0),
}
const THEME_WALL_TINTS: Dictionary = {
	"reflective": Color(0.84, 0.88, 1.0, 1.0),
	"dampened": Color(0.92, 0.88, 0.82, 1.0),
	"open_weak": Color(0.88, 0.94, 0.91, 1.0),
	"uncertain": Color(0.92, 0.90, 0.88, 1.0),
}
const MATERIAL_TINTS: Dictionary = {
	"Concrete": Color(0.93, 0.96, 1.02, 1.0),
	"Wood": Color(1.05, 0.95, 0.86, 1.0),
	"Carpet": Color(1.01, 0.93, 1.00, 1.0),
	"Glass": Color(0.89, 1.03, 1.08, 1.0),
	"Drywall": Color(1.00, 1.00, 1.00, 1.0),
}

static var _tile_coords: Dictionary = {}
static var _mapping_loaded: bool = false

const OUTER_WALL_COLOR := Color8(29, 28, 43, 255) # Exact #1D1C2B from walls_floor.png outer wall edges

var _wall_cap_layer: TileMapLayer = null
var _floor_crack_layer: TileMapLayer = null
var _floor_underlay_layer: TileMapLayer = null
var _wall_void_backdrop: Polygon2D = null

static func get_tile_coords(key: String) -> Vector2i:
	_ensure_mapping_loaded()
	return _tile_coords.get(key, Vector2i.ZERO)

static func _ensure_mapping_loaded() -> void:
	if _mapping_loaded:
		return
	_mapping_loaded = true
	if not FileAccess.file_exists(MAPPING_PATH):
		return
	var raw_text: String = FileAccess.get_file_as_string(MAPPING_PATH)
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var tiles: Variant = parsed.get("tiles", {})
	if typeof(tiles) != TYPE_DICTIONARY:
		return
	for tile_key in tiles:
		var entry: Variant = tiles[tile_key]
		if typeof(entry) == TYPE_DICTIONARY and entry.has("coords"):
			var coords: Variant = entry["coords"]
			if typeof(coords) == TYPE_ARRAY and coords.size() >= 2:
				_tile_coords[str(tile_key)] = Vector2i(int(coords[0]), int(coords[1]))

func render(data: DungeonMapData) -> void:
	if floor_layer == null or wall_layer == null or decoration_layer == null:
		push_error("[DungeonRenderer] TileMapLayer references are not assigned")
		return

	_ensure_mapping_loaded()
	_ensure_aux_layers()
	floor_layer.clear()
	wall_layer.clear()
	decoration_layer.clear()
	if _wall_cap_layer != null:
		_wall_cap_layer.clear()
	if _floor_crack_layer != null:
		_floor_crack_layer.clear()
	if _floor_underlay_layer != null:
		_floor_underlay_layer.clear()
	_clear_props()

	var use_mat_tint: bool = data.visual_theme != "uncertain" or data.surface_material != "Drywall"
	var mat_tint: Color = MATERIAL_TINTS.get(data.surface_material, Color.WHITE) if use_mat_tint else Color.WHITE
	floor_layer.modulate = THEME_FLOOR_TINTS.get(data.visual_theme, Color.WHITE).lerp(mat_tint, 0.35)
	if _floor_underlay_layer != null:
		_floor_underlay_layer.modulate = floor_layer.modulate
	if _floor_crack_layer != null:
		# Soften crack contrast so scattered stone cracks blend naturally into the base slate floor.
		_floor_crack_layer.modulate = Color(floor_layer.modulate.r, floor_layer.modulate.g, floor_layer.modulate.b, 0.34)
	wall_layer.modulate = THEME_WALL_TINTS.get(data.visual_theme, Color.WHITE).lerp(mat_tint, 0.25)
	if _wall_cap_layer != null:
		_wall_cap_layer.modulate = wall_layer.modulate
	if _wall_void_backdrop != null:
		# Match exact outer-wall RGB multiplied by wall_layer.modulate; shaded identically by DungeonModulate/PointLight2D.
		_wall_void_backdrop.color = OUTER_WALL_COLOR * wall_layer.modulate
	decoration_layer.modulate = Color.WHITE

	# 1. Uniform dark slate base floor (1,10) + low-contrast anti-clustered cracks.
	var cracked_cells: Dictionary = {}
	var ordered_floors: Array[Vector2i] = []
	for cell in data.floor_cells:
		ordered_floors.append(cell)
	ordered_floors.sort()

	for cell in ordered_floors:
		floor_layer.set_cell(cell, SOURCE_WALLS_FLOOR, TILE_FLOOR_BASE)
		_maybe_place_floor_crack(cell, data.wall_cells, cracked_cells, data.seed_value)

	# 2. Identify north wall cells (wall cells directly north of walkable floor).
	var north_wall_cells: Dictionary = {}
	for cell in data.wall_cells:
		if data.floor_cells.has(cell + Vector2i.DOWN):
			north_wall_cells[cell] = true

	# 3. Place exact opaque perimeter walls, concave outer corners, convex doorway corners,
	#    and seamless hallway L-turns. Paint FloorUnderlayLayer beneath convex tiles that have
	#    2px rounded alpha edges so zero black slits ever appear.
	for cell in data.wall_cells:
		var w_tile := _wall_tile_for_cell(cell, data.floor_cells, north_wall_cells)
		wall_layer.set_cell(cell, SOURCE_WALLS_FLOOR, w_tile)
		if _floor_underlay_layer != null and _tile_needs_floor_underlay(w_tile):
			_floor_underlay_layer.set_cell(cell, SOURCE_WALLS_FLOOR, TILE_FLOOR_BASE)

	# 4. Crown every north wall row with its pixel-aligned top stone lip (4,0) and
	#    concave top corners (3,0)/(5,0) on WallCapLayer.
	if _wall_cap_layer != null:
		for ncell in north_wall_cells:
			var above: Vector2i = ncell + Vector2i.UP
			if data.floor_cells.has(above) or data.wall_cells.has(above):
				continue
			_wall_cap_layer.set_cell(above, SOURCE_WALLS_FLOOR, TILE_WALL_NORTH_CAP)

		# Place exact concave top-left (3,0) and top-right (5,0) caps directly above outer top corners.
		for cell in data.wall_cells:
			if north_wall_cells.has(cell):
				continue
			var above: Vector2i = cell + Vector2i.UP
			if data.floor_cells.has(above) or data.wall_cells.has(above):
				continue
			if north_wall_cells.has(cell + Vector2i.RIGHT) and not data.floor_cells.has(cell + Vector2i.LEFT):
				_wall_cap_layer.set_cell(above, SOURCE_WALLS_FLOOR, TILE_WALL_CAP_TL)
			elif north_wall_cells.has(cell + Vector2i.LEFT) and not data.floor_cells.has(cell + Vector2i.RIGHT):
				_wall_cap_layer.set_cell(above, SOURCE_WALLS_FLOOR, TILE_WALL_CAP_TR)

	# 5. Embed occasional iron wall grates on non-exit rooms, then place the unique 2x2 wooden Exit Door.
	_embed_north_wall_features(data, north_wall_cells)
	_embed_exit_door(data)

	# 6. Floor decorations & Y-sorted world props (keep entrance and exit threshold clear).
	var exit_r: Vector2i = data.exit_cell + Vector2i.RIGHT
	for cell in data.decorations:
		if cell != data.entrance_cell and cell != data.exit_cell and not (data.has_exit_door() and cell == exit_r):
			_place_tag(cell, str(data.decorations[cell]))
	for cell in data.obstacles:
		if cell != data.entrance_cell and cell != data.exit_cell and not (data.has_exit_door() and cell == exit_r) and absi(cell.x - data.entrance_cell.x) + absi(cell.y - data.entrance_cell.y) > 1:
			_place_tag(cell, str(data.obstacles[cell]))

func _tile_needs_floor_underlay(tile: Vector2i) -> bool:
	return tile == TILE_WALL_CONVEX_BL or tile == TILE_WALL_CONVEX_BR or tile == TILE_WALL_NORTH_END_L or tile == TILE_WALL_NORTH_END_R or tile == TILE_WALL_NORTH_FACE

func _maybe_place_floor_crack(cell: Vector2i, wall_cells: Dictionary, cracked_cells: Dictionary, seed_val: int) -> void:
	if _floor_crack_layer == null:
		return
	if wall_cells.has(cell + Vector2i.UP):
		return
	var h: int = (cell.x * 374761393) ^ (cell.y * 668265263) ^ (seed_val * 2246822519)
	h = (h ^ (h >> 13)) * 1274126177
	h = absi(h ^ (h >> 16))
	if (h % 100) < 10 and not _has_nearby_cell(cell, cracked_cells):
		cracked_cells[cell] = true
		_floor_crack_layer.set_cell(cell, SOURCE_WALLS_FLOOR, TILE_FLOOR_CRACKS[(h >> 8) % TILE_FLOOR_CRACKS.size()])

func _has_nearby_cell(cell: Vector2i, cell_set: Dictionary) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if cell_set.has(Vector2i(cell.x + dx, cell.y + dy)):
				return true
	return false

func _wall_tile_for_cell(cell: Vector2i, floor_cells: Dictionary, north_wall_cells: Dictionary) -> Vector2i:
	var up: bool = floor_cells.has(cell + Vector2i.UP)
	var down: bool = floor_cells.has(cell + Vector2i.DOWN)
	var left: bool = floor_cells.has(cell + Vector2i.LEFT)
	var right: bool = floor_cells.has(cell + Vector2i.RIGHT)

	# 1. Front-facing north walls (walkable floor directly below).
	if down:
		if right and not left:
			return TILE_WALL_NORTH_END_R
		if left and not right:
			return TILE_WALL_NORTH_END_L
		return TILE_WALL_NORTH_FACE

	# 2. 1-tile-wide vertical divider between two walkable areas.
	if left and right:
		return TILE_WALL_THIN_VERTICAL

	# 3. Convex inner corners where a room's south wall turns down into a south corridor.
	if up and right:
		return TILE_WALL_CONVEX_BL
	if up and left:
		return TILE_WALL_CONVEX_BR

	# 4. Left/right vertical walls — check for hallway L-turns where a side hallway's
	#    north wall sits directly below this vertical wall cell.
	if right:
		if north_wall_cells.has(cell + Vector2i.DOWN):
			return TILE_WALL_TURN_LEFT
		return TILE_WALL_LEFT
	if left:
		if north_wall_cells.has(cell + Vector2i.DOWN):
			return TILE_WALL_TURN_RIGHT
		return TILE_WALL_RIGHT

	# 5. Straight south horizontal rim (floor directly above).
	if up:
		return TILE_WALL_SOUTH

	# 6. Concave outer corners (diagonal floor neighbor only — 100% opaque, zero slits).
	var down_right: bool = floor_cells.has(cell + Vector2i(1, 1))
	var down_left: bool = floor_cells.has(cell + Vector2i(-1, 1))
	var up_right: bool = floor_cells.has(cell + Vector2i(1, -1))
	var up_left: bool = floor_cells.has(cell + Vector2i(-1, -1))
	if down_right and not down_left:
		return TILE_WALL_LEFT
	if down_left and not down_right:
		return TILE_WALL_RIGHT
	if up_right and not up_left:
		return TILE_WALL_CONCAVE_BL
	if up_left and not up_right:
		return TILE_WALL_CONCAVE_BR
	return TILE_WALL_SOLID

func _embed_north_wall_features(data: DungeonMapData, north_wall_cells: Dictionary) -> void:
	if _wall_cap_layer == null:
		return
	for i in range(data.rooms.size()):
		var room: Rect2i = data.rooms[i]
		if room.size.x < 5:
			continue
		var mid_x: int = room.position.x + room.size.x / 2 - 1
		var wy: int = room.position.y - 1
		var c_bl := Vector2i(mid_x, wy)
		var c_br := Vector2i(mid_x + 1, wy)
		var c_tl := Vector2i(mid_x, wy - 1)
		var c_tr := Vector2i(mid_x + 1, wy - 1)
		if not (north_wall_cells.has(c_bl) and north_wall_cells.has(c_br)):
			continue
		if not (north_wall_cells.has(Vector2i(mid_x - 1, wy)) and north_wall_cells.has(Vector2i(mid_x + 2, wy))):
			continue
		if data.floor_cells.has(c_tl) or data.floor_cells.has(c_tr) or data.wall_cells.has(c_tl) or data.wall_cells.has(c_tr):
			continue
		var pick: int = absi(data.seed_value + i * 31) % 3
		if pick != 0:
			continue
		if data.has_exit_door():
			var door_l: Vector2i = data.exit_door_cell
			if wy == door_l.y and absi(mid_x - door_l.x) <= 2:
				continue
		# Decorative iron wall grate only — the arched wooden door is reserved solely for the Exit Door.
		var base_col: int = 5
		wall_layer.set_cell(c_bl, SOURCE_WALLS_FLOOR, Vector2i(base_col, 22))
		wall_layer.set_cell(c_br, SOURCE_WALLS_FLOOR, Vector2i(base_col + 1, 22))
		_wall_cap_layer.set_cell(c_tl, SOURCE_WALLS_FLOOR, Vector2i(base_col, 21))
		_wall_cap_layer.set_cell(c_tr, SOURCE_WALLS_FLOOR, Vector2i(base_col + 1, 21))

func _embed_exit_door(data: DungeonMapData) -> void:
	if not data.has_exit_door() or wall_layer == null:
		return
	var door_l: Vector2i = data.exit_door_cell
	var door_r: Vector2i = door_l + Vector2i.RIGHT
	wall_layer.set_cell(door_l, SOURCE_WALLS_FLOOR, TILE_EXIT_DOOR_BL)
	wall_layer.set_cell(door_r, SOURCE_WALLS_FLOOR, TILE_EXIT_DOOR_BR)
	if _floor_underlay_layer != null:
		_floor_underlay_layer.set_cell(door_l, SOURCE_WALLS_FLOOR, TILE_FLOOR_BASE)
		_floor_underlay_layer.set_cell(door_r, SOURCE_WALLS_FLOOR, TILE_FLOOR_BASE)
	if _wall_cap_layer != null:
		_wall_cap_layer.set_cell(door_l + Vector2i.UP, SOURCE_WALLS_FLOOR, TILE_EXIT_DOOR_TL)
		_wall_cap_layer.set_cell(door_r + Vector2i.UP, SOURCE_WALLS_FLOOR, TILE_EXIT_DOOR_TR)

func _clear_props() -> void:
	if props_parent == null:
		return
	for child in props_parent.get_children():
		props_parent.remove_child(child)
		child.queue_free()

func _place_tag(cell: Vector2i, tag: String) -> void:
	if props_parent != null and YSORT_PROP_TAGS.has(tag):
		var prop := DungeonProp.new()
		var ground_pos := Vector2(cell.x * TILE_SIZE + TILE_SIZE * 0.5, cell.y * TILE_SIZE + TILE_SIZE - 2.0)
		prop.setup(tag, ground_pos)
		props_parent.add_child(prop)
		return
	if TAG_TO_SPEC.has(tag):
		var spec: Array = TAG_TO_SPEC[tag]
		decoration_layer.set_cell(cell, int(spec[0]), spec[1])

func _ensure_aux_layers() -> void:
	var host := floor_layer.get_parent() if floor_layer != null else null
	if host == null:
		return
	if _wall_void_backdrop == null:
		_wall_void_backdrop = Polygon2D.new()
		_wall_void_backdrop.name = "WallVoidBackdrop"
		_wall_void_backdrop.z_index = -10
		_wall_void_backdrop.color = OUTER_WALL_COLOR
		_wall_void_backdrop.polygon = PackedVector2Array([
			Vector2(-4096.0, -4096.0),
			Vector2(8192.0, -4096.0),
			Vector2(8192.0, 8192.0),
			Vector2(-4096.0, 8192.0),
		])
		host.add_child(_wall_void_backdrop)
		host.move_child(_wall_void_backdrop, 0)
	if _floor_underlay_layer == null and floor_layer != null:
		_floor_underlay_layer = TileMapLayer.new()
		_floor_underlay_layer.name = "FloorUnderlayLayer"
		_floor_underlay_layer.tile_set = floor_layer.tile_set
		_floor_underlay_layer.collision_enabled = false
		_floor_underlay_layer.z_index = floor_layer.z_index
		host.add_child(_floor_underlay_layer)
	if _floor_crack_layer == null and floor_layer != null:
		_floor_crack_layer = TileMapLayer.new()
		_floor_crack_layer.name = "FloorCrackLayer"
		_floor_crack_layer.tile_set = floor_layer.tile_set
		_floor_crack_layer.collision_enabled = false
		_floor_crack_layer.z_index = floor_layer.z_index
		host.add_child(_floor_crack_layer)
	if _wall_cap_layer == null and wall_layer != null:
		_wall_cap_layer = TileMapLayer.new()
		_wall_cap_layer.name = "WallCapLayer"
		_wall_cap_layer.tile_set = wall_layer.tile_set
		_wall_cap_layer.collision_enabled = false
		_wall_cap_layer.z_index = wall_layer.z_index
		host.add_child(_wall_cap_layer)
