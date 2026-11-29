## CraftingManager.gd  (AutoLoad singleton)
## Validates recipe ingredients against InventoryManager, deducts materials,
## and places crafted objects into InventoryManager.crafted_items.
extends Node

signal craft_succeeded(object_id: String, result_item: String)
signal craft_failed(object_id: String, reason: String)

func _ready() -> void:
	print("[CraftingManager] Initialised (%d recipes loaded)" % RecipeDatabase.get_all().size())

func get_recipes() -> Array[RecipeData]:
	return RecipeDatabase.get_all()

func get_recipe(object_id: String) -> RecipeData:
	return RecipeDatabase.get_by_id(object_id)

func can_craft(object_id: String) -> bool:
	var recipe: RecipeData = RecipeDatabase.get_by_id(object_id)
	if recipe == null or recipe.object_id.is_empty() or recipe.result_quantity <= 0 or recipe.ingredients.is_empty():
		return false
	var inv: Node = _get_inventory()
	if inv == null:
		return false
	for mat_id in recipe.ingredients:
		var required: int = int(recipe.ingredients[mat_id])
		if str(mat_id).is_empty() or required <= 0 or not inv.has_item(str(mat_id), required):
			return false
	return true

func craft(object_id: String) -> bool:
	var recipe: RecipeData = RecipeDatabase.get_by_id(object_id)
	if recipe == null:
		craft_failed.emit(object_id, "Unknown recipe")
		return false

	var inv: Node = _get_inventory()
	if inv == null:
		craft_failed.emit(object_id, "InventoryManager unavailable")
		return false

	if not can_craft(object_id):
		craft_failed.emit(object_id, "Insufficient materials")
		return false

	if not inv.craft_item(recipe.ingredients, recipe.object_id, recipe.result_quantity):
		craft_failed.emit(object_id, "Inventory changed before crafting completed")
		return false
	craft_succeeded.emit(recipe.object_id, recipe.object_id)
	return true

func _get_inventory() -> Node:
	return get_node_or_null("/root/InventoryManager")
