class_name DinoEspinosaurio
extends CharacterBody3D

# ==============================================================================
# ESPINOSAURIO — CEREBRO AUTÓNOMO Y SISTEMA PROCEDURAL SEMI-ACUÁTICO
# ==============================================================================
# Superdepredador semi-acuático con gran vela dorsal y mandíbula piscívora.
# - Marcha majestuosa y pesada bordeando riberas y adentrándose en aguas poco profundas.
# - Cola articulada alargada (5 vértebras) que ondea con propulsión lateral.
# - Mandíbula alargada tipo cocodrilo con golpe de pesca (`Espino_Pescar`).
# - Adaptación procedural a bancos de arena, pendientes de ribera y desniveles.
# - Evasión predictiva y desvío inteligente de obstáculos terrestres y rocas.
# ==============================================================================

@export var is_autonomous: bool = true

@export_group("Cinemática y Velocidades")
@export var walk_anim_speed: float = 1.05
@export var run_anim_speed: float = 1.55
@export var stride_speed_ratio: float = 1.35
@export var run_stride_ratio: float = 1.40
@export var turn_speed: float = 0.75
@export var gravity: float = 9.8

var walk_speed: float:
	get: return walk_anim_speed * stride_speed_ratio

var run_speed: float:
	get: return run_anim_speed * run_stride_ratio

@export_group("Color y Vela Dorsal")
@export var skin_color: Color = Color(0.50, 0.58, 0.52, 1.0)
@export var sail_color: Color = Color(0.78, 0.45, 0.28, 1.0)

@export_group("Animación Procedural de Cabeza y Mandíbula Cocodriliana")
@export var head_yaw_max: float = 20.0
@export var head_pitch_max: float = 16.0
@export var neck_yaw_max: float = 14.0
@export var neck_pitch_max: float = 12.0

@export_group("Animación Procedural de Espina y Pecho")
@export var chest_yaw_max: float = 6.0
@export var spine_yaw_max: float = 4.0
@export var bank_roll_max: float = 3.5

@export_group("Ondulación Procedural de Cola Semi-Acuática (5 Segmentos)")
@export var tail_sway_speed: float = 1.20
@export var tail_sway_deg: float = 6.8
@export var tail_counterweight_deg: float = 8.5

@export_group("Adaptación a Pendientes / Terreno")
@export var slope_adaptation_enabled: bool = true
@export var slope_smooth_speed: float = 5.0
@export var max_slope_pitch_deg: float = 26.0
@export var max_slope_roll_deg: float = 16.0
@export var probe_forward_dist: float = 3.6
@export var probe_side_dist: float = 1.5
@export var slope_head_compensate_ratio: float = 0.55
@export var slope_tail_balance_ratio: float = 0.55

@export_group("Cerebro Sensorial Autónomo")
@export var smell_radius: float = 38.0
@export var vision_angle_deg: float = 135.0
@export var eat_distance: float = 4.8

@export_group("Límites de Hábitat")
@export var paddock_bounds_min: Vector2 = Vector2(-27.0, -27.0)
@export var paddock_bounds_max: Vector2 = Vector2(27.0, 27.0)

enum State {
	PATROL_RIVERBANK,
	IDLE_BASKING,
	SNIFF_SHORE,
	PURSUE_FISH,
	EAT_CATCH,
	FISHING_STRIKE
}

@onready var visual_model: Node3D = get_node_or_null("VisualModel")

var current_state: State = State.PATROL_RIVERBANK:
	set(value):
		if current_state != value:
			current_state = value
			if not has_meta("_managed_by_park_optimizer"):
				print("[Cerebro Espinosaurio] Estado: ", get_brain_state_name())

var current_food_target: Node3D = null

var _anim_player: AnimationPlayer
var _skeleton: Skeleton3D
var _jaw_ctrl: DinoJawController = DinoJawController.new()
var _spectator_ctrl: DinoSpectatorController = DinoSpectatorController.new()
var _time_accum: float = 0.0
var _state_timer: float = 0.0
var _current_waypoint: Vector3 = Vector3.ZERO
var _observe_look_angle: float = 0.0

var _turn_factor: float = 0.0
var _current_slope_pitch: float = 0.0
var _current_slope_roll: float = 0.0
var _slope_probe_timer: float = 0.0
var _target_slope_pitch: float = 0.0
var _target_slope_roll: float = 0.0

