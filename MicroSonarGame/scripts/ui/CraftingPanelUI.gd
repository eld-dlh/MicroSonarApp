## CraftingPanelUI.gd
## Displays configurable recipes from CraftingManager with pixel-art RPG styling,
## material icons, required vs available quantities, and Craft buttons.
extends PanelContainer

@onready var header_icon: TextureRect = get_node_or_null("Margin/VBox/HeaderRow/HeaderIcon")
@onready var title_label: Label = $Margin/VBox/HeaderRow/TitleLabel
@onready var recipe_list: VBoxContainer = $Margin/VBox/Scroll/RecipeList
@onready var status_label: Label = $Margin/VBox/StatusLabel
@onready var close_btn: Button = $Margin/VBox/HeaderRow/CloseButton

func _ready() -> void:
	RPGTheme.apply_to(self)
	add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(20.0, 18.0))
	if header_icon != null:
		header_icon.texture = RPGTheme.get_craft_anvil_icon()
		header_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if title_label != null:
		title_label.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		title_label.add_theme_constant_override("outline_size", 0)
	if status_label != null:
		status_label.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
		status_label.add_theme_constant_override("outline_size", 0)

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
		var slot_panel := PanelContainer.new()
		slot_panel.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(true, 12.0))

		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 6)

		var owned_crafted: int = inv.get_crafted_quantity(recipe.object_id)
		var title := Label.new()
		title.text = "%s (Owned: %d)" % [recipe.display_name, owned_crafted]
		title.add_theme_font_size_override("font_size", 22)
		title.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		title.add_theme_constant_override("outline_size", 0)
		card.add_child(title)

		var desc := Label.new()
		desc.text = recipe.description
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 16)
		desc.add_theme_color_override("font_color", RPGTheme.COLOR_INK_MUTED)
		desc.add_theme_constant_override("outline_size", 0)
		card.add_child(desc)

		for mat_id in recipe.ingredients:
			var req: int = int(recipe.ingredients[mat_id])
			var avail: int = inv.get_quantity(mat_id)
			var mat: MaterialData = MaterialDatabase.get_by_id(mat_id)
			var mat_name: String = mat.display_name if mat != null else mat_id

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			if mat != null and mat.get_icon() != null:
				var icon_rect := TextureRect.new()
				icon_rect.texture = mat.get_icon()
				icon_rect.custom_minimum_size = Vector2(24, 24)
				icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				row.add_child(icon_rect)

			var line := Label.new()
			line.text = "%s: %d / %d" % [mat_name, avail, req]
			line.add_theme_font_size_override("font_size", 18)
			line.add_theme_color_override("font_color", Color(0.14, 0.42, 0.18) if avail >= req else Color(0.62, 0.16, 0.14))
			line.add_theme_constant_override("outline_size", 0)
			row.add_child(line)
			card.add_child(row)

		var craft_btn := Button.new()
		var craftable: bool = cm.can_craft(recipe.object_id)
		craft_btn.text = "Craft %s" % recipe.display_name if craftable else "Missing Materials"
		craft_btn.disabled = not craftable
		craft_btn.custom_minimum_size = Vector2(0, 54)
		craft_btn.add_theme_font_size_override("font_size", 20)
		craft_btn.pressed.connect(cm.craft.bind(recipe.object_id))
		card.add_child(craft_btn)

		slot_panel.add_child(card)
		recipe_list.add_child(slot_panel)

func _on_craft_succeeded(object_id: String, _result_item: String) -> void:
	var recipe: RecipeData = RecipeDatabase.get_by_id(object_id)
	var label: String = recipe.display_name if recipe != null else object_id
	status_label.text = "Crafted: %s!" % label
	status_label.add_theme_color_override("font_color", Color(0.14, 0.42, 0.18))
	refresh()

func _on_craft_failed(object_id: String, reason: String) -> void:
	status_label.text = "Cannot craft %s: %s" % [object_id, reason]
	status_label.add_theme_color_override("font_color", Color(0.62, 0.16, 0.14))
	refresh()
