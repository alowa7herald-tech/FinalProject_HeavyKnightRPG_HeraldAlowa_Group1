
extends Node

signal inventory_changed

var items: Array[Dictionary] = []

var equipped_weapon: Dictionary = {}
var equipped_shield: Dictionary = {}
var equipped_armor: Dictionary = {}


func add_item(item: Dictionary) -> bool:
	var item_name := str(item.get("name", "")).strip_edges()

	if item_name.is_empty():
		return false

	var item_type := str(item.get("type", "")).strip_edges().to_upper()
	var stackable := bool(item.get("stackable", false)) or item_type in ["CONSUMABLE", "MATERIAL"]
	var add_qty := maxi(1, int(item.get("count", 1)))

	if has_item(item_name):
		if not stackable:
			return false
		for existing in items:
			if str(existing.get("name", "")) == item_name:
				existing["count"] = int(existing.get("count", 1)) + add_qty
				inventory_changed.emit()
				SaveManager.save_game()
				return true
		return false

	var copy := item.duplicate(true)
	if stackable and not copy.has("count"):
		copy["count"] = add_qty
	items.append(copy)

	inventory_changed.emit()
	SaveManager.save_game()

	print("Inventory: Added ", item_name)

	return true


func add_loot_item(item_id: String, count: int = 1) -> void:
	var item_name := LootDrop.display_name(item_id)
	var is_potion := item_id == "health_potion"
	add_item({
		"id": item_id,
		"name": item_name,
		"type": "CONSUMABLE" if is_potion else "MATERIAL",
		"stackable": true,
		"count": count,
		"description": "Restores 45 HP when consumed (Press H or use from Inventory)." if is_potion else "Monster drop collected on your journey.",
	})


func remove_one(item_name: String) -> bool:
	for idx in items.size():
		if str(items[idx].get("name", "")) == item_name:
			var cur := int(items[idx].get("count", 1)) - 1
			if cur <= 0:
				items.remove_at(idx)
			else:
				items[idx]["count"] = cur
			inventory_changed.emit()
			SaveManager.save_game()
			return true
	return false


func get_item_count(item_name: String) -> int:
	for item in items:
		if str(item.get("name", "")) == item_name:
			return int(item.get("count", 1))
	return 0


func has_sword() -> bool:
	return has_item("Heavy Knight Sword") or not equipped_weapon.is_empty()


func has_shield() -> bool:
	return has_item("Heavy Knight Shield") or not equipped_shield.is_empty()


func has_item(item_name: String) -> bool:
	for item in items:
		if str(item.get("name", "")) == item_name:
			return true

	return false


func get_items() -> Array[Dictionary]:
	return items.duplicate(true)


func equip_item(item: Dictionary) -> bool:
	var item_name := str(item.get("name", ""))
	var item_type := str(item.get("type", "")).strip_edges().to_upper()

	if not has_item(item_name):
		print("Cannot equip: Item is not owned.")
		return false

	match item_type:
		"WEAPON":
			equipped_weapon = item.duplicate(true)

		"DEFENSE":
			equipped_shield = item.duplicate(true)

		"ARMOR":
			equipped_armor = item.duplicate(true)

		_:
			print("Cannot equip: Invalid item type: ", item_type)
			return false

	print("Equipped: ", item_name)

	inventory_changed.emit()
	SaveManager.save_game()

	return true


func unequip_item(item_type: String) -> bool:
	item_type = item_type.strip_edges().to_upper()

	match item_type:
		"WEAPON":
			if equipped_weapon.is_empty():
				return false
			equipped_weapon.clear()

		"DEFENSE":
			if equipped_shield.is_empty():
				return false
			equipped_shield.clear()

		"ARMOR":
			if equipped_armor.is_empty():
				return false
			equipped_armor.clear()

		_:
			print("Cannot unequip: Invalid item type: ", item_type)
			return false

	print("Unequipped: ", item_type)

	inventory_changed.emit()
	SaveManager.save_game()

	return true


func is_equipped(item_name: String) -> bool:
	return (
		str(equipped_weapon.get("name", "")) == item_name
		or str(equipped_shield.get("name", "")) == item_name
		or str(equipped_armor.get("name", "")) == item_name
	)