var _terrain_collision_cooldown: float = 0.0
var _obstacle_detour_waypoint: Vector3 = Vector3.ZERO
var _detour_timer: float = 0.0
var _stuck_timer: float = 0.0

var _bone_head: int = -1
var _bone_neck_1: int = -1
var _bone_neck_2: int = -1
var _bone_chest: int = -1
var _bone_spine: int = -1
var _bone_tail_1: int = -1
var _bone_tail_2: int = -1
var _bone_tail_3: int = -1
var _bone_tail_4: int = -1
var _bone_tail_5: int = -1

var _head_rest_q: Quaternion = Quaternion.IDENTITY
var _neck_1_rest_q: Quaternion = Quaternion.IDENTITY
var _neck_2_rest_q: Quaternion = Quaternion.IDENTITY
var _chest_rest_q: Quaternion = Quaternion.IDENTITY
var _spine_rest_q: Quaternion = Quaternion.IDENTITY
var _tail_1_rest_q: Quaternion = Quaternion.IDENTITY
var _tail_2_rest_q: Quaternion = Quaternion.IDENTITY
var _tail_3_rest_q: Quaternion = Quaternion.IDENTITY
var _tail_4_rest_q: Quaternion = Quaternion.IDENTITY
var _tail_5_rest_q: Quaternion = Quaternion.IDENTITY

func _ready() -> void:
	add_to_group("dino_carnivores")
	add_to_group("espinosaurio")
	add_to_group("dinosaurios")
	_time_accum = randf_range(0.0, 10.0)
	_apply_dino_material()
	_find_animation_player()
	_find_skeleton()
	_spectator_ctrl.setup("espinosaurio", self)
	_pick_new_patrol_waypoint()

	if randf() < 0.4:
		current_state = State.IDLE_BASKING
		_state_timer = randf_range(3.0, 7.0)
		_play_anim("Espino_Idle", 0.0)
	else:
		_play_anim("Espino_Caminar", 0.0)

func _apply_dino_material() -> void:
	for mesh in find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh and mesh.mesh.get_surface_count() > 0:
			var has_mat = false
			for s in range(mesh.mesh.get_surface_count()):
				if mesh.get_active_material(s) != null or mesh.mesh.surface_get_material(s) != null:
					has_mat = true
					break
			if has_mat: continue
		var mat = StandardMaterial3D.new()
		mat.albedo_color = skin_color
		mat.roughness = 0.65
		mesh.material_override = mat

func _find_animation_player() -> void:
	_anim_player = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if not _anim_player and visual_model:
		_anim_player = visual_model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim_player:
		_anim_player.callback_mode_process = AnimationPlayer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		for aname in _anim_player.get_animation_list():
			if "Caminar" in aname or "Idle" in aname:
				var anim := _anim_player.get_animation(aname)
				if anim:
					anim.loop_mode = Animation.LOOP_LINEAR
		if _anim_player.has_signal("mixer_applied") and not _anim_player.mixer_applied.is_connected(_apply_procedural_overlay):
			_anim_player.mixer_applied.connect(_apply_procedural_overlay)

