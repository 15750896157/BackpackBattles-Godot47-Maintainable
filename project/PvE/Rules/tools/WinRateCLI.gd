extends SceneTree

# 整局 PvE 通关率批量模拟器（headless）。
# 自动驾驶策略与 tools/qa/test_sources/campaign_simulation.gd 保持一致：
#   路线：永远挑最安全的候选（事件/商人/休息优先，战斗只打普通，避开危险/精英）；
#   配装：按“效果/价格”贪心购买，最多保留 12 件物品，价值低就卖；
#   事件/休息/奖励：按期望收益打分后选最优。
# 用法（在 staging 项目中）：
#   Godot --headless --path <stage> --script res://PvE/Rules/tools/WinRateCLI.gd --
#     --characters armorer,archer  --difficulty standard  --count 100
#     --seed-base 900001  --loadouts "archer=archer_embers"  --output D:/report.json

var db
var reports: Array = []
var errors: Array = []
var started: int = 0

const CHARACTER_LOADOUTS = {
	"armorer": "armorer_blades",
	"alchemist": "alchemist_toxin",
	"archer": "archer_precision",
	"gunslinger": "gunslinger_starter",
	"adventurer": "adventurer_starter",
	"flame_boxer": "flame_boxer_starter",
	"engineer": "engineer_starter",
}

class SimulationSaves:
	extends RefCounted
	var base_path = "user://winrate_verification/"
	var last_error = ""
	var profile = {}
	func _init(unlocks: Array = []):
		profile = {"schema_version": 2, "stats": {}, "unlocks": unlocks, "seen_items": [], "seen_enemies": [], "seen_events": [], "seen_affixes": [], "recipes": [], "achievements": [], "pending_platform_achievements": [], "tutorial_completed": [], "run_history": [], "character_clears": {}, "runs_started": 0}
	func load_save(_kind: String) -> Dictionary: return {"ok": true, "error": "", "data": profile.duplicate(true)}
	func exists(_kind: String) -> bool: return false
	func save(_kind: String, _value: Dictionary) -> bool: return true

func _init(): call_deferred("_run")

func _run():
	started = Time.get_ticks_msec()
	db = ContentDB.new()
	var options: Dictionary = {}
	var arguments = OS.get_cmdline_user_args()
	for index in arguments.size():
		if str(arguments[index]).begins_with("--") and index + 1 < arguments.size(): options[str(arguments[index]).trim_prefix("--")] = arguments[index + 1]
	var difficulty = str(options.get("difficulty", "standard"))
	var count = maxi(1, int(options.get("count", "10")))
	var seed_base = int(options.get("seed-base", "900001"))
	var requested = str(options.get("characters", "all")).split(",", false)
	var overrides: Dictionary = {}
	for pair in str(options.get("loadouts", "")).split(";", false):
		var bits = pair.split("=", false, 1)
		if bits.size() == 2: overrides[str(bits[0])] = str(bits[1])
	var characters: Array = []
	if requested.size() == 1 and requested[0] == "all":
		for key in CHARACTER_LOADOUTS: characters.append(str(key))
	else:
		for key in requested: characters.append(str(key).strip_edges())
	var unlocks: Array = ["tutorial", "standard", "advanced", "challenge_1", "challenge_2", "challenge_3", "challenge_4", "challenge_5"]
	for key in CHARACTER_LOADOUTS: unlocks.append(str(key))
	for character in characters:
		for index in range(count):
			var specification = {"character": character, "difficulty": difficulty, "seed": seed_base + index}
			_play(specification, unlocks, overrides)
	var aggregate: Array = []
	for character in characters:
		var runs: Array = reports.filter(func(report): return report.character == character)
		var clears: Array = runs.filter(func(report): return report.clear)
		var defeats: Dictionary = {}
		for report in runs:
			if not report.clear:
				var key = "act_%d_%s" % [int(report.max_act), str(report.stop_reason)]
				defeats[key] = int(defeats.get(key, 0)) + 1
		aggregate.append({"character": character, "runs": runs.size(), "clears": clears.size(),
			"clear_rate": float(clears.size()) / maxf(1.0, float(runs.size())),
			"average_act": _mean(runs.map(func(report): return float(report.max_act))),
			"average_battles": _mean(runs.map(func(report): return float(report.battles.size()))),
			"average_final_health": _mean(runs.map(func(report): return float(report.final_health))),
			"defeat_breakdown": defeats})
	var result = {"ok": errors.is_empty(), "difficulty": difficulty, "count": count, "seed_base": seed_base,
		"content_version": db.content_version, "content_sha256": db.content_sha256,
		"runtime_seconds": float(Time.get_ticks_msec() - started) / 1000.0,
		"characters": aggregate, "errors": errors.slice(0, 20)}
	if options.has("verbose"): result["run_details"] = reports
	print("WINRATE_SUMMARY " + JSON.stringify(result))
	if options.has("output"):
		var file = FileAccess.open(str(options.output), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(result, "\t", true, true) + "\n")
			file.close()
	quit(0 if errors.is_empty() else 1)

