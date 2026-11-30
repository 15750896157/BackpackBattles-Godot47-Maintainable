extends RefCounted
## Per-definition artwork for the four approved potion replacements.
const ROOT := "res://Art/Supplied20261126/items/approved_effects/"
const LIQUID_SHADER = preload(ROOT + "bottle_liquid.gdshader")
const NOISE = preload("res://Art/Assets/Noise/LavaNoise.png")
const TONES := {
	"ember_phial": [Color("ff9d54"), Color("df4319"), Color("82101a")],
	"plague_retort": [Color("b5f85e"), Color("72ae30"), Color("225115")],
	"tonic_bottle": [Color("ff9270"), Color("ed3a36"), Color("991a2f")],
	"toxin_bottle": [Color("c0f35e"), Color("76cf28"), Color("28751e")],
}
const PREVIEW_LIQUID = preload("res://Art/Assets/BottleOfBooze.tscn")
const STAMINA_ROOT := "res://Art/Supplied20261126/items/stamina_flask_layers/"
const BADGE_OFFSET := Vector2(16, 20.5)
const BADGE_SCALE := 15.0 / 32.0

static var glass_cache: Dictionary = {}
static var blank_cache: Dictionary = {}

static func has_layers(id: String) -> bool:
	return TONES.has(id)

static func animation_for(id: String) -> PackedScene:
	return load(ROOT + id + "/combat_animation.tscn")

static func configure_icon(icon: Sprite2D, id: String) -> void:
	if icon.has_meta("approved_potion_art"):
		return
	var source := icon.texture
	var liquid: Sprite2D = icon.get_node("BottleOfBooze")
	var shell: Sprite2D = icon.get_node("Flask1Overlay")
	var mask: Texture2D = load(ROOT + id + "/liquid_mask.png")
	liquid.texture = mask
	liquid.material = liquid_material(mask, TONES[id])
	# Legacy rotations had a curve tuned to a different bottle silhouette.
	liquid.levelCurve = Curve.new()
	liquid.offset = Vector2.ZERO
	liquid.position = icon.offset
	liquid.rotation = 0.0
	liquid.centered = true
	shell.texture = load(ROOT + id + "/bottle_overlay.png") if id == "plague_retort" else glass_for(source, mask)
	shell.offset = Vector2.ZERO
	shell.position = icon.offset
	shell.rotation = 0.0
	shell.use_parent_material = false
	shell.centered = true
	if id == "toxin_bottle":
		var badge: Sprite2D = icon.get_node("Poison")
		badge.texture = load(ROOT + id + "/poison_badge.png")
		badge.offset = Vector2.ZERO
		badge.scale = Vector2.ONE * BADGE_SCALE
		badge.position = icon.offset + BADGE_OFFSET
		badge.centered = true
	icon.set_meta("approved_potion_art", id)

static func align_and_draw(icon: Sprite2D, display_degrees: int) -> void:
	var angle := deg_to_rad(display_degrees)
	for key in ["BottleOfBooze", "Flask1Overlay"]:
		var layer: Sprite2D = icon.get_node(key)
		layer.position = icon.offset
		layer.rotation = angle
	if icon.get_meta("approved_potion_art", "") == "toxin_bottle":
		var badge: Sprite2D = icon.get_node("Poison")
		badge.position = icon.offset + BADGE_OFFSET.rotated(angle)
		badge.rotation = angle
	# Keep geometry fitting based on the main texture. Draw the shell and
	# liquid independently so the old icon's activation track cannot show
	# a second, permanently filled bottle underneath.
	var size := Vector2i(icon.texture.get_size())
	if not blank_cache.has(size):
		blank_cache[size] = ImageTexture.create_from_image(
			Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8))
	icon.texture = blank_cache[size]

## The book keeps a full, still bottle while sharing its backpack layers.
static func add_codex_layers(icon: Sprite2D, id: String) -> Sprite2D:
	if not has_layers(id) and id != "stamina_flask":
		return null
	var liquid := PREVIEW_LIQUID.instantiate() as Sprite2D
	liquid.name = "BottleOfBooze"
	liquid.process_mode = Node.PROCESS_MODE_DISABLED
	liquid.rotation = 0.0
	icon.add_child(liquid)
	var shell := Sprite2D.new()
	shell.name = "Flask1Overlay"
	icon.add_child(shell)
	if id == "stamina_flask":
		liquid.texture = preload(STAMINA_ROOT + "liquid_mask.png")
		liquid.material = preload(STAMINA_ROOT + "red_liquid.tres").duplicate()
		shell.texture = preload(STAMINA_ROOT + "bottle_overlay.png")
	else:
		if id == "toxin_bottle":
			var badge := Sprite2D.new()
			badge.name = "Poison"
			icon.add_child(badge)
		configure_icon(icon, id)
	# Retain the source texture for the existing blueprint fitting and measurements.
	icon.self_modulate.a = 0.0
	return liquid

static func liquid_material(mask: Texture2D, colors: Array) -> ShaderMaterial:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0, 0.35, 1])
	gradient.colors = PackedColorArray(colors)
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
	var material := ShaderMaterial.new()
	material.shader = LIQUID_SHADER
	material.set_shader_parameter("gradient", ramp)
	material.set_shader_parameter("bubbleNoise", NOISE)
	var dimensions := mask.get_size()
	var box := Rect2(mask.get_image().get_used_rect())
	material.set_shader_parameter("cavity_center", box.get_center() / dimensions)
	material.set_shader_parameter("cavity_half_size", box.size / (2.0 * dimensions))
	return material

static func glass_for(source: Texture2D, mask: Texture2D) -> Texture2D:
	var key := [source.resource_path, mask.resource_path]
	if glass_cache.has(key):
		return glass_cache[key]
	var image := source.get_image()
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	var cutout := mask.get_image()
	for y in image.get_height():
		for x in image.get_width():
			var color := image.get_pixel(x, y)
			var coverage := cutout.get_pixel(x, y).a
			if coverage <= 0.0:
				continue
			var gray := color.get_luminance()
			var glass := Color(gray * 0.78, gray * 0.88, gray, color.a * 0.39)
			image.set_pixel(x, y, color.lerp(glass, coverage))
	var texture := ImageTexture.create_from_image(image)
	texture.resource_name = source.resource_path + "#aligned_glass"
	glass_cache[key] = texture
	return texture
