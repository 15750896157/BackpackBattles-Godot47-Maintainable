extends Control
## Draw the rule-driven cells underneath the item's appearance.
const PRESENTATION = preload("res://PvE/Art/FootprintPresentation.gd")
const POTION_LAYERS = preload("res://PvE/Art/ApprovedPotionLayers.gd")
const LONG_ART := ["iron_sword", "hunting_spear", "legacy_hero_longsword", "legacy_hungry_blade", "legacy_bloodthorne"]
const JOINED_FOOTPRINT := ["row_banner", "guardian_standard", "venom_distiller"]

var cells: Array = []
var effects: Dictionary = {}
var turn := 0
var known := true
var art: Sprite2D
var potion_liquid: Sprite2D
var art_tint := Color.WHITE
var tile_texture: Texture2D
var grid_span := 5
var grid_origin := Vector2i.ZERO
var _art_layout: Dictionary
var _base_bounds: Vector2
var _art_base_angle := 0.0
var _join_footprint := false
var _markers := Node2D.new()
var _occupied_tile := StyleBoxFlat.new()

func _ready() -> void:
	_occupied_tile.bg_color = Color("96999d")
	_occupied_tile.border_color = Color("666b71")
	_occupied_tile.set_border_width_all(2)
	_occupied_tile.set_corner_radius_all(7)
	_markers.z_index = 1
	_markers.draw.connect(_draw_markers)
	add_child(_markers)

func configure(id: String, rotation: int, discovered: bool, occupied_cells: Array, affected_cells: Dictionary):
	_join_footprint = id in JOINED_FOOTPRINT or PRESENTATION.for_item(id).get("show_backing", false)
	turn = rotation
	known = discovered
	cells = occupied_cells
	effects = affected_cells
	var footprint := Vector2i.ZERO
	for cell: Vector2i in cells:
		footprint = footprint.max(cell + Vector2i.ONE)
	var span := maxi(5, maxi(footprint.x, footprint.y))
	var diagram := Rect2i(-((Vector2i.ONE * span - footprint) / 2), Vector2i.ONE * span)
	for cell: Vector2i in effects:
		diagram = diagram.merge(Rect2i(cell, Vector2i.ONE))
	grid_span = maxi(diagram.size.x, diagram.size.y)
	grid_origin = diagram.position - (Vector2i.ONE * grid_span - diagram.size) / 2
	set_meta("blueprint_definition", id)
	set_meta("blueprint_rotation", rotation)
	if is_instance_valid(art): _position_art()
	_markers.queue_redraw()
	queue_redraw()

func fill_art(id: String, epoch: int, base_cells: Array) -> void:
	var image: Texture2D = await Expedition.bindings.texture_async(id)
	if epoch != Expedition.popup_epoch or not is_inside_tree() or is_queued_for_deletion() or image == null or base_cells.is_empty():
		return
	var authored := not PRESENTATION.silhouette_path(id).is_empty()
	var display := {} if authored else PRESENTATION.for_item(id)
	if display.get("clear_ring_center", false):
		image = Expedition.bridge.ring_display_texture(image)
	var fitter = Expedition.bridge.footprint_layout
	var geometry: Dictionary = fitter.picture(image)
	if geometry.points.is_empty():
		return
	_base_bounds = fitter.bounds(base_cells)
	_art_layout = fitter.rectangle(geometry, _base_bounds * 80.0) if display.get("clear_ring_center", false) else fitter.fit(geometry, base_cells)
	var rotation_bias: int = display.get("base_art_degrees", 0)
	if authored:
		_art_layout = {"factor": 80.0 / PRESENTATION.SILHOUETTE_CELL_PIXELS, "origin": _base_bounds * 40.0}
	elif id in LONG_ART or rotation_bias != 0:
		_art_base_angle = deg_to_rad(rotation_bias) if rotation_bias != 0 else (PI / 2.0 if geometry.size.y > geometry.size.x else 0.0)
		var point_cloud: Array[Vector2] = []
		for point: Vector2 in geometry.points:
			point_cloud.append(point.rotated(_art_base_angle))
		_art_layout = fitter.rectangle(fitter.measured(point_cloud), _base_bounds * 80.0)
	art = Sprite2D.new()
	art.name = "BlueprintIcon"
	art.texture = image
	art.modulate = art_tint if known else Color(0.12, 0.10, 0.08)
	if known:
		potion_liquid = POTION_LAYERS.add_codex_layers(art, id)
	_position_art()
	add_child(art)

func _position_art() -> void:
	var angle := deg_to_rad(turn)
	var minimum := Vector2.ZERO
	match turn:
		90: minimum.x = -_base_bounds.y
		180: minimum = -_base_bounds
		270: minimum.y = -_base_bounds.x
	var origin := Vector2(_art_layout.origin) / 80.0
	art.rotation = angle + _art_base_angle
	if is_instance_valid(potion_liquid):
		potion_liquid.material.set_shader_parameter("angle", PI / 2.0 - art.rotation)
	art.scale = Vector2.ONE * float(_art_layout.factor) * _step() / 80.0
	art.position = (origin.rotated(angle) - minimum - Vector2(grid_origin)) * _step()

func _step() -> float:
	return minf(size.x, size.y) / grid_span

func cell_rect(cell: Vector2i) -> Rect2:
	var step := _step()
	return Rect2(Vector2(cell - grid_origin) * step + Vector2(2, 2), Vector2.ONE * (step - 4))

func _draw() -> void:
	if cells.is_empty(): return
	if _join_footprint:
		for cell: Vector2i in cells:
			for neighbor in [Vector2i.RIGHT, Vector2i.DOWN]:
				if cell + neighbor not in cells:
					continue
				var first := cell_rect(cell).get_center()
				var second := cell_rect(cell + neighbor).get_center()
				draw_line(first, second, _occupied_tile.border_color, _step() * 0.70)

	for y in grid_span:
		for x in grid_span:
			var cell := grid_origin + Vector2i(x, y)
			var rect := cell_rect(cell)
			if cells.has(cell):
				draw_style_box(_occupied_tile, rect)
			else:
				var flags: Dictionary = effects.get(cell, {})
				var tint := Color(0.59, 0.84, 0.58) if known and flags.has("area") else Color.WHITE
				draw_texture_rect(tile_texture, rect, false, tint)

func _draw_markers() -> void:
	if not known: return
	for cell: Vector2i in effects:
		var flags: Dictionary = effects[cell]
		var rect := cell_rect(cell).grow(-2)
		if flags.has("area") and cells.has(cell):
			_markers.draw_rect(rect, Color("4d732e"), false, 3.0)
		if flags.has("condition"):
			_markers.draw_rect(rect, Color("37677e"), false, 3.0)
