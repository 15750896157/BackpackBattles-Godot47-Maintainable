extends Node

var checks = 0
var failures: Array = []
var details: Dictionary = {}
var output = "user://native-inventory-report.json"

func _ready():
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--qa-output="): output = argument.trim_prefix("--qa-output=")
	call_deferred("run_tests")

func frames(count: int = 4):
	for index in count: await get_tree().process_frame
	await preload("res://PvE/tests/LoadingBarrier.gd").wait_idle(get_tree())

func check(value: bool, label: String):
	checks += 1
	if not value: failures.append(label)

func transaction_state(value: Dictionary) -> Dictionary:
	var copy = value.duplicate(true)
	copy.erase("play_seconds")
	return copy

func uid_view(uid: String):
	for item in Game.PLAYER.INVENTORY.items + Game.STORAGEBOX.items:
		if str(item.get_meta("pve_uid", "")) == uid: return item
	return null

func run_tests():
	var started = Time.get_ticks_msec()
	while not Expedition.initialized:
		if Time.get_ticks_msec() - started > 90000: check(false, "native initialize timeout"); finish(); return
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	Game.sceneAnimation.play("StartOnTitle"); Game.sceneAnimation.advance(100)
	Game.state = Game.State.Title
	var loadout = "warrior_blades" if "--release-grid" in OS.get_cmdline_user_args() else "armorer_blades"
	check(Expedition.flow.new_run("armorer", loadout, "tutorial", 1337, true).ok, "fresh public new run: " + loadout)
	await frames()
	var route = -1
	for index in Expedition.flow.run.route_candidates.size():
		if str(Expedition.flow.run.route_candidates[index].type).ends_with("combat"): route = index; break
	if route < 0: route = 0
	check(Expedition.flow.choose_route(route).ok, "public route enters shop")
	await get_tree().create_timer(3.0).timeout
	await frames()
	check(Game.state == Game.State.Shop, "original native shop active")
	check(Expedition.tutorial_hint.visible and not Expedition.tutorial_hint.text.is_empty(), "fresh shop displays instructions before the first click")
	for index in Expedition.flow.run.shop.slots.size():
		var offer: Dictionary = Expedition.flow.run.shop.slots[index]
		var footprint: Label = Expedition.art.ui.price_badge(index).footprint
		var count: int = Expedition.flow.placement.local_cells(offer).size()
		check(footprint.visible and footprint.text.contains(str(count)), "shop reveals rule-backed footprint for offer " + str(index))
	Expedition.flow.skip_tutorial()
	await frames()
	await shot("01-original-background-and-fitted-shop")
	await check_grid_during_bag_drag()
	# Exercise the native renderer's real tooltip and spatial hint helpers.
	for native in Game.PLAYER.INVENTORY.items:
		Game.PLAYER.INVENTORY.getAffectedCells(native, Item.Affected.Primary)
		if not native.isBag():
			native.mouseEntered()
			native.gainFocus()
			await frames(2)
			await shot("03-original-item-tooltip")
			native.mouseExited()
			break
	var selected = -1
	var at: Dictionary = {}
	for index in Expedition.flow.run.shop.slots.size():
		var slot: Dictionary = Expedition.flow.run.shop.slots[index]
		if int(slot.price) > int(Expedition.flow.run.gold) or Expedition.flow.placement.is_bag({"definition_id": slot.definition_id}): continue
		var candidate = Expedition.flow.run.build.duplicate(true)
		var entry = {"uid": "preview_offer", "definition_id": slot.definition_id, "x": 0, "y": 0, "rotation": 0}
		var placed = Expedition.flow.placement.auto_place(candidate, entry)
		if placed.ok:
			selected = index
			at = Expedition.flow.placement.find(candidate, "preview_offer").entry
			break
	check(selected >= 0, "native affordable offer has legal target")
	if selected >= 0:
		var offer = Game.shopSceneNode.slots[selected]
		var item = offer.item
		var before = Expedition.flow.run.duplicate(true)
		var uid = "%s_%d" % [str(before.run_id), int(before.next_uid)]
		item.pickup()
		Game.PLAYER.INVENTORY.orientItem(item, Vector2(at.x, at.y), int(at.rotation) / 90)
		check(Expedition.bridge.preview(item).ok, "original hover is green at legal offer target")
		var result = item.drop()
		item.reactToDropResult(result)
		await frames(8)
		check(result == Item.DropResult.AddedToInventory, "original Item pickup/drop/react buys")
		check(int(Expedition.flow.run.gold) == int(before.gold) - int(before.shop.slots[selected].price), "native purchase charges once")
		check(Expedition.flow.placement.find(Expedition.flow.run.build, uid).get("layer", "") in ["items", "bags"], "native purchase canonical generated UID")
		check(uid_view(uid) == item, "render retains original purchased scene identity")
		check(Game.getGold() == int(Expedition.flow.run.gold), "native encoded gold synchronized")
		var committed = Expedition.flow.run.duplicate(true)
		item.pickup()
		Game.PLAYER.INVENTORY.orientItem(item, Vector2(-2, -2), 0)
		var invalid = item.drop()
		item.reactToDropResult(invalid)
		await frames(8)
		check(invalid == Item.DropResult.OutsideInventory, "invalid native drop ends at saved position")
		check(transaction_state(Expedition.flow.run) == transaction_state(committed), "invalid drop leaves full run and RNG unchanged")
		check(uid_view(uid) == item and item.placed, "invalid drop restores same native instance")
		check(item.getTranslatedName() == Expedition.t(Expedition.flow.placement.definition(at.definition_id).name_key), "original tooltip shows configured name")
		check(Expedition.flow.edit("undo").ok, "public undo reverts native transaction")
		await frames(8)
		check(int(Expedition.flow.run.gold) == int(before.gold) and Expedition.flow.placement.find(Expedition.flow.run.build, uid).is_empty(), "undo restores gold and removes UID")
		check(Expedition.flow.edit("redo").ok, "public redo native transaction")
		await frames(8)
		check(not Expedition.flow.placement.find(Expedition.flow.run.build, uid).is_empty(), "redo restores canonical UID")
	# Move the newly purchased original item through the real recovered storage.
	var stored_uid = "%s_%d" % [str(Expedition.flow.run.run_id), int(Expedition.flow.run.next_uid) - 1]
	var stored_item = uid_view(stored_uid)
	check(is_instance_valid(stored_item), "storage candidate exists")
	if is_instance_valid(stored_item):
		stored_item.pickup()
		stored_item.global_position += Game.STORAGEBOX.pve_slot_rect(0).get_center() - Expedition.bridge.drag_pointer(stored_item)
		var storage_result = stored_item.drop()
		stored_item.reactToDropResult(storage_result)
		await frames(8)
		check(storage_result == Item.DropResult.AddedToStorageBox, "original storage drag commits")
		check(Expedition.flow.placement.find(Expedition.flow.run.build, stored_uid).get("layer", "") == "storage", "canonical storage entry retained")
		check(stored_item in Game.STORAGEBOX.items and stored_item.ownerType == Item.Owner.PlayerStorageBox, "original storage displays same scene")
		check(Expedition.flow.edit("undo").ok, "storage undo is one transaction")
		await frames(8)
		check(Expedition.flow.placement.find(Expedition.flow.run.build, stored_uid).get("layer", "") == "items", "storage undo restores backpack")
	# Buy another real offer directly into storage; its full metadata is retained.
	var storage_offer = -1
	for index in Expedition.flow.run.shop.slots.size():
		var slot: Dictionary = Expedition.flow.run.shop.slots[index]
		if not slot.sold and int(slot.price) <= int(Expedition.flow.run.gold): storage_offer = index; break
	if storage_offer >= 0:
		var before_storage = Expedition.flow.run.duplicate(true)
		var uid = "%s_%d" % [str(before_storage.run_id), int(before_storage.next_uid)]
		var item = Game.shopSceneNode.slots[storage_offer].item
		item.pickup()
		item.global_position += Game.STORAGEBOX.pve_slot_rect(0).get_center() - Expedition.bridge.drag_pointer(item)
		var result = item.drop()
		item.reactToDropResult(result)
		await frames(8)
		var found = Expedition.flow.placement.find(Expedition.flow.run.build, uid)
		check(result == Item.DropResult.AddedToStorageBox and found.get("layer", "") == "storage", "native offer bought directly into storage")
		check(not found.is_empty() and int(found.entry.purchase_price) == int(before_storage.shop.slots[storage_offer].price) and int(found.entry.purchased_visit) == int(before_storage.visit), "direct storage preserves refund provenance")
		check(int(Expedition.flow.run.gold) == int(before_storage.gold) - int(before_storage.shop.slots[storage_offer].price), "direct storage charges once")
		check(Expedition.flow.edit("undo").ok, "direct storage purchase one undo")
		await frames(8)
		check(transaction_state(Expedition.flow.run) == transaction_state(before_storage), "direct storage undo restores full run")
	# Translation and clockwise rotation transform the whole recovered bag group.
	var bag: Dictionary = Expedition.flow.run.build.bags[0]
	var initial = Expedition.flow.run.duplicate(true)
	var move = Expedition.flow.move_bag_with_contents(str(bag.uid), {"x": int(bag.x) + 1, "y": int(bag.y), "rotation": int(bag.rotation)})
	check(move.ok, "filled bag group legal translation")
	await frames(8)
	var moved_bag = Expedition.flow.placement.find(Expedition.flow.run.build, str(bag.uid)).entry
	check(int(moved_bag.x) == int(bag.x) + 1 and Expedition.flow.placement.validate(Expedition.flow.run.build).ok, "group canonical geometry valid")
	check(Expedition.flow.edit("undo").ok, "group translation is one undo")
	await frames(8)
	check(transaction_state(Expedition.flow.run) == transaction_state(initial), "group undo restores entire run")
	var rotation = Expedition.flow.move_bag_with_contents(str(bag.uid), {"x": int(bag.x), "y": int(bag.y), "rotation": 90})
	check(rotation.ok, "filled bag legal rotation")
	await frames(8)
	check(Expedition.flow.placement.validate(Expedition.flow.run.build).ok, "rotation normalizes all child origins")
	var before_failure = Expedition.flow.run.duplicate(true)
	check(not Expedition.flow.move_bag_with_contents(str(bag.uid), {"x": 8, "y": 6, "rotation": 90}).ok, "group out of bounds rejected")
	check(transaction_state(Expedition.flow.run) == transaction_state(before_failure), "group failure preserves complete transaction")
	var large_textures: Array = []
	for node in all_nodes(Game.mainNode):
		if node is Sprite2D and node.texture != null and maxf(node.texture.get_size().x, node.texture.get_size().y) > 500:
			var ancestor = node
			while ancestor != null and not ancestor is Item: ancestor = ancestor.get_parent()
			large_textures.append({"node": str(node.get_path()), "texture": node.texture.resource_path, "size": str(node.texture.get_size()), "item": str(ancestor.descriptor.identifier) if ancestor != null else "", "pve": str(ancestor.get_meta("pve_definition_id", "")) if ancestor != null else "", "visible": node.is_visible_in_tree(), "sprite_scale": str(node.global_scale)})
	await shot("02-fitted-bag-rotation")
	await check_desktop_sell_release()
	details = {"large_textures": large_textures, "native_items": Game.PLAYER.INVENTORY.items.size(), "native_gold": Game.getGold(), "model_gold": Expedition.flow.run.gold}
	await check_drop_swap_preview()
	await check_storage_drop_exact_slot()
	await check_recipe_material_sale_confirmation()
	await check_left_drag_selection_members()
	finish()

