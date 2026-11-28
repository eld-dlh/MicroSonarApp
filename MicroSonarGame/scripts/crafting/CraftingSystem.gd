## CraftingSystem.gd
## Stateless helper that validates and executes RecipeData against InventoryManager.
class_name CraftingSystem
extends RefCounted

func can_craft(recipe: RecipeData) -> bool:
	if recipe == null:
		return false
	for item_id in recipe.ingredients:
		if not InventoryManager.has_item(item_id, int(recipe.ingredients[item_id])):
			return false
	return true

func craft(recipe: RecipeData) -> bool:
	if not can_craft(recipe):
		return false
	for item_id in recipe.ingredients:
		InventoryManager.remove_item(item_id, int(recipe.ingredients[item_id]))
	InventoryManager.add_crafted_item(recipe.object_id, recipe.result_quantity)
	return true
