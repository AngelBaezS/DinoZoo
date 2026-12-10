@tool
class_name ParkGrassManager
extends Node3D

## ============================================================================
## PARK GRASS MANAGER — DinoZoo VR (Streaming 3D Animado en Todo el Mapa)
## ============================================================================
## Sistema propio libre de addons que indexa todo el terreno verde (2000m×2000m)
## en celdas de 32m × 32m y realiza streaming dinámico alrededor del jugador:
##   - Pasto 3D estilizado de 6 briznas curvas por mata (MSAA 4x sin alpha-cutout)
##   - Viento sincronizado con la textura Fortnite del suelo y empuje ligero al jugador
##   - Desvanecimiento suave por vértice (52m -> 72m) y culling a 78m
##   - Exclusión automática de Plaza Central, 15 hábitats y caminos dinámicos
## ============================================================================

const ANIMATED_GRASS_SHADER := preload("res://materiales/shaders/park_animated_grass.gdshader")

@export var chunk_size: float = 48.0
@export var grass_density_per_m2: float = 0.40
@export var max_world_radius: float = 995.0
@export var fade_start_distance: float = 18.0
@export var fade_end_distance: float = 28.0
@export var stream_radius: float = 32.0
@export var unload_radius: float = 44.0
@export var max_chunks_built_per_frame: int = 1
@export var near_ring_radius: float = 15.0
@export var min_normal_y: float = 0.65
@export var min_terrain_y: float = 34.5
@export var habitat_exclusion_margin: float = 0.90
@export var path_exclusion_margin: float = 0.85
@export var plaza_center_xz: Vector2 = Vector2(0.84, -0.51)
@export var plaza_half_extent: float = 20.5

# Índice espacial de todo el mapa: Vector2i(cx, cz) -> Array[Dictionary {p0, p1, p2, nrm, area}]
var _cell_tris: Dictionary = {}
var _active_chunks: Dictionary = {} # Vector2i -> MultiMeshInstance3D
var _cached_terrain_id: int = 0

var _scene_root: Node3D
var _cutouts: Array[Dictionary] = []

var _grass_mesh_near: ArrayMesh
var _grass_mesh_mid: ArrayMesh
var _grass_material: ShaderMaterial
var _chunk_sample_pts: Dictionary = {} # Vector2i -> PackedVector3Array
var _last_world_positions: PackedVector3Array = PackedVector3Array()
var _has_debug_focal: bool = false
var _debug_focal_pos: Vector3 = Vector3.ZERO
var _last_stream_pos: Vector3 = Vector3(1e9, 1e9, 1e9)
var _stream_cooldown: float = 0.0


func get_last_world_positions() -> PackedVector3Array:
	return _last_world_positions


func get_indexed_cell_count() -> int:
	return _cell_tris.size()


func get_active_chunk_count() -> int:
	return _active_chunks.size()


func get_total_grass_instances() -> int:
	var total := 0
	for mmi in _active_chunks.values():
		var inst := mmi as MultiMeshInstance3D
		if is_instance_valid(inst) and inst.multimesh:
			total += inst.multimesh.instance_count
	return total


func set_debug_focal_position(pos: Vector3) -> void:
	_has_debug_focal = true
	_debug_focal_pos = pos


func clear_debug_focal_position() -> void:
	_has_debug_focal = false


func apply_quality_tier(tier: int) -> void:
	if tier <= 0:
		visible = false
		set_process(false)
		return
	visible = true
	set_process(not Engine.is_editor_hint())
	if tier == 1:
		fade_start_distance = 18.0
		fade_end_distance = 28.0
		stream_radius = 32.0
		unload_radius = 44.0
	else:
		fade_start_distance = 24.0
		fade_end_distance = 36.0
		stream_radius = 42.0
		unload_radius = 56.0
	_sync_material_uniforms()
	for mmi_v in _active_chunks.values():
		var mmi := mmi_v as MultiMeshInstance3D
		if is_instance_valid(mmi):
			mmi.visibility_range_end = fade_end_distance + 4.0
	if is_inside_tree() and not _cell_tris.is_empty():
		_last_stream_pos = Vector3(1e9, 1e9, 1e9)
		_stream_step(_get_focal_world_pos(), 4)


func force_stream_around(focal_pos: Vector3) -> Dictionary:
	set_debug_focal_position(focal_pos)
	_last_stream_pos = Vector3(1e9, 1e9, 1e9)
	_stream_step(focal_pos, 999999)
	return {
		"chunks": get_active_chunk_count(),
		"instances": get_total_grass_instances(),
		"indexed_cells": _cell_tris.size(),
	}


