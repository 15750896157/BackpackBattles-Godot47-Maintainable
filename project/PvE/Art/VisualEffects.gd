extends Node
## Hide decorative renderers without interrupting their scene or signal lifetimes.

const DECORATIVE_SPRITES = [&"AmuletGlow", &"Glow", &"GlowingDot", &"LightsaberGlow", &"QuitSignGlow"]

func _enter_tree() -> void:
	get_tree().node_added.connect(_hide_effect)

func _hide_effect(node: Node) -> void:
	if node is GPUParticles2D or node is CPUParticles2D:
		node.visibility_layer = 0
	elif node is Light2D or node is CanvasModulate:
		node.hide()
	elif node is Sprite2D and node.name in DECORATIVE_SPRITES:
		node.visibility_layer = 0
