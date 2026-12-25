## Player.gd
## Top-down CharacterBody2D controller with 4-directional Swordsman animations.
## Supports WASD and arrow keys for 8-directional movement with wall collision.
extends CharacterBody2D

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------
signal health_changed(new_health: int, max_health: int)
signal player_died()

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------
const IDLE_SHEET_PATH: String = "res://assets/characters/player/CustomHero/Idle.png"
const WALK_SHEET_PATH: String = "res://assets/characters/player/CustomHero/Walk.png"
const ATMOSPHERE_SCRIPT := preload("res://scripts/dungeon/DungeonAtmosphere.gd")
const FRAME_SIZE: Vector2i = Vector2i(64, 64)
const DIR_ROW_NAMES: Array[String] = ["down", "left", "right", "up"]
const FOOTSTEP_SPACING: float = 27.0

# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------
@export var speed: float = 96.0     ## pixels per second (6 tiles/sec at 16px)
@export var max_health: int = 100
var health: int = max_health

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
var _facing: String = "down"
var _nearby_pickups: Array[Node] = []
var _footstep_distance: float = 0.0

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------
func _ready() -> void:
	health = max_health
	add_to_group("player")
	_setup_animations()
	_setup_torch_light()
	print("[Player] Spawned — health: %d/%d  speed: %.0f" % [health, max_health, speed])

func _setup_torch_light() -> void:
	var light := PointLight2D.new()
	light.name = "TorchLight"
	light.texture = ATMOSPHERE_SCRIPT.create_radial_light_texture()
	light.color = Color(1.0, 0.84, 0.60, 1.0)
	light.energy = 0.85
	light.texture_scale = 2.6
	light.position = Vector2(0.0, -4.0)
	add_child(light)

func _physics_process(_delta: float) -> void:
	var direction := _read_input()
	velocity = direction * speed
	if direction != Vector2.ZERO:
		var previous_position: Vector2 = global_position
		move_and_slide()
		_footstep_distance += previous_position.distance_to(global_position)
		if _footstep_distance >= FOOTSTEP_SPACING:
			_footstep_distance = fmod(_footstep_distance, FOOTSTEP_SPACING)
			var audio := get_node_or_null("/root/AudioManager")
			if audio != null:
				audio.play_footstep()
	else:
		_footstep_distance = 0.0
	_update_animation(direction)

func _unhandled_input(event: InputEvent) -> void:
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E) or event.is_action_pressed("ui_accept"):
		interact_nearest_pickup()

# ---------------------------------------------------------------------------
# Resource Interaction
# ---------------------------------------------------------------------------
func register_nearby_pickup(pickup: Node) -> void:
	if not pickup in _nearby_pickups:
		_nearby_pickups.append(pickup)

func unregister_nearby_pickup(pickup: Node) -> void:
	_nearby_pickups.erase(pickup)

func interact_nearest_pickup() -> bool:
	# Prune freed and queued-for-deletion pickups before choosing a target.
	_nearby_pickups = _nearby_pickups.filter(func(p): return is_instance_valid(p) and not p.is_queued_for_deletion())
	if _nearby_pickups.is_empty():
		return false
	var nearest: Node = _nearby_pickups[0]
	var best_dist: float = global_position.distance_squared_to(nearest.global_position)
	for p in _nearby_pickups:
		var d: float = global_position.distance_squared_to(p.global_position)
		if d < best_dist:
			best_dist = d
			nearest = p
	if nearest.has_method("collect"):
		var collected: bool = nearest.collect()
		if collected:
			_nearby_pickups.erase(nearest)
		return collected
	return false

# ---------------------------------------------------------------------------
# Animations
# ---------------------------------------------------------------------------
func _setup_animations() -> void:
	if sprite == null:
		return
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")

	var idle_tex: Texture2D = load(IDLE_SHEET_PATH)
	var walk_tex: Texture2D = load(WALK_SHEET_PATH)
	if idle_tex != null:
		_add_sheet_rows(frames, "idle", idle_tex, 4, 6.0)
	if walk_tex != null:
		_add_sheet_rows(frames, "walk", walk_tex, 4, 8.0)

	sprite.sprite_frames = frames
	if frames.has_animation("idle_down"):
		sprite.play("idle_down")

func _add_sheet_rows(frames: SpriteFrames, prefix: String, tex: Texture2D, cols: int, fps: float) -> void:
	for row in range(DIR_ROW_NAMES.size()):
		var anim_name: String = "%s_%s" % [prefix, DIR_ROW_NAMES[row]]
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, fps)
		frames.set_animation_loop(anim_name, true)
		for col in range(cols):
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(col * FRAME_SIZE.x, row * FRAME_SIZE.y, FRAME_SIZE.x, FRAME_SIZE.y)
			frames.add_frame(anim_name, atlas)

func _update_animation(direction: Vector2) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	if direction == Vector2.ZERO:
		var idle_anim: String = "idle_" + _facing
		if sprite.animation != idle_anim and sprite.sprite_frames.has_animation(idle_anim):
			sprite.play(idle_anim)
		return

	if absf(direction.x) > absf(direction.y):
		_facing = "right" if direction.x > 0.0 else "left"
	else:
		_facing = "down" if direction.y > 0.0 else "up"

	var walk_anim: String = "walk_" + _facing
	if sprite.animation != walk_anim and sprite.sprite_frames.has_animation(walk_anim):
		sprite.play(walk_anim)

# ---------------------------------------------------------------------------
# Input (supports both arrow keys via ui_* and WASD)
# ---------------------------------------------------------------------------
func _read_input() -> Vector2:
	var dir := Vector2.ZERO
	dir.x = Input.get_axis("ui_left", "ui_right") + Input.get_axis("move_left", "move_right")
	dir.y = Input.get_axis("ui_up", "ui_down") + Input.get_axis("move_up", "move_down")
	if Input.is_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_W):
		dir.y -= 1.0
	if Input.is_key_pressed(KEY_S):
		dir.y += 1.0
	return dir.normalized()

# ---------------------------------------------------------------------------
# Health (stub — combat not implemented)
# ---------------------------------------------------------------------------
func take_damage(amount: int) -> void:
	health = max(0, health - amount)
	health_changed.emit(health, max_health)
	if health == 0:
		_die()

func heal(amount: int) -> void:
	health = min(max_health, health + amount)
	health_changed.emit(health, max_health)

func _die() -> void:
	print("[Player] Died")
	player_died.emit()
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.notify_player_died()
