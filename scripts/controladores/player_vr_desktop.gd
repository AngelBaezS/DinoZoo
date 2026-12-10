extends CharacterBody3D
class_name PlayerVRDesktop

## ====================================================================
## CONTROLES DEL JUGADOR - MODO TERRESTRE, VUELO CREATIVO Y ALIMENTACIÓN
## ====================================================================

const FOOD_MEAT_SCENE: PackedScene = preload("res://entidades/dinosaurios/dino_food.tscn")
const FOOD_GRASS_SCENE: PackedScene = preload("res://entidades/dinosaurios/dino_food_grass.tscn")

## Parámetros Terrestres (Cero resbalamiento en el suelo + subida automática de escalones)
@export_group("Movimiento Terrestre")
@export var walk_speed: float = 8.0
@export var sprint_speed: float = 16.0
@export var jump_velocity: float = 10
@export var acceleration: float = 60.0
@export var friction: float = 80.0  # Deceleración inmediata al soltar teclas
@export var gravity: float = 24.0
@export var max_step_height: float = 0.48
@export var max_slope_deg: float = 52.0

## Parámetros Vuelo Creativo / Sandbox (Minecraft Style)
@export_group("Vuelo Creativo / Sandbox")
@export var fly_speed: float = 14.0
@export var fly_sprint_speed: float = 35.0
@export var fly_vertical_speed: float = 10.0
@export var fly_vertical_sprint_speed: float = 22.0
@export var fly_acceleration: float = 50.0
@export var fly_friction: float = 40.0

## Parámetros de Alimentación (Recoger de contenedores y lanzar con F)
@export_group("Lanzamiento de Comida")
@export var allow_desktop_direct_spawn: bool = false
@export var desktop_pickup_range: float = 3.6
@export var throw_speed: float = 18.0
@export var throw_arc_up: float = 5.4
@export var throw_cooldown: float = 0.22
@export var max_active_thrown_food: int = 24

## Controles de mouse / Vista
@export_group("Cámara")
@export var mouse_sensitivity: float = 0.0025
@export var min_pitch: float = -1.5   # Permite mirar casi vertical hacia abajo al volar sobre hábitats
@export var max_pitch: float = 1.5

## Controles VR (Meta Quest 3S / Touch Plus)
@export_group("Controles VR")
@export var vr_snap_turn_enabled: bool = true
@export var vr_snap_turn_angle_deg: float = 45.0
@export var vr_smooth_turn_speed_deg: float = 135.0
@export var vr_stick_deadzone: float = 0.20
@export var vr_grip_sprint_threshold: float = 0.55
@export var vr_reset_hold_seconds: float = 2.0
@export_range(0.8, 1.5, 0.05) var vr_render_scale: float = 1.25

## Nodos
@onready var xr_origin: XROrigin3D = get_node_or_null("XROrigin3D")
@onready var camera: Camera3D = get_node_or_null("XROrigin3D/XRCamera3D")
@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D")
@onready var left_hand: XRController3D = get_node_or_null("XROrigin3D/LeftHand")
@onready var right_hand: XRController3D = get_node_or_null("XROrigin3D/RightHand")
@onready var left_hand_model: Node = get_node_or_null("XROrigin3D/LeftHand/LeftHandModel")
@onready var right_hand_model: Node = get_node_or_null("XROrigin3D/RightHand/RightHandModel")
@onready var left_food_ctrl: Node = get_node_or_null("XROrigin3D/LeftHand/FoodController")
@onready var right_food_ctrl: Node = get_node_or_null("XROrigin3D/RightHand/FoodController")
@onready var wrist_guide: Node3D = get_node_or_null("XROrigin3D/LeftHand/WristGuide")
@onready var vr_reset_label: Label3D = get_node_or_null("XROrigin3D/LeftHand/ResetProgressLabel")

## UI / HUD
@onready var hud: CanvasLayer = get_node_or_null("HUD")
@onready var fps_dot: Panel = get_node_or_null("HUD/FPSAnchor/FPSDot")
@onready var fps_value_label: Label = get_node_or_null("HUD/FPSAnchor/FPSValue")
@onready var crosshair: Control = get_node_or_null("HUD/Crosshair")
@onready var slot_meat: PanelContainer = get_node_or_null("HUD/FoodHotbarAnchor/HotbarRow/SlotMeat")
@onready var slot_grass: PanelContainer = get_node_or_null("HUD/FoodHotbarAnchor/HotbarRow/SlotGrass")
@onready var key_meat: PanelContainer = get_node_or_null("HUD/FoodHotbarAnchor/HotbarRow/SlotMeat/Row/KeyBadge")
@onready var key_grass: PanelContainer = get_node_or_null("HUD/FoodHotbarAnchor/HotbarRow/SlotGrass/Row/KeyBadge")
@onready var throw_action: PanelContainer = get_node_or_null("HUD/FoodHotbarAnchor/HotbarRow/ThrowAction")
@onready var key_throw: PanelContainer = get_node_or_null("HUD/FoodHotbarAnchor/HotbarRow/ThrowAction/Row/KeyBadge")
@onready var throw_hint_label: Label = get_node_or_null("HUD/FoodHotbarAnchor/HotbarRow/ThrowAction/Row/ThrowHint")
var _perf_timer: float = 0.0

## Estados
var is_mouse_captured: bool = false
var is_vr_active: bool = false
var is_flying: bool = false
var is_noclip: bool = false