func _mean(values: Array) -> float:
	if values.is_empty(): return 0.0
	var total = 0.0
	for value in values: total += float(value)
	return total / float(values.size())

func _play(specification: Dictionary, unlocks: Array, overrides: Dictionary):
	var memory = SimulationSaves.new(unlocks)
	memory.base_path = "user://winrate_verification/%s_%s_%d/" % [specification.character, specification.difficulty, specification.seed]
	var flow = GameFlow.new(db, memory)
	var loadout = str(overrides.get(specification.character, CHARACTER_LOADOUTS.get(specification.character, "")))
	var setup = flow.new_run(specification.character, loadout, specification.difficulty, int(specification.seed), true)
	var report = {"character": specification.character, "difficulty": specification.difficulty, "seed": specification.seed,
		"clear": false, "max_act": 1, "battles": [], "bosses_defeated": [], "purchases": 0, "refreshes": 0, "stop_reason": ""}
	if not setup.ok:
		report.stop_reason = str(setup.error)
		errors.append("%s/%s/%d: %s" % [specification.character, loadout, specification.seed, report.stop_reason])
		reports.append(report)
		print("CAMPAIGN_RUN " + JSON.stringify({"character": report.character, "seed": report.seed, "clear": false, "stop_reason": report.stop_reason}))
		return
	flow.skip_tutorial()
	var steps = 0
	while flow.screen_state != "RUN_RESULT" and steps < 200:
		steps += 1
		report.max_act = maxi(int(report.max_act), int(flow.run.act))
		var result = {"ok": true, "error": ""}
		match flow.screen_state:
			"ROUTE_SELECT":
				result = flow.choose_route(_route(flow))
			"SHOP_PREPARE":
				_resolve_pending(flow)
				_shop(flow, report)
				_craft(flow)
				_restore(flow)
				_position_supports(flow)
				result = flow.start_combat()
			"COMBAT_RUNNING":
				if not flow.combat_result.get("ok", false):
					result = {"ok": false, "error": str(flow.combat_result.get("error", "combat_failed"))}
				else:
					report.battles.append({"act": int(flow.run.act), "step": int(flow.run.step), "type": str(flow.run.current_node.type), "enemy_id": str(flow.run.current_node.get("enemy_id", "")), "boss_id": str(flow.run.current_node.get("boss_id", "")), "affixes": flow.run.current_node.get("affix_ids", []), "winner_side": int(flow.combat_result.winner_side), "health_before": flow.run.health, "health_after": flow.combat_result.player_remaining_health, "duration": flow.combat_result.elapsed_time, "gold": flow.run.gold, "items": flow.run.build.items.size()})
					flow.advance_combat(float(flow.combat_result.elapsed_time) + 1.0)
			"COMBAT_RESULT":
				if int(flow.combat_result.winner_side) == 0 and flow.run.current_node.type == "boss": report.bosses_defeated.append(str(flow.run.current_node.boss_id))
				result = flow.confirm_combat()
			"REWARD_SELECT":
				if not bool(flow.run.get("reward_selected", false)): result = _reward(flow)
				if result.ok:
					_resolve_pending(flow)
					result = flow.complete_node()
			"EVENT", "REST": result = _event(flow)
			"ACT_RESULT": result = flow.next_act()
			_: result = {"ok": false, "error": "unexpected_state_" + flow.screen_state}
		if not result.ok:
			report.stop_reason = str(result.error)
			errors.append("%s/%s/%d: %s" % [specification.character, loadout, specification.seed, report.stop_reason])
			break
	if flow.screen_state == "RUN_RESULT":
		report.clear = bool(flow.run.get("profile_result_recorded", false)) and report.bosses_defeated.size() == 3
		report.stop_reason = "clear" if report.clear else "real_combat_defeat"
	elif steps >= 200:
		report.stop_reason = "state_limit"
		errors.append("%s/%d: state_limit" % [specification.character, specification.seed])
	report["final_health"] = flow.run.health
	report["final_gold"] = flow.run.gold
	report["completed_nodes"] = flow.run.completed_nodes.size()
	reports.append(report)
	print("CAMPAIGN_RUN " + JSON.stringify({"character": report.character, "seed": report.seed, "clear": report.clear, "max_act": report.max_act, "bosses": report.bosses_defeated.size(), "battles": report.battles.size(), "stop_reason": report.stop_reason, "health": report.final_health}))

