## MaterialDatabase.gd
## Loads and caches MaterialData entries from data/materials.json.
## Completely decoupled from ResourceSpawner so new materials only require JSON edits.
class_name MaterialDatabase
extends RefCounted

const MATERIALS_PATH: String = "res://data/materials.json"

static var _cache: Dictionary = {}       ## id -> MaterialData
static var _ordered: Array[MaterialData] = []

static func _ensure_loaded() -> void:
	if not _ordered.is_empty():
		return
	var file := FileAccess.open(MATERIALS_PATH, FileAccess.READ)
	if file == null:
		push_error("[MaterialDatabase] Cannot open %s" % MATERIALS_PATH)
		return
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("[MaterialDatabase] JSON root must be an object")
		return

	for entry in parsed.get("materials", []):
		if entry is Dictionary:
			var mat := MaterialData.from_dict(entry)
			if not mat.id.is_empty():
				_cache[mat.id] = mat
				_ordered.append(mat)

static func get_all() -> Array[MaterialData]:
	_ensure_loaded()
	return _ordered

static func get_by_id(id: String) -> MaterialData:
	_ensure_loaded()
	return _cache.get(id, null)
