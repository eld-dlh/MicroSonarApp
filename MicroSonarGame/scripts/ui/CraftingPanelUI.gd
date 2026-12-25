## CraftingPanelUI.gd
## 3-column CraftPix pixel-art crafting bench backed by assets/ui/Craft.png.
## Left: station tabs & 3x5 material pouch | Center: 3x3 bench, CREATE, station icon, output slot | Right: recipe book.
extends PanelContainer

const POUCH_SLOT_COUNT: int = 15
const BENCH_SLOT_COUNT: int = 9

const STATION_RECIPES: Dictionary = {
	"mortar": ["echo_beacon", "harmonic_core"],
	"spool": ["insulated_charm", "resonance_prism"],
}

@onready var craft_frame: TextureRect = $Layout/CraftFrame
@onready var title_label: Label = $Layout/TitleLabel
@onready var close_btn: Button = $Layout/CloseButton
@onready var tab_forge_btn: Button = $Layout/TabForgeButton
@onready var tab_alchemy_btn: Button = $Layout/TabAlchemyButton
@onready var tab_binding_btn: Button = $Layout/TabBindingButton
@onready var pouch_heading: Label = $Layout/PouchHeading
@onready var material_grid: GridContainer = $Layout/MaterialGrid
@onready var selected_recipe_label: Label = $Layout/SelectedRecipeLabel
@onready var crafting_grid: GridContainer = $Layout/CraftingGrid
@onready var create_btn: Button = $Layout/CreateButton
@onready var status_label: Label = $Layout/StatusLabel
@onready var station_icon: TextureRect = $Layout/StationIcon
@onready var output_slot: PanelContainer = $Layout/OutputSlot
@onready var output_icon: TextureRect = $Layout/OutputSlot/OutputIcon
@onready var output_count: Label = $Layout/OutputSlot/OutputCount
@onready var recipes_heading: Label = $Margin/VBox/RecipesHeading
@onready var recipe_list: VBoxContainer = $Margin/VBox/Scroll/RecipeList

var _active_station: String = "anvil"
var _selected_recipe_id: String = ""

func _ready() -> void:
	RPGTheme.apply_to(self)
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	_style_overlay_button(close_btn)
	_style_overlay_button(tab_forge_btn)
	_style_overlay_button(tab_alchemy_btn)
	_style_overlay_button(tab_binding_btn)
	RPGTheme.apply_craft_action_button_style(create_btn)

	if output_slot != null:
		output_slot.add_theme_stylebox_override("panel", RPGTheme.create_craft_wood_slot_style(true, 10.0))
	if output_count != null:
		output_count.add_theme_color_override("font_color", RPGTheme.COLOR_GOLD)
		output_count.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.04, 0.95))
		output_count.add_theme_constant_override("outline_size", 3)

	if title_label != null:
		title_label.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		title_label.add_theme_constant_override("outline_size", 0)
	for dark_lbl in [pouch_heading, recipes_heading]:
		if dark_lbl != null:
			dark_lbl.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
			dark_lbl.add_theme_constant_override("outline_size", 0)
	if selected_recipe_label != null:
		selected_recipe_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
		selected_recipe_label.add_theme_color_override("font_outline_color", Color(0.10, 0.06, 0.05, 0.9))
		selected_recipe_label.add_theme_constant_override("outline_size", 2)
	if status_label != null:
		status_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
		status_label.add_theme_constant_override("outline_size", 1)

	close_btn.pressed.connect(func(): visible = false)
	tab_forge_btn.pressed.connect(func(): _set_station("anvil"))
	tab_alchemy_btn.pressed.connect(func(): _set_station("mortar"))
	tab_binding_btn.pressed.connect(func(): _set_station("spool"))
	create_btn.pressed.connect(_on_create_pressed)

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and not inv.inventory_changed.is_connected(refresh):
		inv.inventory_changed.connect(refresh)

	var cm: Node = get_node_or_null("/root/CraftingManager")
	if cm != null:
		if not cm.craft_succeeded.is_connected(_on_craft_succeeded):
			cm.craft_succeeded.connect(_on_craft_succeeded)
		if not cm.craft_failed.is_connected(_on_craft_failed):
			cm.craft_failed.connect(_on_craft_failed)

	_set_station("anvil")

