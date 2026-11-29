extends MarginContainer

const MIN_HORIZONTAL_MARGIN := 28
const MIN_VERTICAL_MARGIN := 24

func _ready() -> void:
	get_viewport().size_changed.connect(_apply_safe_area)
	call_deferred("_apply_safe_area")

func _exit_tree() -> void:
	var viewport := get_viewport()
	if viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.disconnect(_apply_safe_area)

func _apply_safe_area() -> void:
	if OS.get_name() != "Android":
		return
	var display_size := DisplayServer.screen_get_size()
	if display_size.x <= 0 or display_size.y <= 0:
		return

	var safe_rect := DisplayServer.get_display_safe_area()
	var scale := get_viewport_rect().size / Vector2(display_size)
	var left_inset := roundi(float(safe_rect.position.x) * scale.x)
	var top_inset := roundi(float(safe_rect.position.y) * scale.y)
	var right_inset := roundi(float(display_size.x - safe_rect.end.x) * scale.x)
	var bottom_inset := roundi(float(display_size.y - safe_rect.end.y) * scale.y)
	add_theme_constant_override("margin_left", maxi(MIN_HORIZONTAL_MARGIN, left_inset))
	add_theme_constant_override("margin_top", maxi(MIN_VERTICAL_MARGIN, top_inset))
	add_theme_constant_override("margin_right", maxi(MIN_HORIZONTAL_MARGIN, right_inset))
	add_theme_constant_override("margin_bottom", maxi(MIN_VERTICAL_MARGIN, bottom_inset))
