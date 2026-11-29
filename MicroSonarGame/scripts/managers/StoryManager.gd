## StoryManager.gd  (AutoLoad singleton)
## Tracks continuous story progression across data-driven stages in data/story.json,
## assigns each stage's objective to QuestManager, and persists progress across sessions.
extends Node

signal story_event_triggered(event_id: String)
signal story_stage_changed(stage_index: int, stage: Dictionary)
signal story_completed()

const DEFAULT_SAVE_PATH: String = "user://story_save.json"

var current_stage_index: int = 0
var completed_stages: Array[String] = []
var is_story_complete: bool = false
var save_path: String = DEFAULT_SAVE_PATH
var auto_save: bool = true

func _ready() -> void:
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		qm.quest_completed.connect(_on_quest_completed)

	if not load_state():
		current_stage_index = 0
		completed_stages.clear()
		is_story_complete = false
		var restart_quest_manager: Node = get_node_or_null("/root/QuestManager")
		if restart_quest_manager != null:
			restart_quest_manager.completed_quests.clear()
		_activate_current_stage()
	print("[StoryManager] Initialised — stage=%d complete=%s" % [current_stage_index, is_story_complete])

func get_current_stage() -> Dictionary:
	if is_story_complete:
		return {}
	return StoryProgression.get_stage(current_stage_index)

func trigger_event(event_id: String) -> void:
	story_event_triggered.emit(event_id)

func reset_story(persist: bool = false) -> void:
	current_stage_index = 0
	completed_stages.clear()
	is_story_complete = false
	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		qm.completed_quests.clear()
	if persist:
		save_state()
	_activate_current_stage()

# ---------------------------------------------------------------------------
# Persistence (user://story_save.json)
# ---------------------------------------------------------------------------

func save_state(path: String = save_path) -> bool:
	var payload: Dictionary = {
		"version": 1,
		"current_stage_index": current_stage_index,
		"completed_stages": completed_stages.duplicate(),
		"is_story_complete": is_story_complete,
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[StoryManager] Cannot write save file: %s" % path)
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	return true

func load_state(path: String = save_path) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("[StoryManager] Cannot read save file: %s" % path)
		return false
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_warning("[StoryManager] Invalid save file JSON: %s" % path)
		return false

	var stages: Array[Dictionary] = StoryProgression.get_stages()
	current_stage_index = clampi(int(parsed.get("current_stage_index", 0)), 0, stages.size())
	is_story_complete = bool(parsed.get("is_story_complete", false)) or current_stage_index >= stages.size()
	if is_story_complete:
		current_stage_index = stages.size()
	completed_stages.clear()
	var previously_reached: Dictionary = {}
	for i in range(mini(current_stage_index, stages.size())):
		var reached_id := str(stages[i].get("stage_id", ""))
		if not reached_id.is_empty():
			previously_reached[reached_id] = true
	var saved_completed: Variant = parsed.get("completed_stages", [])
	if saved_completed is Array:
		for s in saved_completed:
			var saved_stage_id := str(s)
			if previously_reached.has(saved_stage_id) and not saved_stage_id in completed_stages:
				completed_stages.append(saved_stage_id)
	# Reconcile the completion ledger with the saved cursor, keeping malformed or
	# older saves from reopening already-finished stages.
	for i in range(mini(current_stage_index, stages.size())):
		var reached_stage_id := str(stages[i].get("stage_id", ""))
		if not reached_stage_id.is_empty() and not reached_stage_id in completed_stages:
			completed_stages.append(reached_stage_id)

	var qm: Node = get_node_or_null("/root/QuestManager")
	if qm != null:
		qm.completed_quests = completed_stages.duplicate()
	_activate_current_stage()
	return true

# ---------------------------------------------------------------------------
# Private
# ---------------------------------------------------------------------------

func _on_quest_completed(quest_id: String) -> void:
	var stage: Dictionary = get_current_stage()
	if stage.is_empty():
		return
	var stage_id: String = str(stage.get("stage_id", ""))
	if quest_id != stage_id:
		return

	if not stage_id in completed_stages:
		completed_stages.append(stage_id)

	current_stage_index += 1
	var total_stages: int = StoryProgression.get_stages().size()
	if current_stage_index >= total_stages:
		is_story_complete = true
		if auto_save:
			save_state()
		var qm: Node = get_node_or_null("/root/QuestManager")
		if qm != null:
			qm.clear_objective()
		story_completed.emit()
		story_stage_changed.emit(current_stage_index, {})
		return

	if auto_save:
		save_state()
	_activate_current_stage()

func _activate_current_stage() -> void:
	var stage: Dictionary = get_current_stage()
	var qm: Node = get_node_or_null("/root/QuestManager")
	if stage.is_empty():
		if qm != null:
			qm.clear_objective()
		story_stage_changed.emit(current_stage_index, {})
		return

	var stage_id: String = str(stage.get("stage_id", ""))
	var objective: Dictionary = stage.get("objective", {})
	story_event_triggered.emit(stage_id)
	story_stage_changed.emit(current_stage_index, stage)
	if qm != null and not objective.is_empty():
		qm.set_active_objective(stage_id, objective)
