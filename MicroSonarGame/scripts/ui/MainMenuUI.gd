## MainMenuUI.gd
## Cozy 2D pixel-art RPG landscape Main Menu backed by the animated Blacksmith workshop GIF frames.
## Left rail: Shop, Inventory, Quests, Achievements, Heroes
## Right rail: Pets, Events, Daily Rewards, Settings, Profile
## Bottom-center: glowing animated PLAY button (plus Quick Play pill).
extends Control

const BG_FRAME_DIR: String = "res://assets/ui/main_menu_bg/frames"
const BG_FRAME_COUNT: int = 12
const BG_FRAME_DURATION: float = 0.14   ## Matches original GIF 140 ms/frame

const LEFT_FEATURES: Array[Dictionary] = [
	{"id": "shop",         "label": "Shop",         "icon": "res://assets/ui/menu_icons/icon_shop.png",         "accent": Color8(235, 112, 102), "bg": Color8(255, 240, 232)},
	{"id": "inventory",    "label": "Inventory",    "icon": "res://assets/ui/menu_icons/icon_inventory.png",    "accent": Color8(224, 168, 72),  "bg": Color8(255, 246, 224)},
	{"id": "quests",       "label": "Quests",       "icon": "res://assets/ui/menu_icons/icon_quests.png",       "accent": Color8(232, 182, 82),  "bg": Color8(255, 248, 228)},
	{"id": "achievements", "label": "Achieve",      "icon": "res://assets/ui/menu_icons/icon_achievements.png", "accent": Color8(118, 200, 138), "bg": Color8(234, 250, 238)},
	{"id": "heroes",       "label": "Heroes",       "icon": "res://assets/ui/menu_icons/icon_heroes.png",       "accent": Color8(116, 178, 236), "bg": Color8(232, 244, 255)},
]

const RIGHT_FEATURES: Array[Dictionary] = [
	{"id": "pets",         "label": "Pets",         "icon": "res://assets/ui/menu_icons/icon_pets.png",         "accent": Color8(242, 152, 98),  "bg": Color8(255, 241, 228)},
	{"id": "events",       "label": "Events",       "icon": "res://assets/ui/menu_icons/icon_events.png",       "accent": Color8(232, 106, 126), "bg": Color8(255, 234, 240)},
	{"id": "daily",        "label": "Daily",        "icon": "res://assets/ui/menu_icons/icon_daily.png",        "accent": Color8(98, 206, 158),  "bg": Color8(228, 252, 242)},
	{"id": "settings",     "label": "Settings",     "icon": "res://assets/ui/menu_icons/icon_settings.png",     "accent": Color8(136, 174, 212), "bg": Color8(234, 244, 252)},
	{"id": "profile",      "label": "Profile",      "icon": "res://assets/ui/menu_icons/icon_profile.png",      "accent": Color8(178, 138, 226), "bg": Color8(244, 236, 255)},
]

@onready var bg_rect: TextureRect = $BlacksmithBackdrop
@onready var menu_card: PanelContainer = $MenuCard
@onready var title_label: Label = $MenuCard/TitleBox/TitleLabel
@onready var subtitle_label: Label = $MenuCard/TitleBox/SubtitleLabel
@onready var left_rail: VBoxContainer = $LeftRail
@onready var right_rail: VBoxContainer = $RightRail
@onready var action_vbox: VBoxContainer = $VBox
@onready var play_btn: Button = $VBox/PlayButton
@onready var quick_play_btn: Button = $VBox/QuickPlayButton
@onready var quit_btn: Button = $VBox/QuitButton
@onready var modal_scrim: ColorRect = $ModalScrim

@onready var inventory_icon_btn: Button = $TopBar/InventoryIconButton
@onready var inventory_count_badge: Label = $TopBar/InventoryIconButton/CountBadge
@onready var craft_icon_btn: Button = $TopBar/CraftIconButton
@onready var inventory_panel: PanelContainer = $InventoryPanel
@onready var crafting_panel: PanelContainer = $CraftingPanel

@onready var story_hub_panel: PanelContainer = $StoryHubPanel
@onready var hub_portrait: TextureRect = $StoryHubPanel/Margin/HubVBox/HeaderRow/HubPortrait
@onready var hub_title: Label = $StoryHubPanel/Margin/HubVBox/HeaderRow/TitleBox/HubTitle
@onready var hub_subtitle: Label = $StoryHubPanel/Margin/HubVBox/HeaderRow/TitleBox/HubSubtitle
@onready var stage_card: PanelContainer = $StoryHubPanel/Margin/HubVBox/StageCard
@onready var stage_title_label: Label = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/StageTitleLabel
@onready var stage_story_label: Label = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/StageStoryLabel
@onready var stage_objective_label: Label = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/StageObjectiveLabel
@onready var submit_obj_btn: Button = $StoryHubPanel/Margin/HubVBox/StageCard/StageVBox/SubmitObjectiveButton
@onready var enter_scan_btn: Button = $StoryHubPanel/Margin/HubVBox/EnterScanButton
@onready var open_forge_btn: Button = $StoryHubPanel/Margin/HubVBox/HubActionRow/OpenForgeButton
@onready var open_inv_btn: Button = $StoryHubPanel/Margin/HubVBox/HubActionRow/OpenInventoryButton
@onready var replay_intro_btn: Button = $StoryHubPanel/Margin/HubVBox/SecondaryRow/ReplayIntroButton
@onready var back_to_title_btn: Button = $StoryHubPanel/Margin/HubVBox/SecondaryRow/BackToTitleButton

