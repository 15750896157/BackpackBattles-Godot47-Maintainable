extends ViewModel
## Catalogue snapshots use the same discovery, release and crafting services as the run.
const CONTENT = preload("res://Code/Runtime/ViewModel/CodexContent.gd")
const PAGE_SIZE := 4
const RECORD_PAGE_SIZE := 6
const HERO_BOOK_ORDER := {"archer": 0, "alchemist": 1, "armorer": 2}

static func page_size_for(category: String) -> int:
	return 5 if category == "bags" else PAGE_SIZE
var _flow: GameFlow
var _rules
var _translate: Callable
var _words: Callable
var _describe: Callable
var _tag: Callable
var _candidates: Callable
var _content
var _pools: Array[String] = []
var _ingredients_by_recipe := {}

func _init(flow: GameFlow, rules, translate: Callable, words: Callable,
		describe: Callable, tag: Callable, candidates: Callable, art_path: Callable, actual_art_path: Callable) -> void:
	_flow = flow
	_rules = rules
	_translate = translate
	_words = words
	_describe = describe
	_tag = tag
	_candidates = candidates
	_content = CONTENT.new(flow, art_path, actual_art_path)
	for row in flow.db.rows("recipe_ingredients"):
		if not _ingredients_by_recipe.has(row.recipe_id):
			var ids: Array[String] = []
			_ingredients_by_recipe[row.recipe_id] = ids
		_ingredients_by_recipe[row.recipe_id].append(str(row.item_id))

func _owner_pools() -> Array[String]:
	if _pools.is_empty():
		var represented := {}
		for row in _content.rows("items"):
			represented[str(row.get("owner_pool", "public"))] = true
		_pools = ["all", "public"]
		var selectable: Array = _flow.db.release_catalog.get("selectable_characters", [])
		var role_order := ["armorer", "archer", "alchemist"]
		for role in selectable:
			if role not in role_order:
				role_order.append(role)
		for role in role_order:
			if role in selectable and represented.has(role):
				_pools.append(role)
	return _pools.duplicate()

func snapshot() -> Dictionary:
	var active := not _flow.run.is_empty() and _flow.screen_state != "MAIN_MENU"
	var legacy: bool = active and not _flow.db.release_run(_flow.run)
	return {
		"active": active,
		"legacy": legacy,
		"can_craft": active and _flow.screen_state == "SHOP_PREPARE",
		"pools": _owner_pools(),
		"tags": ["all"] + _flow.db.rows("tags").map(func(row): return row.id),
	}

