extends Node
const REF=preload("res://PvE/UI/ReferenceCanvas.gd")
var output=""
var checks:Array=[]
var failures:Array=[]
var geometry:Dictionary={}
func _ready():
	process_mode=Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--qa-output="):output=arg.trim_prefix("--qa-output=")
	call_deferred("run_tests")
func check(value,message):
	checks.append({"ok":bool(value),"message":message})
	if not value:failures.append(message);print("REFERENCE_FAIL ",message)
func settle():
	await preload("res://PvE/tests/LoadingBarrier.gd").wait_idle(get_tree())
	for frame in 12:await get_tree().process_frame
func shot(name):
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output.path_join(name+".png"))
func rect_data(node:Control)->Array:
	var rect=node.get_global_rect()
	return [rect.position.x,rect.position.y,rect.size.x,rect.size.y]
func caption_of(button:Control,node_name:String="Caption")->Label:
	return button.get_node_or_null(node_name) as Label
## One shared standard for every button caption in the game: centred on both
## axes, inside its button, and sized from the shared ladder.
func check_caption(label:Label,button:Control,name:String,centred:bool=true):
	if label==null or not label.is_visible_in_tree():return
	check(label.horizontal_alignment==HORIZONTAL_ALIGNMENT_CENTER,name+": caption centred horizontally")
	check(label.vertical_alignment==VERTICAL_ALIGNMENT_CENTER,name+": caption centred vertically")
	var br=button.get_global_rect();var lr=label.get_global_rect()
	check(br.grow(4).encloses(lr),name+": caption stays inside its button")
	if centred:
		check(absf(lr.get_center().x-br.get_center().x)<=2.5,name+": caption centred on X")
		check(absf(lr.get_center().y-br.get_center().y)<=4.0,name+": caption centred on Y")
	var size=label.get_theme_font_size("font_size")
	check(size>=16 and REF.font_step(size)==size,name+": caption size "+str(size)+" is on the shared ladder")
func check_caption_block(labels:Array,button:Control,name:String):
	var block=Rect2();var first=true
	for label in labels:
		if label==null or not label.is_visible_in_tree():continue
		check(label.horizontal_alignment==HORIZONTAL_ALIGNMENT_CENTER,name+": caption line centred horizontally")
		var lr=label.get_global_rect()
		block=lr if first else block.merge(lr);first=false
	if first:return
	var br=button.get_global_rect()
	check(br.grow(2).encloses(block),name+": caption block stays inside its button")
	check(absf(block.get_center().x-br.get_center().x)<=2.5,name+": caption block centred on X")
	check(absf(block.get_center().y-br.get_center().y)<=3.0,name+": caption block centred on Y")
func capture_geometry(name:String,root:Node):
	var values={}
	for node in root.find_children("*","Control",true,false):
		if node.is_visible_in_tree() and (node is TextureRect or node is BaseButton):values[str(node.get_path())]=rect_data(node)
	geometry[name]=values
func click(control:Control):
	check(control!=null,"click target exists")
	if control==null:return
	var point=control.get_global_rect().get_center()
	print("CLICK ",control.name," ",point," panel ",Expedition.panel.position," ",Expedition.panel.visible)
	var motion=InputEventMouseMotion.new();motion.position=point;motion.global_position=point;get_viewport().push_input(motion,true)
	print("HOVER ",get_viewport().gui_get_hovered_control())
	# Deliver the click as one viewport action before another pointer event can arrive.
	for down in [true,false]:
		var event=InputEventMouseButton.new();event.position=point;event.global_position=point;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=down
		get_viewport().push_input(event,true)
	await get_tree().process_frame
func capture_workbook_shop_tooltip() -> void:
	var bow_id := "supply_blossom_bow"
	var definition: Dictionary = Expedition.flow.placement.definition(bow_id)
	var slot: Dictionary = Expedition.flow.run.shop.slots[0]
	var original := slot.duplicate(true)
	slot.definition_id = bow_id
	slot.price = int(definition.base_price)
	await Expedition.bridge.render_shop()
	await settle()
	var offer: Item = Game.shopSceneNode.slots[0].item
	check(is_instance_valid(offer) and offer.get_meta("pve_definition_id","") == bow_id,"reference tooltip shows the actual Blossom Bow")
	if is_instance_valid(offer):
		offer.gainFocus()
		await settle()
		check(is_instance_valid(offer.tooltip) and offer.tooltip.properties.size() >= 3,"reference item shows real combat properties")
		await shot("05c-workbook-blossom-bow")
		offer.hoverEnd()
		await settle()
	if "--hover-boundaries" in OS.get_cmdline_user_args():
		await check_hover_boundaries(offer)
	slot.merge(original,true)
	await Expedition.bridge.render_shop()
	await settle()

