shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D sand_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D sand_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 sahara_tint : source_color = vec3(1.0, 0.90, 0.68);
uniform float normal_strength : hint_range(0.0, 1.0) = 0.30;

varying float terrain_height;

void vertex() {
    terrain_height = VERTEX.y;
}

void fragment() {
    vec3 photo_sand = texture(sand_albedo, UV).rgb;
    float dune_tone = clamp(1.0 + (terrain_height - 12.0) * 0.002, 0.94, 1.08);
    ALBEDO = photo_sand * sahara_tint * dune_tone;
    NORMAL_MAP = texture(sand_normal, UV).rgb;
    NORMAL_MAP_DEPTH = normal_strength;
    ROUGHNESS = 0.98;
}
