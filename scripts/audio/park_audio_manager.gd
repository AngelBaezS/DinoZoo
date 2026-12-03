class_name ParkAudioManager
extends Node
## Gestor central de paisaje sonoro de DinoZoo VR:
## - Viento de valle y susurro de copas (2D estéreo en bus Ambiente)
## - Hojas cayendo y aves lejanas (3D alrededor del oyente en bus Ambiente)
## - Agua en movimiento continuo en estanques, piscinas y cascadas (bus Agua)
## - Pool 3D para salpicaduras de agua e impactos de comida (buses Agua / SFX)
## - Vinculación automática de DinoAudioController en los 15 dinosaurios

const AUDIO_ROOT: String = "res://assets/audio/"
const BUS_AMBIENT: StringName = &"Ambiente"
const BUS_WATER: StringName = &"Agua"
const BUS_SFX: StringName = &"SFX"
const SPLASH_POOL_SIZE: int = 8

const WIND_LEVEL_OFFSET_DB: float = -20.0  # 10% de la amplitud original (20 * log10(0.10))
const POOL_WATER_VOLUME_DB: float = -6.02  # 50% de volumen lineal (linear_to_db(0.50))
const AMBIENT_BIRDS_VOLUME_DB: float = -10.46  # 30% de volumen lineal (linear_to_db(0.30))
const SOUNDTRACK_VOLUME_DB: float = -7.96  # 40% de volumen lineal (linear_to_db(0.40))

var _wind_player: AudioStreamPlayer = null
var _canopy_player: AudioStreamPlayer = null
var _birds_loop_player: AudioStreamPlayer = null
var _soundtrack_player: AudioStreamPlayer = null
var _soundtrack_streams: Array[AudioStream] = []
var _soundtrack_idx: int = 0
var _leaf_player: AudioStreamPlayer3D = null
var _bird_player: AudioStreamPlayer3D = null

var _leaf_streams: Array[AudioStream] = []
var _bird_streams: Array[AudioStream] = []
var _splash_food_streams: Array[AudioStream] = []
var _splash_heavy_streams: Array[AudioStream] = []
var _land_meat_stream: AudioStream = null
var _land_grass_stream: AudioStream = null

var _leaf_timer: float = 2.8
var _bird_timer: float = 8.5
var _water_update_timer: float = 0.0
var _env_mod_timer: float = 0.0

## { "node": Node3D, "player": AudioStreamPlayer3D, "is_pool": bool, "aabb_min": Vector2, "aabb_max": Vector2, "water_y": float }
var _water_sources: Array[Dictionary] = []
var _splash_pool: Array[AudioStreamPlayer3D] = []
var _splash_pool_idx: int = 0
var _splash_cooldowns: Dictionary = {}

func _ready() -> void:
	add_to_group("park_audio_manager")
	_preload_streams()
	_setup_2d_ambience()
	_setup_3d_ambient_oneshots()
	_setup_sfx_pool()
	call_deferred("_discover_park_sources")

func _preload_streams() -> void:
	_leaf_streams.clear()
	for i in range(1, 4):
		var s := _load_wav(AUDIO_ROOT + "ambiente/leaf_fall_%d.wav" % i, false)
		if s:
			_leaf_streams.append(s)

	_bird_streams.clear()
	for i in range(1, 4):
		var s := _load_wav(AUDIO_ROOT + "ambiente/birds_distant_%d.wav" % i, false)
		if s:
			_bird_streams.append(s)

	_splash_food_streams.clear()
	for i in [1, 2]:
		var s := _load_wav(AUDIO_ROOT + "sfx/water_splash_food_%d.wav" % i, false)
		if s:
			_splash_food_streams.append(s)

	_splash_heavy_streams.clear()
	for i in [1, 2]:
		var s := _load_wav(AUDIO_ROOT + "sfx/water_splash_heavy_%d.wav" % i, false)
		if s:
			_splash_heavy_streams.append(s)

	_land_meat_stream = _load_wav(AUDIO_ROOT + "sfx/food_land_meat.wav", false)
	_land_grass_stream = _load_wav(AUDIO_ROOT + "sfx/food_land_grass.wav", false)