func _find_skeleton() -> void:
	_skeleton = find_child("Skeleton3D", true, false) as Skeleton3D
	if not _skeleton and visual_model:
		_skeleton = visual_model.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skeleton:
		_bone_head = _skeleton.find_bone("Head")
		_bone_neck_1 = _skeleton.find_bone("Neck.001")
		_bone_neck_2 = _skeleton.find_bone("Neck.002")
		_bone_chest = _skeleton.find_bone("Chest")
		_bone_spine = _skeleton.find_bone("Spine")
		_bone_tail_1 = _skeleton.find_bone("Tail.001")
		_bone_tail_2 = _skeleton.find_bone("Tail.002")
		_bone_tail_3 = _skeleton.find_bone("Tail.003")
		_bone_tail_4 = _skeleton.find_bone("Tail.004")
		_bone_tail_5 = _skeleton.find_bone("Tail.005")

		if _bone_head >= 0: _head_rest_q = _skeleton.get_bone_rest(_bone_head).basis.get_rotation_quaternion()
		if _bone_neck_1 >= 0: _neck_1_rest_q = _skeleton.get_bone_rest(_bone_neck_1).basis.get_rotation_quaternion()
		if _bone_neck_2 >= 0: _neck_2_rest_q = _skeleton.get_bone_rest(_bone_neck_2).basis.get_rotation_quaternion()
		if _bone_chest >= 0: _chest_rest_q = _skeleton.get_bone_rest(_bone_chest).basis.get_rotation_quaternion()
		if _bone_spine >= 0: _spine_rest_q = _skeleton.get_bone_rest(_bone_spine).basis.get_rotation_quaternion()
		if _bone_tail_1 >= 0: _tail_1_rest_q = _skeleton.get_bone_rest(_bone_tail_1).basis.get_rotation_quaternion()
		if _bone_tail_2 >= 0: _tail_2_rest_q = _skeleton.get_bone_rest(_bone_tail_2).basis.get_rotation_quaternion()
		if _bone_tail_3 >= 0: _tail_3_rest_q = _skeleton.get_bone_rest(_bone_tail_3).basis.get_rotation_quaternion()
		if _bone_tail_4 >= 0: _tail_4_rest_q = _skeleton.get_bone_rest(_bone_tail_4).basis.get_rotation_quaternion()
		if _bone_tail_5 >= 0: _tail_5_rest_q = _skeleton.get_bone_rest(_bone_tail_5).basis.get_rotation_quaternion()
		_jaw_ctrl.setup(_skeleton, "espinosaurio", _anim_player)

func _play_anim(anim_name: String, blend: float = 0.3, custom_speed: float = -1.0) -> void:
	if not _anim_player:
		_find_animation_player()
		if not _anim_player: return

	var target_anim = ""
	var clean_name = anim_name.replace("_loop", "")
	if _anim_player.has_animation(anim_name):
		target_anim = anim_name
	elif _anim_player.has_animation(clean_name):
		target_anim = clean_name
	else:
		for a in _anim_player.get_animation_list():
			if a.ends_with(clean_name) or clean_name in a:
				target_anim = a
				break

	if target_anim != "":
		if custom_speed > 0.0:
			_anim_player.speed_scale = custom_speed
		elif "Caminar" in target_anim:
			_anim_player.speed_scale = walk_anim_speed
		elif "Pescar" in target_anim:
			_anim_player.speed_scale = 1.15
		elif "Comer" in target_anim:
			_anim_player.speed_scale = 1.0
		else:
			_anim_player.speed_scale = 0.9

		if _anim_player.current_animation != target_anim or not _anim_player.is_playing():
			_anim_player.play(target_anim, blend)

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = -1.0

	if slope_adaptation_enabled:
		_update_surface_slope(delta)

	_state_timer = max(0.0, _state_timer - delta)
	_terrain_collision_cooldown = max(0.0, _terrain_collision_cooldown - delta)
	_detour_timer = max(0.0, _detour_timer - delta)

	_sensory_scan_food()

	var commands = _update_brain_state(delta)
	var desired_turn: float = commands.turn
	var desired_forward: float = commands.forward
	var current_move_speed: float = commands.speed

	if slope_adaptation_enabled:
		if _current_slope_pitch > 0.05:
			current_move_speed *= clampf(1.0 - sin(_current_slope_pitch) * 0.30, 0.75, 1.0)
		elif _current_slope_pitch < -0.05:
			current_move_speed *= clampf(1.0 + sin(_current_slope_pitch) * 0.18, 0.82, 1.0)

	var cur_turn_speed = turn_speed
	if _detour_timer > 0.0: cur_turn_speed = turn_speed * 1.55
	if desired_turn != 0.0:
		rotate_y(desired_turn * cur_turn_speed * delta)

	var forward_dir = -global_transform.basis.z
	var fwd_h = Vector3(forward_dir.x, 0.0, forward_dir.z).normalized()
	var target_h_vel = Vector3.ZERO
	if desired_forward > 0.0:
		target_h_vel = forward_dir * (desired_forward * current_move_speed)

	if (current_state == State.PATROL_RIVERBANK or current_state == State.PURSUE_FISH) and _terrain_collision_cooldown <= 0.0:
		var space_state = get_world_3d().direct_space_state
		if space_state:
			var chest_y = global_position.y + 2.0
			var ray_from = Vector3(global_position.x, chest_y, global_position.z)
			var ray_to = ray_from + fwd_h * 7.5
			var q = PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
			q.exclude = [get_rid()]
			var res = space_state.intersect_ray(q)
			if res.size() > 0 and res.normal.y < 0.65 and fwd_h.dot(res.normal) < -0.3:
				_trigger_terrain_obstacle_turn(res.normal, res.position)

	velocity.x = move_toward(velocity.x, target_h_vel.x, 8.5 * delta)
	velocity.z = move_toward(velocity.z, target_h_vel.z, 8.5 * delta)

	move_and_slide()

	for i in range(get_slide_collision_count()):
		var col = get_slide_collision(i)
		var collider = col.get_collider()
		if not collider or collider == self: continue

		var col_normal = col.get_normal()
		if col_normal.y < 0.65 and _terrain_collision_cooldown <= 0.0:
			var col_norm_h = Vector3(col_normal.x, 0.0, col_normal.z).normalized()
			if fwd_h.dot(col_norm_h) < -0.3:
				_trigger_terrain_obstacle_turn(col_normal, col.get_position())
				break

	var real_h_speed = Vector2(velocity.x, velocity.z).length()
	if desired_forward > 0.2 and real_h_speed < 0.15 and is_on_floor():
		_stuck_timer += delta
		if _stuck_timer > 0.5:
			_stuck_timer = 0.0
			_terrain_collision_cooldown = 0.0
			var center = _get_habitat_center()
			center.y = global_position.y
			var to_center = (center - global_position).normalized()
			if to_center.length_squared() < 0.01: to_center = -fwd_h
			_trigger_terrain_obstacle_turn(-to_center, global_position + fwd_h * 1.5, true)
	else:
		_stuck_timer = max(0.0, _stuck_timer - delta * 2.0)

	_handle_animation_clips()

