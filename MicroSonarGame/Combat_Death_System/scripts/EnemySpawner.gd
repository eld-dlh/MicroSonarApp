extends Node2D
class_name DungeonEnemySpawner

signal enemy_spawned(enemy: Node)
signal spawn_limit_reached

@export var enemy_scenes: Array[PackedScene] = []
@export var spawn_points_path: NodePath
@export var player_group: StringName = &"player"
@export var spawn_interval: float = 4.0
@export var max_alive_enemies: int = 5
@export var spawn_radius_min: float = 150.0
@export var spawn_radius_max: float = 260.0
@export var spawn_on_start: bool = true
@export var randomize_variant: bool = true

var spawning_enabled := true
var _spawn_timer: Timer
var _rng := RandomNumberGenerator.new()
var _spawn_positions: Array[Vector2] = []

func _ready() -> void:
    _rng.randomize()
    _spawn_timer = Timer.new()
    _spawn_timer.one_shot = false
    _spawn_timer.wait_time = maxf(spawn_interval, 0.25)
    add_child(_spawn_timer)
    _spawn_timer.timeout.connect(spawn_enemy)
    if spawn_on_start:
        spawn_enemy()
    _spawn_timer.start()

func get_alive_count() -> int:
    var count := 0
    for enemy in get_tree().get_nodes_in_group("enemies"):
        if is_instance_valid(enemy) and not enemy.get("is_dead"):
            count += 1
    return count

func spawn_enemy() -> void:
    if not spawning_enabled or enemy_scenes.is_empty():
        return
    if get_alive_count() >= max_alive_enemies:
        spawn_limit_reached.emit()
        return
    var scene := enemy_scenes[_rng.randi_range(0, enemy_scenes.size() - 1)]
    if scene == null:
        push_warning("EnemySpawner: an enemy scene slot is empty.")
        return
    var enemy := scene.instantiate() as Node2D
    if enemy == null:
        push_warning("EnemySpawner: enemy scene root must inherit Node2D.")
        return
    var spawn_position := _choose_spawn_position()
    if spawn_position == Vector2(INF, INF):
        return
    get_parent().add_child(enemy)
    enemy.global_position = spawn_position
    enemy_spawned.emit(enemy)

func set_spawn_positions(positions: Array[Vector2]) -> void:
    _spawn_positions = positions.duplicate()

func _choose_spawn_position() -> Vector2:
    var players := get_tree().get_nodes_in_group(player_group)
    if players.is_empty() or _spawn_positions.is_empty():
        return Vector2(INF, INF)
    var player := players[0] as Node2D
    var valid_positions: Array[Vector2] = []
    for position in _spawn_positions:
        var distance := position.distance_to(player.global_position)
        if distance >= spawn_radius_min and distance <= spawn_radius_max:
            valid_positions.append(position)
    if valid_positions.is_empty():
        return Vector2(INF, INF)
    return valid_positions[_rng.randi_range(0, valid_positions.size() - 1)]

func stop_spawning() -> void:
    spawning_enabled = false
    if is_instance_valid(_spawn_timer):
        _spawn_timer.stop()

func start_spawning() -> void:
    spawning_enabled = true
    if is_instance_valid(_spawn_timer):
        _spawn_timer.start()

func clear_enemies() -> void:
    for enemy in get_tree().get_nodes_in_group("enemies"):
        if is_instance_valid(enemy):
            enemy.queue_free()