func move_pointer(point:Vector2):
	get_viewport().warp_mouse(point)
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	get_viewport().push_input(motion,true)
	for tick in 3:await get_tree().physics_frame

func pointer_enter(item:Item):
	await move_pointer(Vector2(916,72))
	var sprite:Sprite2D = item.sprite
	var point := (sprite.get_global_transform_with_canvas() * sprite.get_rect()).get_center()
	for shape in item.clickArea.get_children():
		if shape.has_meta("pve_pick_cell"):
			point = shape.get_global_transform_with_canvas().origin
			break
	await move_pointer(point)
	await settle()
	if not is_instance_valid(item.tooltip):
		print("PICK ",point," actual ",get_viewport().get_mouse_position()," gui ",get_viewport().gui_get_hovered_control()," pick ",item.clickArea.input_pickable," visible ",item.clickArea.is_visible_in_tree()," focused ",item.focus," hovered ",item.hovered_state)

func hover_capture(item:Item, label:String):
	var sprite:Sprite2D = item.sprite
	var target := sprite.get_global_transform_with_canvas() * sprite.get_rect()
	if is_instance_valid(item.inventory):
		var board:Node2D = item.inventory.tilemap
		for cell in item.occupiedCells:
			target = target.merge(board.get_global_transform_with_canvas() * Rect2(Vector2(cell)*item.inventory.cellSize,item.inventory.cellSize))
	var tip:Control = item.tooltip
	check(is_instance_valid(tip),label+": native detail opens")
	if not is_instance_valid(tip):return
	var bounds := tip.get_global_transform_with_canvas() * Rect2(Vector2.ZERO,tip.size)
	check(tip.is_visible_in_tree() and tip.modulate.a > 0.9,label+": detail actually visible")
	check(not bounds.intersects(target),label+": no overlap with rotated artwork")
	check(get_viewport().get_visible_rect().encloses(bounds),label+": entire parchment inside viewport")
	geometry[label]={"target":str(target),"tooltip":str(bounds),"viewport":str(get_viewport().get_visible_rect())}
	await shot(label)

