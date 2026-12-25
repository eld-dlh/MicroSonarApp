## LayoutLoader.gd
## Loads ASCII JSON dungeon layouts from res://data/layouts/ and converts them
## into abstract DungeonMapData consumed by DungeonRenderer and ResourceSpawner.
class_name LayoutLoader
extends RefCounted

const LAYOUTS_DIR: String = "res://data/layouts"
const MANIFEST_PATH: String = "res://data/layouts/manifest.json"

static var _cached_manifest: Array[Dictionary] = []
static var _manifest_loaded: bool = false

## Load and cache metadata entries from res://data/layouts/manifest.json.
static func get_manifest(force_reload: bool = false) -> Array[Dictionary]:
	if _manifest_loaded and not force_reload:
		return _cached_manifest

	_cached_manifest.clear()
	_manifest_loaded = true

	if not FileAccess.file_exists(MANIFEST_PATH):
		return _cached_manifest

	var raw_text: String = FileAccess.get_file_as_string(MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("[LayoutLoader] Invalid manifest JSON at %s" % MANIFEST_PATH)
		return _cached_manifest

	var entries: Variant = parsed.get("layouts", [])
	if typeof(entries) == TYPE_ARRAY:
		for entry in entries:
			if typeof(entry) == TYPE_DICTIONARY:
				_cached_manifest.append(entry)

	return _cached_manifest

## Select the best matching layout metadata entry for a DungeonProfile (and optional
## room-size tier or shape archetype captured from the real room), deterministically.
static func select_layout_for_profile(
	profile: DungeonProfile,
	preferred_size_tier: String = "",
	preferred_shape: String = ""
) -> Dictionary:
	var entries: Array[Dictionary] = get_manifest()
	if entries.is_empty():
		return {}

	var target_style: String = profile.interpreted_category if profile != null else "UNCERTAIN"
	var target_rooms: int = profile.room_count if profile != null else 7
	var target_corridor_w: int = profile.corridor_width if profile != null else 3
	var inferred_size: String = preferred_size_tier
	if inferred_size.is_empty() and profile != null:
		if profile.map_scale <= 0.92:
			inferred_size = "small"
		elif profile.map_scale >= 1.18:
			inferred_size = "large"
		else:
			inferred_size = "medium"

	var style_matches: Array[Dictionary] = []
	for entry in entries:
		if str(entry.get("style", "")) == target_style:
			style_matches.append(entry)
	if style_matches.is_empty():
		style_matches = entries.duplicate()

	var scored: Array[Dictionary] = []
	for entry in style_matches:
		var score: float = float(absi(int(entry.get("room_count", 6)) - target_rooms)) * 2.0
		score += float(absi(int(entry.get("corridor_width", 3)) - target_corridor_w)) * 1.5
		if not inferred_size.is_empty() and str(entry.get("size_tier", "")) != inferred_size:
			score += 1.0
		if not preferred_shape.is_empty() and str(entry.get("shape_archetype", "")) != preferred_shape:
			score += 3.0
		scored.append({
			"score": score,
			"index": int(entry.get("index", 0)),
			"entry": entry,
		})

	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["score"]), float(b["score"])):
			return float(a["score"]) < float(b["score"])
		return int(a["index"]) < int(b["index"])
	)

	var best_score: float = float(scored[0]["score"])
	var pool: Array[Dictionary] = []
	for item in scored:
		if float(item["score"]) <= best_score + 1.25 or pool.size() < 4:
			pool.append(item["entry"])
		if pool.size() >= 6 and float(item["score"]) > best_score + 1.25:
			break

	var seed_val: int = absi(profile.random_seed) if profile != null else 0
	return pool[seed_val % pool.size()]

## Build DungeonMapData by matching the profile against the layout catalog.
static func build_map_data_for_profile(
	profile: DungeonProfile,
	preferred_size_tier: String = "",
	preferred_shape: String = ""
) -> DungeonMapData:
	var chosen: Dictionary = select_layout_for_profile(profile, preferred_size_tier, preferred_shape)
	if chosen.is_empty():
		return null

	var file_name: String = str(chosen.get("file", ""))
	if file_name.is_empty():
		return null

	var path: String = "%s/%s" % [LAYOUTS_DIR, file_name]
	var seed_val: int = profile.random_seed if profile != null else 0
	var theme_override: String = profile.visual_theme if profile != null else ""
	return load_layout_by_path(path, seed_val, theme_override)

## Load a layout JSON by id (e.g., "reflective_003_u_shaped_courtyard").
static func load_layout_by_id(layout_id: String, seed_val: int = 0) -> DungeonMapData:
	for entry in get_manifest():
		if str(entry.get("id", "")) == layout_id:
			var path: String = "%s/%s" % [LAYOUTS_DIR, str(entry.get("file", ""))]
			return load_layout_by_path(path, seed_val)
	return null

