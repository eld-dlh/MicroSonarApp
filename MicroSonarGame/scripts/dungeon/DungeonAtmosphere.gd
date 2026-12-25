## DungeonAtmosphere.gd
## Populates procedural dungeons with solid animated firelight (braziers, candles),
## wall sconces, solid softened crystal clusters, ambient dust motes, and exit portal VFX.
## Keeps Entities untouched so gameplay/test assumptions on Entities remain intact.
class_name DungeonAtmosphere
extends Node2D

const FIRE_SHEET_PATH: String = "res://assets/dungeon_tileset/pixel_dungeon/Tiled_files/fire_animation.png"
const CANDLE_SHEET_PATH: String = "res://assets/dungeon_tileset/pixel_dungeon/Tiled_files/fire_animation2.png"
const PORTAL_FRAMES_PATH: String = "res://assets/effects/godot_pixel_effects/magic/magic-ice-48.tres"
const TILE_SIZE: int = 16

const PIXELATE_SHADER_CODE: String = """
shader_type canvas_item;
varying vec4 v_modulate;
uniform float texel_block : hint_range(1.0, 16.0) = 2.0;
void vertex() {
	v_modulate = COLOR;
}
void fragment() {
	vec2 step_uv = TEXTURE_PIXEL_SIZE * texel_block;
	vec2 grid_uv = (floor(UV / step_uv) + 0.5) * step_uv;
	COLOR = texture(TEXTURE, grid_uv) * v_modulate;
}
"""

const THEME_AMBIENT_COLORS: Dictionary = {
	"reflective": Color(0.58, 0.64, 0.80, 1.0),
	"dampened": Color(0.66, 0.60, 0.54, 1.0),
	"open_weak": Color(0.72, 0.74, 0.78, 1.0),
	"uncertain": Color(0.65, 0.65, 0.73, 1.0),
}

const THEME_CRYSTALS: Dictionary = {
	"reflective": [
		"res://assets/crystals/crystals_blue/crystal_blue1.png",
		"res://assets/crystals/crystals_blue/crystal_blue3.png",
		"res://assets/crystals/crystals_violet/crystal_violet2.png",
	],
	"dampened": [
		"res://assets/crystals/crystals_green/crystal_green1.png",
		"res://assets/crystals/crystals_lime/crystal_lime2.png",
		"res://assets/crystals/crystals_green/crystal_green4.png",
	],
	"open_weak": [
		"res://assets/crystals/crystals_orange/crystal_orange1.png",
		"res://assets/crystals/crystals_white-gold/crystal_white-gold2.png",
		"res://assets/crystals/crystals_orange/crystal_orange3.png",
	],
	"uncertain": [
		"res://assets/crystals/crystals_blue/crystal_blue2.png",
		"res://assets/crystals/crystals_white-gold/crystal_white-gold1.png",
	],
}

const THEME_CRYSTAL_LIGHT: Dictionary = {
	"reflective": Color(0.45, 0.80, 1.0, 1.0),
	"dampened": Color(0.48, 0.94, 0.56, 1.0),
	"open_weak": Color(1.0, 0.78, 0.42, 1.0),
	"uncertain": Color(0.58, 0.84, 1.0, 1.0),
}

var _light_tex: Texture2D = null
var _fire_frames: SpriteFrames = null
var _candle_frames: SpriteFrames = null
var _portal_frames: SpriteFrames = null
var _fire_pixel_mat: ShaderMaterial = null
var _crystal_pixel_mat: ShaderMaterial = null
var _flicker_lights: Array[Dictionary] = []
var _elapsed: float = 0.0

func _ready() -> void:
	_light_tex = create_radial_light_texture()
	var shader := Shader.new()
	shader.code = PIXELATE_SHADER_CODE

	_fire_pixel_mat = ShaderMaterial.new()
	_fire_pixel_mat.shader = shader
	_fire_pixel_mat.set_shader_parameter("texel_block", 2.5)

	_crystal_pixel_mat = ShaderMaterial.new()
	_crystal_pixel_mat.shader = shader
	_crystal_pixel_mat.set_shader_parameter("texel_block", 7.0)

	_fire_frames = _build_fire_frames()
	_candle_frames = _build_candle_frames()
	if ResourceLoader.exists(PORTAL_FRAMES_PATH):
		var loaded := ResourceLoader.load(PORTAL_FRAMES_PATH)
		if loaded is SpriteFrames:
			_portal_frames = loaded as SpriteFrames

func _process(delta: float) -> void:
	if _flicker_lights.is_empty():
		return
	_elapsed += delta
	for item in _flicker_lights:
		var light := item.get("light") as PointLight2D
		if not is_instance_valid(light):
			continue
		var base_e: float = float(item.get("base_energy", 0.9))
		var phase: float = float(item.get("phase", 0.0))
		var wave := sin(_elapsed * 7.5 + phase) * 0.07 + sin(_elapsed * 13.0 + phase * 1.7) * 0.04
		light.energy = maxf(0.2, base_e + wave)

