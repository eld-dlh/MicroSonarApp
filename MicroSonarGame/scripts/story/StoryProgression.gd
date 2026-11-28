## StoryProgression.gd
## Loads and caches continuous story stages from data/story.json.
class_name StoryProgression
extends RefCounted

const STORY_PATH: String = "res://data/story.json"

static var _stages: Array[Dictionary] = []

static func get_stages() -> Array[Dictionary]:
	if not _stages.is_empty():
		return _stages
	var file := FileAccess.open(STORY_PATH, FileAccess.READ)
	if file == null:
		push_error("[StoryProgression] Cannot open %s" % STORY_PATH)
		return _stages
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("[StoryProgression] JSON root must be an object")
		return _stages

	for stage in parsed.get("stages", []):
		if stage is Dictionary:
			_stages.append(stage)
	return _stages

static func get_stage(index: int) -> Dictionary:
	var stages: Array[Dictionary] = get_stages()
	if index < 0 or index >= stages.size():
		return {}
	return stages[index]
