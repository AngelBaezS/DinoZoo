extends Node

## Autoload ligero para estilización visual. En PCVR Forward+, el modo toon plano global
## permanece desactivado por defecto y se aplican texturas Fortnite PBR en hábitats standalone.

@export var enabled: bool = false
@export var fortnite_habitats_enabled: bool = true

var _stylizer: LowPolyToonStylizer
var _habitat_stylizer: HabitatFortniteStylizer


func _ready() -> void:
	if not enabled and not fortnite_habitats_enabled:
		return
	if enabled:
		_stylizer = LowPolyToonStylizer.new()
	if fortnite_habitats_enabled:
		_habitat_stylizer = HabitatFortniteStylizer.new()
	get_tree().node_added.connect(_on_node_added)
	call_deferred("_check_current_scene")


func _check_current_scene() -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return

	if fortnite_habitats_enabled and scene.name != "EscenarioPrincipal" and not scene.has_meta("_managed_fortnite_habitats"):
		if HabitatTerrainCarver.is_habitat_node(scene):
			if _habitat_stylizer == null:
				_habitat_stylizer = HabitatFortniteStylizer.new()
			var hstats := _habitat_stylizer.apply_to_habitat(scene)
			scene.set_meta("_managed_fortnite_habitats", true)
			print("[HabitatFortniteStylizer] Standalone %s | Superficies=%d | Follaje=%d" % [
				scene.name, hstats.get("surfaces_styled", 0), hstats.get("foliage_surfaces", 0)
			])

	if not enabled:
		return
	# Si EscenarioPrincipal ya gestiona el estilo, no duplicar trabajo
	if scene.has_meta("_managed_toon_style") or scene.name == "EscenarioPrincipal":
		return
	if _stylizer == null:
		_stylizer = LowPolyToonStylizer.new()
	var stats := _stylizer.apply_to_tree(scene)
	scene.set_meta("_managed_toon_style", true)
	print("[EstiloAnimadoGlobal] Aplicado a %s | Mallas=%d | Materiales toon=%d" % [
		scene.name, stats.get("meshes_visited", 0), stats.get("unique_toon_materials", 0)
	])


func _on_node_added(node: Node) -> void:
	# Detectar cambios de escena vía change_scene_to_*
	if node == get_tree().current_scene:
		call_deferred("_check_current_scene")
