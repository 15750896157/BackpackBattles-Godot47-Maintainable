extends RefCounted
## A two-page, read-only catalogue. Craft calls the existing explicit transaction.
const REF=preload("res://PvE/UI/ReferenceCanvas.gd")
const SLICES = preload("res://PvE/UI/BookReferenceSlices.gd")
const WORKBOOK = preload("res://PvE/UI/WorkbookPageSlices.gd")
const CODEX = preload("res://Code/Runtime/ViewModel/CodexVM.gd")
const PAGE_SIZE = CODEX.PAGE_SIZE
const CATEGORIES=[["items","造物录","Items"],["bags","行囊录","Bags"],["recipes","合成手札","Recipes"],["enemies","异闻录","Enemies"],["characters","英雄录","Heroes"],["rules","规则辞典","Rules"],["records","远征记录","Records"]]
const KEYS=["camp","book_cover","book_pages","bookmark_blue","bookmark_purple","bookmark_gold","bookmark_red","bookmark_green","button","button_blue","button_red","close","previous","next","book_entry","book_detail","badge_blue","badge_green","badge_gold","badge_purple","badge_red","result_reward_paper","recipe_row","recipe_detail","detail_title","entry","hero_description","bag_description"]
var owner
var ui
var category="items"
var query=""
var page=0
var only_seen=false
var _seen_by_chapter := {}
var _recipe_return := {}
var only_available=false
var record_mode=0
var owner_filter="all"
var rarity_filter="all"
var tag_filter="all"
var enemy_level="all"
var hero_filter="all"
var bag_source := "all"
var rotation=0
var selection=""
var detail_entry:Dictionary={}
var listing:VBoxContainer
var detail:VBoxContainer
var root:Control
var body:Control
var matches:Array=[]
var blueprint:Control
var tabs:Dictionary={}
var sliced_book: Control
var model: CODEX
var compact_details := false

func _init(host, shell):
	owner = host
	ui = shell
	model = CODEX.new(host.flow, host.detail_views.rules, host.t, ui.words,
		host.detail_views.definition_text, host.detail_views.tag_name, CraftingManager.pve_candidates,
		host.bindings.replacement_path, host.bindings.texture_path)
func show_page(section:String=""):
	if not section.is_empty() and section!=category:
		change_chapter(section)
	owner.detail_views.category=category
	root=ui.open_canvas("CRAFTING" if category=="recipes" and can_craft() else "CODEX",ui.words("图鉴与合成","Collection & crafting"))
	var ticket=owner.popup_epoch
	if not await AssetStream.prepare(REF.paths(KEYS),"popup") or ticket!=owner.popup_epoch:return
	REF.picture(root,"camp",Rect2(0,0,1920,1080),true)
	REF.picture(root,"book_cover",Rect2(127,80,1438,960),true)
	REF.picture(root,"book_pages",Rect2(163,116,1364,885),true)
	REF.button(root,"close",Rect2(1668,73,92,96),owner.view_return).name="CloseMenu"
	sliced_book = null
	var colors=["blue","purple","gold","red","green","blue","gold"]
	tabs.clear()
	for index in CATEGORIES.size():
		var entry=CATEGORIES[index];var tab=REF.button(root,"bookmark_"+colors[index],Rect2(1505,151+index*68,158,65),func():switch_page(entry[0]),ui.words(entry[1],entry[2]),24)
		tab.name="BookTab_"+entry[0];tab.modulate=Color.WHITE if category==entry[0] or SLICES.enabled(category) else Color(0.88,0.88,0.88)
		tab.set_meta("bookmark_texture", "bookmark_" + colors[index])
		tab.accessibility_name = ui.words(entry[1],entry[2])
		tab.tooltip_text = tab.accessibility_name
		tabs[entry[0]]=tab
		var caption := tab.get_child(0) as Label
		tab.focus_entered.connect(func(): caption.add_theme_color_override("font_color", Color("fff38d")))
		tab.focus_exited.connect(func(): caption.add_theme_color_override("font_color", REF.PAPER))
		if index > 0:
			var previous: TextureButton = tabs[CATEGORIES[index-1][0]]
			previous.focus_next = previous.get_path_to(tab)
			tab.focus_previous = tab.get_path_to(previous)
	apply_book_slices()
	body=Control.new();body.name="BookSpread";root.add_child(body)
	compact_details = use_compact_details()
	var window: Window = root.get_window()
	var resize := update_detail_layout.bind(root)
	window.size_changed.connect(resize)
	root.tree_exiting.connect(func(): window.size_changed.disconnect(resize), CONNECT_ONE_SHOT)
	populate();REF.fade_in(root)

func use_compact_details() -> bool:
	var area := DisplayServer.window_get_size()
	return area.x < 1000 or area.y < 560

func update_detail_layout(canvas: Control) -> void:
	if root != canvas or not is_instance_valid(body) or not body.is_inside_tree():
		return
	var compact := use_compact_details()
	if compact == compact_details:
		return
	compact_details = compact
	populate()
func can_craft() -> bool: return model.snapshot().can_craft
## 页签切换沿用角色选择页的过渡：整本书留在原地，只重画左右两页，
## 不再重建画布、也不整屏淡入。
func switch_page(section:String):
	if section==category:return
	change_chapter(section)
	owner.detail_views.category=category
	owner.current_page="CRAFTING" if category=="recipes" and can_craft() else "CODEX"
	apply_book_slices()
	refresh_tabs()
	populate()
func apply_book_slices() -> void:
	var enabled := SLICES.enabled(category)
	if enabled and not is_instance_valid(sliced_book):
		sliced_book = SLICES.mount(root)
	if is_instance_valid(sliced_book):
		sliced_book.visible = enabled
	for name in ["Ref_camp","Ref_book_cover","Ref_book_pages"]:
		root.get_node(name).visible = not enabled
	var close := root.get_node("CloseMenu") as TextureButton
	close.position = Vector2(1668,73) if not enabled else Vector2(1705,84)
	close.size = Vector2(92,96) if not enabled else Vector2(56,57)
	close.accessibility_name = ui.words("关闭图鉴","Close catalogue")
	close.tooltip_text = close.accessibility_name
	close.modulate.a = 1.0
	for index in CATEGORIES.size():
		var tab: TextureButton = tabs[CATEGORIES[index][0]]
		var key: String = tab.get_meta("bookmark_texture")
		var rect := Rect2(1505,151+index*68,158,65)
		if enabled and index < SLICES.FLAGS.size():
			rect = SLICES.FLAGS[index]
			rect.size.y = 68
		elif enabled:
			rect = Rect2(1525, 511 + (index - 5) * 69, 133, 65)
		tab.position = rect.position
		tab.size = rect.size
		tab.texture_normal = SLICES.texture(key) if enabled else REF.texture(key)
		tab.stretch_mode = TextureButton.STRETCH_SCALE if enabled else TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		var label := tab.get_child(0) as Label
		label.show()
		label.size = rect.size
		REF.bind_text(label, tab.accessibility_name, rect.size, 24, Color("fff38d") if tab.has_focus() else REF.PAPER, 3)
		REF.center_label(label)
		SLICES.reveal_on_focus(tab, false)

func change_chapter(section: String) -> void:
	_seen_by_chapter[category] = only_seen
	category = section
	page = 0
	selection = ""
	rotation = 0
	detail_entry = {}
	reset_chapter_filters()

func reset_chapter_filters() -> void:
	only_seen = _seen_by_chapter.get(category, false)
	query = ""
	only_available = false
	owner_filter = "all"
	rarity_filter = "all"
	tag_filter = "all"
	enemy_level = "all"
	hero_filter = "all"
	bag_source = "all"

func refresh_tabs():
	for key in tabs:
		var tab=tabs[key]
		if is_instance_valid(tab) and not tab.get_meta("quiet_book_control",false):
			tab.modulate=Color.WHITE if key==category or SLICES.enabled(category) else Color(0.88,0.88,0.88)
func cycle_filter(key:String,values:Array):
	var value=get(key);set(key,values[(values.find(value)+1)%values.size()]);page=0;selection="";populate()
func filter_button(caption:String,rect:Rect2,callback:Callable,name:String):
	var button=REF.button(body,"button",rect,callback,caption,20);button.name=name
	for label in button.get_children():
		if label is Label:label.add_theme_color_override("font_color",REF.INK);label.add_theme_constant_override("outline_size",0)
