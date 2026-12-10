shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

// ============================================================================
// PARK ANIMATED 3D GRASS — DinoZoo VR (Optimizado Forward+ Estilo Fortnite)
// ============================================================================
// Geometría ligera con cálculo de ruido, bioma, viento y empuje en vertex(),
// dejando fragment() mínimo para máximo rendimiento con MSAA y VR estéreo.
// ============================================================================

uniform vec3 root_color : source_color = vec3(0.24, 0.50, 0.17);
uniform vec3 tip_color_a : source_color = vec3(0.46, 0.78, 0.21);
uniform vec3 tip_color_b : source_color = vec3(0.64, 0.86, 0.24);
uniform vec2 wind_dir = vec2(0.82, 0.57);
uniform float wind_speed : hint_range(0.0, 4.0) = 1.35;
uniform float wind_strength : hint_range(0.0, 1.0) = 0.26;
uniform float flutter_strength : hint_range(0.0, 0.3) = 0.055;
uniform float fade_start_dist : hint_range(8.0, 150.0) = 26.0;
uniform float fade_end_dist : hint_range(12.0, 180.0) = 40.0;
uniform vec3 player_world_pos = vec3(1000000.0, 1000000.0, 1000000.0);
uniform float player_push_radius : hint_range(0.2, 5.0) = 1.75;
uniform float player_push_strength : hint_range(0.0, 1.5) = 0.40;

varying vec3 v_col;
varying float v_h;

float _grass_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float _grass_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = _grass_hash(i);
	float b = _grass_hash(i + vec2(1.0, 0.0));
	float c = _grass_hash(i + vec2(0.0, 1.0));
	float d = _grass_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void vertex() {
	vec3 col0 = MODEL_MATRIX[0].xyz;
	vec3 col1 = MODEL_MATRIX[1].xyz;
	vec3 col2 = MODEL_MATRIX[2].xyz;
	vec3 inst_pos = MODEL_MATRIX[3].xyz;

	float cam_dist = length(inst_pos - CAMERA_POSITION_WORLD);
	float fade = smoothstep(fade_end_dist, fade_start_dist, cam_dist);

	float h = clamp(UV.y, 0.0, 1.0);
	float bend = h * h;

	VERTEX *= fade;

	vec2 wdir = normalize(wind_dir);
	float w_phase = dot(inst_pos.xz, wdir) * 0.11 - TIME * wind_speed;
	float wind_wave = sin(w_phase + sin(inst_pos.x * 0.045 - inst_pos.z * 0.038 + TIME * 0.45) * 1.4) * 0.5 + 0.5;
	float gust = smoothstep(0.32, 0.88, wind_wave);
	float flutter = sin(TIME * (wind_speed * 2.5) + INSTANCE_CUSTOM.b * 6.283185 + VERTEX.x * 3.5) * flutter_strength;
	float sway_amt = ((gust - 0.18) * wind_strength + flutter) * fade;

	// Transformación rápida mundo -> local sin inverse() por vértice
	vec3 sc_sq = vec3(
		max(dot(col0, col0), 0.0001),
		max(dot(col1, col1), 0.0001),
		max(dot(col2, col2), 0.0001)
	);
	mat3 world_to_local = mat3(col0 / sc_sq.x, col1 / sc_sq.y, col2 / sc_sq.z);

	vec3 world_wind = vec3(wdir.x, 0.0, wdir.y) * sway_amt;
	VERTEX += (transpose(world_to_local) * world_wind) * bend;
	VERTEX.y -= bend * abs(sway_amt) * 0.22;

	vec2 p_delta = inst_pos.xz - player_world_pos.xz;
	float p_dist = length(p_delta);
	if (p_dist < player_push_radius && abs(inst_pos.y - player_world_pos.y) < 2.5) {
		float push_w = smoothstep(player_push_radius, 0.15, p_dist) * player_push_strength * bend * fade;
		vec2 push_dir = p_dist > 0.001 ? (p_delta / p_dist) : vec2(1.0, 0.0);
		vec3 world_push = vec3(push_dir.x, -0.35, push_dir.y) * push_w;
		VERTEX += transpose(world_to_local) * world_push;
	}

	// Color y bioma calculados en vertex() para fragment() ultra rápido
	vec3 tip_col = mix(tip_color_a, tip_color_b, INSTANCE_CUSTOM.r);
	vec3 col = mix(root_color, tip_col, smoothstep(0.0, 0.85, h));
	float biome_n = _grass_noise(inst_pos.xz * 0.014 + vec2(4.2, 9.7));
	vec3 biome_tint = mix(vec3(0.84, 0.95, 0.88), vec3(1.09, 1.13, 0.88), smoothstep(0.25, 0.78, biome_n));
	col = col * biome_tint + vec3(0.09, 0.11, 0.02) * gust * h;

	v_col = clamp(col, vec3(0.0), vec3(1.0));
	v_h = h;
}

void fragment() {
	ALBEDO = v_col;
	ROUGHNESS = mix(0.86, 0.56, v_h);
	METALLIC = 0.0;
	SPECULAR = 0.35;
	BACKLIGHT = vec3(0.28, 0.44, 0.12) * v_h;
}