func _exit_tree() -> void:
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and inv.inventory_changed.is_connected(refresh):
		inv.inventory_changed.disconnect(refresh)

	var cm: Node = get_node_or_null("/root/CraftingManager")
	if cm != null:
		if cm.craft_succeeded.is_connected(_on_craft_succeeded):
			cm.craft_succeeded.disconnect(_on_craft_succeeded)
		if cm.craft_failed.is_connected(_on_craft_failed):
			cm.craft_failed.disconnect(_on_craft_failed)

func toggle() -> void:
	visible = not visible
	if visible:
		status_label.text = ""
		refresh()

func _style_overlay_button(btn: Button) -> void:
	if btn == null:
		return
	var empty := StyleBoxEmpty.new()
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1.0, 0.92, 0.62, 0.16)
	hover.border_width_left = 2
	hover.border_width_top = 2
	hover.border_width_right = 2
	hover.border_width_bottom = 2
	hover.border_color = Color(1.0, 0.88, 0.45, 0.55)
	hover.corner_radius_top_left = 3
	hover.corner_radius_top_right = 3
	hover.corner_radius_bottom_left = 3
	hover.corner_radius_bottom_right = 3
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(0.10, 0.06, 0.04, 0.20)
	pressed.corner_radius_top_left = 3
	pressed.corner_radius_top_right = 3
	pressed.corner_radius_bottom_left = 3
	pressed.corner_radius_bottom_right = 3
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", empty)

func _set_station(station: String) -> void:
	if station != "mortar" and station != "spool":
		station = "anvil"
	_active_station = station
	if craft_frame != null:
		craft_frame.texture = RPGTheme.get_craft_frame(_active_station)
	if station_icon != null:
		station_icon.texture = RPGTheme.get_craft_station_icon(_active_station)
	var visible_recipes := _get_station_recipes()
	var still_visible := false
	for r in visible_recipes:
		if r.object_id == _selected_recipe_id:
			still_visible = true
			break
	if not still_visible:
		_selected_recipe_id = visible_recipes[0].object_id if not visible_recipes.is_empty() else ""
	refresh()

func _get_station_recipes() -> Array[RecipeData]:
	var cm: Node = get_node_or_null("/root/CraftingManager")
	if cm == null:
		return []
	var all_recipes: Array[RecipeData] = cm.get_recipes()
	if _active_station == "anvil" or not STATION_RECIPES.has(_active_station):
		return all_recipes
	var allowed: Array = STATION_RECIPES[_active_station]
	var filtered: Array[RecipeData] = []
	for r in all_recipes:
		if r.object_id in allowed:
			filtered.append(r)
	return filtered if not filtered.is_empty() else all_recipes

func _get_selected_recipe() -> RecipeData:
	var visible_recipes := _get_station_recipes()
	for r in visible_recipes:
		if r.object_id == _selected_recipe_id:
			return r
	if not visible_recipes.is_empty():
		_selected_recipe_id = visible_recipes[0].object_id
		return visible_recipes[0]
	return null

func _select_recipe(object_id: String) -> void:
	_selected_recipe_id = object_id
	refresh()

func _on_create_pressed() -> void:
	var selected := _get_selected_recipe()
	if selected == null:
		return
	var cm: Node = get_node_or_null("/root/CraftingManager")
	if cm != null:
		cm.craft(selected.object_id)

func _clear_children(node: Node) -> void:
	if node == null:
		return
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func refresh() -> void:
	var cm: Node = get_node_or_null("/root/CraftingManager")
	var inv: Node = get_node_or_null("/root/InventoryManager")
	var visible_recipes := _get_station_recipes()
	var selected := _get_selected_recipe()

	_populate_material_pouch(inv, selected, visible_recipes)
	_populate_crafting_bench(cm, inv, selected)
	_populate_recipe_list(cm, inv, visible_recipes, selected)