func check_hover_boundaries(offer:Item):
	var original_pointer := get_viewport().get_mouse_position()
	# Place a real shop offer at the screen edge over the authored tooltip location.
	await pointer_enter(offer)
	await hover_capture(offer,"hover-default")
	check(is_instance_valid(offer.tooltip) and offer.tooltip.global_position.is_equal_approx(Vector2(1173,213)),"shop reference position retained when clear")
	offer.mouseExited()
	await settle()
	var original_pos := offer.global_position
	offer.global_position = Vector2(1870,185)
	await pointer_enter(offer)
	await hover_capture(offer,"hover-screen-edge")
	offer.mouseExited()
	await settle()
	offer.global_position = Vector2(1660,430)
	await pointer_enter(offer)
	await hover_capture(offer,"hover-edge")
	offer.mouseExited()
	offer.global_position = original_pos
	await settle()
	var original_build:Dictionary = Expedition.flow.run.build.duplicate(true)
	var build := original_build.duplicate(true)
	build.bags = [{"uid":"test_frame","definition_id":"bag_canvas_frame","x":2,"y":2,"rotation":0}]
	build.items = [{"uid":"test_bow","definition_id":"supply_blossom_bow","x":2,"y":2,"rotation":90}]
	Expedition.flow.run.build = build
	await Expedition.bridge.render_build(Game.PLAYER,build,Item.Owner.PlayerInventory)
	await settle()
	for item in Game.PLAYER.INVENTORY.getItems():
		if item.get_meta("pve_uid","") != "test_bow":continue
		await pointer_enter(item)
		check(item.occupiedCells.size()==3,"rotated native bow occupies three cells")
		check(item.occupiedCells[0].y == item.occupiedCells[2].y,"bow footprint runs horizontally after 90-degree rotation")
		await hover_capture(item,"hover-rotated")
		check(is_instance_valid(item.tooltip) and item.tooltip.global_position.is_equal_approx(Vector2(42,215)),"backpack reference position retained when clear")
		item.mouseExited()
		await settle()
		var inventory = item.inventory
		var board:Node2D = inventory.tilemap
		var board_origin := board.global_position
		var views := {}
		for view in inventory.getItems():views[view] = view.global_position
		board.global_position.x -= 830
		for view in views:view.global_position = views[view] - Vector2(830,0)
		await settle()
		await pointer_enter(item)
		await hover_capture(item,"hover-backpack-flip")
		item.mouseExited()
		board.global_position = board_origin
		for view in views:view.global_position = views[view]
		await settle()
	Expedition.flow.run.build = original_build
	await Expedition.bridge.render_build(Game.PLAYER,original_build,Item.Owner.PlayerInventory)
	var rules = preload("res://PvE/Rules/content/RuleText.gd").new(Expedition.db)
	var longest := ""
	var length := 0
	for row in Expedition.db.rows("items"):
		var description:String = rules.item(row.id,TranslationServer.get_locale())
		if description.length()>length:
			longest = row.id
			length = description.length()
	Expedition.flow.run.shop.slots[0].definition_id = longest
	await Expedition.bridge.render_shop()
	await settle()
	offer = Game.shopSceneNode.slots[0].item
	await pointer_enter(offer)
	if is_instance_valid(offer.tooltip):
		await hover_capture(offer,"hover-long-natural")
		var desc:RichTextLabel = offer.tooltip.descrLabel
		var prior := desc.get_theme_font_size("normal_font_size")
		desc.add_theme_font_size_override("normal_font_size",64)
		await settle()
		check(offer.tooltip.vboxcontainer.size.y > get_viewport().get_visible_rect().size.y,"large text fixture spans multiple screen heights")
		await hover_capture(offer,"hover-long")
		var tip = offer.tooltip
		var wheel := InputEventMouseButton.new()
		wheel.position = (offer.sprite.get_global_transform_with_canvas() * offer.sprite.get_rect()).get_center()
		wheel.global_position = wheel.position
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		for i in 40:
			for down in [true,false]:
				wheel.pressed = down
				get_viewport().push_input(wheel,true)
		await settle()
		check(tip.scroll_offset > 0 and is_equal_approx(tip.scroll_offset,tip.scroll_limit),"wheel reaches last line while target stays hovered")
		await hover_capture(offer,"hover-long-end")
		desc.add_theme_font_size_override("normal_font_size",prior)
	get_viewport().warp_mouse(Vector2(916,72))
	var leave := InputEventMouseMotion.new()
	leave.position = Vector2(916,72)
	leave.global_position = leave.position
	get_viewport().push_input(leave,true)
	await get_tree().physics_frame
	await settle()
	check(not is_instance_valid(offer.tooltip) or not offer.tooltip.is_visible_in_tree(),"boundary tooltip hides on exit")
	get_viewport().warp_mouse(original_pointer)