var _bg_frames: Array[Texture2D] = []
var _bg_index: int = 0
var _bg_timer: float = 0.0
var _anim_time: float = 0.0

var _bob_items: Array[Dictionary] = []
var _rail_badges: Dictionary = {}
var _settings_panel: PanelContainer = null
var _feature_panel: PanelContainer = null
var _feature_icon: TextureRect = null
var _feature_title: Label = null
var _feature_body: VBoxContainer = null
var _daily_claimed: bool = false
var _selected_pet: String = "Ember Fox"
var _master_slider: HSlider = null
var _music_slider: HSlider = null
var _sfx_slider: HSlider = null
var _mute_toggle: CheckButton = null

func _ready() -> void:
	RPGTheme.apply_to(self)
	_load_bg_frames()
	_style_title_ribbon()
	_style_top_bar()
	_style_play_controls()
	_build_feature_rails()
	_build_settings_panel()
	_build_feature_modal_panel()
	_style_story_hub()

	if modal_scrim != null:
		modal_scrim.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_close_all_modals()
		)

	play_btn.pressed.connect(_on_play_pressed)
	quick_play_btn.pressed.connect(_on_quick_play_pressed)
	quit_btn.pressed.connect(_on_quit_pressed)
	if enter_scan_btn != null:
		enter_scan_btn.pressed.connect(func(): GameManager.go_to_scan_screen())
	if submit_obj_btn != null:
		submit_obj_btn.pressed.connect(_on_submit_objective_pressed)
	if replay_intro_btn != null:
		replay_intro_btn.pressed.connect(_on_replay_intro_pressed)
	if back_to_title_btn != null:
		back_to_title_btn.pressed.connect(_show_title_screen)

	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and not inv.inventory_changed.is_connected(_refresh_inventory_counts):
		inv.inventory_changed.connect(_refresh_inventory_counts)
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		if not qm.objective_updated.is_connected(_on_objective_updated):
			qm.objective_updated.connect(_on_objective_updated)
		if not qm.quest_started.is_connected(_on_quest_changed):
			qm.quest_started.connect(_on_quest_changed)
		if not qm.quest_completed.is_connected(_on_quest_changed):
			qm.quest_completed.connect(_on_quest_changed)
	var sm: Node = get_node_or_null("/root/StoryManager")
	if sm != null and not sm.story_stage_changed.is_connected(_on_story_stage_changed):
		sm.story_stage_changed.connect(_on_story_stage_changed)

	_refresh_inventory_counts()
	_refresh_story_hub()
	call_deferred("_sync_pivots")

	if GameManager.has_meta("open_story_hub") and bool(GameManager.get_meta("open_story_hub")):
		GameManager.remove_meta("open_story_hub")
		_show_story_hub()
	else:
		_show_title_screen()

func _exit_tree() -> void:
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null and inv.inventory_changed.is_connected(_refresh_inventory_counts):
		inv.inventory_changed.disconnect(_refresh_inventory_counts)
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		if qm.objective_updated.is_connected(_on_objective_updated):
			qm.objective_updated.disconnect(_on_objective_updated)
		if qm.quest_started.is_connected(_on_quest_changed):
			qm.quest_started.disconnect(_on_quest_changed)
		if qm.quest_completed.is_connected(_on_quest_changed):
			qm.quest_completed.disconnect(_on_quest_changed)
	var sm: Node = get_node_or_null("/root/StoryManager")
	if sm != null and sm.story_stage_changed.is_connected(_on_story_stage_changed):
		sm.story_stage_changed.disconnect(_on_story_stage_changed)

func _load_bg_frames() -> void:
	_bg_frames.clear()
	for i in range(BG_FRAME_COUNT):
		var path := "%s/frame_%02d.png" % [BG_FRAME_DIR, i]
		if ResourceLoader.exists(path):
			var tex := load(path) as Texture2D
			if tex != null:
				_bg_frames.append(tex)
	if not _bg_frames.is_empty() and bg_rect != null:
		bg_rect.texture = _bg_frames[0]