func _populate_material_pouch(inv: Node, selected: RecipeData, visible_recipes: Array[RecipeData]) -> void:
	if material_grid == null:
		return
	_clear_children(material_grid)

	var materials: Array[MaterialData] = MaterialDatabase.get_all()
	var needed_ids: Dictionary = selected.ingredients if selected != null else {}

	for i in range(POUCH_SLOT_COUNT):
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(88, 76)
		if i < materials.size() and inv != null:
			var mat: MaterialData = materials[i]
			var qty: int = inv.get_quantity(mat.id)
			var is_needed: bool = needed_ids.has(mat.id)
			slot.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(is_needed, 4.0))
			slot.tooltip_text = "%s (%d owned)" % [mat.display_name, qty]

			var wrap := Control.new()
			wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL

			var icon_rect := TextureRect.new()
			icon_rect.texture = mat.get_icon()
			icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon_rect.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
			icon_rect.offset_left = -17.0
			icon_rect.offset_top = -20.0
			icon_rect.offset_right = 17.0
			icon_rect.offset_bottom = 14.0
			icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if qty == 0:
				icon_rect.modulate = Color(0.55, 0.50, 0.45, 0.55)
			wrap.add_child(icon_rect)

			var qty_lbl := Label.new()
			qty_lbl.text = "x%d" % qty
			qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			qty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			qty_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			qty_lbl.offset_right = -2.0
			qty_lbl.offset_bottom = -1.0
			qty_lbl.add_theme_font_size_override("font_size", 14)
			qty_lbl.add_theme_color_override("font_color", Color(0.14, 0.42, 0.18) if qty > 0 else RPGTheme.COLOR_INK_MUTED)
			qty_lbl.add_theme_constant_override("outline_size", 0)
			qty_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wrap.add_child(qty_lbl)

			var hit_btn := Button.new()
			hit_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			hit_btn.tooltip_text = slot.tooltip_text
			_style_overlay_button(hit_btn)
			var mat_id := mat.id
			var mat_name := mat.display_name
			hit_btn.pressed.connect(func(): _on_material_slot_clicked(mat_id, mat_name, qty, visible_recipes))
			wrap.add_child(hit_btn)

			slot.add_child(wrap)
		else:
			slot.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(false, 4.0))
		material_grid.add_child(slot)

func _on_material_slot_clicked(mat_id: String, mat_name: String, qty: int, visible_recipes: Array[RecipeData]) -> void:
	if status_label != null:
		status_label.text = "%s: %d owned" % [mat_name, qty]
		status_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_LIGHT)
	for r in visible_recipes:
		if r.ingredients.has(mat_id):
			_selected_recipe_id = r.object_id
			refresh()
			return

func _populate_crafting_bench(cm: Node, inv: Node, selected: RecipeData) -> void:
	if crafting_grid == null:
		return
	_clear_children(crafting_grid)

	var ing_keys: Array = selected.ingredients.keys() if selected != null else []
	for i in range(BENCH_SLOT_COUNT):
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(72, 72)
		if i < ing_keys.size() and selected != null and inv != null:
			var mat_id: String = str(ing_keys[i])
			var req: int = int(selected.ingredients[mat_id])
			var avail: int = inv.get_quantity(mat_id)
			var enough: bool = avail >= req
			var mat: MaterialData = MaterialDatabase.get_by_id(mat_id)
			slot.add_theme_stylebox_override("panel", RPGTheme.create_craft_wood_slot_style(enough, 4.0))
			slot.tooltip_text = "%s: %d / %d" % [mat.display_name if mat != null else mat_id, avail, req]

			var vbox := VBoxContainer.new()
			vbox.alignment = BoxContainer.ALIGNMENT_CENTER
			vbox.add_theme_constant_override("separation", 2)
			vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

			if mat != null and mat.get_icon() != null:
				var icon_rect := TextureRect.new()
				icon_rect.texture = mat.get_icon()
				icon_rect.custom_minimum_size = Vector2(34, 34)
				icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
				vbox.add_child(icon_rect)

			var count_lbl := Label.new()
			count_lbl.text = "%d/%d" % [avail, req]
			count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			count_lbl.add_theme_font_size_override("font_size", 14)
			count_lbl.add_theme_color_override("font_color", Color(0.56, 0.96, 0.56) if enough else Color(1.0, 0.45, 0.40))
			count_lbl.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.04, 0.95))
			count_lbl.add_theme_constant_override("outline_size", 2)
			count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			vbox.add_child(count_lbl)

			slot.add_child(vbox)
		else:
			slot.add_theme_stylebox_override("panel", RPGTheme.create_craft_wood_slot_style(false, 4.0))
		crafting_grid.add_child(slot)

	if selected == null or cm == null or inv == null:
		if selected_recipe_label != null:
			selected_recipe_label.text = "Select a Recipe"
		if create_btn != null:
			create_btn.text = "CREATE"
			create_btn.disabled = true
		if output_icon != null:
			output_icon.texture = null
		if output_count != null:
			output_count.text = ""
		if output_slot != null:
			output_slot.tooltip_text = ""
		return

	var craftable: bool = cm.can_craft(selected.object_id)
	if selected_recipe_label != null:
		selected_recipe_label.text = selected.display_name
	if create_btn != null:
		create_btn.disabled = not craftable
		create_btn.text = "CREATE" if craftable else "MISSING MATERIALS"
	if output_icon != null:
		output_icon.texture = RPGTheme.get_crafted_item_icon(selected.object_id)
	if output_count != null:
		output_count.text = "x%d" % inv.get_crafted_quantity(selected.object_id)
	if output_slot != null:
		output_slot.tooltip_text = "%s\n%s" % [selected.display_name, selected.description]

