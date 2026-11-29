## CraftingPanelUI.gd
## Displays configurable recipes from CraftingManager, showing required materials,
## available quantities, and enabling Craft only when all ingredients are available.
extends PanelContainer

@onready var recipe_list: VBoxContainer = $Margin/VBox/Scroll/RecipeList
@onready var status_label: Label = $Margin/VBox/StatusLabel
@onready var close_btn: Button = $Margin/VBox/HeaderRow/CloseButton

func _ready() -> void:
	close_btn.pressed.connect(func(): visible = false)

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null:
		inv.inventory_changed.connect(refresh)

	var cm: Node = get_node_or_null("/root/CraftingManager")
	if cm != null:
		cm.craft_succeeded.connect(_on_craft_succeeded)
		cm.craft_failed.connect(_on_craft_failed)

	refresh()

func toggle() -> void:
	visible = not visible
	if visible:
		status_label.text = ""
		refresh()

func refresh() -> void:
	if recipe_list == null:
		return
	for child in recipe_list.get_children():
		recipe_list.remove_child(child)
		child.queue_free()

	var cm: Node = get_node_or_null("/root/CraftingManager")
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if cm == null or inv == null:
		return

	var recipes: Array[RecipeData] = cm.get_recipes()
	for recipe in recipes:
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 4)

		var owned_crafted: int = inv.get_crafted_quantity(recipe.object_id)
		var title := Label.new()
		title.text = "%s (Owned: %d)" % [recipe.display_name, owned_crafted]
		title.add_theme_font_size_override("font_size", 18)
		card.add_child(title)

		var desc := Label.new()
		desc.text = recipe.description
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 13)
		card.add_child(desc)

		for mat_id in recipe.ingredients:
			var req: int = int(recipe.ingredients[mat_id])
			var avail: int = inv.get_quantity(mat_id)
			var mat: MaterialData = MaterialDatabase.get_by_id(mat_id)
			var mat_name: String = mat.display_name if mat != null else mat_id
			var line := Label.new()
			line.text = "  - %s: %d / %d" % [mat_name, avail, req]
			line.add_theme_font_size_override("font_size", 14)
			line.modulate = Color(0.65, 1.0, 0.65) if avail >= req else Color(1.0, 0.55, 0.55)
			card.add_child(line)

		var craft_btn := Button.new()
		var craftable: bool = cm.can_craft(recipe.object_id)
		craft_btn.text = "Craft %s" % recipe.display_name if craftable else "Missing Materials"
		craft_btn.disabled = not craftable
		craft_btn.pressed.connect(cm.craft.bind(recipe.object_id))
		card.add_child(craft_btn)

		var sep := HSeparator.new()
		card.add_child(sep)
		recipe_list.add_child(card)

func _on_craft_succeeded(object_id: String, _result_item: String) -> void:
	var recipe: RecipeData = RecipeDatabase.get_by_id(object_id)
	var label: String = recipe.display_name if recipe != null else object_id
	status_label.text = "Crafted: %s!" % label
	refresh()

func _on_craft_failed(object_id: String, reason: String) -> void:
	status_label.text = "Cannot craft %s: %s" % [object_id, reason]
	refresh()
