@tool
extends RefCounted

## Utilidad compartida para hundir los recintos marinos (Mosasaurus, Elasmosaurus, Liopleurodon)
## a ras del suelo: oculta estructuras exteriores/enterradas, recorta las barandillas exteriores
## dejando solo el barandal interior del borde del estanque, sella el ventanal enterrado y genera
## colisiones limpias únicamente sobre las superficies visibles del vaso.

const HIDDEN_PREFIXES := [
	"Catwalk_Stairs",
	"Stair_Ramp",
	"Entrance_Grating",
	"Exterior_Buttresses",
	"Foundation_Plinth",
]

const SOLID_PREFIXES := [
	"Pit_Floor",
	"Main_Perimeter_Walls",
	"Quarry_Rock",
	"Boulder",
	"Observation_Glass",
	"Catwalk",
	"Interior_Access_Tower",
	"Containment_Blast_Gate",
	"Feeding_Jib_Crane",
	"Window_Steel_Mullions",
	"Tower_Railings",
]


static func prepare_sunken_enclosure(enclosure: Node, inner_railing_limit: float) -> void:
	if not is_instance_valid(enclosure):
		return

	var meshes: Array[MeshInstance3D] = []
	_gather_meshes(enclosure, meshes)

	for m in meshes:
		var mname := m.name
		if _matches_prefix(mname, HIDDEN_PREFIXES):
			m.visible = false
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.set_meta("_sunken_hidden", true)
			continue

		if "Catwalk_Railings" in mname and not m.has_meta("_railings_trimmed"):
			_trim_catwalk_railings(m, inner_railing_limit)
			m.set_meta("_railings_trimmed", true)
			continue

		if "Observation_Glass" in mname:
			var basin_mat := StandardMaterial3D.new()
			basin_mat.albedo_color = Color(0.36, 0.40, 0.44, 1.0)
			basin_mat.roughness = 0.88
			basin_mat.metallic = 0.05
			basin_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			basin_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
			basin_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.material_override = basin_mat


static func setup_sunken_collisions(enclosure: Node) -> void:
	if not is_instance_valid(enclosure):
		return

	var mat_fisico := PhysicsMaterial.new()
	mat_fisico.friction = 1.0
	mat_fisico.rough = true
	mat_fisico.bounce = 0.0

	var meshes: Array[MeshInstance3D] = []
	_gather_meshes(enclosure, meshes)

	for m in meshes:
		if not m.visible or bool(m.get_meta("_sunken_hidden", false)):
			continue
		if not _matches_prefix(m.name, SOLID_PREFIXES):
			continue
		if not _has_static_body(m):
			m.create_trimesh_collision()
		for child in m.get_children():
			if child is StaticBody3D:
				(child as StaticBody3D).physics_material_override = mat_fisico


static func _trim_catwalk_railings(mi: MeshInstance3D, inner_limit: float) -> void:
	var src_mesh := mi.mesh
	if src_mesh == null:
		return

	var new_mesh := ArrayMesh.new()
	var kept_any := false

	for s in range(src_mesh.get_surface_count()):
		var arrays := src_mesh.surface_get_arrays(s)
		if arrays.is_empty():
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array else PackedVector3Array()
		if verts.is_empty():
			continue

		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array else PackedVector3Array()
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays.size() > Mesh.ARRAY_TEX_UV and arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array else PackedVector2Array()
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array else PackedInt32Array()

		var has_normals := normals.size() == verts.size()
		var has_uvs := uvs.size() == verts.size()

		var out_verts := PackedVector3Array()
		var out_normals := PackedVector3Array()
		var out_uvs := PackedVector2Array()
		var out_indices := PackedInt32Array()
		var index_remap := {}

		@warning_ignore("integer_division")
		var tri_count := (indices.size() / 3) if not indices.is_empty() else (verts.size() / 3)
		for t in range(tri_count):
			var i0 := indices[t * 3] if not indices.is_empty() else (t * 3)
			var i1 := indices[t * 3 + 1] if not indices.is_empty() else (t * 3 + 1)
			var i2 := indices[t * 3 + 2] if not indices.is_empty() else (t * 3 + 2)

			var v0 := verts[i0]
			var v1 := verts[i1]
			var v2 := verts[i2]

			if maxf(absf(v0.x), absf(v0.z)) > inner_limit:
				continue
			if maxf(absf(v1.x), absf(v1.z)) > inner_limit:
				continue
			if maxf(absf(v2.x), absf(v2.z)) > inner_limit:
				continue

			for idx in [i0, i1, i2]:
				if not index_remap.has(idx):
					var new_idx := out_verts.size()
					index_remap[idx] = new_idx
					out_verts.append(verts[idx])
					if has_normals:
						out_normals.append(normals[idx])
					if has_uvs:
						out_uvs.append(uvs[idx])
				out_indices.append(int(index_remap[idx]))

		if out_indices.is_empty():
			continue

		var out_arrays := []
		out_arrays.resize(Mesh.ARRAY_MAX)
		out_arrays[Mesh.ARRAY_VERTEX] = out_verts
		if has_normals:
			out_arrays[Mesh.ARRAY_NORMAL] = out_normals
		if has_uvs:
			out_arrays[Mesh.ARRAY_TEX_UV] = out_uvs
		out_arrays[Mesh.ARRAY_INDEX] = out_indices

		var surf_idx := new_mesh.get_surface_count()
		new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)
		var mat := mi.get_active_material(s)
		if mat == null:
			mat = src_mesh.surface_get_material(s)
		if mat != null:
			new_mesh.surface_set_material(surf_idx, mat)
		kept_any = true

	if kept_any:
		mi.mesh = new_mesh


static func _matches_prefix(node_name: String, prefixes: Array) -> bool:
	for prefix in prefixes:
		if node_name.begins_with(prefix):
			return true
	return false


static func _has_static_body(node: Node) -> bool:
	for child in node.get_children():
		if child is StaticBody3D:
			return true
	return false


static func _gather_meshes(node: Node, result: Array[MeshInstance3D]) -> void:
	if not is_instance_valid(node):
		return
	if node is MeshInstance3D:
		result.append(node as MeshInstance3D)
	for child in node.get_children():
		_gather_meshes(child, result)
