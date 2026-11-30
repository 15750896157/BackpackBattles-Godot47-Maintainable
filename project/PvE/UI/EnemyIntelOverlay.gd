extends Control
## 路线页之上的二级敌情弹窗：遮罩 + 纸面，一页同时展示敌情与带颜色的敌人背包。
## 不替换底层路线画布，关闭后仍停在原来的路线页。

const REF = preload("res://PvE/UI/ReferenceCanvas.gd")
const WORKBOOK = preload("res://PvE/UI/WorkbookPageSlices.gd")
const LETTERING = preload("res://PvE/UI/BookReferenceSlices.gd")
const ENEMY_ART = preload("res://PvE/Art/NewArtCatalog.gd")

var page_ref
var node_data: Dictionary
var phase: int = 0
var item_hint: PanelContainer
var item_hint_text: Label
var item_hint_scroll: ScrollContainer

static func open(page, node: Dictionary, phase: int = 0) -> void:
	var owner = page.owner
	if owner == null or owner.panel == null:
		return
	for old in owner.get_tree().get_nodes_in_group("enemy_intel_overlay"):
		old.queue_free()
	var overlay = (load("res://PvE/UI/EnemyIntelOverlay.gd") as Script).new()
	owner.panel.add_child(overlay)
	overlay.setup(page, node, phase)

func setup(page, node: Dictionary, phase: int = 0) -> void:
	page_ref = page
	node_data = node
	self.phase = phase
	name = "EnemyIntelOverlay"
	position = Vector2.ZERO
	size = Vector2(1920, 1080)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group("enemy_intel_overlay")
	_ensure_assets()
	build()
	call_deferred("_focus_first")

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func close() -> void:
	page_ref.owner.focus_popup()
	queue_free()

func build() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var owner = page_ref.owner
	var ui = page_ref.ui
	var shade := ColorRect.new()
	shade.position = Vector2.ZERO
	shade.size = Vector2(1920, 1080)
	shade.color = Color(0.025, 0.02, 0.018, 0.73)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	_picture("intel_paper", Rect2(282,185,1359,689), true)
	_picture("intel_flourish", Rect2(600, 261, 176, 35))
	_picture("intel_flourish", Rect2(1145, 261, 176, 35)).flip_h = true
	var heading := REF.text(self, ui.words("敌方情报", "Enemy intel"), Rect2(795,225,350,84), 64, Color("493225"))
	_icon_button("close", Rect2(1557,157,101,106), close)
	var portrait_path: String = page_ref.portrait_path(node_data)
	var texture: Texture2D = AssetStream.resources.get(portrait_path) if AssetStream.resources.has(portrait_path) else load(portrait_path)
	var portrait: TextureRect = ui.picture(self, texture, Vector2.ZERO)
	portrait.position = Vector2(344,424)
	portrait.size = Vector2(269,327)
	portrait.modulate = ENEMY_ART.enemy_variant(node_data).tint
	portrait.flip_h = ENEMY_ART.enemy_key(node_data) == "goblin"
	_picture("intel_name", Rect2(355,756,199,48), true)
	REF.text(self, owner.enemy_name(node_data), Rect2(360,756,188,48), 29, Color("3e342a"))
	_build_phases()
	_build_intel()
	_build_bag()
	LETTERING.apply_font(self)
	heading.add_theme_font_size_override("font_size",67)
	WORKBOOK.match_sheet_labels(self,WORKBOOK.INTEL_INK)

func _build_phases() -> void:
	var snapshot: Dictionary = page_ref.owner.detail_views.enemy_snapshot(node_data)
	var phases: Array = snapshot.get("boss_phases", [])
	for index in phases.size():
		var target := int(phases[index].phase)
		var button := REF.button(self, "intel_name", Rect2(646 + index * 116, 327, 106, 44), func(): _set_phase(target), str(target), 23)
		button.disabled = target == phase

func _set_phase(target: int) -> void:
	if phase == target:
		return
	phase = target
	build()