func run_tests():
	DirAccess.make_dir_recursive_absolute(output)
	while not Expedition.initialized:await get_tree().process_frame
	await settle();await shot("01-title")
	var hud_id = Expedition.hud_layer.get_instance_id()
	var dialog_id = Expedition.overlay.get_instance_id()
	check(Expedition.hud_layer.scene_file_path == "res://PvE/UI/HudLayer.tscn" and Expedition.overlay.scene_file_path == "res://PvE/UI/DialogLayer.tscn", "real editable HUD and dialog shell mounted")
	check(Expedition.art.layer.layer < Expedition.hud_layer.layer and Expedition.hud_layer.layer < Expedition.overlay.layer and Expedition.overlay.layer < Expedition.art.curtain.layer, "HUD, dialog and cloud preserve their draw order")
	var cloud_ticket=await Expedition.art.curtain.cover("qa_progress_overlay")
	check(Expedition.loading_screen.visible,"shared progress is visible during cloud cover")
	await shot("00-progress-over-cloud")
	await Expedition.art.curtain.reveal(cloud_ticket);await settle()
	capture_geometry("title",Expedition.art.ui)
	check(Expedition.art.ui.has_node("TitleExit"),"new title exit exists")
	for name in ["TitleStart","TitleExit","TitleNewRun"]:
		check_caption(caption_of(Expedition.art.ui.get_node(name)),Expedition.art.ui.get_node(name),"title "+name)
	await click(Expedition.art.ui.get_node("TitleSettings"));await settle();await shot("02-settings")
	capture_geometry("settings",Expedition.panel)
	check(Expedition.current_page=="SETTINGS","title settings receives a viewport click")
	var more := Expedition.panel.find_child("SettingsNextSheet",true,false) as TextureButton
	check(more != null and is_zero_approx(more.modulate.a),"title settings helper buttons do not cover the reference state")
	if more != null:
		more.grab_focus()
		await settle()
		check(is_equal_approx(more.modulate.a,1.0),"advanced settings remains available on keyboard focus")
	check(Expedition.modal_shield.is_visible_in_tree() and InputBlocker.isActive(), "settings owns modal shield and input lock")
	await click(Expedition.panel.find_child("CloseMenu",true,false));await settle()
	check(not Expedition.panel.visible and not Expedition.modal_shield.visible and not InputBlocker.isActive(), "closing settings releases shield and input lock")
	await click(Expedition.art.ui.get_node("TitleStart"));await settle();await shot("03-selection")
	capture_geometry("selection",Expedition.panel)
	check(Expedition.panel.find_child("BeginExpedition",true,false)!=null,"title start enters selection")
	var selection_page = Expedition.menus.shell.canvas.get_instance_id()
	var selection_epoch = Expedition.popup_epoch
	var selection_art = Expedition.panel.find_child("Ref_selection",true,false).get_instance_id()
	await click(Expedition.panel.find_child("RoleNext",true,false));await settle();await shot("04-selection-archer")
	check(Expedition.menus.runs.role=="archer","carousel changes draft role")
	check(Expedition.menus.shell.canvas.get_instance_id()==selection_page and Expedition.popup_epoch==selection_epoch and Expedition.panel.find_child("Ref_selection",true,false).get_instance_id()==selection_art,"carousel swaps the hero in place without rebuilding page or background")
	await click(Expedition.panel.find_child("ChooseLoadout",true,false));await settle()
	await click(Expedition.panel.find_child("ChooseDifficulty",true,false));await settle()
	check(Expedition.popup_epoch==selection_epoch,"loadout and difficulty cycles keep the same page")
	await click(Expedition.panel.find_child("RoleNext",true,false));await settle()
	check(Expedition.menus.runs.role=="alchemist","carousel reaches alchemist through input")
	var role_label: Label = Expedition.panel.find_child("SelectionRoleName",true,false)
	check(role_label != null and role_label.text == Expedition.t(Expedition.db.get_row("characters", "alchemist").name_key)
		and Expedition.panel.find_child("Ref_select_alchemist",true,false) != null, "selection label and portrait describe the same configured hero")
	await shot("04b-selection-alchemist")
	for role in ["gunslinger", "adventurer", "flame_boxer", "engineer", "armorer"]:
		await click(Expedition.panel.find_child("RoleNext",true,false))
		await settle()
		var selected: TextureRect = Expedition.panel.find_child("Ref_select_" + role,true,false)
		check(Expedition.menus.runs.role == role, "selection arrow reaches " + role)
		check(selected != null and selected.texture != null and selected.is_visible_in_tree(), "selection shows the matching portrait for " + role)
		check(role_label.text == Expedition.t(Expedition.db.get_row("characters",role).name_key), "selection shows the matching name for " + role)
		if role != "armorer":
			await shot("04-new-selection-" + role)
	await click(Expedition.panel.find_child("BeginExpedition",true,false));await settle()
	Expedition.flow.skip_tutorial()
	if Expedition.flow.screen_state=="ROUTE_SELECT":Expedition.flow.choose_route(0)
	await settle();await shot("05-shop")
	capture_geometry("shop",Expedition.art.ui)
	capture_geometry("shop-scenery",Expedition.art.scenery)
	var sign=Expedition.art.ui.get_node("ArtStartBattle")
	check_caption_block([sign.get_node("StageCaption"),sign.get_node("StageNumber")],sign,"shop start sign")
	check_caption(caption_of(Expedition.art.ui.get_node("Offer0/PriceTag"),"Price"),Expedition.art.ui.get_node("Offer0/PriceTag"),"shop price tag",false)
	check(Game.state==Game.State.Shop,"new selection reaches native shop")
	check(Expedition.hud_layer.get_instance_id() == hud_id and Expedition.overlay.get_instance_id() == dialog_id, "same HUD and dialog shell survive entering shop")
	check(Expedition.status.text == Expedition.t("ui.run_header", {"act": int(Expedition.flow.run.act), "step": int(Expedition.flow.run.step), "hp": ceili(float(Expedition.flow.run.health)), "max_hp": ceili(float(Expedition.flow.run.max_health)), "gold": int(Expedition.flow.run.gold)}), "HUD observes the authoritative run header")
	check(Game.STORAGEBOX.has_meta("art_storage_slots"),"storage uses squares painted on the supplied cloth")
	check(not is_instance_valid(Game.STORAGEBOX.pve_slot_root) or Game.STORAGEBOX.pve_slot_root.get_children().all(func(child):return child is ColorRect),"no added storage grid or numeric labels")
	var offer: Item = Game.shopSceneNode.slots[0].item
	if is_instance_valid(offer):
		offer.gainFocus()
		await settle()
		check(is_instance_valid(offer.tooltip) and offer.tooltip.texture.resource_path.ends_with("/tooltip_paper.png"),"actual shop tooltip uses the supplied parchment")
		await shot("05b-shop-tooltip")
		offer.hoverEnd()
		await settle()
		check(not is_instance_valid(offer.tooltip) or not offer.tooltip.is_visible_in_tree(), "item detail disappears on hover exit")
	if "--workbook-ui-state" in OS.get_cmdline_user_args():
		await capture_workbook_shop_tooltip()
	var original=Expedition.flow.run.build.duplicate(true)
	var generation=int(Expedition.flow.run.shop.get("refresh_count",0))
	await click(Expedition.art.ui.get_node("Action_refresh"));await settle();await shot("06-refresh")
	check(int(Expedition.flow.run.shop.refresh_count)>generation,"new refresh target changes actual shop generation")
	for index in Game.shopSceneNode.slots.size():
		var data=Expedition.bridge.slot_data(index)
		check(str(Game.shopSceneNode.slots[index].item.get_meta("pve_definition_id",""))==str(data.definition_id),"refresh synchronizes actual offer "+str(index))
	Expedition.show_codex();await settle();await shot("07-book-items")
	var catalogue = Expedition.menus.library
	var current_items: Array = catalogue.matches
	var current_bags: Array = catalogue.model.catalogue("bags", catalogue.catalogue_filters(""), 0, "", "").matches
	var current_entries: Array = current_items + current_bags
	var approved: Dictionary = preload("res://Code/Runtime/ViewModel/CodexContent.gd").VERIFIED_CURRENT_ART
	var checked_paths := {}
	for row in current_entries:
		checked_paths[row.id] = Expedition.bindings.texture_path(row.id)
	check(not current_items.is_empty() and not current_bags.is_empty() and current_entries.all(func(row):
		var path: String = checked_paths[row.id]
		return ResourceLoader.exists(path, "Texture2D") and (
			path == Expedition.bindings.replacement_path(row.id) or path == approved.get(row.id, ""))),
		"catalogue only shows replacement and explicitly verified current art")
	check(approved.keys().all(func(id): return checked_paths.get(id) == approved[id]),
		"catalogue includes all independently verified item and bag art")
	await click(Expedition.panel.find_child("ListNext",true,false));await settle()
	check(Expedition.menus.library.page==1,"book next button changes entries")
	var previous_selection: String = Expedition.menus.library.selection
	await click(Expedition.panel.find_child("DetailNext",true,false));await settle()
	check(Expedition.menus.library.selection != previous_selection, "right folio changes the selected live entry")
	var book = Expedition.menus.library
	book.query = "no_such_codex_entry_20261106"
	book.populate()
	check(book.matches.is_empty() and book.page == 0, "unmatched query clears results and clamps the old page")
	book.query = ""
	book.populate()
	await click(Expedition.panel.find_child("BookSeenFilter", true, false));await settle()
	await click(Expedition.panel.find_child("BookPoolFilter", true, false));await settle()
	check(book.owner_filter == "public" and not book.matches.is_empty() and book.matches.all(
		func(row): return str(row.definition.get("owner_pool", "public")) == "public"), "pool filter exposes only public catalogue entries")
	await click(Expedition.panel.find_child("BookTab_bags",true,false));await settle();await shot("08-book-bags")
	var unfiltered_bag_ids: Array = book.matches.map(func(row): return row.id)
	var wheel=InputEventMouseButton.new();wheel.button_index=MOUSE_BUTTON_WHEEL_UP;wheel.pressed=true;wheel.position=Vector2(1180,420)
	get_viewport().push_input(wheel,true);await settle()
	check(Expedition.menus.library.rotation==90,"blueprint rotates read-only geometry with the shop wheel control")
	await click(Expedition.panel.find_child("BookTab_recipes",true,false));await settle();await shot("09-book-recipes")
	var craft_toggle := Expedition.panel.find_child("BookCraftableFilter",true,false) as BaseButton
	check(craft_toggle != null and not craft_toggle.is_visible_in_tree(),"recipe filter belongs inside the filter menu")
	if craft_toggle != null and not craft_toggle.is_visible_in_tree():
		await click(Expedition.panel.find_child("BookSeenFilter",true,false));await settle()
	await click(craft_toggle);await settle()
	check(book.matches.all(func(row): return not row.candidate.is_empty()),
		"craftable chapter exposes only candidates returned by the original service")
	await click(Expedition.panel.find_child("BookTab_bags",true,false));await settle()
	check(not unfiltered_bag_ids.is_empty() and book.matches.map(func(row): return row.id) == unfiltered_bag_ids,
		"recipe-only craftable filter never hides another chapter")
	await click(Expedition.panel.find_child("BookTab_enemies",true,false));await settle();await shot("10-book-enemies")
	await click(Expedition.panel.find_child("BookTab_characters",true,false));await settle();await shot("10b-book-heroes")
	check(book.matches.size()==Expedition.db.rows("characters").size(),"hero catalogue uses actual role definitions")
	check(Expedition.flow.run.build==original,"all catalogue interactions preserve inventory")
	await click(Expedition.panel.find_child("CloseMenu",true,false));await settle()
	await click(Expedition.art.ui.get_node("ArtStartBattle"));await settle();await shot("11-combat")
	capture_geometry("combat",Expedition.art.ui)
	geometry["grid_origins"]=[Game.PLAYER.INVENTORY.tilemap.global_position,Game.OPPONENT.INVENTORY.tilemap.global_position]
	check_caption(caption_of(Expedition.art.ui.get_node("CombatSpeed"),"SpeedCaption"),Expedition.art.ui.get_node("CombatSpeed"),"combat speed")
	check(Game.state==Game.State.Combat,"new hanging sign starts native combat")
	check(Expedition.hud_layer.get_instance_id() == hud_id and Expedition.overlay.get_instance_id() == dialog_id, "same HUD and dialog shell survive combat")
	if Game.state==Game.State.Combat:
		await click(Expedition.art.ui.get_node("CombatPauseTarget"));await settle()
		check(Expedition.flow.combat_paused,"new pause target pauses playback")
		await click(Expedition.art.ui.get_node("CombatSpeed"));await settle()
		await shot("11b-combat-paused")
		await click(Expedition.art.ui.get_node("Action_combat_settings"));await settle();await shot("12-combat-settings")
		await click(Expedition.panel.find_child("SaveAndExit",true,false));await settle();await shot("13-saved-title")
		var run_id=Expedition.flow.saves.load_save("run").data.run_id
		await click(Expedition.art.ui.get_node("TitleStart"));await settle()
		check(Expedition.flow.run.run_id==run_id,"main start resumes the same saved run")
	await Expedition.return_to_title();await settle()
	await click(Expedition.art.ui.get_node("TitleNewRun"));await settle()
	check(Expedition.flow.screen_state=="MAIN_MENU" and str(Expedition.flow.run.get("state",""))=="RUN_RESULT","ending the current run stays on the main title")
	await click(Expedition.art.ui.get_node("TitleStart"));await settle()
	await click(Expedition.panel.find_child("BeginExpedition",true,false));await settle()
	check(Expedition.flow.screen_state=="ROUTE_SELECT","explicit new game reaches route selection")
	Expedition.show_settings();await settle()
	await click(Expedition.panel.find_child("SaveAndExit",true,false));await settle()
	check(Expedition.art.ui.has_node("TitleNewRun"),"saving from a route rebuilds main-menu new-game control")
	var beginnings=Expedition.loading_screen.history.filter(func(row):return row.event=="begin").map(func(row):return row.reason)
	for reason in ["startup","new_expedition","enter_shop","shop_to_combat","continue_run","return_to_title"]:check(reason in beginnings,"shared progress bar covers "+reason)
	check(Expedition.loading_screen.layer>Expedition.art.curtain.layer,"progress bar is above cloud layer")
	check(not Expedition.loading_screen.visible,"progress bar releases input after loading")
	var file=FileAccess.open(output.path_join("reference-layout-report.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok":failures.is_empty(),"checks":checks,"failures":failures,"geometry":geometry,"loading":Expedition.loading_screen.history},"\t"));file.close()
	Game._begin_shutdown();await AssetStream.drain();get_tree().call_deferred("quit",0 if failures.is_empty() else 1)
