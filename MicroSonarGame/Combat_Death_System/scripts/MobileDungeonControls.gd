extends Control
class_name MobileDungeonControls

signal attack_pressed

@export var attack_button_path: NodePath = NodePath("AttackButton")

func _ready() -> void:
    var attack_button := get_node_or_null(attack_button_path) as BaseButton
    if attack_button != null:
        attack_button.pressed.connect(_on_attack_pressed)
    else:
        push_warning("MobileDungeonControls: assign AttackButton or update attack_button_path.")

func _on_attack_pressed() -> void:
    attack_pressed.emit()

func bind_player_combat(player_combat: Node) -> void:
    if not attack_pressed.is_connected(_forward_attack.bind(player_combat)):
        attack_pressed.connect(_forward_attack.bind(player_combat))

func _forward_attack(player_combat: Node) -> void:
    if is_instance_valid(player_combat) and player_combat.has_method("request_attack"):
        player_combat.call("request_attack")
