## MaterialData.gd
## Data-driven material definition loaded from data/materials.json.
## Holds identity, display metadata, icon path, and acoustic-profile spawn weights.
class_name MaterialData
extends Resource

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var icon_path: String = ""
@export var base_weight: float = 1.0
@export var min_quantity: int = 1
@export var max_quantity: int = 1
@export var profile_weights: Dictionary = {}   ## category -> multiplier (e.g. "REFLECTIVE": 3.0)

var _cached_icon: Texture2D = null

func get_icon() -> Texture2D:
	if _cached_icon == null and not icon_path.is_empty():
		_cached_icon = load(icon_path)
	return _cached_icon

func get_spawn_weight(category: String, confidence_score: float = 1.0) -> float:
	if category == "UNCERTAIN" or confidence_score < 0.40:
		var neutral_mult: float = float(profile_weights.get("UNCERTAIN", 1.0))
		return maxf(0.0, base_weight * neutral_mult)
	var mult: float = float(profile_weights.get(category, 1.0))
	# Blend toward neutral 1.0 multiplier when confidence is moderate
	var blended_mult: float = lerpf(1.0, mult, clampf(confidence_score, 0.0, 1.0))
	return maxf(0.0, base_weight * blended_mult)

static func from_dict(d: Dictionary) -> MaterialData:
	var m := MaterialData.new()
	m.id = str(d.get("id", ""))
	m.display_name = str(d.get("name", m.id))
	m.description = str(d.get("description", ""))
	m.icon_path = str(d.get("icon", ""))
	m.base_weight = float(d.get("base_weight", 1.0))
	m.min_quantity = int(d.get("min_quantity", 1))
	m.max_quantity = int(d.get("max_quantity", m.min_quantity))
	var pw: Variant = d.get("profile_weights", {})
	if pw is Dictionary:
		m.profile_weights = pw.duplicate()
	return m