func catalogue(category: String, filters: Dictionary, requested_page: int,
		selection: String, requested_recipe: String) -> Dictionary:
	var context := snapshot()
	var profile: Dictionary = _flow.profile_service.profile
	var source: Array = []
	match category:
		"items", "bags", "recipes":
			source = _content.rows(category)
		"enemies":
			source = _flow.db.rows("enemy_builds") + _flow.db.rows("bosses")
		_:
			source = _flow.db.rows(category)
	if category == "characters":
		source = _flow.db.rows("characters").duplicate()
		source.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var left: int = HERO_BOOK_ORDER.get(a.id, HERO_BOOK_ORDER.size())
			var right: int = HERO_BOOK_ORDER.get(b.id, HERO_BOOK_ORDER.size())
			return left < right if left != right else str(a.id) < str(b.id))
	var available := {}
	if context.can_craft and category == "recipes":
		for candidate: Dictionary in _candidates.call():
			available[candidate.recipe_id] = candidate
	var source_counts := {"all":0,"starter":0,"shop":0,"boss_reward":0}
	var matches: Array[Dictionary] = []
	var tag_field := "threat_tags" if category == "enemies" else "exclusive_tags" if category == "characters" else "tags"
	var enemy_level := str(filters.get("enemy_level", "all"))
	var hero := str(filters.get("hero", "all"))
	var options := {"levels": ["all"], "heroes": ["all"], "tags": ["all"]}
	var query := str(filters.query).to_lower()
	var pool: String = filters.pool if filters.pool in context.pools else "all"
	for data: Dictionary in source:
		var id := str(data.get("result_item_id", data.id)) if category == "recipes" else str(data.id)
		var definition: Dictionary = data if category in ["enemies","characters"] else _flow.placement.definition(id)
		var title: String = _translate.call(definition.get("name_key", id))
		var tags: Array = _flow.db.list_values(definition.get(tag_field, ""))
		var level := "boss" if data.has("persistent_rule_id") else str(data.get("tier", 1))
		if category == "enemies" and level not in options.levels:
			options.levels.append(level)
		if category == "characters":
			options.heroes.append(id)
		for tag in tags:
			if tag not in options.tags:
				options.tags.append(tag)
		var known: bool = category == "characters" or (data.id in profile.recipes if category == "recipes" else data.id in profile.seen_enemies if category == "enemies" else data.id in profile.seen_items)
		if filters.seen and not known:
			continue
		if filters.available and not available.has(data.id):
			continue
		if pool != "all" and str(definition.get("owner_pool", "public")) != pool:
			continue
		if filters.rarity != "all" and str(definition.get("rarity", "common")) != filters.rarity:
			continue
		if category == "enemies" and enemy_level != "all" and enemy_level != level:
			continue
		if category == "characters" and hero != "all" and hero != id:
			continue
		if filters.tag != "all" and filters.tag not in tags:
			continue
		if not query.is_empty():
			if not known:
				continue
			var searchable := title + " " + str(definition.get(tag_field, ""))
			if category == "recipes":
				for ingredient: String in _ingredients_by_recipe.get(data.id, []):
					var material: Dictionary = _flow.placement.definition(ingredient)
					searchable += " " + str(_translate.call(material.get("name_key", ingredient)))
			if not searchable.to_lower().contains(query):
				continue
		if category == "bags":
			var sources := ["all"]
			if data.get("codex_starter", false) or data.availability == "starter": sources.append("starter")
			if data.availability in ["shop","boss_reward"]: sources.append(data.availability)
			for key in sources: source_counts[key] += 1
			if filters.get("bag_source","all") not in sources: continue
		matches.append({
			"data": data, "definition": definition, "id": id, "known": known,
			"title": title if known or (filters.available and available.has(data.id)) else _words.call("未发现", "Unknown"),
			"candidate": available.get(data.id, {}),
		})
	var page_size := page_size_for(category)
	var count := maxi(1, ceili(matches.size() / float(page_size)))
	var page := clampi(requested_page, 0, count - 1)
	var selected := {}
	if category == "recipes" and not requested_recipe.is_empty():
		for index in matches.size():
			if matches[index].data.id == requested_recipe:
				page = index / page_size
				selected = matches[index]
				break
		if selected.is_empty():
			page = 0
			selection = ""
	var visible := matches.slice(page * page_size, (page + 1) * page_size)
	for entry in visible:
		if selected.is_empty() and entry.id == selection:
			selected = entry
			break
	if selected.is_empty() and not visible.is_empty():
		selected = visible[0]
	options["bag_sources"] = source_counts
	return {"matches": matches, "visible": visible, "selected": selected, "page": page, "count": count, "pool": pool, "options": options}

func subtitle(category: String, entry: Dictionary) -> String:
	if not entry.known:
		return _words.call("探索远征以记录", "Discover on an expedition")
	if category == "enemies":
		return _words.call("敌方构筑与能力", "Enemy build & abilities")
	if category == "characters":
		return _words.call("可选英雄", "Playable hero") if entry.id in _flow.db.release_catalog.characters else _words.call("旧版角色", "Legacy hero")
	return _translate.call("rarity." + str(entry.definition.get("rarity", "common")) + ".name") + "  ·  " + str(_cells(entry.id, 0).size()) + _words.call(" 格", " cells")

