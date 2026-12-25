extends CanvasLayer
class_name CombatHUD

@export var player_combat_path: NodePath
@export var health_bar_path: NodePath = NodePath("Root/HealthBar")
@export var game_over_path: NodePath = NodePath("Root/GameOverScreen")
@export var spawner_path: NodePath

var _player_combat: Node
var _health_bar: ProgressBar
var _game_over: Control
var _spawner: Node

func _ready() -> void:
    _health_bar = get_node_or_null(health_bar_path) as ProgressBar
    _game_over = get_node_or_null(game_over_path) as Control
    _player_combat = get_node_or_null(player_combat_path) if not player_combat_path.is_empty() else null
    _spawner = get_node_or_null(spawner_path) if not spawner_path.is_empty() else null
    if _player_combat != null:
        _connect_combat()
    if _game_over != null and _game_over.has_signal("retry_requested"):
        if not _game_over.is_connected("retry_requested", _on_retry_requested):
            _game_over.connect("retry_requested", _on_retry_requested)

func bind_combat(player_combat: Node, spawner: Node) -> void:
    _player_combat = player_combat
    _spawner = spawner
    _connect_combat()

func _connect_combat() -> void:
    if _player_combat != null:
        if _player_combat.has_signal("health_changed"):
            if not _player_combat.is_connected("health_changed", _on_health_changed):
                _player_combat.connect("health_changed", _on_health_changed)
        if _player_combat.has_signal("died"):
            if not _player_combat.is_connected("died", _on_player_died):
                _player_combat.connect("died", _on_player_died)
        _on_health_changed(int(_player_combat.get("current_health")), int(_player_combat.get("max_health")))

func _on_health_changed(current: int, maximum: int) -> void:
    if _health_bar != null and _health_bar.has_method("set_health"):
        _health_bar.call("set_health", current, maximum)
    elif _health_bar != null:
        _health_bar.max_value = maximum
        _health_bar.value = current

func _on_player_died() -> void:
    if _spawner != null and _spawner.has_method("stop_spawning"):
        _spawner.call("stop_spawning")
    if _game_over != null and _game_over.has_method("show_game_over"):
        _game_over.call("show_game_over")

func _on_retry_requested() -> void:
    if _spawner != null and _spawner.has_method("clear_enemies"):
        _spawner.call("clear_enemies")
    get_tree().paused = false
    get_tree().reload_current_scene()