## Estado de comida seleccionada ("meat" = tecla 1, "grass" = tecla 2)
var selected_food_type: String = DinoFood.DIET_MEAT
var _desktop_held_food: DinoFood = null
var _throw_cd_timer: float = 0.0
var _throw_feedback_timer: float = 0.0
var _throw_feedback_msg: String = ""
var _thrown_food_queue: Array[DinoFood] = []

var _style_meat_active: StyleBoxFlat
var _style_grass_active: StyleBoxFlat
var _style_slot_inactive: StyleBoxFlat
var _style_key_meat: StyleBoxFlat
var _style_key_grass: StyleBoxFlat
var _style_key_idle: StyleBoxFlat
var _style_fps_dot: StyleBoxFlat

## Detección de doble toque de espacio (Minecraft)
const DOUBLE_TAP_TIME: float = 0.35
var _last_space_press_time: float = -1.0
var _original_collision_mask: int = 1

## Estado VR Meta Quest 3S
var _spawn_position: Vector3 = Vector3.ZERO
var _spawn_rotation_y: float = 0.0
var _vr_snap_ready: bool = true
var _vr_sprint_latched: bool = false
var _vr_jump_queued: bool = false
var _vr_x_button_down: bool = false
var _vr_x_hold_timer: float = 0.0
var _vr_x_reset_triggered: bool = false
var _vr_x_last_tick_sec: int = 0

## Pasos del jugador
var _footstep_player: AudioStreamPlayer = null
var _footstep_streams: Array[AudioStream] = []
var _footstep_dist: float = 0.0

func _ready() -> void:
	_original_collision_mask = collision_mask
	_spawn_position = global_position
	_spawn_rotation_y = global_rotation.y
	if vr_reset_label:
		vr_reset_label.visible = false

	# Asegurar que la cámara de primera persona esté activa
	if camera:
		camera.current = true
		camera.make_current()

	# Configuración de física del suelo para máxima adherencia y rampas/escaleras fluidas
	floor_stop_on_slope = true
	floor_constant_speed = true
	floor_max_angle = deg_to_rad(max_slope_deg)
	floor_snap_length = 0.55
	up_direction = Vector3.UP

	# Estilos dinámicos de la barra de comida
	_init_hotbar_styles()

	# Intentar inicializar OpenXR si hay hardware VR disponible
	_init_openxr()

	# Conectar botones de controladores VR si existen
	_setup_vr_controllers()
	_setup_footstep_audio()

	_update_perf_label()
	_update_food_hotbar(false, false)

