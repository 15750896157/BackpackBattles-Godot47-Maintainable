extends Item
class_name Potion

@export var potionColor: Color
const APPROVED_LAYERS = preload("res://PvE/Art/ApprovedPotionLayers.gd")

var connectorScene = load("res://Animation/Items/Animations/PotionConnector.tscn")
const drinkSound = preload("res://Audio/Sound/PotionDrink.wav")
const triggerSound = preload("res://Audio/Sound/PotionOpen.wav")

@onready var fluid = $Icon/BottleOfBooze
@onready var fluidGradientTex = fluid.material.get_shader_parameter("gradient")
@onready var fluidGradient = fluidGradientTex.gradient.duplicate()
@onready var baseFoaminess = fluid.baseFoaminess
@onready var baseScroll = fluid.baseScroll
@onready var baseLevel = fluid.levelModification

var fluidTween
var isFull: bool = true
var connector = null

func _ready() -> void :
	super._ready()
	if connector == null:
		connector = connectorScene.instantiate()
		add_child(connector)

		$Icon/Flask1Overlay.use_parent_material = true
	var definition_id := str(get_meta("pve_definition_id", ""))
	if pve_is_view() and APPROVED_LAYERS.has_layers(definition_id):
		APPROVED_LAYERS.configure_icon(sprite, definition_id)
		fluidGradientTex = fluid.material.get_shader_parameter("gradient")
		fluidGradient = fluidGradientTex.gradient.duplicate()

func createAnimation():
	var definition_id := str(get_meta("pve_definition_id", ""))
	if not pve_is_view() or not APPROVED_LAYERS.has_layers(definition_id):
		return super.createAnimation()
	var clip = load("res://Code/Runtime/Behavior/Items/AnimationAndEffects.gd").createAnimation(self, APPROVED_LAYERS.animation_for(definition_id))
	APPROVED_LAYERS.configure_icon(clip.get_node("Sprite2D"), definition_id)
	APPROVED_LAYERS.align_and_draw(clip.get_node("Sprite2D"), 0)
	return clip

func prepare():
	super.prepare()
	setState(true)

func canAffect(item):
	return item.hasType(Type.Potion)

func isEmpty():
	return not isFull

func fill():
	return load("res://Code/Runtime/Behavior/Features/Items/PotionBehavior.gd").fill(self)

func is_empty():
	return load("res://Code/Runtime/Behavior/Features/Items/PotionBehavior.gd").is_empty(self)

func drink():
	setState(false, true)

func consumePotion(event = null, withActivate: bool = true):
	return load("res://Code/Runtime/Behavior/Features/Items/PotionBehavior.gd").consumePotion(self, event, withActivate)

func onTriggerPotion(triggerEvent = null):
	pass

func triggerPotion(triggerEvent = null):
	onTriggerPotion(triggerEvent)
	playActivationAnimation()
	EventBus.emitSignal(self, "potion_triggered", [self])

func onStateChanged(_isFull):
	if _isFull:
		fill()
	else:
		is_empty()

	isFull = _isFull

func activate(damageRes = null, playCombatAni = true, consume = false,
	animationOverride = null, emitSignal: bool = true):

	super.activate(damageRes, playCombatAni, consume, null)

	if emitSignal:
		EventBus.emitSignal(self, "potion_emptied", [self])

func shopEntered(craft: bool):
	super.shopEntered(craft)
	if not isFull:
		fill()

func getAffectedCellsAfterRotate_primary(rotatedCells) -> Array:
	return load("res://Code/Runtime/Behavior/Features/Items/PotionBehavior.gd").getAffectedCellsAfterRotate_primary(self, rotatedCells)

func addToInventory(_inventory, _occupiedCells: Array, _placedByPlayer: bool):
	super.addToInventory(_inventory, _occupiedCells, _placedByPlayer)
	updateConnector()

func onRemoveFromInventory():
	connector.disappear()
	connector.call_deferred("checkState")
	resetGradient()

func onFusingAsIngredient():
	connector.disappear()
	connector.call_deferred("checkState")
	resetGradient()

func onAffectedItemAdded(item, color: int):
	if color == Affected.Primary:
		updateConnector()

func onAffectedItemRemoved(item, color: int):
	if color == Affected.Primary:
		updateConnector()

func updateConnector():
	return load("res://Code/Runtime/Behavior/Items/PotionBehavior.gd").updateConnector(self)

func resetGradient():
	fluidGradientTex.gradient = fluidGradient
	fluid.self_modulate = Color.WHITE
	fluid.baseFoaminess = baseFoaminess
	fluid.baseScroll = baseScroll

func discard(discardGems = true):
	if pooled:
		resetGradient()
		connector.reset()
	super.discard(discardGems)

func getStarPosition() -> Vector2:
	return load("res://Code/Runtime/Behavior/Items/PotionBehavior.gd").getStarPosition(self)

