## StoryProgression.gd
## Loads and caches continuous story stages and intro dialogue from data/story.json.
class_name StoryProgression
extends RefCounted

const STORY_PATH: String = "res://data/story.json"

static var _stages: Array[Dictionary] = []
static var _intro_dialogue: Array[Dictionary] = []
static var _loaded: bool = false

static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var file := FileAccess.open(STORY_PATH, FileAccess.READ)
	if file == null:
		push_error("[StoryProgression] Cannot open %s" % STORY_PATH)
		return
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("[StoryProgression] JSON root must be an object")
		return

	for stage in parsed.get("stages", []):
		if stage is Dictionary:
			_stages.append(stage)
	for entry in parsed.get("intro_dialogue", []):
		if entry is Dictionary:
			_intro_dialogue.append(entry)

static func get_stages() -> Array[Dictionary]:
	_ensure_loaded()
	return _stages

static func get_intro_dialogue() -> Array[Dictionary]:
	_ensure_loaded()
	return _intro_dialogue

static func get_stage(index: int) -> Dictionary:
	_ensure_loaded()
	if index < 0 or index >= _stages.size():
		return {}
	return _stages[index]