func _sensory_scan_food() -> void:
	var closest_food := DinoFood.find_nearest_for(self, DinoFood.DIET_MEAT, smell_radius, _get_habitat_node(), paddock_bounds_min, paddock_bounds_max)
	current_food_target = closest_food

	if closest_food:
		var to_f = (closest_food.global_position - global_position).normalized()
		var fwd = -global_transform.basis.z
		var angle_to_food = rad_to_deg(fwd.angle_to(to_f))
		if angle_to_food <= vision_angle_deg * 0.5:
			if current_state != State.PURSUE_FISH and current_state != State.EAT_CATCH:
				current_state = State.PURSUE_FISH
		else:
			if current_state != State.SNIFF_SHORE and current_state != State.PURSUE_FISH:
				current_state = State.SNIFF_SHORE
				_state_timer = 3.5

func _update_brain_state(delta: float) -> Dictionary:
	var turn: float = 0.0
	var forward: float = 0.0
	var speed: float = walk_speed

	var busy_with_food := is_instance_valid(current_food_target) or (current_state in [State.SNIFF_SHORE, State.PURSUE_FISH, State.EAT_CATCH])
	_spectator_ctrl.update(
		delta,
		self,
		_get_habitat_node(),
		Vector3(paddock_bounds_min.x, 0.0, paddock_bounds_min.y),
		Vector3(paddock_bounds_max.x, 0.0, paddock_bounds_max.y),
		busy_with_food
	)

	if _spectator_ctrl.is_controlling() and current_state != State.FISHING_STRIKE:
		if _spectator_ctrl.is_moving_phase():
			current_state = State.PATROL_RIVERBANK
			_current_waypoint = _spectator_ctrl.get_move_target(self)
			var steer_target := _obstacle_detour_waypoint if _detour_timer > 0.0 else _current_waypoint
			turn = _steer_towards(steer_target)
			forward = 1.0
			speed = walk_speed * _spectator_ctrl.get_speed_multiplier()
			var spec_fence = _compute_fence_avoidance()
			if abs(spec_fence) > 0.05:
				turn = spec_fence
			return {"turn": clamp(turn, -1.0, 1.0), "forward": clamp(forward, -1.0, 1.0), "speed": speed}
		elif _spectator_ctrl.is_posing_phase():
			if _spectator_ctrl.consume_display_trigger():
				current_state = State.FISHING_STRIKE
				_state_timer = _spectator_ctrl.get_display_duration()
			else:
				current_state = State.IDLE_BASKING
				_state_timer = maxf(_state_timer, 0.5)
			_observe_look_angle = _spectator_ctrl.get_head_look_factor(self)
			turn = _spectator_ctrl.get_showcase_turn(self)
			return {"turn": clamp(turn, -1.0, 1.0), "forward": 0.0, "speed": walk_speed}

	match current_state:
		State.PATROL_RIVERBANK:
			speed = walk_speed
			var dist = Vector2(global_position.x - _current_waypoint.x, global_position.z - _current_waypoint.z).length()
			if dist < 2.6:
				var roll = randf()
				if roll < 0.22:
					current_state = State.FISHING_STRIKE
					_state_timer = 3.5
				elif roll < 0.60:
					current_state = State.IDLE_BASKING
					_state_timer = randf_range(3.5, 7.5)
				else:
					_pick_new_patrol_waypoint()
			else:
				turn = _steer_towards(_current_waypoint)
				forward = 1.0

		State.IDLE_BASKING:
			forward = 0.0
			turn = 0.0
			_observe_look_angle = sin(_time_accum * 0.6) * 0.6
			if _state_timer <= 0.0:
				current_state = State.PATROL_RIVERBANK
				_pick_new_patrol_waypoint()

		State.SNIFF_SHORE:
			if is_instance_valid(current_food_target):
				turn = _steer_towards(current_food_target.global_position) * 1.3
				forward = 0.35
				speed = walk_speed * 0.7
			else:
				current_state = State.PATROL_RIVERBANK
				_pick_new_patrol_waypoint()

		State.PURSUE_FISH:
			if is_instance_valid(current_food_target):
				speed = run_speed
				var dist = Vector2(global_position.x - current_food_target.global_position.x, global_position.z - current_food_target.global_position.z).length()
				if dist <= eat_distance:
					current_state = State.EAT_CATCH
					_state_timer = 3.8
					if current_food_target.has_method("consume"):
						current_food_target.consume()
					else:
						current_food_target.queue_free()
					current_food_target = null
				else:
					var target_pos = current_food_target.global_position
					if _detour_timer > 0.0: target_pos = _obstacle_detour_waypoint
					turn = _steer_towards(target_pos) * 1.4
					forward = 1.0
			else:
				current_state = State.IDLE_BASKING
				_state_timer = 2.5

		State.EAT_CATCH:
			forward = 0.0
			turn = 0.0
			if _state_timer <= 0.0:
				current_state = State.IDLE_BASKING
				_state_timer = randf_range(3.0, 5.0)

		State.FISHING_STRIKE:
			forward = 0.1
			turn = 0.0
			if _state_timer <= 0.0:
				current_state = State.IDLE_BASKING
				_state_timer = randf_range(2.5, 4.0)

	var fence_steer = _compute_fence_avoidance()
	if abs(fence_steer) > 0.05:
		turn = fence_steer

	return {"turn": clamp(turn, -1.0, 1.0), "forward": clamp(forward, -1.0, 1.0), "speed": speed}

