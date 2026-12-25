## RPGTheme.gd
## Shared pixel-art RPG theme, font loader, color palette, and UI sprite-sheet
## slicers backed by existing assets in res://assets/ui/ and Planes_ValMore.ttf.
class_name RPGTheme
extends RefCounted

const FONT_PATH: String = "res://assets/effects/magic/Font/Planes_ValMore.ttf"
const MAIN_MENU_SHEET_PATH: String = "res://assets/ui/Main_menu.png"
const INVENTORY_SHEET_PATH: String = "res://assets/ui/Inventory.png"
const BUTTONS_SHEET_PATH: String = "res://assets/ui/Buttons.png"
const SETTINGS_SHEET_PATH: String = "res://assets/ui/Settings.png"
const CHARACTER_PANEL_PATH: String = "res://assets/ui/character_panel.png"
const WIN_LOOSE_PATH: String = "res://assets/ui/Win_loose.png"
const CRAFT_SHEET_PATH: String = "res://assets/ui/Craft.png"
const ICONS_SHEET_PATH: String = "res://assets/ui/Icons.png"
const DUNGEON_TILES_PATH: String = "res://assets/dungeon_tileset/pixel_dungeon/Tiled_files/walls_floor.png"

# Exact palette sampled from assets/ui/Inventory.png and Main_menu.png
const COLOR_PARCHMENT := Color8(229, 214, 161, 255)      # #e5d6a1
const COLOR_PARCHMENT_SHADE := Color8(205, 166, 119, 255) # #cda677
const COLOR_SLOT_LIGHT := Color8(202, 164, 117, 255)
const COLOR_SLOT_DARK := Color8(163, 123, 92, 255)
const COLOR_WOOD_DARK := Color8(62, 31, 29, 255)         # #3e1f1d
const COLOR_WOOD_MID := Color8(116, 70, 44, 255)
const COLOR_INK_DARK := Color8(48, 28, 22, 255)
const COLOR_INK_MUTED := Color8(94, 62, 46, 255)
const COLOR_INK_LIGHT := Color8(245, 236, 206, 255)
const COLOR_EMERALD := Color8(80, 169, 120, 255)         # #50a978
const COLOR_EMERALD_BRIGHT := Color8(87, 199, 103, 255)  # #57c767
const COLOR_EMERALD_DARK := Color8(63, 113, 104, 255)    # #3f7168
const COLOR_TEAL_BORDER := Color8(41, 64, 64, 255)       # #294040
const COLOR_ECHO_CYAN := Color8(112, 218, 232, 255)
const COLOR_GOLD := Color8(242, 202, 104, 255)
const COLOR_DANGER := Color8(224, 92, 82, 255)
const COLOR_SUCCESS := Color8(96, 208, 132, 255)
const COLOR_DARK_PANEL := Color8(26, 20, 24, 235)

