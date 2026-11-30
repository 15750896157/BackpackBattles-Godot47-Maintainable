extends RefCounted
## Connects the editable result scene to one modal lifetime.
const REF = preload("res://PvE/UI/ReferenceCanvas.gd")
const WORKBOOK = preload("res://PvE/UI/WorkbookPageSlices.gd")
const BOOK = preload("res://PvE/UI/BookReferenceSlices.gd")
const SCREEN = preload("res://PvE/UI/LootScreen.tscn")
const CARD = preload("res://PvE/UI/LootCard.tscn")
const MODEL = preload("res://Code/Runtime/ViewModel/LootVM.gd")
const INK = Color("513c26")
const VICTORY_HALO = preload("res://PvE/UI/VictoryHalo.gdshader")

static func show_page(page) -> void:
	var owner = page.owner
	var ui = page.ui
	var model = MODEL.new(owner.flow, ui.words, owner.t, owner.enemy_name, owner.effect_text)
	var data: Dictionary = model.snapshot()
	var root: Control = ui.open_canvas(owner.flow.screen_state, data.title, SCREEN)
	var epoch: int = owner.popup_epoch
	var result_key: String = "result_victory" if data.won else "result_defeat"
	var keys := ["result_shade","result_gold","result_warning"]
	keys.append_array([result_key+"_crown",result_key+"_ribbon",result_key+"_halo"])
	if data.is_battle and TranslationServer.get_locale().begins_with("zh"):
		keys.append(result_key+"_zh")
	if data.won and data.is_battle:
		keys.append("result_sparks")
	if data.won:
		keys.append_array(["result_reward_paper","result_red"])
		for entry: Dictionary in data.cards:
			if entry.icon_key not in keys: keys.append(entry.icon_key)
	if not await AssetStream.prepare(REF.paths(keys), "popup"):
		return
	if not current(owner, root, epoch):
		return
	var shade := REF.picture(root, "result_shade", Rect2(0,0,1920,1080), true)
	shade.modulate.a = 0.81 if data.is_battle and not data.won else 0.52
	root.move_child(shade, 0)
	var header := Control.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(header)
	root.move_child(header, 1)
	emblem(header, data, result_key)
	if data.is_battle:
		var statistics := REF.button(root,"result_warning",Rect2(1574,455,59,59),owner.show_combat_log)
		statistics.name = "LootStatistics"
		statistics.accessibility_name = ui.words("战斗统计","Battle statistics")
		statistics.tooltip_text = statistics.accessibility_name + " · " + data.subtitle
		if data.won:
			BOOK.reveal_on_focus(statistics,true)
	if not data.cards.is_empty():
		cards(root, data, owner, model, epoch)
		label(root, "CarryHint", data.carry_hint, 23, Color("dac8a8"), 2)
	if not data.footer.is_empty():
		var button: TextureButton = root.get_node("Continue" if data.won else "ReturnHome")
		button.name = data.footer.name
		var skip := button.name == "LootSkipGold"
		var caption: String = data.footer.caption if data.won else ui.words("返回","Return")
		if skip:
			caption = ui.words("放弃奖励，领金币","Skip loot, take gold")
			button.tooltip_text = data.footer.caption
			button.accessibility_name = data.footer.caption
		action(button, func(): choose(owner, root, epoch, model, -1, {}, not data.won),
			caption, 32, "result_red" if skip else "result_gold")
		if not data.won:
			button.tooltip_text = data.ended + " · " + data.footer.caption
			button.accessibility_name = data.footer.caption
	REF.fade_in(root)
	owner.focus_popup()

static func emblem(root: Control, data: Dictionary, key: String) -> void:
	var won: bool = data.won
	if data.is_battle:
		if won:
			var halo := REF.picture(root,key+"_halo",Rect2(590,-27,755,728),true)
			var glow := ShaderMaterial.new()
			glow.shader = VICTORY_HALO
			halo.material = glow
			halo.modulate.a = 0.73
			REF.picture(root,"result_sparks",Rect2(398,64,1138,373),true)
		else:
			var halo_clip := Control.new()
			halo_clip.size = Vector2(1920, 486)
			halo_clip.clip_contents = true
			halo_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			root.add_child(halo_clip)
			REF.picture(halo_clip,key+"_halo",Rect2(442,84,1056,754))
		REF.picture(root,key+"_crown",Rect2(844,114,223,199) if won else Rect2(836,235,222,196))
	if data.is_battle and not won and TranslationServer.get_locale().begins_with("zh"):
		var banner := REF.picture(root,key+"_ribbon",Rect2(600,412.5,729,172.5),true)
		WORKBOOK.apply_texture(banner,"defeat_ribbon_zh")
		banner.name = "LocalizedBattleResult"
		banner.accessibility_name = data.title
		return
	var ribbon := Rect2(633,304,685,136) if won else Rect2(624,420,682,133)
	REF.picture(root,key+"_ribbon",ribbon,true)
	var chinese: Texture2D = REF.texture(key+"_zh") if data.is_battle and TranslationServer.get_locale().begins_with("zh") else null
	if chinese != null:
		var art := AtlasTexture.new()
		art.atlas = chinese
		art.region = Rect2(431,318,303,79) if won else Rect2(226,358,307,86)
		art.filter_clip = true
		var word_bounds := Rect2(ribbon.position + Vector2(194,21), Vector2(300,80)) if won else Rect2(ribbon.position + Vector2(188,22),Vector2(305,83))
		var wordmark := REF.picture(root,key+"_ribbon",word_bounds,true)
		wordmark.name = "LocalizedBattleResult"
		wordmark.texture = art
		wordmark.accessibility_name = data.title
		return
	var title_color := Color("fff1ce") if won else Color("a9d6ef")
	REF.text(root,data.title,Rect2(ribbon.position+Vector2(190,15),Vector2(310,74)),56,title_color,4)