func rebuild_grass(
	scene_root: Node3D,
	island_root: Node3D,
	cutouts: Array[Dictionary]
) -> Dictionary:
	var stats := {"chunks": 0, "instances": 0, "indexed_cells": 0}
	if not is_instance_valid(scene_root) or not is_instance_valid(island_root):
		return stats

	var terrain_mi := _find_terrain_mesh(island_root)
	if not is_instance_valid(terrain_mi) or not terrain_mi.mesh:
		return stats

	_scene_root = scene_root
	_cutouts = cutouts

	_ensure_assets()
	_sync_material_uniforms()
	_build_terrain_cell_index(terrain_mi)

	# Limpiar chunks activos previos antes de reconstruir alrededor del foco inicial
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	_active_chunks.clear()
	_chunk_sample_pts.clear()
	_last_world_positions.clear()

	var focal := _get_focal_world_pos()
	_last_stream_pos = focal
	_stream_step(focal, 999999)

	stats["chunks"] = get_active_chunk_count()
	stats["instances"] = get_total_grass_instances()
	stats["indexed_cells"] = _cell_tris.size()
	return stats


func _ready() -> void:
	set_process(not Engine.is_editor_hint())


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _cell_tris.is_empty():
		return
	_stream_cooldown -= delta
	var focal := _get_focal_world_pos()
	if _last_stream_pos.distance_squared_to(focal) < 0.12 and _stream_cooldown > 0.0:
		return
	_last_stream_pos = focal
	_stream_cooldown = 0.12
	if _grass_material:
		_grass_material.set_shader_parameter("player_world_pos", focal)
	_stream_step(focal, max_chunks_built_per_frame)


func _get_focal_world_pos() -> Vector3:
	if _has_debug_focal:
		return _debug_focal_pos
	if is_instance_valid(_scene_root):
		var pvr := _scene_root.get_node_or_null("PlayerVR") as Node3D
		if is_instance_valid(pvr):
			return pvr.global_position
	var vp := get_viewport()
	if vp:
		var cam := vp.get_camera_3d()
		if is_instance_valid(cam):
			return cam.global_position
	return Vector3(0.0, 38.2, 12.0)


func _stream_step(focal_pos: Vector3, build_budget: int) -> void:
	var focal_xz := Vector2(focal_pos.x, focal_pos.z)

	# 1. Descargar chunks que salieron del radio de descarga
	var to_unload: Array[Vector2i] = []
	for cell_v in _active_chunks.keys():
		var cell: Vector2i = cell_v
		var c_center := Vector2((float(cell.x) + 0.5) * chunk_size, (float(cell.y) + 0.5) * chunk_size)
		if c_center.distance_to(focal_xz) > unload_radius:
			to_unload.append(cell)

	for cell in to_unload:
		var mmi: MultiMeshInstance3D = _active_chunks[cell]
		_active_chunks.erase(cell)
		_chunk_sample_pts.erase(cell)
		if is_instance_valid(mmi):
			remove_child(mmi)
			mmi.queue_free()

	# 2. Detectar celdas faltantes dentro de stream_radius y ordenar por cercanía
	var min_cx := int(floor((focal_xz.x - stream_radius) / chunk_size))
	var max_cx := int(floor((focal_xz.x + stream_radius) / chunk_size))
	var min_cz := int(floor((focal_xz.y - stream_radius) / chunk_size))
	var max_cz := int(floor((focal_xz.y + stream_radius) / chunk_size))

	var candidates: Array[Dictionary] = []
	for cx in range(min_cx, max_cx + 1):
		for cz in range(min_cz, max_cz + 1):
			var cell := Vector2i(cx, cz)
			if _active_chunks.has(cell) or not _cell_tris.has(cell):
				continue
			var c_center := Vector2((float(cx) + 0.5) * chunk_size, (float(cz) + 0.5) * chunk_size)
			var dist_sq := c_center.distance_squared_to(focal_xz)
			if dist_sq <= (stream_radius + chunk_size * 0.72) * (stream_radius + chunk_size * 0.72):
				candidates.append({"cell": cell, "dist_sq": dist_sq})

	if candidates.is_empty():
		return

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)

	var built := 0
	for item in candidates:
		if built >= build_budget:
			break
		_build_chunk_for_cell(item["cell"] as Vector2i)
		built += 1

	_refresh_world_positions_snapshot()