# Exact measured pixel bounding boxes in assets/ui/
const RECT_BLANK_MENU_BTN_NORMAL := Rect2(189, 2, 56, 12)
const RECT_BLANK_MENU_BTN_PRESSED := Rect2(269, 2, 56, 12)
const RECT_BLANK_MENU_BTN_HOVER := Rect2(349, 2, 56, 12)
const RECT_BLANK_MENU_BTN_FOCUS := Rect2(429, 2, 56, 12)
const RECT_INVENTORY_HEADER_PANEL := Rect2(7, 0, 98, 101)
const RECT_INVENTORY_SMALL_PANEL := Rect2(7, 112, 34, 37)
const RECT_INVENTORY_SLOT_DARK := Rect2(177, 113, 14, 14)
const RECT_INVENTORY_SLOT_LIGHT := Rect2(193, 113, 14, 14)
const RECT_HERO_PORTRAIT_CIRCLE := Rect2(118, 134, 22, 22)
const RECT_HERO_PORTRAIT_FACE := Rect2(87, 133, 19, 25)
const RECT_HUD_CHAR_FRAME := Rect2(2, 2, 84, 30)
const RECT_HUD_CHAR_FILLED := Rect2(98, 2, 84, 30)
const RECT_SETTINGS_BLANK_PANEL := Rect2(7, 0, 98, 149)
const RECT_ICON_BTN_NORMAL := Rect2(13, 12, 22, 23)
const RECT_ICON_BTN_PRESSED := Rect2(61, 13, 22, 22)
const RECT_ICON_BTN_HOVER := Rect2(109, 12, 22, 23)
const RECT_ICON_BTN_FOCUS := Rect2(157, 13, 22, 22)
const RECT_ICON_INVENTORY := Rect2(32, 0, 16, 16)
const RECT_ICON_HAMMER := Rect2(0, 96, 16, 16)
const RECT_ICON_HAMMER_GREEN := Rect2(16, 112, 16, 16)
const RECT_ICON_ANVIL := Rect2(538, 391, 42, 34)
const RECT_ICON_MORTAR := Rect2(580, 388, 43, 37)
const RECT_ICON_SPOOL := Rect2(491, 389, 33, 25)
const RECT_CRAFT_FRAME_ANVIL := Rect2(7, 0, 198, 117)
const RECT_CRAFT_FRAME_MORTAR := Rect2(7, 128, 198, 117)
const RECT_CRAFT_FRAME_SPOOL := Rect2(7, 256, 198, 117)
const RECT_CRAFT_WOOD_SLOT := Rect2(289, 17, 14, 14)
const RECT_CRAFT_BTN_NORMAL := Rect2(210, 436, 43, 14)
const RECT_CRAFT_BTN_HOVER := Rect2(258, 436, 43, 14)
const RECT_CRAFT_BTN_PRESSED := Rect2(306, 436, 43, 14)
const RECT_CRAFT_BTN_FOCUS := Rect2(354, 436, 43, 14)

const CRAFTED_ITEM_ICON_RECTS: Dictionary = {
	"resonance_prism": Rect2(32, 144, 16, 16),
	"insulated_charm": Rect2(0, 144, 16, 16),
	"echo_beacon": Rect2(64, 128, 16, 16),
	"harmonic_core": Rect2(80, 160, 16, 16),
}

static var _cached_font: Font = null
static var _cached_theme: Theme = null
static var _tex_cache: Dictionary = {}

static func get_font() -> Font:
	if _cached_font != null:
		return _cached_font
	if ResourceLoader.exists(FONT_PATH):
		var loaded: Resource = load(FONT_PATH)
		if loaded is Font:
			_cached_font = loaded as Font
	return _cached_font

static func get_theme() -> Theme:
	if _cached_theme != null:
		return _cached_theme
	_cached_theme = _build_theme()
	return _cached_theme

static func apply_to(control: Control) -> void:
	if control == null:
		return
	control.theme = get_theme()
	control.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

static func _load_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path) as Texture2D
	if tex != null:
		_tex_cache[path] = tex
	return tex

static func make_atlas(path: String, region: Rect2) -> AtlasTexture:
	var base: Texture2D = _load_tex(path)
	if base == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = base
	atlas.region = region
	return atlas

static func get_hero_portrait(with_circle: bool = true) -> AtlasTexture:
	return make_atlas(
		CHARACTER_PANEL_PATH,
		RECT_HERO_PORTRAIT_CIRCLE if with_circle else RECT_HERO_PORTRAIT_FACE
	)

static func get_hud_character_frame(filled: bool = false) -> AtlasTexture:
	return make_atlas(
		CHARACTER_PANEL_PATH,
		RECT_HUD_CHAR_FILLED if filled else RECT_HUD_CHAR_FRAME
	)

static func get_inventory_icon() -> AtlasTexture:
	return make_atlas(ICONS_SHEET_PATH, RECT_ICON_INVENTORY)

static func get_craft_anvil_icon() -> AtlasTexture:
	return make_atlas(CRAFT_SHEET_PATH, RECT_ICON_ANVIL)

static func get_craft_frame(station: String = "anvil") -> AtlasTexture:
	var region := RECT_CRAFT_FRAME_ANVIL
	match station:
		"mortar":
			region = RECT_CRAFT_FRAME_MORTAR
		"spool":
			region = RECT_CRAFT_FRAME_SPOOL
	return make_atlas(CRAFT_SHEET_PATH, region)

static func get_craft_station_icon(station: String = "anvil") -> AtlasTexture:
	var region := RECT_ICON_ANVIL
	match station:
		"mortar":
			region = RECT_ICON_MORTAR
		"spool":
			region = RECT_ICON_SPOOL
	return make_atlas(CRAFT_SHEET_PATH, region)