# “简单路线”基准策略（校准目标：全角色简单路线通关率≈70%）：
# 事件/商人/休息优先，战斗只挑普通，尽量避开危险/精英；血量低时优先休息。
func _route(flow) -> int:
	var best = -INF
	var index = 0
	for i in range(flow.run.route_candidates.size()):
		var card = flow.run.route_candidates[i]
		var score = 0.0
		match str(card.type):
			"event": score = 14.0
			"rest": score = 55.0 if float(flow.run.health) / float(flow.run.max_health) < 0.45 else 10.0
			"merchant": score = 18.0
			"normal_combat":
				var enemy = db.get_row("enemy_builds", str(card.enemy_id))
				score = 42.0 - float(enemy.get("max_health", 80)) * 0.1
			"danger_combat": score = 12.0
			"elite_combat": score = 6.0
			"boss": score = 50.0
		if score > best:
			best = score
			index = i
	return index

func _value(id: String, flow) -> float:
	# 玩法风格校准（对齐真人实测）：武器系与回血系是实际最优解，
	# 效果价值乘风格权重；杂货件降权，让自动驾驶像真人一样优先买武器/回血。
	var item = db.get_row("items", id)
	if item.is_empty():
		var bag = db.get_row("bags", id)
		if bag.is_empty(): return 0.0
		var valid = flow.placement.validate(flow.run.build)
		var free = valid.get("valid_cells", []).size() - valid.get("item_occupancy", {}).size()
		return 10.0 if free <= 4 else 2.0
	var value = 0.1
	var style = 0.05
	var cooldown = maxf(1.0, float(item.cooldown))
	var cell_count = maxi(1, db.shape(str(item.shape_id)).size())
	var is_weapon = str(item.tags).contains("weapon")
	if is_weapon: style = 3.0
	for effect in db.rows("item_effects"):
		if effect.item_id != id: continue
		var params = SnapshotBuilder.parse_params(effect.effect_params)
		var raw_value = str(params.get("value", "0"))
		var amount = float(raw_value)
		var status = ""
		if raw_value.contains(":"):
			var fields = raw_value.split(":", true, 1)
			status = fields[0]
			amount = float(fields[1])
		match str(effect.effect_type):
			"physical_damage":
				value += amount / cooldown * 2.0
				style = 3.0
			"true_damage":
				value += amount / cooldown * 2.5
				style = 3.0
			"apply_status":
				var kind = status
				if kind in ["poison", "burn"]:
					value += amount / cooldown * 10.0
				elif kind == "regeneration":
					value += amount / cooldown * 8.0
					style = maxf(style, 2.5)
				else: value += amount / cooldown * 2.0
			"gain_armor": value += amount / cooldown * 3.5
			"heal":
				value += amount / cooldown * 5.0
				style = maxf(style, 2.5)
			"modify_damage_flat": value += amount * minf(4.0, float(flow.run.build.items.size()))
			"modify_cooldown_pct": value += absf(amount) * 35.0
			"advance_cooldown": value += amount * 6.0
			"gain_stamina": value += amount / cooldown
			"gain_gold": value += amount * 1.5
			"free_refresh": value += 1.5
	return value * style / sqrt(float(cell_count))