func _build_chunk_for_cell(cell: Vector2i) -> void:
	var tris: Array = _cell_tris.get(cell, [])
	if tris.is_empty():
		_active_chunks[cell] = null
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = (cell.x * 73856093) ^ (cell.y * 19349663) ^ 20261209

	var xforms: Array[Transform3D] = []
	var customs: Array[Color] = []

	for tri in tris:
		var expected := float(tri["area"]) * grass_density_per_m2
		var count := int(floor(expected))
		if rng.randf() < (expected - float(count)):
			count += 1
		if count <= 0:
			continue

		var p0: Vector3 = tri["p0"]
		var p1: Vector3 = tri["p1"]
		var p2: Vector3 = tri["p2"]
		var nrm: Vector3 = tri["nrm"]

		for _k in range(count):
			var r1 := sqrt(rng.randf())
			var r2 := rng.randf()
			var pos := p0 * (1.0 - r1) + p1 * (r1 * (1.0 - r2)) + p2 * (r1 * r2)
			var xz := Vector2(pos.x, pos.z)

			if absf(xz.x - plaza_center_xz.x) <= plaza_half_extent and absf(xz.y - plaza_center_xz.y) <= plaza_half_extent:
				continue
			if _inside_any_cutout(xz, pos.y, _cutouts, habitat_exclusion_margin):
				continue

			var sc_xy := rng.randf_range(0.78, 1.24)
			var sc_y := rng.randf_range(0.72, 1.32)
			var rot := rng.randf_range(0.0, TAU)
			xforms.append(_build_grass_transform(pos, nrm, Vector3(sc_xy, sc_y, sc_xy), rot))
			customs.append(Color(rng.randf(), rng.randf(), rng.randf(), 1.0))

	if xforms.is_empty():
		_active_chunks[cell] = null
		return

	var chunk_center := Vector3.ZERO
	for xf in xforms:
		chunk_center += xf.origin
	chunk_center /= float(xforms.size())

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "PGrass_%d_%d" % [cell.x, cell.y]
	mmi.position = chunk_center
	mmi.material_override = _grass_material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = fade_end_distance + 4.0
	mmi.visibility_range_end_margin = 4.0

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var cell_center_xz := Vector2((float(cell.x) + 0.5) * chunk_size, (float(cell.y) + 0.5) * chunk_size)
	var focal_xz := Vector2(_last_stream_pos.x, _last_stream_pos.z)
	var use_near := cell_center_xz.distance_to(focal_xz) <= (near_ring_radius + chunk_size * 0.6)
	mm.mesh = _grass_mesh_near if use_near else _grass_mesh_mid
	mm.instance_count = xforms.size()

	var local_min := Vector3(1e9, 1e9, 1e9)
	var local_max := Vector3(-1e9, -1e9, -1e9)
	for i in range(xforms.size()):
		var local_xf := xforms[i]
		local_xf.origin -= chunk_center
		local_min = local_min.min(local_xf.origin)
		local_max = local_max.max(local_xf.origin)
		mm.set_instance_transform(i, local_xf)
		mm.set_instance_custom_data(i, customs[i])

	mmi.multimesh = mm
	mmi.custom_aabb = AABB(local_min - Vector3(0.8, 0.3, 0.8), (local_max - local_min) + Vector3(1.6, 1.8, 1.6))

	var sample_step := maxi(1, xforms.size() / 32)
	var sample_arr := PackedVector3Array()
	for si in range(0, xforms.size(), sample_step):
		sample_arr.append(xforms[si].origin)
	_chunk_sample_pts[cell] = sample_arr

	add_child(mmi)
	_active_chunks[cell] = mmi


func _refresh_world_positions_snapshot() -> void:
	var pts := PackedVector3Array()
	for arr_v in _chunk_sample_pts.values():
		pts.append_array(arr_v as PackedVector3Array)
	_last_world_positions = pts


func _ensure_assets() -> void:
	if _grass_mesh_near == null:
		_grass_mesh_near = _build_grass_near_mesh()
	if _grass_mesh_mid == null:
		_grass_mesh_mid = _build_grass_mid_mesh()
	if _grass_material == null:
		_grass_material = ShaderMaterial.new()
		_grass_material.shader = ANIMATED_GRASS_SHADER


func _sync_material_uniforms() -> void:
	if _grass_material == null:
		return
	_grass_material.set_shader_parameter("fade_start_dist", fade_start_distance)
	_grass_material.set_shader_parameter("fade_end_dist", fade_end_distance)


