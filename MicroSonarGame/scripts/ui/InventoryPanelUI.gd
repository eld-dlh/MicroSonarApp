## InventoryPanelUI.gd
## Displays collected materials and crafted items in a CraftPix pixel-art slot grid.
extends PanelContainer

@onready var header_icon: TextureRect = $Margin/VBox/HeaderRow/HeaderIcon
@onready var title_label: Label = $Margin/VBox/HeaderRow/TitleLabel
@onready var close_btn: Button = $Margin/VBox/HeaderRow/CloseButton
@onready var materials_heading: Label = $Margin/VBox/Scroll/Content/MaterialsHeading
@onready var materials_grid: GridContainer = $Margin/VBox/Scroll/Content/MaterialsGrid
@onready var materials_empty: Label = $Margin/VBox/Scroll/Content/MaterialsEmpty
@onready var crafted_heading: Label = $Margin/VBox/Scroll/Content/CraftedHeading
@onready var crafted_grid: GridContainer = $Margin/VBox/Scroll/Content/CraftedGrid
@onready var crafted_empty: Label = $Margin/VBox/Scroll/Content/CraftedEmpty

func _ready() -> void:
	RPGTheme.apply_to(self)
	add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(22.0, 20.0))
	if header_icon != null:
		header_icon.texture = RPGTheme.get_inventory_icon()
		header_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for lbl in [title_label, materials_heading, crafted_heading]:
		if lbl != null:
			lbl.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
			lbl.add_theme_constant_override("outline_size", 0)
	for empty_lbl in [materials_empty, crafted_empty]:
		if empty_lbl != null:
			empty_lbl.add_theme_color_override("font_color", RPGTheme.COLOR_INK_MUTED)
			empty_lbl.add_theme_constant_override("outline_size", 0)

	if close_btn != null:
		close_btn.pressed.connect(close_panel)

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and not inv.inventory_changed.is_connected(refresh):
		inv.inventory_changed.connect(refresh)

	refresh()

func toggle() -> void:
	if visible:
		close_panel()
	else:
		open_panel()

func open_panel() -> void:
	visible = true
	refresh()

func close_panel() -> void:
	visible = false

static func count_total_items() -> int:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return 0
	var inv: Node = tree.root.get_node_or_null("InventoryManager")
	if inv == null:
		return 0
	var total: int = 0
	for k in inv.items:
		total += int(inv.items[k])
	for k in inv.crafted_items:
		total += int(inv.crafted_items[k])
	return total

func refresh() -> void:
	if materials_grid == null or crafted_grid == null:
		return
	for child in materials_grid.get_children():
		materials_grid.remove_child(child)
		child.queue_free()
	for child in crafted_grid.get_children():
		crafted_grid.remove_child(child)
		child.queue_free()

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv == null:
		materials_empty.visible = true
		crafted_empty.visible = true
		return

	var mat_count: int = 0
	for item_id in inv.items:
		var qty: int = int(inv.items[item_id])
		if qty <= 0:
			continue
		mat_count += 1
		var mat: MaterialData = MaterialDatabase.get_by_id(str(item_id))
		var display_name: String = mat.display_name if mat != null else str(item_id)
		var icon_tex: Texture2D = mat.get_icon() if mat != null else null
		materials_grid.add_child(_create_material_slot(display_name, qty, icon_tex))
	materials_empty.visible = (mat_count == 0)
	materials_grid.visible = (mat_count > 0)

	var crafted_count: int = 0
	for obj_id in inv.crafted_items:
		var qty: int = int(inv.crafted_items[obj_id])
		if qty <= 0:
			continue
		crafted_count += 1
		var rec: RecipeData = RecipeDatabase.get_by_id(str(obj_id))
		var display_name: String = rec.display_name if rec != null else str(obj_id)
		var desc: String = rec.description if rec != null else ""
		crafted_grid.add_child(_create_crafted_slot(str(obj_id), display_name, qty, desc))
	crafted_empty.visible = (crafted_count == 0)
	crafted_grid.visible = (crafted_count > 0)

func _create_material_slot(display_name: String, qty: int, icon_tex: Texture2D) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(142, 118)
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(false, 10.0))

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 4)

	var icon_wrap := CenterContainer.new()
	if icon_tex != null:
		var icon_rect := TextureRect.new()
		icon_rect.texture = icon_tex
		icon_rect.custom_minimum_size = Vector2(40, 40)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon_wrap.add_child(icon_rect)
	else:
		var fallback := Label.new()
		fallback.text = "?"
		fallback.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		fallback.add_theme_constant_override("outline_size", 0)
		icon_wrap.add_child(fallback)
	vbox.add_child(icon_wrap)

	var name_lbl := Label.new()
	name_lbl.text = display_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", 15)
	name_lbl.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
	name_lbl.add_theme_constant_override("outline_size", 0)
	vbox.add_child(name_lbl)

	var badge := Label.new()
	badge.text = "x%d" % qty
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", 18)
	badge.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
	badge.add_theme_color_override("font_outline_color", RPGTheme.COLOR_GOLD)
	badge.add_theme_constant_override("outline_size", 2)
	vbox.add_child(badge)

	slot.add_child(vbox)
	return slot

func _create_crafted_slot(obj_id: String, display_name: String, qty: int, desc: String) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(190, 128)
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(true, 10.0))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	var anvil := TextureRect.new()
	anvil.texture = RPGTheme.get_crafted_item_icon(obj_id)
	anvil.custom_minimum_size = Vector2(22, 22)
	anvil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	anvil.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	anvil.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	top.add_child(anvil)

	var name_lbl := Label.new()
	name_lbl.text = display_name
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", 17)
	name_lbl.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
	name_lbl.add_theme_constant_override("outline_size", 0)
	top.add_child(name_lbl)

	var badge := Label.new()
	badge.text = "x%d" % qty
	badge.add_theme_font_size_override("font_size", 18)
	badge.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
	badge.add_theme_color_override("font_outline_color", RPGTheme.COLOR_GOLD)
	badge.add_theme_constant_override("outline_size", 2)
	top.add_child(badge)
	vbox.add_child(top)

	if not desc.is_empty():
		var desc_lbl := Label.new()
		desc_lbl.text = desc
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 14)
		desc_lbl.add_theme_color_override("font_color", RPGTheme.COLOR_INK_MUTED)
		desc_lbl.add_theme_constant_override("outline_size", 0)
		vbox.add_child(desc_lbl)

	slot.add_child(vbox)
	return slot