func populate(requested_recipe: String = ""):
	if not is_instance_valid(body) or not body.is_inside_tree():return
	ui.clear(body);owner.popup_epoch+=1;owner.bindings.texture_cache.clear()
	# Keep only this sheet's frame, then request its visible thumbnails. Previous
	# pages cancel through the same revision/epoch guards as every other popup.
	AssetStream.hold(REF.paths(KEYS),"popup")
	if category in ["rules","records"]:other_pages();return
	if category == "recipes":
		var external_id := str(owner.menus.runs.selected_recipe.get("recipe_id", ""))
		if requested_recipe.is_empty() and not external_id.is_empty():
			requested_recipe = external_id
			query = ""
			owner_filter = "all"
			rarity_filter = "all"
			tag_filter = "all"
		owner.menus.runs.selected_recipe = {}
		if not _recipe_return.is_empty():
			if requested_recipe.is_empty():
				requested_recipe = _recipe_return.id
				page = _recipe_return.page
				query = _recipe_return.query
				only_seen = _recipe_return.seen
				only_available = _recipe_return.available and can_craft()
				owner_filter = _recipe_return.pool
				rarity_filter = _recipe_return.rarity
				tag_filter = _recipe_return.tag
			_recipe_return = {}
	var result := model.catalogue(category, catalogue_filters(query), page, selection, requested_recipe)
	matches = result.matches
	page = result.page
	owner_filter = result.pool
	var selected: Dictionary = result.selected
	if not selected.is_empty():
		selection = selected.id
	filters(result.options)
	if category == "characters":
		for index in range(result.visible.size(), PAGE_SIZE):
			SLICES.picture(body,"card_hero",SLICES.card_rect(index))
	var use_rows: bool = category in ["bags","recipes"]
	for index: int in result.visible.size():
		var entry: Dictionary = result.visible[index]
		var column := index % 2
		var y := 252 + (index / 2) * 306
		var card=Button.new();card.position=Vector2(217+column*304,y);card.size=Vector2(290,292);card.name="BookEntry_"+entry.id;card.set_meta("definition_id",entry.id)
		if use_rows:
			var bag: bool = category == "bags"
			var stride := 126 if bag else 131
			card.position = Vector2(212 if bag else 245,(265 if bag else 257) + index*stride)
			card.size = Vector2(577,stride-8)
		var normal:=StyleBoxFlat.new()
		normal.bg_color=Color(0.42,0.39,0.30,0.37)
		normal.set_corner_radius_all(12)
		normal.set_border_width_all(1)
		normal.border_color=Color(0.48,0.39,0.26,0.52)
		var hover:=normal.duplicate() as StyleBoxFlat;hover.bg_color=Color(0.95,0.88,0.68,0.80);hover.border_color=Color(0.66,0.46,0.18,0.75)
		var highlighted:=normal.duplicate() as StyleBoxFlat;highlighted.bg_color=Color(0.92,0.83,0.62,0.65);highlighted.set_border_width_all(3);highlighted.border_color=Color(0.78,0.54,0.18,0.95)
		var focus:=normal.duplicate() as StyleBoxFlat;focus.bg_color=Color.TRANSPARENT;focus.border_color=Color(0.78,0.54,0.18,0.8)
		card.add_theme_stylebox_override("normal",highlighted if entry.id==selection else normal)
		card.add_theme_stylebox_override("hover",hover)
		card.add_theme_stylebox_override("pressed",highlighted)
		card.add_theme_stylebox_override("focus",focus)
		card.add_theme_stylebox_override("disabled",normal)
		if SLICES.enabled(category):
			if not use_rows:
				var bounds := SLICES.card_rect(index)
				card.position = bounds.position
				card.size = bounds.size
			var key := "card_item" if category == "items" else "card_hero"
			var styles = SLICES
			if category in ["bags","recipes","enemies"]:
				key = {"bags":"bag_row","recipes":"bag_row","enemies":"enemy_card"}[category]
				styles = WORKBOOK
			var row_tint := Color(1.055,1.055,1.065) if category == "bags" and entry.id == selection else Color.WHITE
			card.add_theme_stylebox_override("normal", styles.style(key,row_tint))
			card.add_theme_stylebox_override("hover", styles.style(key, Color(1.03,1.03,1.02)))
			card.add_theme_stylebox_override("pressed", styles.style(key, Color(0.98,0.98,0.97)))
			if entry.id == selection:
				var outline := Panel.new()
				var stroke := StyleBoxFlat.new()
				stroke.bg_color = Color.TRANSPARENT
				stroke.border_color = Color("b29953") if use_rows else Color(0.53,0.42,0.27,0.32)
				stroke.set_border_width_all(2 if use_rows else 1)
				stroke.set_corner_radius_all(12)
				outline.add_theme_stylebox_override("panel",stroke)
				outline.size = card.size
				outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
				card.add_child(outline)
		body.add_child(card);card.pressed.connect(func():selection=entry.id;rotation=0;populate())
		var split_item: bool = category == "items"
		var image: TextureRect = ui.picture(card,null,Vector2.ZERO)
		image.name = "BookEntryIcon"
		image.set_meta("definition_id", entry.id)
		var icon_rect := Rect2(22,58,258,234) if category in ["characters","enemies"] else Rect2(31,73,228,176)
		if use_rows:
			icon_rect = Rect2(441,13,91,card.size.y-26) if category == "bags" else Rect2(423,10,130,card.size.y-20)
		elif split_item:
			icon_rect = Rect2(155,52,139,203)
		image.position = icon_rect.position
		image.size = icon_rect.size
		if category == "bags":
			owner.detail_views.fill_icon(weakref(image),entry.id,owner.popup_epoch)
			image.modulate = bag_art_tint(entry.id)
		elif category=="enemies":image.texture=owner.menus.journey.portrait(enemy_node(entry.data))
		elif category=="characters":owner.detail_views.fill_picture(weakref(image),REF.path("select_"+str(entry.id)),owner.popup_epoch)
		else:owner.detail_views.fill_icon(weakref(image),entry.id,owner.popup_epoch)
		if not entry.known:image.modulate=Color(0.16,0.14,0.11)
		if entry.known and category!="bags": draw_badge(card,entry,Rect2(140,17,140,37) if category=="recipes" else Rect2())
		var text_width := 121.0 if category=="recipes" else 372.0 if use_rows else 132.0 if split_item else 147.0
		var title_rect := Rect2(124,14,text_width,36) if not use_rows and not split_item else Rect2(20,82 if split_item else 47,text_width,39)
		if category=="recipes": title_rect = Rect2(13,14,123,47)
		elif category=="bags": title_rect = Rect2(16,9,374,39)
		var caption_text: String = entry.title
		if category == "recipes":
			var number: int = owner.db.rows("recipes").find(entry.data)+1
			caption_text = ui.words("配方 %03d","Recipe %03d") % number if entry.known else ui.words("配方 ???","Recipe ???")
			card.tooltip_text = entry.title
			card.accessibility_name = entry.title
		var title := REF.text(card, caption_text, title_rect, 25)
		title.name = "BookEntryTitle"
		if split_item: SLICES.fit_text(title, title_rect.size, 29)
		if use_rows:
			title.add_theme_font_size_override("font_size",25 if category == "bags" else 23)
			title.add_theme_color_override("font_color",Color("483322"))
			title.set_meta("book_light_ink",true)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		if category == "characters": title.hide()
		if use_rows or split_item:
			var subtitle_top: float = card.size.y - (54.0 if category=="bags" else 34.0)
			var subtitle: String = model.subtitle(category, entry)
			if split_item and entry.known:
				var count: int = owner.flow.placement.local_cells({"definition_id":entry.id}).size()
				subtitle = ui.words("占格：%d 格","Cells: %d") % count
			if category == "recipes" and entry.known:
				var ingredient_names: PackedStringArray = []
				for id: String in model.recipe_ingredients(entry):
					ingredient_names.append(owner.t(owner.flow.placement.definition(id).get("name_key",id)))
				subtitle = " + ".join(ingredient_names) + "\n= " + entry.title
			var caption := REF.text(card, subtitle, Rect2(19,subtitle_top-(13 if category == "recipes" else 5),card.size.x-36 if split_item else 368.0,33),24 if split_item else 20,Color("393022") if split_item else Color("725540"))
			caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
			if category == "recipes":
				caption.position = Vector2(19, 61)
				SLICES.fit_text(caption, Vector2(393, 51), 23)
			if split_item:
				caption.add_theme_font_size_override("font_size",25)
			else:
				caption.set_meta("book_light_ink",true)
				caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	page_buttons(body, result.count, populate)
	if not selected.is_empty():
		show_detail(selected)
		detail_navigation(selected.id)
	else:
		REF.text(body,ui.words("暂无符合条件的内容","No matching entries"),Rect2(938,440,540,150),28)
	if SLICES.enabled(category):
		var filter_menu := body.get_node_or_null("BookDiscoveryMenu")
		if filter_menu != null:
			body.move_child(filter_menu, body.get_child_count()-1)
		SLICES.apply_font(body)