static func get_crafted_item_icon(object_id: String) -> AtlasTexture:
	if CRAFTED_ITEM_ICON_RECTS.has(object_id):
		return make_atlas(ICONS_SHEET_PATH, CRAFTED_ITEM_ICON_RECTS[object_id])
	return get_craft_hammer_icon(true)

static func create_craft_wood_slot_style(highlighted: bool = false, pad: float = 6.0) -> StyleBox:
	var tex := make_atlas(CRAFT_SHEET_PATH, RECT_CRAFT_WOOD_SLOT)
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		sb.modulate_color = Color(1.16, 1.12, 1.0, 1.0) if highlighted else Color.WHITE
		sb.texture_margin_left = 2.0
		sb.texture_margin_top = 2.0
		sb.texture_margin_right = 2.0
		sb.texture_margin_bottom = 2.0
		sb.content_margin_left = pad
		sb.content_margin_top = pad
		sb.content_margin_right = pad
		sb.content_margin_bottom = pad
		return sb
	return _flat_panel(Color8(147, 114, 75, 255), COLOR_WOOD_DARK, 2, pad, pad)

static func create_craft_action_button_style(state: String = "normal") -> StyleBox:
	var rect := RECT_CRAFT_BTN_NORMAL
	var tint := Color.WHITE
	match state:
		"hover":
			rect = RECT_CRAFT_BTN_HOVER
			tint = Color(1.08, 1.08, 1.02, 1.0)
		"pressed":
			rect = RECT_CRAFT_BTN_PRESSED
			tint = Color(0.88, 0.92, 0.88, 1.0)
		"focus":
			rect = RECT_CRAFT_BTN_FOCUS
		"disabled":
			rect = RECT_CRAFT_BTN_NORMAL
			tint = Color(0.55, 0.55, 0.55, 0.78)
	var tex := make_atlas(CRAFT_SHEET_PATH, rect)
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		sb.modulate_color = tint
		sb.texture_margin_left = 5.0
		sb.texture_margin_top = 4.0
		sb.texture_margin_right = 5.0
		sb.texture_margin_bottom = 4.0
		sb.content_margin_left = 12.0
		sb.content_margin_top = 6.0
		sb.content_margin_right = 12.0
		sb.content_margin_bottom = 6.0
		return sb
	return create_button_style(state)

static func apply_craft_action_button_style(btn: Button) -> void:
	if btn == null:
		return
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(st, create_craft_action_button_style(st))
	btn.add_theme_color_override("font_color", COLOR_INK_DARK)
	btn.add_theme_color_override("font_hover_color", COLOR_WOOD_DARK)
	btn.add_theme_color_override("font_pressed_color", COLOR_WOOD_DARK)
	btn.add_theme_color_override("font_focus_color", COLOR_WOOD_DARK)
	btn.add_theme_color_override("font_disabled_color", Color(0.24, 0.22, 0.20, 0.82))
	btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

static func get_craft_hammer_icon(green: bool = false) -> AtlasTexture:
	return make_atlas(
		ICONS_SHEET_PATH,
		RECT_ICON_HAMMER_GREEN if green else RECT_ICON_HAMMER
	)

static func create_icon_button_style(state: String = "normal") -> StyleBox:
	var rect := RECT_ICON_BTN_NORMAL
	var tint := Color.WHITE
	match state:
		"hover":
			rect = RECT_ICON_BTN_HOVER
			tint = Color(1.08, 1.08, 1.02, 1.0)
		"pressed":
			rect = RECT_ICON_BTN_PRESSED
			tint = Color(0.86, 0.90, 0.86, 1.0)
		"focus":
			rect = RECT_ICON_BTN_FOCUS
		"disabled":
			rect = RECT_ICON_BTN_NORMAL
			tint = Color(0.55, 0.55, 0.55, 0.78)
	var tex := make_atlas(BUTTONS_SHEET_PATH, rect)
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		sb.modulate_color = tint
		sb.texture_margin_left = 5.0
		sb.texture_margin_top = 5.0
		sb.texture_margin_right = 5.0
		sb.texture_margin_bottom = 5.0
		sb.content_margin_left = 8.0
		sb.content_margin_top = 8.0
		sb.content_margin_right = 8.0
		sb.content_margin_bottom = 8.0
		return sb
	return create_button_style(state)

