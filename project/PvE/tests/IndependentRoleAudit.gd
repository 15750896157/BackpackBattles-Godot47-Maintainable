extends "res://PvE/tests/PersistenceQA.gd"

const ART = preload("res://PvE/Art/NewArtCatalog.gd")
const REF = preload("res://PvE/UI/ReferenceCanvas.gd")
var target = ""
var flow

func ready_when(predicate: Callable, limit = 22000):
	var end = Time.get_ticks_msec() + limit
	while not predicate.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return predicate.call()

func find_button(root: Node, key: String):
	return root.find_child(key, true, false) as BaseButton

func press(root: Node, key: String) -> bool:
	var button = find_button(root, key)
	if not check(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled, "button: " + key):
		return false
	button.pressed.emit()
	await get_tree().process_frame
	return true

func actor_ok():
	return is_instance_valid(Game.PLAYER) and Game.PLAYER.sprite.art_key == target and Game.PLAYER.sprite.body.texture != null

func check_thumb():
	var thumb = Expedition.art.ui.find_child("SavedPortrait", true, false)
	if thumb == null: thumb = Expedition.art.ui.find_child("Ref_select_" + target, true, false)
	check(thumb != null and thumb.is_visible_in_tree() and thumb.texture == REF.texture("select_" + target), "title shows correct continue thumbnail")

func run_tests():
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="): target = arg.trim_prefix("--role=")
	details.role = target
	if not check(await ready_when(func(): return Expedition.initialized, 60000), "game initializes"): finish(); return
	flow = Expedition.flow
	if not check(await ready_when(func(): return find_button(Expedition.art.ui, "TitleStart") != null and not Expedition.route_in_progress() and not InputBlocker.isActive() and not Expedition.loading_screen.visible and not Expedition.panel.visible), "real main menu ready"): finish(); return
	if stage == "write":
		await write_role()
	else:
		await reopen_role()
	finish()

