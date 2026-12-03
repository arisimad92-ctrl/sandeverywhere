shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	float horizon_mask = smoothstep(0.42, 0.68, uv.y) * (1.0 - smoothstep(0.92, 0.99, uv.y));
	float slow_wave = sin(uv.y * 104.0 - TIME * 2.0 + sin(uv.x * 14.0 + TIME * 0.55) * 1.6);
	float fine_wave = sin(uv.y * 218.0 + TIME * 3.1 + uv.x * 27.0);
	float displacement = (slow_wave * 0.72 + fine_wave * 0.28) * 0.0038 * strength * horizon_mask;
	vec2 refracted_uv = clamp(uv + vec2(displacement, displacement * 0.16), vec2(0.001), vec2(0.999));
	COLOR = texture(screen_texture, refracted_uv);
}
