extends ToolTip
class_name ItemToolTip

enum TextEffect{
	None = 0,
	Water = 1,
	Spooky = 2,
	Shaky = 3,
	Ice = 4,
	Fire = 5,
	Rainbow = 6,
	Vampiric = 7,
	Gold = 8,
	Light = 9,
	Nature = 10,
	Magic = 11,
	Lightning = 12,
	Stompy = 13,
	Mercury = 14,
	Steel = 15,
	Dog = 16,
	Dog2 = 17,
	Spring = 18,
	Hyper = 19,
	Stone = 20,
	Poison = 21,
	NotSet = - 1
}

const propertyScene = preload("res://PvE/UI/Tooltips/TooltipProperty.tscn")

const descriptionScene = preload("res://PvE/UI/Tooltips/Description.tscn")
const dividerScene = preload("res://PvE/UI/Tooltips/TooltipDivider.tscn")
const typeIconScene = preload("res://PvE/UI/Tooltips/TypeIcon.tscn")
const classIconScene = preload("res://PvE/UI/Tooltips/ClassIcon.tscn")

const MAX_MOUSE_SPEED = 15.0

var poolingHandle

var animation
var propertyContainer
var hboxContainer
var marginContainer
var descrLabel
var rarityLabel
var typeLabel
var typesContainer
var extraTypesLabel
var spacer2
var divider1
var divider2

var item
var properties: Dictionary
var references = []
var sizeChanged: bool
var toReturn = []
var stackDescriptionNodes = []
@onready var framesUntilVisible = 0

@onready var subDescriptionPosition = marginContainer
@onready var propPosition = nameLabel

static func highlight(text: String, _wave = false, _bold = false):
	var paramColor = Color(1, 0.890196, 0.219608)
	if Expedition.enabled: paramColor = Color("74410f")
	return Util.wrapInColor_fixed(text, paramColor)

func preset():
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").preset(self)

const bagEffectIcon = "[i][img=0x28]res://PvE/UI/Tooltips/AffectsInside.png[/img][/i]"

func setItem(_item):
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").setItem(self, _item)

func _set_pve_identity():
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd")._set_pve_identity(self)

func fixSpillingTypes():
	if not typeLabel.visible:
		return
	var spills: bool = hboxContainer.size.x > 470
	if Expedition.enabled and is_instance_valid(item) and item.has_meta("pve_definition_id"):
		spills = hboxContainer.get_combined_minimum_size().x > vboxcontainer.size.x
	if spills:
		typeLabel.hide()
		extraTypesLabel.show()
		extraTypesLabel.text = typeLabel.text + " " + extraTypesLabel.text

func removeStackDescriptions():

	if vboxcontainer.size.y > 900:
		for node in stackDescriptionNodes:
			node.hide()
			size.y -= node.size.y

func updateTooltip(init: bool = false):
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").updateTooltip(self, init)

func _pve_number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".00").trim_suffix(".0")

func _update_pve_properties():
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd")._update_pve_properties(self)

func addReferenceExplanations(refs):
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").addReferenceExplanations(self, refs)

func addSubDescription(text: String, darken: bool):
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").addSubDescription(self, text, darken)

func addProperty(stat: int, _name, value, modified: int,
	perSecond = null, perSecondModified = 0):
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").addProperty(self, stat, _name, value, modified, perSecond, perSecondModified)

const latinPunctuationCharacters = [".", ",", ":", ")"]

const punctuationCharacters = {
	"zh_Hans_CN": ["。", "，", "：", "）"],
	"zh_Hant_TW": ["。", "，", "：", "）"]
}

func scolor_movePunctuation(text):
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").scolor_movePunctuation(self, text)

func _physics_process(delta):
	framesUntilVisible -= 1
	if framesUntilVisible <= 0:
		set_physics_process(false)
		setVisible()

func setVisibleIn(frames):
	modulate = Color.TRANSPARENT
	framesUntilVisible = frames
	set_physics_process(true)

func setVisible():
	modulate = Color.WHITE
	Game.lastShowItemTooltipFrame = Util.getFrameCounter_process()

var avoid_target: Item
var preferred_position := Vector2.ZERO
var content_origin := Vector2.ZERO
var scroll_offset := 0.0
var scroll_limit := 0.0
var target_in_canvas := Rect2()
var scroll_bar: VScrollBar

func _ready():
	super._ready()
	set_process(false)
	set_process_input(false)