func _make_pill_style(bg: Color, border: Color, border_w: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.content_margin_left = 12.0
	s.content_margin_right = 12.0
	s.content_margin_top = 6.0
	s.content_margin_bottom = 6.0
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(18)
	if border_w > 1:
		s.shadow_color = Color(0.0, 0.0, 0.0, 0.25)
		s.shadow_size = 4
	return s

func _make_key_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.content_margin_left = 6.0
	s.content_margin_right = 6.0
	s.content_margin_top = 2.0
	s.content_margin_bottom = 2.0
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(6)
	return s

func _init_hotbar_styles() -> void:
	_style_meat_active = _make_pill_style(Color(0.95, 0.32, 0.24, 0.20), Color(1.0, 0.52, 0.38, 0.92), 2)
	_style_grass_active = _make_pill_style(Color(0.24, 0.85, 0.42, 0.20), Color(0.45, 0.96, 0.55, 0.92), 2)
	_style_slot_inactive = _make_pill_style(Color(0.0, 0.0, 0.0, 0.0), Color(1.0, 1.0, 1.0, 0.24), 1)

	_style_key_meat = _make_key_style(Color(1.0, 0.46, 0.34, 0.32), Color(1.0, 0.62, 0.48, 0.95))
	_style_key_grass = _make_key_style(Color(0.36, 0.92, 0.52, 0.30), Color(0.52, 1.0, 0.62, 0.95))
	_style_key_idle = _make_key_style(Color(1.0, 1.0, 1.0, 0.08), Color(1.0, 1.0, 1.0, 0.42))

	_style_fps_dot = StyleBoxFlat.new()
	_style_fps_dot.bg_color = Color(0.32, 0.96, 0.58, 1.0)
	_style_fps_dot.set_corner_radius_all(4)
	_style_fps_dot.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	_style_fps_dot.shadow_size = 3
	if fps_dot:
		fps_dot.add_theme_stylebox_override("panel", _style_fps_dot)

func _init_openxr() -> void:
	var xr_interface: XRInterface = XRServer.find_interface("OpenXR")
	if xr_interface:
		var oxr: OpenXRInterface = xr_interface as OpenXRInterface
		if oxr:
			oxr.render_target_size_multiplier = clampf(vr_render_scale, 0.8, 1.5)
		var initialized: bool = xr_interface.is_initialized()
		if not initialized:
			initialized = xr_interface.initialize()
		if initialized:
			is_vr_active = true
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			get_viewport().use_xr = true
			get_viewport().msaa_3d = Viewport.MSAA_4X
			if oxr:
				oxr.render_target_size_multiplier = clampf(vr_render_scale, 0.8, 1.5)
				var rates: Array = oxr.get_available_display_refresh_rates()
				if rates.has(72.0):
					oxr.set_display_refresh_rate(72.0)
			if camera:
				# En OpenXR el visor HMD posiciona y rota la cámara dentro de XROrigin3D
				camera.position = Vector3.ZERO
				camera.rotation = Vector3.ZERO
			if hud:
				hud.visible = false
			_sync_vr_hand_visibility()
			print("[PlayerVR] Sesión OpenXR activa (Meta Quest 3S listo).")
			return
	is_vr_active = false
	_sync_vr_hand_visibility()
	print("[PlayerVR] Modo Escritorio activo (WASD + Mouse). [F] Agarrar comida de contenedores y lanzar | [Doble Espacio/G] Volar.")

## Sincroniza visibilidad/proceso de manos Low-Poly (top_level=true) y controladores de comida
func _sync_vr_hand_visibility() -> void:
	var vr: bool = is_vr_active
	if left_hand:
		left_hand.visible = vr
	if right_hand:
		right_hand.visible = vr
	for hand_model in [left_hand_model, right_hand_model]:
		if hand_model:
			hand_model.visible = vr
			hand_model.set_physics_process(vr)
			hand_model.set_process(vr)
	for fc in [left_food_ctrl, right_food_ctrl]:
		if fc and fc.has_method("set_active"):
			fc.set_active(vr)
	if wrist_guide:
		wrist_guide.visible = false
	if vr_reset_label and not vr:
		vr_reset_label.visible = false
	if not vr:
		_vr_x_button_down = false
		_vr_x_hold_timer = 0.0
		_vr_x_reset_triggered = false
		_vr_x_last_tick_sec = 0
		_vr_jump_queued = false

## Permite alternar modo VR en pruebas automatizadas sin visor físico conectado
func set_vr_active_for_test(active: bool) -> void:
	is_vr_active = active
	if hud:
		hud.visible = not active
	_sync_vr_hand_visibility()

func _setup_vr_controllers() -> void:
	if left_hand and not left_hand.button_pressed.is_connected(_on_vr_left_button_pressed):
		left_hand.button_pressed.connect(_on_vr_left_button_pressed)
	if left_hand and not left_hand.button_released.is_connected(_on_vr_left_button_released):
		left_hand.button_released.connect(_on_vr_left_button_released)
	if right_hand and not right_hand.button_pressed.is_connected(_on_vr_right_button_pressed):
		right_hand.button_pressed.connect(_on_vr_right_button_pressed)

func _on_vr_left_button_pressed(button_name: String) -> void:
	if not is_vr_active:
		return
	if button_name == "primary_click":
		_vr_sprint_latched = not _vr_sprint_latched
		_trigger_vr_haptic(left_hand, 0.35, 0.05)
	elif button_name == "menu_button":
		if wrist_guide:
			wrist_guide.visible = not wrist_guide.visible
		_trigger_vr_haptic(left_hand, 0.30, 0.04)
	elif button_name == "ax_button":
		_vr_x_button_down = true

func _on_vr_left_button_released(button_name: String) -> void:
	if button_name == "ax_button":
		_vr_x_button_down = false

func _on_vr_right_button_pressed(button_name: String) -> void:
	if not is_vr_active:
		return
	if button_name == "primary_click":
		toggle_fly()
		_trigger_vr_haptic(right_hand, 0.45, 0.06)
	elif button_name == "ax_button":
		_vr_jump_queued = true

func _trigger_vr_haptic(controller: XRController3D, amplitude: float, duration: float) -> void:
	if controller == null or not is_inside_tree():
		return
	var xr_iface: XRInterface = XRServer.find_interface("OpenXR")
	if xr_iface == null or not xr_iface.is_initialized():
		return
	controller.trigger_haptic_pulse("haptic", 0.0, clampf(amplitude, 0.0, 1.0), maxf(duration, 0.01), 0.0)

func _unhandled_input(event: InputEvent) -> void:
	# Clic con el mouse para capturar el cursor (solo Escritorio)
	if not is_vr_active and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_capture_mouse()

	# Tecla ESC para liberar el cursor
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_release_mouse()

	# Tecla H para alternar visibilidad del HUD
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H:
		toggle_hud()

	# Selección / interacción con comida en contenedores
	if event is InputEventKey and event.pressed and not event.echo:
		if allow_desktop_direct_spawn and (event.keycode == KEY_1 or event.keycode == KEY_KP_1):
			select_food(DinoFood.DIET_MEAT)
		elif allow_desktop_direct_spawn and (event.keycode == KEY_2 or event.keycode == KEY_KP_2):
			select_food(DinoFood.DIET_GRASS)
		elif event.keycode == KEY_F:
			handle_desktop_food_action()
		elif event.keycode == KEY_G:
			toggle_fly()

	# Tecla V para alternar noclip (atravesar barreras / vallas)
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		toggle_noclip()

	# Doble pulsación de Espacio tipo Minecraft para alternar vuelo
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		var current_time = Time.get_ticks_msec() / 1000.0
		if current_time - _last_space_press_time <= DOUBLE_TAP_TIME:
			toggle_fly()
			_last_space_press_time = -1.0
		else:
			_last_space_press_time = current_time

	# Rueda del ratón para ajustar velocidad de vuelo al estar volando
	if event is InputEventMouseButton and event.pressed and is_flying:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			fly_speed = clamp(fly_speed + 2.0, 6.0, 60.0)
			fly_sprint_speed = fly_speed * 2.5
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			fly_speed = clamp(fly_speed - 2.0, 6.0, 60.0)
			fly_sprint_speed = fly_speed * 2.5

	# Movimiento de cámara con el mouse cuando está capturado (solo Escritorio)
	if not is_vr_active and is_mouse_captured and event is InputEventMouseMotion:
		# Rotación horizontal (Yaw) sobre el cuerpo del jugador
		rotate_y(-event.relative.x * mouse_sensitivity)

		# Rotación vertical (Pitch) sobre la cámara
		if camera:
			camera.rotate_x(-event.relative.y * mouse_sensitivity)
			camera.rotation.x = clamp(camera.rotation.x, min_pitch, max_pitch)

## ====================================================================
## SISTEMA DE SELECCIÓN Y LANZAMIENTO DE COMIDA
## ====================================================================

func handle_desktop_food_action() -> DinoFood:
	if _throw_cd_timer > 0.0:
		return null
	if allow_desktop_direct_spawn:
		return throw_selected_food()

	if is_instance_valid(_desktop_held_food):
		return _throw_desktop_held_food()

	var world_parent: Node = get_parent() if get_parent() else get_tree().current_scene
	var grabbed: DinoFood = null

	var cont := _find_nearest_food_container(desktop_pickup_range)
	if cont != null:
		grabbed = cont.take_top_food(world_parent)

	if grabbed == null:
		grabbed = _find_nearest_grabbable_world_food(2.8)

	if grabbed == null:
		_throw_feedback_msg = "Acércate a un contenedor"
		_throw_feedback_timer = 1.4
		_update_food_hotbar(false, true)
		return null

	_throw_cd_timer = throw_cooldown

	register_spawned_food(grabbed)
	_desktop_held_food = grabbed
	selected_food_type = grabbed.food_type
	var hscale: float = 0.44 if grabbed.food_type == DinoFood.DIET_GRASS else 0.72
	grabbed.set_held(true, self, hscale)
	_sync_desktop_held_food()
	_throw_feedback_msg = ""
	_throw_feedback_timer = 0.0
	_update_food_hotbar(false, true)
	return grabbed


func _throw_desktop_held_food() -> DinoFood:
	var food := _desktop_held_food
	_desktop_held_food = null
	if not is_instance_valid(food):
		return null

	_throw_cd_timer = throw_cooldown
	var origin_basis: Basis = camera.global_transform.basis if is_instance_valid(camera) else global_transform.basis
	var spawn_pos: Vector3 = camera.global_position if is_instance_valid(camera) else (global_position + Vector3(0.0, 1.55, 0.0))
	var aim_forward: Vector3 = (-origin_basis.z).normalized()
	var aim_up: Vector3 = origin_basis.y.normalized()
	var aim_right: Vector3 = origin_basis.x.normalized()

	food.set_held(false, self, 1.0)
	food.global_position = spawn_pos + aim_forward * 1.15 - aim_up * 0.14 + aim_right * 0.18
	var player_vel_bonus: Vector3 = Vector3(velocity.x, maxf(0.0, velocity.y), velocity.z) * 0.35
	food.linear_velocity = aim_forward * throw_speed + Vector3.UP * throw_arc_up + player_vel_bonus
	food.angular_velocity = Vector3(
		randf_range(-5.5, 5.5),
		randf_range(-4.0, 4.0),
		randf_range(-5.5, 5.5)
	)
	_throw_feedback_msg = "Carne lanzada" if food.food_type == DinoFood.DIET_MEAT else "Pasto lanzado"
	_throw_feedback_timer = 0.85
	_update_food_hotbar(true, true)
	return food


func _sync_desktop_held_food() -> void:
	if not is_instance_valid(_desktop_held_food) or not is_instance_valid(camera):
		return
	var cam_xf := camera.global_transform
	var target_pos := cam_xf.origin - cam_xf.basis.z * 0.82 - cam_xf.basis.y * 0.24 + cam_xf.basis.x * 0.34
	var cur_scale := _desktop_held_food.scale
	_desktop_held_food.global_position = target_pos
	_desktop_held_food.global_basis = cam_xf.basis.orthonormalized().scaled(cur_scale)


func _find_nearest_food_container(max_dist: float) -> ContenedorComida:
	if not is_inside_tree():
		return null
	var origin: Vector3 = camera.global_position if is_instance_valid(camera) else global_position
	var best: ContenedorComida = null
	var best_d2: float = max_dist * max_dist
	for node in get_tree().get_nodes_in_group("food_containers"):
		var cont := node as ContenedorComida
		if not is_instance_valid(cont) or cont.get_available_food_count() <= 0:
			continue
		var d2 := origin.distance_squared_to(cont.global_position + Vector3(0.0, 0.75, 0.0))
		if d2 <= best_d2:
			best_d2 = d2
			best = cont
	return best


func _find_nearest_grabbable_world_food(max_dist: float) -> DinoFood:
	if not is_inside_tree():
		return null
	var origin: Vector3 = camera.global_position if is_instance_valid(camera) else global_position
	var best: DinoFood = null
	var best_d2: float = max_dist * max_dist
	for node in get_tree().get_nodes_in_group("dino_food"):
		var f := node as DinoFood
		if not is_instance_valid(f) or f.is_in_container or not f.is_grabbable_by_hand():
			continue
		var d2 := origin.distance_squared_to(f.global_position)
		if d2 <= best_d2:
			best_d2 = d2
			best = f
	return best


func get_desktop_held_food() -> DinoFood:
	return _desktop_held_food if is_instance_valid(_desktop_held_food) else null


func select_food(food_type: String) -> void:
	if food_type != DinoFood.DIET_MEAT and food_type != DinoFood.DIET_GRASS:
		return
	selected_food_type = food_type
	_throw_feedback_timer = 0.0
	_update_food_hotbar(false, true)

func throw_selected_food() -> DinoFood:
	if _throw_cd_timer > 0.0:
		return null
	_throw_cd_timer = throw_cooldown

	var scene: PackedScene = FOOD_MEAT_SCENE if selected_food_type == DinoFood.DIET_MEAT else FOOD_GRASS_SCENE
	if scene == null:
		return null

	var food := scene.instantiate() as DinoFood
	if food == null:
		return null

	food.food_type = selected_food_type

	# Determinar punto de lanzamiento y dirección desde la cámara (o mano derecha en VR)
	var origin_basis: Basis = global_transform.basis
	var spawn_pos: Vector3 = global_position + Vector3(0.0, 1.55, 0.0)
	if is_vr_active and is_instance_valid(right_hand):
		origin_basis = right_hand.global_transform.basis
		spawn_pos = right_hand.global_position
	elif is_instance_valid(camera):
		origin_basis = camera.global_transform.basis
		spawn_pos = camera.global_position

	var aim_forward: Vector3 = (-origin_basis.z).normalized()
	var aim_up: Vector3 = origin_basis.y.normalized()
	var aim_right: Vector3 = origin_basis.x.normalized()

	var parent_node: Node = get_tree().current_scene if get_tree().current_scene else get_parent()
	if parent_node == null:
		parent_node = get_tree().root
	parent_node.add_child(food)

	# Posición ligeramente al frente y a la derecha para sensación natural de lanzamiento
	food.global_position = spawn_pos + aim_forward * 1.15 - aim_up * 0.14 + aim_right * 0.18

	# Impulso parabólico limpio para cruzar fácilmente las vallas hacia los recintos
	var player_vel_bonus: Vector3 = Vector3(velocity.x, maxf(0.0, velocity.y), velocity.z) * 0.35
	food.linear_velocity = aim_forward * throw_speed + Vector3.UP * throw_arc_up + player_vel_bonus
	food.angular_velocity = Vector3(
		randf_range(-5.5, 5.5),
		randf_range(-4.0, 4.0),
		randf_range(-5.5, 5.5)
	)

	# Limitar cantidad máxima de comida activa simultánea para cuidar FPS
	register_spawned_food(food)

	_throw_feedback_timer = 0.65
	_update_food_hotbar(true, true)
	return food

## Registra comida lanzada o generada en la mano, limpiando las más antiguas sin borrar comida agarrada
func register_spawned_food(food: DinoFood) -> void:
	if not is_instance_valid(food):
		return
	_cleanup_thrown_food_queue()
	if not _thrown_food_queue.has(food):
		_thrown_food_queue.append(food)

	var safety: int = 0
	while _thrown_food_queue.size() > max_active_thrown_food and safety < _thrown_food_queue.size():
		var oldest: DinoFood = _thrown_food_queue.pop_front()
		if not is_instance_valid(oldest):
			continue
		if oldest.is_held or oldest.is_hovering_hand:
			_thrown_food_queue.append(oldest)
			safety += 1
			continue
		oldest.fade_out_and_free()

func _cleanup_thrown_food_queue() -> void:
	var valid_items: Array[DinoFood] = []
	for item in _thrown_food_queue:
		if is_instance_valid(item) and item.is_inside_tree():
			valid_items.append(item)
	_thrown_food_queue = valid_items

func _update_food_hotbar(just_threw: bool = false, animate: bool = false) -> void:
	var holding := is_instance_valid(_desktop_held_food)
	var is_meat := (_desktop_held_food.food_type == DinoFood.DIET_MEAT) if holding else (selected_food_type == DinoFood.DIET_MEAT)
	if slot_meat:
		slot_meat.visible = allow_desktop_direct_spawn
		slot_meat.add_theme_stylebox_override("panel", _style_meat_active if is_meat else _style_slot_inactive)
		slot_meat.modulate = Color(1.0, 1.0, 1.0, 1.0) if is_meat else Color(1.0, 1.0, 1.0, 0.62)
	if key_meat:
		key_meat.add_theme_stylebox_override("panel", _style_key_meat if is_meat else _style_key_idle)

	if slot_grass:
		slot_grass.visible = allow_desktop_direct_spawn
		slot_grass.add_theme_stylebox_override("panel", _style_grass_active if not is_meat else _style_slot_inactive)
		slot_grass.modulate = Color(1.0, 1.0, 1.0, 1.0) if not is_meat else Color(1.0, 1.0, 1.0, 0.62)
	if key_grass:
		key_grass.add_theme_stylebox_override("panel", _style_key_grass if not is_meat else _style_key_idle)

	if throw_hint_label:
		if not allow_desktop_direct_spawn:
			if holding:
				throw_hint_label.text = "Lanzar carne" if is_meat else "Lanzar pasto"
				throw_hint_label.modulate = Color(1.0, 0.72, 0.58) if is_meat else Color(0.58, 1.0, 0.65)
			elif _throw_feedback_timer > 0.0 and _throw_feedback_msg != "":
				throw_hint_label.text = _throw_feedback_msg
				throw_hint_label.modulate = Color(1.0, 0.78, 0.48) if not just_threw else (Color(1.0, 0.72, 0.58) if is_meat else Color(0.58, 1.0, 0.65))
			elif _find_nearest_food_container(desktop_pickup_range) != null:
				throw_hint_label.text = "Agarrar comida del contenedor"
				throw_hint_label.modulate = Color(0.66, 0.98, 0.72)
			else:
				throw_hint_label.text = "Toma comida de un contenedor"
				throw_hint_label.modulate = Color(0.96, 0.98, 1.0, 0.94)
		elif just_threw:
			throw_hint_label.text = "Carne lanzada" if is_meat else "Pasto lanzado"
			throw_hint_label.modulate = Color(1.0, 0.72, 0.58) if is_meat else Color(0.58, 1.0, 0.65)
		else:
			throw_hint_label.text = "Lanzar carne" if is_meat else "Lanzar pasto"
			throw_hint_label.modulate = Color(0.96, 0.98, 1.0, 0.94)

	if key_throw:
		if just_threw or holding:
			key_throw.add_theme_stylebox_override("panel", _style_key_meat if is_meat else _style_key_grass)
		else:
			key_throw.add_theme_stylebox_override("panel", _style_key_idle)

	if animate:
		if just_threw or not allow_desktop_direct_spawn:
			_pop_ui_node(throw_action)
		else:
			_pop_ui_node(slot_meat if is_meat else slot_grass)

func _pop_ui_node(target: Control) -> void:
	if not is_instance_valid(target):
		return
	target.pivot_offset = target.size * 0.5
	target.scale = Vector2(1.07, 1.07)
	var tw := create_tween()
	tw.tween_property(target, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	is_mouse_captured = true

func _release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	is_mouse_captured = false

## Alterna entre modo caminar normal y modo vuelo creativo
func toggle_fly() -> void:
	is_flying = not is_flying
	if is_flying:
		velocity.y = 0.0
		floor_snap_length = 0.0
		print("[PlayerVR] 🕊️ Modo Vuelo Creativo ACTIVADO. Usa [Espacio/E] para subir, [Ctrl/C] para bajar y [Shift] para Turbo.")
	else:
		floor_snap_length = 0.5
		if is_noclip:
			set_noclip(false)
		print("[PlayerVR] 🚶 Modo Terrestre restaurado.")

## Alterna modo fantasma (Noclip)
func toggle_noclip() -> void:
	set_noclip(not is_noclip)

func set_noclip(active: bool) -> void:
	is_noclip = active
	if is_noclip:
		if not is_flying:
			is_flying = true
			floor_snap_length = 0.0
		collision_mask = 0
		if collision_shape:
			collision_shape.disabled = true
		print("[PlayerVR] 👻 Modo Fantasma (Noclip) ACTIVADO. Atraviesa muros y vallas libremente.")
	else:
		collision_mask = _original_collision_mask
		if collision_shape:
			collision_shape.disabled = false
		print("[PlayerVR] 👻 Modo Fantasma desactivado (Colisiones activas).")

## Alterna la visibilidad del panel de ayuda HUD
func toggle_hud() -> void:
	if hud:
		hud.visible = not hud.visible

func _physics_process(delta: float) -> void:
	if _throw_cd_timer > 0.0:
		_throw_cd_timer = maxf(0.0, _throw_cd_timer - delta)
	if _throw_feedback_timer > 0.0:
		_throw_feedback_timer -= delta
		if _throw_feedback_timer <= 0.0:
			_update_food_hotbar(false)

	# Monitor de rendimiento y actualización de prompt contextual de contenedores
	_perf_timer -= delta
	if _perf_timer <= 0.0:
		_perf_timer = 0.20
		_update_perf_label()
		if not is_vr_active and not allow_desktop_direct_spawn:
			_update_food_hotbar(false)

	if not is_vr_active and is_instance_valid(_desktop_held_food):
		_sync_desktop_held_food()

	if is_vr_active:
		_process_vr_turning(delta)
		_process_vr_reset_hold(delta)

	if is_flying:
		_process_flying_physics(delta)
	else:
		_process_ground_physics(delta)

## Gira al jugador alrededor de la posición XZ actual del visor HMD para evitar desplazamiento lateral
func rotate_around_hmd(angle_rad: float) -> void:
	if absf(angle_rad) < 0.0001:
		return
	var pivot_world: Vector3 = camera.global_position if (is_vr_active and camera) else global_position
	var offset: Vector3 = global_position - pivot_world
	offset.y = 0.0
	var rotated_offset: Vector3 = offset.rotated(Vector3.UP, angle_rad)
	global_position.x = pivot_world.x + rotated_offset.x
	global_position.z = pivot_world.z + rotated_offset.z
	rotate_y(angle_rad)

func _process_vr_turning(delta: float) -> void:
	if right_hand == null:
		return
	var r_vec: Vector2 = right_hand.get_vector2("primary")
	if vr_snap_turn_enabled:
		if absf(r_vec.x) >= 0.62:
			if _vr_snap_ready:
				_vr_snap_ready = false
				rotate_around_hmd(-signf(r_vec.x) * deg_to_rad(vr_snap_turn_angle_deg))
		elif absf(r_vec.x) <= 0.28:
			_vr_snap_ready = true
	else:
		if absf(r_vec.x) > vr_stick_deadzone:
			var mag: float = (absf(r_vec.x) - vr_stick_deadzone) / maxf(1.0 - vr_stick_deadzone, 0.01)
			var yaw_step: float = -signf(r_vec.x) * mag * deg_to_rad(vr_smooth_turn_speed_deg) * delta
			rotate_around_hmd(yaw_step)

func _get_combined_move_input() -> Vector2:
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input_dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input_dir.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input_dir.x += 1.0
	if input_dir.length_squared() > 1.0:
		input_dir = input_dir.normalized()

	if is_vr_active and left_hand:
		var vr_vec: Vector2 = left_hand.get_vector2("primary")
		var vr_len: float = vr_vec.length()
		if vr_len > vr_stick_deadzone:
			var scaled_len: float = clampf((vr_len - vr_stick_deadzone) / maxf(1.0 - vr_stick_deadzone, 0.01), 0.0, 1.0)
			var vr_scaled: Vector2 = (vr_vec / vr_len) * scaled_len
			input_dir = Vector2(vr_scaled.x, -vr_scaled.y)

	return input_dir

func _get_move_direction(input_dir: Vector2) -> Vector3:
	if input_dir.length_squared() < 0.0001:
		return Vector3.ZERO
	if not is_vr_active or camera == null:
		return transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)

	var head_fwd: Vector3 = -camera.global_transform.basis.z
	head_fwd.y = 0.0
	if head_fwd.length_squared() < 0.0001:
		head_fwd = -global_transform.basis.z
		head_fwd.y = 0.0
	head_fwd = head_fwd.normalized()
	var head_right: Vector3 = head_fwd.cross(Vector3.UP).normalized()
	return head_right * input_dir.x + head_fwd * (-input_dir.y)

func _is_vr_sprinting() -> bool:
	if not is_vr_active:
		return false
	if _vr_sprint_latched:
		return true
	if left_hand:
		if left_hand.get_float("grip") >= vr_grip_sprint_threshold or left_hand.is_button_pressed("grip_click"):
			return true
	return false

func _consume_vr_jump_pressed() -> bool:
	if not is_vr_active or not _vr_jump_queued:
		return false
	_vr_jump_queued = false
	return true

func _process_vr_reset_hold(delta: float) -> void:
	var x_held: bool = _vr_x_button_down or (left_hand != null and left_hand.is_button_pressed("ax_button"))
	if x_held:
		if _vr_x_reset_triggered:
			return
		_vr_x_hold_timer += delta
		var remaining_sec: int = ceili(maxf(0.0, vr_reset_hold_seconds - _vr_x_hold_timer))
		if vr_reset_label:
			vr_reset_label.visible = (_vr_x_hold_timer >= 0.25)
			vr_reset_label.text = "Volviendo al inicio... %ds" % maxi(remaining_sec, 1)

		var elapsed_sec: int = int(floor(_vr_x_hold_timer))
		if elapsed_sec > _vr_x_last_tick_sec and elapsed_sec < int(ceil(vr_reset_hold_seconds)):
			_vr_x_last_tick_sec = elapsed_sec
			_trigger_vr_haptic(left_hand, 0.22 + 0.12 * float(elapsed_sec), 0.04)

		if _vr_x_hold_timer >= vr_reset_hold_seconds:
			_vr_x_reset_triggered = true
			if vr_reset_label:
				vr_reset_label.visible = false
			reset_to_start()
			_trigger_vr_haptic(left_hand, 0.85, 0.16)
			_trigger_vr_haptic(right_hand, 0.85, 0.16)
	else:
		_vr_x_hold_timer = 0.0
		_vr_x_reset_triggered = false
		_vr_x_last_tick_sec = 0
		if vr_reset_label and vr_reset_label.visible:
			vr_reset_label.visible = false

## Reinicia al jugador a la posición inicial del mapa (útil si queda atorado en VR)
func reset_to_start() -> void:
	if is_noclip:
		set_noclip(false)
	if is_flying:
		is_flying = false
		floor_snap_length = 0.55
	velocity = Vector3.ZERO
	_vr_jump_queued = false

	var hmd_offset := Vector3.ZERO
	if is_vr_active and camera:
		var raw_offset := camera.global_position - global_position
		raw_offset.y = 0.0
		hmd_offset = raw_offset.limit_length(3.0)

	global_position = _spawn_position - hmd_offset
	global_rotation.y = _spawn_rotation_y
	print("[PlayerVR] Posición reiniciada al inicio.")

func _update_perf_label() -> void:
	var fps := Engine.get_frames_per_second()
	if fps_value_label:
		fps_value_label.text = "%d" % fps
	if _style_fps_dot:
		if fps >= 55:
			_style_fps_dot.bg_color = Color(0.32, 0.96, 0.58, 1.0)
		elif fps >= 30:
			_style_fps_dot.bg_color = Color(1.0, 0.82, 0.30, 1.0)
		else:
			_style_fps_dot.bg_color = Color(1.0, 0.40, 0.36, 1.0)

## Lógica física de vuelo creativo estilo Minecraft
func _process_flying_physics(delta: float) -> void:
	_vr_jump_queued = false
	var is_sprinting: bool = Input.is_key_pressed(KEY_SHIFT) or _is_vr_sprinting()
	var current_horiz_speed: float = fly_sprint_speed if is_sprinting else fly_speed
	var current_vert_speed: float = fly_vertical_sprint_speed if is_sprinting else fly_vertical_speed

	# 1. Movimiento horizontal (WASD / Flechas / Stick Izq relativo al visor en VR)
	var input_dir: Vector2 = _get_combined_move_input()
	var direction: Vector3 = _get_move_direction(input_dir)

	if direction != Vector3.ZERO:
		velocity.x = move_toward(velocity.x, direction.x * current_horiz_speed, fly_acceleration * delta)
		velocity.z = move_toward(velocity.z, direction.z * current_horiz_speed, fly_acceleration * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, fly_friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, fly_friction * delta)

	# 2. Movimiento vertical (Espacio/E para Subir, Ctrl/C/Q para Bajar)
	var vert_input: float = 0.0
	if Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_E):
		vert_input += 1.0
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_Q):
		vert_input -= 1.0

	# Soporte VR stick derecho Y para subir/bajar en vuelo creativo
	if is_vr_active and right_hand:
		var r_vec: Vector2 = right_hand.get_vector2("primary")
		if absf(r_vec.y) > vr_stick_deadzone:
			vert_input += signf(r_vec.y) * ((absf(r_vec.y) - vr_stick_deadzone) / maxf(1.0 - vr_stick_deadzone, 0.01))
	vert_input = clampf(vert_input, -1.0, 1.0)

	if vert_input != 0.0:
		velocity.y = move_toward(velocity.y, vert_input * current_vert_speed, fly_acceleration * delta)
	else:
		velocity.y = move_toward(velocity.y, 0.0, fly_friction * delta)

	move_and_slide()

