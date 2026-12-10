shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// ============================================================================
// DINO STYLIZED PBR SHADER — DinoZoo PCVR Forward+
// ============================================================================
// Combina relieve 4K de escamas (a profundidad suave 0.5x) y mapas ORM con
// sombreado semi-estilizado tipo animación (rampa suave + tinte frío en sombras
// + Fresnel rim sutil) sobre los modelos low-poly con normales suavizadas.
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform float normal_scale : hint_range(0.0, 2.0) = 0.68;
uniform float color_lift : hint_range(0.8, 1.5) = 1.16;
uniform float color_saturation : hint_range(0.8, 1.5) = 1.18;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.40;
uniform float roughness_bias : hint_range(-0.2, 0.3) = 0.08;

uniform float wrap_amount : hint_range(0.0, 0.5) = 0.22;
uniform float toon_blend : hint_range(0.0, 1.0) = 0.52;
uniform float toon_softness : hint_range(0.05, 0.8) = 0.34;
uniform vec3 shadow_tint : source_color = vec3(0.28, 0.36, 0.52);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.26;
uniform vec3 rim_color : source_color = vec3(0.95, 0.97, 0.88);
uniform float wet_clearcoat : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 col = texture(albedo_tex, UV).rgb;
	col = pow(max(col, vec3(0.0001)), vec3(0.66));
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(lum), col, color_saturation * 0.95);
	col = clamp(col * (color_lift * 1.18) + vec3(0.025), vec3(0.0), vec3(0.95));

	vec3 orm = texture(orm_tex, UV).rgb;
	float rough = clamp(max(orm.g + 0.28, 0.88), 0.88, 0.98);

	ALBEDO = col;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	AO = mix(1.0, max(orm.r, 0.48), ao_strength * 0.65);
	AO_LIGHT_AFFECT = 0.20;
	SPECULAR = 0.03;
}

void light() {
	float eff_wrap = max(wrap_amount, 0.42);
	float ndotl = dot(NORMAL, LIGHT);
	float wrap_nl = clamp((ndotl + eff_wrap) / (1.0 + eff_wrap), 0.0, 1.0);
	float ramp = smoothstep(0.06, 0.06 + toon_softness, wrap_nl) * 0.62
		+ smoothstep(0.52, 0.52 + toon_softness * 0.72, wrap_nl) * 0.38;
	float lit = mix(wrap_nl, ramp, toon_blend * 0.65);

	float direct = lit * ATTENUATION;
	vec3 bounce_col = mix(shadow_tint, vec3(0.80, 0.86, 0.94), 0.50);
	vec3 fill_term = bounce_col * (0.20 + 0.14 * wrap_nl) * (1.0 - direct * 0.75);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * (direct * 1.18 + fill_term) / PI;
	SPECULAR_LIGHT += vec3(0.0);
}