func place_beside_item(target: Item, preferred: Vector2):
	avoid_target = target
	preferred_position = preferred
	content_origin = vboxcontainer.position
	scroll_offset = 0
	forceUpdate()
	set_process(true)
	set_process_input(true)

func _process(_delta):
	if is_instance_valid(avoid_target):
		layout_beside_item()

func updateSize():
	if is_instance_valid(avoid_target) and is_inside_tree():
		layout_beside_item()
	else:
		super.updateSize()

func layout_beside_item():
	var layer_inverse := get_canvas_transform().affine_inverse()
	var safe := (layer_inverse * get_viewport_rect()).grow(-8)
	var sprite: Sprite2D = avoid_target.sprite
	var target := layer_inverse * (sprite.get_global_transform_with_canvas() * sprite.get_rect())
	var inventory = avoid_target.inventory
	if is_instance_valid(inventory):
		var grid: Node2D = inventory.tilemap
		var transform := layer_inverse * grid.get_global_transform_with_canvas()
		for cell in avoid_target.occupiedCells:
			target = target.merge(transform * Rect2(Vector2(cell)*inventory.cellSize,inventory.cellSize))
	target = target.grow(MARGIN)
	target_in_canvas = target
	var natural := Vector2(size.x,vboxcontainer.size.y + Y_BORDER)
	var box := Rect2(preferred_position,natural)
	var factor := 1.0
	if not safe.encloses(box) or target.intersects(box):
		var left := Rect2(safe.position,Vector2(clampf(target.position.x-safe.position.x,0,safe.size.x),safe.size.y))
		var right := Rect2(Vector2(clampf(target.end.x,safe.position.x,safe.end.x),safe.position.y),Vector2.ZERO)
		right.end = safe.end
		var top := Rect2(safe.position,Vector2(safe.size.x,clampf(target.position.y-safe.position.y,0,safe.size.y)))
		var bottom := Rect2(Vector2(safe.position.x,clampf(target.end.y,safe.position.y,safe.end.y)),Vector2.ZERO)
		bottom.end = safe.end
		var areas := [right,left,top,bottom] if preferred_position.x > target.get_center().x else [left,right,top,bottom]
		var best := -1.0
		for area: Rect2 in areas:
			if not area.has_area():continue
			var fit := minf(1.0,area.size.x / natural.x)
			var extent := Vector2(natural.x*fit,minf(natural.y*fit,area.size.y))
			var score := fit * minf(1.0,extent.y/natural.y)
			if score <= best:continue
			best = score
			factor = fit
			box = Rect2(preferred_position.clamp(area.position,area.end-extent),extent)
			if score >= 1.0:break
	scale = Vector2.ONE * factor
	size = Vector2(natural.x,box.size.y/factor)
	global_position = box.position
	scroll_limit = maxf(0,natural.y-size.y)
	scroll_offset = clampf(scroll_offset,0,scroll_limit)
	clip_contents = scroll_limit > 0
	vboxcontainer.position = content_origin - Vector2(0,scroll_offset)
	if clip_contents and not is_instance_valid(scroll_bar):
		scroll_bar = VScrollBar.new()
		scroll_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(scroll_bar)
	if is_instance_valid(scroll_bar):
		scroll_bar.visible = clip_contents
		scroll_bar.position = Vector2(size.x-20,16)
		scroll_bar.size = Vector2(10,maxf(size.y-32,1))
		scroll_bar.max_value = natural.y
		scroll_bar.page = size.y
		scroll_bar.value = scroll_offset

func _input(event):
	if scroll_limit <= 0 or not is_instance_valid(avoid_target) or not is_visible_in_tree():return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		var pointer:Vector2 = get_canvas_transform().affine_inverse() * event.position
		if not target_in_canvas.has_point(pointer) and not get_global_rect().has_point(pointer):return
		var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
		scroll_offset = clampf(scroll_offset+direction*78*maxf(event.factor,1),0,scroll_limit)
		layout_beside_item()
		get_viewport().set_input_as_handled()

func discard():
	if avoid_target != null:
		avoid_target = null
		set_process(false)
		set_process_input(false)
		scale = Vector2.ONE
		clip_contents = false
		vboxcontainer.position = content_origin
		scroll_limit = 0
		if is_instance_valid(scroll_bar):scroll_bar.hide()
	return load("res://Code/Runtime/Behavior/Interface/Tooltips/ItemTooltipBehavior.gd").discard(self)

