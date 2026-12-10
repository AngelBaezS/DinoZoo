shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// ============================================================================
// TERRAIN HABITAT CUTOUT + ANIMATED FORTNITE MEADOW GROUND (Godot 4.7 Forward+)
// ============================================================================
// Combina el recorte pixel-perfect OBB bajo hasta 32 hábitats con textura
// estilizada tipo Fortnite en espacio mundial XZ, anti-tiling dual, normal map
// y olas animadas de viento sincronizadas con el pasto 3D.
// ============================================================================

uniform vec4 albedo_color : source_color = vec4(0.25, 0.45, 0.12, 1.0);
uniform float roughness_val : hint_range(0.0, 1.0) = 0.92;
uniform float metallic_val : hint_range(0.0, 1.0) = 0.0;
uniform bool use_albedo_tex = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;

// Suelo animado estilo Fortnite (activado en superficies de pasto de Terrain)
uniform bool grass_ground_enabled = false;
uniform sampler2D grass_albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grass_tile_scale : hint_range(0.02, 0.5) = 0.16;
uniform float grass_normal_strength : hint_range(0.0, 1.5) = 0.55;
uniform float grass_wind_speed : hint_range(0.0, 4.0) = 1.35;
uniform float grass_wind_strength : hint_range(0.0, 0.35) = 0.14;
uniform vec2 grass_wind_dir = vec2(0.82, 0.57);

// Parámetros PBR (estilo animado desactivado por defecto en PCVR Forward+)
uniform bool toon_enabled = false;
uniform float color_vibrance : hint_range(0.8, 1.35) = 1.08;
uniform vec3 shadow_tint : source_color = vec3(0.34, 0.43, 0.56);
uniform vec3 mid_tint : source_color = vec3(0.74, 0.75, 0.76);
uniform vec3 highlight_tint : source_color = vec3(0.96, 0.94, 0.88);
uniform float shadow_threshold : hint_range(-0.4, 0.6) = -0.05;
uniform float highlight_threshold : hint_range(0.2, 0.95) = 0.54;
uniform float band_smoothness : hint_range(0.005, 0.15) = 0.045;
uniform vec3 rim_color : source_color = vec3(1.0, 0.96, 0.86);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.08;

// Hasta 32 hábitats con recorte OBB orientado (cualquier tamaño y rotación Y)
const int MAX_CUTOUTS = 32;
uniform int cutout_count = 0;
uniform vec4 all_cutouts_bounds = vec4(1.0, -1.0, 1.0, -1.0);
uniform vec4 cutout_centers_rot[32];
uniform vec4 cutout_extents_y[32];

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_macro_mix;
varying vec3 v_biome_mult;

float _meadow_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float _meadow_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = _meadow_hash(i);
	float b = _meadow_hash(i + vec2(1.0, 0.0));
	float c = _meadow_hash(i + vec2(0.0, 1.0));
	float d = _meadow_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);

	if (grass_ground_enabled) {
		v_macro_mix = smoothstep(0.28, 0.72, _meadow_noise(v_world_pos.xz * 0.022)) * 0.55;

		float biome_n = _meadow_noise(v_world_pos.xz * 0.014 + vec2(4.2, 9.7));
		vec3 biome_tint = mix(vec3(0.84, 0.95, 0.88), vec3(1.09, 1.13, 0.88), smoothstep(0.25, 0.78, biome_n));
		vec3 zone_tint = mix(vec3(1.0), clamp(albedo_color.rgb / vec3(0.48, 0.68, 0.33), vec3(0.78), vec3(1.20)), 0.45);
		v_biome_mult = biome_tint * zone_tint;
	} else {
		v_macro_mix = 0.0;
		v_biome_mult = vec3(1.0);
	}
}

void fragment() {
	if (cutout_count > 0 && v_world_pos.x >= all_cutouts_bounds.x && v_world_pos.x <= all_cutouts_bounds.y && v_world_pos.z >= all_cutouts_bounds.z && v_world_pos.z <= all_cutouts_bounds.w) {
		for (int i = 0; i < MAX_CUTOUTS; i++) {
			if (i >= cutout_count) {
				break;
			}
			vec4 ey = cutout_extents_y[i];
			if (v_world_pos.y >= ey.z && v_world_pos.y <= ey.w) {
				vec4 cr = cutout_centers_rot[i];
				vec2 d = v_world_pos.xz - cr.xy;
				float lx = d.x * cr.z + d.y * cr.w;
				float lz = -d.x * cr.w + d.y * cr.z;
				if (abs(lx) <= ey.x && abs(lz) <= ey.y) {
					discard;
				}
			}
		}
	}

	vec3 col = albedo_color.rgb;
	if (use_albedo_tex) {
		col *= texture(albedo_tex, UV).rgb;
	}

	if (grass_ground_enabled) {
		// Muestreo dual rotado 37 deg en espacio mundial XZ para eliminar repetición en 2 km (estático)
		vec2 uv1 = v_world_pos.xz * grass_tile_scale;
		const mat2 rot37 = mat2(vec2(0.7986355, 0.6018150), vec2(-0.6018150, 0.7986355));
		vec2 uv2 = (rot37 * v_world_pos.xz) * (grass_tile_scale * 0.39);

		vec3 grass_tex_col = mix(
			texture(grass_albedo_tex, uv1).rgb,
			texture(grass_albedo_tex, uv2).rgb,
			v_macro_mix
		);

		col = grass_tex_col * v_biome_mult;

		// Normal map en espacio mundial XZ (Terrain_Mesh no tiene UV ni tangentes)
		vec2 n1 = texture(grass_normal_tex, uv1).xy * 2.0 - 1.0;
		vec2 n2 = texture(grass_normal_tex, uv2).xy * 2.0 - 1.0;
		vec2 n2_rot = vec2(n2.x * 0.7986355 + n2.y * 0.6018150, -n2.x * 0.6018150 + n2.y * 0.7986355);
		vec2 n_xy = mix(n1, n2_rot, v_macro_mix);
		vec3 perturbed_world_n = normalize(v_world_normal + vec3(n_xy.x, 0.0, n_xy.y) * grass_normal_strength);
		NORMAL = normalize((VIEW_MATRIX * vec4(perturbed_world_n, 0.0)).xyz);

		ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
		ROUGHNESS = 0.90;
		METALLIC = 0.0;
		SPECULAR = 0.14;
	} else {
		if (toon_enabled) {
			float luma = dot(col, vec3(0.299, 0.587, 0.114));
			col = clamp(mix(vec3(luma), col, color_vibrance), vec3(0.0), vec3(1.0));
		}

		ALBEDO = col;
		ROUGHNESS = toon_enabled ? 1.0 : roughness_val;
		METALLIC = toon_enabled ? 0.0 : metallic_val;
		SPECULAR = toon_enabled ? 0.0 : 0.45;
	}
}
