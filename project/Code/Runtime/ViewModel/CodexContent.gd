extends RefCounted
## Read-only selection for the current catalogue. Old saves may keep their items.
const FOOTPRINT_ART = preload("res://PvE/Art/FootprintPresentation.gd")
const VERIFIED_SILHOUETTE_BAGS := [
	"bag_corner_satchel",
	"bag_guard_harness",
	"bag_herbal_tray",
	"bag_gear_sling",
	"bag_cross_brace",
]
const VERIFIED_CURRENT_ART := {
	"philosophers_kettle": "res://Art/Items/Exclusive/Sprites/Cauldron.png",
	"wildfire_alembic": "res://Art/Items/Exclusive/Sprites/Cauldron.png",
	"bag_hollow_ring": "res://Art/Items/Exclusive/Sprites/UtilityPouch.png",
	"bag_step_case": "res://Art/Items/Exclusive/Sprites/PuzzlebagZ.png",
	"bag_twin_wing": "res://Art/Items/Exclusive/Sprites/PuzzlebagS.png",
	"chain_blade": "res://Art/Items/Exclusive/Sprites/Chainsaw0.png",
	"counterweight": "res://Art/Items/Exclusive/Sprites/SirSand.png",
	"ember_phial": "res://Art/Items/Sprites/Flask4.png",
	"execution_anvil": "res://Art/Items/Exclusive/Sprites/Anvil.png",
	"iron_nail": "res://Art/Items/Sprites/WalrusTusk.png",
	"plague_retort": "res://Art/Items/Sprites/StrongPestilenceFlask_flask.png",
	"repair_kit": "res://Art/Items/Exclusive/Sprites/Wrench.png",
	"stamina_flask": "res://Art/Items/Sprites/Flask5.png",
	"stone_hammer": "res://Art/Items/Sprites/Hammer.png",
	"tonic_bottle": "res://Art/Items/Sprites/Flask1.png",
	"toxin_bottle": "res://Art/Items/Sprites/Flask2.png",
	"transfusion_tube": "res://Art/Items/Sprites/BloodAmulet.png",
	"twin_needles": "res://Art/Items/Exclusive/Sprites/ScissorSwords.png",
	"wooden_sword": "res://Art/Items/Sprites/WoodenSword.png",
}

var _flow: GameFlow
var _art_path: Callable
var _actual_art_path: Callable
var _rows: Dictionary = {}

func _init(flow: GameFlow, art_path: Callable, actual_art_path: Callable) -> void:
	_flow = flow
	_art_path = art_path
	_actual_art_path = actual_art_path

func rows(category: String) -> Array:
	if _rows.is_empty(): _build_index()
	return _rows[category]

func _build_index() -> void:
	var db = _flow.db
	var obtainable := {}
	var starter_bags := {}
	for role in db.release_catalog.get("selectable_characters", []):
		for loadout in db.starting_loadouts(role):
			obtainable[loadout.starting_bag_id] = true
			starter_bags[loadout.starting_bag_id] = true
			for id in db.list_values(loadout.starting_items):
				obtainable[id] = true
	_collect_run_pools(obtainable)
	for bag in db.rows("bags"):
		if obtainable.has(bag.id) and int(db.parse_params(bag.special_effect).get("shop_gem_on_enter", 0)) > 0:
			for id in _flow.shop_generator._shop_gem_pool(): obtainable[id] = true
			break

	# Reachable craft chains count even when some components lack current art.
	# The published book displays a recipe only when every card has current art.
	var ingredients := {}
	for row in db.rows("recipe_ingredients"):
		if not ingredients.has(row.recipe_id): ingredients[row.recipe_id] = []
		ingredients[row.recipe_id].append(row.item_id)
	var recipes: Array = db.rows("recipes").filter(func(row):
		return int(row.tier) <= 2 and int(row.chapter_min) <= 3 and ingredients.get(row.id, []).size() == 2)
	var reachable_recipes := {}
	var changed := true
	while changed:
		changed = false
		for recipe in recipes:
			if reachable_recipes.has(recipe.id): continue
			if not ingredients[recipe.id].all(func(id): return obtainable.has(id)): continue
			reachable_recipes[recipe.id] = true
			obtainable[recipe.result_item_id] = true
			changed = true

	var items: Array = db.rows("items").filter(func(item): return obtainable.has(item.id) and _has_art(item.id))
	var item_ids := {}
	for item in items: item_ids[item.id] = true
	var bags: Array = []
	for bag in db.rows("bags"):
		if (not obtainable.has(bag.id) and bag.id != "bag_portable_altar") or not _has_art(bag.id): continue
		if starter_bags.has(bag.id):
			bag["codex_starter"] = true
			if not db.release_contains("bags", bag.id): bag["availability"] = "starter"
		bags.append(bag)
	_rows = {"items": items, "bags": bags, "recipes": recipes.filter(func(row):
		return reachable_recipes.has(row.id) and item_ids.has(row.result_item_id) and ingredients[row.id].all(func(id): return item_ids.has(id)))}

func _has_art(id: String) -> bool:
	if id in VERIFIED_SILHOUETTE_BAGS:
		var silhouette := FOOTPRINT_ART.silhouette_path(id)
		if not silhouette.is_empty() and ResourceLoader.exists(silhouette, "Texture2D"):
			return true
	var path: String = _art_path.call(id)
	if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
		return true
	if not VERIFIED_CURRENT_ART.has(id):
		return false
	var actual: String = _actual_art_path.call(id)
	return actual == VERIFIED_CURRENT_ART[id] and ResourceLoader.exists(actual, "Texture2D")

func _collect_run_pools(obtainable: Dictionary) -> void:
	var db = _flow.db
	var pool_entries: Array = db.rows("reward_entries")
	var event_effects: Array = db.rows("event_choice_effects") + db.rows("rest_action_effects")
	var groups := {}
	for row in pool_entries + event_effects:
		var type := str(row.get("reward_type", row.get("effect_type", "")))
		var params: Dictionary = db.parse_params(row.params)
		if type == "specific_item":
			obtainable[str(params.get("item_id", ""))] = true
		elif type in ["item_pool", "bag_pool"]:
			var key := [type, row.params, int(row.get("act_min", 1)), int(row.get("act_max", 3))]
			groups[str(key)] = [type, params, key[2], key[3]]
	for role in db.release_catalog.get("selectable_characters", []):
		for act in range(1, 4):
			var run := {"character_id": role, "act": act, "content_track": db.release_catalog.id,
				"current_node": {"type": "elite_combat"}}
			for listing in _flow.shop_generator._eligible(run):
				obtainable[listing.id] = true
			for group in groups.values():
				if act < group[2] or act > group[3]: continue
				for id in _flow.rewards.content_pool(run, group[0], group[1]):
					obtainable[id] = true