static func apply_icon_button_style(btn: Button) -> void:
	if btn == null:
		return
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(st, create_icon_button_style(st))
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = true
	btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

static func create_parchment_panel_style(pad_h: float = 20.0, pad_v: float = 16.0) -> StyleBox:
	var tex := make_atlas(INVENTORY_SHEET_PATH, Rect2(7, 14, 98, 87))
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		sb.texture_margin_left = 8.0
		sb.texture_margin_top = 8.0
		sb.texture_margin_right = 8.0
		sb.texture_margin_bottom = 8.0
		sb.content_margin_left = pad_h
		sb.content_margin_top = pad_v
		sb.content_margin_right = pad_h
		sb.content_margin_bottom = pad_v
		sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
		sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
		return sb
	return _flat_panel(COLOR_PARCHMENT, COLOR_WOOD_DARK, 4, pad_h, pad_v)

static func create_header_panel_style(pad_h: float = 20.0, pad_v: float = 16.0) -> StyleBox:
	var tex := make_atlas(INVENTORY_SHEET_PATH, RECT_INVENTORY_HEADER_PANEL)
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		sb.texture_margin_left = 8.0
		sb.texture_margin_top = 18.0
		sb.texture_margin_right = 8.0
		sb.texture_margin_bottom = 8.0
		sb.content_margin_left = pad_h
		sb.content_margin_top = pad_v + 18.0
		sb.content_margin_right = pad_h
		sb.content_margin_bottom = pad_v
		return sb
	return _flat_panel(COLOR_PARCHMENT, COLOR_WOOD_DARK, 4, pad_h, pad_v)

static func create_dark_panel_style(border_color: Color = COLOR_WOOD_MID, pad_h: float = 16.0, pad_v: float = 12.0) -> StyleBoxFlat:
	return _flat_panel(COLOR_DARK_PANEL, border_color, 4, pad_h, pad_v)

static func create_slot_style(highlighted: bool = false, pad: float = 6.0) -> StyleBox:
	var rect := RECT_INVENTORY_SLOT_LIGHT if highlighted else RECT_INVENTORY_SLOT_DARK
	var tex := make_atlas(INVENTORY_SHEET_PATH, rect)
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		sb.texture_margin_left = 2.0
		sb.texture_margin_top = 2.0
		sb.texture_margin_right = 2.0
		sb.texture_margin_bottom = 2.0
		sb.content_margin_left = pad
		sb.content_margin_top = pad
		sb.content_margin_right = pad
		sb.content_margin_bottom = pad
		return sb
	return _flat_panel(COLOR_SLOT_LIGHT if highlighted else COLOR_SLOT_DARK, COLOR_WOOD_DARK, 2, pad, pad)

static func create_button_style(state: String = "normal") -> StyleBox:
	var rect := RECT_BLANK_MENU_BTN_NORMAL
	var tint := Color.WHITE
	match state:
		"hover":
			rect = RECT_BLANK_MENU_BTN_HOVER
			tint = Color(1.08, 1.08, 1.02, 1.0)
		"pressed":
			rect = RECT_BLANK_MENU_BTN_PRESSED
			tint = Color(0.86, 0.90, 0.86, 1.0)
		"focus":
			rect = RECT_BLANK_MENU_BTN_FOCUS
		"disabled":
			rect = RECT_BLANK_MENU_BTN_NORMAL
			tint = Color(0.55, 0.55, 0.55, 0.82)
	var tex := make_atlas(MAIN_MENU_SHEET_PATH, rect)
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		sb.modulate_color = tint
		sb.texture_margin_left = 6.0
		sb.texture_margin_top = 4.0
		sb.texture_margin_right = 6.0
		sb.texture_margin_bottom = 4.0
		sb.content_margin_left = 18.0
		sb.content_margin_top = 12.0
		sb.content_margin_right = 18.0
		sb.content_margin_bottom = 12.0
		return sb
	var bg := COLOR_EMERALD
	if state == "hover":
		bg = COLOR_EMERALD_BRIGHT
	elif state == "pressed":
		bg = COLOR_EMERALD_DARK
	elif state == "disabled":
		bg = Color(0.35, 0.42, 0.39, 0.8)
	return _flat_panel(bg, COLOR_WOOD_DARK, 3, 18.0, 12.0)

