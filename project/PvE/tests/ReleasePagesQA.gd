extends "res://PvE/tests/RestartResidencyQA.gd"
## Isolated presentation fixtures; gameplay transactions are tested separately.
func run_tests():
	DirAccess.make_dir_recursive_absolute(output)
	while not Expedition.initialized:await get_tree().process_frame
	await settle()
	if "--english-large" in OS.get_cmdline_user_args():
		Expedition.preferences.values.language="en";Settings.setVal(Settings.Setting.language,"en")
		Expedition.preferences.values.ui_scale=1.4;Expedition.ui_theme.default_font_size=34
	if "--book-detail-only" in OS.get_cmdline_user_args():
		await check_codex(["bags","recipes"])
		Expedition.close_popup()
		await finish_release_checks()
		return
	for row in Expedition.db.rows("tutorial_steps"):Expedition.flow.profile_service.profile.tutorial_completed.append(row.id)
	Expedition.create_run("archer","archer_precision","tutorial",1431,true)
	await settle();await shot("01-new-route")
	check(Expedition.current_page=="ROUTE_SELECT","new journey opens the shared parchment route page")
	check(Expedition.panel.find_child("RouteChoice_0",true,false)!=null,"new journey provides direct route targets")
	for card in Expedition.panel.find_children("RouteChoice_*","Button",true,false):
		# RouteChoice 是无子节点的透明按钮；立绘是卡根/页根下同序号的 RoutePortrait_N 兄弟节点。
		var portrait: TextureRect = card.get_parent().get_node_or_null("RoutePortrait_"+str(card.get_meta("route_index"))) as TextureRect
		check(portrait!=null and portrait.texture!=null,"route card shows its enemy portrait: "+card.name)
	var route_before: Array = Expedition.flow.run.route_candidates.duplicate(true)
	var opponent: Dictionary = route_before.filter(func(node): return str(node.type).ends_with("combat") or node.type == "boss")[0]
	# Compare the same goblin illustration when a matching configured encounter
	# can be generated, without replacing the player's actual route list.
	var gallery_rng := DeterministicRNG.new(1428)
	for attempt in 36:
		var candidate: Dictionary = Expedition.flow.encounters.make_card(Expedition.flow.run,"normal_combat",gallery_rng,1)
		if candidate.enemy_id == "marsh_brewer":
			opponent = candidate
			break
	Expedition.menus.journey.show_page(opponent)
	await settle();await shot("01b-enemy-intel")
	var overlay = Expedition.panel.find_child("EnemyIntelOverlay",true,false)
	check(overlay != null,"enemy intel opens as a second-level overlay")
	var normal_summary = overlay.find_child("IntelSummary",true,false)
	var normal_rules = overlay.find_child("IntelRules",true,false)
	check(normal_summary != null and "耐力恢复" in normal_summary.text and "主要威胁" in normal_summary.text and normal_rules != null and not "阶段 1" in normal_rules.text,"ordinary encounters display their own threats without boss phases")
	var intel: Control = Expedition.panel.find_child("Ref_intel_paper",true,false)
	var grids: Array = Expedition.panel.find_children("*","Control",true,false).filter(func(node): return node.has_meta("pve_build_grid"))
	check(intel != null and grids.size() == 1 and intel.get_global_rect().encloses(grids[0].get_global_rect()),"enemy intel shows the actual backpack inside the new parchment")
	check(Expedition.flow.run.route_candidates == route_before,"opening enemy intel does not choose a route")
	if overlay != null:
		overlay.close()
	await settle()
	var boss_node := {"type":"boss","boss_id":"boss_cinder_engine","enemy_id":"","affix_id":""}
	var previous_difficulty = Expedition.flow.run.difficulty_id
	Expedition.flow.run.difficulty_id = "standard"
	Expedition.menus.journey.show_page(boss_node)
	await settle()
	var info = Expedition.panel.find_child("IntelSummary",true,false)
	var rules = Expedition.panel.find_child("IntelRules",true,false)
	check(info != null and "耐力恢复" in info.text and "主要威胁" in info.text and "弱点" in info.text,"enemy intel names all reference summary fields")
	check(rules != null and "阶段 1" in rules.text and "阶段 2" in rules.text and "45%" in rules.text,"boss intel includes both real phase thresholds")
	check(info != null and "230.0" in info.text and "12.0" in info.text and "2.0 / 秒" in info.text,"standard cinder engine intel matches workbook base stats")
	await shot("01d-workbook-boss-intel")
	if rules != null:
		var scroll:ScrollContainer = rules.get_parent().get_parent()
		var wheel := InputEventMouseButton.new()
		wheel.position = scroll.get_global_rect().get_center()
		wheel.global_position = wheel.position
		var motion := InputEventMouseMotion.new()
		motion.position = wheel.position
		motion.global_position = wheel.position
		get_viewport().push_input(motion,true)
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		for pressed in [true,false]:
			wheel.pressed = pressed
			get_viewport().push_input(wheel,true)
		await settle()
		check((scroll.scroll_vertical > 0 or scroll.get_v_scroll_bar().max_value <= scroll.size.y) and "冷却时间" in rules.text,"boss cooldown modifier is visible or reachable by wheel (offset=%d, extent=%d, height=%d)" % [scroll.scroll_vertical,scroll.get_v_scroll_bar().max_value,scroll.size.y])
		await shot("01e-workbook-boss-intel-scrolled")
	Expedition.flow.run.difficulty_id = previous_difficulty
	Expedition.panel.find_child("EnemyIntelOverlay",true,false).close()
	await settle()
	await capture_three_routes()
	Expedition.flow.choose_route(0);await settle()
	await check_codex(["items","bags","recipes","enemies","characters"])
	# A rest state fixture covers layout without fabricating a campaign result.
	Expedition.flow.screen_state="REST"
	Expedition.flow.run.current_node={"type":"rest","name_key":"ui.rest"}
	Expedition.menus.runs.event();await settle();await shot("03-camp")
	check(Expedition.panel.find_child("RestCampArt",true,false)!=null,"camp uses supplied full background")
	var choices: Control = Expedition.panel.find_child("RestChoices",true,false)
	check(choices != null and not choices.visible, "camp initially shows the fire and backpack")
	await click(Expedition.panel.find_child("OpenRestChoices",true,false))
	check(choices != null and choices.is_visible_in_tree(), "camp interaction opens the real rest choices")
	await shot("03b-camp-choices")
	for button in Expedition.panel.find_children("*","BaseButton",true,false):
		if not button.is_visible_in_tree():continue
		var rect=button.get_global_rect()
		check(Rect2(-2,-2,1924,1084).encloses(rect),"camp target fits canvas: "+str(button.get_path()))
		if button is Button and button.text==Expedition.t("ui.confirm"):
			var contained=false
			for panel in Expedition.panel.find_children("RestChoicePanel_*","TextureRect",true,false):
				if panel.get_global_rect().encloses(rect):contained=true
			check(contained,"camp action fits its actual parchment panel")
	# 营地休息后会重新回到商店；覆盖层在弹层期间被隐藏，返回时必须恢复显示，
	# 否则商店只剩底图与原生货架（价格、金币、刷新、开战、生命条全部消失）。
	var shop_screen = Expedition.art.routed_shop
	var rest_row: Dictionary = Expedition.db.rows("rest_actions")[0]
	Expedition.flow.event_choice(str(rest_row.id))
	await settle()
	check(Expedition.flow.screen_state == "ROUTE_SELECT", "rest action leads to route selection")
	Expedition.flow.choose_route(0)
	await settle()
	check(Expedition.flow.screen_state == "SHOP_PREPARE", "route after rest returns to the shop")
	check(is_instance_valid(shop_screen) and shop_screen.visible, "shop overlay is visible again after resting")
	await shot("04-shop-after-rest")
	await finish_release_checks()