func _process(delta: float) -> void:
	_anim_time += delta

	# Continuous animated blacksmith workshop GIF loop
	if not _bg_frames.is_empty() and bg_rect != null:
		_bg_timer += delta
		if _bg_timer >= BG_FRAME_DURATION:
			_bg_timer = fmod(_bg_timer, BG_FRAME_DURATION)
			_bg_index = (_bg_index + 1) % _bg_frames.size()
			bg_rect.texture = _bg_frames[_bg_index]

	# Gentle staggered floating bob on left & right feature icons
	for item in _bob_items:
		var target := item.get("node") as Control
		if not is_instance_valid(target):
			continue
		var phase: float = float(item["phase"])
		target.position.y = float(item["base_y"]) + sin(_anim_time * 2.2 + phase) * 2.6

	# Subtle pulsing glow on the prominent PLAY button when idle
	if play_btn != null and play_btn.visible and not play_btn.is_hovered() and not _is_any_modal_open():
		var pulse: float = 0.5 + 0.5 * sin(_anim_time * 3.1)
		play_btn.pivot_offset = play_btn.size * 0.5
		var s: float = 1.0 + pulse * 0.032
		play_btn.scale = Vector2(s, s)
		play_btn.modulate = Color(1.0 + pulse * 0.06, 1.0 + pulse * 0.08, 1.0 + pulse * 0.02, 1.0)

func _sync_pivots() -> void:
	if play_btn != null:
		play_btn.pivot_offset = play_btn.size * 0.5
	for item in _bob_items:
		var node := item.get("node") as Control
		if is_instance_valid(node):
			item["base_y"] = node.position.y
			node.pivot_offset = node.size * 0.5

# ---------------------------------------------------------------------------
# Styling & Cozy Fantasy RPG Construction
# ---------------------------------------------------------------------------
func _make_rounded_style(bg: Color, border: Color, border_w: int = 3, radius: int = 18, shadow_size: int = 5, pad_h: float = 12.0, pad_v: float = 8.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = border_w + 2
	sb.border_color = border
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.shadow_color = Color(0.18, 0.09, 0.07, 0.38)
	sb.shadow_size = shadow_size
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_right = pad_h
	sb.content_margin_bottom = pad_v
	return sb

func _style_title_ribbon() -> void:
	if menu_card != null:
		menu_card.add_theme_stylebox_override(
			"panel",
			_make_rounded_style(Color8(255, 245, 218, 242), Color8(92, 50, 38), 4, 24, 6, 26.0, 8.0)
		)
	if title_label != null:
		title_label.add_theme_color_override("font_color", Color8(78, 38, 28))
		title_label.add_theme_color_override("font_outline_color", Color8(252, 214, 108))
		title_label.add_theme_constant_override("outline_size", 5)
	if subtitle_label != null:
		subtitle_label.add_theme_color_override("font_color", Color8(72, 134, 98))
		subtitle_label.add_theme_constant_override("outline_size", 0)

func _style_top_bar() -> void:
	if inventory_icon_btn != null:
		inventory_icon_btn.add_theme_stylebox_override("normal", _make_rounded_style(Color8(255, 246, 224), Color8(92, 50, 38), 3, 18, 4, 8.0, 8.0))
		inventory_icon_btn.add_theme_stylebox_override("hover", _make_rounded_style(Color8(255, 252, 238), Color8(232, 178, 72), 3, 18, 6, 8.0, 8.0))
		inventory_icon_btn.add_theme_stylebox_override("pressed", _make_rounded_style(Color8(238, 224, 194), Color8(74, 38, 28), 3, 18, 2, 8.0, 8.0))
		inventory_icon_btn.icon = load("res://assets/ui/menu_icons/icon_inventory.png") as Texture2D
		inventory_icon_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inventory_icon_btn.expand_icon = true
		inventory_icon_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		inventory_icon_btn.pressed.connect(_toggle_inventory)
	if inventory_count_badge != null:
		var tb_sb := _make_rounded_style(Color8(238, 78, 72), Color8(74, 34, 28), 2, 10, 2, 4.0, 0.0)
		inventory_count_badge.add_theme_stylebox_override("normal", tb_sb)
		inventory_count_badge.add_theme_color_override("font_color", Color.WHITE)
		inventory_count_badge.add_theme_constant_override("outline_size", 0)
		inventory_count_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inventory_count_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if craft_icon_btn != null:
		craft_icon_btn.add_theme_stylebox_override("normal", _make_rounded_style(Color8(255, 240, 228), Color8(92, 50, 38), 3, 18, 4, 8.0, 8.0))
		craft_icon_btn.add_theme_stylebox_override("hover", _make_rounded_style(Color8(255, 250, 240), Color8(235, 134, 82), 3, 18, 6, 8.0, 8.0))
		craft_icon_btn.add_theme_stylebox_override("pressed", _make_rounded_style(Color8(238, 218, 200), Color8(74, 38, 28), 3, 18, 2, 8.0, 8.0))
		craft_icon_btn.icon = RPGTheme.get_craft_anvil_icon()
		craft_icon_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		craft_icon_btn.expand_icon = true
		craft_icon_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		craft_icon_btn.pressed.connect(_toggle_crafting)

func _style_play_controls() -> void:
	if play_btn != null:
		var norm := _make_rounded_style(Color8(88, 212, 108), Color8(64, 34, 28), 4, 28, 8, 28.0, 12.0)
		norm.border_color = Color8(248, 210, 88)
		norm.shadow_color = Color(0.14, 0.28, 0.12, 0.55)
		norm.shadow_size = 12
		var hov := _make_rounded_style(Color8(116, 232, 128), Color8(255, 232, 122), 4, 28, 12, 28.0, 12.0)
		hov.shadow_color = Color(0.95, 0.85, 0.35, 0.48)
		var prs := _make_rounded_style(Color8(66, 174, 88), Color8(216, 172, 68), 4, 28, 4, 28.0, 12.0)
		play_btn.add_theme_stylebox_override("normal", norm)
		play_btn.add_theme_stylebox_override("hover", hov)
		play_btn.add_theme_stylebox_override("pressed", prs)
		play_btn.add_theme_stylebox_override("focus", hov)
		play_btn.add_theme_color_override("font_color", Color.WHITE)
		play_btn.add_theme_color_override("font_hover_color", Color.WHITE)
		play_btn.add_theme_color_override("font_pressed_color", Color8(255, 246, 206))
		play_btn.add_theme_color_override("font_outline_color", Color8(48, 92, 42))
		play_btn.add_theme_constant_override("outline_size", 7)
		_attach_button_juice(play_btn, 1.08, 0.94)

	if quick_play_btn != null:
		quick_play_btn.add_theme_stylebox_override("normal", _make_rounded_style(Color8(255, 242, 210, 235), Color8(92, 50, 38), 3, 16, 4, 16.0, 5.0))
		quick_play_btn.add_theme_stylebox_override("hover", _make_rounded_style(Color8(255, 250, 228, 250), Color8(226, 168, 72), 3, 16, 6, 16.0, 5.0))
		quick_play_btn.add_theme_stylebox_override("pressed", _make_rounded_style(Color8(232, 214, 176, 240), Color8(74, 38, 28), 3, 16, 2, 16.0, 5.0))
		quick_play_btn.add_theme_color_override("font_color", Color8(78, 42, 30))
		quick_play_btn.add_theme_color_override("font_hover_color", Color8(58, 28, 20))
		_attach_button_juice(quick_play_btn, 1.06, 0.95)

func _attach_button_juice(btn: Button, hover_scale: float = 1.12, press_scale: float = 0.93) -> void:
	btn.mouse_entered.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(hover_scale, hover_scale), 0.14)
	)
	btn.mouse_exited.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2.ONE, 0.12)
		btn.modulate = Color.WHITE
	)
	btn.button_down.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(press_scale, press_scale), 0.06)
	)
	btn.button_up.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var target := Vector2(hover_scale, hover_scale) if btn.is_hovered() else Vector2.ONE
		var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", target, 0.10)
	)