func catalogue_filters(search: String) -> Dictionary:
	return {
		"seen": only_seen, "available": only_available, "pool": owner_filter,
		"rarity": rarity_filter, "tag": tag_filter, "query": search,
		"enemy_level": enemy_level, "hero": hero_filter, "bag_source":bag_source,
	}

func filters(options: Dictionary) -> void:
	if category in ["items","characters"]:
		reference_filters(options)
		return
	var context := model.snapshot()
	var entries: Array = []
	entries.append([
		ui.words("已发现 ▾","Discovered ▾") if only_seen else ui.words("全部 ▾","All ▾"),
		toggle_discovered, "BookSeenFilter", true,
	])
	if category == "enemies":
		var level_caption: String = ui.words("等级","Level")
		if enemy_level != "all":
			level_caption = ui.words("首领","Boss") if enemy_level == "boss" else ui.words("%s 级","Lv. %s") % enemy_level
		entries.append([level_caption, cycle_filter.bind("enemy_level",options.levels), "BookLevelFilter", enemy_level!="all"])
	else:
		var pool_caption: String = ui.words("归属","Pool") if owner_filter=="all" else ui.words("公共","Public") if owner_filter=="public" else owner.t("character."+owner_filter+".name")
		entries.append([pool_caption, cycle_filter.bind("owner_filter",context.pools), "BookPoolFilter", owner_filter!="all"])
		var rarity_caption: String = ui.words("稀有度","Rarity") if rarity_filter=="all" else owner.t("rarity."+rarity_filter+".name")
		entries.append([rarity_caption, cycle_filter.bind("rarity_filter",["all","common","rare","legendary"]), "BookRarityFilter", rarity_filter!="all"])
	var tag_caption: String = ui.words("标签","Tags") if tag_filter=="all" else owner.detail_views.tag_name(tag_filter)
	entries.append([tag_caption, cycle_filter.bind("tag_filter",options.tags), "BookTagFilter", tag_filter!="all"])
	if category == "recipes":
		recipe_filters(entries)
		return
	if category == "bags":
		bag_filters(entries,options.bag_sources)
		return
	var filter_bar_rect := Rect2(217,184,594,48)
	SLICES.picture(body,"filter_item",filter_bar_rect)
	var width := filter_bar_rect.size.x / entries.size()
	for index in entries.size():
		var filter: Array = entries[index]
		segment_button(filter[0], Rect2(filter_bar_rect.position+Vector2(2+index*width,1),Vector2(width-4,filter_bar_rect.size.y-2)), filter[1], filter[2], filter[3])

func filter_options(entries: Array, origin: Vector2) -> PanelContainer:
	var menu := PanelContainer.new()
	menu.name = "BookDiscoveryMenu"
	menu.position = origin
	menu.custom_minimum_size.x = 214
	menu.z_index = 10
	body.add_child(menu)
	var choices := VBoxContainer.new()
	menu.add_child(choices)
	for action: Array in entries:
		var option := Button.new()
		option.name = action[2] if action[2] != "BookSeenFilter" else "BookDiscoveryOption"
		option.text = action[0]
		option.custom_minimum_size.y = 44
		option.pressed.connect(action[1])
		choices.add_child(option)
	menu.hide()
	return menu

func bag_filters(entries: Array, counts: Dictionary) -> void:
	var menu := filter_options(entries,Vector2(203,242))
	var heading := REF.zone(body,Rect2(202,137,270,46),func():menu.visible=not menu.visible,ui.words("更多筛选","More filters"))
	heading.name = "BagFilterOptions"
	book_text(body,ui.words("获取来源：","Source:"),Rect2(216,134,270,40),25,Color("33291b"))
	SLICES.picture(body,"filter_item",Rect2(192,181,619,54))
	var left := 193
	var names := [ui.words("全部行囊","All bags"),ui.words("初始行囊","Starting"),ui.words("商店购买","Shop"),ui.words("首领奖励","Boss loot")]
	for i in names.size():
		var key: String = ["all","starter","shop","boss_reward"][i]
		var width: int = [116,167,167,166][i]
		var caption := "%s\n(%d)" % [names[i],counts[key]]
		var button: Button = segment_button(caption,Rect2(left,181,width,54),func():bag_source=key;page=0;selection="";populate(),"BagSource_"+key,bag_source==key)
		button.add_theme_font_size_override("font_size",18)
		button.add_theme_constant_override("line_spacing",-3)
		for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
			button.add_theme_color_override(state,REF.INK if bag_source == key else Color("fff0d5"))
		left += width

func recipe_filters(entries: Array) -> void:
	SLICES.picture(body,"filter_item",Rect2(235,186,394,51))
	var actions := [entries[0],entries[2],entries[3]]
	if can_craft():
		actions.append([ui.words("查看全部" if only_available else "只看可合成","All recipes" if only_available else "Craftable only"),
			func(): only_available=not only_available;page=0;populate(), "BookCraftableFilter"])
	var menu := filter_options(actions,Vector2(235,237))
	segment_button(ui.words("可合成 ▼","Craftable ▼") if only_available else entries[0][0],Rect2(235,186,200,51),func():menu.visible=not menu.visible,"BookSeenFilter",true)
	var pool: Array = entries[1]
	var pool_label: String = ui.words("角色归属","Class") if owner_filter=="all" else pool[0]
	segment_button(pool_label,Rect2(436,186,193,51),pool[1],pool[2],pool[3])
	var caption: String = ui.words("查找配方","Find recipe") if query.is_empty() else ui.words("已筛选","Filtered")
	var search_button: Button = segment_button(caption, Rect2(650,186,180,51), toggle_recipe_picker, "RecipeSearch", true)
	search_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	search_button.tooltip_text = caption if query.is_empty() else query

func show_book_picker(name: String, origin: Vector2, choices: Array, picker_page: int = 0) -> void:
	var previous := body.get_node_or_null(name)
	if previous != null:
		body.remove_child(previous)
		previous.queue_free()
	const CHOICES_PER_PAGE := 6
	var page_count := maxi(1, ceili(choices.size() / float(CHOICES_PER_PAGE)))
	var first := picker_page * CHOICES_PER_PAGE
	var menu := filter_options(choices.slice(first, first + CHOICES_PER_PAGE), origin)
	menu.name = name
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("eedfb4")
	fill.border_color = Color("a47642")
	fill.set_border_width_all(2)
	fill.set_corner_radius_all(7)
	menu.add_theme_stylebox_override("panel", fill)
	menu.custom_minimum_size.x = 338
	var list := menu.get_child(0) as VBoxContainer
	var face := SLICES.book_font()
	for button: Button in list.get_children():
		button.custom_minimum_size.y = 54
		var font_size := 24
		while font_size > 16 and face.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > 306:
			font_size -= 1
		button.add_theme_font_size_override("font_size", font_size)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.tooltip_text = button.text
	var navigation := HBoxContainer.new()
	list.add_child(navigation)
	var back := Button.new()
	back.name = "PickerPrevious"
	back.text = ui.words("上一页","Previous")
	back.disabled = picker_page == 0
	back.custom_minimum_size = Vector2(100, 50)
	back.pressed.connect(show_book_picker.bind(name, origin, choices, picker_page - 1))
	navigation.add_child(back)
	var counter := Label.new()
	counter.text = "%d/%d" % [picker_page + 1, page_count]
	counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	navigation.add_child(counter)
	var forward := Button.new()
	forward.name = "PickerNext"
	forward.text = ui.words("下一页","Next")
	forward.disabled = picker_page + 1 >= page_count
	forward.custom_minimum_size = Vector2(100, 50)
	forward.pressed.connect(show_book_picker.bind(name, origin, choices, picker_page + 1))
	navigation.add_child(forward)
	SLICES.apply_font(menu)
	menu.show()

