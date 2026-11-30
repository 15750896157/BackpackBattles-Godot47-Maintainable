extends "res://Code/Runtime/Scene/TransitionContext.gd"
## Native compatibility adapter. Domain/singleton access stays out of the layer.

func is_stopping() -> bool:
	return not is_instance_valid(AssetStream) or AssetStream.stopping

func appearance() -> Dictionary:
	return {"decorative_effects": false}

func acquire_input() -> void:
	InputBlocker.activate(InputBlocker.Source.Cinematic, false)

func release_input() -> void:
	if is_instance_valid(InputBlocker): InputBlocker.deactivate(InputBlocker.Source.Cinematic, false)

func begin_loading(reason: String, current: Callable) -> int:
	return await Expedition.loading_screen.begin_scene(reason, current)

func finish_loading(ticket: int) -> void:
	await Expedition.loading_screen.finish(ticket)

func cancel_loading(ticket: int) -> void:
	if is_instance_valid(Expedition) and is_instance_valid(Expedition.loading_screen):
		Expedition.loading_screen.cancel(ticket)