func _shop(flow, report: Dictionary):
	# 对齐真人“无脑买武器回血”的购物行为：
	# 1) 武器/回血件阈值放宽，杂货件几乎不买；
	# 2) 商店刷新上限 10 次，蹲武器；
	# 3) 当次访问内可“fresh 卖出全款退”，把刚买的低价值件换成更好的武器。
	var refreshes = 0
	var fresh: Array = []
	for cycle in range(24):
		var best = -1
		var best_score = 0.0
		for index in range(flow.run.shop.slots.size()):
			var slot = flow.run.shop.slots[index]
			if bool(slot.sold): continue
			var value = _value(str(slot.definition_id), flow)
			var score = value / maxf(1.0, float(slot.price))
			if flow.run.build.items.size() >= 24 and slot.kind != "bag": continue
			var test = flow.run.duplicate(true)
			var trial = flow.economy.buy(test, index)
			if not trial.ok or (trial.get("stored", false) and value < 5.0): continue
			var threshold = 0.3 if value >= 3.0 else 0.6
			if score >= threshold and score > best_score:
				best_score = score
				best = index
		if best >= 0:
			var price = int(flow.run.shop.slots[best].price)
			var new_value = _value(str(flow.run.shop.slots[best].definition_id), flow)
			while int(flow.run.gold) < price and not fresh.is_empty():
				var weakest = 0
				for i in range(fresh.size()):
					if fresh[i].value < fresh[weakest].value: weakest = i
				var sale = flow.sell(str(fresh[weakest].uid), true)
				if not sale.ok: break
				fresh.remove_at(weakest)
			if int(flow.run.gold) >= price:
				var result = flow.buy(best)
				if result.ok:
					report.purchases += 1
					var uid = str(result.get("entry", {}).get("uid", ""))
					if uid != "": fresh.append({"uid": uid, "value": new_value})
					_restore(flow)
					continue
		var cost = flow.economy.refresh_cost(flow.run)
		if refreshes < 10 and (cost == 0 or int(flow.run.gold) >= cost + 5):
			if flow.refresh_shop().ok:
				refreshes += 1
				report.refreshes += 1
				continue
		break

func _restore(flow):
	for stored in flow.run.build.storage.duplicate(true):
		if flow.edit("restore", str(stored.uid)).ok: continue
		var weakest: Dictionary = {}
		var minimum = INF
		for item in flow.run.build.items:
			var value = _value(str(item.definition_id), flow)
			if value < minimum:
				minimum = value
				weakest = item
		if not weakest.is_empty() and _value(str(stored.definition_id), flow) > minimum * 1.3:
			var test = flow.run.build.duplicate(true)
			if flow.placement.remove(test, str(weakest.uid)).ok and flow.placement.restore(test, str(stored.uid)).ok:
				flow.sell(str(weakest.uid), true)
				flow.edit("restore", str(stored.uid))

func _position_supports(flow):
	var examined = 0
	for item in flow.run.build.items.duplicate(true):
		var templates: Array = []
		for effect in db.rows("item_effects"):
			if effect.item_id == item.definition_id and (str(effect.target_selector) == "spatial_targets" or str(effect.condition_id) == "spatial_target_count") and str(effect.spatial_template_id) not in ["none", "global_same_tag"]:
				templates.append(str(effect.spatial_template_id))
		if templates.is_empty(): continue
		examined += 1
		if examined > 3: break
		var current = 0
		for template in templates: current += flow.spatial.targets(flow.run.build, str(item.uid), template).size()
		if current >= 2: continue
		var best = 0
		var location: Dictionary = {}
		for rotation in flow.placement.rotations(item):
			if best >= 2: break
			for y in range(7):
				if best >= 2: break
				for x in range(9):
					if best >= 2: break
					var preview = flow.placement.preview(flow.run.build, item, x, y, rotation)
					if not preview.ok: continue
					var score = 0
					for template in templates: score += flow.spatial.targets(preview.build, str(item.uid), template).size()
					if score > best:
						best = score
						location = {"x": x, "y": y, "rotation": rotation}
		if not location.is_empty(): flow.edit("move", str(item.uid), location)

