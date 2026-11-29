## ResourcePickup.gd
## Collectible world object representing a MaterialData deposit inside a room.
## Shows an interaction prompt when the player is nearby and adds the material
## to InventoryManager when collected.
class_name ResourcePickup
extends Area2D

signal collected(material_id: String, quantity: int)

@export var material_id: String = ""
@export var quantity: int = 1

@onready var sprite: Sprite2D = $Sprite2D
@onready var prompt_label: Label = $PromptLabel

var _material: MaterialData = null
var _is_collected: bool = false

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if prompt_label != null:
		prompt_label.visible = false
	_apply_material_visuals()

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
		if prompt_label != null:
			prompt_label.text = "[E] / Collect: %s x%d" % [_material.display_name, quantity]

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