func detail(category: String, entry: Dictionary, rotation: int) -> Dictionary:
	var definition: Dictionary = entry.definition
	var cells := _cells(entry.id, rotation)
	var info: String = _words.call("占用 %d 格", "Occupies %d cells") % cells.size()
	if entry.known:
		info = _translate.call("rarity." + str(definition.get("rarity", "common")) + ".name") + " · " + info + " · " + _words.call("基础价格：", "Base price: ") + str(definition.get("base_price", 0))
	var ingredients: Array[String] = []
	if category == "recipes":
		ingredients = recipe_ingredients(entry)
	var description: String
	if entry.known:
		description = _describe.call(entry.id)
	else:
		var terms: Array[String] = []
		for id in ingredients:
			var tags: Array = _flow.db.list_values(_flow.placement.definition(id).get("tags", ""))
			terms.append(_tag.call(str(tags[0])) if not tags.is_empty() else "?")
		description = " + ".join(terms) + " → ?" if not terms.is_empty() else _words.call("发现后解锁完整记录", "Discover to reveal the full record")
	var effect_preview := {"cells": {}, "contextual": false}
	var special_cells: Array = []
	if category == "bags":
		var bag := {"uid": "codex-preview", "definition_id": entry.id, "x": 0, "y": 0, "rotation": rotation}
		special_cells = _flow.spatial.special_cells({"bags": [bag]})
		for special in special_cells:
			effect_preview.cells[special.cell] = {"area": true}
	elif category == "items":
		effect_preview = _effect_cells(entry.id, rotation, cells)
	var weapon_pack_cell: Dictionary = special_cells[0] if entry.id == "bag_release_weapon" and not special_cells.is_empty() else {}
	return {
		"info": info, "description": description, "ingredients": ingredients,
		"cells": cells, "base_cells": _cells(entry.id, 0),
		"effects": effect_preview.cells, "contextual_effect": effect_preview.contextual, "bag_special": weapon_pack_cell,
	}

func recipe_ingredients(entry: Dictionary) -> Array[String]:
	var recipe_id := str(entry.candidate.get("recipe_id", entry.data.id))
	var ingredients: Array[String] = []
	ingredients.assign(_ingredients_by_recipe.get(recipe_id, []))
	return ingredients

func _cells(id: String, rotation: int) -> Array:
	return _flow.placement.local_cells({"definition_id": id, "rotation": rotation})

func _spatial_channels(effect: Dictionary) -> Dictionary:
	if str(effect.get("spatial_template_id", "none")) == "none":
		return {}
	var channels := {}
	var effect_params: Dictionary = _flow.db.parse_params(effect.get("effect_params", ""))
	if str(effect.target_selector) == "spatial_targets" and not effect_params.has("repeat_pct"):
		channels["area"] = true
	if str(effect.condition_id) in ["spatial_target_count", "target_has_tag"] or str(effect.trigger_id) in ["target_activated", "attack_hit", "critical_hit", "status_applied"]:
		channels["condition"] = true
	return channels

func item_rules(id: String) -> String:
	var locale := TranslationServer.get_locale()
	var item: Dictionary = _flow.placement.definition(id)
	var lines := PackedStringArray()
	for effect: Dictionary in _flow.db.rows("item_effects"):
		if str(effect.item_id) != id:
			continue
		if _spatial_channels(effect).is_empty():
			effect["spatial_template_id"] = "none"
		lines.append(_rules.effect(effect, locale, {"cooldown": float(item.get("cooldown", 0.0))}))
	return "\n".join(lines)