func _populate_recipe_list(cm: Node, inv: Node, visible_recipes: Array[RecipeData], selected: RecipeData) -> void:
	if recipe_list == null:
		return
	_clear_children(recipe_list)
	if cm == null or inv == null:
		return

	for recipe in visible_recipes:
		var is_selected: bool = (selected != null and selected.object_id == recipe.object_id)
		var slot_panel := PanelContainer.new()
		slot_panel.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(is_selected, 8.0))
		var rid_select := recipe.object_id
		slot_panel.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_select_recipe(rid_select)
		)

		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 5)

		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 8)
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var icon_rect := TextureRect.new()
		icon_rect.texture = RPGTheme.get_crafted_item_icon(recipe.object_id)
		icon_rect.custom_minimum_size = Vector2(28, 28)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(icon_rect)

		var owned_crafted: int = inv.get_crafted_quantity(recipe.object_id)
		var title := Label.new()
		title.text = "%s (Owned: %d)" % [recipe.display_name, owned_crafted]
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.add_theme_font_size_override("font_size", 16)
		title.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		title.add_theme_constant_override("outline_size", 0)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(title)
		card.add_child(header)

		var desc := Label.new()
		desc.text = recipe.description
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 13)
		desc.add_theme_color_override("font_color", RPGTheme.COLOR_INK_MUTED)
		desc.add_theme_constant_override("outline_size", 0)
		desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(desc)

		var parts: Array[String] = []
		for mat_id in recipe.ingredients:
			var req: int = int(recipe.ingredients[mat_id])
			var avail: int = inv.get_quantity(mat_id)
			var mat: MaterialData = MaterialDatabase.get_by_id(mat_id)
			var mat_name: String = mat.display_name if mat != null else mat_id
			parts.append("%s %d/%d" % [mat_name, avail, req])

		var ing_lbl := Label.new()
		ing_lbl.text = ", ".join(parts)
		ing_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ing_lbl.add_theme_font_size_override("font_size", 13)
		ing_lbl.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
		ing_lbl.add_theme_constant_override("outline_size", 0)
		ing_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(ing_lbl)

		var craft_btn := Button.new()
		var craftable: bool = cm.can_craft(recipe.object_id)
		craft_btn.text = "Craft %s" % recipe.display_name if craftable else "Missing Materials"
		craft_btn.disabled = not craftable
		craft_btn.custom_minimum_size = Vector2(0, 38)
		craft_btn.add_theme_font_size_override("font_size", 15)
		RPGTheme.apply_craft_action_button_style(craft_btn)
		var rid_craft := recipe.object_id
		craft_btn.pressed.connect(func():
			_selected_recipe_id = rid_craft
			cm.craft(rid_craft)
		)
		card.add_child(craft_btn)

		slot_panel.add_child(card)
		recipe_list.add_child(slot_panel)

func _on_craft_succeeded(object_id: String, _result_item: String) -> void:
	var recipe: RecipeData = RecipeDatabase.get_by_id(object_id)
	var label: String = recipe.display_name if recipe != null else object_id
	status_label.text = "Crafted: %s!" % label
	status_label.add_theme_color_override("font_color", Color(0.56, 0.96, 0.56))
	refresh()

func _on_craft_failed(object_id: String, reason: String) -> void:
	status_label.text = "Cannot craft %s: %s" % [object_id, reason]
	status_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.40))
	refresh()