static func create_radial_light_texture(size_px: int = 128) -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.38), Color(1, 1, 1, 0)])
	grad.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = size_px
	tex.height = size_px
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	return tex

func populate(
	map_data: DungeonMapData,
	profile: DungeonProfile,
	canvas_mod: CanvasModulate,
	seed_val: int,
	resources_container: Node2D = null
) -> void:
	_clear()
	if map_data == null or map_data.rooms.is_empty():
		return

	var theme: String = profile.visual_theme if profile != null else "uncertain"
	if canvas_mod != null:
		canvas_mod.color = THEME_AMBIENT_COLORS.get(theme, THEME_AMBIENT_COLORS["uncertain"])

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val ^ 0x417A05F9

	var room_cells: Dictionary = _collect_room_cells(map_data)
	var reserved: Dictionary = _build_reserved_cells(map_data, resources_container)

	_spawn_wall_torches(map_data, rng)
	_spawn_room_braziers_and_candles(map_data, room_cells, reserved, rng)
	_spawn_crystal_clusters(map_data, theme, room_cells, reserved, rng)
	_spawn_exit_portal_aura(map_data)
	_spawn_ambient_particles(map_data, theme, rng)

func _clear() -> void:
	_flicker_lights.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()

func _collect_room_cells(map_data: DungeonMapData) -> Dictionary:
	var cells: Dictionary = {}
	for room in map_data.rooms:
		for x in range(room.position.x, room.end.x):
			for y in range(room.position.y, room.end.y):
				var cell := Vector2i(x, y)
				if map_data.floor_cells.has(cell):
					cells[cell] = true
	return cells

func _build_reserved_cells(map_data: DungeonMapData, resources_container: Node2D) -> Dictionary:
	var reserved: Dictionary = {
		map_data.entrance_cell: true,
		map_data.exit_cell: true,
	}
	if map_data.has_exit_door():
		reserved[map_data.exit_cell + Vector2i.RIGHT] = true
	for cell in map_data.obstacles:
		reserved[cell] = true
	for cell in map_data.decorations:
		reserved[cell] = true
	if resources_container != null:
		for child in resources_container.get_children():
			if child is Node2D and not child.is_queued_for_deletion():
				var cell := Vector2i(
					floori((child as Node2D).position.x / float(TILE_SIZE)),
					floori((child as Node2D).position.y / float(TILE_SIZE))
				)
				reserved[cell] = true
	return reserved

func _is_safe_solid_prop_cell(cell: Vector2i, map_data: DungeonMapData, room_cells: Dictionary, reserved: Dictionary) -> bool:
	if reserved.has(cell) or not map_data.is_walkable(cell):
		return false
	if absi(cell.x - map_data.entrance_cell.x) + absi(cell.y - map_data.entrance_cell.y) <= 1:
		return false
	if absi(cell.x - map_data.exit_cell.x) + absi(cell.y - map_data.exit_cell.y) <= 1:
		return false
	# Never block doorways or narrow paths adjacent to corridors.
	for d: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var n: Vector2i = cell + d
		if map_data.floor_cells.has(n) and not room_cells.has(n):
			return false
	return true

func _add_solid_collider(pos: Vector2, box_size: Vector2 = Vector2(12.0, 12.0)) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 1
	body.position = pos
	var shape_node := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = box_size
	shape_node.shape = rect
	body.add_child(shape_node)
	add_child(body)
	return body

func _spawn_wall_torches(map_data: DungeonMapData, rng: RandomNumberGenerator) -> void:
	if _fire_frames == null:
		return
	var north_walls: Array[Vector2i] = []
	for cell in map_data.wall_cells:
		if map_data.floor_cells.has(cell + Vector2i.DOWN):
			north_walls.append(cell)
	north_walls.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or (a.y == b.y and a.x < b.x)
	)

	var placed_torches: Array[Vector2i] = []
	for cell in north_walls:
		if map_data.has_exit_door() and cell.y == map_data.exit_door_cell.y:
			if absi(cell.x - map_data.exit_door_cell.x) <= 1 or absi(cell.x - (map_data.exit_door_cell.x + 1)) <= 1:
				continue
		var too_close := false
		for prev in placed_torches:
			if absi(cell.x - prev.x) + absi(cell.y - prev.y) < 6:
				too_close = true
				break
		if too_close:
			continue
		if rng.randf() > 0.60 and not placed_torches.is_empty():
			continue

		placed_torches.append(cell)
		var pos := _cell_center(cell) + Vector2(0.0, 1.0)
		var anim := AnimatedSprite2D.new()
		anim.sprite_frames = _fire_frames
		anim.animation = "wall_torch"
		anim.scale = Vector2(0.38, 0.38)
		anim.position = pos
		anim.z_index = 0
		anim.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		anim.material = _fire_pixel_mat
		anim.modulate = Color(1.0, 0.96, 0.90, 0.90)
		anim.frame = rng.randi() % 6
		anim.play("wall_torch")
		add_child(anim)

		_add_flicker_light(pos + Vector2(0.0, 4.0), Color(1.0, 0.72, 0.36, 1.0), 0.92, 1.65, rng.randf() * TAU)