func toggle_recipe_picker() -> void:
	var open_picker := body.get_node_or_null("BookRecipePicker")
	if open_picker != null:
		body.remove_child(open_picker)
		open_picker.queue_free()
		return
	var result := model.catalogue("recipes", catalogue_filters(""), 0, "", "")
	var actions := []
	actions.append([ui.words("显示全部配方","Show all recipes"), apply_recipe_search.bind(""), "RecipeClearSearch"])
	actions.append([ui.words("键入名称","Type a name"), open_recipe_text_search, "RecipeTypeSearch"])
	var names := {}
	for entry: Dictionary in result.matches:
		if entry.known and not names.has(entry.title):
			names[entry.title] = true
			actions.append([entry.title, select_recipe_from_picker.bind(entry), "RecipeChoice_" + str(entry.id)])
	show_book_picker("BookRecipePicker", Vector2(485, 240), actions)


func select_recipe_from_picker(entry: Dictionary) -> void:
	query = entry.title
	page = 0
	selection = entry.id
	rotation = 0
	populate(str(entry.data.id))

func open_recipe_text_search() -> void:
	var picker := body.get_node_or_null("BookRecipePicker")
	if picker != null:
		body.remove_child(picker)
		picker.queue_free()
	var trigger := body.get_node_or_null("RecipeSearch")
	if trigger != null:
		trigger.hide()
	var search := LineEdit.new()
	search.name = "RecipeSearchField"
	search.position = Vector2(650,186)
	search.size = Vector2(180,51)
	search.placeholder_text = ui.words("搜索","Search")
	search.text = query
	search.clear_button_enabled = true
	search.alignment = HORIZONTAL_ALIGNMENT_CENTER
	search.add_theme_font_size_override("font_size",24)
	search.add_theme_color_override("font_color",Color("4e3d2b"))
	search.add_theme_color_override("font_placeholder_color",Color("6d634f"))
	var style := StyleBoxFlat.new()
	style.bg_color = Color("a6a08d")
	style.set_corner_radius_all(9)
	search.add_theme_stylebox_override("normal",style)
	var focus := style.duplicate() as StyleBoxFlat
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = Color("a47642")
	focus.set_border_width_all(2)
	search.add_theme_stylebox_override("focus",focus)
	body.add_child(search)
	search.grab_focus()
	search.text_submitted.connect(apply_recipe_search)
	search.text_changed.connect(func(value: String):
		if value.is_empty() and not query.is_empty():
			apply_recipe_search.call_deferred(value))

func apply_recipe_search(value: String) -> void:
	query = value.strip_edges()
	page = 0
	selection = ""
	populate()

func reference_filters(options: Dictionary) -> void:
	var is_hero: bool = category == "characters"
	SLICES.picture(body, "filter_hero" if is_hero else "filter_item", Rect2(228,183,600,54))
	var tag_caption: String = ui.words("标签","Tags") if tag_filter=="all" else owner.detail_views.tag_name(tag_filter)
	segment_button(tag_caption, Rect2(669,184,150,52), cycle_filter.bind("tag_filter",options.tags), "BookTagFilter", tag_filter!="all")
	if is_hero:
		segment_button(ui.words("全部 ▼","All ▼"), Rect2(229,184,218,52), clear_hero_filters, "BookHeroAll", true)
		var hero_caption: String = ui.words("流派","Class") if hero_filter=="all" else owner.t("character."+hero_filter+".name")
		segment_button(hero_caption, Rect2(452,184,207,52), cycle_filter.bind("hero_filter",options.heroes), "BookHeroFilter", hero_filter!="all")
		return
	var menu := PanelContainer.new()
	menu.name = "BookDiscoveryMenu"
	menu.position = Vector2(229,237)
	menu.custom_minimum_size.x = 224
	menu.z_index = 10
	var menu_style := StyleBoxFlat.new()
	menu_style.bg_color = Color("eedfb4")
	menu_style.border_color = Color("a47642")
	menu_style.set_border_width_all(2)
	menu_style.set_corner_radius_all(7)
	menu.add_theme_stylebox_override("panel",menu_style)
	body.add_child(menu)
	var choices := VBoxContainer.new()
	menu.add_child(choices)
	var pools: Array = model.snapshot().pools
	for value in pools:
		var caption: String = ui.words("全部条目","All entries") if value=="all" else ui.words("公共","Public") if value=="public" else owner.t("character."+value+".name")
		var choice := Button.new()
		choice.text = caption
		choice.custom_minimum_size.y = 42
		if value == "public": choice.name = "BookPoolFilter"
		choice.pressed.connect(set_item_filter.bind(false,value))
		choices.add_child(choice)
	var seen := Button.new()
	seen.text = ui.words("已发现","Discovered")
	seen.custom_minimum_size.y = 42
	seen.pressed.connect(set_item_filter.bind(true,"all"))
	choices.add_child(seen)
	for choice in choices.get_children():
		for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
			choice.add_theme_color_override(key,REF.INK)
	menu.hide()
	var pool_caption: String = ui.words("已发现 ▼","Discovered ▼") if only_seen else ui.words("全部 ▼","All ▼")
	if owner_filter != "all":
		pool_caption = ui.words("公共 ▼","Public ▼") if owner_filter=="public" else owner.t("character."+owner_filter+".name")+" ▼"
	var filter_button: Button = segment_button(pool_caption, Rect2(229,184,218,52), func():
		menu.visible = not menu.visible
		if menu.visible: choices.get_child(0).grab_focus(), "BookSeenFilter", true)
	filter_button.tooltip_text = ui.words("筛选已发现物品或职业归属","Filter discovery or item pool")
	var rarity_caption: String = ui.words("稀有","Rarity") if rarity_filter=="all" else owner.t("rarity."+rarity_filter+".name")
	segment_button(rarity_caption, Rect2(453,184,154,52), cycle_filter.bind("rarity_filter",["all","common","rare","legendary"]), "BookRarityFilter", rarity_filter!="all")

func clear_hero_filters() -> void:
	hero_filter = "all"
	tag_filter = "all"
	page = 0
	selection = ""
	populate()

func set_item_filter(discovered: bool, pool: String) -> void:
	only_seen = discovered
	owner_filter = pool
	page = 0
	selection = ""
	populate()

func toggle_discovered() -> void:
	only_seen = not only_seen
	only_available = false
	page = 0
	selection = ""
	populate()

func filter_bar(rect:Rect2):
	var bar=Panel.new();bar.name="BookFilterBar";bar.position=rect.position;bar.size=rect.size
	bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var style=StyleBoxFlat.new()
	style.bg_color=Color(0.43,0.41,0.34,0.40)
	style.set_corner_radius_all(9)
	bar.add_theme_stylebox_override("panel",style)
	body.add_child(bar)
func segment_button(caption:String,rect:Rect2,callback:Callable,name:String,active:bool):
	var button=Button.new();button.name=name;button.text=caption
	button.position=rect.position;button.size=rect.size
	button.alignment=HORIZONTAL_ALIGNMENT_CENTER
	button.focus_mode=Control.FOCUS_ALL
	button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font",Expedition.ui_font)
	button.add_theme_font_size_override("font_size", (27 if name in ["BookHeroAll","BookSeenFilter"] else 29) if SLICES.enabled(category) else 20)
	if SLICES.enabled(category) and name in ["BookHeroAll","BookSeenFilter"]:
		button.set_meta("book_light_ink",true)
	for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		button.add_theme_color_override(key,Color("262012") if SLICES.enabled(category) else REF.INK)
	var normal=StyleBoxFlat.new()
	normal.bg_color=Color("f6d78c") if active else Color.TRANSPARENT
	normal.set_corner_radius_all(8)
	normal.set_border_width_all(1)
	normal.border_color=Color("a47642") if active else Color.TRANSPARENT
	var hover=normal.duplicate() as StyleBoxFlat;hover.bg_color=Color(0.97,0.90,0.72,0.95);hover.border_color=Color(0.47,0.34,0.19,0.5)
	var pressed=normal.duplicate() as StyleBoxFlat;pressed.bg_color=Color(0.88,0.75,0.51,0.95)
	button.add_theme_stylebox_override("normal",normal)
	button.add_theme_stylebox_override("hover",hover)
	button.add_theme_stylebox_override("pressed",pressed)
	button.add_theme_stylebox_override("focus",normal)
	button.add_theme_stylebox_override("disabled",normal)
	if SLICES.enabled(category):
		var key := "filter_active_hero" if category=="characters" else "filter_active_item"
		button.add_theme_stylebox_override("normal", SLICES.style(key) if active else StyleBoxEmpty.new())
		button.add_theme_stylebox_override("hover", SLICES.style(key, Color(1.0,1.0,0.92)))
		button.add_theme_stylebox_override("pressed", SLICES.style(key, Color(0.89,0.87,0.8)))
	button.pressed.connect(callback)
	body.add_child(button)
	return button
