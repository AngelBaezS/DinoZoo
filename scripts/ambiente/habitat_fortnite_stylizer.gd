@tool
class_name HabitatFortniteStylizer
extends RefCounted

## ============================================================================
## HABITAT FORTNITE STYLIZER — DinoZoo PCVR Forward+
## ============================================================================
## Aplica texturas triplanares 2K estilo Fortnite (animadas con toque realista PBR)
## a todos los hábitats de dinosaurios y sus props (suelos, pasto con brisa,
## rocas con pátina superior, madera, concreto, metal y follaje con viento),
## preservando intactos dinosaurios, agua, cristales, carteles y luces emisivas,
## y manteniendo 100% compatible el batching MultiMesh/MergedStaticBatches.
## ============================================================================

const SHADER_STYLIZED_PATH := "res://materiales/shaders/habitat_fortnite_stylized.gdshader"
const SHADER_FOLIAGE_PATH := "res://materiales/shaders/habitat_fortnite_foliage.gdshader"

const TEX_GRASS_ALBEDO := "res://assets/ambiente/texturas/fortnite_grass_albedo.png"
const TEX_GRASS_NORMAL := "res://assets/ambiente/texturas/fortnite_grass_normal.png"
const TEX_DIRT_ALBEDO := "res://assets/ambiente/texturas/fortnite_dirt_albedo.png"
const TEX_DIRT_NORMAL := "res://assets/ambiente/texturas/fortnite_dirt_normal.png"
const TEX_ROCK_ALBEDO := "res://assets/ambiente/texturas/fortnite_rock_albedo.png"
const TEX_ROCK_NORMAL := "res://assets/ambiente/texturas/fortnite_rock_normal.png"
const TEX_WOOD_ALBEDO := "res://assets/ambiente/texturas/fortnite_wood_albedo.png"
const TEX_WOOD_NORMAL := "res://assets/ambiente/texturas/fortnite_wood_normal.png"
const TEX_CONCRETE_ALBEDO := "res://assets/ambiente/texturas/fortnite_concrete_albedo.png"
const TEX_CONCRETE_NORMAL := "res://assets/ambiente/texturas/fortnite_concrete_normal.png"
const TEX_FOLIAGE_ALBEDO := "res://assets/ambiente/texturas/fortnite_foliage_albedo.png"
const TEX_FOLIAGE_NORMAL := "res://assets/ambiente/texturas/fortnite_foliage_normal.png"

var _shader_stylized: Shader
var _shader_foliage: Shader
var _textures: Dictionary = {}
var _material_cache: Dictionary = {}
var _styled_mesh_cache: Dictionary = {} # orig_mesh_rid -> Mesh

const SKIP_NAME_KEYWORDS := [
	"water", "foam", "glass", "window", "floodlight",
	"cavevoid", "caustic", "cartel", "plaque", "screen", "laser",
	"contenedor", "foodslots", "dino_food", "carne", "meat"
]

const FOLIAGE_KEYWORDS := [
	"leaf", "leaves", "foliage", "fern", "helecho",
	"palm_leaf", "palmleaves", "pine_leaf", "pineneedle",
	"needle", "hay_greens", "fodder", "bush", "canopy",
	"crown", "frond", "cycad", "horsetail"
]

const GRASS_KEYWORDS := [
	"grass", "lawn", "turf", "meadow", "savanna", "pasto", "verge"
]

const METAL_KEYWORDS := [
	"steel", "metal", "iron", "grating", "crane", "railing",
	"mullion", "towerroof", "barandal", "reja"
]

const WOOD_KEYWORDS := [
	"wood", "timber", "bark", "trunk", "log", "tronco",
	"trough", "gatewood", "towerwood", "plank", "post"
]

const ROCK_KEYWORDS := [
	"rock", "cliff", "cave", "quarry", "boulder", "stone",
	"roca", "cueva", "bone", "crag", "mesa"
]

const CONCRETE_KEYWORDS := [
	"concrete", "bunker", "deck", "curb", "road", "plinth",
	"wall", "perimeter", "foundation", "floor", "stair",
	"plaza", "pavement", "gate", "pillar", "buttress"
]

const DIRT_KEYWORDS := [
	"dirt", "earth", "mud", "clay", "sand", "shore", "bed",
	"soil", "pitfloor", "pit_floor", "ground", "tierra", "arena", "barro"
]


