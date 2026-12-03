@tool
extends Node3D

const SunkenMarineEnclosure = preload("res://scripts/ambiente/sunken_marine_enclosure.gd")
const INNER_RAILING_LIMIT := 32.6

@onready var water_surface: WaterManager = get_node_or_null("WaterSurface")
@onready var dino = get_node_or_null("DinoElasmosaurus")
@onready var camera: Camera3D = get_node_or_null("Camera3D")

const PRESET_OVERVIEW_POS = Vector3(32.0, 12.0, 34.0)
const PRESET_OVERVIEW_TARGET = Vector3(0.0, -5.0, 0.0)

func _ready() -> void:
	var enclosure := _get_enclosure_node()
	SunkenMarineEnclosure.prepare_sunken_enclosure(enclosure, INNER_RAILING_LIMIT)

	if Engine.is_editor_hint():
		set_process(false)
		set_process_unhandled_input(false)
		set_process_input(false)
		return

	SunkenMarineEnclosure.setup_sunken_collisions(enclosure)
	_setup_aquatic_visuals()

	if not camera or get_parent() != get_tree().root:
		set_process(false)
		set_process_unhandled_input(false)
		set_process_input(false)
		return

	var xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface and xr_interface.is_initialized():
		get_viewport().use_xr = true

func _get_enclosure_node() -> Node:
	var enclosure := get_node_or_null("Enclosure")
	if not enclosure:
		enclosure = get_node_or_null("PaddockEnclosure")
	return enclosure

func _setup_aquatic_visuals() -> void:
	# Preservar el shader caricaturesco animado de WaterSurface (WaterManager) con paleta turquesa arrecife
	if water_surface:
		water_surface.apply_palette(
			Color(0.24, 0.92, 0.86),
			Color(0.08, 0.70, 0.78),
			Color(0.04, 0.42, 0.58),
			Color(0.80, 1.0, 0.97),
			1.05
		)