func page_buttons(parent:Node,count:int,callback:Callable):
	var previous := folio_button(parent, Rect2(220,938,130,43), false, func():page=maxi(0,page-1);selection="";callback.call())
	previous.name = "ListPrevious"
	previous.disabled = page == 0
	REF.text(parent, "(%d/%d)" % [page+1,count], Rect2(409,933,240,43) if SLICES.enabled(category) else Rect2(395,938,240,43), 29 if SLICES.enabled(category) else 24)
	var next := folio_button(parent, Rect2(682,938,130,43), true, func():page=mini(count-1,page+1);selection="";callback.call())
	next.name = "ListNext"
	next.disabled = page+1 >= count

func folio_button(parent: Node, rect: Rect2, forward: bool, callback: Callable) -> TextureButton:
	var caption: String = ui.words("下一页","Next") if forward else ui.words("上一页","Previous")
	if SLICES.enabled(category):
		return SLICES.button(parent, "page_button", Rect2(rect.position-Vector2(0,4),Vector2(140 if rect.position.x<700 else 154,36)), callback, caption, 30)
	var button := REF.button(parent, "button", rect, callback, caption, 23)
	button.stretch_mode = TextureButton.STRETCH_SCALE
	var label := button.get_child(0) as Label
	label.add_theme_color_override("font_color", REF.INK)
	label.add_theme_constant_override("outline_size", 0)
	return button

func detail_navigation(selected_id: String) -> void:
	var index := matches.find_custom(func(entry): return entry.id == selected_id)
	if index < 0:
		return
	if category == "bags":
		var jump: Button = segment_button(ui.words("跳至行囊","Go to bag"), Rect2(889,926,202,51),
			toggle_bag_picker.bind(index), "BookBagJump", true)
		jump.tooltip_text = matches[index].title
	else:
		var previous := folio_button(body,Rect2(917,938,130,43),false,select_detail.bind(index-1))
		previous.name = "DetailPrevious"
		previous.disabled = index == 0
	REF.text(body, "(%d/%d)" % [index+1,matches.size()], Rect2(1092,933 if SLICES.enabled(category) else 938,220,43), 29 if SLICES.enabled(category) else 24)
	var next := folio_button(body, Rect2(1352,938,130,43), true, select_detail.bind(index+1))
	next.name = "DetailNext"
	next.disabled = index+1 >= matches.size()

func toggle_bag_picker(index: int) -> void:
	var open_picker := body.get_node_or_null("BookBagPicker")
	if open_picker != null:
		body.remove_child(open_picker)
		open_picker.queue_free()
		return
	var choices := []
	for i in matches.size():
		var entry: Dictionary = matches[i]
		choices.append([entry.title, select_detail.bind(i), "BagChoice_" + str(i)])
	show_book_picker("BookBagPicker", Vector2(888, 380), choices, floori(index / 6.0))

func select_detail(index: int) -> void:
	if index < 0 or index >= matches.size():
		return
	var page_size := CODEX.page_size_for(category)
	page = index / page_size
	selection = matches[index].id
	rotation = 0
	populate()
func blueprint_angles(id: String) -> Array:
	var angles: Array = owner.flow.placement.rotations({"definition_id": id})
	angles.sort()
	return angles

func rotate_blueprint(clockwise: bool) -> bool:
	if category not in ["items", "bags"] or selection.is_empty() or detail_entry.is_empty():
		return false
	if not is_instance_valid(blueprint) or blueprint.cells.is_empty():
		return false
	var angles := blueprint_angles(detail_entry.id)
	if angles.size() < 2:
		return false
	var index := angles.find(rotation)
	rotation = angles[posmod(index + (1 if clockwise else -1), angles.size())] if index >= 0 else angles.front()
	Sound.playSound(load("res://Audio/Sound/Grind.wav"), -6)
	refresh_blueprint()
	return true
## 只刷新蓝图本身，避免整页重建打断阅读。
func refresh_blueprint():
	if not is_instance_valid(blueprint) or detail_entry.is_empty():return
	var projected := model.detail(category,detail_entry,rotation)
	blueprint.configure(detail_entry.id,rotation,detail_entry.known,projected.cells,projected.effects)
	update_bag_special(projected.bag_special)
func make_column(rect:Rect2)->VBoxContainer:
	var result=VBoxContainer.new();result.position=rect.position;result.size=rect.size;body.add_child(result);return result