func _ensure_resources() -> bool:
	if _shader_stylized == null:
		_shader_stylized = load(SHADER_STYLIZED_PATH) as Shader
	if _shader_foliage == null:
		_shader_foliage = load(SHADER_FOLIAGE_PATH) as Shader
	if _shader_stylized == null or _shader_foliage == null:
		return false

	if _textures.is_empty():
		_textures = {
			"grass": [load(TEX_GRASS_ALBEDO) as Texture2D, load(TEX_GRASS_NORMAL) as Texture2D],
			"dirt": [load(TEX_DIRT_ALBEDO) as Texture2D, load(TEX_DIRT_NORMAL) as Texture2D],
			"rock": [load(TEX_ROCK_ALBEDO) as Texture2D, load(TEX_ROCK_NORMAL) as Texture2D],
			"wood": [load(TEX_WOOD_ALBEDO) as Texture2D, load(TEX_WOOD_NORMAL) as Texture2D],
			"concrete": [load(TEX_CONCRETE_ALBEDO) as Texture2D, load(TEX_CONCRETE_NORMAL) as Texture2D],
			"foliage": [load(TEX_FOLIAGE_ALBEDO) as Texture2D, load(TEX_FOLIAGE_NORMAL) as Texture2D],
		}
	return true


func apply_to_all_habitats(scene_root: Node) -> Dictionary:
	var summary := {
		"habitats": 0,
		"meshes_visited": 0,
		"surfaces_styled": 0,
		"foliage_surfaces": 0,
		"grass_surfaces": 0,
		"skipped_surfaces": 0,
		"unique_materials": _material_cache.size(),
	}
	if not is_instance_valid(scene_root) or not _ensure_resources():
		return summary

	var habitats := HabitatTerrainCarver.new().find_all_habitats(scene_root)
	for hab in habitats:
		var st := apply_to_habitat(hab)
		summary["habitats"] += 1
		summary["meshes_visited"] += int(st.get("meshes_visited", 0))
		summary["surfaces_styled"] += int(st.get("surfaces_styled", 0))
		summary["foliage_surfaces"] += int(st.get("foliage_surfaces", 0))
		summary["grass_surfaces"] += int(st.get("grass_surfaces", 0))
		summary["skipped_surfaces"] += int(st.get("skipped_surfaces", 0))

	summary["unique_materials"] = _material_cache.size()
	return summary


