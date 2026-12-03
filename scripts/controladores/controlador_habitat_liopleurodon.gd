@tool
extends Node3D

const SunkenMarineEnclosure = preload("res://scripts/ambiente/sunken_marine_enclosure.gd")
const INNER_RAILING_LIMIT := 23.3

@onready var water_surface: WaterManager = get_node_or_null("WaterSurface")
@onready var dino = get_node_or_null("DinoLiopleurodon")
@onready var camera: Camera3D = get_node_or_null("Camera3D")

const PRESET_OVERVIEW_POS = Vector3(26.0, 10.0, 28.0)
const PRESET_OVERVIEW_TARGET = Vector3(0.0, -4.0, 0.0)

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
	# Preservar el shader caricaturesco animado de WaterSurface (WaterManager) con paleta azul costero vibrante
	if water_surface:
		water_surface.apply_palette(
			Color(0.20, 0.84, 0.94),
			Color(0.10, 0.54, 0.86),
			Color(0.05, 0.28, 0.58),
			Color(0.76, 0.97, 1.0),
			0.90
		)
