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
    get_parent().add_child(enemy)
    enemy.global_position = _choose_spawn_position()
    enemy_spawned.emit(enemy)

func _choose_spawn_position() -> Vector2:
    var points := get_node_or_null(spawn_points_path) as Node2D if not spawn_points_path.is_empty() else null
    if points != null and points.get_child_count() > 0:
        var marker := points.get_child(_rng.randi_range(0, points.get_child_count() - 1)) as Node2D
        if marker != null:
            return marker.global_position
    var players := get_tree().get_nodes_in_group(player_group)
    if not players.is_empty():
        var player := players[0] as Node2D
        var angle := _rng.randf_range(0.0, TAU)
        var radius := _rng.randf_range(spawn_radius_min, maxf(spawn_radius_min, spawn_radius_max))
        return player.global_position + Vector2.RIGHT.rotated(angle) * radius
    return global_position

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
