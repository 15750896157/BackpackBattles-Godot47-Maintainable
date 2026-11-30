extends Node2D
## Preserve valid/invalid placement feedback after retiring the old tile artwork.
var was_dragging: bool = false
var swap_hint := Label.new()
var drop_target := Rect2()
var target_ok := false

func _ready():
	swap_hint.name = "SwapHint"
	swap_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swap_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swap_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swap_hint.add_theme_font_override("font", Expedition.ui_font)
	swap_hint.add_theme_font_size_override("font_size", 23)
	swap_hint.add_theme_color_override("font_color", Color("fff1ba"))
	var background := StyleBoxFlat.new()
	background.bg_color = Color("312416")
	background.border_color = Color("ffc766")
	background.set_border_width_all(2)
	background.set_corner_radius_all(6)
	swap_hint.add_theme_stylebox_override("normal", background)
	swap_hint.size = Vector2(192, 38)
	swap_hint.hide()
	add_child(swap_hint)

func show_swap_hint(cells: Array):
	if cells.is_empty(): return
	var anchor := Vector2(cells[0])
	for cell in cells: anchor = anchor.min(Vector2(cell))
	swap_hint.position = Vector2(clampf(anchor.x * 80.0 - 28.0, 0.0, 528.0), anchor.y * 80.0 - 40.0)
	swap_hint.text = "松手交换" if TranslationServer.get_locale().begins_with("zh") else "Release to swap"
	swap_hint.show()
	queue_redraw()

func show_drop_target(rect: Rect2, allowed: bool):
	drop_target = Rect2(to_local(rect.position), rect.size)
	target_ok = allowed
	queue_redraw()

func clear_swap_hint():
	swap_hint.hide()
	drop_target = Rect2()

func _process(_delta):
	var dragging = is_instance_valid(Game.draggedItem)
	if not dragging or Game.state != Game.State.Shop: clear_swap_hint()
	if dragging or was_dragging: queue_redraw()
	was_dragging = dragging
func _draw():
	if not is_instance_valid(Game.draggedItem) or Game.state != Game.State.Shop: return
	if drop_target.has_area():
		var color := Color(0.25, 1.0, 0.48, 0.8) if target_ok else Color(1.0, 0.26, 0.22, 0.8)
		draw_rect(drop_target, Color(color, 0.2), true)
		draw_rect(drop_target, color, false, 3.0)
		return
	var inventory = get_parent()
	for cell in inventory.curHovered:
		var id = inventory.tilemap.get_cell_source_id(0, Vector2i(cell))
		var good = id in [inventory.Tile.HoveredOK, inventory.Tile.HoveredOK_Bag]
		var color = Color(0.25, 1.0, 0.48, 0.8) if good else Color(1.0, 0.26, 0.22, 0.8)
		if swap_hint.visible: color = Color(1.0, 0.78, 0.40, 0.9)
		var rect = Rect2(Vector2(cell) * 80.0 + Vector2(3, 3), Vector2(74, 74))
		draw_rect(rect, Color(color, 0.2), true)
		draw_rect(rect, color, false, 2.0)
