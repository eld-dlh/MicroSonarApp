## InventoryManager.gd  (AutoLoad singleton)
## Manages collected raw materials (items) and crafted objects (crafted_items)
## as separate categories, with JSON persistence across sessions.
extends Node

signal item_added(item_id: String, quantity: int)
signal item_removed(item_id: String, quantity: int)
signal crafted_item_added(object_id: String, quantity: int)
signal crafted_item_removed(object_id: String, quantity: int)
signal inventory_changed()

const DEFAULT_SAVE_PATH: String = "user://inventory_save.json"

var items: Dictionary = {}          ## material_id -> quantity
var crafted_items: Dictionary = {}  ## object_id -> quantity
var save_path: String = DEFAULT_SAVE_PATH
var auto_save: bool = true

func _ready() -> void:
	load_state()
	print("[InventoryManager] Initialised (materials=%d, crafted=%d)" % [items.size(), crafted_items.size()])

# ---------------------------------------------------------------------------
# Raw Materials
# ---------------------------------------------------------------------------

func add_item(item_id: String, quantity: int = 1) -> void:
	if quantity <= 0:
		return
	items[item_id] = int(items.get(item_id, 0)) + quantity
	item_added.emit(item_id, quantity)
	_on_modified()

func remove_item(item_id: String, quantity: int = 1) -> bool:
	if quantity <= 0:
		return true
	var current: int = int(items.get(item_id, 0))
	if current < quantity:
		return false
	items[item_id] = current - quantity
	if items[item_id] == 0:
		items.erase(item_id)
	item_removed.emit(item_id, quantity)
	_on_modified()
	return true

func has_item(item_id: String, quantity: int = 1) -> bool:
	return int(items.get(item_id, 0)) >= quantity

func get_quantity(item_id: String) -> int:
	return int(items.get(item_id, 0))

# ---------------------------------------------------------------------------
# Crafted Objects (separate inventory category)
# ---------------------------------------------------------------------------

func add_crafted_item(object_id: String, quantity: int = 1) -> void:
	if object_id.is_empty() or quantity <= 0:
		return
	crafted_items[object_id] = int(crafted_items.get(object_id, 0)) + quantity
	crafted_item_added.emit(object_id, quantity)
	_on_modified()

func remove_crafted_item(object_id: String, quantity: int = 1) -> bool:
	if quantity <= 0:
		return true
	var current: int = int(crafted_items.get(object_id, 0))
	if current < quantity:
		return false
	crafted_items[object_id] = current - quantity
	if crafted_items[object_id] == 0:
		crafted_items.erase(object_id)
	crafted_item_removed.emit(object_id, quantity)
	_on_modified()
	return true

func has_crafted_item(object_id: String, quantity: int = 1) -> bool:
	return int(crafted_items.get(object_id, 0)) >= quantity

func get_crafted_quantity(object_id: String) -> int:
	return int(crafted_items.get(object_id, 0))

## Validate and apply a complete recipe transaction. Inventory observers see
## the final state, and autosave runs once after both categories are updated.
func craft_item(ingredients: Dictionary, object_id: String, result_quantity: int) -> bool:
	if object_id.is_empty() or result_quantity <= 0 or ingredients.is_empty():
		return false
	for ingredient_id in ingredients:
		var item_id := str(ingredient_id)
		var required: int = int(ingredients[ingredient_id])
		if item_id.is_empty() or required <= 0 or get_quantity(item_id) < required:
			return false

	for ingredient_id in ingredients:
		var item_id := str(ingredient_id)
		var required: int = int(ingredients[ingredient_id])
		var remaining: int = get_quantity(item_id) - required
		if remaining == 0:
			items.erase(item_id)
		else:
			items[item_id] = remaining

	crafted_items[object_id] = get_crafted_quantity(object_id) + result_quantity
	for ingredient_id in ingredients:
		item_removed.emit(str(ingredient_id), int(ingredients[ingredient_id]))
	crafted_item_added.emit(object_id, result_quantity)
	_on_modified()
	return true

func clear_all(persist: bool = false) -> void:
	items.clear()
	crafted_items.clear()
	if persist:
		save_state()
	inventory_changed.emit()

# ---------------------------------------------------------------------------
# Persistence (user://inventory_save.json)
# ---------------------------------------------------------------------------

func save_state(path: String = save_path) -> bool:
	var payload: Dictionary = {
		"version": 1,
		"materials": items.duplicate(),
		"crafted_items": crafted_items.duplicate(),
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[InventoryManager] Cannot write save file: %s" % path)
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	return true

func load_state(path: String = save_path) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("[InventoryManager] Cannot read save file: %s" % path)
		return false
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_warning("[InventoryManager] Invalid save file JSON: %s" % path)
		return false

	items.clear()
	crafted_items.clear()

	var raw_mats: Variant = parsed.get("materials", {})
	if raw_mats is Dictionary:
		for k in raw_mats:
			var qty: int = int(raw_mats[k])
			if qty > 0:
				items[str(k)] = qty

	var raw_crafted: Variant = parsed.get("crafted_items", {})
	if raw_crafted is Dictionary:
		for k in raw_crafted:
			var qty: int = int(raw_crafted[k])
			if qty > 0:
				crafted_items[str(k)] = qty

	inventory_changed.emit()
	return true

func _on_modified() -> void:
	if auto_save:
		save_state()
	inventory_changed.emit()