func _build_grass_near_mesh() -> ArrayMesh:
	# Mata estilizada ligera: 3 briznas curvas x 2 segmentos (6 triángulos en vez de 30)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rng := RandomNumberGenerator.new()
	rng.seed = 909101
	var blade_count := 3
	for b in range(blade_count):
		var base_ang := (float(b) / float(blade_count)) * TAU + rng.randf_range(-0.32, 0.32)
		var radial_r := rng.randf_range(0.06, 0.24)
		var root := Vector3(cos(base_ang) * radial_r, 0.0, sin(base_ang) * radial_r)

		var yaw := base_ang + rng.randf_range(-0.45, 0.45)
		var out_dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var side_dir := Vector3(-sin(yaw), 0.0, cos(yaw))

		var h := rng.randf_range(0.44, 0.66)
		var w := rng.randf_range(0.11, 0.15)
		var lean := rng.randf_range(0.12, 0.24)

		var p0_l := root - side_dir * (w * 0.5)
		var p0_r := root + side_dir * (w * 0.5)
		var p1_c := root + Vector3(0.0, h * 0.52, 0.0) + out_dir * (lean * 0.38)
		var p1_l := p1_c - side_dir * (w * 0.30)
		var p1_r := p1_c + side_dir * (w * 0.30)
		var tip := root + Vector3(0.0, h, 0.0) + out_dir * lean
		var n_up := (out_dir * 0.25 + Vector3.UP * 0.75).normalized()

		# Quad base + triángulo punta (3 tris por brizna -> 9 tris / 6 tris? Wait: quad = 2 tris + tip = 1 tri -> 3 tris * 3 = 9 tris; aún 3.3x más ligero!)
		_emit_vert(st, p0_l, n_up, Vector2(0.0, 0.0))
		_emit_vert(st, p0_r, n_up, Vector2(1.0, 0.0))
		_emit_vert(st, p1_r, n_up, Vector2(1.0, 0.52))
		_emit_vert(st, p0_l, n_up, Vector2(0.0, 0.0))
		_emit_vert(st, p1_r, n_up, Vector2(1.0, 0.52))
		_emit_vert(st, p1_l, n_up, Vector2(0.0, 0.52))

		_emit_vert(st, p1_l, n_up, Vector2(0.0, 0.52))
		_emit_vert(st, p1_r, n_up, Vector2(1.0, 0.52))
		_emit_vert(st, tip, n_up, Vector2(0.5, 1.0))

	return st.commit()


func _build_grass_mid_mesh() -> ArrayMesh:
	# Anillo medio ultra-ligero: 2 planos cruzados ahusados (4 triángulos)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.54
	var hw := 0.22
	var n_up := Vector3.UP
	for ang in [0.25, 1.82]:
		var s := Vector3(cos(ang), 0.0, sin(ang))
		var p0_l := -s * hw
		var p0_r := s * hw
		var p1_l := Vector3(-s.x * hw * 0.45, h, -s.z * hw * 0.45)
		var p1_r := Vector3(s.x * hw * 0.45, h, s.z * hw * 0.45)
		_emit_vert(st, p0_l, n_up, Vector2(0.0, 0.0))
		_emit_vert(st, p0_r, n_up, Vector2(1.0, 0.0))
		_emit_vert(st, p1_r, n_up, Vector2(1.0, 1.0))
		_emit_vert(st, p0_l, n_up, Vector2(0.0, 0.0))
		_emit_vert(st, p1_r, n_up, Vector2(1.0, 1.0))
		_emit_vert(st, p1_l, n_up, Vector2(0.0, 1.0))
	return st.commit()


func _emit_vert(st: SurfaceTool, pos: Vector3, nrm: Vector3, uv: Vector2) -> void:
	st.set_normal(nrm)
	st.set_uv(uv)
	st.add_vertex(pos)


func _find_terrain_mesh(island_root: Node3D) -> MeshInstance3D:
	for candidate_name in ["Terrain", "Terrain-col"]:
		var direct := island_root.get_node_or_null(candidate_name)
		if direct is MeshInstance3D:
			return direct as MeshInstance3D
	for n in island_root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var ln := mi.name.to_lower()
		if ln == "terrain" or ln == "terrain-col":
			return mi
	return null


