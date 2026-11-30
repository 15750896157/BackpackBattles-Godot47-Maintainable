extends RefCounted
## Static artwork recovered from the workbook. Existing scenes own all labels,
## inputs, and state. All footprint and reward data stay in their view models.
const ROOT := "res://Art/WorkbookPageSlices/"

static func texture(key: String) -> Texture2D:
	var art := load(ROOT + key + ".png") as Texture2D
	if key != "bag_title":
		return art
	# The reference has a blue badge over the panel's upper edge. Keep the
	# exposed parchment only, then render the live bag name on top in Godot.
	var clean := AtlasTexture.new()
	clean.atlas = art
	clean.region = Rect2(0,14,art.get_width(),art.get_height()-14)
	return clean

static func apply_texture(node: Control, key: String) -> void:
	var art := texture(key)
	if node is TextureButton:
		node.texture_normal = art
		node.stretch_mode = TextureButton.STRETCH_SCALE
	elif node is TextureRect:
		node.texture = art
		node.stretch_mode = TextureRect.STRETCH_SCALE

static func style(key: String, tint: Color = Color.WHITE) -> StyleBoxTexture:
	var skin := StyleBoxTexture.new()
	skin.texture = texture(key)
	skin.modulate_color = tint
	return skin

# A reference inscription is only available for these exact localized words.
# The live label still supplies accessibility, other languages and text scaling.
const CAPTION_ART := {
	"开始游戏":"title_start", "退出游戏":"title_exit", "结束当前对决":"title_restart",
	"开始冒险":"selection_start", "返回":"defeat_return",
}

static func match_caption(button: TextureButton, label: Label) -> void:
	var plate := button.get_node_or_null("ReferenceCaption") as TextureRect
	var key: String = CAPTION_ART.get(label.text,"")
	var matched := not key.is_empty() and is_equal_approx(float(Expedition.preferences.values.ui_scale),1.0)
	label.self_modulate.a = 0.0 if matched else 1.0
	if plate != null:
		plate.visible = matched
	if not matched:
		return
	if plate == null:
		plate = TextureRect.new()
		plate.name = "ReferenceCaption"
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		plate.stretch_mode = TextureRect.STRETCH_SCALE
		button.add_child(plate)
		plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	plate.texture = texture(key + "_caption_zh")

const SETTINGS_INK := {
	"游戏设置":["ink_settings_heading", Rect2(531, 184, 203, 49)],
	"画面":["ink_display", Rect2(405, 323, 59, 27)],
	"声音":["ink_sound", Rect2(794, 324, 60, 29)],
	"全屏模式":["ink_fullscreen", Rect2(308, 370, 88, 22)],
	"窗口模式":["ink_window", Rect2(310, 412, 88, 24)],
	"音乐音量":["ink_music", Rect2(673, 371, 87, 21)],
	"音效音量":["ink_effects", Rect2(675, 412, 89, 23)],
}

const STATISTICS_INK := {
	"我方":["ink_stats_ours", Rect2(449, 215, 62, 31)],
	"敌方":["ink_stats_theirs", Rect2(755, 216, 63, 31)],
}

const INTEL_INK := {
	"敌方情报":["ink_intel_heading", Rect2(552, 152, 187, 49)],
}

# Positions are measured in the workbook's 1280 x 720 active frame.
static func match_sheet_labels(page: Control, inscriptions: Dictionary) -> void:
	if not TranslationServer.get_locale().begins_with("zh") or not is_equal_approx(float(Expedition.preferences.values.ui_scale),1.0):
		return
	var scale_factor := page.size / Vector2(1280,720)
	for child in page.get_children():
		var label := child as Label
		if label == null or not inscriptions.has(label.text):
			continue
		var entry: Array = inscriptions[label.text]
		var bounds: Rect2 = entry[1]
		var ink := TextureRect.new()
		ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ink.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ink.stretch_mode = TextureRect.STRETCH_SCALE
		ink.texture = texture(entry[0])
		ink.position = bounds.position * scale_factor - label.position
		ink.size = bounds.size * scale_factor
		label.self_modulate.a = 0.0
		label.add_child(ink)