func _craft(flow):
	for recipe in flow.crafting.candidates(flow.run.build, int(flow.run.act)):
		var value = _value(str(recipe.result_item_id), flow)
		var material_value = 0.0
		for uid in recipe.material_uids:
			var found = flow.placement.find(flow.run.build, str(uid))
			if found.is_empty(): continue
			material_value += _value(str(found.entry.definition_id), flow)
		if value < material_value * 0.5: continue
		var preview = flow.crafting.preview(flow.run, str(recipe.recipe_id))
		if preview.ok and not preview.pending: flow.craft(str(recipe.recipe_id))

func _reward(flow) -> Dictionary:
	var best = -INF
	var selected = -1
	for index in range(flow.run.reward_choices.size()):
		var reward = flow.run.reward_choices[index]
		var value = 0.0
		match str(reward.type):
			"item_pool", "bag_pool": value = _value(str(reward.definition_id), flow) * 2.0
			"gold": value = float(reward.params.get("amount", 0)) * 2.0
			"heal_pct": value = minf(float(flow.run.max_health) - float(flow.run.health), float(flow.run.max_health) * float(reward.params.get("amount", 0))) * 0.75
			"upgrade_item": value = 12.0
			"recipe_discovery": value = 1.0
			"free_refresh": value = 3.0
		if value > best:
			best = value
			selected = index
	if selected < 0: return flow.skip_reward(true)
	var upgrades = flow.crafting.upgrade_candidates(flow.run.build, int(flow.run.act))
	var options = {"recipe_id": upgrades[0].recipe_id, "item_uid": upgrades[0].source_uid} if not upgrades.is_empty() else {}
	return flow.choose_reward(selected, options)

func _resolve_pending(flow):
	while not flow.run.pending_rewards.is_empty():
		if flow.handle_pending(0, "place").ok: continue
		if flow.handle_pending(0, "storage").ok: continue
		if not flow.handle_pending(0, "sell").ok: break

func _event(flow) -> Dictionary:
	if flow.screen_state == "REST": return flow.event_choice("rest_recover")
	var options: Array = []
	for row in db.rows("event_choices"):
		if row.event_id != flow.run.current_node.event_id or not flow.effects.requirements(flow.run, str(row.requirements)).ok: continue
		var effects: Array = []
		for effect in db.rows("event_choice_effects"):
			if effect.choice_id == row.id: effects.append(effect)
		var score = 0.0
		for effect in effects:
			var params = db.parse_params(effect.params)
			match str(effect.effect_type):
				"gold": score += float(params.get("amount", 0)) * 2.0
				"heal_pct": score += minf(float(flow.run.max_health) - float(flow.run.health), float(flow.run.max_health) * float(params.get("amount", 0)))
				"damage_pct": score -= float(flow.run.max_health) * float(params.get("amount", 0))
				"item_pool", "specific_item": score += 12.0
				"bag_pool": score += 8.0
				"upgrade_item": score += 10.0
				"remove_item": score -= 15.0
				"storage_slot": score += 5.0
		options.append({"id": row.id, "score": score})
	options.sort_custom(func(a, b): return a.score > b.score)
	var upgrades = flow.crafting.upgrade_candidates(flow.run.build, int(flow.run.act))
	var selection = {"recipe_id": upgrades[0].recipe_id, "item_uid": upgrades[0].source_uid} if not upgrades.is_empty() else {}
	for option in options:
		var result = flow.event_choice(str(option.id), selection)
		if result.ok: return result
	return {"ok": false, "error": "no_legal_event_choice"}