func _build_feature_rails() -> void:
	if left_rail != null:
		for child in left_rail.get_children():
			left_rail.remove_child(child)
			child.queue_free()
		for i in range(LEFT_FEATURES.size()):
			var entry: Dictionary = LEFT_FEATURES[i]
			var wrap := _create_feature_button(entry, float(i) * 0.85)
			left_rail.add_child(wrap)

	if right_rail != null:
		for child in right_rail.get_children():
			right_rail.remove_child(child)
			child.queue_free()
		for i in range(RIGHT_FEATURES.size()):
			var entry: Dictionary = RIGHT_FEATURES[i]
			var wrap := _create_feature_button(entry, float(i) * 0.85 + 1.6)
			right_rail.add_child(wrap)

func _create_feature_button(entry: Dictionary, phase: float) -> Control:
	var fid: String = str(entry["id"])
	var accent: Color = entry["accent"]
	var bg_col: Color = entry["bg"]

	var holder := Control.new()
	holder.name = "Feature_%s" % fid
	holder.custom_minimum_size = Vector2(114, 102)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bob_box := Control.new()
	bob_box.size = Vector2(114, 102)
	bob_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(bob_box)

	var btn := Button.new()
	btn.name = "Btn_%s" % fid
	btn.size = Vector2(78, 74)
	btn.position = Vector2(18, 2)
	btn.tooltip_text = str(entry["label"])
	btn.add_theme_stylebox_override("normal", _make_rounded_style(bg_col, Color8(78, 40, 32), 3, 20, 5, 6.0, 6.0))
	btn.add_theme_stylebox_override("hover", _make_rounded_style(bg_col.lightened(0.05), accent, 4, 20, 7, 6.0, 6.0))
	btn.add_theme_stylebox_override("pressed", _make_rounded_style(bg_col.darkened(0.08), Color8(68, 34, 26), 3, 20, 2, 6.0, 6.0))
	btn.add_theme_stylebox_override("focus", _make_rounded_style(bg_col, accent, 3, 20, 5, 6.0, 6.0))

	var tex := load(str(entry["icon"])) as Texture2D
	if tex != null:
		btn.icon = tex
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.expand_icon = true
		btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	btn.pressed.connect(func(): _on_feature_clicked(fid))
	_attach_button_juice(btn, 1.13, 0.92)
	bob_box.add_child(btn)

	# Cozy pastel rounded label pill tucked cleanly beneath the medallion
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill_sb := _make_rounded_style(accent, Color8(74, 38, 30), 2, 10, 2, 6.0, 2.0)
	pill_sb.border_width_bottom = 3
	pill.add_theme_stylebox_override("panel", pill_sb)
	pill.position = Vector2(6, 73)
	pill.size = Vector2(102, 26)
	var lbl := Label.new()
	lbl.text = str(entry["label"])
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_color_override("font_outline_color", Color8(68, 34, 28))
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(lbl)
	bob_box.add_child(pill)

	# Notification badge (count or '!')
	var badge := Label.new()
	badge.name = "Badge"
	badge.visible = false
	badge.position = Vector2(74, -4)
	badge.size = Vector2(28, 24)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var badge_sb := _make_rounded_style(Color8(238, 78, 72), Color8(74, 34, 28), 2, 10, 2, 4.0, 0.0)
	badge.add_theme_stylebox_override("normal", badge_sb)
	badge.add_theme_font_size_override("font_size", 13)
	badge.add_theme_color_override("font_color", Color.WHITE)
	badge.add_theme_constant_override("outline_size", 0)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bob_box.add_child(badge)
	_rail_badges[fid] = badge

	_bob_items.append({"node": bob_box, "base_y": 0.0, "phase": phase})
	return holder