func _setup_2d_ambience() -> void:
	_wind_player = AudioStreamPlayer.new()
	_wind_player.name = "WindValleyLoop"
	_wind_player.bus = BUS_AMBIENT
	_wind_player.volume_db = -7.0 + WIND_LEVEL_OFFSET_DB
	_wind_player.stream = _load_wav(AUDIO_ROOT + "ambiente/wind_valley_loop.wav", true)
	add_child(_wind_player)
	if _wind_player.stream:
		_wind_player.play()

	# AmbienteAves en loop permanente al 30% de volumen
	_birds_loop_player = AudioStreamPlayer.new()
	_birds_loop_player.name = "AmbienteAvesLoop"
	_birds_loop_player.bus = BUS_AMBIENT
	_birds_loop_player.volume_db = AMBIENT_BIRDS_VOLUME_DB
	_birds_loop_player.stream = _load_wav(AUDIO_ROOT + "ambiente/ambiente_aves.mp3", true)
	add_child(_birds_loop_player)
	if _birds_loop_player.stream:
		_birds_loop_player.play()

	# Soundtracks Ambiente 1..4 en bucle secuencial al 40% de volumen
	_soundtrack_streams.clear()
	for i in range(1, 5):
		var st := _load_wav(AUDIO_ROOT + "ambiente/ambiente_soundtrack_%d.mp3" % i, false)
		if st:
			if st is AudioStreamMP3:
				(st as AudioStreamMP3).loop = false
			_soundtrack_streams.append(st)

	_soundtrack_player = AudioStreamPlayer.new()
	_soundtrack_player.name = "AmbienteSoundtrack"
	_soundtrack_player.bus = BUS_AMBIENT
	_soundtrack_player.volume_db = SOUNDTRACK_VOLUME_DB
	_soundtrack_player.finished.connect(_on_soundtrack_finished)
	add_child(_soundtrack_player)
	if not _soundtrack_streams.is_empty():
		_soundtrack_idx = 0
		_soundtrack_player.stream = _soundtrack_streams[0]
		_soundtrack_player.play()

func _on_soundtrack_finished() -> void:
	if _soundtrack_streams.is_empty() or _soundtrack_player == null:
		return
	_soundtrack_idx = (_soundtrack_idx + 1) % _soundtrack_streams.size()
	_soundtrack_player.stream = _soundtrack_streams[_soundtrack_idx]
	_soundtrack_player.play()

func _setup_3d_ambient_oneshots() -> void:

	_bird_player = AudioStreamPlayer3D.new()
	_bird_player.name = "DistantBirds3D"
	_bird_player.bus = BUS_AMBIENT
	_bird_player.unit_size = 18.0
	_bird_player.max_distance = 80.0
	_bird_player.volume_db = -7.5
	add_child(_bird_player)

func _setup_sfx_pool() -> void:
	for i in range(SPLASH_POOL_SIZE):
		var p := AudioStreamPlayer3D.new()
		p.name = "SfxPool3D_%d" % i
		p.bus = BUS_WATER
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_splash_pool.append(p)

func _discover_park_sources() -> void:
	attach_all_dinosaurs()
	_discover_water_sources()
	var tree := get_tree()
	if tree and not tree.node_added.is_connected(_on_scene_node_added):
		tree.node_added.connect(_on_scene_node_added)

func _on_scene_node_added(node: Node) -> void:
	if node is Node3D and node.is_in_group("dinosaurios"):
		call_deferred("_attach_dino_controller", node)

func attach_all_dinosaurs() -> void:
	var tree := get_tree()
	if tree == null:
		return
	for d in tree.get_nodes_in_group("dinosaurios"):
		if is_instance_valid(d) and d is Node3D:
			_attach_dino_controller(d as Node3D)

func _attach_dino_controller(dino: Node3D) -> void:
	if not is_instance_valid(dino):
		return
	for child in dino.get_children():
		if child is DinoAudioController:
			return
	var ctrl := DinoAudioController.new()
	ctrl.name = "DinoAudioController"
	dino.add_child(ctrl)

func _discover_water_sources() -> void:
	var pond_stream := _load_wav(AUDIO_ROOT + "ambiente/water_pool_real.mp3", true)
	if pond_stream == null:
		pond_stream = _load_wav(AUDIO_ROOT + "ambiente/water_pond_loop.wav", true)
	var cascade_stream := _load_wav(AUDIO_ROOT + "ambiente/water_cascade_loop.wav", true)

	# 1) Grandes piscinas con WaterManager (Mosasaurus, Elasmosaurus, Liopleurodon)
	for wm in get_tree().get_nodes_in_group("water_manager"):
		if not is_instance_valid(wm) or not (wm is WaterManager):
			continue
		var wm_node := wm as WaterManager
		var aabb: AABB = wm_node.get_aabb()
		var min_v := wm_node.global_transform * aabb.position
		var max_v := wm_node.global_transform * (aabb.position + aabb.size)
		var min_xz := Vector2(minf(min_v.x, max_v.x), minf(min_v.z, max_v.z))
		var max_xz := Vector2(maxf(min_v.x, max_v.x), maxf(min_v.z, max_v.z))
		if (max_xz - min_xz).length() < 1.0:
			min_xz = Vector2(wm_node.global_position.x - 20.0, wm_node.global_position.z - 20.0)
			max_xz = Vector2(wm_node.global_position.x + 20.0, wm_node.global_position.z + 20.0)

		var p := _create_water_emitter("PoolWater_" + wm_node.get_parent().name, pond_stream, 7.5, 48.0, POOL_WATER_VOLUME_DB)
		p.global_position = wm_node.global_position
		_water_sources.append({
			"node": wm_node,
			"player": p,
			"is_pool": true,
			"aabb_min": min_xz,
			"aabb_max": max_xz,
			"water_y": wm_node.global_position.y,
		})

	# 2) Estanques rocosos y cascadas dentro del árbol de la escena actual
	var root_scene := get_tree().current_scene if get_tree().current_scene else get_parent()
	if root_scene:
		var cascade_positions: Array[Vector3] = []
		_scan_scene_water_nodes(root_scene, pond_stream, cascade_stream, cascade_positions)