func apply_to_habitat(habitat: Node) -> Dictionary:
	var stats := {
		"meshes_visited": 0,
		"surfaces_styled": 0,
		"foliage_surfaces": 0,
		"grass_surfaces": 0,
		"skipped_surfaces": 0,
		"unique_materials": _material_cache.size(),
	}
	if not is_instance_valid(habitat) or not _ensure_resources():
		return stats

	var meshes: Array[MeshInstance3D] = []
	_collect_habitat_meshes(habitat, habitat, meshes)

	for mi in meshes:
		if not is_instance_valid(mi) or mi.mesh == null:
			continue
		if bool(mi.get_meta("_sunken_hidden", false)):
			continue
		if _has_any_keyword(mi.name.to_lower(), SKIP_NAME_KEYWORDS):
			stats["skipped_surfaces"] += maxi(1, mi.mesh.get_surface_count())
			continue

		stats["meshes_visited"] += 1

		# 1. material_override completo
		if mi.material_override != null:
			var ov_mat := mi.material_override
			if _should_skip_material(ov_mat, mi.name):
				stats["skipped_surfaces"] += 1
			else:
				var res := _get_or_create_styled_material(ov_mat, mi.name, _get_prop_hint(mi, habitat))
				if res["mat"] != null:
					mi.material_override = res["mat"] as ShaderMaterial
					_record_cat(stats, str(res["category"]))
				else:
					stats["skipped_surfaces"] += 1
			continue

		# 2. Superficies del Mesh (y posibles surface_override_material)
		var sc := mi.mesh.get_surface_count()
		if sc == 0:
			continue

		var prop_hint := _get_prop_hint(mi, habitat)
		var surface_ov_any := false
		for s in range(sc):
			if mi.get_surface_override_material(s) != null:
				surface_ov_any = true
				break

		if surface_ov_any:
			for s in range(sc):
				var smat := mi.get_active_material(s)
				if _should_skip_material(smat, mi.name):
					stats["skipped_surfaces"] += 1
					continue
				var res := _get_or_create_styled_material(smat, mi.name, prop_hint)
				if res["mat"] != null:
					mi.set_surface_override_material(s, res["mat"] as ShaderMaterial)
					_record_cat(stats, str(res["category"]))
				else:
					stats["skipped_surfaces"] += 1
			continue

		# 3. Cachear un Mesh duplicado por RID original para no contaminar Escenario2km
		#    y mantener idéntico RID entre instancias repetidas del mismo prop (MultiMesh batching)
		var orig_mesh := mi.mesh
		var orig_rid := orig_mesh.get_rid().get_id()
		if _styled_mesh_cache.has(orig_rid):
			mi.mesh = _styled_mesh_cache[orig_rid] as Mesh
			var cached_mesh := mi.mesh
			for s in range(cached_mesh.get_surface_count()):
				var cmat := cached_mesh.surface_get_material(s)
				if cmat is ShaderMaterial and (cmat as ShaderMaterial).shader != null:
					var sp := (cmat as ShaderMaterial).shader.resource_path
					if sp == SHADER_FOLIAGE_PATH:
						_record_cat(stats, "foliage")
					elif sp == SHADER_STYLIZED_PATH:
						if bool((cmat as ShaderMaterial).get_shader_parameter("is_grass_surface")):
							_record_cat(stats, "grass")
						else:
							_record_cat(stats, "solid")
					else:
						stats["skipped_surfaces"] += 1
				else:
					stats["skipped_surfaces"] += 1
			continue

		var dup_mesh := orig_mesh.duplicate(false) as Mesh
		if dup_mesh == null:
			continue
		var modified_any := false
		for s in range(dup_mesh.get_surface_count()):
			var smat := dup_mesh.surface_get_material(s)
			if _should_skip_material(smat, mi.name):
				stats["skipped_surfaces"] += 1
				continue
			var res := _get_or_create_styled_material(smat, mi.name, prop_hint)
			if res["mat"] != null:
				dup_mesh.surface_set_material(s, res["mat"] as ShaderMaterial)
				_record_cat(stats, str(res["category"]))
				modified_any = true
			else:
				stats["skipped_surfaces"] += 1

		if modified_any:
			_styled_mesh_cache[orig_rid] = dup_mesh
			mi.mesh = dup_mesh
		else:
			_styled_mesh_cache[orig_rid] = orig_mesh

	stats["unique_materials"] = _material_cache.size()
	return stats


func _record_cat(stats: Dictionary, cat: String) -> void:
	stats["surfaces_styled"] += 1
	if cat == "foliage":
		stats["foliage_surfaces"] += 1
	elif cat == "grass":
		stats["grass_surfaces"] += 1


func _collect_habitat_meshes(node: Node, hab_root: Node, out: Array[MeshInstance3D]) -> void:
	if not is_instance_valid(node):
		return
	if node != hab_root and _is_excluded_subtree(node):
		return
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_habitat_meshes(child, hab_root, out)


func _is_excluded_subtree(node: Node) -> bool:
	if node is Skeleton3D:
		return true
	if node.is_in_group("dinosaurios") or node.is_in_group("dino_food") or node.is_in_group("food_containers"):
		return true
	var ln := node.name.to_lower()
	if "cartel" in ln or "plaque" in ln or "water" in ln or "foam" in ln or "floodlight" in ln or "playervr" in ln or "contenedor" in ln:
		return true
	var scr: Script = node.get_script() as Script
	if scr != null:
		var sp := scr.resource_path.to_lower()
		if "/dinosaurios/" in sp or "cartel_dinosaurio" in sp or "contenedor_comida" in sp or "vr_hand_food" in sp or "water_manager" in sp or "foam_ring" in sp:
			return true
	if ln.begins_with("dino_") or ln.ends_with("_dino"):
		return true
	return false


func _get_prop_hint(mi: MeshInstance3D, habitat: Node) -> String:
	var p := mi.get_parent()
	if p != null and p != habitat:
		return p.name.to_lower()
	return ""


func _should_skip_material(mat: Material, mesh_name: String) -> bool:
	if mat == null:
		return true
	var mname := mat.resource_name.to_lower()
	if _has_any_keyword(mname, SKIP_NAME_KEYWORDS):
		return true

	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader == null:
			return true
		var sp := sm.shader.resource_path.to_lower()
		if "dino_stylized" in sp or "water" in sp or "terrain_habitat" in sp or "habitat_fortnite" in sp:
			return true
		# Otros shaders personalizados desconocidos se conservan intactos
		return true

	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		if bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return true
		if bm.albedo_color.a < 0.98:
			return true
		if bm.emission_enabled:
			return true
		return false

	return true


