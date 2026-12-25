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
const IDLE_SHEET_PATH: String = "res://assets/characters/player/Swordsman_lvl1/With_shadow/Swordsman_lvl1_Idle_with_shadow.png"
const WALK_SHEET_PATH: String = "res://assets/characters/player/Swordsman_lvl1/With_shadow/Swordsman_lvl1_Walk_with_shadow.png"
const RUN_SHEET_PATH: String = "res://assets/characters/player/Swordsman_lvl1/With_shadow/Swordsman_lvl1_Run_with_shadow.png"
const ATTACK_SHEET_PATH: String = "res://assets/characters/player/Swordsman_lvl1/With_shadow/Swordsman_lvl1_attack_with_shadow.png"
const HURT_SHEET_PATH: String = "res://assets/characters/player/Swordsman_lvl1/With_shadow/Swordsman_lvl1_Hurt_with_shadow.png"
const DEATH_SHEET_PATH: String = "res://assets/characters/player/Swordsman_lvl1/With_shadow/Swordsman_lvl1_Death_with_shadow.png"
const FRAME_SIZE: Vector2i = Vector2i(64, 64)
const DIR_ROW_NAMES: Array[String] = ["down", "left", "right", "up"]
const FOOTSTEP_SPACING: float = 27.0

# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------
@export var speed: float = 96.0     ## pixels per second (6 tiles/sec at 16px)
@export var max_health: int = 100
@export var dash_speed: float = 310.0
@export var dash_duration: float = 0.16
@export var dash_cooldown: float = 0.85
var health: int = max_health

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
var _facing: String = "down"
var _nearby_pickups: Array[Node] = []
var _footstep_distance: float = 0.0
var _combat_knockback_velocity: Vector2 = Vector2.ZERO
var _dash_direction: Vector2 = Vector2.DOWN
var _dash_time_left: float = 0.0
var _dash_cooldown_left: float = 0.0
@onready var _player_combat: Node = get_node_or_null("PlayerCombat")

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------
func _ready() -> void:
	health = max_health
	add_to_group("player")
	_setup_animations()
	if _player_combat != null:
		_player_combat.connect("health_changed", _on_combat_health_changed)
		_player_combat.connect("died", _on_combat_died)
	print("[Player] Spawned — health: %d/%d  speed: %.0f" % [health, max_health, speed])

func _physics_process(_delta: float) -> void:
	var direction := _read_input()
	if InputMap.has_action("dash") and Input.is_action_just_pressed("dash"):
		request_dash()
	_dash_cooldown_left = maxf(_dash_cooldown_left - _delta, 0.0)
	var is_dashing := _dash_time_left > 0.0
	if is_dashing:
		velocity = _dash_direction * dash_speed + _combat_knockback_velocity
		_dash_time_left = maxf(_dash_time_left - _delta, 0.0)
	else:
		velocity = direction * speed + _combat_knockback_velocity
	var previous_position: Vector2 = global_position
	move_and_slide()
	_combat_knockback_velocity = _combat_knockback_velocity.move_toward(Vector2.ZERO, 900.0 * _delta)
	if direction != Vector2.ZERO:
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
	var attack_tex: Texture2D = load(ATTACK_SHEET_PATH)
	var hurt_tex: Texture2D = load(HURT_SHEET_PATH)
	var death_tex: Texture2D = load(DEATH_SHEET_PATH)
	if idle_tex != null:
		_add_sheet_rows(frames, "idle", idle_tex, 12, 8.0)
	if walk_tex != null:
		_add_sheet_rows(frames, "walk", walk_tex, 6, 10.0)
	var run_tex: Texture2D = load(RUN_SHEET_PATH)
	if run_tex != null:
		_add_sheet_rows(frames, "run", run_tex, 8, 12.0)
	if attack_tex != null:
		_add_sheet_rows(frames, "attack", attack_tex, 8, 14.0, false)
	if hurt_tex != null:
		_add_sheet_rows(frames, "hurt", hurt_tex, 5, 10.0, false)
	if death_tex != null:
		_add_sheet_rows(frames, "death", death_tex, 7, 9.0, false)

	sprite.sprite_frames = frames
	if frames.has_animation("idle_down"):
		sprite.play("idle_down")