func _effect_cells(id: String, rotation: int, cells: Array) -> Dictionary:
	var templates := {}
	for effect in _flow.db.rows("item_effects"):
		if effect.item_id != id:
			continue
		var id_key := str(effect.spatial_template_id)
		var channels := _spatial_channels(effect)
		if channels.is_empty():
			continue
		var combined: Dictionary = templates.get(id_key, {})
		combined.merge(channels, true)
		templates[id_key] = combined
	var extent := Vector2i.ZERO
	for cell: Vector2i in cells:
		extent = extent.max(cell + Vector2i.ONE)
	var board := Vector2i(9, 7)
	var space := board - extent
	var origin := space / 2
	var facing := Vector2.RIGHT.rotated(deg_to_rad(rotation))
	var direction := Vector2i(facing.round())
	for template_id in templates:
		var template: Dictionary = _flow.db.get_row("spatial_templates", template_id)
		if template.get("relation_type") == "front":
			var distance := int(template.get("range", 1))
			if direction.x > 0: origin.x = mini(origin.x, maxi(0, space.x - distance))
			if direction.x < 0: origin.x = maxi(origin.x, mini(space.x, distance))
			if direction.y > 0: origin.y = mini(origin.y, maxi(0, space.y - distance))
			if direction.y < 0: origin.y = maxi(origin.y, mini(space.y, distance))
	var source := {"definition_id": id, "rotation": rotation, "x": origin.x, "y": origin.y, "uid": "codex-preview"}
	var preview := {"width": board.x, "height": board.y, "items": [source], "bags": [], "storage": []}
	var effects := {}
	var contextual := false
	for template_id in templates:
		var relation: String = str(_flow.db.get_row("spatial_templates", template_id).get("relation_type", template_id))
		if relation in ["same_bag", "star_cell", "global_same_tag"]:
			contextual = true
			continue
		var result = _flow.spatial.query(preview, str(source.uid), template_id)
		for cell: Vector2i in result.cells:
			var relative := cell - origin
			if not cells.has(relative):
				var channels: Dictionary = effects.get(relative, {})
				channels.merge(templates[template_id], true)
				effects[relative] = channels
	return {"cells": effects, "contextual": contextual}

func rules_page(requested_page: int) -> Dictionary:
	var locale := TranslationServer.get_locale()
	var source: Array = _rules.dictionary(locale)
	var page := clampi(requested_page, 0, maxi(0, source.size() - 1))
	var profile: Dictionary = _flow.profile_service.profile
	var affixes: Array[String] = []
	for data in _flow.db.rows("encounter_affixes"):
		if data.id in profile.seen_affixes:
			affixes.append(_rules.affix(data, locale))
	return {"page": page, "count": maxi(1, source.size()), "rule": source[page] if not source.is_empty() else {}, "affixes": affixes}

func records_page(mode: int, requested_page: int) -> Dictionary:
	var profile: Dictionary = _flow.profile_service.profile
	var source: Array = _flow.db.rows("achievements") if mode == 0 else profile.run_history
	var count := maxi(1, ceili(source.size() / float(RECORD_PAGE_SIZE)))
	var page := clampi(requested_page, 0, count - 1)
	var rows: Array[String] = []
	for data in source.slice(page * RECORD_PAGE_SIZE, (page + 1) * RECORD_PAGE_SIZE):
		if mode == 0:
			rows.append(("✓ " if data.id in profile.achievements else "○ ") + _translate.call(data.name_key))
		else:
			rows.append(_translate.call(_flow.db.get_row("characters", data.character_id).name_key) + " · " + _translate.call("ui.run_cleared" if data.clear else "ui.run_failed"))
	var stars: Array[String] = []
	for character in _flow.db.rows("characters"):
		stars.append(_translate.call(character.name_key) + "  " + str(profile.character_clears.get(character.id, []).size()) + " ★")
	return {"page": page, "count": count, "rows": rows, "stars": stars}

func craft(candidate: Dictionary) -> Dictionary:
	if not snapshot().can_craft:
		return {"ok": false, "error": "wrong_state"}
	return _flow.craft(candidate.recipe_id, {"material_uids": candidate.material_uids})
