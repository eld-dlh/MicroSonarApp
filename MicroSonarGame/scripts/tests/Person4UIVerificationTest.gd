## Headless checks for Person 4 RPG UI, theme, font, DialogueBox, IntroScene, and story.json.
extends SceneTree

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	call_deferred("_run")

func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)

func _run() -> void:
	# 1. RPGTheme & pixel font
	_assert(RPGTheme.get_font() != null, "Planes_ValMore.ttf failed to load")
	var theme := RPGTheme.get_theme()
	_assert(theme != null and theme.default_font != null, "RPGTheme.get_theme() missing default_font")
	_assert(RPGTheme.get_hero_portrait(true) != null, "Hero portrait atlas failed to load")

	# 2. Expanded story.json
	var intro_lines := StoryProgression.get_intro_dialogue()
	_assert(intro_lines.size() >= 3, "Expected at least 3 intro_dialogue lines in story.json")
	var stages := StoryProgression.get_stages()
	_assert(stages.size() == 5, "Expected 5 story stages preserved in story.json")
	for st in stages:
		_assert(st.has("stage_id") and st.has("objective") and st.has("dialogue_lines") and st.has("outro_dialogue"),
			"Story stage '%s' missing expanded fields" % st.get("stage_id", "?"))

	# 3. All Person 4 scenes instantiate cleanly
	for path in [
		"res://scenes/MainMenu.tscn",
		"res://scenes/IntroScene.tscn",
		"res://scenes/UI/DialogueBox.tscn",
		"res://scenes/ScanScreen.tscn",
		"res://scenes/UI/CraftingPanel.tscn",
		"res://scenes/UI/PauseMenu.tscn",
		"res://scenes/UI/HUD.tscn",
	]:
		var packed := load(path) as PackedScene
		_assert(packed != null, "Failed to load scene: %s" % path)
		if packed != null:
			var inst := packed.instantiate()
			root.add_child(inst)
			await process_frame
			_assert(inst != null, "Failed to instantiate: %s" % path)
			inst.queue_free()
			await process_frame

	# 4. DialogueBox reveal, advance, finish signal
	var dlg := (load("res://scenes/UI/DialogueBox.tscn") as PackedScene).instantiate() as DialogueBox
	root.add_child(dlg)
	await process_frame
	var finished_flag := [false]
	dlg.dialogue_finished.connect(func(): finished_flag[0] = true)
	dlg.start_dialogue([
		{"speaker": "Echo Seeker", "portrait": "hero", "text": "Line one."},
		{"speaker": "Chronicle", "portrait": "", "text": "Line two."},
	])
	_assert(dlg.visible and dlg.is_active(), "DialogueBox should be visible and active")
	_assert(dlg.portrait_slot.visible, "Hero portrait should show for portrait='hero'")
	dlg.call("_on_next_pressed") # reveal line 1
	_assert(dlg.body_label.visible_characters == -1, "First press while typing should reveal full line")
	dlg.call("_on_next_pressed") # advance to line 2
	_assert(not dlg.portrait_slot.visible, "Portrait should hide when portrait=''")
	dlg.call("_on_next_pressed") # reveal line 2
	dlg.call("_on_next_pressed") # finish
	_assert(finished_flag[0] and not dlg.visible, "DialogueBox should emit dialogue_finished and hide")
	dlg.queue_free()

	print("=== Person 4 UI Checks run: %d | Failures: %d ===" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
