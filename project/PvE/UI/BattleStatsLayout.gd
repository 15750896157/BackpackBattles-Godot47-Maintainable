extends RefCounted

const REF = preload("res://PvE/UI/ReferenceCanvas.gd")
const WORKBOOK = preload("res://PvE/UI/WorkbookPageSlices.gd")
const KEYS = ["stats_paper", "stats_vs", "close", "result_gold"]

static func show_page(page, sides: Array) -> void:
	var owner = page.owner
	var ui = page.ui
	var root: Control = ui.open_canvas("COMBAT_LOG", ui.words("战斗统计","Battle statistics"))
	var epoch: int = owner.popup_epoch
	if not await AssetStream.prepare(REF.paths(KEYS), "popup"):
		if is_instance_valid(root) and epoch == owner.popup_epoch:
			owner.close_popup()
		return
	if not is_instance_valid(root) or epoch != owner.popup_epoch:
		return
	var font := preload("res://PvE/UI/BookReferenceSlices.gd").book_font()
	var item_font := font.duplicate() as FontVariation
	item_font.variation_embolden = 0.74
	var veil := ColorRect.new()
	veil.size = Vector2(1920,1080)
	veil.color = Color(0.020,0.013,0.013,0.69)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(veil)
	REF.picture(root, "stats_paper", Rect2(512,235,898,655), true)
	var events := REF.button(root,"stats_vs",Rect2(892,294,138,119),func(): page.log_page(0,true))
	events.name = "LogEvents"
	events.tooltip_text = ui.words("查看战斗事件","View battle events")
	events.accessibility_name = events.tooltip_text
	REF.button(root, "close", Rect2(1342,188,98,103), owner.view_return).name = "CloseMenu"
	for index in sides.size():
		var left := 561.0 if index == 0 else 1016.0
		var side: Dictionary = sides[index]
		var heading := REF.text(root, side.heading, Rect2(left-9,306,344,78), 48, Color("493b2d"))
		heading.name = "LootStats_%d" % index
		heading.add_theme_font_override("font",font)
		heading.add_theme_font_size_override("font_size",46)
		REF.center_label(heading)
		var plate := TextureRect.new()
		plate.texture = WORKBOOK.texture("stats_column")
		plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		plate.position = Vector2(555 if index == 0 else 1015,405)
		plate.size = Vector2(352.5,406.5)
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(plate)
		var scroll := ScrollContainer.new()
		scroll.name = "StatsScroll_%d" % index
		var inset := 86 if index == 0 else 98
		scroll.position = Vector2(left+inset,434)
		scroll.size = Vector2(345-inset-14,211)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		root.add_child(scroll)
		var content: VBoxContainer = ui.column(scroll)
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.add_theme_constant_override("separation", 0)
		var equipment_count := 0
		for item: Dictionary in side.items:
			if not item.equipment:
				continue
			var line := stat_label(owner, "%s %.1f" % [item.name,item.amount], content, 29)
			line.name = "StatItem_%d" % equipment_count
			line.add_theme_font_override("font",item_font)
			line.add_theme_color_override("font_color",Color("3e3022"))
			line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			line.custom_minimum_size.y = 52
			line.mouse_filter = Control.MOUSE_FILTER_PASS
			line.tooltip_text = item.details
			equipment_count += 1
		var spacer := Control.new()
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spacer.custom_minimum_size.y = maxi(0,4-equipment_count) * 52 + 12
		content.add_child(spacer)
		stat_label(owner, side.summary, content, 23)
		for item: Dictionary in side.items:
			stat_label(owner, item.details, content, 21)
		if side.has_totals:
			stat_label(owner, side.totals_heading, content, 23)
		for entry in side.statuses:
			stat_label(owner, entry.text, content, 21).set_meta("pve_status_total", entry.meta)
		if not side.stamina.is_empty():
			stat_label(owner, side.stamina, content, 21)
		scroll.tooltip_text = ui.words("滚动查看明细","Scroll for details")
	WORKBOOK.match_sheet_labels(root,WORKBOOK.STATISTICS_INK)
	REF.fade_in(root)
	owner.focus_popup()

static func stat_label(owner, value: String, content: Control, size: int) -> Label:
	var label: Label = owner.label(value, content, size)
	label.add_theme_color_override("font_color", Color("48392e"))
	return label