func check_codex(categories: Array) -> void:
	var profile=Expedition.flow.profile_service.profile
	profile.seen_items.append_array(Expedition.db.rows("items").map(func(row): return row.id))
	profile.seen_items.append_array(Expedition.db.release_catalog.items+Expedition.db.release_catalog.bags)
	profile.recipes.append_array(Expedition.db.release_catalog.recipes)
	profile.seen_enemies.append_array((Expedition.db.rows("enemy_builds") + Expedition.db.rows("bosses")).map(func(row): return row.id))
	for category in categories:
		await Expedition.menus.library.show_page(category)
		await settle()
		if category == "items":
			var book = Expedition.menus.library
			var chosen: int = book.matches.find_custom(func(entry): return entry.id == "supply_basic_staff")
			check(chosen >= 0, "reference staff is a genuine inventory item")
			if chosen >= 0:
				book.select_detail(chosen)
				await settle()
		if category == "enemies":
			var book = Expedition.menus.library
			var chosen: int = book.matches.find_custom(func(entry): return entry.data.has("persistent_rule_id"))
			if chosen >= 0:
				book.select_detail(chosen)
				await settle()
		if category == "characters":
			await click(Expedition.panel.find_child("BookEntry_archer",true,false))
			await settle()
		RenderingServer.force_draw(false)
		await shot("02-book-"+category)
		var sliced: Control = Expedition.panel.find_child("ReferenceBookLayers",true,false)
		var is_sliced: bool = category in ["items","bags","recipes","enemies","characters"]
		check((sliced != null and sliced.is_visible_in_tree()) == is_sliced,
			"workbook layers mount in each reference chapter: "+category)
		if category in ["items","bags"]:
			var book = Expedition.menus.library
			var before: Array = book.blueprint.cells.duplicate()
			await click(Expedition.panel.find_child("BookRotate",true,false))
			await get_tree().create_timer(0.28).timeout
			check(book.rotation == 90 and book.blueprint.cells.size() == before.size()
				and book.blueprint.get_meta("blueprint_definition") == book.detail_entry.id,
				"sliced rotate button retains the selected entry and footprint count: "+category)
		var entries := Expedition.panel.find_children("BookEntry_*","Button",true,false)
		check(entries.size() == mini(Expedition.menus.library.matches.size(), 5 if category == "bags" else 4), "folio displays the expected data-backed page size: "+category)
		if category == "characters":
			var ids := entries.map(func(card): return str(card.get_meta("definition_id")))
			var next_page: BaseButton = Expedition.panel.find_child("ListNext", true, false)
			check(next_page != null and not next_page.disabled, "hero book provides a second page")
			await click(next_page)
			await settle()
			var next_entries := Expedition.panel.find_children("BookEntry_*", "Button", true, false)
			ids.append_array(next_entries.map(func(card): return str(card.get_meta("definition_id"))))
			var expected: Array = Expedition.db.rows("characters").map(func(row): return str(row.id))
			ids.sort()
			expected.sort()
			check(ids == expected, "all configured heroes appear exactly once across both pages")
			await click(Expedition.panel.find_child("ListPrevious", true, false))
			await settle()
			await click(Expedition.panel.find_child("BookEntry_archer",true,false))
			await settle()
			var portrait := Expedition.panel.find_child("BookHeroPortrait",true,false)
			check(portrait != null and portrait.get_meta("definition_id") == "archer"
				and Expedition.menus.library.detail_entry.id == "archer", "archer card and right portrait identify the same hero")
			await click(Expedition.panel.find_child("BookHeroFilter",true,false))
			await settle()
			check(Expedition.menus.library.matches.size()==1 and Expedition.menus.library.matches[0].id==Expedition.menus.library.hero_filter,
				"hero filter displays only the selected configured hero")
		if category == "enemies":
			await click(Expedition.panel.find_child("BookLevelFilter",true,false))
			await settle()
			var level: String = Expedition.menus.library.enemy_level
			var matches: Array = Expedition.menus.library.matches
			check(level!="all" and not matches.is_empty() and matches.all(func(entry): return str(entry.data.get("tier"))==level),
				"enemy level filter follows configured enemy tier")
		if category == "bags" and OS.get_cmdline_user_args().has("--book-detail-only"):
			var book = Expedition.menus.library
			await click(Expedition.panel.find_child("ListNext",true,false))
			await settle()
			check(book.page == 1,"bag list uses live pagination")
			var starter := Expedition.panel.find_child("BagSource_starter",true,false) as Button
			check(starter != null,"reference bag source bar exposes starter bags")
			if starter != null:
				await click(starter)
				await settle()
				check(not book.matches.is_empty() and book.matches.size() == int(starter_count(book)), "starter source lists exactly the configured starting bags")
				await click(Expedition.panel.find_child("BagSource_all",true,false))
				await settle()
				await click(Expedition.panel.find_child("BagFilterOptions",true,false))
				await settle()
			await click(Expedition.panel.find_child("BookRarityFilter",true,false))
			await settle()
			check(book.rarity_filter == "common" and book.page == 0,"bag filter resets the actual result page")
		if category == "recipes":
			if OS.get_cmdline_user_args().has("--book-detail-only"):
				var book = Expedition.menus.library
				var title: String = book.detail_entry.title
				await click(Expedition.panel.find_child("RecipeSearch",true,false))
				await settle()
				await click(Expedition.panel.find_child("RecipeTypeSearch",true,false))
				await settle()
				var search := Expedition.panel.find_child("RecipeSearchField",true,false) as LineEdit
				check(search != null,"desktop recipe picker offers explicit text search")
				if search != null:
					search.text = title
					search.text_submitted.emit(title)
					await settle()
					check(book.query == title and not book.matches.is_empty() and book.matches.all(func(entry): return title in str(entry.title)),"recipe search uses actual catalogue names")
			var ingredient: BaseButton = Expedition.panel.find_child("RecipeViewItem_0",true,false)
			if ingredient != null:
				var id: String = str(Expedition.menus.library.model.detail("recipes", Expedition.menus.library.detail_entry, 0).ingredients[0])
				await click(ingredient)
				await settle()
				check(Expedition.menus.library.category == "items" and Expedition.menus.library.selection == id, "recipe ingredient opens the matching item entry")
	if not OS.get_cmdline_user_args().has("--book-detail-only"):
		Expedition.close_popup()
		await craft_from_codex()

