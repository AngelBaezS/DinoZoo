class_name DinoAudioController
extends Node3D
## Controlador de audio espacial 3D para cada dinosaurio de DinoZoo.
## Carga y comparte en caché los clips del manifest.json y los sincroniza con el AnimationPlayer del dinosaurio.

const MANIFEST_PATH: String = "res://assets/audio/dinosaurios/manifest.json"
const AUDIO_BASE_DIR: String = "res://assets/audio/dinosaurios/"
const AUDIO_BUS_NAME: StringName = &"Dinosaurios"

const SPECIES_TUNING: Dictionary = {
	"Aquilops": {"h": 0.65, "unit": 4.2, "max_d": 30.0},
	"Velociraptor": {"h": 0.95, "unit": 5.0, "max_d": 36.0},
	"Pachycephalosaurus": {"h": 1.35, "unit": 6.2, "max_d": 44.0},
	"Erlikosaurus": {"h": 1.45, "unit": 6.5, "max_d": 46.0},
	"Euoplocephalus": {"h": 1.20, "unit": 6.8, "max_d": 48.0},
	"Carnotaurus": {"h": 2.10, "unit": 9.0, "max_d": 62.0},
	"Estegosaurio": {"h": 1.90, "unit": 8.5, "max_d": 58.0},
	"Triceratops": {"h": 1.95, "unit": 9.0, "max_d": 62.0},
	"Quetzalcoatlus": {"h": 2.20, "unit": 9.5, "max_d": 68.0},
	"Elasmosaurus": {"h": 1.50, "unit": 8.8, "max_d": 62.0},
	"Liopleurodon": {"h": 1.65, "unit": 9.2, "max_d": 65.0},
	"Mosasaurus": {"h": 1.85, "unit": 11.5, "max_d": 76.0},
	"Espinosaurio": {"h": 2.60, "unit": 11.0, "max_d": 78.0},
	"T-rex": {"h": 2.85, "unit": 12.0, "max_d": 84.0},
	"Titanosaurus": {"h": 4.20, "unit": 14.5, "max_d": 95.0},
}

const SPECIES_ALIASES: Array = [
	["aquilops", "Aquilops"],
	["aquilo", "Aquilops"],
	["carnotaurus", "Carnotaurus"],
	["carno", "Carnotaurus"],
	["elasmosaurus", "Elasmosaurus"],
	["elasmo", "Elasmosaurus"],
	["erlikosaurus", "Erlikosaurus"],
	["erliko", "Erlikosaurus"],
	["espinosaurio", "Espinosaurio"],
	["spinosaurus", "Espinosaurio"],
	["espino", "Espinosaurio"],
	["estegosaurio", "Estegosaurio"],
	["stegosaurus", "Estegosaurio"],
	["estego", "Estegosaurio"],
	["euoplocephalus", "Euoplocephalus"],
	["euoplo", "Euoplocephalus"],
	["liopleurodon", "Liopleurodon"],
	["lio_", "Liopleurodon"],
	["mosasaurus", "Mosasaurus"],
	["mosa", "Mosasaurus"],
	["pachycephalosaurus", "Pachycephalosaurus"],
	["pachy", "Pachycephalosaurus"],
	["quetzalcoatlus", "Quetzalcoatlus"],
	["quetzal", "Quetzalcoatlus"],
	["t-rex", "T-rex"],
	["t_rex", "T-rex"],
	["trex", "T-rex"],
	["titanosaurus", "Titanosaurus"],
	["titano", "Titanosaurus"],
	["triceratops", "Triceratops"],
	["tricera", "Triceratops"],
	["velociraptor", "Velociraptor"],
	["veloci", "Velociraptor"],
	["raptor", "Velociraptor"],
]

static var _manifest_loaded: bool = false
static var _manifest_species: Dictionary = {}
static var _stream_cache: Dictionary = {}

@export var species_name: String = ""

var _dino: Node3D = null
var _anim_player: AnimationPlayer = null
var _loop_player: AudioStreamPlayer3D = null
var _action_player: AudioStreamPlayer3D = null

var _current_anim: String = ""
var _current_loop_key: String = ""
var _last_action_key: String = ""
var _last_action_time: float = -10.0
var _poll_timer: float = 0.0
var _unit_size: float = 8.0
var _max_distance: float = 55.0

func _ready() -> void:
	_ensure_manifest_loaded()
	_dino = get_parent() as Node3D
	if _dino == null:
		return

	if species_name.is_empty():
		species_name = _detect_species()

	var tuning: Dictionary = SPECIES_TUNING.get(species_name, {"h": 1.8, "unit": 8.0, "max_d": 55.0})
	position = Vector3(0.0, float(tuning["h"]), 0.0)
	_unit_size = float(tuning["unit"])
	_max_distance = float(tuning["max_d"])

	_setup_players()
	_find_animation_player()
	if _anim_player:
		if not _anim_player.animation_started.is_connected(_on_animation_started):
			_anim_player.animation_started.connect(_on_animation_started)
		if not _anim_player.current_animation.is_empty():
			_sync_to_animation(_anim_player.current_animation, true)
		else:
			_sync_to_animation("idle", false)