func check_storage_drop_exact_slot():
	var flow = Expedition.flow
	var inventory = Game.PLAYER.INVENTORY
	var storage = Game.STORAGEBOX
	var item = uid_view("swap_knife")
	check(is_instance_valid(item), "storage slot fixture has a placed item")
	if not is_instance_valid(item): return
	var slot_two: Rect2 = storage.pve_slot_rect(1)
	var point := slot_two.get_center()
	var fixture: Dictionary = flow.run.build.duplicate(true)
	item.pickup()
	var preview: Dictionary = Expedition.bridge.drag_target_preview(item, point)
	check(preview.ok and preview.slot == 1 and flow.run.build == fixture, "green preview selects slot 2 without changing the build")
	var outcome: int = Expedition.bridge.drop_item(item, point)
	item.reactToDropResult(outcome)
	await frames()
	var uid := "swap_knife"
	var slots: Dictionary = flow.placement.storage_positions(flow.run.build)
	check(outcome == Item.DropResult.AddedToStorageBox and slots.size() == 1 and slots.get(uid, -1) == 1, "drop uses slot 2 when slot 1 is empty")
	var stored = uid_view(uid)
	if is_instance_valid(stored):
		var center: Vector2 = stored.to_global(Vector2(stored.get_meta("pve_anchor")) + Vector2(stored.get_meta("pve_size")) * 0.5)
		check(slot_two.has_point(center), "stored item stays visibly in slot 2")
	var on_disk: Dictionary = flow.saves.load_save("run")
	check(on_disk.ok and flow.placement.storage_positions(on_disk.data.build).get(uid,-1) == 1, "slot 2 survives serialization")
	var incoming = uid_view("swap_target")
	incoming.pickup()
	var invalid: Dictionary = Expedition.bridge.drag_target_preview(incoming, point)
	check(not invalid.ok, "occupied slot 2 is invalid while slot 1 is empty")
	var reject: int = Expedition.bridge.drop_item(incoming, point)
	incoming.reactToDropResult(reject)
	await frames()
	check(reject == Item.DropResult.OutsideInventory and flow.placement.storage_positions(flow.run.build) == slots, "rejecting occupied slot does not spill into slot 1")
	var legacy: Dictionary = flow.run.build.duplicate(true)
	legacy.storage[0].erase("storage_slot")
	check(flow.placement.validate(legacy).ok and flow.placement.storage_positions(legacy).get(uid, -1) == 0, "legacy storage resolves by original list order")
	flow.run.build.storage_capacity = 4
	incoming.pickup()
	var targets: Array = storage.get_meta("art_storage_slots")
	var fourth: Vector2 = Rect2(targets[3]).get_center()
	var gap: Vector2 = Vector2((Rect2(targets[2]).end.x + Rect2(targets[3]).position.x) * 0.5, fourth.y)
	var stock: Dictionary = flow.run.build.duplicate(true)
	var fourth_preview: Dictionary = Expedition.bridge.drag_target_preview(incoming, fourth)
	check(fourth_preview.ok and fourth_preview.slot == 3, "fourth slot is valid at capacity four")
	check(Expedition.bridge.drag_target_preview(incoming, gap).is_empty(), "gap between storage slots is not a target")
	var four_drop: int = Expedition.bridge.drop_item(incoming, fourth)
	incoming.reactToDropResult(four_drop)
	await frames()
	check(four_drop == Item.DropResult.AddedToStorageBox and flow.placement.storage_positions(flow.run.build).get("swap_target", -1) == 3, "fourth slot receives the dropped item")
	check(flow.edit("undo").ok and flow.run.build == stock, "fourth slot drop is undoable")
	await frames()
	var shop_item = null
	for offer in Game.shopSceneNode.slots:
		if is_instance_valid(offer.item):
			shop_item = offer.item
			break
	check(shop_item != null, "sale rejection fixture has a shop offer")
	if shop_item != null:
		var shop_sale: Dictionary = Expedition.bridge.drag_target_preview(shop_item, Game.SELLBOX.rect.get_center())
		check(shop_sale.kind == "sell" and not shop_sale.ok, "unbought shop offer cannot be sold")
	stored = uid_view(uid)
	if not is_instance_valid(stored):
		check(false, "stored item still present after undo")
		return
	var price: int = Expedition.bridge.sell_price(stored)
	var gold: int = flow.run.gold
	var sell_point: Vector2 = Game.SELLBOX.rect.get_center()
	stored.pickup()
	var sale: Dictionary = Expedition.bridge.drag_target_preview(stored, sell_point)
	check(sale.ok and sale.kind == "sell" and flow.run.gold == gold and flow.placement.storage_positions(flow.run.build) == slots, "sale preview is valid without mutating gold or storage")
	var sold: int = Expedition.bridge.drop_item(stored, sell_point)
	stored.reactToDropResult(sold)
	await frames()
	check(sold == Item.DropResult.Sold and int(flow.run.gold) == gold + price and flow.placement.find(flow.run.build, uid).is_empty(), "sale commits once")