func finish_release_checks() -> void:
	await Expedition.return_to_title();await settle()
	var file=FileAccess.open(output.path_join("release-pages-report.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok":failures.is_empty(),"checks":checks,"failures":failures},"\t"));file.close()
	Game._begin_shutdown();await AssetStream.drain();get_tree().call_deferred("quit",0 if failures.is_empty() else 1)

func capture_three_routes() -> void:
	var flow: GameFlow = Expedition.flow
	var original: Dictionary = flow.run
	var candidate_run := original.duplicate(true)
	var planned: Array = []
	for seed in range(1400, 1500):
		candidate_run.rng.route = seed
		candidate_run.act = 2
		candidate_run.step = 3
		var generated: Dictionary = flow.encounters.generate_act(candidate_run)
		if not generated.ok:
			continue
		planned = flow.encounters.candidates(candidate_run)
		var kinds: Array = planned.map(func(candidate): return candidate.type)
		if planned.size()==3 and "normal_combat" in kinds and "danger_combat" in kinds and "elite_combat" in kinds:
			break
	check(planned.size()==3 and planned.any(func(candidate): return candidate.type=="danger_combat"),
		"configured encounter generator provides the reference mix of three combat routes")
	if planned.size()!=3:
		return
	candidate_run.route_candidates = planned
	flow.run = candidate_run
	await Expedition.show_routes()
	await settle()
	check(Expedition.panel.find_child("RouteGo_2",true,false)!=null, "third generated route has a real action")
	await shot("01c-three-routes")
	flow.run = original
	await Expedition.show_routes()
	await settle()