func _get_or_create_styled_material(src_mat: Material, mesh_name: String, prop_hint: String) -> Dictionary:
	var bm := src_mat as BaseMaterial3D
	if bm == null:
		return {"mat": null, "category": "skip"}

	var mat_name := bm.resource_name.to_lower()
	var m_lower := mesh_name.to_lower()
	var combined := mat_name + " " + m_lower + " " + prop_hint

	var cat := _classify_category(mat_name, m_lower, combined, bm)
	var variant := _get_subvariant(cat, combined)

	var src_col := bm.albedo_color
	var rough := bm.roughness
	var metal := bm.metallic
	var tint := _compute_biome_tint(cat, src_col)

	var q_r := int(round(tint.r * 64.0))
	var q_g := int(round(tint.g * 64.0))
	var q_b := int(round(tint.b * 64.0))
	var q_ro := int(round(rough * 20.0))
	var q_me := int(round(metal * 20.0))
	var cache_key := "%s|%s|%d_%d_%d|%d|%d" % [cat, variant, q_r, q_g, q_b, q_ro, q_me]

	if _material_cache.has(cache_key):
		return {"mat": _material_cache[cache_key] as ShaderMaterial, "category": cat}

	var sm := ShaderMaterial.new()
	if cat == "foliage":
		sm.shader = _shader_foliage
		var pair: Array = _textures["foliage"]
		sm.set_shader_parameter("albedo_tex", pair[0])
		sm.set_shader_parameter("normal_tex", pair[1])
		sm.set_shader_parameter("base_tint", tint)
		sm.set_shader_parameter("tile_scale", 0.55 if variant == "fern" else 0.40)
		sm.set_shader_parameter("normal_strength", 0.46)
		sm.set_shader_parameter("roughness_val", 0.72)
		sm.set_shader_parameter("color_saturation", 1.15)
		sm.set_shader_parameter("wind_dir", Vector2(0.82, 0.57))
		sm.set_shader_parameter("wind_speed", 1.35)
		if variant == "fern" or variant == "palm":
			sm.set_shader_parameter("wind_strength", 0.105)
			sm.set_shader_parameter("flutter_strength", 0.032)
		elif variant == "fodder":
			sm.set_shader_parameter("wind_strength", 0.025)
			sm.set_shader_parameter("flutter_strength", 0.010)
		else:
			sm.set_shader_parameter("wind_strength", 0.072)
			sm.set_shader_parameter("flutter_strength", 0.024)
		sm.set_shader_parameter("backlight_strength", 0.42)
		sm.set_shader_parameter("backlight_color", _compute_backlight_color(tint))
	else:
		sm.shader = _shader_stylized
		var pair_key := cat if _textures.has(cat) else "concrete"
		var pair: Array = _textures[pair_key]
		sm.set_shader_parameter("albedo_tex", pair[0])
		sm.set_shader_parameter("normal_tex", pair[1])
		sm.set_shader_parameter("base_tint", tint)
		sm.set_shader_parameter("wind_dir", Vector2(0.82, 0.57))
		sm.set_shader_parameter("wind_speed", 1.35)

		match cat:
			"grass":
				sm.set_shader_parameter("is_grass_surface", true)
				sm.set_shader_parameter("tile_scale", 0.16)
				sm.set_shader_parameter("normal_strength", 0.55)
				sm.set_shader_parameter("roughness_val", 0.80)
				sm.set_shader_parameter("metallic_val", 0.0)
				sm.set_shader_parameter("specular_val", 0.36)
				sm.set_shader_parameter("dual_scale_blend", 0.55)
				sm.set_shader_parameter("color_saturation", 1.08)
				sm.set_shader_parameter("wind_shimmer", 0.14)
				sm.set_shader_parameter("top_moss_strength", 0.0)
				sm.set_shader_parameter("rim_strength", 0.12)
			"dirt":
				sm.set_shader_parameter("is_grass_surface", false)
				sm.set_shader_parameter("tile_scale", 0.22)
				sm.set_shader_parameter("normal_strength", 0.54)
				sm.set_shader_parameter("roughness_val", clampf(maxf(rough, 0.80), 0.72, 0.94))
				sm.set_shader_parameter("metallic_val", 0.0)
				sm.set_shader_parameter("specular_val", 0.28)
				sm.set_shader_parameter("dual_scale_blend", 0.50)
				sm.set_shader_parameter("color_saturation", 1.14)
				sm.set_shader_parameter("top_moss_strength", 0.0)
				sm.set_shader_parameter("rim_strength", 0.10)
			"rock":
				sm.set_shader_parameter("is_grass_surface", false)
				sm.set_shader_parameter("tile_scale", 0.22)
				sm.set_shader_parameter("normal_strength", 0.62)
				sm.set_shader_parameter("roughness_val", clampf(maxf(rough, 0.78), 0.72, 0.94))
				sm.set_shader_parameter("metallic_val", 0.0)
				sm.set_shader_parameter("specular_val", 0.36)
				sm.set_shader_parameter("dual_scale_blend", 0.45)
				sm.set_shader_parameter("color_saturation", 1.12)
				var moss_str := 0.0
				if variant == "moss":
					moss_str = 0.44
				elif variant == "standard":
					moss_str = 0.22
				sm.set_shader_parameter("top_moss_strength", moss_str)
				sm.set_shader_parameter("rim_strength", 0.16)
			"wood":
				sm.set_shader_parameter("is_grass_surface", false)
				sm.set_shader_parameter("tile_scale", 0.38)
				sm.set_shader_parameter("normal_strength", 0.58)
				sm.set_shader_parameter("roughness_val", clampf(maxf(rough, 0.72), 0.66, 0.92))
				sm.set_shader_parameter("metallic_val", 0.0)
				sm.set_shader_parameter("specular_val", 0.32)
				sm.set_shader_parameter("dual_scale_blend", 0.22)
				sm.set_shader_parameter("color_saturation", 1.14)
				sm.set_shader_parameter("top_moss_strength", 0.0)
				sm.set_shader_parameter("rim_strength", 0.14)
			"metal":
				sm.set_shader_parameter("is_grass_surface", false)
				sm.set_shader_parameter("tile_scale", 0.55)
				sm.set_shader_parameter("normal_strength", 0.24)
				sm.set_shader_parameter("roughness_val", clampf(rough if rough < 0.75 else 0.38, 0.22, 0.62))
				sm.set_shader_parameter("metallic_val", clampf(maxf(metal, 0.60), 0.45, 0.88))
				sm.set_shader_parameter("specular_val", 0.68)
				sm.set_shader_parameter("dual_scale_blend", 0.15)
				sm.set_shader_parameter("color_saturation", 1.06)
				sm.set_shader_parameter("top_moss_strength", 0.0)
				sm.set_shader_parameter("rim_strength", 0.24)
			_:
				# concrete y fallback arquitectónico
				sm.set_shader_parameter("is_grass_surface", false)
				sm.set_shader_parameter("tile_scale", 0.25)
				sm.set_shader_parameter("normal_strength", 0.44)
				sm.set_shader_parameter("roughness_val", clampf(maxf(rough, 0.74), 0.68, 0.92))
				sm.set_shader_parameter("metallic_val", 0.0)
				sm.set_shader_parameter("specular_val", 0.38)
				sm.set_shader_parameter("dual_scale_blend", 0.32)
				sm.set_shader_parameter("color_saturation", 1.06)
				sm.set_shader_parameter("top_moss_strength", 0.0)
				sm.set_shader_parameter("rim_strength", 0.15)

	_material_cache[cache_key] = sm
	return {"mat": sm, "category": cat}