## Load an ASCII JSON layout file and convert it to DungeonMapData.
static func load_layout_by_path(path: String, seed_val: int = 0, visual_theme_override: String = "") -> DungeonMapData:
	if not FileAccess.file_exists(path):
		push_warning("[LayoutLoader] Layout file not found: %s" % path)
		return null

	var raw_text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("[LayoutLoader] Failed to parse layout JSON: %s" % path)
		return null

	return parse_layout_dict(parsed, seed_val, visual_theme_override)

## Parse an in-memory layout dictionary (including ASCII "grid") into DungeonMapData.
static func parse_layout_dict(raw: Dictionary, seed_val: int = 0, visual_theme_override: String = "") -> DungeonMapData:
	var grid: Variant = raw.get("grid", [])
	if typeof(grid) != TYPE_ARRAY or grid.is_empty():
		push_warning("[LayoutLoader] Layout '%s' has an empty grid" % str(raw.get("id", "")))
		return null

	var data := DungeonMapData.new()
	data.seed_value = seed_val
	data.visual_theme = visual_theme_override if not visual_theme_override.is_empty() else str(raw.get("visual_theme", "uncertain"))

	var height: int = grid.size()
	var width: int = 0
	var has_entrance: bool = false
	var has_exit: bool = false

	for y in range(height):
		var row_str: String = str(grid[y])
		width = maxi(width, row_str.length())
		for x in range(row_str.length()):
			var ch: String = row_str.substr(x, 1)
			var cell := Vector2i(x, y)
			match ch:
				"#":
					data.wall_cells[cell] = true
				".":
					data.floor_cells[cell] = true
				"S":
					data.floor_cells[cell] = true
					data.entrance_cell = cell
					has_entrance = true
				"E":
					data.floor_cells[cell] = true
					data.exit_cell = cell
					has_exit = true
				"C":
					data.floor_cells[cell] = true
					data.obstacles[cell] = "crate"
				"B":
					data.floor_cells[cell] = true
					data.obstacles[cell] = "barrel"
				"K":
					data.floor_cells[cell] = true
					data.decorations[cell] = "sack"
				"X":
					data.floor_cells[cell] = true
					data.decorations[cell] = "crystal"
				",":
					data.floor_cells[cell] = true
					data.decorations[cell] = _crack_tag_for_cell(cell, seed_val)
				_:
					pass

	data.width = maxi(int(raw.get("width", width)), width)
	data.height = maxi(int(raw.get("height", height)), height)

	# Auto-seal any missing 8-connected wall border around floor cells so manual ASCII edits stay safe.
	for cell in data.floor_cells:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var nb := Vector2i(cell.x + dx, cell.y + dy)
				if not data.floor_cells.has(nb):
					data.wall_cells[nb] = true

	var raw_rooms: Variant = raw.get("rooms", [])
	if typeof(raw_rooms) == TYPE_ARRAY:
		for r in raw_rooms:
			if typeof(r) == TYPE_ARRAY and r.size() >= 4:
				data.rooms.append(Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])))

	var raw_corridors: Variant = raw.get("corridors", [])
	if typeof(raw_corridors) == TYPE_ARRAY:
		for c in raw_corridors:
			if typeof(c) == TYPE_ARRAY and c.size() >= 4:
				data.corridors.append(Rect2i(int(c[0]), int(c[1]), int(c[2]), int(c[3])))

	if data.rooms.is_empty() and not data.floor_cells.is_empty():
		data.rooms.append(_bounding_rect(data.floor_cells))

	if not has_entrance and not data.rooms.is_empty():
		data.entrance_cell = data.rooms[0].get_center()
	if not has_exit and not data.rooms.is_empty():
		data.exit_cell = data.rooms[data.rooms.size() - 1].get_center()

	DungeonMapData.resolve_exit_door(data)
	return data

static func _crack_tag_for_cell(cell: Vector2i, seed_val: int) -> String:
	var h: int = absi(cell.x * 73856093 + cell.y * 19349663 + seed_val) % 3
	if h == 0:
		return "crack"
	if h == 1:
		return "crack_1"
	return "crack_2"

static func _bounding_rect(cells: Dictionary) -> Rect2i:
	var min_x: int = 1 << 20
	var min_y: int = 1 << 20
	var max_x: int = -(1 << 20)
	var max_y: int = -(1 << 20)
	for cell in cells:
		min_x = mini(min_x, cell.x)
		min_y = mini(min_y, cell.y)
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)
	return Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)
