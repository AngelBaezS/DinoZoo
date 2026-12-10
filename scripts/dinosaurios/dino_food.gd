class_name DinoFood
extends RigidBody3D

## ============================================================================
## DINO FOOD — Alimento lanzable con diferenciación de dieta (Carne / Pasto)
## ============================================================================
## - food_type == "meat"  -> Atrae exclusivamente a carnívoros / piscívoros.
## - food_type == "grass" -> Atrae exclusivamente a herbívoros.
## - Detecta con precisión si cayó dentro de un estanque acuático específico
##   (comprobando el AABB horizontal de cada WaterManager) para flotar/salpicar
##   solo en agua y reposar en suelo firme en recintos terrestres.
## ============================================================================

const DIET_MEAT: String = "meat"
const DIET_GRASS: String = "grass"

@export_enum("meat", "grass") var food_type: String = "meat"
@export var sink_speed: float = 0.6
@export var water_drag: float = 3.6
@export var float_depth_target: float = -0.75
@export var lifetime: float = 60.0

var _water_manager: WaterManager = null
var _entered_water: bool = false
var _is_being_eaten: bool = false
var _life_timer: float = 0.0
var _scale_tween: Tween = null
var _base_scale: Vector3 = Vector3.ONE
var _saved_collision_layer: int = 4
var _saved_collision_mask: int = 1
var _last_impact_sfx_time: float = -1.0
var _prev_speed: float = 0.0

var is_held: bool = false
var is_hovering_hand: bool = false
var is_in_container: bool = false
var held_by: Node = null
var container_ref: Node = null
var container_slot: int = -1