func show_detail(entry:Dictionary):
	detail_entry=entry
	if category=="enemies":
		var portrait: TextureRect = ui.picture(body,owner.menus.journey.portrait(enemy_node(entry.data)),Vector2.ZERO)
		portrait.position=Vector2(985,244);portrait.size=Vector2(421,422)
		if not entry.known:portrait.modulate=Color(0.12,0.10,0.08)
		REF.picture(body,"detail_title",Rect2(913,181,165,54),true)
		var act_id: String = str(entry.data.get("act_id",""))
		var act := int(act_id.get_slice("_",1))
		if act>0:
			REF.text(body,ui.words("第 %d 章","Act %d") % act,Rect2(924,184,155,48),25)
		var title := REF.text(body,entry.title,Rect2(929,666,541,62),38,Color("4a3020"))
		title.set_meta("book_light_ink",true)
		WORKBOOK.apply_texture(REF.picture(body,"hero_description",Rect2(924,744,553,151),true),"enemy_notes")
		detail=make_column(Rect2(937,795,524,98))
		if entry.known:
			var snapshot: Dictionary = owner.detail_views.enemy_snapshot(enemy_node(entry.data))
			if snapshot.get("ok",false):
				REF.text(body,"HP  %s   ◆  %s" % [snapshot.base_stats.max_health,snapshot.base_stats.stamina_max],Rect2(932,749,533,41),25,Color("784f3b")).set_meta("book_light_ink",true)
			preload("res://PvE/UI/TextDeck.gd").new(ui,detail,owner.menus.journey.ability_text(enemy_node(entry.data)),514,59,21,true,SLICES.book_font())
		else:ui.text_pages(detail,ui.words("在远征中遭遇后记录","Recorded after an encounter"),514,118,24)
		return
	if category=="characters":
		var portrait: TextureRect = ui.picture(body,null,Vector2.ZERO)
		portrait.name = "BookHeroPortrait"
		portrait.set_meta("definition_id", entry.id)
		portrait.position=Vector2(990,194)
		portrait.size=Vector2(395,435)
		owner.detail_views.fill_picture(weakref(portrait),REF.path("select_"+str(entry.id)),owner.popup_epoch)
		var hero_name := REF.text(body,entry.title,Rect2(940,638,520,60),40)
		hero_name.add_theme_font_size_override("font_size",41)
		SLICES.picture(body,"detail_hero",Rect2(921,711,553,150)).modulate = Color(0.946,0.959,0.967)
		REF.text(body,"HP  %s   ◆  %s" % [entry.data.max_health,entry.data.stamina_max],Rect2(940,718,520,43),30,Color("684231")).add_theme_font_size_override("font_size",29)
		detail=make_column(Rect2(935,766,527,96))
		preload("res://PvE/UI/TextDeck.gd").new(ui,detail,owner.t(entry.data.description_key),521,97,26,false,SLICES.book_font())
		return
	if category == "items":
		SLICES.picture(body,"detail_header",Rect2(900,184,600,92))
		if entry.known:
			draw_badge(body,entry,Rect2(885,173,85,38))
		var item_name := REF.text(body,entry.title,Rect2(929,197,385,70),40)
		item_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		item_name.set_meta("book_light_ink",true)
		SLICES.fit_text(item_name, Vector2(385,70), 40)
		var price: String = str(int(entry.definition.get("base_price",0))) if entry.known else "—"
		var pill := Panel.new()
		pill.position = Vector2(1349,191)
		pill.size = Vector2(130,36)
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = Color("44362c")
		style.set_corner_radius_all(16)
		pill.add_theme_stylebox_override("panel", style)
		body.add_child(pill)
		ui.picture(pill, preload("res://Art/Supplied20261109/ui/route_coin.png"), Vector2.ZERO).size = Vector2(40,40)
		REF.text(pill,price,Rect2(39,0,82,36),28,Color("fff8db"))
	var angles := blueprint_angles(entry.id) if category in ["items", "bags"] else []
	if not angles.is_empty() and rotation not in angles:
		rotation = angles.front()
	var projected := model.detail(category, entry, rotation)
	if category == "bags":
		WORKBOOK.apply_texture(REF.picture(body,"detail_title",Rect2(907,193,594,89),true),"bag_title")
		book_text(body,entry.title,Rect2(927,222,290,44),27,Color("48301f"))
		if entry.known:
			draw_badge(body,entry,Rect2(891,184,84,39))
			var price: int = int(entry.definition.get("base_price",0))
			var price_rect := Rect2(1356,187.5,136.5,36)
			WORKBOOK.apply_texture(REF.picture(body,"badge_blue",price_rect,true),"bag_price")
			var caption := book_text(body,ui.words("基础价格 %d","Base price %d") % price,price_rect,19,Color("fff3d9"))
			caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	elif category == "recipes":
		WORKBOOK.apply_texture(REF.picture(body,"detail_title",Rect2(903,188,596,90),true),"recipe_notes")
		book_text(body,recipe_tier(int(entry.data.tier)),Rect2(912,197,568,37),27,Color("57341d"))
		book_text(body,entry.title,Rect2(923,237,556,33),20,Color("f7ebd0"))
		book_panel(body,Rect2(902,315,595,366),Color("d0c5aa"),Color("c4b595"),22)
		var rules_text: String = model.item_rules(entry.id) if entry.known else projected.description
		if compact_details:
			compact_rules(ui.words("成品属性与规则","Result properties and rules"), rules_text)
		else:
			WORKBOOK.apply_texture(REF.picture(body,"hero_description",Rect2(904,734,596,134),true),"recipe_notes")
			book_text(body,ui.words("成品属性与规则记录","Result properties and rules"),Rect2(940,761,523,48),24,Color("492e23"))
			detail=make_column(Rect2(940,799,534,65))
			var deck := preload("res://PvE/UI/TextDeck.gd").new(ui,detail,rules_text,526,38,19,true,SLICES.book_font())
			deck.label.add_theme_color_override("font_color",Color("5a4635"))
			deck.label.set_meta("book_light_ink",true)
		if entry.known:
			craft_detail(entry,projected.ingredients)
		return
	blueprint=preload("res://PvE/UI/Blueprint.gd").new()
	if category == "items":
		SLICES.picture(body,"detail_item",Rect2(900,289,600,599)).modulate = Color(0.995,1.0,1.023)
		blueprint.tile_texture = SLICES.texture("grid_cell")
		if compact_details:
			compact_item_blueprint(entry, projected, angles.size() >= 2)
		else:
			standard_item_blueprint(entry, projected, angles.size() >= 2)
	elif compact_details:
		compact_bag_blueprint(entry, projected, angles.size() >= 2)
	else:
		bag_blueprint(projected, angles.size() >= 2, entry.id)
	body.add_child(blueprint)
	blueprint.configure(entry.id, rotation, entry.known, projected.cells, projected.effects)
	blueprint.fill_art(entry.id, owner.popup_epoch, projected.base_cells)
	if category == "items":
		if not compact_details:
			standard_item_rules(entry, projected)
		return
	if not compact_details:
		bag_rules(entry, projected)

func standard_item_blueprint(entry: Dictionary, projected: Dictionary, can_rotate: bool) -> void:
	var blueprint_title := REF.text(body,ui.words("占格与作用范围蓝图","Footprint & effect blueprint"),Rect2(1011,316,378,48),27,Color("524a3b"))
	blueprint_title.add_theme_font_size_override("font_size",25)
	blueprint_title.set_meta("book_light_ink",true)
	var rotate_button := SLICES.button(body,"rotate_button",Rect2(1413,306,68,55),func(): rotate_blueprint(true),ui.words("旋转","Rotate"),24)
	rotate_button.name = "BookRotate"
	rotate_button.disabled = not can_rotate
	blueprint.position = Vector2(1027,384)
	blueprint.size = Vector2(346,346)
	var legend: String = ui.words("灰色：占 %d 格","Gray: %d occupied") % projected.cells.size()
	if entry.known and projected.effects.values().any(func(cell): return cell.has("area")):
		legend += ui.words(" · 绿色：作用范围"," · Green: effect area")
	if entry.known and projected.effects.values().any(func(cell): return cell.has("condition")):
		legend += ui.words(" · 蓝框：触发条件"," · Blue outline: trigger")
	book_text(body,legend,Rect2(914,732,575,34),20,Color("634a33")).name = "BookFootprintLegend"
	if entry.known and projected.contextual_effect:
		book_text(body,ui.words("部分范围随摆放和目标变化","Some effects depend on placement and targets"),Rect2(913,643,106,82),16,Color("634a33")).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func compact_item_blueprint(entry: Dictionary, projected: Dictionary, can_rotate: bool) -> void:
	var ink := Color("4e3725")
	book_text(body, ui.words("占格与作用范围", "Footprint & effects"), Rect2(929, 305, 410, 54), 37, ink)
	var rotate_button := SLICES.button(body, "rotate_button", Rect2(1371, 305, 109, 53),
		func(): rotate_blueprint(true), ui.words("旋转", "Rotate"), 36)
	rotate_button.name = "BookRotate"
	rotate_button.disabled = not can_rotate
	blueprint.position = Vector2(923, 365)
	blueprint.size = Vector2(323, 323)
	var rows := PackedStringArray([ui.words("灰：占%d格", "Gray: %d cells") % projected.cells.size()])
	if entry.known and projected.effects.values().any(func(cell): return cell.has("area")):
		rows.append(ui.words("绿：作用范围", "Green: area"))
	if entry.known and projected.effects.values().any(func(cell): return cell.has("condition")):
		rows.append(ui.words("蓝框：触发", "Blue: trigger"))
	var legend := compact_copy("\n".join(rows), Rect2(1255, 375, 235, 158))
	legend.name = "BookFootprintLegend"
	if entry.known:
		var values: String = ui.words("冷却 %s 秒\n耐力 %s 点","CD %s s\nStamina %s") % [entry.definition.get("cooldown", "—"), entry.definition.get("stamina_cost", "—")]
		if projected.contextual_effect:
			values += ui.words("\n随落位变化", "\nVaries by slot")
		compact_copy(values, Rect2(1255, 534, 234, 148))
	var rule_text: String = model.item_rules(entry.id) if entry.known else projected.description
	compact_rules(ui.words("物品规则效果", "Item rules"), rule_text)

func compact_bag_blueprint(entry: Dictionary, projected: Dictionary, can_rotate: bool) -> void:
	book_panel(body, Rect2(907, 298, 596, 387), Color("d5cab4"), Color("c8bb9d"), 24)
	book_text(body, ui.words("有效格与特殊格", "Footprint & special cells"), Rect2(929, 305, 410, 54), 37, Color("4e3725"))
	var rotate_button := SLICES.button(body, "rotate_button", Rect2(1371, 305, 109, 53),
		func(): rotate_blueprint(true), ui.words("旋转", "Rotate"), 36)
	rotate_button.name = "BookRotate"
	rotate_button.disabled = not can_rotate
	blueprint.tile_texture = SLICES.texture("grid_cell")
	blueprint.art_tint = bag_art_tint(entry.id)
	blueprint.position = Vector2(923, 365)
	blueprint.size = Vector2(311, 311)
	var caption: String = ui.words("灰：%d个有效格", "Gray: %d cells") % projected.cells.size()
	if entry.known and not projected.effects.is_empty():
		caption += ui.words("\n绿框：特殊格", "\nGreen: special")
	var legend := compact_copy(caption, Rect2(1241, 375, 248, 111))
	legend.name = "BookFootprintLegend"
	if entry.known and not projected.bag_special.is_empty():
		var summary := compact_copy("", Rect2(1241, 491, 248, 175))
		summary.name = "WeaponPackSpecialSummary"
		update_bag_special(projected.bag_special)
	compact_rules(ui.words("行囊效果", "Bag effect"), projected.description)