func _spawn_room_braziers_and_candles(
	map_data: DungeonMapData,
	room_cells: Dictionary,
	reserved: Dictionary,
	rng: RandomNumberGenerator
) -> void:
	for room_idx in range(map_data.rooms.size()):
		var room: Rect2i = map_data.rooms[room_idx]
		if room.size.x < 4 or room.size.y < 4:
			continue
		var candidates: Array[Vector2i] = []
		for x in range(room.position.x + 1, room.end.x - 1):
			for y in range(room.position.y + 1, room.end.y - 1):
				var cell := Vector2i(x, y)
				if _is_safe_solid_prop_cell(cell, map_data, room_cells, reserved):
					candidates.append(cell)

		if candidates.is_empty():
			continue

		if room_idx == 0 and _fire_frames != null:
			candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
				return a.distance_squared_to(map_data.entrance_cell) < b.distance_squared_to(map_data.entrance_cell)
			)
			var brazier_cell: Vector2i = candidates[0]
			reserved[brazier_cell] = true
			var bpos := _cell_center(brazier_cell)
			var body := _add_solid_collider(bpos, Vector2(12.0, 12.0))
			var brazier := AnimatedSprite2D.new()
			brazier.sprite_frames = _fire_frames
			brazier.animation = "brazier"
			brazier.scale = Vector2(0.40, 0.40)
			brazier.z_index = 0
			brazier.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			brazier.material = _fire_pixel_mat
			brazier.modulate = Color(1.0, 0.96, 0.90, 0.92)
			brazier.play("brazier")
			body.add_child(brazier)
			_add_flicker_light(bpos, Color(1.0, 0.68, 0.30, 1.0), 1.05, 1.9, rng.randf() * TAU)
		elif _candle_frames != null and rng.randf() < 0.65:
			var candle_cell: Vector2i = candidates[rng.randi() % candidates.size()]
			reserved[candle_cell] = true
			var cpos := _cell_center(candle_cell)
			var body := _add_solid_collider(cpos, Vector2(10.0, 10.0))
			var anim_name := "candles_triple" if rng.randf() < 0.55 else "candles_single"
			var candles := AnimatedSprite2D.new()
			candles.sprite_frames = _candle_frames
			candles.animation = anim_name
			candles.scale = Vector2(0.50, 0.50)
			candles.z_index = 0
			candles.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			candles.material = _fire_pixel_mat
			candles.modulate = Color(1.0, 0.96, 0.90, 0.90)
			candles.frame = rng.randi() % 6
			candles.play(anim_name)
			body.add_child(candles)
			_add_flicker_light(cpos, Color(1.0, 0.78, 0.42, 1.0), 0.72, 1.2, rng.randf() * TAU)

func _spawn_crystal_clusters(
	map_data: DungeonMapData,
	theme: String,
	room_cells: Dictionary,
	reserved: Dictionary,
	rng: RandomNumberGenerator
) -> void:
	var paths: Array = THEME_CRYSTALS.get(theme, THEME_CRYSTALS["uncertain"])
	if paths.is_empty():
		return
	var crystal_color: Color = THEME_CRYSTAL_LIGHT.get(theme, Color(0.55, 0.85, 1.0, 1.0))

	for room_idx in range(map_data.rooms.size()):
		if room_idx == 0 or rng.randf() > 0.62:
			continue
		var room: Rect2i = map_data.rooms[room_idx]
		if room.size.x < 4 or room.size.y < 4:
			continue
		var corners: Array[Vector2i] = [
			Vector2i(room.position.x, room.position.y),
			Vector2i(room.end.x - 1, room.position.y),
			Vector2i(room.position.x, room.end.y - 1),
			Vector2i(room.end.x - 1, room.end.y - 1),
		]
		var chosen := Vector2i(-1, -1)
		for c in corners:
			if _is_safe_solid_prop_cell(c, map_data, room_cells, reserved):
				chosen = c
				break
		if chosen == Vector2i(-1, -1):
			continue
		reserved[chosen] = true

		var path := str(paths[rng.randi() % paths.size()])
		if not ResourceLoader.exists(path):
			continue
		var tex := ResourceLoader.load(path) as Texture2D
		if tex == null:
			continue

		var pos := _cell_center(chosen)
		var body := _add_solid_collider(pos, Vector2(12.0, 12.0))
		var sprite := Sprite2D.new()
		sprite.texture = tex
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.material = _crystal_pixel_mat
		sprite.scale = Vector2(0.13, 0.13)
		sprite.position = Vector2(0.0, -2.0)
		sprite.modulate = Color(0.88, 0.90, 0.96, 0.88)
		sprite.z_index = 0
		body.add_child(sprite)

		var light := PointLight2D.new()
		light.texture = _light_tex
		light.color = crystal_color
		light.energy = 0.68
		light.texture_scale = 1.1
		light.position = pos
		add_child(light)

