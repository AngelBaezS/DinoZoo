class_name TreeCollisionManager
extends Node3D

## ============================================================================
## TREE COLLISION MANAGER — Colisiones de Tronco por Proximidad (Jolt Physics)
## ============================================================================
## Agrega colisiones físicas sólidas a todos los árboles del mapa (~1,323 en
## Escenario2km + árboles embebidos de hábitats) y gestiona los colisionadores
## de árboles prop existentes, activando únicamente los cercanos al jugador
## mediante una cuadrícula espacial XZ y un pool reciclable de StaticBody3D.
## ============================================================================

@export_group("Activación por Proximidad")
@export var activation_radius: float = 22.0
@export var deactivation_radius: float = 27.0
@export var habitat_prop_activation_radius: float = 48.0
@export var cell_size: float = 24.0
@export var update_interval: float = 0.08
@export var move_refresh_threshold: float = 2.2

## Perfiles reales de tronco medidos desde escenario_2km.glb (metros sin escalar)
const ISLAND_TRUNK_PROFILES := {
	"decid": Vector2(0.56, 6.8),
	"pine": Vector2(0.50, 6.2),
	"palm": Vector2(0.40, 10.5),
	"gianttreefern": Vector2(0.52, 7.6),
	"giantaraucaria": Vector2(1.95, 18.0),
	"giantcanopy": Vector2(2.85, 18.0),
	"giantginkgo": Vector2(2.85, 18.0),
	"giantsequoia": Vector2(3.00, 20.0),
	"araucaria": Vector2(0.85, 12.0),
	"sequoia": Vector2(1.10, 14.0),
	"ginkgo": Vector2(0.95, 12.0),
	"dicksonia": Vector2(0.48, 6.5),
}

const HABITAT_PROP_KEYWORDS := ["arbol", "pino", "palmera", "helecho"]

var _records: Array[Dictionary] = [] # { "id": int, "pos": Vector3, "radius": float, "height": float, "kind": String }
var _grid: Dictionary = {} # Vector2i -> Array[int]
var _prop_tree_colliders: Array[Dictionary] = [] # { "shape": CollisionShape3D, "pos": Vector3, "active": bool }

var _active_slots: Dictionary = {} # tree_id -> StaticBody3D
var _free_pool: Array[StaticBody3D] = []
var _shared_phys_mat: PhysicsMaterial = null
var _scene_root: Node3D = null

var _timer: float = 0.0
var _last_focal_pos: Vector3 = Vector3(1e9, 1e9, 1e9)
var _indexed: bool = false


func _ready() -> void:
	add_to_group("tree_collision_manager")
	_shared_phys_mat = PhysicsMaterial.new()
	_shared_phys_mat.friction = 1.0
	_shared_phys_mat.bounce = 0.0