func _build_terrain_cell_index(terrain_mi: MeshInstance3D) -> void:
	var id := terrain_mi.get_instance_id()
	if _cached_terrain_id == id and not _cell_tris.is_empty():
		return
	_cached_terrain_id = id
	_cell_tris.clear()

	var mesh := terrain_mi.mesh
	var xf := terrain_mi.global_transform

	for s in range(mesh.get_surface_count()):
		var mat := mesh.surface_get_material(s)
		if mat == null:
			mat = terrain_mi.get_active_material(s)
		var mat_name := mat.resource_name.to_lower() if mat else ""
		if mat_name == "" and s > 2:
			continue
		if mat_name != "" and "grass" not in mat_name:
			continue

		var arrays := mesh.surface_get_arrays(s)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()

		@warning_ignore("integer_division")
		var tri_count := (indices.size() / 3) if not indices.is_empty() else (verts.size() / 3)
		for t in range(tri_count):
			var i0 := indices[t * 3] if not indices.is_empty() else (t * 3)
			var i1 := indices[t * 3 + 1] if not indices.is_empty() else (t * 3 + 1)
			var i2 := indices[t * 3 + 2] if not indices.is_empty() else (t * 3 + 2)

			var p0 := xf * verts[i0]
			var p1 := xf * verts[i1]
			var p2 := xf * verts[i2]

			var min_y := minf(p0.y, minf(p1.y, p2.y))
			if min_y < min_terrain_y:
				continue

			var cx_w := (p0.x + p1.x + p2.x) / 3.0
			var cz_w := (p0.z + p1.z + p2.z) / 3.0
			if maxf(absf(cx_w), absf(cz_w)) > max_world_radius:
				continue

			var cross := (p1 - p0).cross(p2 - p0)
			var area2 := cross.length()
			if area2 < 0.02:
				continue
			var nrm := cross / area2
			if nrm.y < 0.0:
				nrm = -nrm
			if nrm.y < min_normal_y:
				continue

			_bucket_subdivided_tri(p0, p1, p2, nrm, 0)


func _bucket_subdivided_tri(p0: Vector3, p1: Vector3, p2: Vector3, nrm: Vector3, depth: int) -> void:
	if depth < 3:
		var max_edge := maxf(p0.distance_to(p1), maxf(p1.distance_to(p2), p2.distance_to(p0)))
		if max_edge > 16.0:
			var m01 := (p0 + p1) * 0.5
			var m12 := (p1 + p2) * 0.5
			var m20 := (p2 + p0) * 0.5
			_bucket_subdivided_tri(p0, m01, m20, nrm, depth + 1)
			_bucket_subdivided_tri(m01, p1, m12, nrm, depth + 1)
			_bucket_subdivided_tri(m20, m12, p2, nrm, depth + 1)
			_bucket_subdivided_tri(m01, m12, m20, nrm, depth + 1)
			return

	var cx_w := (p0.x + p1.x + p2.x) / 3.0
	var cz_w := (p0.z + p1.z + p2.z) / 3.0
	if maxf(absf(cx_w), absf(cz_w)) > max_world_radius:
		return

	var area := (p1 - p0).cross(p2 - p0).length() * 0.5
	if area < 0.01:
		return

	var cell := Vector2i(int(floor(cx_w / chunk_size)), int(floor(cz_w / chunk_size)))
	if not _cell_tris.has(cell):
		_cell_tris[cell] = []
	(_cell_tris[cell] as Array).append({
		"p0": p0,
		"p1": p1,
		"p2": p2,
		"nrm": nrm,
		"area": area,
	})


func _build_grass_transform(pos: Vector3, normal: Vector3, sc: Vector3, rot: float) -> Transform3D:
	var t := Transform3D()
	if absf(normal.z) >= 0.999:
		t.basis.x = Vector3(1.0, 0.0, 0.0)
		t.basis.y = Vector3(0.0, 0.0, normal.z)
		t.basis.z = Vector3(0.0, normal.z, 0.0)
	else:
		t.basis.y = normal
		t.basis.x = normal.cross(Vector3.BACK)
		t.basis.z = t.basis.x.cross(normal)
	t.basis = t.basis.orthonormalized()
	t = t.rotated_local(Vector3.UP, rot)
	t = t.scaled_local(sc)
	t.origin = pos
	return t


func _inside_any_cutout(pt_xz: Vector2, pt_y: float, cutouts: Array[Dictionary], margin: float) -> bool:
	for c in cutouts:
		if pt_y < c["min_y"] or pt_y > c["max_y"]:
			continue
		var d := pt_xz - (c["center_xz"] as Vector2)
		var lx := d.dot(c["axis_x"] as Vector2)
		var lz := d.dot(c["axis_z"] as Vector2)
		if absf(lx) <= (c["raw_half_x"] + margin) and absf(lz) <= (c["raw_half_z"] + margin):
			return true
	return false