func _style_story_hub() -> void:
	if story_hub_panel != null:
		story_hub_panel.add_theme_stylebox_override("panel", RPGTheme.create_header_panel_style(24.0, 20.0))
	if hub_portrait != null:
		hub_portrait.texture = RPGTheme.get_hero_portrait(true)
	if hub_title != null:
		hub_title.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		hub_title.add_theme_color_override("font_outline_color", RPGTheme.COLOR_GOLD)
		hub_title.add_theme_constant_override("outline_size", 3)
	if hub_subtitle != null:
		hub_subtitle.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
		hub_subtitle.add_theme_constant_override("outline_size", 0)
	if stage_card != null:
		stage_card.add_theme_stylebox_override("panel", RPGTheme.create_slot_style(true, 16.0))
	if stage_title_label != null:
		stage_title_label.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
		stage_title_label.add_theme_constant_override("outline_size", 0)
	if stage_story_label != null:
		stage_story_label.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
		stage_story_label.add_theme_constant_override("outline_size", 0)
	if stage_objective_label != null:
		stage_objective_label.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
		stage_objective_label.add_theme_constant_override("outline_size", 0)
	if open_forge_btn != null:
		open_forge_btn.icon = RPGTheme.get_craft_anvil_icon()
		open_forge_btn.expand_icon = true
		open_forge_btn.pressed.connect(_toggle_crafting)
	if open_inv_btn != null:
		open_inv_btn.icon = RPGTheme.get_inventory_icon()
		open_inv_btn.expand_icon = true
		open_inv_btn.pressed.connect(_toggle_inventory)

# ---------------------------------------------------------------------------
# Functional Settings Panel & Cozy Feature Panels
# ---------------------------------------------------------------------------
func _build_settings_panel() -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.name = "SettingsPanel"
	_settings_panel.visible = false
	_settings_panel.z_index = 26
	_settings_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_settings_panel.offset_left = -280.0
	_settings_panel.offset_right = 280.0
	_settings_panel.offset_top = -225.0
	_settings_panel.offset_bottom = 225.0
	_settings_panel.add_theme_stylebox_override("panel", _make_rounded_style(Color8(255, 245, 218), Color8(88, 46, 36), 4, 24, 10, 24.0, 20.0))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	_settings_panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	var icon := TextureRect.new()
	icon.texture = load("res://assets/ui/menu_icons/icon_settings.png") as Texture2D
	icon.custom_minimum_size = Vector2(36, 36)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	header.add_child(icon)
	var title := Label.new()
	title.text = "SETTINGS"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
	title.add_theme_constant_override("outline_size", 0)
	header.add_child(title)
	var close_x := Button.new()
	close_x.text = "Close"
	close_x.pressed.connect(_close_all_modals)
	header.add_child(close_x)
	vbox.add_child(header)

	_master_slider = _add_volume_row(vbox, "Master Volume", "Master", func(v): _set_bus_volume("Master", v))
	_music_slider = _add_volume_row(vbox, "Music & Ambience", "Ambience", func(v): _set_bus_volume("Ambience", v))
	_sfx_slider = _add_volume_row(vbox, "Sound Effects", "SFX", func(v):
		_set_bus_volume("SFX", v)
		_set_bus_volume("Dungeon", v)
	)

	_mute_toggle = CheckButton.new()
	_mute_toggle.name = "MuteToggle"
	_mute_toggle.text = "Mute All Audio"
	_mute_toggle.button_pressed = AudioServer.is_bus_mute(0)
	var mute_sb := _make_rounded_style(Color8(245, 232, 198), Color8(184, 144, 98), 2, 14, 0, 14.0, 8.0)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		_mute_toggle.add_theme_stylebox_override(st, mute_sb)
	_mute_toggle.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
	_mute_toggle.add_theme_color_override("font_hover_color", RPGTheme.COLOR_WOOD_DARK)
	_mute_toggle.add_theme_color_override("font_pressed_color", RPGTheme.COLOR_WOOD_DARK)
	_mute_toggle.toggled.connect(func(muted: bool): AudioServer.set_bus_mute(0, muted))
	vbox.add_child(_mute_toggle)

	add_child(_settings_panel)

