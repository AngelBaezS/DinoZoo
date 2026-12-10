class_name VRHandFoodController
extends Node3D
## Controlador físico de mano VR (Meta Quest 3S Touch Plus).
## - Botón B (mano derecha, "by_button") genera Carne (DinoFood.DIET_MEAT) en la palma.
## - Botón Y (mano izquierda, "by_button") genera Pasto (DinoFood.DIET_GRASS) en la palma.
## - Mantener el Gatillo (trigger >= 0.55) agarra la comida de la palma o del mundo cercano.
## - Soltar el Gatillo (trigger <= 0.35) lanza la comida usando la trayectoria, velocidad y látigo de muñeca reales.

signal food_spawned(food: DinoFood, hand_side: String)
signal food_grabbed(food: DinoFood, hand_side: String)
signal food_released(food: DinoFood, velocity: Vector3, hand_side: String)

@export_enum("left", "right") var hand_side: String = "right"
@export var hand_model_path: NodePath
@export var player_path: NodePath

@export_group("Agarre y Detección")
@export var allow_button_spawn: bool = false
@export var trigger_grab_threshold: float = 0.55
@export var trigger_release_threshold: float = 0.35
@export var world_pickup_radius: float = 0.48
@export var held_food_scale: float = 0.78
@export var held_grass_scale: float = 0.48

@export_group("Física de Lanzamiento")
@export var sample_window_sec: float = 0.13
@export var min_throw_speed: float = 1.05
@export var throw_velocity_gain: float = 1.38
@export var max_throw_speed: float = 24.0
@export var whip_lever_arm: float = 0.16

var _controller: XRController3D = null
var _hand_model: Node = null
var _player: Node = null
var _grab_point: Marker3D = null

var _hover_food: DinoFood = null
var _held_food: DinoFood = null
var _trigger_grabbed: bool = false
var _sim_trigger_override: float = -1.0
var _sim_time: float = 0.0

## Historial reciente de poses de GrabPoint: { "t": float, "pos": Vector3, "rot": Quaternion }
var _samples: Array[Dictionary] = []

var _meat_scene: PackedScene = preload("res://entidades/dinosaurios/dino_food.tscn")
var _grass_scene: PackedScene = preload("res://entidades/dinosaurios/dino_food_grass.tscn")

func _ready() -> void:
	_resolve_references()
	_ensure_grab_point()
	if _controller and not _controller.button_pressed.is_connected(_on_controller_button_pressed):
		_controller.button_pressed.connect(_on_controller_button_pressed)

func _resolve_references() -> void:
	if get_parent() is XRController3D:
		_controller = get_parent() as XRController3D

	if not hand_model_path.is_empty():
		_hand_model = get_node_or_null(hand_model_path)
	if _hand_model == null and _controller:
		var expected_name := "LeftHandModel" if hand_side == "left" else "RightHandModel"
		_hand_model = _controller.get_node_or_null(expected_name)

	if not player_path.is_empty():
		_player = get_node_or_null(player_path)
	if _player == null:
		var cur: Node = get_parent()
		while cur != null:
			if cur is CharacterBody3D and cur.has_method("register_spawned_food"):
				_player = cur
				break
			cur = cur.get_parent()

func _ensure_grab_point() -> void:
	_grab_point = get_node_or_null("GrabPoint") as Marker3D
	if _grab_point == null:
		_grab_point = Marker3D.new()
		_grab_point.name = "GrabPoint"
		add_child(_grab_point)
	var side_sign: float = 1.0 if hand_side == "left" else -1.0
	_grab_point.position = Vector3(side_sign * 0.032, -0.015, -0.045)

func set_active(active: bool) -> void:
	visible = active
	set_physics_process(active)
	if not active:
		clear_hand_food(true)

func clear_hand_food(free_unthrown: bool = false) -> void:
	_trigger_grabbed = false
	_samples.clear()
	if is_instance_valid(_hover_food):
		if free_unthrown:
			_hover_food.queue_free()
		else:
			_hover_food.set_hand_hover(false, self, held_food_scale)
	_hover_food = null

	if is_instance_valid(_held_food):
		if free_unthrown:
			_held_food.queue_free()
		else:
			_held_food.set_held(false, self, _get_hand_scale_for(_held_food))
	_held_food = null
	_set_hand_pose_override(-1.0, -1.0)


func _get_hand_scale_for(food: DinoFood) -> float:
	if is_instance_valid(food) and food.food_type == DinoFood.DIET_GRASS:
		return held_grass_scale
	return held_food_scale

## Utilidad para pruebas automatizadas (simulando presión analógica del gatillo 0..1, o -1 para vivo)
func set_simulated_trigger(value: float) -> void:
	_sim_trigger_override = value

