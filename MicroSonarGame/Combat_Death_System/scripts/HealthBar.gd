extends ProgressBar
class_name CombatHealthBar

@export var show_percentage := false

func _ready() -> void:
    min_value = 0
    show_percentage = show_percentage

func set_health(current_health: int, maximum_health: int) -> void:
    max_value = maxi(maximum_health, 1)
    value = clampi(current_health, 0, maximum_health)
    modulate = Color(1.0, 0.35, 0.3) if float(value) / max_value <= 0.3 else Color.WHITE
    if show_percentage:
        var percent := int(round((float(value) / max_value) * 100.0))
        var label := get_node_or_null("HealthLabel") as Label
        if label != null:
            label.text = "%d%%" % percent