## Lógica física terrestre (Caminar, Correr, Saltar)
func _process_ground_physics(delta: float) -> void:
	# Aplicar gravedad
	if not is_on_floor():
		velocity.y -= gravity * delta

	# Salto con Espacio o botón A en VR
	var vr_jump: bool = _consume_vr_jump_pressed()
	var wants_jump: bool = Input.is_key_pressed(KEY_SPACE) or Input.is_action_just_pressed("ui_accept") or vr_jump
	if is_on_floor() and wants_jump:
		velocity.y = jump_velocity
		if vr_jump:
			_trigger_vr_haptic(right_hand, 0.30, 0.04)

	# Velocidad objetivo (Sprint con Shift / Grip izq / L3)
	var is_sprinting: bool = Input.is_key_pressed(KEY_SHIFT) or _is_vr_sprinting()
	var current_speed: float = sprint_speed if is_sprinting else walk_speed

	# Leer entrada de movimiento (WASD y flechas / Stick Izquierdo VR)
	var input_dir: Vector2 = _get_combined_move_input()
	var direction: Vector3 = _get_move_direction(input_dir)
	step_ground_motion(direction, current_speed, delta)

## Ejecuta un paso físico terrestre con subida automática de escalones/bordillos (sin saltar)
func step_ground_motion(direction: Vector3, current_speed: float, delta: float) -> void:
	if direction != Vector3.ZERO:
		velocity.x = move_toward(velocity.x, direction.x * current_speed, acceleration * delta)
		velocity.z = move_toward(velocity.z, direction.z * current_speed, acceleration * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * delta)

	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	if horiz_vel.length_squared() > 0.01 and velocity.y <= 0.6 and (is_on_floor() or test_move(global_transform, Vector3(0.0, -0.18, 0.0))):
		_try_auto_step_up(horiz_vel * delta)

	move_and_slide()

	if is_on_floor() and not is_flying:
		var spd := Vector2(velocity.x, velocity.z).length()
		if spd > 0.8:
			_footstep_dist += spd * delta
			var stride: float = 2.65 if spd > walk_speed + 2.0 else 2.05
			if _footstep_dist >= stride:
				_footstep_dist = 0.0
				_play_footstep_sfx()
		else:
			_footstep_dist = 1.4
	else:
		_footstep_dist = 1.4

