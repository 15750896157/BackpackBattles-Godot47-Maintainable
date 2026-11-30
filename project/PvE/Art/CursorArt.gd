extends RefCounted
const HAND_STATE_COUNT = 6
const HAND_SIZE := Vector2i(252, 256)
const SOURCE_SIZE := Vector2(252, 256)
const HAND_HOTSPOT := Vector2(17, 21) * Vector2(HAND_SIZE) / SOURCE_SIZE
const HAND_TEXTURE = preload("res://Art/Assets/Cursor/Cursor_default_small.png")

static func images() -> Array:
	var hand := HAND_TEXTURE.get_image()
	hand.resize(HAND_SIZE.x, HAND_SIZE.y, Image.INTERPOLATE_LANCZOS)
	var result: Array = []
	for index in HAND_STATE_COUNT:
		result.append(hand)
	return result
