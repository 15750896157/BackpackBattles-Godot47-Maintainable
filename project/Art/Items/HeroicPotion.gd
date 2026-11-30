extends Potion

const STAMINA_LIQUID_MASK = preload("res://Art/Supplied20261126/items/stamina_flask_layers/liquid_mask.png")
const STAMINA_BOTTLE_OVERLAY = preload("res://Art/Supplied20261126/items/stamina_flask_layers/bottle_overlay.png")
const STAMINA_LIQUID = preload("res://Art/Supplied20261126/items/stamina_flask_layers/red_liquid.tres")
const STAMINA_ANIMATION = preload("res://Art/Supplied20261126/items/stamina_flask_layers/stamina_flask_animation.tscn")

static var transparent_icons: Dictionary = {}

func _uses_stamina_flask_art() -> bool:
	return pve_is_view() and get_meta("pve_definition_id", "") == "stamina_flask"

func _ready() -> void:
	if _uses_stamina_flask_art():
		fluid.texture = STAMINA_LIQUID_MASK
		fluid.position = Vector2.ZERO
		fluid.material = STAMINA_LIQUID.duplicate(true)
		fluidGradientTex = fluid.material.get_shader_parameter("gradient").duplicate()
		fluidGradient = fluidGradientTex.gradient.duplicate()
		fluidGradientTex.gradient = fluidGradient
		fluid.material.set_shader_parameter("gradient", fluidGradientTex)
		$Icon/Flask1Overlay.texture = STAMINA_BOTTLE_OVERLAY
		$Icon/Flask1Overlay.position = Vector2.ZERO
		# Keep the main sprite for layout, but draw the bottle with its live layers.
		$Icon.self_modulate.a = 0.0
	super._ready()

func align_stamina_flask_layers(display_degrees: int) -> void:
	fluid.rotation_degrees = display_degrees
	$Icon/Flask1Overlay.rotation_degrees = display_degrees

func draw_stamina_flask_layers() -> void:
	# Item animations key the icon's alpha back to one. Keep a transparent
	# texture with the same dimensions after fitting and updating the shadow.
	var icon_size := Vector2i(sprite.texture.get_size())
	if not transparent_icons.has(icon_size):
		transparent_icons[icon_size] = ImageTexture.create_from_image(
			Image.create_empty(icon_size.x, icon_size.y, false, Image.FORMAT_RGBA8))
	sprite.texture = transparent_icons[icon_size]

func createAnimation():
	if _uses_stamina_flask_art():
		return load("res://Code/Runtime/Behavior/Items/AnimationAndEffects.gd").createAnimation(self, STAMINA_ANIMATION)
	return super.createAnimation()

func onTriggerPotion(triggerEvent = null):
	giveStamina(getP1(), triggerEvent)
	giveEmpower(getP2(), triggerEvent)

func onPrepare():
	connectForCombat(character(), "character_pre_use_stamina", "checkStamina")

func checkStamina(amount):
	if isEmpty(): return

	if character().getCurrentStamina() < amount:
		consumePotion()
