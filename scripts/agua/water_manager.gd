@tool
class_name WaterManager
extends MeshInstance3D

@export var splash_particles_scene: PackedScene
# Parámetros heredados para compatibilidad con escenas existentes
@export var wave_a: Vector4 = Vector4(1.0, 0.2, 0.06, 16.0)
@export var wave_b: Vector4 = Vector4(0.3, 0.8, 0.04, 11.0)

var _mat: ShaderMaterial
var _is_ea_coolwater: bool = false
var _wave_height: float = 0.05
var _wave_speed: float = 0.04
var _impacts: Array[Vector4] = [
	Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO
]
var _current_impact_idx: int = 0
var _sim_time: float = 0.0

func _ready() -> void:
	if not Engine.is_editor_hint():
		add_to_group("water_manager")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var base_mat := get_active_material(0) as ShaderMaterial
	if not base_mat:
		base_mat = material_override as ShaderMaterial
	if base_mat:
		# Garantizar instancia única por hábitat para que paletas y ondas sean independientes
		_mat = base_mat.duplicate() as ShaderMaterial
		_mat.render_priority = 0
		set_surface_override_material(0, _mat)
		material_override = null
		_detect_shader_type()
		if not _is_ea_coolwater:
			_mat.set_shader_parameter("wave_a", wave_a)
			_mat.set_shader_parameter("wave_b", wave_b)
			_mat.set_shader_parameter("sync_time", _sim_time)

func _detect_shader_type() -> void:
	_is_ea_coolwater = false
	if not _mat or not _mat.shader:
		return
	var spath := _mat.shader.resource_path.to_lower()
	_is_ea_coolwater = "ea_coolwater" in spath
	if _is_ea_coolwater:
		var wh = _mat.get_shader_parameter("wave_height")
		if wh is float:
			_wave_height = wh
		var ws = _mat.get_shader_parameter("wave_speed")
		if ws is float:
			_wave_speed = ws

func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_sim_time += delta
	if _mat and not _is_ea_coolwater:
		_mat.set_shader_parameter("sync_time", _sim_time)

func apply_palette(
	shallow: Color,
	_mid: Color,
	deep: Color,
	caustic: Color = Color(0.76, 0.98, 1.0),
	edge_foam: float = 1.15,
	water_depth_val: float = 9.0,
	foam_style_val: int = 1
) -> void:
	if not _mat:
		var base_mat := get_active_material(0) as ShaderMaterial
		if base_mat:
			_mat = base_mat.duplicate() as ShaderMaterial
			set_surface_override_material(0, _mat)
			_detect_shader_type()
	if not _mat:
		return

	if _is_ea_coolwater:
		var sh := Color(shallow.r, shallow.g, shallow.b, 0.62)
		var dp := Color(deep.r, deep.g, deep.b, 0.90)
		var glow := shallow.lerp(Color.WHITE, 0.72)
		glow.a = 1.0
		_mat.set_shader_parameter("shallow_color", sh)
		_mat.set_shader_parameter("deep_color", dp)
		_mat.set_shader_parameter("shore_glow_color", glow)
		_mat.set_shader_parameter("caustics_tint", Color(caustic.r, caustic.g, caustic.b, 1.0))
		_mat.set_shader_parameter("foam_depth", clampf(edge_foam * 0.65, 0.2, 2.0))
		_mat.set_shader_parameter("water_depth", clampf(water_depth_val, 0.5, 20.0))
		_mat.set_shader_parameter("foam_style", foam_style_val)
	else:
		_mat.set_shader_parameter("shallow_color", shallow)
		_mat.set_shader_parameter("mid_color", _mid)
		_mat.set_shader_parameter("deep_color", deep)
		_mat.set_shader_parameter("caustic_color", caustic)
		_mat.set_shader_parameter("edge_foam_width", edge_foam)

func register_splash(global_point: Vector3, strength: float = 1.2) -> void:
	_impacts[_current_impact_idx] = Vector4(
		global_point.x,
		_sim_time,
		global_point.z,
		clamp(strength, 0.1, 3.0)
	)
	_current_impact_idx = (_current_impact_idx + 1) % 4

	if _mat and not _is_ea_coolwater:
		_mat.set_shader_parameter("impacts", _impacts)

	if splash_particles_scene and not Engine.is_editor_hint():
		var splash: GPUParticles3D = splash_particles_scene.instantiate()
		var target_parent: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
		target_parent.add_child(splash)
		splash.global_position = Vector3(global_point.x, global_position.y, global_point.z)
		splash.emitting = true
		splash.finished.connect(splash.queue_free)
		get_tree().create_timer(maxf(splash.lifetime * 2.5, 2.0)).timeout.connect(func() -> void:
			if is_instance_valid(splash):
				splash.queue_free()
		)

	if get_tree() and not Engine.is_editor_hint():
		var park_audio := get_tree().get_first_node_in_group("park_audio_manager")
		if park_audio and park_audio.has_method("play_water_splash"):
			park_audio.play_water_splash(Vector3(global_point.x, global_position.y, global_point.z), strength)

func get_water_height_at(global_xz: Vector2) -> float:
	if _is_ea_coolwater:
		var local_pt := to_local(Vector3(global_xz.x, global_position.y, global_xz.y))
		var t := (float(Time.get_ticks_msec()) * 0.001) * _wave_speed
		var y_off := (sin(local_pt.x * 2.0 + t) * 0.5 + sin(local_pt.z * 1.7 + t * 0.8) * 0.5) * _wave_height
		return global_position.y + y_off

	var y_offset: float = 0.0
	y_offset += _calc_gerstner_y(wave_a, global_xz, _sim_time)
	y_offset += _calc_gerstner_y(wave_b, global_xz, _sim_time)
	return global_position.y + y_offset

func _calc_gerstner_y(wave: Vector4, p_xz: Vector2, t: float) -> float:
	var steepness: float = wave.z
	var wavelength: float = max(wave.w, 0.5)
	var k: float = 2.0 * PI / wavelength
	var c: float = sqrt(9.8 / k)
	var d: Vector2 = Vector2(wave.x, wave.y).normalized()
	var f: float = k * (d.dot(p_xz) - c * t)
	var a: float = steepness / k
	return a * sin(f)
