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
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = clamp(mix(vec3(lum), col, color_saturation) * color_lift, vec3(0.0), vec3(1.0));

	vec3 orm = texture(orm_tex, UV).rgb;
	float rough = clamp(max(orm.g + 0.28, 0.88), 0.88, 0.98);

	ALBEDO = col;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	AO = mix(1.0, orm.r, ao_strength);
	AO_LIGHT_AFFECT = 0.45;
	SPECULAR = 0.03;
}

void light() {
	float wrap_nl = clamp((dot(NORMAL, LIGHT) + wrap_amount) / (1.0 + wrap_amount), 0.0, 1.0);
	float ramp = smoothstep(0.08, 0.08 + toon_softness, wrap_nl) * 0.66
		+ smoothstep(0.56, 0.56 + toon_softness * 0.72, wrap_nl) * 0.34;
	float lit = mix(wrap_nl, ramp, toon_blend);

	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * (lit * ATTENUATION + shadow_tint * 0.10 * (1.0 - lit) * ATTENUATION) / PI;
	SPECULAR_LIGHT += vec3(0.0);
}
