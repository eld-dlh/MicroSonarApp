extends Control
class_name MobileDungeonControls

signal attack_pressed
signal dash_pressed

@export var attack_button_path: NodePath = NodePath("AttackButton")
@export var dash_button_path: NodePath = NodePath("DashButton")

var _bound_player: Node

func _ready() -> void:
    var attack_button := get_node_or_null(attack_button_path) as BaseButton
    if attack_button != null:
        attack_button.pressed.connect(_on_attack_pressed)
    else:
        push_warning("MobileDungeonControls: assign AttackButton or update attack_button_path.")
    var dash_button := get_node_or_null(dash_button_path) as BaseButton
    if dash_button != null:
        dash_button.pressed.connect(_on_dash_pressed)

func _on_attack_pressed() -> void:
    attack_pressed.emit()

func _on_dash_pressed() -> void:
    dash_pressed.emit()

func bind_player(player: Node) -> void:
    if _bound_player == player:
        return
    _bound_player = player
    var player_combat := player.get_node_or_null("PlayerCombat")
    if player_combat != null and not attack_pressed.is_connected(_forward_attack.bind(player_combat)):
        attack_pressed.connect(_forward_attack.bind(player_combat))
    if player.has_method("request_dash") and not dash_pressed.is_connected(_forward_dash.bind(player)):
        dash_pressed.connect(_forward_dash.bind(player))

func _forward_attack(player_combat: Node) -> void:
    if is_instance_valid(player_combat) and player_combat.has_method("request_attack"):
        player_combat.call("request_attack")

func _forward_dash(player: Node) -> void:
    if is_instance_valid(player) and player.has_method("request_dash"):
        player.call("request_dash")