func check_recipe_material_sale_confirmation():
	var flow = Expedition.flow
	var fixture := {
		"width": 9, "height": 7, "storage": [], "storage_capacity": 2,
		"bags": [{"uid": "recipe_bag", "definition_id": "bag_canvas_frame", "x": 2, "y": 2, "rotation": 0}],
		"items": [
			{"uid": "recipe_knife", "definition_id": "utility_knife", "x": 2, "y": 3, "rotation": 0},
			{"uid": "recipe_stone", "definition_id": "sharpening_stone", "x": 3, "y": 3, "rotation": 0},
		],
	}
	flow.run.build = fixture
	await Expedition.bridge.render_build(Game.PLAYER, fixture, Item.Owner.PlayerInventory)
	await frames()
	var before: Dictionary = flow.run.duplicate(true)
	var sell_point: Vector2 = Game.SELLBOX.rect.get_center()
	var price := 0
	for confirm_sale in [false, true]:
		var item = uid_view("recipe_knife")
		check(is_instance_valid(item), "recipe sale fixture has its protected knife")
		if not is_instance_valid(item): return
		price = Expedition.bridge.sell_price(item)
		item.pickup()
		var preview: Dictionary = Expedition.bridge.drag_target_preview(item, sell_point)
		check(not preview.ok and preview.error == "confirm_sell_recipe_material", "protected sale requires confirmation")
		var outcome: int = Expedition.bridge.drop_item(item, sell_point)
		item.reactToDropResult(outcome)
		await frames()
		var dialog = Expedition.get_node_or_null("RecipeMaterialSaleConfirmation")
		check(dialog != null and dialog.visible and outcome == Item.DropResult.OutsideInventory and transaction_state(flow.run) == transaction_state(before), "protected drop presents a confirmation and retains item and gold")
		if dialog == null: return
		if confirm_sale:
			dialog.get_ok_button().pressed.emit()
		else:
			dialog.get_cancel_button().pressed.emit()
		await frames()
		if not confirm_sale: check(transaction_state(flow.run) == transaction_state(before), "cancel keeps the protected item and gold")
	check(int(flow.run.gold) == int(before.gold) + price and flow.placement.find(flow.run.build, "recipe_knife").is_empty(), "confirmed material sale commits exactly once")

