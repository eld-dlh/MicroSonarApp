extends Node
class_name PlayerCombat

## Attach as a CHILD of the existing player CharacterBody2D.
## Keeps the original movement/controller script intact.

signal health_changed(current_health: int, maximum_health: int)
signal damaged(amount: int, source: Node)
signal died

@export var player_body_path: NodePath = NodePath("..")
@export var attack_area_path: NodePath = NodePath("AttackArea")
@export var max_health: int = 100
@export var attack_damage: int = 25
@export var attack_cooldown: float = 0.45
@export var attack_active_time: float = 0.16
@export var attack_offset: float = 24.0
@export var attack_knockback: float = 190.0
@export var hit_knockback_multiplier: float = 1.0
@export var invulnerability_duration: float = 0.65

var current_health: int
var is_dead := false
var is_attacking := false
var is_invulnerable := false
var is_hurt := false
var facing_direction := Vector2.DOWN
var _attack_ready := true
var _hit_targets: Dictionary = {}
var _body: CharacterBody2D
var _attack_area: Area2D
var _attack_timer: Timer
var _cooldown_timer: Timer
var _invulnerability_timer: Timer
var _hurt_timer: Timer

func _ready() -> void:
    current_health = max_health
    _body = get_node_or_null(player_body_path) as CharacterBody2D
    _attack_area = get_node_or_null(attack_area_path) as Area2D
    if _body == null:
        push_error("PlayerCombat: player_body_path must point to the existing CharacterBody2D.")
        set_process(false)
        return
    if _attack_area == null:
        push_error("PlayerCombat: missing AttackArea. Add an Area2D child with a CollisionShape2D.")
        set_process(false)
        return

    _body.add_to_group("player")
    _attack_area.monitoring = false
    _attack_area.body_entered.connect(_on_attack_body_entered)
    _attack_timer = _make_timer("AttackTimer", attack_active_time, false, _finish_attack)
    _cooldown_timer = _make_timer("CooldownTimer", attack_cooldown, false, _finish_cooldown)
    _invulnerability_timer = _make_timer("InvulnerabilityTimer", invulnerability_duration, false, _finish_invulnerability)
    _hurt_timer = _make_timer("HurtTimer", 0.22, false, _finish_hurt)
    health_changed.emit(current_health, max_health)

func _process(_delta: float) -> void:
    if is_dead or _body == null:
        return
    # The existing movement controller should call set_facing_direction(move_vector)
    # so this component does not assume or rename the project's movement input actions.
    if InputMap.has_action("attack") and Input.is_action_just_pressed("attack"):
        request_attack()

func _make_timer(timer_name: String, wait_time: float, one_shot: bool, callback: Callable) -> Timer:
    var timer := Timer.new()
    timer.name = timer_name
    timer.wait_time = maxf(wait_time, 0.01)
    timer.one_shot = true if not one_shot else one_shot
    add_child(timer)
    timer.timeout.connect(callback)
    return timer

func set_facing_direction(direction: Vector2) -> void:
    if direction.length() > 0.1:
        facing_direction = direction.normalized()

func request_attack() -> void:
    if is_dead or not _attack_ready or is_attacking or _attack_area == null:
        return
    is_attacking = true
    is_hurt = false
    _attack_ready = false
    _hit_targets.clear()
    _attack_area.position = facing_direction * attack_offset
    _attack_area.monitoring = true
    _play_parent_animation("attack")
    _attack_timer.start()
    _cooldown_timer.start()

func _on_attack_body_entered(target: Node2D) -> void:
    if not is_attacking or target == _body or _hit_targets.has(target.get_instance_id()):
        return
    if target.is_in_group("enemies") and target.has_method("take_damage"):
        _hit_targets[target.get_instance_id()] = true
        target.call("take_damage", attack_damage, _body.global_position, attack_knockback)

func _finish_attack() -> void:
    is_attacking = false
    if is_instance_valid(_attack_area):
        _attack_area.monitoring = false

func _finish_cooldown() -> void:
    _attack_ready = true

func take_damage(amount: int, source_position: Vector2 = Vector2.ZERO, knockback_strength: float = 150.0) -> void:
    if is_dead or is_invulnerable or amount <= 0:
        return
    current_health = maxi(current_health - amount, 0)
    damaged.emit(amount, get_tree().get_first_node_in_group("enemies"))
    health_changed.emit(current_health, max_health)
    if _body != null and knockback_strength > 0.0:
        var direction := (_body.global_position - source_position).normalized()
        if direction == Vector2.ZERO:
            direction = Vector2.UP
        var impulse := direction * knockback_strength * hit_knockback_multiplier
        if _body.has_method("apply_combat_knockback"):
            _body.call("apply_combat_knockback", impulse)
        else:
            _body.velocity += impulse
    if current_health <= 0:
        _die()
        return
    is_invulnerable = true
    is_hurt = true
    _invulnerability_timer.start()
    _hurt_timer.start()
    _play_parent_animation("hurt")

func _finish_invulnerability() -> void:
    is_invulnerable = false

func _finish_hurt() -> void:
    is_hurt = false

func _die() -> void:
    if is_dead:
        return
    is_dead = true
    is_attacking = false
    _attack_ready = false
    if is_instance_valid(_attack_area):
        _attack_area.monitoring = false
    if _body != null:
        _body.velocity = Vector2.ZERO
        _body.set_physics_process(false)
    _play_parent_animation("death")
    died.emit()

func heal(amount: int) -> void:
    if is_dead or amount <= 0:
        return
    current_health = mini(current_health + amount, max_health)
    health_changed.emit(current_health, max_health)

func reset_combat() -> void:
    is_dead = false
    is_attacking = false
    is_invulnerable = false
    is_hurt = false
    _attack_ready = true
    current_health = max_health
    if _body != null:
        _body.set_physics_process(true)
    if is_instance_valid(_attack_area):
        _attack_area.monitoring = false
    health_changed.emit(current_health, max_health)

func _play_parent_animation(animation_name: String) -> void:
    if _body == null:
        return
    if _body.has_method("play_combat_animation"):
        _body.call("play_combat_animation", animation_name)
        return
    var animator := _body.find_child("AnimationPlayer", true, false) as AnimationPlayer
    if animator != null and animator.has_animation(animation_name):
        animator.play(animation_name)