func _handle_animation_clips() -> void:
	var real_h_speed := Vector2(velocity.x, velocity.z).length()
	match current_state:
		State.PATROL_RIVERBANK:
			if real_h_speed < 0.05:
				_play_anim("Espino_Idle", 0.3, 0.85)
			else:
				var synced := clampf(real_h_speed / maxf(stride_speed_ratio, 0.01), 0.4, walk_anim_speed * 1.25)
				_play_anim("Espino_Caminar", 0.3, synced)
		State.IDLE_BASKING:
			_play_anim("Espino_Idle", 0.4, 0.85)
		State.SNIFF_SHORE:
			_play_anim("Espino_Buscar_Comida", 0.3, 0.95)
		State.PURSUE_FISH:
			if real_h_speed < 0.05:
				_play_anim("Espino_Idle", 0.25, 0.9)
			else:
				var synced := clampf(real_h_speed / maxf(run_stride_ratio, 0.01), 0.55, run_anim_speed * 1.25)
				_play_anim("Espino_Caminar", 0.25, synced)
		State.EAT_CATCH:
			_play_anim("Espino_Comer", 0.2, 1.0)
		State.FISHING_STRIKE:
			_play_anim("Espino_Pescar", 0.2, 1.15)

func _process(delta: float) -> void:
	_time_accum += delta

	var target_turn = 0.0
	if current_state == State.PATROL_RIVERBANK or current_state == State.PURSUE_FISH:
		var to_wp = (_current_waypoint - global_position).normalized()
		var local_wp = global_transform.basis.inverse() * to_wp
		target_turn = clampf(-local_wp.x, -1.0, 1.0)
	elif current_state == State.IDLE_BASKING:
		target_turn = _observe_look_angle

	if _spectator_ctrl.wants_head_look() and current_state in [State.PATROL_RIVERBANK, State.IDLE_BASKING]:
		target_turn = _spectator_ctrl.get_head_look_factor(self)

	_turn_factor = lerpf(_turn_factor, target_turn, clampf(delta * 3.8, 0.0, 1.0))

	var jaw_mode: int = DinoJawController.Mode.CLOSED
	if current_state == State.EAT_CATCH:
		jaw_mode = DinoJawController.Mode.EAT
	elif current_state == State.FISHING_STRIKE:
		jaw_mode = DinoJawController.Mode.ROAR
	_jaw_ctrl.update(delta, jaw_mode, _anim_player)