func build_index(scene_root: Node3D) -> Dictionary:
	_scene_root = scene_root
	_clear_all_active_slots()
	_records.clear()
	_grid.clear()
	_prop_tree_colliders.clear()

	if not is_instance_valid(scene_root):
		return {"indexed": 0, "prop_trees": 0}

	var seen_island_trees: Dictionary = {}
	var island := scene_root.get_node_or_null("Escenario2km") as Node3D
	if island:
		for child in island.get_children():
			var mi := child as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			var ln := mi.name.to_lower()
			if ln.begins_with("lod_") or bool(mi.get_meta("_is_lod_template", false)):
				continue
			if bool(mi.get_meta("_carved_by_habitat", false)):
				continue
			if not mi.visible and not bool(mi.get_meta("_batched_island_mm", false)):
				continue

			var prefix := ln.get_slice("_", 0)
			if not ISLAND_TRUNK_PROFILES.has(prefix):
				continue

			var profile: Vector2 = ISLAND_TRUNK_PROFILES[prefix]
			var scl := mi.global_basis.get_scale()
			var xz_scale := maxf(0.25, (absf(scl.x) + absf(scl.z)) * 0.5)
			var y_scale := maxf(0.25, absf(scl.y))
			var rad := clampf(profile.x * xz_scale, 0.28, 6.0)
			var h := clampf(profile.y * y_scale + 0.6, 3.0, 24.0)
			var base_pos := mi.global_position - Vector3(0.0, 0.5, 0.0)
			_add_tree_record(base_pos, rad, h, prefix)
			seen_island_trees[mi.get_instance_id()] = true

	# Escanear árboles dentro de hábitats (embebidos sin StaticBody3D + props existentes con StaticBody3D)
	for child in scene_root.get_children():
		if not (child is Node3D):
			continue
		var cname := child.name.to_lower()
		if not (cname.begins_with("habitat") or "habitat" in cname):
			continue

		for body_n in child.find_children("*", "StaticBody3D", true, false):
			var body := body_n as StaticBody3D
			var bn := body.name.to_lower()
			var pn := body.get_parent().name.to_lower() if body.get_parent() else ""
			var is_tree_prop := false
			for kw in HABITAT_PROP_KEYWORDS:
				if kw in bn or kw in pn:
					is_tree_prop = true
					break
			if not is_tree_prop:
				continue
			for cs_n in body.find_children("*", "CollisionShape3D", true, false):
				var cs := cs_n as CollisionShape3D
				if cs:
					_prop_tree_colliders.append({
						"shape": cs,
						"pos": body.global_position,
						"active": not cs.disabled,
					})

		var enc := child.get_node_or_null("Enclosure")
		if enc:
			for mi_n in enc.find_children("*", "MeshInstance3D", true, false):
				var mi := mi_n as MeshInstance3D
				if mi == null or mi.mesh == null or seen_island_trees.has(mi.get_instance_id()):
					continue
				if not mi.visible and not _has_hidden_merged_parent(mi):
					continue
				var ln := mi.name.to_lower()
				if "leaf" in ln or "canopy" in ln or "lod_" in ln or "col" in ln:
					continue
				if not (ln.begins_with("pine_") or ln.begins_with("palm_")):
					continue
				# Verificar que no tenga ya un StaticBody3D hijo/padre directo
				if mi.get_node_or_null("StaticBody3D") != null or (mi.get_parent() is StaticBody3D):
					continue

				var aabb := mi.get_aabb()
				var world_aabb := mi.global_transform * aabb
				var center_w := mi.global_transform * aabb.get_center()
				var base_y := world_aabb.position.y - 0.5
				var rad := 0.45 if ln.begins_with("palm_") else 0.55
				var h := clampf(world_aabb.size.y * 0.65 + 0.5, 4.5, 10.0)
				var kind := "hab_palm" if ln.begins_with("palm_") else "hab_pine"
				_add_tree_record(Vector3(center_w.x, base_y, center_w.z), rad, h, kind)

	_indexed = true
	_last_focal_pos = Vector3(1e9, 1e9, 1e9)
	refresh_for_position(_get_focal_world_pos())

	return {
		"indexed": _records.size(),
		"prop_trees": _prop_tree_colliders.size(),
		"active": _active_slots.size(),
	}


func _has_hidden_merged_parent(mi: MeshInstance3D) -> bool:
	var hab := mi.get_parent()
	while hab:
		if hab.get_node_or_null("MergedStaticBatches") != null:
			return true
		hab = hab.get_parent()
	return false


func _add_tree_record(pos: Vector3, radius: float, height: float, kind: String) -> void:
	var idx := _records.size()
	_records.append({
		"id": idx,
		"pos": pos,
		"radius": radius,
		"height": height,
		"kind": kind,
	})
	var cell := Vector2i(int(floor(pos.x / cell_size)), int(floor(pos.z / cell_size)))
	if not _grid.has(cell):
		_grid[cell] = []
	(_grid[cell] as Array).append(idx)


func _physics_process(delta: float) -> void:
	if not _indexed or Engine.is_editor_hint():
		return
	_timer -= delta
	var focal := _get_focal_world_pos()
	var moved_far := _last_focal_pos.distance_squared_to(focal) >= (move_refresh_threshold * move_refresh_threshold)
	if not moved_far and _timer > 0.0:
		return
	_timer = update_interval
	refresh_for_position(focal)


func _get_focal_world_pos() -> Vector3:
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