func check_left_drag_selection_members():
	var flow = Expedition.flow
	var inventory = Game.PLAYER.INVENTORY
	var selector = Game.selectionBox
	var fixture := {
		"width": 9, "height": 7, "storage": [], "storage_capacity": 2,
		"bags": [
			{"uid": "left_bag", "definition_id": "bag_canvas_frame", "x": 0, "y": 0, "rotation": 0},
			{"uid": "right_bag", "definition_id": "bag_canvas_frame", "x": 3, "y": 0, "rotation": 0},
		],
		"items": [
			{"uid": "left_knife", "definition_id": "utility_knife", "x": 0, "y": 1, "rotation": 0},
			{"uid": "right_knife", "definition_id": "utility_knife", "x": 3, "y": 1, "rotation": 0},
		],
	}
	flow.run.build = fixture
	await Expedition.bridge.render_build(Game.PLAYER, fixture, Item.Owner.PlayerInventory)
	await frames()
	for scenario in [
		{"label": "left items only", "button": MOUSE_BUTTON_LEFT, "selected": ["left_knife", "right_knife"], "size": 2},
		{"label": "left mixed with an item already in its bag", "button": MOUSE_BUTTON_LEFT, "selected": ["left_bag", "left_knife", "right_knife"], "size": 3},
		{"label": "left two bags and two explicit items", "button": MOUSE_BUTTON_LEFT, "selected": ["left_bag", "left_knife", "right_bag", "right_knife"], "size": 4},
		{"label": "right items only", "button": MOUSE_BUTTON_RIGHT, "selected": ["left_bag", "left_knife", "right_bag", "right_knife"], "size": 2},
	]:
		var label: String = scenario.label
		selector.withoutBags = scenario.button == MOUSE_BUTTON_RIGHT
		selector.startedWithLeftClick = not selector.withoutBags
		selector.startSelecting()
		selector.startFrame -= 4
		for uid in scenario.selected:
			var item = uid_view(uid)
			if is_instance_valid(item) and selector.canPickFromInventory(item):
				selector.selectedInventoryItems.append(item)
		InputBlocker.restoreAllControls(InputBlocker.Source.BoxSelect)
		var release := InputEventMouseButton.new()
		release.button_index = scenario.button
		release.pressed = false
		selector._unhandled_input(release)
		var lead = Game.draggedItem
		check(is_instance_valid(lead), label + " begins native group drag")
		if not is_instance_valid(lead):
			selector.cancel()
			return
		var ids: Array = Expedition.bridge._dragged_member_ids(lead)
		ids.append(str(lead.get_meta("pve_uid")))
		check(ids.size() == int(scenario.size) and Util.filterDuplicates(ids).size() == ids.size(), label + " carries each expected item once")
		check(not ids.has("left_bag") and not ids.has("right_bag") if scenario.button == MOUSE_BUTTON_RIGHT else ids.has("left_knife") and ids.has("right_knife"), label + " includes the correct types")
		var before: Dictionary = flow.run.build.duplicate(true)
		var legal: bool = scenario.size == 4
		var lead_entry: Dictionary = flow.placement.find(before, str(lead.get_meta("pve_uid"))).entry
		var destination := Vector2(lead_entry.x, int(lead_entry.y) + 2) if legal else Vector2(8, 6)
		inventory.orientItem(lead, destination, 0)
		inventory.previewItem(lead)
		var result: int = lead.drop()
		lead.reactToDropResult(result)
		await frames()
		if legal:
			var moved: Dictionary = flow.run.build.duplicate(true)
			for uid in ids:
				var start: Dictionary = flow.placement.find(before, uid).entry
				var end: Dictionary = flow.placement.find(moved, uid).entry
				check(int(end.x) == int(start.x) and int(end.y) == int(start.y) + 2, label + " moves " + uid + " once")
			check(result == Item.DropResult.AddedToInventory and inventory.curHovered.is_empty(), label + " completes and clears highlights")
			check(flow.edit("undo").ok and flow.run.build == before, label + " undo restores entire group")
			check(flow.edit("redo").ok and flow.run.build == moved, label + " redo moves entire group")
			check(flow.edit("undo").ok, label + " restores fixture for the next case")
			await frames()
		else:
			check(result == Item.DropResult.OutsideInventory and flow.run.build == before and inventory.curHovered.is_empty(), label + " rejects the illegal landing as a group and clears highlights")