func _ready() -> void:
	add_to_group("dino_food")
	add_to_group("dino_food_" + food_type)
	_base_scale = scale
	_saved_collision_layer = collision_layer
	_saved_collision_mask = collision_mask
	contact_monitor = true
	max_contacts_reported = 2
	if not body_entered.is_connected(_on_food_body_entered):
		body_entered.connect(_on_food_body_entered)

	# Fricción alta y poco rebote para que la comida quede donde el jugador la lanza
	if physics_material_override == null:
		var pm := PhysicsMaterial.new()
		pm.friction = 0.92
		pm.bounce = 0.14
		physics_material_override = pm

	# Ligero efecto de aparición elástico al lanzarla
	if not is_held and not is_hovering_hand and not is_in_container:
		scale = _base_scale * 0.35
		_scale_tween = create_tween()
		_scale_tween.tween_property(self, "scale", _base_scale, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _physics_process(delta: float) -> void:
	if _is_being_eaten or is_held or is_hovering_hand or is_in_container:
		return

	_prev_speed = linear_velocity.length()

	_life_timer += delta
	if _life_timer >= lifetime:
		fade_out_and_free()
		return

	var wm := _find_containing_water_manager()
	if wm != null:
		_water_manager = wm
		var water_y: float = wm.get_water_height_at(Vector2(global_position.x, global_position.z))
		if global_position.y <= water_y:
			if not _entered_water:
				_entered_water = true
				wm.register_splash(global_position, 1.25)
				linear_velocity *= 0.30
				angular_velocity *= 0.40

			# Física acuática: flotabilidad suave y fricción del agua
			gravity_scale = 0.05
			linear_damp = water_drag
			angular_damp = 2.5

			var target_y: float = water_y + float_depth_target
			if global_position.y < target_y:
				apply_central_force(Vector3.UP * 5.0)
			else:
				apply_central_force(Vector3.DOWN * 2.2)
			return

	# En tierra / aire libre: gravedad normal y reposo limpio al caer
	_entered_water = false
	gravity_scale = 1.0
	linear_damp = 0.25
	angular_damp = 1.4

func _find_containing_water_manager() -> WaterManager:
	var managers := get_tree().get_nodes_in_group("water_manager")
	for node in managers:
		if not is_instance_valid(node) or not (node is WaterManager):
			continue
		var wm := node as WaterManager
		if not wm.is_visible_in_tree():
			continue
		var local_p: Vector3 = wm.global_transform.affine_inverse() * global_position
		var aabb: AABB = wm.get_aabb()
		if aabb.size.x <= 0.01 or aabb.size.z <= 0.01:
			continue
		if local_p.x >= aabb.position.x and local_p.x <= aabb.position.x + aabb.size.x \
				and local_p.z >= aabb.position.z and local_p.z <= aabb.position.z + aabb.size.z:
			# Comprobar también que esté por debajo o cerca de la superficie de esa piscina (no en otro piso)
			if global_position.y <= wm.global_position.y + 1.5 and global_position.y >= wm.global_position.y - 24.0:
				return wm
	return null

func is_edible_for_diet(diet: String) -> bool:
	if _is_being_eaten or is_held or is_hovering_hand or is_in_container:
		return false
	return food_type == diet

func is_grabbable_by_hand() -> bool:
	return not _is_being_eaten and not is_held and not is_hovering_hand

func place_in_container(container: Node, slot_index: int, display_scale: float = 1.0) -> void:
	if _scale_tween and _scale_tween.is_valid():
		_scale_tween.kill()
		_scale_tween = null
	is_in_container = true
	is_held = false
	is_hovering_hand = false
	held_by = null
	container_ref = container
	container_slot = slot_index
	_life_timer = 0.0
	_entered_water = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	sleeping = true
	collision_layer = 0
	collision_mask = 0
	_set_collision_shapes_disabled(true)
	_set_visual_shadows(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 90.0)
	var base := _base_scale if _base_scale.length_squared() > 0.001 else Vector3.ONE
	scale = base * display_scale

func take_from_container(new_parent: Node = null) -> void:
	if not is_in_container:
		return
	var old_container := container_ref
	var old_slot := container_slot
	is_in_container = false
	container_ref = null
	container_slot = -1
	_life_timer = 0.0
	_set_visual_shadows(GeometryInstance3D.SHADOW_CASTING_SETTING_ON, 0.0)
	if new_parent != null and is_instance_valid(new_parent) and get_parent() != new_parent:
		reparent(new_parent, true)
	if is_instance_valid(old_container) and old_container.has_method("notify_food_taken"):
		old_container.notify_food_taken(old_slot)

func _set_visual_shadows(shadow_setting: GeometryInstance3D.ShadowCastingSetting, range_end: float) -> void:
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi:
			mi.cast_shadow = shadow_setting
			mi.visibility_range_end = range_end

func set_hand_hover(active: bool, holder: Node = null, hand_scale_factor: float = 0.42) -> void:
	is_hovering_hand = active
	if active:
		is_held = false
		held_by = holder
	elif not is_held:
		held_by = null
	_apply_hand_physics_state(active or is_held, hand_scale_factor)

func set_held(active: bool, holder: Node = null, hand_scale_factor: float = 0.42) -> void:
	if active and is_in_container:
		var world_parent: Node = get_tree().current_scene if get_tree() else null
		if holder != null and is_instance_valid(holder):
			var p := holder.get_tree().current_scene
			if p != null:
				world_parent = p
		take_from_container(world_parent)
	is_held = active
	if active:
		is_hovering_hand = false
		held_by = holder
		_life_timer = 0.0
	else:
		is_hovering_hand = false
		held_by = null
		_life_timer = 0.0
	_apply_hand_physics_state(active, hand_scale_factor)

func _apply_hand_physics_state(locked_to_hand: bool, hand_scale_factor: float) -> void:
	if _scale_tween and _scale_tween.is_valid():
		_scale_tween.kill()
		_scale_tween = null

	var base := _base_scale if _base_scale.length_squared() > 0.001 else Vector3.ONE
	if locked_to_hand:
		_entered_water = false
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		collision_layer = 0
		collision_mask = 0
		_set_collision_shapes_disabled(true)
		sleeping = true
		scale = base * clampf(hand_scale_factor, 0.2, 1.0)
	else:
		freeze = false
		sleeping = false
		collision_layer = _saved_collision_layer
		collision_mask = _saved_collision_mask
		_set_collision_shapes_disabled(false)
		gravity_scale = 1.0
		linear_damp = 0.25
		angular_damp = 1.4
		_scale_tween = create_tween()
		_scale_tween.tween_property(self, "scale", base, 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _on_food_body_entered(_body: Node) -> void:
	if is_held or is_hovering_hand or _entered_water or _is_being_eaten:
		return
	var impact_speed := maxf(_prev_speed, linear_velocity.length())
	if impact_speed < 1.6:
		return
	var now_sec := Time.get_ticks_msec() / 1000.0
	if _last_impact_sfx_time >= 0.0 and (now_sec - _last_impact_sfx_time) < 0.35:
		return
	_last_impact_sfx_time = now_sec
	if get_tree():
		var park_audio := get_tree().get_first_node_in_group("park_audio_manager")
		if park_audio and park_audio.has_method("play_food_impact"):
			park_audio.play_food_impact(global_position, food_type, impact_speed)

func _set_collision_shapes_disabled(disabled: bool) -> void:
	for child in get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = disabled

func consume() -> void:
	if _is_being_eaten:
		return
	_is_being_eaten = true
	remove_from_group("dino_food")
	remove_from_group("dino_food_" + food_type)

	if is_instance_valid(_water_manager) and _entered_water:
		_water_manager.register_splash(global_position, 1.6)

	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ZERO, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)

func fade_out_and_free() -> void:
	if _is_being_eaten:
		return
	_is_being_eaten = true
	remove_from_group("dino_food")
	remove_from_group("dino_food_" + food_type)
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ZERO, 0.45)
	tween.tween_callback(queue_free)