## Simula botón del controlador ("by_button": B en mano derecha = Carne, Y en mano izquierda = Pasto)
func trigger_button_for_test(button_name: String) -> void:
	_on_controller_button_pressed(button_name)

func get_grab_world_position() -> Vector3:
	return _grab_point.global_position if _grab_point else global_position

func get_held_food() -> DinoFood:
	return _held_food if is_instance_valid(_held_food) else null

func get_hover_food() -> DinoFood:
	return _hover_food if is_instance_valid(_hover_food) else null

func _on_controller_button_pressed(button_name: String) -> void:
	if not is_physics_processing() or not allow_button_spawn:
		return
	if hand_side == "right" and button_name == "by_button":
		spawn_food_at_palm(DinoFood.DIET_MEAT, _get_trigger_value() >= trigger_grab_threshold)
	elif hand_side == "left" and button_name == "by_button":
		spawn_food_at_palm(DinoFood.DIET_GRASS, _get_trigger_value() >= trigger_grab_threshold)

func spawn_food_at_palm(food_type: String, auto_grab: bool = false) -> DinoFood:
	_resolve_references()
	_ensure_grab_point()

	# Si ya hay comida en espera sobre la palma del mismo tipo, solo refrescar háptica/feedback
	if not auto_grab and is_instance_valid(_hover_food) and _hover_food.food_type == food_type:
		_sync_food_pose(_hover_food)
		_trigger_haptic(0.28, 0.04)
		return _hover_food

	# Si había comida previa sin lanzar en la mano, reemplazarla limpiamente
	if is_instance_valid(_hover_food):
		_hover_food.queue_free()
		_hover_food = null
	if is_instance_valid(_held_food):
		_held_food.queue_free()
		_held_food = null

	var scene: PackedScene = _grass_scene if food_type == DinoFood.DIET_GRASS else _meat_scene
	if scene == null:
		return null

	var world_parent: Node = _player.get_parent() if (_player and _player.get_parent()) else get_tree().current_scene
	if world_parent == null:
		return null

	var food := scene.instantiate() as DinoFood
	if food == null:
		return null

	food.food_type = food_type
	food.is_held = auto_grab
	food.is_hovering_hand = not auto_grab
	world_parent.add_child(food)
	food.global_position = get_grab_world_position()

	if _player and _player.has_method("register_spawned_food"):
		_player.register_spawned_food(food)

	if auto_grab:
		_held_food = food
		_trigger_grabbed = true
		food.set_held(true, self, _get_hand_scale_for(food))
		_sync_food_pose(food)
		_seed_samples()
		_set_hand_pose_override(0.88, maxf(0.85, _get_trigger_value()))
		food_grabbed.emit(food, hand_side)
		_trigger_haptic(0.55, 0.06)
	else:
		_hover_food = food
		food.set_hand_hover(true, self, _get_hand_scale_for(food))
		_sync_food_pose(food)
		_trigger_haptic(0.35, 0.05)

	food_spawned.emit(food, hand_side)
	return food

func _physics_process(delta: float) -> void:
	_sim_time += maxf(delta, 0.0001)
	if _grab_point == null:
		_ensure_grab_point()

	var trigger_val: float = _get_trigger_value()

	# Limpieza defensiva si la comida fue consumida/eliminada por otro sistema
	if _hover_food != null and not is_instance_valid(_hover_food):
		_hover_food = null
	if _held_food != null and not is_instance_valid(_held_food):
		_held_food = null
		_set_hand_pose_override(-1.0, -1.0)

	# 1) Transición de agarre con el gatillo
	if not _trigger_grabbed and trigger_val >= trigger_grab_threshold:
		_trigger_grabbed = true
		_try_grab_food()
	elif _trigger_grabbed and trigger_val <= trigger_release_threshold:
		_trigger_grabbed = false
		if is_instance_valid(_held_food):
			_release_and_throw_held_food()
		_set_hand_pose_override(-1.0, -1.0)

	# 2) Seguir exactamente la palma mientras espera o está agarrada (preservando la escala en mano)
	if is_instance_valid(_hover_food):
		_sync_food_pose(_hover_food)

	if is_instance_valid(_held_food):
		_sync_food_pose(_held_food)
		_record_sample()
		_set_hand_pose_override(0.88, maxf(0.85, trigger_val))
	elif not _trigger_grabbed:
		_samples.clear()

func _sync_food_pose(food: DinoFood) -> void:
	if not is_instance_valid(food) or _grab_point == null:
		return
	var current_scale := food.scale
	food.global_position = _grab_point.global_position
	food.global_basis = _grab_point.global_basis.orthonormalized().scaled(current_scale)

