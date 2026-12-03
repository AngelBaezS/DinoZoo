@tool
class_name CartelDinosaurio
extends Node3D

## ============================================================================
## CARTEL INFORMATIVO DE ZOOLÓGICO — DinoZoo VR
## ============================================================================
## Muestra la ficha técnica ilustrada (nombre, medidas, peso, dieta, período,
## comparación de escala y foto del modelo 3D) frente a cada hábitat.
## ============================================================================

@export var species_id: String = "trex":
	set(value):
		species_id = value
		if is_inside_tree():
			_apply_visuals()

@export var plaque_texture: Texture2D:
	set(value):
		plaque_texture = value
		if is_inside_tree():
			_apply_visuals()

@export var accent_color: Color = Color(0.18, 0.48, 0.31, 1.0):
	set(value):
		accent_color = value
		if is_inside_tree():
			_apply_visuals()

func _ready() -> void:
	_apply_visuals()

func _apply_visuals() -> void:
	var panel := get_node_or_null("DisplayPivot/CartelPanel") as MeshInstance3D
	var accent_bar := get_node_or_null("DisplayPivot/AccentBar") as MeshInstance3D

	var tex := plaque_texture
	if tex == null and species_id != "":
		var fallback_path := "res://assets/carteles/placas/cartel_%s.png" % species_id
		if ResourceLoader.exists(fallback_path):
			tex = load(fallback_path) as Texture2D

	if panel and tex:
		var panel_mat := StandardMaterial3D.new()
		panel_mat.albedo_texture = tex
		panel_mat.albedo_color = Color(0.94, 0.94, 0.94, 1.0)
		panel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		panel_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		panel.material_override = panel_mat

	if accent_bar:
		var bar_mat := StandardMaterial3D.new()
		bar_mat.albedo_color = accent_color
		bar_mat.roughness = 0.45
		accent_bar.material_override = bar_mat
