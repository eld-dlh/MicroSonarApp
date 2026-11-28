## RecipeData.gd
## Data-driven crafting recipe definition loaded from data/recipes.json.
class_name RecipeData
extends Resource

@export var object_id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var ingredients: Dictionary = {}   ## material_id -> required quantity (int)
@export var result_quantity: int = 1

static func from_dict(d: Dictionary) -> RecipeData:
	var r := RecipeData.new()
	r.object_id = str(d.get("object_id", d.get("recipe_id", "")))
	r.display_name = str(d.get("name", r.object_id))
	r.description = str(d.get("description", ""))
	r.result_quantity = int(d.get("result_quantity", 1))
	var raw_ing: Variant = d.get("ingredients", {})
	if raw_ing is Dictionary:
		for k in raw_ing:
			r.ingredients[str(k)] = int(raw_ing[k])
	return r