func _try_grab_food() -> void:
	var target: DinoFood = null
	if is_instance_valid(_hover_food):
		target = _hover_food
		_hover_food = null
	else:
		target = _find_nearest_world_food()

	if target == null:
		return

	if target.is_in_container:
		var world_parent: Node = _player.get_parent() if (_player and _player.get_parent()) else get_tree().current_scene
		target.take_from_container(world_parent)
		if _player and _player.has_method("register_spawned_food"):
			_player.register_spawned_food(target)

	_held_food = target
	_held_food.set_held(true, self, _get_hand_scale_for(_held_food))
	_sync_food_pose(_held_food)
	_seed_samples()
	_set_hand_pose_override(0.88, maxf(0.85, _get_trigger_value()))
	_trigger_haptic(0.60, 0.065)
	food_grabbed.emit(_held_food, hand_side)

func _find_nearest_world_food() -> DinoFood:
	var origin: Vector3 = _grab_point.global_position
	var best: DinoFood = null
	var best_d2: float = world_pickup_radius * world_pickup_radius
	for node in get_tree().get_nodes_in_group("dino_food"):
		if not is_instance_valid(node) or not (node is DinoFood):
			continue
		var food := node as DinoFood
		if not food.is_grabbable_by_hand():
			continue
		var d2: float = origin.distance_squared_to(food.global_position)
		if d2 <= best_d2:
			best_d2 = d2
			best = food
	return best

func _seed_samples() -> void:
	_samples.clear()
	_record_sample()

func _record_sample() -> void:
	var sample_pos: Vector3
	var sample_rot: Quaternion
	if _player is Node3D:
		var p3 := _player as Node3D
		sample_pos = p3.to_local(_grab_point.global_position)
		var p_rot := p3.global_basis.orthonormalized().get_rotation_quaternion()
		var g_rot := _grab_point.global_basis.orthonormalized().get_rotation_quaternion()
		sample_rot = p_rot.inverse() * g_rot
	else:
		sample_pos = _grab_point.global_position
		sample_rot = _grab_point.global_basis.orthonormalized().get_rotation_quaternion()

	_samples.append({
		"t": _sim_time,
		"pos": sample_pos,
		"rot": sample_rot,
	})
	var cutoff: float = _sim_time - sample_window_sec
	while _samples.size() > 2 and float(_samples[0]["t"]) < cutoff:
		_samples.pop_front()

func _release_and_throw_held_food() -> void:
	var food: DinoFood = _held_food
	_held_food = null
	if not is_instance_valid(food):
		return

	if _samples.is_empty() or _sim_time > float(_samples[_samples.size() - 1]["t"]) + 0.0005:
		_record_sample()

	var release_pose: Transform3D = _grab_point.global_transform
	var vel_data: Dictionary = _compute_throw_velocities(release_pose)
	var final_vel: Vector3 = vel_data["linear"]
	var final_ang: Vector3 = vel_data["angular"]

	_sync_food_pose(food)
	food.set_held(false, self, _get_hand_scale_for(food))
	food.linear_velocity = final_vel
	food.angular_velocity = final_ang

	var speed: float = final_vel.length()
	var haptic_amp: float = clampf(speed / 16.0, 0.25, 0.90) if speed >= min_throw_speed else 0.25
	_trigger_haptic(haptic_amp, 0.08)

	_samples.clear()
	food_released.emit(food, final_vel, hand_side)

