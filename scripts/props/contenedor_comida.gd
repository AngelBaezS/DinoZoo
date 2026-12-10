@tool
class_name ContenedorComida
extends Node3D

## ============================================================================
## CONTENEDOR DE COMIDA INTERACTIVO (VR + ESCRITORIO)
## ============================================================================
## Prop colocable junto a los hábitats lleno de piezas físicas de DinoFood
## ("meat" o "grass") para que el visitante las agarre directamente con la
## mano VR (gatillo/grip) o con [F] en escritorio y las lance al recinto.
## ============================================================================

const FOOD_MEAT_SCENE: PackedScene = preload("res://entidades/dinosaurios/dino_food.tscn")
const FOOD_GRASS_SCENE: PackedScene = preload("res://entidades/dinosaurios/dino_food_grass.tscn")

const COLOR_MEAT_ACCENT := Color(0.84, 0.22, 0.16, 1.0)
const COLOR_GRASS_ACCENT := Color(0.20, 0.68, 0.28, 1.0)

@export_enum("meat", "grass") var food_type: String = "meat":
	set(value):
		food_type = value
		_update_visual_signage()

@export var capacity: int = 8
@export var refill_delay_sec: float = 3.5
@export var meat_display_scale: float = 0.88
@export var grass_display_scale: float = 0.56

var _slots: Array[DinoFood] = []
var _refill_pending: Dictionary = {}

# 8 posiciones locales en 2 capas dentro de la bandeja superior abierta (y = 0.72..0.84)
const SLOT_OFFSETS: Array[Dictionary] = [
	{"pos": Vector3(-0.27, 0.72, -0.13), "rot": Vector3(0.08, 0.35, -0.05)},
	{"pos": Vector3(0.26, 0.72, -0.14), "rot": Vector3(-0.06, -0.45, 0.08)},
	{"pos": Vector3(-0.24, 0.72, 0.14), "rot": Vector3(0.05, 2.25, 0.06)},
	{"pos": Vector3(0.27, 0.72, 0.13), "rot": Vector3(-0.07, 1.35, -0.04)},
	{"pos": Vector3(-0.15, 0.82, -0.04), "rot": Vector3(0.18, 0.85, -0.12)},
	{"pos": Vector3(0.16, 0.83, -0.05), "rot": Vector3(-0.14, -1.10, 0.15)},
	{"pos": Vector3(-0.08, 0.83, 0.10), "rot": Vector3(0.12, 2.65, 0.10)},
	{"pos": Vector3(0.14, 0.84, 0.11), "rot": Vector3(-0.16, 0.42, -0.14)},
]


func _ready() -> void:
	add_to_group("food_containers")
	_update_visual_signage()
	if not Engine.is_editor_hint():
		_populate_initial_food()


func _update_visual_signage() -> void:
	var is_meat := (food_type == DinoFood.DIET_MEAT)
	var strip := get_node_or_null("AccentStrip") as MeshInstance3D
	if strip:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = COLOR_MEAT_ACCENT if is_meat else COLOR_GRASS_ACCENT
		mat.roughness = 0.55
		strip.material_override = mat

	var lbl := get_node_or_null("DietLabel") as Label3D
	if lbl:
		lbl.text = "COMIDA · CARNE" if is_meat else "COMIDA · PASTO"
		lbl.modulate = Color(1.0, 0.94, 0.90) if is_meat else Color(0.90, 1.0, 0.92)


func _ensure_slots_root() -> Node3D:
	var root := get_node_or_null("FoodSlots") as Node3D
	if root == null:
		root = Node3D.new()
		root.name = "FoodSlots"
		add_child(root)
	return root


func _populate_initial_food() -> void:
	var count := clampi(capacity, 1, SLOT_OFFSETS.size())
	_slots.resize(count)
	for i in range(count):
		_spawn_food_in_slot(i, false)


func _spawn_food_in_slot(slot_index: int, animate_in: bool) -> DinoFood:
	if slot_index < 0 or slot_index >= _slots.size():
		return null

	var existing := _slots[slot_index]
	if is_instance_valid(existing) and existing.is_in_container:
		return existing

	var scene: PackedScene = FOOD_GRASS_SCENE if food_type == DinoFood.DIET_GRASS else FOOD_MEAT_SCENE
	if scene == null:
		return null

	var food := scene.instantiate() as DinoFood
	if food == null:
		return null

	food.food_type = food_type
	food.is_in_container = true
	var slots_root := _ensure_slots_root()
	slots_root.add_child(food)

	var cfg: Dictionary = SLOT_OFFSETS[slot_index]
	food.position = cfg["pos"] as Vector3
	food.rotation = cfg["rot"] as Vector3
	if food_type == DinoFood.DIET_GRASS:
		# Alinear los manojos de pasto horizontales sobre la bandeja
		food.rotation += Vector3(0.0, 0.35, 0.0)

	var disp_scale := grass_display_scale if food_type == DinoFood.DIET_GRASS else meat_display_scale
	food.place_in_container(self, slot_index, disp_scale)
	_slots[slot_index] = food

	if animate_in:
		var target_scale := food.scale
		food.scale = target_scale * 0.1
		var tw := create_tween()
		tw.tween_property(food, "scale", target_scale, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	return food


func notify_food_taken(slot_index: int) -> void:
	if slot_index >= 0 and slot_index < _slots.size():
		_slots[slot_index] = null

	if Engine.is_editor_hint() or not is_inside_tree():
		return
	if _refill_pending.get(slot_index, false):
		return
	_refill_pending[slot_index] = true

	var tree := get_tree()
	if tree == null:
		return
	var timer := tree.create_timer(maxf(refill_delay_sec, 0.4))
	timer.timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_inside_tree():
			return
		_refill_pending.erase(slot_index)
		_spawn_food_in_slot(slot_index, true)
	)


func take_top_food(new_parent: Node = null) -> DinoFood:
	for i in range(_slots.size() - 1, -1, -1):
		var food := _slots[i]
		if is_instance_valid(food) and food.is_in_container and food.is_grabbable_by_hand():
			food.take_from_container(new_parent)
			return food
	return null


func get_available_food_count() -> int:
	var n := 0
	for food in _slots:
		if is_instance_valid(food) and food.is_in_container:
			n += 1
	return n
