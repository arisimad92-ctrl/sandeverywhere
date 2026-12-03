shader_type sky;
// Cheap desert sky: gradient, sunset glow, visible sun, moon and stars.

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_dir = vec3(0.0, 0.5, -0.8);
uniform vec3 top_color : source_color = vec3(0.2, 0.4, 0.72);
uniform vec3 horizon_color : source_color = vec3(0.7, 0.76, 0.81);
uniform vec3 ground_color : source_color = vec3(0.78, 0.62, 0.44);
uniform vec3 glow_color : source_color = vec3(1.0, 0.45, 0.18);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float dusk = 0.0;
uniform float night = 0.0;
uniform float moon_amount = 0.0;
uniform float glare = 0.0;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	float up = max(EYEDIR.y, 0.0);
	vec3 col = mix(horizon_color, top_color, pow(up, 0.45));

	// Sunset glow sits on the sun's side of the horizon.
	vec2 eye_flat = normalize(EYEDIR.xz + vec2(0.00001));
	vec2 sun_flat = normalize(sun_dir.xz + vec2(0.00001));
	float side = pow(max(dot(eye_flat, sun_flat), 0.0), 3.0) * (1.0 - smoothstep(0.0, 0.35, up));
	col = mix(col, glow_color, side * dusk);

	float above = smoothstep(-0.01, 0.005, EYEDIR.y);

	// Sun: bright disk with a halo (a bit larger than real so it reads on screen).
	float sun_up = smoothstep(-0.05, 0.03, sun_dir.y);
	float sd = max(dot(EYEDIR, sun_dir), 0.0);
	col += sun_color * (pow(sd, 8.0) * 0.15 + pow(sd, 150.0) * (0.5 + glare)
			+ pow(sd, 2000.0) * 1.5) * sun_up;
	col += sun_color * smoothstep(0.99978, 0.99985, sd) * 25.0 * sun_up * above;

	// Stars.
	if (night > 0.01) {
		vec3 p = EYEDIR * 150.0;
		vec3 cell = floor(p);
		float star = step(0.992, hash(cell)) * (1.0 - smoothstep(0.15, 0.5, length(fract(p) - 0.5)));
		float brightness = 1.0 + 3.0 * hash(cell + vec3(7.0));
		col += vec3(0.85, 0.9, 1.0) * star * brightness * night * smoothstep(0.02, 0.2, EYEDIR.y);
	}

	// Moon: disk with soft darker patches and a faint halo.
	float md = max(dot(EYEDIR, moon_dir), 0.0);
	float disk = smoothstep(0.99968, 0.99975, md);
	float patches = 0.82 + 0.18 * sin(EYEDIR.x * 330.0 + 1.3) * sin(EYEDIR.y * 270.0 + EYEDIR.z * 190.0);
	col = mix(col, vec3(0.85, 0.88, 0.95) * patches * 2.2, disk * moon_amount * above);
	col += vec3(0.35, 0.45, 0.7) * pow(md, 600.0) * 0.25 * moon_amount;

	col = mix(col, ground_color, 1.0 - smoothstep(-0.08, 0.0, EYEDIR.y));
	COLOR = col;
}