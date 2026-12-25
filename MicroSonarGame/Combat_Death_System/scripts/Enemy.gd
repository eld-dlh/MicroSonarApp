extends CharacterBody2D
class_name DungeonEnemy

signal health_changed(current_health: int, maximum_health: int)
signal died(enemy: Node)

enum Variant { SLIME1, SLIME2, SLIME3 }
enum State { IDLE, PATROL, CHASE, ATTACK, HURT, DEATH }

@export var enemy_variant: Variant = Variant.SLIME1
@export var max_health: int = 45
@export var move_speed: float = 75.0
@export var contact_damage: int = 10
@export var attack_range: float = 25.0
@export var detection_range: float = 190.0
@export var attack_cooldown: float = 1.1
@export var knockback_strength: float = 170.0
@export var knockback_decay: float = 900.0
@export var death_delay: float = 0.35
@export var stop_distance: float = 17.0
@export var patrol_radius: float = 48.0
@export var patrol_speed: float = 34.0

var current_health: int
var is_dead := false
var _player: Node2D
var _attack_ready := true
var _knockback_velocity := Vector2.ZERO
var _attack_timer: Timer
var _death_timer: Timer
var _visual: CanvasItem
var _sprite: AnimatedSprite2D
var _facing := "down"
var state: State = State.IDLE
var _rng := RandomNumberGenerator.new()
var _home_position := Vector2.ZERO
var _patrol_direction := Vector2.ZERO
var _patrol_time_left := 0.0
var _idle_time_left := 0.0
var _hurt_time_left := 0.0

func _ready() -> void:
    add_to_group("enemies")
    current_health = max_health
    _home_position = global_position
    _rng.randomize()
    _idle_time_left = _rng.randf_range(0.35, 0.9)
    _sprite = get_node_or_null("Visual") as AnimatedSprite2D
    _visual = _sprite
    _setup_animations()
    _attack_timer = Timer.new()
    _attack_timer.one_shot = true
    _attack_timer.wait_time = maxf(attack_cooldown, 0.1)
    add_child(_attack_timer)
    _attack_timer.timeout.connect(func(): _attack_ready = true)
    _death_timer = Timer.new()
    _death_timer.one_shot = true
    _death_timer.wait_time = maxf(death_delay, 1.0)
    add_child(_death_timer)
    _death_timer.timeout.connect(queue_free)
    if _sprite != null:
        _sprite.animation_finished.connect(_on_animation_finished)
    health_changed.emit(current_health, max_health)

func _physics_process(delta: float) -> void:
    if is_dead:
        return
    _find_player()
    var desired_velocity := Vector2.ZERO
    if _hurt_time_left > 0.0:
        _hurt_time_left = maxf(_hurt_time_left - delta, 0.0)
        state = State.HURT
    elif is_instance_valid(_player):
        var offset := _player.global_position - global_position
        var distance := offset.length()
        _update_facing(offset)
        if distance <= detection_range:
            if distance <= attack_range:
                state = State.ATTACK
                _try_attack()
            elif distance > stop_distance:
                state = State.CHASE
                desired_velocity = offset.normalized() * move_speed
            else:
                state = State.ATTACK
                _try_attack()
        else:
            desired_velocity = _get_patrol_velocity(delta)
    else:
        desired_velocity = _get_patrol_velocity(delta)
    if desired_velocity.length_squared() > 0.0:
        _update_facing(desired_velocity)
    _knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, knockback_decay * delta)
    velocity = desired_velocity + _knockback_velocity
    move_and_slide()
    match state:
        State.IDLE:
            _play_animation("idle")
        State.PATROL:
            _play_animation("walk")
        State.CHASE:
            _play_animation("run" if move_speed >= 80.0 else "walk")
        State.ATTACK:
            _play_animation("attack")
        State.HURT:
            _play_animation("hurt")

func _get_patrol_velocity(delta: float) -> Vector2:
    if _idle_time_left > 0.0:
        _idle_time_left = maxf(_idle_time_left - delta, 0.0)
        _patrol_direction = Vector2.ZERO
        state = State.IDLE
        return Vector2.ZERO
    state = State.PATROL
    _patrol_time_left -= delta
    if _patrol_time_left <= 0.0 or _patrol_direction == Vector2.ZERO:
        if _rng.randf() < 0.25:
            _idle_time_left = _rng.randf_range(0.35, 0.9)
            _patrol_direction = Vector2.ZERO
            state = State.IDLE
            return Vector2.ZERO
        var directions: Array[Vector2] = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
        _patrol_direction = directions[_rng.randi_range(0, directions.size() - 1)]
        _patrol_time_left = _rng.randf_range(0.45, 1.1)
    var from_home := global_position - _home_position
    if from_home.length() >= patrol_radius:
        _patrol_direction = -from_home.normalized()
    var motion := _patrol_direction * patrol_speed * delta
    if test_move(global_transform, motion):
        _patrol_direction = Vector2.ZERO
        _patrol_time_left = 0.0
        return Vector2.ZERO
    return _patrol_direction * patrol_speed