func _classify_category(mat_name: String, mesh_name: String, combined: String, bm: BaseMaterial3D) -> String:
	if _has_any_keyword(mat_name, FOLIAGE_KEYWORDS) or _has_any_keyword(mesh_name, FOLIAGE_KEYWORDS):
		return "foliage"
	if _has_any_keyword(mat_name, GRASS_KEYWORDS) or _has_any_keyword(mesh_name, GRASS_KEYWORDS):
		return "grass"
	if _has_any_keyword(mat_name, METAL_KEYWORDS) or _has_any_keyword(mesh_name, METAL_KEYWORDS):
		return "metal"
	if _has_any_keyword(mat_name, WOOD_KEYWORDS) or _has_any_keyword(mesh_name, WOOD_KEYWORDS):
		return "wood"
	if _has_any_keyword(mat_name, ROCK_KEYWORDS) or _has_any_keyword(mesh_name, ROCK_KEYWORDS):
		return "rock"
	if _has_any_keyword(mat_name, CONCRETE_KEYWORDS) or _has_any_keyword(mesh_name, CONCRETE_KEYWORDS):
		return "concrete"
	if _has_any_keyword(mat_name, DIRT_KEYWORDS) or _has_any_keyword(mesh_name, DIRT_KEYWORDS):
		return "dirt"

	# Segundo paso usando prop_hint (p.ej. mesh genérico bajo un nodo padre con nombre)
	if _has_any_keyword(combined, FOLIAGE_KEYWORDS):
		return "foliage"
	if _has_any_keyword(combined, GRASS_KEYWORDS):
		return "grass"
	if _has_any_keyword(combined, METAL_KEYWORDS):
		return "metal"
	if _has_any_keyword(combined, WOOD_KEYWORDS):
		return "wood"
	if _has_any_keyword(combined, ROCK_KEYWORDS):
		return "rock"
	if _has_any_keyword(combined, CONCRETE_KEYWORDS):
		return "concrete"
	if _has_any_keyword(combined, DIRT_KEYWORDS):
		return "dirt"

	# Fallback inteligente por propiedades PBR y tono HSV
	if bm.metallic > 0.35:
		return "metal"
	var c := bm.albedo_color
	var sat := c.s
	var hue := c.h
	if sat > 0.25 and hue >= 0.18 and hue <= 0.46:
		if "arbol" in combined or "tree" in combined or "palm" in combined or "pine" in combined or "pino" in combined:
			return "foliage"
		return "grass"
	if sat < 0.14:
		return "concrete" if c.v > 0.38 else "rock"
	if hue < 0.16 or hue > 0.90:
		return "dirt"
	return "rock"


