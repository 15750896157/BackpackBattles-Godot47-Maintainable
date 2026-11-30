extends Control
## Editable route layout. It renders a prepared snapshot and only emits intentions.

signal choice_requested(index: int)
signal intel_requested(index: int)
signal back_requested
signal settings_requested
signal codex_requested

const CARD = preload("res://PvE/UI/RouteCard.tscn")
const REF = preload("res://PvE/UI/ReferenceCanvas.gd")
const WORKBOOK = preload("res://PvE/UI/WorkbookPageSlices.gd")
const BOOK = preload("res://PvE/UI/BookReferenceSlices.gd")
const THREE_CARD_ORDER := {"route_tab":0, "route_tab_danger":1, "route_tab_elite":2}

func configure(state: Dictionary, descriptions: Array[Dictionary], art: Dictionary, font: Font) -> bool:
	var pending: bool = state.route_pending
	var count := descriptions.size()
	if count < 1 or count > 3 or font == null or get_node("Cards").get_child_count() != 0:
		return false
	get_node("Background").visible = not pending
	get_node("Shade").visible = pending
	get_node("PendingHint").visible = pending
	_bind(get_node("."), state, art, font)
	var back: TextureButton = get_node("Back")
	back.name = "RouteCancel" if pending else "JourneyReturn"
	back.pressed.connect(back_requested.emit)
	var settings := get_node("JourneySettings") as TextureButton
	var codex := get_node("JourneyCodex") as TextureButton
	settings.pressed.connect(settings_requested.emit)
	codex.pressed.connect(codex_requested.emit)
	if not pending:
		BOOK.reveal_on_focus(settings,true)
		BOOK.reveal_on_focus(codex,true)
	var indices := range(count)
	if count == 3:
		indices.sort_custom(func(a: int, b: int) -> bool:
			var rank_a: int = THREE_CARD_ORDER.get(descriptions[a].tab,THREE_CARD_ORDER.size())
			var rank_b: int = THREE_CARD_ORDER.get(descriptions[b].tab,THREE_CARD_ORDER.size())
			return rank_a < rank_b if rank_a != rank_b else a < b)
	for slot in indices.size():
		var index: int = indices[slot]
		var card: Control = CARD.instantiate()
		var gap := 598.0 if count == 3 else 780.0
		card.position.x = (112.0 if count == 3 else (1920.0 - (521.0 + (count-1)*gap))/2.0) + slot*gap
		var row := descriptions[index]
		var choice: Button = card.get_node("Choice")
		var go: TextureButton = card.get_node("Go")
		var intel: TextureButton = card.get_node("Intel")
		choice.name = "RouteChoice_%d" % index
		choice.set_meta("route_index", index)
		go.name = "RouteGo_%d" % index
		go.set_meta("action_caption", row.prepare)
		intel.tooltip_text = row.intel
		choice.pressed.connect(choice_requested.emit.bind(index))
		go.pressed.connect(choice_requested.emit.bind(index))
		intel.pressed.connect(intel_requested.emit.bind(index))
		WORKBOOK.apply_texture(card.get_node("Tab"),row.tab)
		card.get_node("Portrait").texture = row.portrait
		card.get_node("Portrait").modulate = row.tint
		card.get_node("Portrait").name = "RoutePortrait_%d" % index
		_bind(card, row, art, font)
		if TranslationServer.get_locale().begins_with("zh"):
			card.get_node("PossibleRewards").hide()
			card.get_node("PossibleRewardsArt").show()
		if row.elite:
			var frame: TextureRect = card.get_node("Frame")
			frame.texture = art.route_card_elite
			frame.position -= Vector2(29,28)
			frame.size = Vector2(579,717)
			card.get_node("Motif").hide()
		if row.tab != "route_tab":
			var heading_color := Color("cbea73") if row.tab=="route_tab_danger" else Color("ffa95b")
			card.get_node("Name").add_theme_color_override("font_color",heading_color)
			card.get_node("Subtitle").add_theme_color_override("font_color",Color("593426"))
		get_node("Cards").add_child(card)
	return true

func _bind(root: Control, data: Dictionary, art: Dictionary, font: Font) -> void:
	for node in root.find_children("*", "Control", true, false):
		if node.has_meta("route_texture"):
			var key: String = node.get_meta("route_texture")
			var texture: Texture2D = art[key]
			if key == "route_go":
				texture = WORKBOOK.texture("route_start")
				node.stretch_mode = TextureButton.STRETCH_SCALE
			elif key == "route_reward_slot":
				texture = WORKBOOK.texture("route_reward")
				REF.frame(node,Rect2(Vector2.ONE,node.size-Vector2(2,2)),Color("775a31"),17,3)
			if node is TextureButton:
				node.texture_normal = texture
				node.mouse_entered.connect(REF.feedback.bind(node, Color(1.08, 1.06, 1.0)))
				node.mouse_exited.connect(REF.feedback.bind(node, Color.WHITE))
				node.button_down.connect(node.set_self_modulate.bind(Color(0.82, 0.82, 0.82)))
				node.button_up.connect(node.set_self_modulate.bind(Color.WHITE))
			else:
				node.texture = texture
			node.set_meta("reference_rect", Rect2(root.position + node.position, node.size))
		elif node is Label and node.has_meta("route_text"):
			var key: String = node.get_meta("route_text")
			_set_label(node,str(data.get(key,"")),BOOK.book_font() if key == "name" else font)
			if key == "prepare":
				node.add_theme_color_override("font_color",Color("e5f5ff"))
				node.add_theme_color_override("font_outline_color",Color("274d6b"))
				node.add_theme_constant_override("outline_size",5)

func _set_label(label: Label, value: String, font: Font) -> void:
	var extent := label.size
	var fitted := int(label.get_meta("route_font_size"))
	var lines := value.split("\n")
	while fitted > 16:
		var width := 0.0
		for line in lines:
			width = maxf(width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fitted).x)
		if width <= extent.x - 8 and font.get_height(fitted) * lines.size() <= extent.y:
			break
		fitted -= 1
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", fitted)
	label.text = value