func _apply_procedural_overlay() -> void:
	if not _skeleton:
		return
	_jaw_ctrl.apply()
	var is_action := (current_state in [State.EAT_CATCH, State.FISHING_STRIKE, State.SNIFF_SHORE])
	var head_w := 0.10 if is_action else 0.55
	var body_w := 0.0 if is_action else 0.45
	var tail_w := 0.15 if is_action else 0.45

	var yaw_rad = _turn_factor * deg_to_rad(head_yaw_max) * head_w
	var slope_comp = -_current_slope_pitch * slope_head_compensate_ratio * head_w
	_apply_bone_rotation(_bone_head, _head_rest_q, slope_comp, yaw_rad)
	_apply_bone_rotation(_bone_neck_2, _neck_2_rest_q, slope_comp * 0.7, yaw_rad * 0.7)
	_apply_bone_rotation(_bone_neck_1, _neck_1_rest_q, slope_comp * 0.4, yaw_rad * 0.4)

	if body_w > 0.01:
		var bank_roll = -_turn_factor * deg_to_rad(bank_roll_max) * body_w
		_apply_bone_rotation(_bone_chest, _chest_rest_q, 0.0, _turn_factor * deg_to_rad(chest_yaw_max) * body_w, bank_roll)
		_apply_bone_rotation(_bone_spine, _spine_rest_q, 0.0, _turn_factor * deg_to_rad(spine_yaw_max) * body_w, bank_roll * 0.5)

	if tail_w > 0.01:
		var is_walking = (_anim_player and "Caminar" in _anim_player.current_animation)
		var sway_mult = (1.1 if is_walking else 0.65) * tail_w
		var wave_1 = sin(_time_accum * tail_sway_speed) * deg_to_rad(tail_sway_deg * sway_mult)
		var wave_2 = sin(_time_accum * tail_sway_speed - 0.5) * deg_to_rad(tail_sway_deg * 1.15 * sway_mult)
		var wave_3 = sin(_time_accum * tail_sway_speed - 1.0) * deg_to_rad(tail_sway_deg * 1.3 * sway_mult)
		var wave_4 = sin(_time_accum * tail_sway_speed - 1.5) * deg_to_rad(tail_sway_deg * 1.5 * sway_mult)
		var wave_5 = sin(_time_accum * tail_sway_speed - 2.0) * deg_to_rad(tail_sway_deg * 1.7 * sway_mult)
		var turn_drag = -_turn_factor * deg_to_rad(tail_counterweight_deg) * tail_w

		var slope_tail_pitch = -_current_slope_pitch * slope_tail_balance_ratio * tail_w
		_apply_tail_rotation(_bone_tail_1, _tail_1_rest_q, slope_tail_pitch * 0.4, wave_1 + turn_drag * 0.3)
		_apply_tail_rotation(_bone_tail_2, _tail_2_rest_q, slope_tail_pitch * 0.6, wave_2 + turn_drag * 0.5)
		_apply_tail_rotation(_bone_tail_3, _tail_3_rest_q, slope_tail_pitch * 0.9, wave_3 + turn_drag * 0.8)
		_apply_tail_rotation(_bone_tail_4, _tail_4_rest_q, slope_tail_pitch * 1.2, wave_4 + turn_drag * 1.1)
		_apply_tail_rotation(_bone_tail_5, _tail_5_rest_q, slope_tail_pitch * 1.5, wave_5 + turn_drag * 1.4)