static func _ensure_manifest_loaded() -> void:
	if _manifest_loaded:
		return
	_manifest_loaded = true
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("[DinoAudio] Manifest no encontrado: " + MANIFEST_PATH)
		return
	var text := FileAccess.get_file_as_string(MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary and parsed.has("especies"):
		_manifest_species = parsed["especies"]

static func get_manifest_species() -> Dictionary:
	_ensure_manifest_loaded()
	return _manifest_species

func _setup_players() -> void:
	_loop_player = AudioStreamPlayer3D.new()
	_loop_player.name = "LoopPlayer3D"
	_loop_player.bus = AUDIO_BUS_NAME
	_loop_player.unit_size = _unit_size
	_loop_player.max_distance = _max_distance
	_loop_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_loop_player.attenuation_filter_cutoff_hz = 4200.0
	_loop_player.attenuation_filter_db = -18.0
	_loop_player.max_db = 1.5
	add_child(_loop_player)

	_action_player = AudioStreamPlayer3D.new()
	_action_player.name = "ActionPlayer3D"
	_action_player.bus = AUDIO_BUS_NAME
	_action_player.unit_size = _unit_size * 1.15
	_action_player.max_distance = _max_distance * 1.15
	_action_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_action_player.attenuation_filter_cutoff_hz = 5200.0
	_action_player.attenuation_filter_db = -14.0
	_action_player.max_db = 3.0
	add_child(_action_player)

func _detect_species() -> String:
	var candidates: Array[String] = []
	if _dino:
		candidates.append(_dino.name.to_lower())
		if _dino.get_parent():
			candidates.append(_dino.get_parent().name.to_lower())
		if _dino.scene_file_path:
			candidates.append(_dino.scene_file_path.to_lower())

	for text in candidates:
		for pair in SPECIES_ALIASES:
			if text.contains(pair[0]):
				return pair[1]

	# Fallback inspeccionando nombres de animaciones disponibles
	var ap := _find_animation_player()
	if ap:
		for anim in ap.get_animation_list():
			var al := anim.to_lower()
			for pair in SPECIES_ALIASES:
				if al.contains(pair[0]):
					return pair[1]
			if al == "identificar_comida" or al == "llamado":
				return "Titanosaurus"
	return "Triceratops"

func _find_animation_player() -> AnimationPlayer:
	if is_instance_valid(_anim_player):
		return _anim_player
	if _dino == null:
		return null
	_anim_player = _search_anim_player(_dino)
	return _anim_player

func _search_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		if child is AnimationPlayer:
			return child as AnimationPlayer
	for child in node.get_children():
		var found := _search_anim_player(child)
		if found:
			return found
	return null

func _on_animation_started(anim_name: StringName) -> void:
	_sync_to_animation(String(anim_name), false)

func _process(delta: float) -> void:
	if _dino == null:
		return

	# Pausa limpia si el dinosaurio está culeado por distancia o muy lejos del oyente
	var is_culled: bool = _dino.has_meta("_perf_active") and not bool(_dino.get_meta("_perf_active"))
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if not is_culled and cam:
		if cam.global_position.distance_squared_to(global_position) > (_max_distance + 12.0) * (_max_distance + 12.0):
			is_culled = true

	if is_culled:
		if _loop_player and _loop_player.playing:
			_loop_player.stop()
		if _action_player and _action_player.playing:
			_action_player.stop()
		_current_loop_key = ""
		return

	_poll_timer += delta
	if _poll_timer < 0.15:
		return
	_poll_timer = 0.0

	if not is_instance_valid(_anim_player):
		_find_animation_player()
		if _anim_player and not _anim_player.animation_started.is_connected(_on_animation_started):
			_anim_player.animation_started.connect(_on_animation_started)

	if _anim_player:
		var anim_now := _anim_player.current_animation
		if anim_now.is_empty():
			anim_now = "idle"
		if anim_now != _current_anim:
			_sync_to_animation(anim_now, false)
		elif not _current_loop_key.is_empty() and _loop_player and not _loop_player.playing:
			_loop_player.play()

		if _loop_player and _loop_player.playing:
			var spd := absf(_anim_player.get_playing_speed())
			var pitch := clampf(spd if spd > 0.05 else 1.0, 0.85, 1.25)
			if _current_anim.to_lower().contains("correr") and not _current_loop_key.to_lower().contains("correr"):
				pitch = clampf(pitch * 1.12, 0.90, 1.28)
			_loop_player.pitch_scale = pitch

		if _loop_player and _action_player:
			_loop_player.volume_db = -10.0 if _action_player.playing else -2.0

func _sync_to_animation(anim_name: String, force_restart: bool) -> void:
	_current_anim = anim_name
	var key := resolve_animation_key(anim_name)
	if key.is_empty():
		return

	var sp_map: Dictionary = _manifest_species.get(species_name, {})
	if not sp_map.has(key):
		return
	var entry: Dictionary = sp_map[key]
	var stream := _get_or_load_stream(entry)
	if stream == null:
		return

	var is_loop := bool(entry.get("loop", false))
	if is_loop:
		if _current_loop_key != key or force_restart or (_loop_player and not _loop_player.playing):
			_current_loop_key = key
			_loop_player.stream = stream
			_loop_player.volume_db = -10.0 if (_action_player and _action_player.playing) else -2.0
			_loop_player.play()
	else:
		var now_sec := Time.get_ticks_msec() / 1000.0
		if key == _last_action_key and (now_sec - _last_action_time) < 0.80 and _action_player.playing:
			return
		_last_action_key = key
		_last_action_time = now_sec
		_action_player.stream = stream
		_action_player.pitch_scale = randf_range(0.94, 1.06)
		_action_player.volume_db = 0.0
		_action_player.play()

func resolve_animation_key(anim_name: String) -> String:
	_ensure_manifest_loaded()
	var sp_map: Dictionary = _manifest_species.get(species_name, {})
	if sp_map.is_empty():
		return ""

	var clean := anim_name
	if "/" in clean:
		clean = clean.get_slice("/", clean.get_slice_count("/") - 1)

	for candidate in [clean, clean + "_loop", clean + "_Loop", clean.replace("_loop", ""), clean.replace("_Loop", "")]:
		if sp_map.has(candidate):
			return candidate

	var clean_l := clean.to_lower()
	for k in sp_map.keys():
		if str(k).to_lower() == clean_l:
			return str(k)

	# Alias conocidos entre AnimationPlayer y manifest.json
	if species_name == "T-rex" and clean_l.contains("correr") and not clean_l.contains("tomar"):
		if sp_map.has("TRex_Correr_Loop"):
			return "TRex_Correr_Loop"

	# Fallback por palabra clave dentro de la especie
	var keywords: Array[String] = []
	if clean_l.contains("correr") or clean_l.contains("run"):
		keywords = ["correr", "caminar"]
	elif clean_l.contains("caminar") or clean_l.contains("walk"):
		keywords = ["caminar"]
	elif clean_l.contains("nadar") or clean_l.contains("swim"):
		keywords = ["nadar"]
	elif clean_l.contains("volar") or clean_l.contains("fly"):
		keywords = ["volar"]
	elif clean_l.contains("comer") or clean_l.contains("eat"):
		keywords = ["comer"]
	elif clean_l.contains("buscar") or clean_l.contains("identificar"):
		keywords = ["buscar", "identificar"]
	elif clean_l.contains("rugir") or clean_l.contains("llamado") or clean_l.contains("alerta"):
		keywords = ["rugir", "llamado", "alerta"]
	elif clean_l.contains("pescar"):
		keywords = ["pescar"]
	elif clean_l.contains("salto"):
		keywords = ["salto"]
	elif clean_l.contains("respirar"):
		keywords = ["respirar"]
	elif clean_l.contains("embestida"):
		keywords = ["embestida"]
	elif clean_l.contains("cornada") or clean_l.contains("cabezazo"):
		keywords = ["cornada", "cabezazo"]
	elif clean_l.contains("coletear") or clean_l.contains("amenaza"):
		keywords = ["coletear", "amenaza"]
	elif clean_l.contains("idle"):
		keywords = ["idle"]

	for kw in keywords:
		for k in sp_map.keys():
			if str(k).to_lower().contains(kw):
				return str(k)

	if sp_map.has("idle_loop"):
		return "idle_loop"
	for k in sp_map.keys():
		if str(k).to_lower().contains("idle"):
			return str(k)
	return ""

static func _get_or_load_stream(entry: Dictionary) -> AudioStream:
	var rel := str(entry.get("archivo", ""))
	if rel.is_empty():
		return null
	var full_path := AUDIO_BASE_DIR + rel
	if _stream_cache.has(full_path):
		return _stream_cache[full_path]

	if not ResourceLoader.exists(full_path):
		return null
	var stream := ResourceLoader.load(full_path) as AudioStream
	if stream == null:
		return null

	if stream is AudioStreamWAV and bool(entry.get("loop", false)):
		var wav := stream as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			var bps: int = 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
			if wav.stereo:
				bps *= 2
			wav.loop_end = int(wav.data.size() / maxi(bps, 1))
	elif stream is AudioStreamMP3 and bool(entry.get("loop", false)):
		(stream as AudioStreamMP3).loop = true

	_stream_cache[full_path] = stream
	return stream