func compact_rules(title: String, rule_text: String) -> void:
	var ink := Color("4e3725")
	book_panel(body, Rect2(913, 693, 574, 192), Color("e8ddc2"), Color("ad9674"), 12)
	book_text(body, title, Rect2(926, 698, 546, 43), 33, ink)
	detail = make_column(Rect2(928, 742, 540, 133))
	var deck := preload("res://PvE/UI/TextDeck.gd").new(ui, detail, rule_text, 540, 91, 36, true, SLICES.book_font())
	deck.label.add_theme_color_override("font_color", ink)
	deck.previous.custom_minimum_size = Vector2(62, 40)
	deck.next.custom_minimum_size = Vector2(62, 40)
	deck.counter.custom_minimum_size.x = 125
	deck.counter.add_theme_font_size_override("font_size", 32)

func compact_copy(value: String, rect: Rect2) -> Label:
	var label := REF.text(body, value, rect, 36, Color("4e3725"))
	label.add_theme_font_size_override("font_size", 36)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return label

func bag_blueprint(projected: Dictionary, can_rotate: bool, id: String) -> void:
	book_panel(body,Rect2(907,298,596,438),Color("d5cab4"),Color("c8bb9d"),24)
	blueprint.tile_texture = SLICES.texture("grid_cell")
	var grid_heading: String = ui.words("有效格与特殊格（%d 格）","Footprint and special cells (%d)") % projected.cells.size()
	book_text(body,grid_heading,Rect2(925,314,450,43),22,Color("49331e"))
	var rotate_button := SLICES.button(body,"rotate_button",Rect2(1413,314,68,49),func(): rotate_blueprint(true),ui.words("旋转","Rotate"),22)
	rotate_button.name = "BookRotate"
	rotate_button.disabled = not can_rotate
	blueprint.position = Vector2(929,374)
	blueprint.size = Vector2(270,270)
	blueprint.art_tint = bag_art_tint(id)
	book_text(body,ui.words("灰色：有效格 · 绿框：特殊格","Gray: usable cells · Green outline: special"),Rect2(922,653,291,38),17,Color("634a33"))

func standard_item_rules(entry: Dictionary, projected: Dictionary) -> void:
	var cooldown: String = str(entry.definition.get("cooldown","—")) if entry.known else "—"
	var stamina: String = str(entry.definition.get("stamina_cost","—")) if entry.known else "—"
	info_chip(Rect2(912,784,124,73),ui.words("触发冷却","Cooldown"),cooldown+ui.words("秒"," s") if cooldown!="—" else cooldown)
	info_chip(Rect2(1048,784,124,73),ui.words("耐力消耗","Stamina"),stamina+ui.words("点","") if stamina!="—" else stamina)
	var rule_plate := Panel.new()
	rule_plate.position = Vector2(1275,765)
	rule_plate.size = Vector2(215,98)
	var shade := StyleBoxFlat.new()
	shade.bg_color = Color("877f74")
	shade.border_color = Color("6a6358")
	shade.set_border_width_all(2)
	shade.set_corner_radius_all(6)
	rule_plate.add_theme_stylebox_override("panel",shade)
	rule_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(rule_plate)
	REF.text(rule_plate,ui.words("物品规则效果","Item rules"),Rect2(9,4,197,32),25,Color("241d15")).add_theme_font_size_override("font_size",25)
	detail = make_column(Rect2(1286,797,194,105))
	var rule_text: String = model.item_rules(entry.id) if entry.known else projected.description
	var deck := preload("res://PvE/UI/TextDeck.gd").new(ui,detail,rule_text,188,62,19,true,SLICES.book_font())
	deck.label.add_theme_color_override("font_color",Color("fff4d6"))

func bag_rules(entry: Dictionary, projected: Dictionary) -> void:
	book_panel(body,Rect2(1220,375,272,165),Color("eae2d7"),Color("a99e82"),19)
	book_text(body,ui.words("行囊效果","Bag effect"),Rect2(1234,381,247,30),19,Color("53666a"))
	detail = make_column(Rect2(1235,413,247,120))
	var bag_text := preload("res://PvE/UI/TextDeck.gd").new(ui,detail,projected.description,244,91,19,true,SLICES.book_font())
	bag_text.label.add_theme_color_override("font_color",Color("493d31"))
	bag_text.label.set_meta("book_light_ink",true)
	book_panel(body,Rect2(1220,555,272,98),Color("ece3ce"),Color("d4c9af"),9)
	var special: String = ui.words("特殊格：无","Special cells: none") if projected.effects.is_empty() else ui.words("特殊格：%d","Special cells: %d") % projected.effects.size()
	if not entry.known:
		special = ui.words("发现后查看特殊格","Discover to view special cells")
	var has_bag_special: bool = entry.known and not projected.bag_special.is_empty()
	var summary_rect := Rect2(1234,558,244,56) if has_bag_special else Rect2(1234,562,244,36)
	var summary := book_text(body,special,summary_rect,19,Color("4c3c2d"))
	if has_bag_special:
		summary.name = "WeaponPackSpecialSummary"
		update_bag_special(projected.bag_special)
	var count_rect := Rect2(1234,618,244,29) if has_bag_special else Rect2(1234,601,244,36)
	book_text(body,ui.words("有效格：%d","Usable cells: %d") % projected.cells.size(),count_rect,19,Color("4c3c2d"))

func bag_art_tint(id: String) -> Color:
	if not preload("res://PvE/Art/SuppliedArt.gd").bag_image_override(id).is_empty():
		return Color.WHITE
	return Color(owner.db.release_catalog.get("bag_tints", {}).get(id, "#ffffff"))

func update_bag_special(special: Dictionary) -> void:
	if special.is_empty() or not detail_entry.known: return
	var summary := body.get_node_or_null("WeaponPackSpecialSummary") as Label
	if summary == null: return
	var point: Vector2i = special.cell
	var params: Dictionary = owner.db.parse_params(special.effect)
	var position_text: String = ui.words("强化格\n%d列%d行", "Enhanced\nCol. %d, row %d") if compact_details else ui.words("强化格：第%d列第%d行", "Enhanced: col. %d, row %d")
	summary.text = position_text % [point.x + 1, point.y + 1]
	if params.get("target_tag") == "weapon" and params.has("cooldown_pct"):
		var percent := ("%.2f" % (float(params.cooldown_pct) * 100.0)).rstrip("0").trim_suffix(".")
		var effect: String = ui.words("武器冷却\n%s%%", "Weapon CD\n%s%%") if compact_details else ui.words("该格武器冷却 %s%%", "Weapon cooldown %s%%")
		summary.text += "\n" + effect % percent


func book_text(parent: Control, value: String, rect: Rect2, size: int, color: Color) -> Label:
	var label := REF.text(parent,value,rect,size,color)
	var font := SLICES.book_font()
	var fitted := size
	while fitted > 16 and font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,fitted).x > rect.size.x - 4:
		fitted -= 1
	label.add_theme_font_size_override("font_size",fitted)
	REF.center_label(label)
	label.set_meta("book_light_ink",true)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label

func book_panel(parent: Control, rect: Rect2, fill: Color, edge: Color, radius: int) -> Panel:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_corner_radius_all(radius)
	style.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel",style)
	parent.add_child(panel)
	return panel

