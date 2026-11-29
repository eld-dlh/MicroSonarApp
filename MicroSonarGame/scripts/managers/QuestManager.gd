## QuestManager.gd  (AutoLoad singleton)
## Manages the current active objective, evaluates progress against InventoryManager,
## and emits completion signals so StoryManager can advance the continuous storyline.
extends Node

signal quest_started(quest_id: String)
signal quest_completed(quest_id: String)
signal objective_updated(quest_id: String, objective_id: String, progress: int, total: int)

var current_quest_id: String = ""
var current_objective: Dictionary = {}  ## { id, type, target_id, required_quantity, description }
var completed_quests: Array[String] = []
var _submission_in_progress: bool = false

func _ready() -> void:
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv != null:
		inv.inventory_changed.connect(_on_inventory_changed)
	print("[QuestManager] Initialised")

func set_active_objective(quest_id: String, objective: Dictionary) -> void:
	current_quest_id = quest_id
	current_objective = objective.duplicate(true)
	quest_started.emit(quest_id)
	_emit_progress()

func clear_objective() -> void:
	current_quest_id = ""
	current_objective = {}
	_submission_in_progress = false
	objective_updated.emit("", "", 0, 0)

func has_active_objective() -> bool:
	return not current_objective.is_empty()

func get_progress() -> int:
	if current_objective.is_empty():
		return 0
	var inv: Node = get_node_or_null("/root/InventoryManager")
	if inv == null:
		return 0
	var obj_type: String = str(current_objective.get("type", ""))
	var target_id: String = str(current_objective.get("target_id", ""))
	if obj_type == "collect_material":
		return inv.get_quantity(target_id)
	elif obj_type == "submit_crafted":
		return inv.get_crafted_quantity(target_id)
	return 0

func get_required() -> int:
	if current_objective.is_empty():
		return 0
	return int(current_objective.get("required_quantity", 1))

func is_objective_ready() -> bool:
	if not has_active_objective() or current_quest_id.is_empty() or current_quest_id in completed_quests or _submission_in_progress or get_required() <= 0:
		return false
	var obj_type: String = str(current_objective.get("type", ""))
	if obj_type != "collect_material" and obj_type != "submit_crafted":
		return false
	if str(current_objective.get("target_id", "")).is_empty():
		return false
	return get_progress() >= get_required()

## Submit or complete the current objective.
## For "submit_crafted", consumes the required crafted object from InventoryManager.
func submit_current_objective() -> bool:
	if _submission_in_progress or not is_objective_ready():
		return false

	var inv: Node = get_node_or_null("/root/InventoryManager")
	var obj_type: String = str(current_objective.get("type", ""))
	var target_id: String = str(current_objective.get("target_id", ""))
	var req: int = get_required()

	if obj_type == "submit_crafted":
		if inv == null:
			return false
		_submission_in_progress = true
		if not inv.remove_crafted_item(target_id, req):
			_submission_in_progress = false
			return false

	var finished_id: String = current_quest_id
	if not finished_id.is_empty() and not finished_id in completed_quests:
		completed_quests.append(finished_id)
	current_quest_id = ""
	current_objective = {}
	_submission_in_progress = false
	quest_completed.emit(finished_id)
	return true

func is_completed(quest_id: String) -> bool:
	return quest_id in completed_quests

func _on_inventory_changed() -> void:
	_emit_progress()

func _emit_progress() -> void:
	if current_objective.is_empty():
		return
	var obj_id: String = str(current_objective.get("id", ""))
	objective_updated.emit(current_quest_id, obj_id, get_progress(), get_required())
