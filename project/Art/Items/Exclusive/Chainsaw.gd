extends Weapon

const sawFrames = [
	preload("res://Art/Items/Exclusive/Sprites/Chainsaw0.png"),
	preload("res://Art/Items/Exclusive/Sprites/Chainsaw1.png"),
	preload("res://Art/Items/Exclusive/Sprites/Chainsaw2.png"),
	preload("res://Art/Items/Exclusive/Sprites/Chainsaw3.png")
]

const expeditionSawFrames = [
	sawFrames[0],
	preload("res://Art/Supplied20261126/items/approved_effects/chain_blade/drag_frame_1.png"),
	preload("res://Art/Supplied20261126/items/approved_effects/chain_blade/drag_frame_2.png"),
	preload("res://Art/Supplied20261126/items/approved_effects/chain_blade/drag_frame_3.png"),
]
const expeditionSawAnimation = preload("res://Art/Supplied20261126/items/approved_effects/chain_blade/combat_animation.tscn")

const pickupSound = preload("res://Audio/Sound/Chainsaw.ogg")
const sawSpeed: = 8.0

@onready var removeBuffs = getP("buffs") / 100.0
@onready var slowdown = getP("slow") / 100.0
@onready var sawAnimation = $Icon/AnimationPlayer

var sawFrame = 0
var sawTween: Tween

func onPrepare():
	setState(false)

func onPreDealDamage_early(damageRes: DamageResult):
	if damageRes.hasHit():
		if numCharges > 0:
			stealBuffsFraction(removeBuffs, 1000)
		else:
			removeBuffsFraction(removeBuffs, 1000)

		reduceSpeed(slowdown)

func pickup(pickupType = PickupType.Grabbed):
	super.pickup(pickupType)
	sawAnimation.play("Saw")
	sawTween = Util.refreshTween(sawTween)
	sawTween.tween_property(sawAnimation, "speed_scale", sawSpeed, 0.5).from(0.0)

func drop():
	var res = super.drop()
	sawTween = Util.refreshTween(sawTween)
	sawTween.tween_property(sawAnimation, "speed_scale", 0.0, 1.0)
	sawTween.tween_callback(Callable(sawAnimation, "stop"))

	return res

func setSawTexture():
	sawFrame += 1
	sawFrame %= 4
	if _uses_expedition_saw_frames():
		# All four frames have the same canvas and silhouette as the fitted icon.
		sprite.texture = expeditionSawFrames[sawFrame]
		updateShadowTexture()
		return
	var frame: Texture2D = sawFrames[sawFrame]
	if not pve_is_view() or not Expedition.bridge.apply_chain_blade_frame(self, frame):
		sprite.texture = frame
	updateShadowTexture()

func _uses_expedition_saw_frames() -> bool:
	return pve_is_view() and get_meta("pve_definition_id", "") == "chain_blade"

func createAnimation():
	if not _uses_expedition_saw_frames():
		return super.createAnimation()
	var clip = load("res://Code/Runtime/Behavior/Items/AnimationAndEffects.gd").createAnimation(self, expeditionSawAnimation)
	if not clip.has_meta("expedition_frames_configured"):
		var player: AnimationPlayer = clip.get_node("AnimationPlayer")
		var library := player.get_animation_library("").duplicate() as AnimationLibrary
		var swing := library.get_animation("Chainsaw").duplicate() as Animation
		var track := swing.find_track(NodePath("Sprite2D:texture"), Animation.TYPE_VALUE)
		for key in swing.track_get_key_count(track):
			var original: Texture2D = swing.track_get_key_value(track, key)
			var index: int = sawFrames.find(original)
			if index >= 0:
				swing.track_set_key_value(track, key, expeditionSawFrames[index])
		library.remove_animation("Chainsaw")
		library.add_animation("Chainsaw", swing)
		player.remove_animation_library("")
		player.add_animation_library("", library)
		clip.set_meta("expedition_frames_configured", true)
	clip.get_node("Sprite2D").texture = expeditionSawFrames[1]
	return clip

func onChargeReceived(_charge):
	if numCharges == 1:
		setState(true)
		playPickupSound()

func onChargeLeft(_charge):
	if numCharges == 0:
		setState(false)

func onShopEntered():
	onStateChanged(false)

func onStateChanged(charged):
	if charged:
		sawAnimation.play("Saw")
		sawAnimation.speed_scale = sawSpeed
	else:
		sawAnimation.stop()

func playPickupSound():
	Sound.playSound(pickupSound, 0, Util.randPitch(0.1) + 0.1)
