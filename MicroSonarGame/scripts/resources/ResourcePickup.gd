## ResourcePickup.gd
## Collectible world object representing a MaterialData deposit inside a room.
## Shows an interaction prompt when the player is nearby and adds the material
## to InventoryManager when collected.
class_name ResourcePickup
extends Area2D

signal collected(material_id: String, quantity: int)

const PIXELATE_SHADER_CODE: String = """
shader_type canvas_item;
varying vec4 v_modulate;
uniform float pixel_grid : hint_range(4.0, 64.0) = 15.0;
void vertex() {
	v_modulate = COLOR;
}
void fragment() {
	vec2 grid_uv = (floor(UV * pixel_grid) + 0.5) / pixel_grid;
	COLOR = texture(TEXTURE, grid_uv) * v_modulate;
}
"""

static var _shared_pixel_mat: ShaderMaterial = null

@export var material_id: String = ""
@export var quantity: int = 1

@onready var sprite: Sprite2D = $Sprite2D
@onready var prompt_label: Label = $PromptLabel

var _material: MaterialData = null
var _is_collected: bool = false
var _shadow_y: float = 2.0

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if sprite != null:
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		# Softly mute overly saturated pickup sprites so they fit the dark stone palette.
		sprite.modulate = Color(0.86, 0.88, 0.84, 1.0)
		if _shared_pixel_mat == null:
			var shader := Shader.new()
			shader.code = PIXELATE_SHADER_CODE
			_shared_pixel_mat = ShaderMaterial.new()
			_shared_pixel_mat.shader = shader
			_shared_pixel_mat.set_shader_parameter("pixel_grid", 15.0)
		sprite.material = _shared_pixel_mat
	if prompt_label != null:
		prompt_label.visible = false
		_style_prompt_label()
	_apply_material_visuals()
	queue_redraw()

func _draw() -> void:
	# Tight grounded contact shadow overlapping the exact opaque bottom of the pickup sprite.
	var pts := PackedVector2Array()
	for i in range(14):
		var a: float = TAU * float(i) / 14.0
		pts.append(Vector2(cos(a) * 4.6, sin(a) * 1.5 + _shadow_y))
	draw_colored_polygon(pts, Color(0.01, 0.01, 0.03, 0.38))

func setup(mat: MaterialData, qty: int) -> void:
	_material = mat
	material_id = mat.id
	quantity = qty
	if is_node_ready():
		_apply_material_visuals()

func _apply_material_visuals() -> void:
	if _material == null and not material_id.is_empty():
		_material = MaterialDatabase.get_by_id(material_id)
	if _material != null:
		var tex: Texture2D = _material.get_icon()
		if tex != null and sprite != null:
			sprite.texture = tex
			var img: Image = tex.get_image()
			if img != null and not img.is_empty():
				var used: Rect2i = img.get_used_rect()
				if used.size.y > 0:
					var h: float = float(img.get_height())
					var bottom_px: float = float(used.end.y)
					_shadow_y = sprite.position.y + (bottom_px - h * 0.5) * sprite.scale.y - 0.8
				else:
					_shadow_y = 2.0
			else:
				_shadow_y = 2.0
		if prompt_label != null:
			prompt_label.text = "[E] %s x%d" % [_material.display_name, quantity]
			_center_prompt_label()
	queue_redraw()

func _style_prompt_label() -> void:
	var font: Font = RPGTheme.get_font()
	if font != null:
		prompt_label.add_theme_font_override("font", font)
	var sb := RPGTheme.create_dark_panel_style(RPGTheme.COLOR_GOLD, 12.0, 5.0)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	prompt_label.add_theme_stylebox_override("normal", sb)
	prompt_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
	prompt_label.add_theme_constant_override("outline_size", 0)
	prompt_label.add_theme_font_size_override("font_size", 24)
	prompt_label.scale = Vector2(1.0 / 3.0, 1.0 / 3.0)
	prompt_label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	prompt_label.material = unshaded
	_center_prompt_label()

func _center_prompt_label() -> void:
	if prompt_label == null:
		return
	prompt_label.reset_size()
	var sz: Vector2 = prompt_label.get_combined_minimum_size()
	prompt_label.size = sz
	prompt_label.position = Vector2(-sz.x * 0.5 * prompt_label.scale.x, -16.0 - sz.y * prompt_label.scale.y)

func collect() -> bool:
	if _is_collected or is_queued_for_deletion() or material_id.is_empty() or quantity <= 0:
		return false

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv == null:
		push_warning("[ResourcePickup] InventoryManager is unavailable; pickup remains in the world")
		return false
	_is_collected = true
	inv.add_item(material_id, quantity)

	collected.emit(material_id, quantity)
	queue_free()
	return true

func _on_body_entered(body: Node2D) -> void:
	if _is_collected:
		return
	if body.has_method("register_nearby_pickup"):
		body.register_nearby_pickup(self)
		if prompt_label != null:
			prompt_label.visible = true

func _on_body_exited(body: Node2D) -> void:
	if body.has_method("unregister_nearby_pickup"):
		body.unregister_nearby_pickup(self)
	if prompt_label != null:
		prompt_label.visible = false