func _get_subvariant(cat: String, combined: String) -> String:
	if cat == "foliage":
		if "fern" in combined or "helecho" in combined or "bush" in combined or "cycad" in combined:
			return "fern"
		if "palm" in combined:
			return "palm"
		if "fodder" in combined or "hay" in combined:
			return "fodder"
		return "tree"
	if cat == "rock":
		if "moss" in combined:
			return "moss"
		if "orange" in combined or "bone" in combined or "cave" in combined or "cueva" in combined:
			return "dry"
		return "standard"
	return "default"


func _compute_biome_tint(cat: String, src: Color) -> Color:
	if cat == "grass":
		# Neutraliza contra el brillo verde base de fortnite_grass_albedo preservando variantes
		var r := clampf(src.r / 0.48, 0.72, 1.25)
		var g := clampf(src.g / 0.68, 0.74, 1.22)
		var b := clampf(src.b / 0.33, 0.72, 1.25)
		return Color(lerpf(1.0, r, 0.54), lerpf(1.0, g, 0.54), lerpf(1.0, b, 0.54), 1.0)

	if cat == "foliage":
		# fortnite_foliage_albedo tiene media ~ (0.53, 0.65, 0.39)
		var r := clampf(src.r / 0.53, 0.38, 1.52)
		var g := clampf(src.g / 0.65, 0.38, 1.46)
		var b := clampf(src.b / 0.39, 0.35, 1.48)
		var out := Color(r, g, b, 1.0)
		var l := out.get_luminance()
		return Color(
			clampf(lerpf(l, out.r, 1.12), 0.15, 1.45),
			clampf(lerpf(l, out.g, 1.12), 0.15, 1.45),
			clampf(lerpf(l, out.b, 1.12), 0.15, 1.45),
			1.0
		)

	# Resto de texturas tienen brillo medio ~0.75-0.80 -> compensar x1.22 para no oscurecer el hábitat
	var boost := 1.22
	var col := Color(
		clampf(src.r * boost, 0.08, 1.32),
		clampf(src.g * boost, 0.08, 1.32),
		clampf(src.b * boost, 0.08, 1.32),
		1.0
	)
	var sat_boost := 1.12 if (cat == "dirt" or cat == "rock" or cat == "wood") else 1.04
	var lum := col.get_luminance()
	return Color(
		clampf(lerpf(lum, col.r, sat_boost), 0.08, 1.35),
		clampf(lerpf(lum, col.g, sat_boost), 0.08, 1.35),
		clampf(lerpf(lum, col.b, sat_boost), 0.08, 1.35),
		1.0
	)


func _compute_backlight_color(tint: Color) -> Color:
	return Color(
		clampf(tint.r * 1.12 + 0.12, 0.30, 1.0),
		clampf(tint.g * 1.14 + 0.10, 0.35, 1.0),
		clampf(tint.b * 0.85 + 0.04, 0.12, 0.85),
		1.0
	)


func _has_any_keyword(text: String, keywords: Array) -> bool:
	for kw in keywords:
		if str(kw) in text:
			return true
	return false