func _scan_scene_water_nodes(node: Node, pond_stream: AudioStream, cascade_stream: AudioStream, cascade_positions: Array[Vector3]) -> void:
	if node is Node3D:
		var n3 := node as Node3D
		var ln := n3.name.to_lower()
		if (ln.contains("estanquerocas") or (n3 is MeshInstance3D and not (n3 is WaterManager) and (ln.contains("water_surface") or ln.contains("pond_water") or ln.contains("river_water")))) and pond_stream:
			var p := _create_water_emitter("PondWater_" + str(_water_sources.size()), pond_stream, 6.0, 38.0, POOL_WATER_VOLUME_DB)
			var pos_w := n3.global_position
			if n3 is MeshInstance3D:
				var wb := (n3 as MeshInstance3D).get_aabb()
				if wb.size.length() > 0.1:
					pos_w = n3.global_transform * wb.get_center()
			else:
				pos_w += Vector3(0.0, 0.4, 0.0)
			p.global_position = pos_w
			_water_sources.append({
				"node": n3,
				"player": p,
				"is_pool": false,
			})
		elif ln.contains("waterfall") and n3 is MeshInstance3D and cascade_stream:
			var pos := n3.global_position
			var box := (n3 as MeshInstance3D).get_aabb()
			if box.size.length() > 0.1:
				pos = n3.global_transform * box.get_center()
			# Deduplicar tramos cercanos de la misma cascada
			var too_close := false
			for existing in cascade_positions:
				if existing.distance_squared_to(pos) < 18.0 * 18.0:
					too_close = true
					break
			if not too_close:
				cascade_positions.append(pos)
				var pc := _create_water_emitter("WaterfallAudio_" + str(cascade_positions.size()), cascade_stream, 16.0, 120.0, -1.5)
				pc.global_position = pos
				_water_sources.append({
					"node": n3,
					"player": pc,
					"is_pool": false,
				})

	for child in node.get_children():
		_scan_scene_water_nodes(child, pond_stream, cascade_stream, cascade_positions)

