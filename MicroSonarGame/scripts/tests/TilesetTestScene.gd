## TilesetTestScene.gd
## Visual verification scene displaying every mapped tile category from
## res://data/tileset_mapping.json plus an assembled miniature room + 4 corridors.
extends Node2D

@onready var floor_layer: TileMapLayer = $FloorLayer
@onready var wall_layer: TileMapLayer = $WallLayer
@onready var decoration_layer: TileMapLayer = $DecorationLayer
@onready var renderer: DungeonRenderer = $DungeonRenderer
@onready var labels_root: Node2D = $Labels

const PALETTE_KEYS: Array[Array] = [
	[0, "floor_room_primary"],
	[0, "floor_room_variant_a"],
	[0, "floor_room_variant_b"],
	[0, "floor_room_block"],
	[0, "floor_corridor_primary"],
	[0, "floor_corridor_variant_a"],
	[0, "floor_corridor_variant_b"],
	[0, "wall_north_base"],
	[0, "wall_north_base_left_end"],
	[0, "wall_north_base_right_end"],
	[0, "wall_south_rim"],
	[0, "wall_left_edge"],
	[0, "wall_right_edge"],
	[0, "wall_corner_bottom_left"],
	[0, "wall_corner_bottom_right"],
	[0, "wall_thin_vertical_pillar"],
	[0, "wall_solid_void"],
	[2, "prop_exit_stairs"],
	[2, "prop_crate"],
	[2, "prop_barrel"],
	[2, "prop_sack"],
	[2, "prop_crystal"],
	[1, "decor_crack_0"],
	[1, "decor_crack_1"],
	[1, "decor_crack_2"],
]

func _ready() -> void:
	_build_sample_room()
	_build_palette_grid()

func _build_sample_room() -> void:
	var data := DungeonMapData.new()
	data.seed_value = 42
	data.visual_theme = "dampened"
	data.surface_material = "Drywall"

	var main_room := Rect2i(4, 12, 7, 5)
	var east_room := Rect2i(14, 12, 5, 5)
	data.rooms = [main_room, east_room]

	var corridors: Array[Rect2i] = [
		Rect2i(6, 9, 3, 3),   # North corridor
		Rect2i(6, 17, 3, 3),  # South corridor
		Rect2i(11, 13, 3, 2), # East corridor
	]
	data.corridors = corridors

	for r in data.rooms:
		for x in range(r.position.x, r.end.x):
			for y in range(r.position.y, r.end.y):
				data.floor_cells[Vector2i(x, y)] = true
	for c in data.corridors:
		for x in range(c.position.x, c.end.x):
			for y in range(c.position.y, c.end.y):
				data.floor_cells[Vector2i(x, y)] = true

	for cell in data.floor_cells:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var nb := Vector2i(cell.x + dx, cell.y + dy)
				if not data.floor_cells.has(nb):
					data.wall_cells[nb] = true

	data.entrance_cell = main_room.get_center()
	data.exit_cell = east_room.get_center()
	data.obstacles[Vector2i(5, 13)] = "crate"
	data.obstacles[Vector2i(9, 15)] = "barrel"
	data.decorations[Vector2i(5, 15)] = "sack"
	data.decorations[Vector2i(9, 13)] = "crystal"
	data.decorations[Vector2i(6, 14)] = "crack"

	renderer.render(data)

func _build_palette_grid() -> void:
	var font := RPGTheme.get_font()
	var cols: int = 5
	for i in range(PALETTE_KEYS.size()):
		var spec: Array = PALETTE_KEYS[i]
		var src_id: int = int(spec[0])
		var key: String = str(spec[1])
		var coords: Vector2i = DungeonRenderer.get_tile_coords(key)
		var grid_col: int = i % cols
		var grid_row: int = i / cols
		var cell := Vector2i(1 + grid_col * 5, 1 + grid_row * 2)

		if src_id == 0:
			floor_layer.set_cell(cell, src_id, coords)
		else:
			decoration_layer.set_cell(cell, src_id, coords)

		var lbl := Label.new()
		lbl.text = "%s\n(%d,%d)" % [key, coords.x, coords.y]
		lbl.position = Vector2(float(cell.x * 16 + 18), float(cell.y * 16))
		lbl.scale = Vector2(0.22, 0.22)
		lbl.add_theme_font_size_override("font_size", 18)
		lbl.add_theme_color_override("font_color", Color(0.96, 0.94, 0.84, 1.0))
		if font != null:
			lbl.add_theme_font_override("font", font)
		labels_root.add_child(lbl)
