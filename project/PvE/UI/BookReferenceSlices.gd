extends RefCounted
## Functional book chrome composited from workbook B6/B9 slices. Coordinates
## come from B6's 1280 × 720 content area, mapped to the 1920 × 1080 design space.
const ROOT := "res://Art/CodexReferenceSlices/"
const REF = preload("res://PvE/UI/ReferenceCanvas.gd")
static var _font: FontVariation
static var _light_font: FontVariation
const FLAGS := [
	Rect2(1525, 145, 149, 75), Rect2(1525, 216, 125, 75),
	Rect2(1525, 289, 138, 75), Rect2(1525, 361, 125, 75),
	Rect2(1525, 435, 123, 75),
]

static func enabled(chapter: String) -> bool:
	return chapter in ["items","bags","recipes","enemies","characters"]

static func book_font() -> Font:
	if _font == null:
		var face := SystemFont.new()
		face.font_names = PackedStringArray(["SimSun", "Songti SC", "Noto Serif CJK SC"])
		face.fallbacks = [Expedition.ui_font]
		_font = FontVariation.new()
		_font.base_font = face
		_font.variation_embolden = 0.48
	return _font

static func apply_font(parent: Control) -> void:
	var font := book_font()
	if _light_font == null:
		_light_font = font.duplicate() as FontVariation
		_light_font.variation_embolden = 0.23
	for child in parent.find_children("*", "Control", true, false):
		if child is Label or child is Button:
			if child.has_meta("intel_font"):
				child.add_theme_font_override("font",child.get_meta("intel_font"))
				continue
			child.add_theme_font_override("font", _light_font if child.get_meta("book_light_ink",false) else font)
			if child.get_theme_color("font_color") == REF.INK:
				child.add_theme_color_override("font_color", Color("21190f"))
		if child is Label and child.has_meta("book_fit_extent"):
			var extent: Vector2 = child.get_meta("book_fit_extent")
			var face: Font = child.get_theme_font("font")
			var font_size: int = child.get_theme_font_size("font_size")
			var lines: PackedStringArray = child.text.split("\n")
			while font_size > 1:
				var line_height := face.get_height(font_size)
				var max_width := 0.0
				for line in lines:
					max_width = maxf(max_width, face.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
				if max_width <= extent.x - 4.0 and line_height * lines.size() + child.get_theme_constant("line_spacing") * (lines.size() - 1) <= extent.y:
					break
				font_size -= 1
			child.add_theme_font_size_override("font_size", font_size)
			child.size = extent
			if child.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
				REF.center_label(child)

static func fit_text(label: Label, extent: Vector2, font_size: int) -> void:
	label.set_meta("book_fit_extent", extent)
	label.add_theme_font_size_override("font_size", font_size)

static func reveal_on_focus(button: TextureButton, enabled: bool) -> void:
	button.set_meta("quiet_book_control", enabled)
	button.modulate.a = 0.0 if enabled and not button.has_focus() else 1.0
	if not button.has_meta("book_reveal_connected"):
		button.set_meta("book_reveal_connected", true)
		button.mouse_exited.connect(func(): _fade_idle(button))
		button.focus_entered.connect(func(): button.modulate.a = 1.0)
		button.focus_exited.connect(func(): _fade_idle(button))

static func _fade_idle(button: TextureButton) -> void:
	if button.get_meta("quiet_book_control", false) and not button.has_focus():
		button.modulate.a = 0.0

static func texture(key: String) -> Texture2D:
	return load(ROOT + key + ".png") as Texture2D

static func picture(parent: Node, key: String, rect: Rect2) -> TextureRect:
	var layer := TextureRect.new()
	layer.name = "Slice_" + key
	layer.texture = texture(key)
	layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layer.stretch_mode = TextureRect.STRETCH_SCALE
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.position = rect.position
	layer.size = rect.size
	parent.add_child(layer)
	return layer

static func mount(parent: Control) -> Control:
	var layers := Control.new()
	layers.name = "ReferenceBookLayers"
	layers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(layers)
	parent.move_child(layers, 0)
	picture(layers, "background", Rect2(0,0,1920,1080))
	picture(layers, "paper", Rect2(162,114,1366.5,889.5))
	picture(layers, "cover", Rect2(123,78,1446,969))
	return layers

static func card_rect(index: int) -> Rect2:
	return Rect2(207 + (index % 2) * 322, 267 + (index / 2) * 311, 302, 305)

static func style(key: String, tint: Color = Color.WHITE) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = texture(key)
	box.modulate_color = tint
	return box

static func button(parent: Node, key: String, rect: Rect2, callback: Callable, caption: String, font_size: int) -> TextureButton:
	var control := TextureButton.new()
	control.texture_normal = texture(key)
	control.ignore_texture_size = true
	control.stretch_mode = TextureButton.STRETCH_SCALE
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	control.position = rect.position
	control.size = rect.size
	parent.add_child(control)
	REF.bind_button(control, rect, callback, caption, font_size)
	var label := control.get_child(0) as Label
	fit_text(label, rect.size, font_size)
	label.add_theme_color_override("font_color", REF.INK)
	label.add_theme_constant_override("outline_size", 0)
	return control