func _setup_footstep_audio() -> void:
	_footstep_player = AudioStreamPlayer.new()
	_footstep_player.name = "PlayerFootsteps"
	_footstep_player.bus = &"SFX"
	_footstep_player.volume_db = -14.0
	add_child(_footstep_player)
	var path := "res://assets/audio/sfx/player_step.mp3"
	if ResourceLoader.exists(path):
		var s := ResourceLoader.load(path) as AudioStream
		if s:
			_footstep_streams.append(s)

func _play_footstep_sfx() -> void:
	if _footstep_player == null or _footstep_streams.is_empty():
		return
	_footstep_player.stream = _footstep_streams[randi() % _footstep_streams.size()]
	_footstep_player.pitch_scale = randf_range(0.93, 1.08)
	_footstep_player.play()

func _try_auto_step_up(horiz_motion: Vector3) -> void:
	var h_dir := Vector3(horiz_motion.x, 0.0, horiz_motion.z)
	var step_dist := h_dir.length()
	if step_dist < 0.001:
		return
	h_dir /= step_dist
	var probe_dist := maxf(step_dist, 0.18)

	# Solo activar si el movimiento horizontal choca contra un escalón/bordillo vertical
	var col := KinematicCollision3D.new()
	if not test_move(global_transform, h_dir * probe_dist, col):
		return
	if col.get_normal().y >= 0.62:
		# Es una rampa caminable normal: move_and_slide la sube de forma natural
		return

	# Probar elevar hasta max_step_height, avanzar y descender sobre la superficie del escalón
	var up_xf := global_transform
	var up_col := KinematicCollision3D.new()
	var lift := max_step_height
	if test_move(up_xf, Vector3(0.0, max_step_height, 0.0), up_col):
		lift = maxf(0.0, up_col.get_travel().y - 0.02)
	if lift < 0.04:
		return
	up_xf.origin.y += lift

	# Confirmar que al frente a esa altura hay paso libre (no es un muro alto o vidrio)
	var fwd_col := KinematicCollision3D.new()
	var advance := probe_dist
	if test_move(up_xf, h_dir * probe_dist, fwd_col):
		advance = fwd_col.get_travel().length()
		if advance < 0.04:
			return
	up_xf.origin += h_dir * advance

	# Bajar hasta apoyar en la huella del escalón
	var down_col := KinematicCollision3D.new()
	if test_move(up_xf, Vector3(0.0, -lift, 0.0), down_col):
		if down_col.get_normal().y >= 0.70:
			var new_y := up_xf.origin.y + down_col.get_travel().y
			var gain := new_y - global_position.y
			if gain > 0.015 and gain <= max_step_height + 0.02:
				global_position.y = new_y
				velocity.y = maxf(0.0, velocity.y)