func _spawn_exit_portal_aura(map_data: DungeonMapData) -> void:
	var pos: Vector2 = _cell_center(map_data.exit_cell)
	if map_data.has_exit_door():
		pos = Vector2((float(map_data.exit_door_cell.x) + 1.0) * TILE_SIZE, (float(map_data.exit_door_cell.y) + 1.0) * TILE_SIZE)
	if _portal_frames != null:
		var anim := AnimatedSprite2D.new()
		anim.sprite_frames = _portal_frames
		anim.scale = Vector2(0.42, 0.42)
		anim.modulate = Color(0.70, 0.95, 1.0, 0.68)
		anim.position = pos
		anim.z_index = -1
		anim.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		anim.material = _fire_pixel_mat
		anim.play()
		add_child(anim)

	var light := PointLight2D.new()
	light.texture = _light_tex
	light.color = Color(0.35, 0.88, 1.0, 1.0)
	light.energy = 1.15
	light.texture_scale = 1.85
	light.position = pos
	add_child(light)

func _spawn_ambient_particles(map_data: DungeonMapData, theme: String, rng: RandomNumberGenerator) -> void:
	var mote_color := Color(0.95, 0.86, 0.68, 0.38)
	if theme == "reflective":
		mote_color = Color(0.68, 0.90, 1.0, 0.42)
	elif theme == "dampened":
		mote_color = Color(0.72, 0.92, 0.64, 0.36)

	for room_idx in range(map_data.rooms.size()):
		if room_idx > 0 and rng.randf() > 0.6:
			continue
		var room: Rect2i = map_data.rooms[room_idx]
		var particles := CPUParticles2D.new()
		particles.position = _cell_center(room.get_center())
		particles.amount = 10
		particles.lifetime = 3.2
		particles.preprocess = 1.5
		particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		particles.emission_rect_extents = Vector2(room.size.x * TILE_SIZE * 0.4, room.size.y * TILE_SIZE * 0.4)
		particles.gravity = Vector2(0.0, -4.0)
		particles.initial_velocity_min = 2.0
		particles.initial_velocity_max = 6.0
		particles.direction = Vector2(0.0, -1.0)
		particles.spread = 180.0
		particles.scale_amount_min = 1.2
		particles.scale_amount_max = 2.2
		particles.color = mote_color
		particles.z_index = 0
		add_child(particles)

func _add_flicker_light(pos: Vector2, color: Color, energy: float, scale_val: float, phase: float) -> void:
	var light := PointLight2D.new()
	light.texture = _light_tex
	light.color = color
	light.energy = energy
	light.texture_scale = scale_val
	light.position = pos
	add_child(light)
	_flicker_lights.append({
		"light": light,
		"base_energy": energy,
		"phase": phase,
	})

func _build_fire_frames() -> SpriteFrames:
	if not ResourceLoader.exists(FIRE_SHEET_PATH):
		return null
	var tex := ResourceLoader.load(FIRE_SHEET_PATH) as Texture2D
	if tex == null:
		return null
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	_add_rect_frames(frames, "wall_torch", tex, 38, 36, 48, 6, 10.0)
	_add_rect_frames(frames, "brazier", tex, 130, 40, 48, 6, 10.0)
	return frames

func _build_candle_frames() -> SpriteFrames:
	if not ResourceLoader.exists(CANDLE_SHEET_PATH):
		return null
	var tex := ResourceLoader.load(CANDLE_SHEET_PATH) as Texture2D
	if tex == null:
		return null
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	_add_rect_frames(frames, "candles_triple", tex, 0, 32, 32, 6, 8.0)
	_add_rect_frames(frames, "candles_single", tex, 64, 32, 32, 6, 8.0)
	return frames

func _add_rect_frames(frames: SpriteFrames, anim_name: String, tex: Texture2D, x_off: int, w: int, row_h: int, row_count: int, fps: float) -> void:
	frames.add_animation(anim_name)
	frames.set_animation_speed(anim_name, fps)
	frames.set_animation_loop(anim_name, true)
	for r in range(row_count):
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(x_off, r * row_h, w, row_h)
		frames.add_frame(anim_name, atlas)

func _cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * TILE_SIZE + TILE_SIZE * 0.5, cell.y * TILE_SIZE + TILE_SIZE * 0.5)