func refresh_for_position(focal_pos: Vector3) -> void:
	_last_focal_pos = focal_pos
	var fx := focal_pos.x
	var fz := focal_pos.z

	# 1. Liberar colisionadores que salieron del radio de desactivación (con histéresis + radio del tronco)
	var to_release: Array[int] = []
	for tid_v in _active_slots.keys():
		var tid: int = int(tid_v)
		var rec: Dictionary = _records[tid]
		var p: Vector3 = rec["pos"]
		var off := deactivation_radius + float(rec["radius"])
		var dx := p.x - fx
		var dz := p.z - fz
		if (dx * dx + dz * dz) > (off * off):
			to_release.append(tid)

	for tid in to_release:
		var body: StaticBody3D = _active_slots[tid]
		_active_slots.erase(tid)
		_release_body_to_pool(body)

	# 2. Activar árboles dentro de activation_radius en celdas cercanas
	var search_pad := activation_radius + 6.0
	var min_cx := int(floor((fx - search_pad) / cell_size))
	var max_cx := int(floor((fx + search_pad) / cell_size))
	var min_cz := int(floor((fz - search_pad) / cell_size))
	var max_cz := int(floor((fz + search_pad) / cell_size))

	for cx in range(min_cx, max_cx + 1):
		for cz in range(min_cz, max_cz + 1):
			var cell := Vector2i(cx, cz)
			if not _grid.has(cell):
				continue
			var ids: Array = _grid[cell]
			for id_v in ids:
				var tid: int = int(id_v)
				if _active_slots.has(tid):
					continue
				var rec: Dictionary = _records[tid]
				var p: Vector3 = rec["pos"]
				var on_lim := activation_radius + float(rec["radius"])
				var dx := p.x - fx
				var dz := p.z - fz
				if (dx * dx + dz * dz) <= (on_lim * on_lim):
					_activate_tree(tid, rec)

	# 3. Encender / apagar colisionadores existentes de árboles prop en hábitats
	var prop_on_sq := habitat_prop_activation_radius * habitat_prop_activation_radius
	var prop_off_sq := (habitat_prop_activation_radius + 8.0) * (habitat_prop_activation_radius + 8.0)
	for entry in _prop_tree_colliders:
		var cs: CollisionShape3D = entry["shape"]
		if not is_instance_valid(cs):
			continue
		var p: Vector3 = entry["pos"]
		var dx := p.x - fx
		var dz := p.z - fz
		var d2 := dx * dx + dz * dz
		var cur_active: bool = bool(entry["active"])
		if not cur_active and d2 <= prop_on_sq:
			cs.disabled = false
			entry["active"] = true
		elif cur_active and d2 > prop_off_sq:
			cs.disabled = true
			entry["active"] = false


func _activate_tree(tid: int, rec: Dictionary) -> void:
	var body := _acquire_body_from_pool()
	var cs := body.get_child(0) as CollisionShape3D
	var cyl := cs.shape as CylinderShape3D
	var rad: float = float(rec["radius"])
	var h: float = float(rec["height"])
	cyl.radius = rad
	cyl.height = h
	var base_pos: Vector3 = rec["pos"]
	body.global_position = base_pos + Vector3(0.0, h * 0.5, 0.0)
	body.collision_layer = 1
	body.collision_mask = 3
	cs.disabled = false
	_active_slots[tid] = body


func _acquire_body_from_pool() -> StaticBody3D:
	while not _free_pool.is_empty():
		var b := _free_pool.pop_back() as StaticBody3D
		if is_instance_valid(b):
			return b

	var body := StaticBody3D.new()
	body.name = "TreeCol_%d" % (_active_slots.size() + _free_pool.size())
	body.collision_layer = 1
	body.collision_mask = 3
	body.physics_material_override = _shared_phys_mat

	var cs := CollisionShape3D.new()
	cs.name = "TrunkShape"
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.5
	cyl.height = 6.0
	cs.shape = cyl
	body.add_child(cs)
	add_child(body)
	return body


func _release_body_to_pool(body: StaticBody3D) -> void:
	if not is_instance_valid(body):
		return
	body.collision_layer = 0
	var cs := body.get_child(0) as CollisionShape3D
	if cs:
		cs.disabled = true
	_free_pool.append(body)


func _clear_all_active_slots() -> void:
	for b_v in _active_slots.values():
		_release_body_to_pool(b_v as StaticBody3D)
	_active_slots.clear()


func get_indexed_tree_count() -> int:
	return _records.size()


func get_active_collider_count() -> int:
	return _active_slots.size()


func get_pool_size() -> int:
	return _active_slots.size() + _free_pool.size()


func get_managed_prop_tree_count() -> int:
	return _prop_tree_colliders.size()


func get_active_prop_tree_count() -> int:
	var n := 0
	for entry in _prop_tree_colliders:
		if bool(entry["active"]) and is_instance_valid(entry["shape"]):
			n += 1
	return n


func is_tree_active(tree_id: int) -> bool:
	return _active_slots.has(tree_id)


func find_first_tree_by_prefix(prefix_lower: String) -> Dictionary:
	for rec in _records:
		if str(rec["kind"]) == prefix_lower:
			return rec
	return {}