static func create_progress_bg_style() -> StyleBoxFlat:
	return _flat_panel(COLOR_WOOD_DARK, COLOR_WOOD_MID, 3, 2.0, 2.0)

static func create_progress_fill_style(fill_color: Color = COLOR_ECHO_CYAN) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill_color
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = fill_color.lightened(0.28)
	return sb

static func add_dungeon_backdrop(parent: Control, tint: Color = Color(0.32, 0.34, 0.42, 1.0)) -> TextureRect:
	var existing := parent.get_node_or_null("PixelBackdrop") as TextureRect
	if existing != null:
		existing.modulate = tint
		return existing
	var floor_tex := make_atlas(DUNGEON_TILES_PATH, Rect2(192, 224, 16, 16))
	if floor_tex == null:
		return null
	var bg := TextureRect.new()
	bg.name = "PixelBackdrop"
	bg.texture = floor_tex
	bg.stretch_mode = TextureRect.STRETCH_TILE
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.modulate = tint
	parent.add_child(bg)
	parent.move_child(bg, 0)
	return bg

static func _flat_panel(bg: Color, border: Color, border_w: int, pad_h: float, pad_v: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = border_w
	sb.border_color = border
	sb.content_margin_left = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_right = pad_h
	sb.content_margin_bottom = pad_v
	return sb

static func _build_theme() -> Theme:
	var theme := Theme.new()
	var font := get_font()
	if font != null:
		theme.default_font = font
		theme.default_font_size = 22

	# Global Label defaults (light ink for dark overlays; parchment panels override to COLOR_INK_DARK)
	theme.set_color("font_color", "Label", COLOR_INK_LIGHT)
	theme.set_color("font_outline_color", "Label", Color(0.08, 0.05, 0.05, 0.9))
	theme.set_constant("outline_size", "Label", 2)

	# PanelContainer defaults (parchment window)
	theme.set_stylebox("panel", "PanelContainer", create_parchment_panel_style())

	# Button defaults (beveled emerald RPG buttons)
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		theme.set_stylebox(st, "Button", create_button_style(st))
	theme.set_color("font_color", "Button", COLOR_INK_DARK)
	theme.set_color("font_hover_color", "Button", COLOR_WOOD_DARK)
	theme.set_color("font_pressed_color", "Button", COLOR_WOOD_DARK)
	theme.set_color("font_focus_color", "Button", COLOR_WOOD_DARK)
	theme.set_color("font_disabled_color", "Button", Color(0.22, 0.20, 0.18, 0.8))
	theme.set_font_size("font_size", "Button", 24)

	# OptionButton shares Button styles
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		theme.set_stylebox(st, "OptionButton", create_button_style(st))
	theme.set_color("font_color", "OptionButton", COLOR_INK_DARK)
	theme.set_font_size("font_size", "OptionButton", 22)

	# ProgressBar (echo scanner gauge)
	theme.set_stylebox("background", "ProgressBar", create_progress_bg_style())
	theme.set_stylebox("fill", "ProgressBar", create_progress_fill_style(COLOR_ECHO_CYAN))
	theme.set_color("font_color", "ProgressBar", COLOR_INK_LIGHT)

	# HSlider (audio settings)
	theme.set_stylebox("slider", "HSlider", _flat_panel(COLOR_WOOD_DARK, COLOR_WOOD_MID, 2, 0.0, 6.0))
	theme.set_stylebox("grabber_area", "HSlider", create_progress_fill_style(COLOR_EMERALD))
	theme.set_stylebox("grabber_area_highlight", "HSlider", create_progress_fill_style(COLOR_EMERALD_BRIGHT))

	# CheckButton
	theme.set_color("font_color", "CheckButton", COLOR_INK_DARK)
	theme.set_color("font_hover_color", "CheckButton", COLOR_WOOD_DARK)
	theme.set_color("font_pressed_color", "CheckButton", COLOR_WOOD_DARK)

	# HSeparator
	var sep := StyleBoxLine.new()
	sep.color = COLOR_PARCHMENT_SHADE
	sep.thickness = 2
	theme.set_stylebox("separator", "HSeparator", sep)

	return theme
