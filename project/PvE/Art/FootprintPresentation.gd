extends RefCounted
## Display-only overrides for the audited items.

const CONTAINED_BAGS := [
	"bag_corner_satchel", "bag_cross_brace", "bag_gear_sling", "bag_guard_harness", "bag_herbal_tray",
]

const ALIGN_ART := [
	"blood_cup",
	"ember_phial",
	"expedition_bright_countermark",
	"expedition_feather_ice",
	"expedition_frontier_helm",
	"expedition_redheart_ember",
	"expedition_storm_tile",
	"legacy_arcane_boots",
	"legacy_book_of_basics",
	"legacy_book_of_darkness",
	"legacy_book_of_ice",
	"legacy_book_of_light",
	"legacy_card_ace_of_spades",
	"legacy_card_holo_fire_lizard",
	"legacy_card_joker",
	"legacy_card_reverse",
	"legacy_card_the_fool",
	"legacy_card_the_lovers",
	"legacy_gingerbread_man",
	"legacy_pet_armored_wisdom_puppy",
	"legacy_pet_friendly_fire",
	"legacy_pet_ghost",
	"legacy_pet_hedgehog",
	"legacy_pet_hyper_hedgehog",
	"legacy_pet_owl_spirit",
	"legacy_pet_snowmaster",
	"legacy_pet_wisdom_puppy",
	"legacy_prismatic_wand",
	"legacy_shell_totem",
	"legacy_strong_vampiric_potion",
	"legacy_wand",
	"legacy_wand_of_dissonance",
	"resonant_bell",
	"stamina_flask",
	"supply_salvage_pouch",
	"tonic_bottle",
	"toxin_bottle",
]

# Preferred visual centers for the verified backpack-only footprints.
const AUDITED_BACKPACK_CENTERS := {
	"supply_elven_gemstone": null,
	"supply_herb_pouch": null,
	"broad_axe": Vector2i(0, 1),
	"coal_burner": null,
	"cooling_fan": null,
	"counterweight": null,
	"expedition_ember_lariat": null,
	"expedition_skillet_breakfast": null,
	"repair_kit": null,
	"tower_shield": null,
	"transfusion_tube": null,
	"wildfire_alembic": null,
	"heavy_cleaver": Vector2i(0, 1),
	"retaliation_spikes": Vector2i(0, 1),
	"supply_double_axe": null,
	"expedition_hazel_ranger": null,
	"legacy_pan": Vector2i(0, 1),
	"legacy_pet_cthulhu": null,
	"legacy_pet_robodog": Vector2i(1, 0),
	"legacy_shepherds_crook": Vector2i(0, 1),
	"legacy_pet_cat_spirit": null,
	"legacy_pet_evil_hat": Vector2i(1, 0),
	"legacy_pet_paradise_birb": null,
	"legacy_pet_snake": null,
	"legacy_war_scythe": Vector2i(0, 1),
	"bag_of_giving": null,
	"bag_scholar_bag": null,
	"legacy_boomerang": null,
	"legacy_pet_crow": Vector2i(0, 1),
	"legacy_cupcake_dragon": null,
}

const STABLE_WORKBOOK_DRAG_ART := [
	"caustic_coil",
	"chain_blade",
	"layered_plates",
	"overdrive_ratchet",
	"repeater_crossbow",
	"execution_anvil",
	"charging_weight",
	"expedition_overhang_scythe",
	"field_manual",
	"focus_prism",
	"ignition_lens",
	"momentum_gear",
	"renewal_mortar",
	"spiked_guard",
	"spore_jar",
	"star_compass",
	"plague_retort",
]

const WORKBOOK_SHAPED_BAGS := [
	"expedition_folding_pack", "expedition_survey_frame", "expedition_beam_roll", "bag_potion_belt",
	"bag_twin_wing", "bag_step_case",
]

# One authored canvas cell is 96 texture pixels, with transparent empty corners.
const SILHOUETTE_IDS := [
	"bag_corner_satchel",
	"bag_cross_brace",
	"bag_gear_sling",
	"bag_guard_harness",
	"bag_herbal_tray",
	"bag_hollow_ring",
	"bag_twin_wing",
	"broad_axe",
	"expedition_hazel_ranger",
	"guardian_standard",
	"heavy_cleaver",
	"legacy_boomerang",
	"legacy_cupcake_dragon",
	"legacy_pan",
	"legacy_pet_cat_spirit",
	"legacy_pet_crow",
	"legacy_pet_cthulhu",
	"legacy_pet_evil_hat",
	"legacy_pet_paradise_birb",
	"legacy_pet_robodog",
	"legacy_pet_snake",
	"legacy_shepherds_crook",
	"legacy_war_scythe",
	"retaliation_spikes",
	"row_banner",
	"supply_double_axe",
	"venom_distiller",
]
const SILHOUETTE_CELL_PIXELS := 96.0

static func silhouette_path(id: String) -> String:
	return "res://PvE/Art/FootprintSprites/" + id + ".res" if id in SILHOUETTE_IDS else ""

static func for_item(id: String) -> Dictionary:
	if id in WORKBOOK_SHAPED_BAGS:
		return {"contain_bag": true, "show_backing": true, "use_bound_bag_art": true}
	if id == "bag_hollow_ring":
		return {"contain_bag": true, "show_backing": true, "use_bound_bag_art": true, "clear_ring_center": true}
	if id == "supply_spear":
		return {"base_art_degrees": -45}
	if id == "stone_hammer":
		return {"base_art_degrees": 90, "show_backing": true}
	if id == "expedition_belt_purse":
		return {"base_art_degrees": 90, "show_backing": true, "contain_bag": true, "use_bound_bag_art": true}
	if id in ALIGN_ART:
		return {"base_art_degrees": 90}
	if id in CONTAINED_BAGS:
		return {"contain_bag": true, "show_backing": true, "remove_white": id == "bag_corner_satchel"}
	return {}