func _compute_throw_velocities(release_pose: Transform3D) -> Dictionary:
	if _samples.size() < 2:
		return {"linear": Vector3.ZERO, "angular": Vector3.ZERO}

	# Asegurar muestra más reciente alineada con el momento de liberación
	var interval_vels: Array[Vector3] = []
	var interval_dts: Array[float] = []
	var interval_recency: Array[float] = []
	var max_seg_speed: float = 0.001

	var t_start: float = float(_samples[0]["t"])
	var t_span: float = maxf(float(_samples[_samples.size() - 1]["t"]) - t_start, 0.001)

	for i in range(_samples.size() - 1):
		var a: Dictionary = _samples[i]
		var b: Dictionary = _samples[i + 1]
		var dt: float = float(b["t"]) - float(a["t"])
		if dt <= 0.0005:
			continue
		var v: Vector3 = (Vector3(b["pos"]) - Vector3(a["pos"])) / dt
		var spd: float = v.length()
		max_seg_speed = maxf(max_seg_speed, spd)
		interval_vels.append(v)
		interval_dts.append(dt)
		var recency: float = clampf((float(b["t"]) - t_start) / t_span, 0.0, 1.0)
		interval_recency.append(recency)

	if interval_vels.is_empty():
		return {"linear": Vector3.ZERO, "angular": Vector3.ZERO}

	var weighted_sum: Vector3 = Vector3.ZERO
	var total_weight: float = 0.0
	var peak_vel: Vector3 = Vector3.ZERO
	var peak_spd: float = -1.0

	for i in range(interval_vels.size()):
		var v: Vector3 = interval_vels[i]
		var spd: float = v.length()
		var w: float = interval_dts[i] * (0.35 + 0.65 * interval_recency[i]) * (0.45 + 0.55 * (spd / max_seg_speed))
		weighted_sum += v * w
		total_weight += w
		# Priorizar velocidad pico dentro del tramo final del arco
		if interval_recency[i] >= 0.35 and spd > peak_spd:
			peak_spd = spd
			peak_vel = v

	var avg_vel: Vector3 = (weighted_sum / maxf(total_weight, 0.0001))
	var raw_vel: Vector3 = avg_vel
	if peak_spd > 0.0 and peak_vel.dot(avg_vel) > 0.0:
		raw_vel = avg_vel.lerp(peak_vel, 0.35)

	# Velocidad angular promedio de la muñeca en el último tramo
	var omega: Vector3 = Vector3.ZERO
	var tail_start: int = maxi(0, _samples.size() - 4)
	var q0: Quaternion = _samples[tail_start]["rot"]
	var q1: Quaternion = _samples[_samples.size() - 1]["rot"]
	var dt_rot: float = float(_samples[_samples.size() - 1]["t"]) - float(_samples[tail_start]["t"])
	if dt_rot > 0.001:
		var q_diff: Quaternion = q1 * q0.inverse()
		if q_diff.w < 0.0:
			q_diff = -q_diff
		var angle: float = q_diff.get_angle()
		if angle > 0.001:
			omega = (q_diff.get_axis() * (angle / dt_rot)).limit_length(20.0)

	# Convertir vectores muestreados en espacio del jugador hacia espacio mundial
	if _player is Node3D:
		var world_basis := (_player as Node3D).global_basis.orthonormalized()
		raw_vel = world_basis * raw_vel
		omega = world_basis * omega

	# Contribución de látigo de muñeca (omega x brazo de palanca) escalada solo cuando hay impulso intencional
	var lever: Vector3 = release_pose.basis * Vector3(0.0, 0.0, -whip_lever_arm)
	var whip_vel: Vector3 = omega.cross(lever)
	var raw_speed: float = raw_vel.length()
	var whip_blend: float = clampf((raw_speed - 0.55) / 1.25, 0.0, 1.0)
	var combined_vel: Vector3 = raw_vel + whip_vel * whip_blend
	var combined_speed: float = combined_vel.length()

	var final_vel: Vector3
	if combined_speed < min_throw_speed:
		# Soltado suave / estacionario: cae cerca de la mano sin salir disparado
		final_vel = (raw_vel * 0.35).limit_length(0.45)
		omega *= 0.25
	else:
		# Curva ergonómica VR para lanzamientos cómodos a distancia
		var curve_boost: float = 1.0 + clampf((combined_speed - 2.0) * 0.04, 0.0, 0.30)
		final_vel = combined_vel * (throw_velocity_gain * curve_boost)
		if _player and _player is CharacterBody3D:
			var pv: Vector3 = (_player as CharacterBody3D).velocity
			final_vel += Vector3(pv.x, clampf(pv.y, -2.0, 4.0), pv.z) * 0.45
		final_vel = final_vel.limit_length(max_throw_speed)

	return {
		"linear": final_vel,
		"angular": omega * 0.75,
	}

func _get_trigger_value() -> float:
	if _sim_trigger_override >= 0.0:
		return clampf(_sim_trigger_override, 0.0, 1.0)
	if _controller == null:
		return 0.0
	var analog: float = clampf(_controller.get_float("trigger"), 0.0, 1.0)
	if analog <= 0.01 and _controller.is_button_pressed("trigger_click"):
		analog = 1.0
	if hand_side == "right":
		var grip_val: float = clampf(_controller.get_float("grip"), 0.0, 1.0)
		if grip_val <= 0.01 and _controller.is_button_pressed("grip_click"):
			grip_val = 1.0
		analog = maxf(analog, grip_val)
	return analog

func _set_hand_pose_override(grip: float, trigger: float) -> void:
	if _hand_model and _hand_model.has_method("force_grip_trigger"):
		_hand_model.force_grip_trigger(grip, trigger)

func _trigger_haptic(amplitude: float, duration: float) -> void:
	if _controller == null or not is_inside_tree():
		return
	var xr_iface := XRServer.find_interface("OpenXR")
	if xr_iface == null or not xr_iface.is_initialized():
		return
	_controller.trigger_haptic_pulse("haptic", 0.0, clampf(amplitude, 0.0, 1.0), maxf(duration, 0.01), 0.0)
