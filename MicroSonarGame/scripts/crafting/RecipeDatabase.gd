## RecipeDatabase.gd
## Loads and caches RecipeData definitions from data/recipes.json.
class_name RecipeDatabase
extends RefCounted

const RECIPES_PATH: String = "res://data/recipes.json"

static var _cache: Dictionary = {}       ## object_id -> RecipeData
static var _ordered: Array[RecipeData] = []

static func _ensure_loaded() -> void:
	if not _ordered.is_empty():
		return
	var file := FileAccess.open(RECIPES_PATH, FileAccess.READ)
	if file == null:
		push_error("[RecipeDatabase] Cannot open %s" % RECIPES_PATH)
		return
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("[RecipeDatabase] JSON root must be an object")
		return

	for entry in parsed.get("recipes", []):
		if entry is Dictionary:
			var recipe := RecipeData.from_dict(entry)
			if not recipe.object_id.is_empty():
				_cache[recipe.object_id] = recipe
				_ordered.append(recipe)

static func get_all() -> Array[RecipeData]:
	_ensure_loaded()
	return _ordered

static func get_by_id(object_id: String) -> RecipeData:
	_ensure_loaded()
	return _cache.get(object_id, null)