func check_drop_swap_preview():
	var flow = Expedition.flow
	var inventory = Game.PLAYER.INVENTORY
	var fixture := {
		"width": 9, "height": 7, "storage": [], "storage_capacity": 2,
		"bags": [{"uid": "swap_bag", "definition_id": "bag_canvas_frame", "x": 2, "y": 2, "rotation": 0}],
		"items": [
			{"uid": "swap_knife", "definition_id": "utility_knife", "x": 2, "y": 3, "rotation": 0},
			{"uid": "swap_target", "definition_id": "utility_knife", "x": 3, "y": 3, "rotation": 0},
			{"uid": "swap_hammer", "definition_id": "stone_hammer", "x": 2, "y": 4, "rotation": 0},
		],
	}
	flow.run.build = fixture
	await Expedition.bridge.render_build(Game.PLAYER, fixture, Item.Owner.PlayerInventory)
	await frames()
	var hint: Label = inventory.get_node_or_null("SuppliedHover/SwapHint")
	check(hint != null, "bag board provides a swap hint")
	if hint == null: return
	var scenarios := [
		{"cell": Vector2(3, 3), "kind": "swap", "success": true},
		{"cell": Vector2(4, 3), "kind": "place", "success": true},
		{"cell": Vector2(4, 4), "kind": "blocked exchange", "success": false},
		{"cell": Vector2(5, 3), "kind": "unsupported cell", "success": false},
	]
	for scenario in scenarios:
		var knife = uid_view("swap_knife")
		check(is_instance_valid(knife), "drag source exists: " + scenario.kind)
		if not is_instance_valid(knife): return
		var before: Dictionary = flow.run.build.duplicate(true)
		knife.pickup()
		inventory.orientItem(knife, scenario.cell, 0)
		inventory.previewItem(knife)
		var preview: Dictionary = Expedition.bridge.preview(knife)
		check(preview.ok == scenario.success, "preview validity: " + scenario.kind)
		check(hint.visible == (scenario.kind == "swap"), "swap label visibility: " + scenario.kind)
		var outcome = knife.drop()
		knife.reactToDropResult(outcome)
		var entry: Dictionary = flow.placement.find(flow.run.build, "swap_knife").entry
		if scenario.success:
			check(outcome == Item.DropResult.AddedToInventory and Vector2(entry.x, entry.y) == scenario.cell, "drop completes: " + scenario.kind)
		else:
			check(outcome == Item.DropResult.OutsideInventory and flow.run.build == before, "invalid drop keeps both items at their original positions: " + scenario.kind)
			check(Expedition.bridge.target_origin(knife) == Vector2i(entry.x, entry.y), "rejected item visibly returns to its original grid cell")
		if scenario.kind == "swap":
			var target: Dictionary = flow.placement.find(flow.run.build, "swap_target").entry
			check(preview.get("swap_uid", "") == "swap_target" and Vector2(target.x, target.y) == Vector2(2, 3), "swap preview names the other item and both positions are exchanged")
		await frames()
		check(not hint.visible and inventory.curHovered.is_empty(), "drop clears the swap hint and hovered cells: " + scenario.kind)

