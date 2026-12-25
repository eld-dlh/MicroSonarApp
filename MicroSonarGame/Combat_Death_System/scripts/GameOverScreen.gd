extends Control
class_name CombatGameOverScreen

signal retry_requested

@export var retry_button_path: NodePath = NodePath("Panel/RetryButton")
@export var title_path: NodePath = NodePath("Panel/Title")

func _ready() -> void:
    visible = false
    var retry := get_node_or_null(retry_button_path) as Button
    if retry != null:
        retry.pressed.connect(_on_retry_pressed)

func show_game_over() -> void:
    visible = true
    process_mode = Node.PROCESS_MODE_ALWAYS
    get_tree().paused = true

func hide_game_over() -> void:
    visible = false
    get_tree().paused = false

func _on_retry_pressed() -> void:
    retry_requested.emit()