func _add_volume_row(parent: VBoxContainer, label_text: String, bus_name: String, on_change: Callable) -> HSlider:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_color_override("font_color", RPGTheme.COLOR_INK_DARK)
	lbl.add_theme_constant_override("outline_size", 0)
	lbl.add_theme_font_size_override("font_size", 18)
	top.add_child(lbl)

	var idx := AudioServer.get_bus_index(bus_name)
	var cur_pct: float = 100.0
	if idx >= 0:
		cur_pct = clampf(db_to_linear(AudioServer.get_bus_volume_db(idx)) * 100.0, 0.0, 100.0)

	var pct_lbl := Label.new()
	pct_lbl.text = "%d%%" % roundi(cur_pct)
	pct_lbl.add_theme_color_override("font_color", RPGTheme.COLOR_EMERALD_DARK)
	pct_lbl.add_theme_constant_override("outline_size", 0)
	pct_lbl.add_theme_font_size_override("font_size", 18)
	top.add_child(pct_lbl)
	row.add_child(top)

	var slider := HSlider.new()
	slider.name = "%sSlider" % bus_name
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = cur_pct
	slider.custom_minimum_size = Vector2(0, 26)
	slider.value_changed.connect(func(v: float):
		pct_lbl.text = "%d%%" % roundi(v)
		on_change.call(v)
	)
	row.add_child(slider)
	parent.add_child(row)
	return slider

func _set_bus_volume(bus_name: String, percent: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var clamped := clampf(percent / 100.0, 0.0, 1.0)
	if clamped <= 0.001:
		AudioServer.set_bus_mute(idx, true)
	else:
		AudioServer.set_bus_mute(idx, false)
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped))

func _build_feature_modal_panel() -> void:
	_feature_panel = PanelContainer.new()
	_feature_panel.name = "FeatureModalPanel"
	_feature_panel.visible = false
	_feature_panel.z_index = 26
	_feature_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_feature_panel.offset_left = -310.0
	_feature_panel.offset_right = 310.0
	_feature_panel.offset_top = -230.0
	_feature_panel.offset_bottom = 230.0
	_feature_panel.add_theme_stylebox_override("panel", _make_rounded_style(Color8(255, 245, 218), Color8(88, 46, 36), 4, 24, 10, 24.0, 20.0))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_feature_panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	_feature_icon = TextureRect.new()
	_feature_icon.custom_minimum_size = Vector2(38, 38)
	_feature_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_feature_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_feature_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	header.add_child(_feature_icon)
	_feature_title = Label.new()
	_feature_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feature_title.add_theme_font_size_override("font_size", 28)
	_feature_title.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
	_feature_title.add_theme_constant_override("outline_size", 0)
	header.add_child(_feature_title)
	var close_btn := Button.new()
	close_btn.name = "FeatureCloseButton"
	close_btn.text = "Close"
	close_btn.pressed.connect(_close_all_modals)
	header.add_child(close_btn)
	vbox.add_child(header)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_feature_body = VBoxContainer.new()
	_feature_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feature_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_feature_body)
	vbox.add_child(scroll)

	add_child(_feature_panel)

func _on_feature_clicked(feature_id: String) -> void:
	match feature_id:
		"inventory":
			_toggle_inventory()
		"quests":
			_show_story_hub()
		"settings":
			_open_modal(_settings_panel)
		_:
			_open_feature_modal(feature_id)