func _add_sheet_rows(frames: SpriteFrames, prefix: String, tex: Texture2D, cols: int, fps: float, loop: bool = true) -> void:
	for row in range(DIR_ROW_NAMES.size()):
		var anim_name: String = "%s_%s" % [prefix, DIR_ROW_NAMES[row]]
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, fps)
		frames.set_animation_loop(anim_name, loop)
		for col in range(cols):
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(col * FRAME_SIZE.x, row * FRAME_SIZE.y, FRAME_SIZE.x, FRAME_SIZE.y)
			frames.add_frame(anim_name, atlas)

func _update_animation(direction: Vector2) -> void:
	if direction != Vector2.ZERO:
		if absf(direction.x) > absf(direction.y):
			_facing = "right" if direction.x > 0.0 else "left"
		else:
			_facing = "down" if direction.y > 0.0 else "up"
	if _player_combat != null and direction != Vector2.ZERO:
		_player_combat.call("set_facing_direction", direction)
	if sprite == null or sprite.sprite_frames == null:
		return
	if (sprite.animation.begins_with("attack_") or sprite.animation.begins_with("hurt_")) and sprite.is_playing():
		return
	if _player_combat != null:
		if bool(_player_combat.get("is_dead")):
			play_combat_animation("death")
			return
		if bool(_player_combat.get("is_attacking")):
			play_combat_animation("attack")
			return
		if bool(_player_combat.get("is_hurt")):
			play_combat_animation("hurt")
			return
	if _dash_time_left > 0.0:
		play_combat_animation("run")
		return
	if direction == Vector2.ZERO:
		var idle_anim: String = "idle_" + _facing
		if sprite.animation != idle_anim and sprite.sprite_frames.has_animation(idle_anim):
			sprite.play(idle_anim)
		return

	var walk_anim: String = "walk_" + _facing
	if sprite.animation != walk_anim and sprite.sprite_frames.has_animation(walk_anim):
		sprite.play(walk_anim)

func play_combat_animation(action: String) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	if action == "death":
		sprite.process_mode = Node.PROCESS_MODE_ALWAYS
	var animation_name := "%s_%s" % [action, _facing]
	if sprite.sprite_frames.has_animation(animation_name) and sprite.animation != animation_name:
		sprite.play(animation_name)

func apply_combat_knockback(impulse: Vector2) -> void:
	_combat_knockback_velocity += impulse

func request_dash() -> void:
	if _dash_cooldown_left > 0.0 or _dash_time_left > 0.0:
		return
	if _player_combat != null and bool(_player_combat.get("is_dead")):
		return
	var direction := _read_input()
	if direction == Vector2.ZERO:
		direction = _facing_to_vector()
	_dash_direction = direction.normalized()
	_dash_time_left = dash_duration
	_dash_cooldown_left = dash_cooldown
	if _player_combat != null:
		_player_combat.call("set_facing_direction", _dash_direction)

func _facing_to_vector() -> Vector2:
	match _facing:
		"left": return Vector2.LEFT
		"right": return Vector2.RIGHT
		"up": return Vector2.UP
		_: return Vector2.DOWN

func take_damage(amount: int, source_position: Vector2 = Vector2.ZERO, knockback_strength: float = 150.0) -> void:
	if _player_combat != null:
		_player_combat.call("take_damage", amount, source_position, knockback_strength)
		return
	health = max(0, health - amount)
	health_changed.emit(health, max_health)
	if health == 0:
		_die()

func heal(amount: int) -> void:
	if _player_combat != null:
		_player_combat.call("heal", amount)
		return
	health = min(max_health, health + amount)
	health_changed.emit(health, max_health)

func _on_combat_health_changed(current_health: int, maximum_health: int) -> void:
	health = current_health
	max_health = maximum_health
	health_changed.emit(health, max_health)

func _on_combat_died() -> void:
	player_died.emit()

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
func _die() -> void:
	print("[Player] Died")
	player_died.emit()
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.notify_player_died()