func info_chip(rect:Rect2,caption:String,value:String):
	var chip=Panel.new();chip.position=rect.position;chip.size=rect.size
	chip.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var style=StyleBoxFlat.new()
	var ref_tone: bool = category == "items"
	style.bg_color=Color("877f75") if ref_tone else Color(0.40,0.36,0.29,0.27)
	style.set_corner_radius_all(8)
	style.set_border_width_all(1)
	style.border_color=Color("6b6459") if ref_tone else Color(0.47,0.34,0.19,0.40)
	chip.add_theme_stylebox_override("panel",style)
	body.add_child(chip)
	var title := REF.text(chip, caption, Rect2(9,6,rect.size.x-16,25), 21 if ref_tone else 20, Color("251d16") if ref_tone else Color("7a5736"))
	var amount := REF.text(chip, value, Rect2(9,28,rect.size.x-16,34), 26 if ref_tone else 24, Color("f0e5ca") if ref_tone else REF.INK)
	if ref_tone:
		title.add_theme_font_size_override("font_size",21)
		amount.add_theme_font_size_override("font_size",26)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

func recipe_tier(tier: int) -> String:
	if tier == 1: return ui.words("一阶合成配方","Tier 1 recipe")
	if tier == 2: return ui.words("二阶合成配方","Tier 2 recipe")
	return ui.words("%d 阶合成配方","Tier %d recipe") % tier

func draw_badge(card: Control, entry: Dictionary, header_extent: Rect2 = Rect2()) -> void:
	var caption: String
	var key := "badge_gold"
	if category == "enemies":
		var boss: bool = entry.data.has("persistent_rule_id")
		key = "badge_red" if boss else "badge_purple" if entry.data.get("node_type") == "elite" else "badge_blue"
		caption = ui.words("首领","Boss") if boss else ui.words("%d 级","Lv. %d") % int(entry.data.get("tier", 1))
	elif category == "characters":
		key = {"armorer": "badge_purple", "archer": "badge_gold", "alchemist": "badge_red"}.get(entry.id, "badge_blue")
		caption = entry.title
	else:
		var rarity := str(entry.definition.get("rarity","common"))
		key = "badge_green" if not entry.candidate.is_empty() else REF.rarity_badge(rarity)
		caption = owner.t("rarity."+rarity+".name")
	var extent := header_extent if header_extent.has_area() else Rect2(37,32,86,39) if SLICES.enabled(category) else Rect2(15,12,102,34)
	REF.picture(card,key,extent,true)
	var text_color := Color("2c1e17") if SLICES.enabled(category) else Color("fff7d6") if key in ["badge_red","badge_purple"] else REF.INK
	if category == "recipes":
		text_color = Color("fff2d8") if key != "badge_gold" else Color("564121")
	var badge := REF.text(card,caption,extent,19,text_color)
	if category == "recipes":
		badge.text = recipe_tier(int(entry.data.tier))
	if category in ["bags","recipes"]:
		badge.set_meta("book_light_ink",true)
		badge.add_theme_font_size_override("font_size",16 if category=="recipes" else 22 if caption.length()<=2 else 19)
	elif SLICES.enabled(category): SLICES.fit_text(badge, extent.size, 25 if caption.length()<=2 else 22)

func craft_detail(entry: Dictionary, ingredients: Array):
	var epoch: int = owner.popup_epoch
	var ids := ingredients.duplicate()
	ids.append(entry.id)
	var gap := 51.0 if ids.size() <= 3 else 24.0
	var card_width := (560.0-(ids.size()-1)*gap)/ids.size()
	var product: Control
	for index in ids.size():
		var is_product := index == ingredients.size()
		var card := book_panel(body,Rect2(921+index*(card_width+gap),373,card_width,269),Color("f1e9d6"),Color("a18038") if is_product else Color("756b54"),14)
		if index > 0:
			var sign := "=" if index == ingredients.size() else "+"
			REF.text(body,sign,Rect2(card.position.x-gap,474,gap,56),43,Color("8a7f69"))
		if index == ingredients.size():
			product = card
		var icon: TextureRect = ui.picture(card,null,Vector2.ZERO)
		icon.position = Vector2(12,54)
		icon.size = Vector2(card_width-24,62 if is_product else 86)
		owner.detail_views.fill_icon(weakref(icon),ids[index],epoch)
		var caption: String = ui.words("合成产物","Result") if is_product else ui.words("材料 %d","Material %d") % (index+1)
		book_text(card,caption,Rect2(14,12,card_width-26,33),21,Color("685b49"))
		var definition: Dictionary = owner.flow.placement.definition(ids[index])
		if is_product:
			var footprint: Array = owner.flow.placement.local_cells({"definition_id": ids[index]})
			var count_label := book_text(card,ui.words("占用 %d 格","%d occupied cells") % footprint.size(),Rect2(6,113,card_width-12,30),18,Color("685b49"))
			count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var item_name := book_text(card,owner.t(definition.get("name_key",ids[index])),Rect2(5,143,card_width-10,35),24,Color("602f21"))
		item_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var has_craft_button: bool = is_product and not entry.candidate.is_empty()
		var inspect := Button.new()
		inspect.name = "RecipeViewItem_%d" % index
		inspect.text = ui.words("查看物品","View item")
		inspect.position = Vector2(12,181 if has_craft_button else 192 if is_product else 207)
		inspect.size = Vector2(card_width-24,35 if has_craft_button else 54 if is_product else 40)
		inspect.clip_text = true
		inspect.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		inspect.add_theme_font_size_override("font_size",19)
		inspect.set_meta("book_light_ink",true)
		var border := StyleBoxFlat.new()
		border.bg_color = Color("8b221c") if is_product else Color("f9f0db")
		border.border_color = Color("611e13") if is_product else Color("a09168")
		border.set_border_width_all(2)
		border.set_corner_radius_all(4)
		var hover := border.duplicate() as StyleBoxFlat
		hover.bg_color = border.bg_color.lightened(0.12)
		inspect.add_theme_stylebox_override("normal",border)
		inspect.add_theme_stylebox_override("hover",hover)
		inspect.add_theme_stylebox_override("pressed",border)
		for key in ["font_color","font_hover_color","font_focus_color","font_pressed_color"]:
			inspect.add_theme_color_override(key,Color("fff0d6") if is_product else Color("5a4430"))
		card.add_child(inspect)
		inspect.pressed.connect(inspect_recipe_item.bind(str(ids[index])))
	var candidate: Dictionary = entry.candidate
	if candidate.is_empty():
		return
	var craft = REF.button(product, "button_red", Rect2(7,228,card_width-14,33), func():
		if epoch != owner.popup_epoch:
			return
		var result := model.craft(candidate)
		owner.menus.runs.selected_recipe = {}
		owner.perform(result)
		if result.ok:
			Sound.playSound(load("res://Audio/Sound/Craft.ogg"), -8)
			show_page("recipes"), ui.words("确认合成", "Confirm craft"), 20)
	craft.name = "BookConfirmCraft"
	craft.disabled = not bool(candidate.get("preview_ok", false))

func inspect_recipe_item(id: String) -> void:
	_recipe_return = catalogue_filters(query)
	_recipe_return.merge({"id": detail_entry.data.id, "page": page})
	switch_page("bags" if owner.flow.placement.is_bag({"definition_id": id}) else "items")
	var index := matches.find_custom(func(entry): return entry.id == id)
	if index >= 0:
		select_detail(index)

func enemy_node(data:Dictionary)->Dictionary:return {"type":"boss" if data.has("persistent_rule_id") else "normal_combat","boss_id":data.id if data.has("persistent_rule_id") else "","enemy_id":data.id,"affix_id":data.get("affix_id","")}
func other_pages():
	listing = make_column(Rect2(217,281,600,580))
	detail = make_column(Rect2(927,268,565,580))
	if category == "rules":
		var projected := model.rules_page(page)
		page = projected.page
		if not projected.rule.is_empty():
			owner.label(str(projected.rule.term), listing, 31)
			ui.text_pages(listing, str(projected.rule.definition), 590, 400, 25)
		page_buttons(body, projected.count, populate)
		if not projected.affixes.is_empty():
			ui.text_pages(detail, "\n\n".join(projected.affixes), 555, 420, 23)
	else:
		var projected := model.records_page(record_mode, page)
		page = projected.page
		segment_button(ui.words("成就" if record_mode==0 else "历程","Achievements" if record_mode==0 else "History"),
			Rect2(207,198,270,48), func(): record_mode=1-record_mode;page=0;populate(), "BookRecordMode", true)
		for line in projected.rows:
			owner.label(line, listing, 24)
		page_buttons(body, projected.count, populate)
		for line in projected.stars:
			owner.label(line, detail, 26)
		ui.action(detail, ui.words("战斗记录", "Battle record"), owner.show_combat_log)
