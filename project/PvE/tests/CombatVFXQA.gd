extends "res://PvE/tests/NativeFeedbackQA.gd"
## Actual combat wiring without decorative effects.
var test_role: String = "armorer"

func snapshot(name: String):
	# Capture transient poses/effects on this frame, before they expire.
	check(not Expedition.art.curtain.busy and not Expedition.loading_screen.visible,"capture is past actual loading curtain: "+name)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output.path_join(name+".png"))

func real_frames(count: int) -> void:
	for index in count: await get_tree().process_frame

func start_combat(reduced: bool) -> bool:
	Expedition.set_process(true)
	await Expedition.return_to_title();await frames(4)
	for key in ["reduce_flash","reduce_motion","reduce_effects"]: Expedition.preferences.values[key]=reduced
	var loadout="archer_precision" if test_role=="archer" else "warrior_blades"
	check(Expedition.create_run(test_role,loadout,"tutorial",71015,true).ok,"current release run starts: "+loadout)
	Expedition.flow.skip_tutorial();Expedition.flow.choose_route(0)
	check(await wait_for(func():return Game.state==Game.State.Shop and not Game.sceneAnimation.is_playing() and not Expedition.entering_shop,25),"new-role shop is ready")
	await frames(2);Game.startCombatButton.activateButton()
	var ready=await wait_for(func():return Game.state==Game.State.Combat and Expedition.native_battle_ready and not Game.sceneAnimation.is_playing(),25)
	check(ready,"current release combat is ready: "+test_role)
	await frames(4)
	Expedition.set_process(false)
	return ready

func pose_test() -> void:
	var poses = Expedition.art.combat_fx
	var portrait = Game.PLAYER.sprite
	var body: Sprite2D = portrait.get_node("Body")
	var entries = Expedition.flow.run.build.duplicate(true)
	for kind in ["slash","heavy","arrow","arcane"]:
		poses.clear(); portrait.attack(kind)
		check(await wait_for(func(): return absf(body.skew) > 0.005, 0.35), "attack visibly deforms supplied portrait: "+kind)
		var feet = body.to_global(Vector2(body.texture.get_width()*0.5,body.texture.get_height()))
		check(feet.distance_to(portrait.global_position)<0.1,"pose keeps feet anchored: "+kind)
		await snapshot("pose-"+kind)
	poses.clear(); portrait.hurt()
	check(await wait_for(func(): return absf(body.skew) > 0.005, 0.35), "damage creates a distinct recoil pose")
	await snapshot("pose-hurt")
	poses.clear();portrait.defend()
	check(await wait_for(func(): return absf(body.skew) > 0.005, 0.35), "defense creates a guarded pose")
	await snapshot("pose-guard")
	check(await wait_for(func(): return is_zero_approx(body.skew) and is_zero_approx(body.rotation), 0.65), "pose returns to neutral without accumulating transforms")
	check(Expedition.flow.run.build==entries,"portrait deformation never changes canonical grid/build")

func effect_fixtures() -> void:
	check(Expedition.art.find_child("CombatEffectsLayer", true, false) == null, "combat effects canvas is not mounted")
	var particles := GPUParticles2D.new()
	add_child(particles)
	await real_frames(1)
	check(particles.visibility_layer == 0, "newly-instantiated particle emitters cannot render")
	particles.queue_free()
	check(Expedition.art.find_children("*", "PointLight2D", true, false).is_empty(), "decorative lighting is not mounted")
	var ticket = await Expedition.art.curtain.cover("effects-test")
	check(ticket >= 0 and Expedition.loading_screen.visible, "loading feedback remains visible while covered")
	check(not Expedition.art.curtain.overlay.visible, "transition cloud is hidden")
	await Expedition.art.curtain.reveal(ticket)

func run_tests():
	DirAccess.make_dir_recursive_absolute(output)
	check(await wait_for(func():return Expedition.initialized,90),"actual original Main initialized")
	var defaults = Expedition.preferences.values.duplicate(true)
	if await start_combat(false):
		var result_before=JSON.stringify(Expedition.flow.combat_result,"",true)
		var rng_before=JSON.stringify(Expedition.flow.run.rng,"",true)
		for index in Expedition.flow.combat_result.full_events.size():
			if Expedition.flow.combat_result.full_events[index].type=="ITEM_ACTIVATED":play_batch(index);break
		await pose_test();await effect_fixtures()
		check(JSON.stringify(Expedition.flow.combat_result,"",true)==result_before,"all new effects leave full combat result byte-identical")
		check(JSON.stringify(Expedition.flow.run.rng,"",true)==rng_before,"all new effects consume no authoritative RNG")
		Expedition.flow.advance_combat(10000);Expedition.show_battle_result();await frames(4)
		var outcome := "victory" if int(Expedition.flow.combat_result.winner_side) == 0 else "defeat"
		var result_key := "result_%s_ribbon" % outcome
		var emblem: TextureRect = Expedition.panel.find_child("Ref_"+result_key,true,false)
		check(emblem!=null and emblem.is_visible_in_tree() and emblem.texture!=null and emblem.texture.resource_path=="res://Art/Supplied20261109/ui/"+result_key+".png","result displays the supplied banner for its actual outcome")
		for key in ["guide","home"]:
			var image=Expedition.menus.shell.image(key)
			check("Supplied20261102" in image.resource_path,"settlement toolbar uses current art: "+key)
		await snapshot("result-current-icons")
		await Expedition.return_to_title();await frames()
		test_role="archer"
		if await start_combat(false):
			for index in Expedition.flow.combat_result.full_events.size():
				var event=Expedition.flow.combat_result.full_events[index]
				if event.type=="ITEM_ACTIVATED" and int(event.source_side)==0 and str(event.get("source","")) != "":
					play_batch(index);break
			check(Expedition.art.find_child("CombatEffectsLayer", true, false) == null, "archer activation leaves the trail canvas absent")
			await real_frames(6);await snapshot("actual-archer-weapon")
			var run_id=Expedition.flow.run.run_id
			await Expedition.return_to_title();await frames()
			Expedition.set_process(true)
			await Expedition.continue_run();await frames(4)
			check(await wait_for(func():return Expedition.flow.run.run_id==run_id and Game.state==Game.State.Combat and Expedition.native_battle_ready,25),"new effects do not break saved current-archer combat restoration")
			await Expedition.return_to_title();await frames()
	Expedition.preferences.values=defaults
	var file=FileAccess.open(output.path_join("combat-vfx-report.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok":failures.is_empty(),"checks":checks,"failures":failures,"evidence":evidence},"\t"));file.close()
	Game._begin_shutdown();await AssetStream.drain();get_tree().call_deferred("quit",0 if failures.is_empty() else 1)