func _build_intel() -> void:
	var owner = page_ref.owner
	WORKBOOK.apply_texture(_picture("intel_plate",Rect2(627,375,390,445.5),true),"intel_column")
	page_ref.intel_information(node_data,self,Rect2(642,432,361.5,375.5))

func _build_bag() -> void:
	var owner = page_ref.owner
	var grid: Control = owner.detail_views.grid(owner.enemy_build(node_data, phase), self, _empty_tile(), false, _show_item_hint)
	grid.position = Vector2(1041, 384)
	item_hint = PanelContainer.new()
	item_hint.name = "EnemyItemHint"
	item_hint.position = Vector2(1041, 831)
	item_hint.size = Vector2(558, 227)
	item_hint.hide()
	var background := StyleBoxFlat.new()
	background.bg_color = Color("30251c")
	background.border_color = Color("bfa371")
	background.set_border_width_all(2)
	background.set_corner_radius_all(8)
	background.content_margin_left = 15
	background.content_margin_right = 15
	background.content_margin_top = 9
	background.content_margin_bottom = 9
	item_hint.add_theme_stylebox_override("panel", background)
	add_child(item_hint)
	item_hint_scroll = ScrollContainer.new()
	item_hint_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	item_hint.add_child(item_hint_scroll)
	item_hint_text = Label.new()
	item_hint_text.name = "Description"
	item_hint_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_hint_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item_hint_text.add_theme_color_override("font_color", Color("fff2d4"))
	item_hint_text.add_theme_font_size_override("font_size", 22)
	item_hint_scroll.add_child(item_hint_text)
	item_hint.mouse_exited.connect(_hide_item_hint_when_left)

func _hide_item_hint_when_left() -> void:
	await get_tree().create_timer(0.12).timeout
	if not is_instance_valid(item_hint) or not item_hint.visible: return
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == item_hint or (hovered != null and item_hint.is_ancestor_of(hovered)): return
	if hovered is TextureButton and hovered.has_meta("pve_entry") and is_ancestor_of(hovered): return
	item_hint.hide()

func _show_item_hint(description: String) -> void:
	if description.is_empty():
		_hide_item_hint_when_left()
		return
	item_hint_text.text = description
	item_hint_scroll.scroll_vertical = 0
	item_hint.show()

## 空格底图走新美术的浅色格，让敌人背包的占用/空格颜色分得清。
func _empty_tile() -> Texture2D:
	return WORKBOOK.texture("intel_empty_rows")

## 弹窗按需同步补齐纸面贴图：REF 只从 AssetStream 缓存取图，
## 路线页的 popup 作用域里没有这些情报页资源，直接取会是空图。
func _ensure_assets() -> void:
	var paths: Array = REF.paths(["intel_paper", "intel_flourish", "intel_plate", "intel_name", "close", "board_guide"])
	paths.append(page_ref.portrait_path(node_data))
	for path in paths:
		if AssetStream.resources.get(path) == null:
			AssetStream.resources[path] = load(path)

## 直接按路径取图，避免依赖执行时机的资源缓存。
func _picture(key: String, rect: Rect2, exact: bool = false) -> TextureRect:
	var node := TextureRect.new()
	node.name = "Ref_" + key
	node.texture = _texture(key)
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_SCALE if exact else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.position = rect.position
	node.size = rect.size
	add_child(node)
	node.set_meta("reference_rect", rect)
	return node

func _texture(key: String) -> Texture2D:
	var path: String = REF.path(key)
	var cached: Texture2D = AssetStream.resources.get(path)
	return cached if cached != null else load(path)

func _icon_button(key: String, rect: Rect2, callback: Callable) -> TextureButton:
	var button := TextureButton.new()
	button.texture_normal = _texture(key)
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(callback)
	add_child(button)
	return button

func _focus_first() -> void:
	if not is_inside_tree():
		return
	for control in find_children("*", "Control", true, false):
		if control.is_visible_in_tree() and control.focus_mode == Control.FOCUS_ALL and not (control is BaseButton and control.disabled):
			control.grab_focus()
			return