## ============================================================================
## UTILIDAD UNIFICADA DE DETECCIÓN PARA LOS 15 DINOSAURIOS
## ============================================================================
## Busca el alimento más cercano compatible con la dieta del dinosaurio ("meat"
## o "grass") respetando los límites del propio hábitat para que un dinosaurio
## no intente atravesar vallas hacia comida lanzada en otro recinto.
static func find_nearest_for(
	dino: Node3D,
	diet: String,
	max_radius: float,
	habitat_node: Node3D = null,
	bounds_min: Variant = null,
	bounds_max: Variant = null
) -> Node3D:
	if not is_instance_valid(dino) or not dino.is_inside_tree():
		return null

	var tree := dino.get_tree()
	if not tree:
		return null

	var food_items := tree.get_nodes_in_group("dino_food")
	if food_items.is_empty():
		return null

	var has_bounds := is_instance_valid(habitat_node) and bounds_min != null and bounds_max != null
	var min_x: float = 0.0
	var max_x: float = 0.0
	var min_z: float = 0.0
	var max_z: float = 0.0
	if has_bounds:
		if bounds_min is Vector2:
			min_x = bounds_min.x
			min_z = bounds_min.y
			max_x = bounds_max.x
			max_z = bounds_max.y
		elif bounds_min is Vector3:
			min_x = bounds_min.x
			min_z = bounds_min.z
			max_x = bounds_max.x
			max_z = bounds_max.z
		else:
			has_bounds = false

	# Radio efectivo generoso si el alimento cayó dentro del propio hábitat
	var effective_radius: float = maxf(max_radius, 28.0)
	var closest_food: Node3D = null
	var closest_dist: float = effective_radius

	for item in food_items:
		if not is_instance_valid(item) or not (item is Node3D):
			continue
		if item is DinoFood:
			if not (item as DinoFood).is_edible_for_diet(diet):
				continue
		elif item.has_meta("food_type"):
			if str(item.get_meta("food_type")) != diet:
				continue

		var fnode := item as Node3D
		if has_bounds:
			var lp: Vector3 = habitat_node.to_local(fnode.global_position)
			# Margen de 5.5m para que comida caída junto a la valla del propio hábitat sí atraiga al dino,
			# pero comida lanzada en otro recinto vecino sea ignorada.
			if lp.x < min_x - 5.5 or lp.x > max_x + 5.5 or lp.z < min_z - 5.5 or lp.z > max_z + 5.5:
				continue

		var d: float = dino.global_position.distance_to(fnode.global_position)
		if d < closest_dist:
			closest_dist = d
			closest_food = fnode

	return closest_food