func _apply_bone_rotation(bone_idx: int, _rest_q: Quaternion, pitch_rad: float, yaw_rad: float, roll_rad: float = 0.0) -> void:
	if bone_idx < 0: return
	var cur_q = _skeleton.get_bone_pose_rotation(bone_idx)
	var inv_b := (global_transform.basis.inverse() * _skeleton.global_transform.basis * _skeleton.get_bone_global_rest(bone_idx).basis).orthonormalized().transposed()
	var q_pitch = Quaternion((inv_b * Vector3.RIGHT).normalized(), pitch_rad)
	var q_yaw = Quaternion((inv_b * Vector3.UP).normalized(), yaw_rad)
	var q_roll = Quaternion((inv_b * Vector3.FORWARD).normalized(), roll_rad)
	_skeleton.set_bone_pose_rotation(bone_idx, cur_q * (q_pitch * q_roll * q_yaw))

func _apply_tail_rotation(bone_idx: int, _rest_q: Quaternion, pitch_rad: float, yaw_rad: float) -> void:
	if bone_idx < 0: return
	var cur_q = _skeleton.get_bone_pose_rotation(bone_idx)
	var inv_b := (global_transform.basis.inverse() * _skeleton.global_transform.basis * _skeleton.get_bone_global_rest(bone_idx).basis).orthonormalized().transposed()
	var q_pitch = Quaternion((inv_b * Vector3.RIGHT).normalized(), pitch_rad)
	var q_yaw = Quaternion((inv_b * Vector3.UP).normalized(), yaw_rad)
	_skeleton.set_bone_pose_rotation(bone_idx, cur_q * (q_pitch * q_yaw))

func _update_surface_slope(delta: float) -> void:
	_slope_probe_timer -= delta
	if _slope_probe_timer > 0.0:
		var b_skip = clampf(delta * slope_smooth_speed, 0.0, 1.0)
		_current_slope_pitch = lerp_angle(_current_slope_pitch, _target_slope_pitch, b_skip)
		_current_slope_roll = lerp_angle(_current_slope_roll, _target_slope_roll, b_skip)
		return
	_slope_probe_timer = 0.15 + randf() * 0.04
	var space_state = get_world_3d().direct_space_state
	if not space_state: return

	var fwd = -global_transform.basis.z
	var right = global_transform.basis.x

	var p_center = global_position
	var p_front = p_center + fwd * probe_forward_dist
	var p_rear = p_center - fwd * probe_forward_dist
	var p_left = p_center - right * probe_side_dist
	var p_right = p_center + right * probe_side_dist

	var hit_front = _cast_probe(space_state, p_front)
	var hit_rear = _cast_probe(space_state, p_rear)
	var hit_left = _cast_probe(space_state, p_left)
	var hit_right = _cast_probe(space_state, p_right)

	var target_pitch = 0.0
	var target_roll = 0.0

	if hit_front.has_hit and hit_rear.has_hit:
		var delta_y = hit_front.pos.y - hit_rear.pos.y
		target_pitch = atan2(delta_y, probe_forward_dist * 2.0)
	elif is_on_floor():
		var fn = get_floor_normal()
		var lfn = global_transform.basis.inverse() * fn
		target_pitch = atan2(lfn.z, lfn.y)

	if hit_left.has_hit and hit_right.has_hit:
		var delta_roll_y = hit_right.pos.y - hit_left.pos.y
		target_roll = -atan2(delta_roll_y, probe_side_dist * 2.0)
	elif is_on_floor():
		var fn = get_floor_normal()
		var lfn = global_transform.basis.inverse() * fn
		target_roll = atan2(-lfn.x, lfn.y)

	target_pitch = clampf(target_pitch, -deg_to_rad(max_slope_pitch_deg), deg_to_rad(max_slope_pitch_deg))
	target_roll = clampf(target_roll, -deg_to_rad(max_slope_roll_deg), deg_to_rad(max_slope_roll_deg))

	var blend = clampf(delta * slope_smooth_speed, 0.0, 1.0)
	_target_slope_pitch = target_pitch
	_target_slope_roll = target_roll
	_current_slope_pitch = lerp_angle(_current_slope_pitch, target_pitch, blend)
	_current_slope_roll = lerp_angle(_current_slope_roll, target_roll, blend)

