extends RefCounted
## Presentation follows committed transactions and never changes run data or RNG.

var owner
var sale_count = 0

func _init(expedition):
	owner = expedition

func reveal_popup():
	owner.panel.position = Vector2(110, 20)
	owner.panel.modulate = Color.WHITE
	owner.modal_shield.modulate = Color.WHITE

func close_popup():
	reveal_popup()

func sell(box, item, _amount: int):
	sale_count += 1
	Sound.playSound(box.openSound)
	box.chomp()
	item.prepareDiscard()
	item.discard()
