shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

// ============================================================================
// HABITAT FORTNITE FOLIAGE SHADER — DinoZoo PCVR Forward+ (Optimizado)
// ============================================================================
// Muestreo de textura por plano dominante (2 muestreos totales en lugar de 6),
// desplazamiento eólico sin inverse() por vértice y translucidez solar.
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec4 base_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float tile_scale : hint_range(0.05, 2.5) = 0.42;
uniform float normal_strength : hint_range(0.0, 1.5) = 0.46;
uniform float roughness_val : hint_range(0.1, 1.0) = 0.72;
uniform float color_saturation : hint_range(0.8, 1.5) = 1.14;

uniform vec2 wind_dir = vec2(0.82, 0.57);
uniform float wind_speed : hint_range(0.0, 4.0) = 1.35;
uniform float wind_strength : hint_range(0.0, 0.35) = 0.08;
uniform float flutter_strength : hint_range(0.0, 0.15) = 0.024;

uniform float backlight_strength : hint_range(0.0, 1.2) = 0.42;
uniform vec3 backlight_color : source_color = vec3(0.78, 0.94, 0.34);
uniform float wrap_amount : hint_range(0.0, 0.6) = 0.28;
uniform float toon_blend : hint_range(0.0, 1.0) = 0.46;
uniform float toon_softness : hint_range(0.05, 0.8) = 0.38;
uniform vec3 shadow_tint : source_color = vec3(0.24, 0.38, 0.50);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.20;
uniform vec3 rim_color : source_color = vec3(0.96, 0.99, 0.82);

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_sun_lift;

void vertex() {
	vec3 col0 = MODEL_MATRIX[0].xyz;
	vec3 col1 = MODEL_MATRIX[1].xyz;
	vec3 col2 = MODEL_MATRIX[2].xyz;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 wdir = normalize(wind_dir);

	float phase = dot(wp.xz, wdir) * 0.14 - TIME * wind_speed;
	float gust_wave = sin(phase + sin(wp.x * 0.21 - wp.z * 0.18 + TIME * 0.65) * 1.1);
	float flutter = sin(wp.x * 2.3 + wp.y * 1.9 + wp.z * 2.1 + TIME * (wind_speed * 2.4));

	vec3 world_disp = vec3(
		wdir.x * (gust_wave * wind_strength + flutter * flutter_strength),
		cos(phase * 1.3 + wp.x * 0.55) * flutter_strength * 0.65,
		wdir.y * (gust_wave * wind_strength + flutter * flutter_strength)
	);

	// Conversión rápida mundo -> local sin inverse()
	vec3 sc_sq = vec3(
		max(dot(col0, col0), 0.0001),
		max(dot(col1, col1), 0.0001),
		max(dot(col2, col2), 0.0001)
	);
	mat3 w2l = mat3(col0 / sc_sq.x, col1 / sc_sq.y, col2 / sc_sq.z);
	VERTEX += transpose(w2l) * world_disp;

	v_world_pos = wp + world_disp;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float gust01 = gust_wave * 0.5 + 0.5;
	v_sun_lift = mix(0.94, 1.12, smoothstep(0.15, 0.85, gust01) * 0.55 + clamp(v_world_normal.y * 0.5 + 0.5, 0.0, 1.0) * 0.45);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	if (!FRONT_FACING) {
		wn = -wn;
	}
	vec3 aw = abs(wn);

	// Proyección rápida por eje dominante (2 muestreos totales en lugar de 6)
	vec2 uv_dom;
	vec3 world_perturb;
	if (aw.y >= aw.x && aw.y >= aw.z) {
		uv_dom = v_world_pos.xz * tile_scale;
		vec2 nxy = texture(normal_tex, uv_dom).xy * 2.0 - 1.0;
		world_perturb = vec3(nxy.x, 0.0, nxy.y * (wn.y >= 0.0 ? 1.0 : -1.0));
	} else if (aw.x >= aw.z) {
		uv_dom = v_world_pos.zy * tile_scale;
		vec2 nxy = texture(normal_tex, uv_dom).xy * 2.0 - 1.0;
		world_perturb = vec3(0.0, nxy.y, nxy.x * (wn.x >= 0.0 ? 1.0 : -1.0));
	} else {
		uv_dom = v_world_pos.xy * tile_scale;
		vec2 nxy = texture(normal_tex, uv_dom).xy * 2.0 - 1.0;
		world_perturb = vec3(nxy.x * (wn.z >= 0.0 ? 1.0 : -1.0), nxy.y, 0.0);
	}

	vec3 tex_col = texture(albedo_tex, uv_dom).rgb;
	vec3 perturbed_wn = normalize(wn + world_perturb * normal_strength);
	NORMAL = normalize((VIEW_MATRIX * vec4(perturbed_wn, 0.0)).xyz);

	vec3 col = tex_col * base_tint.rgb * v_sun_lift;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = clamp(mix(vec3(lum), col, color_saturation), vec3(0.0), vec3(1.0));

	ALBEDO = col;
	ROUGHNESS = roughness_val;
	METALLIC = 0.0;
	SPECULAR = 0.30;
}

void light() {
	float wrap_nl = clamp((dot(NORMAL, LIGHT) + wrap_amount) / (1.0 + wrap_amount), 0.0, 1.0);
	float ramp = smoothstep(0.08, 0.08 + toon_softness, wrap_nl) * 0.65
		+ smoothstep(0.54, 0.54 + toon_softness * 0.72, wrap_nl) * 0.35;
	float lit = mix(wrap_nl, ramp, toon_blend);

	float sss = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 2.5) * backlight_strength * ATTENUATION;
	vec3 foliage_sss = ALBEDO * backlight_color * sss;

	DIFFUSE_LIGHT += (ALBEDO * (lit * ATTENUATION + shadow_tint * 0.12 * (1.0 - lit) * ATTENUATION) + foliage_sss) * LIGHT_COLOR / PI;

	vec3 H = normalize(LIGHT + VIEW);
	float ndoth = max(dot(NORMAL, H), 0.0);
	float spec_val = pow(ndoth, mix(90.0, 12.0, ROUGHNESS)) * 0.14 * smoothstep(0.0, 0.3, lit);
	float rim = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 3.0) * smoothstep(-0.2, 0.45, dot(NORMAL, LIGHT)) * ATTENUATION * rim_strength;

	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * spec_val + rim_color * LIGHT_COLOR * rim * 0.36;
}