func _open_feature_modal(feature_id: String) -> void:
	if _feature_panel == null or _feature_body == null:
		return
	for c in _feature_body.get_children():
		_feature_body.remove_child(c)
		c.queue_free()

	var inv: Node = get_node_or_null("/root/InventoryManager")
	var sm: Node = get_node_or_null("/root/StoryManager")
	var crafted_total: int = 0
	var mat_total: int = 0
	if inv != null:
		for k in inv.crafted_items:
			crafted_total += int(inv.crafted_items[k])
		for k in inv.items:
			mat_total += int(inv.items[k])
	var stage_num: int = (sm.current_stage_index + 1) if sm != null else 1

	match feature_id:
		"shop":
			_feature_title.text = "VILLAGE SHOP"
			_feature_icon.texture = load("res://assets/ui/menu_icons/icon_shop.png") as Texture2D
			_add_feature_card("Merchant's Stall", "Trade dungeon ores and crystals for smithy supplies. Coming soon!")
			_add_feature_card("Echo Ore Bundle", "Includes Stone Shards & Iron Ore — stock refreshes after each delve.")
			_add_feature_card("Crystal Polish Kit", "Boosts shine on forged gear for brave heroes.")
		"achievements":
			_feature_title.text = "ACHIEVEMENTS"
			_feature_icon.texture = load("res://assets/ui/menu_icons/icon_achievements.png") as Texture2D
			_add_feature_card("First Delve", "Materials Collected: %d" % mat_total)
			_add_feature_card("Master Blacksmith", "Items Forged: %d / 4" % mini(crafted_total, 4))
			_add_feature_card("Echo Chronicler", "Story Stage Reached: %d / 5" % stage_num)
		"heroes":
			_feature_title.text = "HEROES & GEAR"
			_feature_icon.texture = load("res://assets/ui/menu_icons/icon_heroes.png") as Texture2D
			var tier: int = 3 if crafted_total >= 3 else (2 if crafted_total >= 1 else 1)
			_add_feature_card("Swordsman — Tier %d" % tier, "Equipped Attack: %d DMG  |  Moves: Slash, Lunge, Spin Cleave" % (25 + (tier - 1) * 5))
			var forge_btn := Button.new()
			forge_btn.text = "Open Echo Forge (Craft)"
			forge_btn.custom_minimum_size = Vector2(0, 52)
			forge_btn.pressed.connect(_toggle_crafting)
			_feature_body.add_child(forge_btn)
		"pets":
			_feature_title.text = "COMPANION PETS"
			_feature_icon.texture = load("res://assets/ui/menu_icons/icon_pets.png") as Texture2D
			for pet_name: String in ["Ember Fox", "Echo Owl", "Moss Sprite"]:
				var tag: String = " (Active)" if _selected_pet == pet_name else ""
				var btn := Button.new()
				btn.text = "%s%s" % [pet_name, tag]
				btn.custom_minimum_size = Vector2(0, 48)
				var chosen: String = pet_name
				btn.pressed.connect(func():
					_selected_pet = chosen
					_open_feature_modal("pets")
				)
				_feature_body.add_child(btn)
		"events":
			_feature_title.text = "VILLAGE EVENTS"
			_feature_icon.texture = load("res://assets/ui/menu_icons/icon_events.png") as Texture2D
			_add_feature_card("Echo Festival", "Acoustic scans shape 4 dungeon themes: Reflective, Dampened, Open, Uncertain.")
			_add_feature_card("Orc Raid Watch", "Defend the 3-floor vaults against Orc Scouts, Raiders, and Brutes.")
		"daily":
			_feature_title.text = "DAILY REWARDS"
			_feature_icon.texture = load("res://assets/ui/menu_icons/icon_daily.png") as Texture2D
			_add_feature_card("Day 1 — Welcome Gift", "Reward: 2x Stone Shard & 1x Echo Quartz")
			var claim_btn := Button.new()
			claim_btn.text = "Claimed Today!" if _daily_claimed else "Claim Day 1 Gift"
			claim_btn.disabled = _daily_claimed
			claim_btn.custom_minimum_size = Vector2(0, 52)
			claim_btn.pressed.connect(func():
				if _daily_claimed:
					return
				_daily_claimed = true
				if inv != null:
					inv.add_item("stone_shard", 2)
					inv.add_item("echo_quartz", 1)
				_refresh_inventory_counts()
				_open_feature_modal("daily")
			)
			_feature_body.add_child(claim_btn)
		"profile":
			_feature_title.text = "SMITHY PROFILE"
			_feature_icon.texture = load("res://assets/ui/menu_icons/icon_profile.png") as Texture2D
			_add_feature_card("Title: Village Blacksmith", "Companion: %s" % _selected_pet)
			_add_feature_card("Progress Summary", "Story Stage: %d/5  |  Materials: %d  |  Crafted: %d" % [stage_num, mat_total, crafted_total])

	_open_modal(_feature_panel)

func _add_feature_card(heading: String, body: String) -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_rounded_style(Color8(245, 232, 198), Color8(184, 144, 98), 2, 14, 0, 14.0, 10.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var h := Label.new()
	h.text = heading
	h.add_theme_font_size_override("font_size", 20)
	h.add_theme_color_override("font_color", RPGTheme.COLOR_WOOD_DARK)
	h.add_theme_constant_override("outline_size", 0)
	v.add_child(h)
	var b := Label.new()
	b.text = body
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", RPGTheme.COLOR_INK_MUTED)
	b.add_theme_constant_override("outline_size", 0)
	v.add_child(b)
	card.add_child(v)
	_feature_body.add_child(card)

# ---------------------------------------------------------------------------
# Modal Transitions & Navigation
# ---------------------------------------------------------------------------
func _is_any_modal_open() -> bool:
	for p in [inventory_panel, crafting_panel, story_hub_panel, _settings_panel, _feature_panel]:
		if p != null and p.visible:
			return true
	return false

func _close_all_modals() -> void:
	for p in [inventory_panel, crafting_panel, story_hub_panel, _settings_panel, _feature_panel]:
		if p != null:
			p.visible = false
	if modal_scrim != null:
		modal_scrim.visible = false
	if menu_card != null:
		menu_card.visible = true

func _open_modal(panel: Control) -> void:
	_close_all_modals()
	if panel == null:
		return
	if modal_scrim != null:
		modal_scrim.visible = true
	panel.visible = true
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2(0.90, 0.90)
	panel.modulate.a = 0.0
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.16)
	tw.tween_property(panel, "modulate:a", 1.0, 0.12)

