## DungeonMinimap.gd
## Pixel-RPG exploration minimap that reveals dungeon tiles as the player moves.
class_name DungeonMinimap
extends Control

const COLOR_BG := Color(0.05, 0.05, 0.08, 0.92)
const COLOR_WALL := Color(0.28, 0.30, 0.38, 1.0)
const COLOR_FLOOR := Color(0.58, 0.54, 0.46, 1.0)
const COLOR_ENTRANCE := Color(0.35, 0.78, 0.54, 1.0)
const COLOR_EXIT := Color(0.44, 0.86, 0.92, 1.0)
const COLOR_PLAYER := Color(0.98, 0.84, 0.34, 1.0)
const COLOR_PLAYER_RING := Color(0.18, 0.11, 0.06, 1.0)

var _map_data: DungeonMapData = null
var _discovered: Dictionary = {}
var _player_cell: Vector2i = Vector2i.ZERO
var _last_reveal_cell: Vector2i = Vector2i(-9999, -9999)
var _min_x: int = 0
var _min_y: int = 0
var _span_x: int = 1
var _span_y: int = 1

func reset_for_map(map_data: DungeonMapData) -> void:
	_map_data = map_data
	_discovered.clear()
	_last_reveal_cell = Vector2i(-9999, -9999)
	if map_data == null:
		queue_redraw()
		return

	_min_x = 999999
	_min_y = 999999
	var max_x: int = -999999
	var max_y: int = -999999
	for cell in map_data.wall_cells:
		_min_x = mini(_min_x, cell.x)
		_min_y = mini(_min_y, cell.y)
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)
	for cell in map_data.floor_cells:
		_min_x = mini(_min_x, cell.x)
		_min_y = mini(_min_y, cell.y)
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)
	if _min_x > max_x:
		_min_x = 0
		_min_y = 0
		max_x = maxi(map_data.width - 1, 1)
		max_y = maxi(map_data.height - 1, 1)
	_span_x = maxi(max_x - _min_x + 1, 1)
	_span_y = maxi(max_y - _min_y + 1, 1)

	reveal_around(map_data.entrance_cell, 6)

func reveal_around(center_cell: Vector2i, radius: int = 6) -> void:
	_player_cell = center_cell
	if _map_data == null:
		return
	if center_cell == _last_reveal_cell:
		return
	_last_reveal_cell = center_cell

	var r_sq: int = radius * radius
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			if dx * dx + dy * dy > r_sq:
				continue
			var cell := Vector2i(center_cell.x + dx, center_cell.y + dy)
			if _map_data.floor_cells.has(cell) or _map_data.wall_cells.has(cell):
				_discovered[cell] = true
	queue_redraw()

func get_discovered_count() -> int:
	return _discovered.size()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_BG, true)
	if _map_data == null:
		return

	var pad: float = 6.0
	var usable_w: float = maxf(size.x - pad * 2.0, 8.0)
	var usable_h: float = maxf(size.y - pad * 2.0, 8.0)
	var cell_px: float = minf(usable_w / float(_span_x), usable_h / float(_span_y))
	cell_px = maxf(cell_px, 2.0)

	var draw_w: float = cell_px * float(_span_x)
	var draw_h: float = cell_px * float(_span_y)
	var origin := Vector2(
		(size.x - draw_w) * 0.5,
		(size.y - draw_h) * 0.5
	)

	# Draw discovered walls first, then discovered floors on top for crisp edges.
	for cell in _discovered:
		if _map_data.wall_cells.has(cell):
			var pos := origin + Vector2(float(cell.x - _min_x) * cell_px, float(cell.y - _min_y) * cell_px)
			draw_rect(Rect2(pos, Vector2(cell_px + 0.4, cell_px + 0.4)), COLOR_WALL, true)

	for cell in _discovered:
		if _map_data.floor_cells.has(cell):
			var pos := origin + Vector2(float(cell.x - _min_x) * cell_px, float(cell.y - _min_y) * cell_px)
			draw_rect(Rect2(pos, Vector2(cell_px + 0.4, cell_px + 0.4)), COLOR_FLOOR, true)

	# Entrance & Exit markers (only shown once discovered)
	if _discovered.has(_map_data.entrance_cell):
		var ent_pos := origin + Vector2(float(_map_data.entrance_cell.x - _min_x) * cell_px, float(_map_data.entrance_cell.y - _min_y) * cell_px)
		draw_rect(Rect2(ent_pos, Vector2(maxf(cell_px, 3.0), maxf(cell_px, 3.0))), COLOR_ENTRANCE, true)

	if _discovered.has(_map_data.exit_cell):
		var exit_pos := origin + Vector2(float(_map_data.exit_cell.x - _min_x) * cell_px, float(_map_data.exit_cell.y - _min_y) * cell_px)
		draw_rect(Rect2(exit_pos, Vector2(maxf(cell_px * 1.25, 4.0), maxf(cell_px * 1.25, 4.0))), COLOR_EXIT, true)

	# Player live dot
	var p_center := origin + Vector2(
		(float(_player_cell.x - _min_x) + 0.5) * cell_px,
		(float(_player_cell.y - _min_y) + 0.5) * cell_px
	)
	var dot_r: float = maxf(cell_px * 0.65, 2.8)
	draw_circle(p_center, dot_r + 1.0, COLOR_PLAYER_RING)
	draw_circle(p_center, dot_r, COLOR_PLAYER)