func _find_player() -> void:
    if is_instance_valid(_player):
        return
    var candidates := get_tree().get_nodes_in_group("player")
    if not candidates.is_empty():
        _player = candidates[0] as Node2D

func _try_attack() -> void:
    if not _attack_ready or not is_instance_valid(_player):
        return
    _attack_ready = false
    _attack_timer.start()
    _play_animation("attack")
    var combat := _player.find_child("PlayerCombat", true, false)
    if combat == null:
        combat = _player.find_child("Player", true, false)
    if combat != null and combat.has_method("take_damage"):
        combat.call("take_damage", contact_damage, global_position, knockback_strength)
    elif _player.has_method("take_damage"):
        _player.call("take_damage", contact_damage, global_position, knockback_strength)

func take_damage(amount: int, source_position: Vector2 = Vector2.ZERO, knockback: float = 150.0) -> void:
    if is_dead or amount <= 0:
        return
    current_health = maxi(current_health - amount, 0)
    state = State.HURT
    _hurt_time_left = 0.22
    var direction := (global_position - source_position).normalized()
    if direction == Vector2.ZERO:
        direction = Vector2.UP
    _knockback_velocity += direction * knockback
    health_changed.emit(current_health, max_health)
    _flash_visual()
    _play_animation("hurt")
    if current_health <= 0:
        _die()

func _flash_visual() -> void:
    if _visual == null:
        return
    _visual.modulate = Color(1.0, 0.45, 0.45, 1.0)
    var tween := create_tween()
    tween.tween_property(_visual, "modulate", Color.WHITE, 0.15)

func _die() -> void:
    if is_dead:
        return
    is_dead = true
    state = State.DEATH
    velocity = Vector2.ZERO
    set_physics_process(false)
    collision_layer = 0
    collision_mask = 0
    _play_animation("death")
    died.emit(self)
    _death_timer.start()

func _setup_animations() -> void:
    if _sprite == null:
        return
    var slime_number := int(enemy_variant) + 1
    var frames := SpriteFrames.new()
    if frames.has_animation("default"):
        frames.remove_animation("default")
    var animation_specs := {
        "idle": ["Idle", 6, 7.0, true],
        "walk": ["Walk", 8, 9.0, true],
        "run": ["Run", 8, 11.0, true],
        "attack": ["Attack", 0, 12.0, false],
        "hurt": ["Hurt", 5, 10.0, false],
        "death": ["Death", 10, 10.0, false],
    }
    for animation_name in animation_specs:
        var spec: Array = animation_specs[animation_name]
        var texture_path := "res://assets/characters/enemies/Slime%d/With_shadow/Slime%d_%s_with_shadow.png" % [slime_number, slime_number, spec[0]]
        var texture := load(texture_path) as Texture2D
        if texture == null:
            push_error("DungeonEnemy: missing animation texture %s" % texture_path)
            continue
        var columns := int(texture.get_width() / 64)
        if int(spec[1]) > 0:
            columns = int(spec[1])
        for direction_index in range(4):
            var direction: String = ["down", "left", "right", "up"][direction_index]
            var name := "%s_%s" % [animation_name, direction]
            frames.add_animation(name)
            frames.set_animation_speed(name, float(spec[2]))
            frames.set_animation_loop(name, bool(spec[3]))
            for column in range(columns):
                var atlas := AtlasTexture.new()
                atlas.atlas = texture
                atlas.region = Rect2(column * 64, direction_index * 64, 64, 64)
                frames.add_frame(name, atlas)
    _sprite.sprite_frames = frames
    _sprite.play("idle_down")

func _update_facing(direction: Vector2) -> void:
    if absf(direction.x) > absf(direction.y):
        _facing = "right" if direction.x > 0.0 else "left"
    elif direction.length_squared() > 0.0:
        _facing = "down" if direction.y > 0.0 else "up"

func _play_animation(action: String) -> void:
    if _sprite == null or _sprite.sprite_frames == null:
        return
    if action != "death" and _sprite.is_playing() and (_sprite.animation.begins_with("attack_") or _sprite.animation.begins_with("hurt_")):
        return
    var animation_name := "%s_%s" % [action, _facing]
    var one_shot := action == "attack" or action == "hurt" or action == "death"
    if _sprite.sprite_frames.has_animation(animation_name) and (_sprite.animation != animation_name or (one_shot and not _sprite.is_playing())):
        _sprite.play(animation_name)

func _on_animation_finished() -> void:
    if is_dead:
        queue_free()
