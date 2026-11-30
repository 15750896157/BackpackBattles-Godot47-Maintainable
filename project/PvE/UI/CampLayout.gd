extends RefCounted
const REF=preload("res://PvE/UI/ReferenceCanvas.gd")
const WORKBOOK = preload("res://PvE/UI/WorkbookPageSlices.gd")
const BOOK = preload("res://PvE/UI/BookReferenceSlices.gd")
static func show_page(page):
	var owner=page.owner;var ui=page.ui
	var root=ui.open_canvas("REST",owner.t("ui.rest"));var ticket=owner.popup_epoch
	if not await AssetStream.prepare(REF.paths(["camp","window","route_coin","camp_heart","route_header_chip","camp_back","settings"]),"popup") or ticket!=owner.popup_epoch:return
	var environment := REF.picture(root,"camp",Rect2(0,0,1920,1080),true)
	environment.name = "RestCampArt"
	WORKBOOK.apply_texture(environment,"camp_environment")
	preload("res://PvE/UI/RouteLayout.gd").header(root,owner,"camp_back",false)
	var back := root.get_node_or_null("RouteCancel") as TextureButton
	if back == null:
		back = root.get_node_or_null("JourneyReturn") as TextureButton
	if back != null:
		back.position = Vector2(46.5,928.5)
		back.size = Vector2(129,103.5)
		WORKBOOK.apply_texture(back,"camp_back")
	var settings := root.get_node_or_null("JourneySettings") as TextureButton
	if settings != null:
		BOOK.reveal_on_focus(settings,true)
	var choices_root := Control.new()
	choices_root.name = "RestChoices"
	choices_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(choices_root)
	var open_options := REF.zone(root, Rect2(837,484,566,463), func():
		choices_root.visible = not choices_root.visible,
		ui.words("营地休整选项","Camp rest choices"))
	open_options.name = "OpenRestChoices"
	open_options.accessibility_name = ui.words("营地休整选项","Camp rest choices")
	open_options.grab_focus()
	var panels:Array=[]
	for left in [145,1240]:
		var panel=REF.picture(choices_root,"window",Rect2(left,230,535,360),true);panel.modulate.a=0.95;panel.name="RestChoicePanel_"+str(panels.size());panels.append(panel)
	var choices=ui.grid(choices_root,2);choices.position=Vector2(175,265);choices.size=Vector2(1570,290);choices.add_theme_constant_override("h_separation",650)
	page.populate_choices(choices,true,460)
	# Localized text and the user's text-size preference can grow the options.
	# Fit the parchment to the measured container, keeping every action inside.
	await owner.get_tree().process_frame
	if ticket!=owner.popup_epoch or not is_instance_valid(root):return
	for panel in panels:panel.size.y=maxf(360,choices.get_combined_minimum_size().y+70)
	choices_root.hide()
	REF.fade_in(root)