func check_desktop_sell_release():
	var item = Game.PLAYER.INVENTORY.items.filter(func(candidate): return not candidate.isBag())[0]
	var uid: String = item.get_meta("pve_uid")
	var price: int = Expedition.bridge.sell_price(item)
	var gold: int = Expedition.flow.run.gold
	var start: Vector2 = get_viewport().get_canvas_transform() * item.global_position
	var finish_at: Vector2 = get_viewport().get_canvas_transform() * Game.SELLBOX.rect.get_center()
	item.gainFocus()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = start
	item._input(press)
	check(Game.draggedItem == item, "desktop sale fixture takes item under mouse")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = finish_at
	item._input(release)
	check(Game.draggedItem == null, "desktop drag releases even when press and release are in one frame")
	check(Expedition.flow.placement.find(Expedition.flow.run.build, uid).is_empty() and int(Expedition.flow.run.gold) == gold + price, "desktop drag onto sell sign sells exactly once on release")
	if Game.draggedItem == item: Expedition.bridge.cancel_drag(item)
	await frames(8)


func check_grid_during_bag_drag():
	var inventory = Game.PLAYER.INVENTORY
	var board: Node2D = inventory.get_node("SuppliedGrid")
	var hover: Node2D = inventory.get_node("SuppliedHover")
	var entries: Array = Expedition.flow.run.build.bags
	check(entries.size() == 1, "drag regression starts with one backpack")
	if entries.size() != 1: return
	var entry: Dictionary = entries[0]
	var bag = uid_view(str(entry.uid))
	check(is_instance_valid(bag), "drag regression finds the native backpack")
	if not is_instance_valid(bag): return
	var resting_depth := board.z_index
	var resting_transform := board.global_transform
	var resting_bag_position: Vector2 = bag.global_position
	bag.pickup(Item.PickupType.Grabbed)
	Expedition.art._layout_shop()
	check(Game.draggedItem == bag and inventory.getItems().is_empty(), "whole backpack is lifted with all its contents")
	check(board.is_visible_in_tree() and board.global_transform.is_equal_approx(resting_transform), "all base grid cells remain fixed while the backpack is held")
	check(board.z_index == resting_depth, "base grid does not drop behind the backdrop while the whole backpack is held")
	inventory.orientItem(bag, Vector2(entry.x, entry.y) + Vector2.RIGHT, int(entry.rotation) / 90)
	inventory.previewItem(bag)
	check(not bag.global_position.is_equal_approx(resting_bag_position) and board.global_transform.is_equal_approx(resting_transform), "backpack moves independently of the grid")
	var legal_hover = false
	for cell in inventory.curHovered:
		if inventory.tilemap.get_cell_source_id(0, Vector2i(cell)) == inventory.Tile.HoveredOK_Bag:
			legal_hover = true
			break
	check(hover.is_visible_in_tree() and legal_hover, "bag drag keeps the independent valid drop highlight")
	var was_processing: bool = bag.is_processing()
	bag.set_process(false)
	await shot("05-backpack-drag-keeps-base-grid")
	bag.set_process(was_processing)
	inventory.orientItem(bag, Vector2(entry.x, entry.y), int(entry.rotation) / 90)
	var result = bag.drop()
	bag.reactToDropResult(result)
	await frames(8)
	check(Game.draggedItem == null and inventory.get_node("SuppliedGrid") == board, "drop retains the same fixed grid node")

func shot(name: String):
	if DisplayServer.get_name() == "headless": return
	var path = ProjectSettings.globalize_path(output.get_base_dir().path_join("inventory-images"))
	DirAccess.make_dir_recursive_absolute(path)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path.path_join(name + ".png"))

func all_nodes(parent: Node) -> Array:
	var nodes: Array = [parent]
	for child in parent.get_children(): nodes.append_array(all_nodes(child))
	return nodes

func finish():
	var report = {"checks": checks, "failures": failures, "details": details, "engine": Engine.get_version_info().string, "scope": "original Main.tscn + real Item.pickup/drop/reactToDropResult; no injected currency or health"}
	var file = FileAccess.open(output, FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(report, "  ")); file.close()
	print("NATIVE_INVENTORY_QA " + JSON.stringify(report))
	Game._begin_shutdown()
	await AssetStream.drain()
	await get_tree().create_timer(0.12, true, false, true).timeout
	get_tree().call_deferred("quit", 0 if failures.is_empty() else 1)