func _create_water_emitter(emitter_name: String, stream: AudioStream, unit_sz: float, max_dist: float, vol_db: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = emitter_name
	p.bus = BUS_WATER
	p.stream = stream
	p.unit_size = unit_sz
	p.max_distance = max_dist
	p.volume_db = vol_db
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.attenuation_filter_cutoff_hz = 4800.0
	p.attenuation_filter_db = -14.0
	add_child(p)
	if stream:
		p.play()
	return p

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam == null:
		return
	var cam_pos := cam.global_position

	# 1. Modulación suave del viento/copas según altura del jugador
	_env_mod_timer += delta
	if _env_mod_timer >= 0.25:
		_env_mod_timer = 0.0
		var alt := clampf((cam_pos.y - 40.0) / 30.0, 0.0, 1.0)
		if _wind_player:
			_wind_player.volume_db = lerpf(-7.5, -3.5, alt) + WIND_LEVEL_OFFSET_DB
		if _canopy_player:
			_canopy_player.volume_db = lerpf(-9.0, -16.5, alt)

	# 2. Hojas cayendo cerca del jugador cuando está a altura de copas/suelo
	_leaf_timer -= delta
	if _leaf_timer <= 0.0:
		_leaf_timer = randf_range(3.5, 8.5)
		if cam_pos.y < 88.0 and not _leaf_streams.is_empty() and _leaf_player and not _leaf_player.playing:
			var angle := randf_range(0.0, TAU)
			var rad := randf_range(3.0, 11.0)
			_leaf_player.global_position = cam_pos + Vector3(cos(angle) * rad, randf_range(1.2, 4.8), sin(angle) * rad)
			_leaf_player.stream = _leaf_streams[randi() % _leaf_streams.size()]
			_leaf_player.pitch_scale = randf_range(0.90, 1.12)
			_leaf_player.play()

	# 3. Aves lejanas esporádicas
	_bird_timer -= delta
	if _bird_timer <= 0.0:
		_bird_timer = randf_range(11.0, 22.0)
		if not _bird_streams.is_empty() and _bird_player and not _bird_player.playing:
			var b_ang := randf_range(0.0, TAU)
			var b_rad := randf_range(24.0, 48.0)
			_bird_player.global_position = cam_pos + Vector3(cos(b_ang) * b_rad, randf_range(4.0, 14.0), sin(b_ang) * b_rad)
			_bird_player.stream = _bird_streams[randi() % _bird_streams.size()]
			_bird_player.pitch_scale = randf_range(0.92, 1.08)
			_bird_player.play()

	# 4. Actualizar emisores de agua en movimiento hacia el borde más cercano al jugador
	_water_update_timer += delta
	if _water_update_timer >= 0.12:
		_water_update_timer = 0.0
		_update_water_emitters(cam_pos)

func _update_water_emitters(cam_pos: Vector3) -> void:
	for entry in _water_sources:
		var p: AudioStreamPlayer3D = entry["player"]
		if not is_instance_valid(p):
			continue
		if bool(entry.get("is_pool", false)):
			var aabb_min: Vector2 = entry["aabb_min"]
			var aabb_max: Vector2 = entry["aabb_max"]
			var cx := clampf(cam_pos.x, aabb_min.x, aabb_max.x)
			var cz := clampf(cam_pos.z, aabb_min.y, aabb_max.y)
			p.global_position = Vector3(cx, float(entry["water_y"]), cz)

		var cut := p.max_distance + 10.0
		var near := p.global_position.distance_squared_to(cam_pos) <= cut * cut
		if near and not p.playing and p.stream:
			p.play()
		elif not near and p.playing:
			p.stop()

func play_water_splash(pos: Vector3, strength: float = 1.2) -> void:
	var key := "%d_%d" % [int(floor(pos.x / 4.0)), int(floor(pos.z / 4.0))]
	var now_sec := Time.get_ticks_msec() / 1000.0
	if _splash_cooldowns.has(key) and (now_sec - float(_splash_cooldowns[key])) < 0.08:
		return
	_splash_cooldowns[key] = now_sec

	var is_heavy := strength > 1.35
	var bank: Array[AudioStream] = _splash_heavy_streams if (is_heavy and not _splash_heavy_streams.is_empty()) else _splash_food_streams
	if bank.is_empty():
		return

	var p := _acquire_pool_player()
	if p == null:
		return
	p.bus = BUS_WATER
	p.global_position = pos
	p.stream = bank[randi() % bank.size()]
	p.unit_size = 9.0 if is_heavy else 4.5
	p.max_distance = 72.0 if is_heavy else 45.0
	p.volume_db = clampf(-6.5 + (strength - 0.8) * 4.5, -8.0, 1.5)
	p.pitch_scale = randf_range(0.90, 1.12)
	p.play()

func play_food_impact(pos: Vector3, food_type: String, impact_speed: float = 4.0) -> void:
	var stream := _land_grass_stream if food_type == DinoFood.DIET_GRASS else _land_meat_stream
	if stream == null:
		return
	var p := _acquire_pool_player()
	if p == null:
		return
	p.bus = BUS_SFX
	p.global_position = pos
	p.stream = stream
	p.unit_size = 2.6
	p.max_distance = 24.0
	p.volume_db = clampf(-11.0 + clampf(impact_speed / 10.0, 0.0, 1.0) * 6.5, -12.0, -3.5)
	p.pitch_scale = randf_range(0.92, 1.08)
	p.play()

func _acquire_pool_player() -> AudioStreamPlayer3D:
	for p in _splash_pool:
		if is_instance_valid(p) and not p.playing:
			return p
	if _splash_pool.is_empty():
		return null
	var idx := _splash_pool_idx % _splash_pool.size()
	_splash_pool_idx += 1
	return _splash_pool[idx]

func get_water_emitter_count() -> int:
	return _water_sources.size()

func get_dino_audio_controllers() -> Array[DinoAudioController]:
	var res: Array[DinoAudioController] = []
	var tree := get_tree()
	if tree == null:
		return res
	for d in tree.get_nodes_in_group("dinosaurios"):
		if not is_instance_valid(d):
			continue
		for child in d.get_children():
			if child is DinoAudioController:
				res.append(child as DinoAudioController)
	return res

static func _load_wav(path: String, enable_loop: bool) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	var s := ResourceLoader.load(path) as AudioStream
	if enable_loop:
		if s is AudioStreamWAV:
			var wav := s as AudioStreamWAV
			if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				var bps: int = 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
				if wav.stereo:
					bps *= 2
				wav.loop_end = int(wav.data.size() / maxi(bps, 1))
		elif s is AudioStreamMP3:
			(s as AudioStreamMP3).loop = true
		elif s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
	return s
