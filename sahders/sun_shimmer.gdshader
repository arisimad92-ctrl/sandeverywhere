shader_type spatial;
// Heat shimmer + faint desert mirage. For Forward+ / Mobile renderers.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D noise_tex : repeat_enable, filter_linear;

uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float strength : hint_range(0.0, 0.02) = 0.0045;
uniform float rise_speed = 0.35;
uniform float near_distance = 12.0;
uniform float far_distance = 55.0;
uniform float band_height : hint_range(0.02, 0.4) = 0.12;
uniform float mirage_strength : hint_range(0.0, 1.0) = 0.55;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	float dist = length(view.xyz);
	vec3 dir = normalize((INV_VIEW_MATRIX * vec4(view.xyz, 0.0)).xyz);

	// Only distant things near the horizon shimmer.
	float band = 1.0 - smoothstep(0.0, band_height, abs(dir.y + 0.02));
	float mask = band * smoothstep(near_distance, far_distance, dist) * amount;
	if (mask < 0.01) {
		discard;
	}

	vec2 n_uv = SCREEN_UV * vec2(5.0, 11.0) + vec2(0.0, TIME * rise_speed);
	float n1 = textureLod(noise_tex, n_uv, 0.0).r;
	float n2 = textureLod(noise_tex, n_uv * 1.7 + vec2(0.37, TIME * rise_speed * 0.8), 0.0).r;
	vec2 offset = vec2((n1 - 0.5) * 0.5, n2 - 0.5) * 2.0 * strength * mask;
	vec3 color = textureLod(screen_tex, SCREEN_UV + offset, 0.0).rgb;

	// Mirage: a thin strip of far ground mirrors the sky, like shallow water.
	float strip = smoothstep(-0.035, -0.012, dir.y) * (1.0 - smoothstep(-0.006, 0.0, dir.y));
	float mirage = strip * smoothstep(far_distance, far_distance * 2.0, dist)
			* smoothstep(0.5, 1.0, amount) * mirage_strength;
	if (mirage > 0.01) {
		vec3 m_view = (VIEW_MATRIX * vec4(dir.x, -dir.y + 0.008, dir.z, 0.0)).xyz;
		vec4 clip = PROJECTION_MATRIX * vec4(m_view, 1.0);
		vec2 m_uv = clip.xy / clip.w * 0.5 + 0.5 + offset * 2.0;
		color = mix(color, textureLod(screen_tex, clamp(m_uv, vec2(0.0), vec2(1.0)), 0.0).rgb,
				mirage * smoothstep(0.35, 0.65, n1 + 0.15));
	}
	ALBEDO = color;
}