static func current(owner, root: Control, epoch: int) -> bool:
	return epoch == owner.popup_epoch and is_instance_valid(root) and root.is_inside_tree() and root.is_visible_in_tree()

static func choose(owner, root: Control, epoch: int, model, index: int,
		displayed: Dictionary, defeat: bool = false) -> void:
	if not current(owner, root, epoch) or root.has_meta("claiming"):
		return
	root.set_meta("claiming", true)
	for button in root.find_children("*", "BaseButton", true, false):
		button.disabled = true
	var result: Dictionary = model.confirm_defeat() if defeat else model.claim(index, displayed)
	owner.perform(result)
	if defeat and result.ok and owner.flow.screen_state == "RUN_RESULT":
		owner.return_to_title()
	if not result.ok and current(owner, root, epoch):
		root.remove_meta("claiming")
		for button in root.find_children("*", "BaseButton", true, false):
			button.disabled = false

static func cards(root: Control, data: Dictionary, owner, model, epoch: int) -> void:
	var count: int = data.cards.size()
	var gap := 28.0
	var width: float = minf(248.0, 1120.0 / maxi(1,count) - gap)
	var start: float = 969.0 - (width*count + gap*(count-1)) / 2.0
	var holder: Control = root.get_node("Cards")
	for index in count:
		var entry: Dictionary = data.cards[index]
		var card: Control = CARD.instantiate()
		card.position.x = start + index * (width + gap)
		card.size.x = width
		holder.add_child(card)
		card.get_node("Paper").texture = REF.texture("result_reward_paper")
		var icon: TextureRect = card.get_node("Icon")
		icon.texture = REF.texture(entry.icon_key)
		if not entry.icon_id.is_empty():
			owner.detail_views.fill_icon(weakref(icon), entry.icon_id, epoch)
		else:
			icon.offset_top += 28.0
			icon.offset_bottom -= 28.0
		var title: Label = card.get_node("Title")
		REF.bind_text(title, "", title.size, 25, INK, 0)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.text = entry.title
		REF.center_label(title)
		title.show()
		if not entry.cells.is_empty():
			var size_caption: String = owner.bilingual("占 %d 格", "%d cells") % entry.cells.size()
			label(card, "Rarity", "%s · %s" % [entry.rarity, size_caption], 23, Color("664525"))
			var footprint := Control.new()
			footprint.name = "Footprint"
			footprint.mouse_filter = Control.MOUSE_FILTER_IGNORE
			footprint.position = Vector2(width - 74, 23)
			card.add_child(footprint)
			for cell: Vector2i in entry.cells:
				var square := ColorRect.new()
				square.color = Color("805932")
				square.position = Vector2(cell) * 10
				square.size = Vector2(8, 8)
				square.mouse_filter = Control.MOUSE_FILTER_IGNORE
				footprint.add_child(square)
		var button: TextureButton = card.get_node("Select")
		button.name = "LootChoice_" + str(index)
		button.set_meta("reward", entry.reward.duplicate(true))
		action(button, func(): choose(owner, root, epoch, model, index, entry.reward), data.choose, 28, "result_gold")

static func action(button: TextureButton, callback: Callable, caption: String, font_size: int, key: String) -> void:
	var rect := Rect2(button.position, button.size)
	button.texture_normal = REF.texture(key)
	if button.name == "LootReturnHome":
		WORKBOOK.apply_texture(button,"defeat_return")
	elif str(button.name).begins_with("LootChoice_"):
		WORKBOOK.apply_texture(button,"reward_pick")
	# 贴图实际画出来的药丸区域。等比缩放时它比按钮框窄，若按整块按钮框排字，
	# 文案会撑出药丸两端（胜利页底部按钮原来就是这样溢出的）。
	var drawn := rect
	if button.stretch_mode != TextureButton.STRETCH_SCALE:
		var texture_size := button.texture_normal.get_size()
		var factor := minf(rect.size.x / texture_size.x, rect.size.y / texture_size.y)
		var fitted := texture_size * factor
		drawn = Rect2(rect.get_center() - fitted / 2.0, fitted)
	# Keep the entire authored click target while the texture fits within it.
	REF.bind_button(button, rect, callback, caption, font_size)
	var caption_node: Label = button.get_child(button.get_child_count() - 1)
	var ink := Color("fff1d0") if key == "result_red" else INK
	caption_node.position = drawn.position - rect.position
	caption_node.size = drawn.size
	# 按药丸内框收紧字号并居中，保证任何长度的文案都完整落在药丸里。
	REF.bind_text(caption_node, caption, drawn.size, font_size, ink, 0)
	if button.name == "LootReturnHome" or str(button.name).begins_with("LootChoice_") or button.name == "LootSkipGold":
		var skip := button.name == "LootSkipGold"
		if not skip and button.name != "LootReturnHome":
			REF.frame(button,Rect2(Vector2.ONE,drawn.size-Vector2(2,2)),Color("a37228"),23,2)
		caption_node.add_theme_color_override("font_color",Color("fff0cf"))
		caption_node.add_theme_color_override("font_outline_color",Color("76271f") if skip else Color("68472b"))
		caption_node.add_theme_constant_override("outline_size",6)
	if button.name == "LootReturnHome":
		WORKBOOK.match_caption(button,caption_node)
	button.show()

static func label(parent: Control, path: String, value: String, size: int, color: Color = INK, outline: int = 0) -> void:
	var node: Label = parent.get_node(path)
	REF.bind_text(node, value, node.size, size, color, outline)
	REF.center_label(node)
	node.show()