func craft_from_codex() -> void:
	var flow: GameFlow = Expedition.flow
	var recipe_id := "recipe_supply_vine_bow"
	var bow := flow._entry("supply_wooden_bow", "qa-bow")
	var ring := flow._entry("supply_vine_ring", "qa-ring")
	for cell: Vector2i in flow.placement.local_cells(bow):
		ring.x = maxi(int(ring.x), cell.x + 1)
	flow.run.build = {"width": 9, "height": 7, "bags": [flow._entry("bag_release_transport", "qa-bag")],
		"items": [bow, ring], "storage": [], "storage_capacity": 2}
	var candidates := CraftingManager.pve_candidates().filter(func(row): return row.recipe_id == recipe_id)
	check(flow.placement.validate(flow.run.build).ok and not candidates.is_empty(), "real codex recipe has valid adjacent ingredients")
	if candidates.is_empty():
		return
	Expedition.show_craft_confirmation(candidates[0])
	await settle()
	var confirm: BaseButton = Expedition.panel.find_child("BookConfirmCraft", true, false)
	check(confirm != null and not confirm.disabled, "known recipe uses the native preview to enable confirmation")
	if confirm != null and not confirm.disabled:
		await click(confirm)
		await settle()
		check(flow.run.build.items.size() == 1 and flow.run.build.items[0].definition_id == "supply_vine_bow",
			"codex confirms the original recipe transaction with the exact displayed ingredients")
	Expedition.close_popup()

func starter_count(book) -> int:
	var ids: Array = Expedition.db.rows("character_loadouts").map(func(row): return row.starting_bag_id)
	var bags: Array = Expedition.db.catalogue_rows("bags",book.model.snapshot().legacy)
	var expected := bags.filter(func(row): return row.id in ids or row.availability == "starter")
	for row in book.matches:
		if row.data not in expected: return -1
	return expected.size()