func _cast_probe(space_state: PhysicsDirectSpaceState3D, pos: Vector3) -> Dictionary:
	var from = Vector3(pos.x, global_position.y + 2.0, pos.z)
	var to = Vector3(pos.x, global_position.y - 3.0, pos.z)
	var query = PhysicsRayQueryParameters3D.create(from, to, 1)
	query.exclude = [get_rid()]
	var res = space_state.intersect_ray(query)
	if res.size() > 0:
		return {"has_hit": true, "pos": res.position, "normal": res.normal}
	return {"has_hit": false, "pos": pos, "normal": Vector3.UP}

func _trigger_terrain_obstacle_turn(col_normal: Vector3, _col_point: Vector3, is_stuck: bool = false) -> void:
	if _terrain_collision_cooldown > 0.0 and not is_stuck: return
	_terrain_collision_cooldown = 1.5

	var fwd = -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()

	var norm = col_normal
	norm.y = 0.0
	norm = norm.normalized()

	var turn_left = fwd.cross(norm).y > 0.0
	var detour_dir = norm.cross(Vector3.UP if turn_left else Vector3.DOWN).normalized()
	_obstacle_detour_waypoint = global_position + detour_dir * 5.0
	_detour_timer = 2.0

func _steer_towards(target_pos: Vector3) -> float:
	var to_target = (target_pos - global_position)
	to_target.y = 0.0
	var local_dir = global_transform.basis.inverse() * to_target.normalized()
	return clamp(-local_dir.x * 2.2, -1.0, 1.0)

func _compute_fence_avoidance() -> float:
	if current_state == State.PURSUE_FISH or current_state == State.EAT_CATCH:
		return 0.0
	var local_pos = _to_habitat_local(global_position)
	var fwd = -global_transform.basis.z
	var hab = _get_habitat_node()
	if hab:
		fwd = hab.global_transform.basis.inverse() * fwd
	var needs_avoid = false
	if (local_pos.x > paddock_bounds_max.x - 2.5 and fwd.x > 0.0) or (local_pos.x < paddock_bounds_min.x + 2.5 and fwd.x < 0.0):
		needs_avoid = true
	if (local_pos.z > paddock_bounds_max.y - 2.5 and fwd.z > 0.0) or (local_pos.z < paddock_bounds_min.y + 2.5 and fwd.z < 0.0):
		needs_avoid = true
	if needs_avoid:
		return _steer_towards(_get_habitat_center())
	return 0.0

func _to_habitat_local(pos: Vector3) -> Vector3:
	var hab = _get_habitat_node()
	return hab.to_local(pos) if hab else pos

func _get_habitat_center() -> Vector3:
	var hab = _get_habitat_node()
	return hab.global_position if hab else Vector3.ZERO

func _get_habitat_node() -> Node3D:
	var p = get_parent()
	while p:
		if p is Node3D and (p.name.begins_with("Habitat") or p == get_tree().current_scene):
			return p as Node3D
		p = p.get_parent()
	return null

func _pick_new_patrol_waypoint() -> void:
	var lx = randf_range(paddock_bounds_min.x + 2.5, paddock_bounds_max.x - 2.5)
	var lz = randf_range(paddock_bounds_min.y + 2.5, paddock_bounds_max.y - 2.5)
	var hab = _get_habitat_node()
	if hab:
		_current_waypoint = hab.to_global(Vector3(lx, 0.0, lz))
	else:
		_current_waypoint = Vector3(lx, 0.0, lz)
	_current_waypoint.y = global_position.y

func get_brain_state_name() -> String:
	match current_state:
		State.PATROL_RIVERBANK: return "PATRULLA DE RIBERA Y AGUA"
		State.IDLE_BASKING: return "REPOSO AL SOL / VIGILANCIA"
		State.SNIFF_SHORE: return "RASTREO OLFATIVO DE PECES"
		State.PURSUE_FISH: return "ACECHO HACIA ESTANQUE DE PECES"
		State.EAT_CATCH: return "DEVORANDO PESCADO"
		State.FISHING_STRIKE: return "MORDISCO DE PESCA RÁPIDO"
	return "DESCONOCIDO"