func _show_title_screen() -> void:
	_close_all_modals()
	if action_vbox != null:
		action_vbox.visible = true

func _show_story_hub() -> void:
	if inventory_panel != null:
		inventory_panel.visible = false
	if crafting_panel != null:
		crafting_panel.visible = false
	if _settings_panel != null:
		_settings_panel.visible = false
	if _feature_panel != null:
		_feature_panel.visible = false
	if menu_card != null:
		menu_card.visible = false
	if modal_scrim != null:
		modal_scrim.visible = true
	if story_hub_panel != null:
		story_hub_panel.visible = true
	_refresh_story_hub()
	_refresh_inventory_counts()

func _toggle_inventory() -> void:
	var was_open := inventory_panel != null and inventory_panel.visible
	_close_all_modals()
	if not was_open and inventory_panel != null:
		if modal_scrim != null:
			modal_scrim.visible = true
		inventory_panel.toggle()

func _toggle_crafting() -> void:
	var was_open := crafting_panel != null and crafting_panel.visible
	_close_all_modals()
	if not was_open and crafting_panel != null:
		if modal_scrim != null:
			modal_scrim.visible = true
		crafting_panel.toggle()

func _refresh_inventory_counts() -> void:
	var total: int = 0
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null:
		for k in inv.items:
			total += int(inv.items[k])
		for k in inv.crafted_items:
			total += int(inv.crafted_items[k])
	if inventory_count_badge != null:
		inventory_count_badge.text = str(total)
		inventory_count_badge.visible = total > 0
	if open_inv_btn != null:
		open_inv_btn.text = "Inventory (%d)" % total
	if _rail_badges.has("inventory"):
		var b: Label = _rail_badges["inventory"]
		b.text = str(total)
		b.visible = total > 0
	if _rail_badges.has("daily"):
		var d: Label = _rail_badges["daily"]
		d.text = "!"
		d.visible = not _daily_claimed
	_refresh_story_hub()

func _on_objective_updated(_qid: String, _oid: String, _prog: int, _total: int) -> void:
	_refresh_story_hub()

func _on_quest_changed(_qid: String) -> void:
	_refresh_story_hub()

func _on_story_stage_changed(_idx: int, _stage: Dictionary) -> void:
	_refresh_story_hub()

func _on_submit_objective_pressed() -> void:
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		qm.submit_current_objective()
	_refresh_story_hub()

func _refresh_story_hub() -> void:
	if stage_title_label == null:
		return
	var sm: Node = get_node_or_null("/root/StoryManager")
	var qm: Node = get_node_or_null("/root/QuestManager")
	if sm == null or qm == null:
		return
	if _rail_badges.has("quests"):
		var qb: Label = _rail_badges["quests"]
		qb.text = "!"
		qb.visible = qm.is_objective_ready()
	if sm.is_story_complete:
		stage_title_label.text = "Story Complete"
		stage_story_label.text = "All forge milestones completed!"
		stage_objective_label.text = "No active objective — keep exploring or forging."
		submit_obj_btn.disabled = true
		submit_obj_btn.text = "Completed"
		return
	var stage: Dictionary = sm.get_current_stage()
	stage_title_label.text = "Stage %d: %s" % [sm.current_stage_index + 1, stage.get("title", "")]
	stage_story_label.text = str(stage.get("story_text", ""))
	var obj: Dictionary = qm.current_objective
	if obj.is_empty():
		stage_objective_label.text = "Objective: —"
		submit_obj_btn.disabled = true
		submit_obj_btn.text = "Complete Objective"
	else:
		var prog: int = qm.get_progress()
		var req: int = qm.get_required()
		stage_objective_label.text = "Objective: %s (%d / %d)" % [obj.get("description", ""), mini(prog, req), req]
		var ready: bool = qm.is_objective_ready()
		submit_obj_btn.disabled = not ready
		submit_obj_btn.text = "Complete Objective" if ready else "In Progress (%d/%d)" % [mini(prog, req), req]

func _on_play_pressed() -> void:
	if not IntroScene.has_seen_intro() and ResourceLoader.exists("res://scenes/IntroScene.tscn"):
		get_tree().change_scene_to_file("res://scenes/IntroScene.tscn")
	else:
		_show_story_hub()

func _on_replay_intro_pressed() -> void:
	if ResourceLoader.exists("res://scenes/IntroScene.tscn"):
		get_tree().change_scene_to_file("res://scenes/IntroScene.tscn")

func _on_quick_play_pressed() -> void:
	AcousticManager.run_mock_scan("standard_room")
	var data: AcousticData = AcousticManager.get_current_data()
	if data == null:
		push_error("[MainMenuUI] The explicit quick-play mock profile could not be loaded.")
		return
	var profile := DungeonProfile.from_acoustic_data(data)
	GameManager.start_dungeon({"profile": profile})

func _on_quit_pressed() -> void:
	GameManager.quit_game()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_I or event.keycode == KEY_TAB:
			_toggle_inventory()
		elif event.keycode == KEY_C:
			_toggle_crafting()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _is_any_modal_open():
			_show_title_screen()
		else:
			GameManager.quit_game()
