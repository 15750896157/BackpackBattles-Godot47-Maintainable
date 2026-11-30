extends Item

func addToInventory(_inventory, _occupiedCells: Array, _placedByPlayer: bool):
	super.addToInventory(_inventory, _occupiedCells, _placedByPlayer)
	if not Game.item_crafted.is_connected(onCraft):
		Game.item_crafted.connect(onCraft)

func removeFromInventory():
	super.removeFromInventory()
	# The PvE inventory shortcut skips the legacy removal callback.
	if pve_is_view():
		onRemoveFromInventory()

func onRemoveFromInventory():
	if Game.item_crafted.is_connected(onCraft):
		Game.item_crafted.disconnect(onCraft)

func onCraft(_itemDescriptor):
	var flame = ItemBook.generateItem("Flame")
	placeGeneratedItem(flame, inventory.getAdjacentCells(occupiedCells))

	activate(null, false)
	Game.saveRunState()

func canAffect(item):
	return item.isCrafted()

func canAffect_secondary(item):
	return item.isWeapon()

func onPreCombatStart():
	return load("res://Code/Runtime/Callbacks/Items/Exclusive/CallbacksA.gd").ForAnvil.onPreCombatStart(self)

func getRelatedItems():
	return [ItemBook.flameDescriptor]
