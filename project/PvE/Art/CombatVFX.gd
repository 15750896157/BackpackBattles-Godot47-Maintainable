extends Node
## Translate combat events into basic character poses.
const PALETTE = preload("res://PvE/Art/CombatPalette.gd")

func clear() -> void:
	for actor in [Game.PLAYER,Game.OPPONENT]:
		if is_instance_valid(actor) and is_instance_valid(actor.sprite) and actor.sprite.has_method("reset_pose"): actor.sprite.reset_pose()

func consume(event: Dictionary) -> void:
	if Game.state != Game.State.Combat: return
	var type = str(event.get("type",""))
	if type not in ["ITEM_ACTIVATED","PHYSICAL_DAMAGE","TRUE_DAMAGE","STATUS_DAMAGE","ARMOR_GAINED"]: return
	var side = int(event.get("source_side",0))
	var target_side = int(event.get("target_side",1-side))
	var profile = PALETTE.event_profile(event,Expedition.db,Expedition.flow.combat_result)
	var actor = Game.PLAYER if side == 0 else Game.OPPONENT
	var target = Game.PLAYER if target_side == 0 else Game.OPPONENT
	if type == "ITEM_ACTIVATED" and (bool(profile.weapon) or str(profile.kind) in ["arcane","guard","heal"]):
		if is_instance_valid(actor.sprite) and actor.sprite.has_method("attack"): actor.sprite.attack(str(profile.kind))
	elif type in ["PHYSICAL_DAMAGE","TRUE_DAMAGE","STATUS_DAMAGE"]:
		if float(event.get("value",0)) > 0:
			if is_instance_valid(target.sprite) and target.sprite.has_method("hurt"): target.sprite.hurt()
		if float(event.get("armor_absorbed",0)) > 0: defend(target_side)
	elif type == "ARMOR_GAINED" and float(event.get("value",0)) > 0: defend(target_side)

func defend(side: int) -> void:
	var actor = Game.PLAYER if side == 0 else Game.OPPONENT
	if is_instance_valid(actor.sprite) and actor.sprite.has_method("defend"): actor.sprite.defend()
