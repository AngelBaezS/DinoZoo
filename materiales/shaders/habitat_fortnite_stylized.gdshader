shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// ============================================================================
// HABITAT FORTNITE STYLIZED SHADER — DinoZoo PCVR Forward+ (Ultra-Optimizado)
// ============================================================================
// Proyección rápida por 1 plano dominante (2 muestreos por píxel en sólidos)
// y pasto de hábitat 100% estático (sin desplazamiento UV ni olas por TIME).
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec4 base_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float tile_scale : hint_range(0.02, 2.0) = 0.24;
uniform float normal_strength : hint_range(0.0, 1.5) = 0.55;
uniform float roughness_val : hint_range(0.05, 1.0) = 0.82;
uniform float metallic_val : hint_range(0.0, 1.0) = 0.0;
uniform float specular_val : hint_range(0.0, 1.0) = 0.42;
uniform float dual_scale_blend : hint_range(0.0, 1.0) = 0.45;
uniform float color_saturation : hint_range(0.8, 1.5) = 1.10;

uniform bool is_grass_surface = false;
uniform vec2 wind_dir = vec2(0.82, 0.57);
uniform float wind_speed : hint_range(0.0, 4.0) = 1.35;
uniform float wind_shimmer : hint_range(0.0, 0.35) = 0.14;

uniform float top_moss_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 top_moss_color : source_color = vec3(0.32, 0.54, 0.22);

uniform float wrap_amount : hint_range(0.0, 0.5) = 0.20;
uniform float toon_blend : hint_range(0.0, 1.0) = 0.44;
uniform float toon_softness : hint_range(0.05, 0.8) = 0.36;
uniform vec3 shadow_tint : source_color = vec3(0.28, 0.37, 0.54);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.16;
uniform vec3 rim_color : source_color = vec3(0.96, 0.97, 0.88);

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_macro_mix;
varying vec3 v_grass_mult;

float _hab_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float _hab_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(_hab_hash(i), _hab_hash(i + vec2(1.0, 0.0)), u.x),
		mix(_hab_hash(i + vec2(0.0, 1.0)), _hab_hash(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

vec3 _axis_perturb(int ax, vec2 nxy, float sx, float sy, float sz) {
	if (ax == 0) {
		return vec3(0.0, nxy.y, nxy.x * sx);
	} else if (ax == 1) {
		return vec3(nxy.x, 0.0, nxy.y * sy);
	}
	return vec3(nxy.x * sz, nxy.y, 0.0);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);

	float macro_n = _hab_noise(v_world_pos.xz * 0.025 + vec2(v_world_pos.y * 0.02, 1.7));
	v_macro_mix = smoothstep(0.26, 0.74, macro_n);

	if (is_grass_surface) {
		float biome_n = _hab_noise(v_world_pos.xz * 0.016 + vec2(3.7, 8.1));
		v_grass_mult = mix(vec3(0.88, 0.96, 0.90), vec3(1.08, 1.12, 0.89), smoothstep(0.25, 0.78, biome_n));
	} else {
		v_grass_mult = vec3(1.0);
	}
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	float sx = wn.x >= 0.0 ? 1.0 : -1.0;
	float sy = wn.y >= 0.0 ? 1.0 : -1.0;
	float sz = wn.z >= 0.0 ? 1.0 : -1.0;

	vec3 tex_col;
	vec3 world_perturb;

	if (is_grass_surface) {
		vec2 uv1 = v_world_pos.xz * tile_scale;
		const mat2 rot37 = mat2(vec2(0.7986355, 0.6018150), vec2(-0.6018150, 0.7986355));
		vec2 uv2 = (rot37 * v_world_pos.xz) * (tile_scale * 0.41);
		float m_blend = v_macro_mix * dual_scale_blend;

		tex_col = mix(texture(albedo_tex, uv1).rgb, texture(albedo_tex, uv2).rgb, m_blend);
		vec2 n1 = texture(normal_tex, uv1).xy * 2.0 - 1.0;
		vec2 n2 = texture(normal_tex, uv2).xy * 2.0 - 1.0;
		vec2 n2r = vec2(n2.x * 0.7986355 + n2.y * 0.6018150, -n2.x * 0.6018150 + n2.y * 0.7986355);
		vec2 n_xy = mix(n1, n2r, m_blend);
		world_perturb = vec3(n_xy.x, 0.0, n_xy.y * sy);
	} else {
		// Proyección rápida por 1 plano dominante (2 muestreos totales por píxel)
		vec3 aw = abs(wn);
		vec2 uv0;
		int ax0;
		if (aw.y >= aw.x && aw.y >= aw.z) {
			ax0 = 1; uv0 = v_world_pos.xz * tile_scale;
		} else if (aw.x >= aw.z) {
			ax0 = 0; uv0 = v_world_pos.zy * tile_scale;
		} else {
			ax0 = 2; uv0 = v_world_pos.xy * tile_scale;
		}

		tex_col = texture(albedo_tex, uv0).rgb;
		vec2 n0 = texture(normal_tex, uv0).xy * 2.0 - 1.0;
		world_perturb = _axis_perturb(ax0, n0, sx, sy, sz);
	}

	vec3 col = tex_col * base_tint.rgb * v_grass_mult;

	if (top_moss_strength > 0.001) {
		float moss_mask = smoothstep(0.56, 0.88, wn.y) * smoothstep(0.20, 0.72, v_macro_mix) * top_moss_strength;
		col = mix(col, top_moss_color * (0.85 + 0.30 * tex_col.g), moss_mask);
	}

	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = clamp(mix(vec3(lum), col, color_saturation), vec3(0.0), vec3(1.0));

	vec3 perturbed_wn = normalize(wn + world_perturb * normal_strength);
	NORMAL = normalize((VIEW_MATRIX * vec4(perturbed_wn, 0.0)).xyz);

	ALBEDO = col;
	ROUGHNESS = roughness_val;
	METALLIC = metallic_val;
	SPECULAR = specular_val;
}

void light() {
	float wrap_nl = clamp((dot(NORMAL, LIGHT) + wrap_amount) / (1.0 + wrap_amount), 0.0, 1.0);
	float ramp = smoothstep(0.08, 0.08 + toon_softness, wrap_nl) * 0.66
		+ smoothstep(0.56, 0.56 + toon_softness * 0.72, wrap_nl) * 0.34;
	float lit = mix(wrap_nl, ramp, toon_blend);

	float diff_scale = 1.0 - METALLIC * 0.78;
	DIFFUSE_LIGHT += ALBEDO * diff_scale * LIGHT_COLOR * (lit * ATTENUATION + shadow_tint * 0.11 * (1.0 - lit) * ATTENUATION) / PI;

	vec3 H = normalize(LIGHT + VIEW);
	float ndoth = max(dot(NORMAL, H), 0.0);
	float spec_pow = mix(180.0, 10.0, ROUGHNESS);
	float spec_int = mix(0.88, 0.10, ROUGHNESS);
	vec3 spec_tint = mix(vec3(1.0), ALBEDO, METALLIC);
	float spec_val = pow(ndoth, spec_pow) * spec_int * smoothstep(0.0, 0.25, lit);
	float rim = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 3.4) * smoothstep(-0.15, 0.45, dot(NORMAL, LIGHT)) * ATTENUATION * rim_strength;

	SPECULAR_LIGHT += spec_tint * LIGHT_COLOR * ATTENUATION * spec_val + rim_color * LIGHT_COLOR * rim * 0.34;
}