func write_role():
	for row in Expedition.db.rows("tutorial_steps"):
		if row.id not in flow.profile_service.profile.tutorial_completed:
			flow.profile_service.profile.tutorial_completed.append(row.id)
	if not await press(Expedition.art.ui, "TitleStart"): return
	if not check(await ready_when(func(): return find_button(Expedition.panel, "RoleNext") != null), "selection carousel ready"): return
	for index in 7:
		if Expedition.menus.runs.role == target: break
		if not await press(Expedition.panel, "RoleNext"): return
	if not check(Expedition.menus.runs.role == target, "selection arrows reached target"): return
	await shot("selection")
	Expedition.menus.runs.seed_value = 71511
	if not await press(Expedition.panel, "BeginExpedition"): return
	if not check(await ready_when(func(): return flow.screen_state == "ROUTE_SELECT" and not Expedition.art.curtain.busy), "chosen role starts run"): return
	var route_index = flow.run.route_candidates.find_custom(func(node): return str(node.type).ends_with("combat"))
	if not check(route_index >= 0, "combat route available"): return
	flow.skip_tutorial()
	check(flow.choose_route(route_index).ok, "combat route accepted")
	if not check(await ready_when(func(): return Game.state == Game.State.Shop and not Game.sceneAnimation.is_playing() and not Expedition.entering_shop and not Expedition.route_in_progress() and not Expedition.syncing and not Expedition.art.curtain.busy), "native shop ready"): return
	check(actor_ok() and Game.PLAYER.sprite.body.texture.resource_path == ART.shop_actor_path(target), "shop portrait correct")
	check(flow.placement.validate(flow.run.build).ok, "starter configuration fits grid")
	if Expedition.panel.visible: Expedition.close_popup()
	for frame in 12: await get_tree().process_frame
	await shot("shop")
	if target in ["gunslinger","adventurer","flame_boxer","engineer"]:
		await check_movement()
		await shot("shop-after-move")
	if not check(await ready_when(func(): var b = find_button(Expedition.art.ui, "ArtStartBattle"); return b != null and not b.disabled), "start battle enabled"): return
	if not await press(Expedition.art.ui, "ArtStartBattle"): return
	if not check(await ready_when(func(): return Game.state == Game.State.Combat and Expedition.native_battle_ready and not Game.sceneAnimation.is_playing() and not Expedition.route_in_progress() and not Expedition.art.curtain.busy and not InputBlocker.isActive()), "native combat ready"): return
	Expedition.set_playback(1.0, true)
	check(actor_ok() and Game.PLAYER.sprite.body.texture.resource_path == ART.actor_path(target), "combat portrait correct")
	check(flow.combat_result.get("ok", false), "combat payload valid")
	await shot("combat")
	var replay = flow.combat_result.get("replay_digest","")
	if not await press(Expedition.art.ui, "Action_combat_settings"): return
	if not check(await ready_when(func(): return find_button(Expedition.panel, "SaveAndExit") != null or find_button(Expedition.panel, "SaveAndExitBody") != null), "save menu visible"): return
	var key = "SaveAndExit" if find_button(Expedition.panel, "SaveAndExit") != null else "SaveAndExitBody"
	if not await press(Expedition.panel,key): return
	if not check(await ready_when(func(): return flow.screen_state == "MAIN_MENU" and find_button(Expedition.art.ui, "TitleNewRun") != null and find_button(Expedition.art.ui, "TitleNewRun").is_visible_in_tree()), "saved and returned to title"): return
	check_thumb()
	await ready_when(func():return not Expedition.route_in_progress() and not Expedition.art.curtain.busy and not InputBlocker.isActive())
	await shot("title-after-save")
	var saved = flow.saves.load_save("run")
	if not check(saved.ok and str(saved.data.state) == "COMBAT_RUNNING", "combat checkpoint saved"): return
	var file = FileAccess.open(output.path_join("role-expected.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"run":stable(saved.data),"replay":replay}, "\t"))
	file.close()

func check_movement():
	var inventory = Game.PLAYER.INVENTORY
	for entry in flow.run.build.items.duplicate(true):
		var uid = str(entry.uid)
		var matches = inventory.items.filter(func(view): return str(view.get_meta("pve_uid", "")) == uid)
		var item = matches[0] if not matches.is_empty() else null
		if not check(is_instance_valid(item), "starter has native item: " + str(entry.definition_id)): continue
		for turn_only in [false,true]:
			var live = flow.placement.find(flow.run.build, uid).entry
			var goal = find_placement(live, turn_only)
			if goal.is_empty():
				details["no_free_target_" + str(entry.definition_id) + "_" + str(turn_only)] = true
				continue
			item.pickup()
			inventory.orientItem(item, Vector2(goal.x, goal.y), int(goal.rotation) / 90)
			check(Expedition.bridge.preview(item, false).ok, "native placement preview: " + str(entry.definition_id) + "/" + str(turn_only))
			var result = item.drop()
			item.reactToDropResult(result)
			for frame in 5: await get_tree().process_frame
			var committed = flow.placement.find(flow.run.build, uid).entry
			var canonical: Array = flow.placement.cells(committed)
			var native_cells: Array = inventory.getCellsForGlobalPositions(item.getCollisionPoints())
			canonical.sort()
			native_cells = native_cells.map(func(cell):return Vector2i(cell))
			native_cells.sort()
			check(int(committed.x) == goal.x and int(committed.y) == goal.y and flow.placement.cells(goal).all(func(cell): return cell in canonical), "native move/rotation committed: " + str(entry.definition_id) + "/" + str(turn_only))
			check(canonical == native_cells, "native occupied cells match rules: " + str(entry.definition_id) + "/" + str(turn_only))

func find_placement(entry: Dictionary, turn_only: bool):
	var angles = [int(entry.rotation)]
	if turn_only: angles = flow.placement.rotations(entry).filter(func(angle): return int(angle) != int(entry.rotation))
	for angle in angles:
		for y in 7:
			for x in 9:
				if not turn_only and x == int(entry.x) and y == int(entry.y): continue
				if flow.placement.preview(flow.run.build, entry, x, y, int(angle)).ok:
					var goal = entry.duplicate()
					goal.merge({"x":x,"y":y,"rotation":int(angle)},true)
					return goal
	return {}


func reopen_role():
	var saved = flow.saves.load_save("run")
	if not check(saved.ok, "checkpoint readable from fresh process"): return
	var real_old = stage == "old"
	if real_old: target = saved.data.character_id
	details.role = target
	details.before = {"character":saved.data.character_id,"loadout":saved.data.loadout_id,"state":saved.data.state,"current_node":saved.data.current_node}
	var expected = {"run":stable(saved.data),"replay":""}
	if not real_old:
		expected = JSON.parse_string(FileAccess.get_file_as_string(output.path_join("role-expected.json")))
		if not check(expected is Dictionary, "write-phase evidence exists"): return
	check(stable(saved.data) == expected.run, "entire checkpoint persisted")
	check_thumb()
	await shot("title-after-relaunch")
	if not await press(Expedition.art.ui, "TitleStart"): return
	if not check(await ready_when(func(): return Game.state == Game.State.Combat and Expedition.native_battle_ready and not Game.sceneAnimation.is_playing() and not Expedition.route_in_progress() and not Expedition.art.curtain.busy and not InputBlocker.isActive()), "continue opens native combat directly"): return
	Expedition.set_playback(1.0, true)
	check(actor_ok() and Game.PLAYER.sprite.body.texture.resource_path == ART.actor_path(target), "continued combat portrait correct")
	check(flow.screen_state == "COMBAT_RUNNING", "continued combat phase correct")
	for key in ["character_id","loadout_id","build","current_node","rng"]:
		check(flow.run.get(key) == saved.data.get(key), "restored " + key)
	check(flow.combat_result.get("ok",false), "restored checkpoint replays")
	if real_old:
		var original = stable(saved.data.combat_checkpoint)
		var actual = stable(flow.run.combat_checkpoint)
		details.checkpoint_hashes_before = [original.player.get("content_sha256",""),original.enemy.get("content_sha256","")]
		details.checkpoint_hashes_after = [actual.player.get("content_sha256",""),actual.enemy.get("content_sha256","")]
		for side in ["player","enemy"]:
			original[side].erase("content_sha256")
			actual[side].erase("content_sha256")
		check(original == actual, "old checkpoint contents identical apart from catalogue hashes")
		var replay = flow.combat_result.duplicate(true)
		replay.erase("replay_digest")
		replay.erase("content_sha256")
		details.gameplay_digest = JSON.stringify(replay,"",true,true).sha256_text()
		details.battle = {"winner":replay.winner_side,"elapsed":replay.elapsed_time,"events":replay.event_count,"player_hp":replay.player_remaining_health,"enemy_hp":replay.enemy_remaining_health}
	else:
		check(flow.run.get("combat_checkpoint") == saved.data.get("combat_checkpoint"), "same-build checkpoint unchanged")
	if not real_old:
		check(flow.combat_result.get("replay_digest","") == expected.replay and not expected.replay.is_empty(), "same combat replay digest")
	await shot("combat-after-relaunch")
