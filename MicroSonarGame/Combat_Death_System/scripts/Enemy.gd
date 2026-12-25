extends CharacterBody2D
class_name DungeonEnemy

signal health_changed(current_health: int, maximum_health: int)
signal died(enemy: Node)

enum Variant { SLIME1, SLIME2, SLIME3 }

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

var current_health: int
var is_dead := false
var _player: Node2D
var _attack_ready := true
var _knockback_velocity := Vector2.ZERO
var _attack_timer: Timer
var _death_timer: Timer
var _visual: CanvasItem

func _ready() -> void:
    add_to_group("enemies")
    current_health = max_health
    _visual = get_node_or_null("Visual") as CanvasItem
    if _visual == null:
        _visual = find_child("Polygon2D", true, false) as CanvasItem
    _attack_timer = Timer.new()
    _attack_timer.one_shot = true
    _attack_timer.wait_time = maxf(attack_cooldown, 0.1)
    add_child(_attack_timer)
    _attack_timer.timeout.connect(func(): _attack_ready = true)
    _death_timer = Timer.new()
    _death_timer.one_shot = true
    _death_timer.wait_time = maxf(death_delay, 0.05)
    add_child(_death_timer)
    _death_timer.timeout.connect(queue_free)
    health_changed.emit(current_health, max_health)

func _physics_process(delta: float) -> void:
    if is_dead:
        return
    _find_player()
    var desired_velocity := Vector2.ZERO
    if is_instance_valid(_player):
        var offset := _player.global_position - global_position
        var distance := offset.length()
        if distance <= detection_range:
            if distance > stop_distance:
                desired_velocity = offset.normalized() * move_speed
            if distance <= attack_range:
                _try_attack()
    _knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, knockback_decay * delta)
    velocity = desired_velocity + _knockback_velocity
    move_and_slide()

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
    var combat := _player.find_child("PlayerCombat", true, false)
    if combat == null:
        combat = _player.find_child("Player", true, false)
    if combat != null and combat.has_method("take_damage"):
        combat.take_damage(contact_damage, global_position, knockback_strength)
    elif _player.has_method("take_damage"):
        _player.take_damage(contact_damage, global_position, knockback_strength)

func take_damage(amount: int, source_position: Vector2 = Vector2.ZERO, knockback: float = 150.0) -> void:
    if is_dead or amount <= 0:
        return
    current_health = maxi(current_health - amount, 0)
    var direction := (global_position - source_position).normalized()
    if direction == Vector2.ZERO:
        direction = Vector2.UP
    _knockback_velocity += direction * knockback
    health_changed.emit(current_health, max_health)
    _flash_visual()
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
    velocity = Vector2.ZERO
    set_physics_process(false)
    collision_layer = 0
    collision_mask = 0
    died.emit(self)
    _death_timer.start()
