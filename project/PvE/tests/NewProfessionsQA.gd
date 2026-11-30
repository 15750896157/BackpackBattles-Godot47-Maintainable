extends "res://PvE/tests/ClassRegistryQA.gd"

const EFFECTS := {
	"gunslinger": ["TRUE_DAMAGE", 1, 1, "supply_stone"],
	"adventurer": ["HEAL", 1, 0, "supply_potted_plant"],
	"flame_boxer": ["STATUS_APPLIED", 3, 1, "legacy_brass_knuckles"],
	"engineer": ["ARMOR_GAINED", 1, 0, "supply_copper_watch"],
}

func passive_count(result: Dictionary, role: String, wanted: Array) -> int:
	var passive_id := "__passive__:" + role + "_passive"
	return result.get("full_events", []).filter(func(event):
		return event.source == passive_id and event.type == wanted[0] and event.target_side == wanted[2]
	).size()

func wait_phase(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 16000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return predicate.call()

func run_tests():
	while not Expedition.initialized: await get_tree().process_frame
	var art = preload("res://PvE/Art/NewArtCatalog.gd")
	var old_dir := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--old-role-save="): old_dir = arg.trim_prefix("--old-role-save=")
	var db = Expedition.db
	var legacy = GameFlow.new(db, SaveService.new(old_dir))
	var previous = legacy.saves.load_save("run")
	if check(previous.ok, "old build's saved combat fixture opens"):
		check(str(previous.data.state) in ["COMBAT_PREPARE", "COMBAT_RUNNING"], "old fixture is an in-combat checkpoint")
		var restored = legacy.continue_run()
		check(restored.ok and legacy.screen_state == "COMBAT_RUNNING", "old profession resumes combat directly")
		check(legacy.run.get("character_id") == previous.data.character_id, "old role id is preserved")
		check(legacy.run.get("loadout_id") == previous.data.loadout_id, "old opening equipment id is preserved")
		check(legacy.run.get("build") == previous.data.build, "old inventory and grid are preserved")
		check(legacy.run.get("rng") == previous.data.rng, "old random state is preserved")
	for role in EFFECTS:
		var save_path := output.path_join(str(role))
		var flow = GameFlow.new(db, SaveService.new(save_path))
		var starter = db.starting_loadouts(role)
		if not check(starter.size() == 1, role + ": exactly one available starter"): continue
		if not check(flow.new_run(role, starter[0].id, "tutorial", 71511, true).ok, role + ": starts a run"): continue
		check(flow.placement.validate(flow.run.build).ok, role + ": starting equipment fits every cell")
		check(Game.getClassName(preload("res://PvE/ClassRegistry.gd").index_for_art_key(role)) == Expedition.t(db.get_row("characters",role).name_key), role + ": actual class and UI use the same localized name")
		check(FileAccess.file_exists(art.actor_path(role)), role + ": combat and shop texture exists")
		check(art.shop_actor_path(role) == art.actor_path(role), role + ": shop texture avoids unrelated fallback")
		var player = flow.snapshots.player(flow.run)
		player.base_stats.health = 70.0
		var opponent = flow.snapshots.enemy("rust_scout_a", "tutorial")
		opponent.base_stats.max_health = 800.0
		opponent.base_stats.health = 800.0
		opponent.items.clear()
		opponent.bag_effects.clear()
		var expected: Array = EFFECTS[role]
		var resolved = flow.combat.simulate(player, opponent, 71)
		check(resolved.ok, role + ": combat simulates")
		check(passive_count(resolved, role, expected) == expected[1], role + ": passive triggers on correct side and respects its cap")
		player.items = player.items.filter(func(item): return item.def_id != expected[3])
		var without_item = flow.combat.simulate(player, opponent, 71)
		check(without_item.ok and passive_count(without_item, role, expected) == 0, role + ": passive does not fire without its required equipment")
		var resumed = GameFlow.new(db, SaveService.new(save_path))
		check(resumed.continue_run().ok, role + ": new save reopens")
		check(resumed.run.get("character_id") == role and resumed.run.get("loadout_id") == starter[0].id, role + ": save restores the correct role and loadout")
	# Exercise the actual viewport and live combat bridge for the four new heroes.
	for role in EFFECTS:
		await Expedition.return_to_title()
		for row in db.rows("tutorial_steps"):
			if row.id not in Expedition.flow.profile_service.profile.tutorial_completed:
				Expedition.flow.profile_service.profile.tutorial_completed.append(row.id)
		var starter = db.starting_loadouts(role)
		if starter.is_empty(): continue
		if not check(Expedition.create_run(role, starter[0].id, "tutorial", 71511, true).ok, role + ": native new-run entry works"): continue
		Expedition.flow.skip_tutorial()
		var route_index: int = Expedition.flow.run.route_candidates.find_custom(func(node): return str(node.type).ends_with("combat"))
		if not check(route_index >= 0, role + ": has a combat route"): continue
		Expedition.flow.choose_route(route_index)
		var shop_ready = await wait_phase(func():return Game.state == Game.State.Shop and not Game.sceneAnimation.is_playing() and not Expedition.entering_shop and not Expedition.route_in_progress() and not Expedition.syncing and not Expedition.art.curtain.busy)
		if not check(shop_ready, role + ": reaches native shop"): continue
		check(Game.PLAYER.sprite.art_key == role, role + ": native shop binds the selected hero")
		if Expedition.panel.visible: Expedition.close_popup()
		for frame in 12: await get_tree().process_frame
		var button = Expedition.art.ui.get_node_or_null("ArtStartBattle")
		if not check(button != null and await wait_phase(func(): return is_instance_valid(button) and not button.disabled), role + ": real battle button is available (page=" + str(Expedition.current_page) + ", modal=" + str(Expedition.panel.visible) + ")"): continue
		button.pressed.emit()
		var battle_ready = await wait_phase(func():return Game.state == Game.State.Combat and Expedition.native_battle_ready and not Game.sceneAnimation.is_playing())
		if not check(battle_ready, role + ": reaches native battle (flow=" + str(Expedition.flow.screen_state) + ", node=" + str(Expedition.flow.run.current_node.get("type", "")) + ", game=" + str(Game.state) + ")"): continue
		check(Game.PLAYER.sprite.art_key == role and Game.PLAYER.sprite.body.texture.resource_path == art.actor_path(role), role + ": real battle displays correct art")
		if role == "engineer":
			var events = Expedition.flow.combat_result.get("full_events", []).filter(func(event):
				return event.source == "__passive__:engineer_passive" and event.type == "ARMOR_GAINED" and event.target_side == 0)
			check(events.size() == 1 and events[0].value == 5 and events[0].tick == 0, "equipped watch grants five armor once at battle start")
		check(Expedition.flow.combat_result.get("ok", false), role + ": battle result payload is valid")
	finish()
