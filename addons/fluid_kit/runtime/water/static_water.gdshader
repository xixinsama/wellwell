shader_type canvas_item;
render_mode unshaded;

// Static water body: a rectangle of water that never moves and never falls.
//
// Unlike the simulated grid, nothing here is read from a height field: the body
// is exactly the authored rectangle, the surface is an undulating line along its
// top edge, and the colour deepens with the distance below that line. That is
// what lets a block sit in mid-air.
//
// Everything is computed on whole pixels (`px = floor(UV * body_size)`), so the
// body is discrete pixel art and the surface line is exactly one pixel tall.

uniform vec2 body_size = vec2(64.0, 32.0);
uniform float time_seconds = 0.0;

uniform vec3 shallow_color = vec3(0.24, 0.66, 0.95);
uniform vec3 deep_color = vec3(0.04, 0.16, 0.42);
uniform vec3 surface_color = vec3(0.85, 0.97, 1.0);
uniform vec3 foam_color = vec3(0.96, 1.0, 1.0);
uniform float body_alpha = 0.86;
uniform vec4 tint : source_color = vec4(1.0);

// Surface wobble: amplitude in pixels, size of one wave in pixels, and speed.
uniform float wave_height = 2.0;
uniform float wave_length = 26.0;
uniform float wave_speed = 1.35;
// Thickness of the bright line that reads as the surface.
uniform float surface_thickness = 1.0;
uniform float caustic_strength = 0.10;

// Two out-of-phase sines, so the crest does not look like a single travelling
// wave and does not visibly loop.
float surface_offset(float x) {
	float phase = (x / max(wave_length, 1.0)) * TAU + time_seconds * wave_speed;
	return sin(phase) * 0.55 + sin(phase * 0.53 + 1.7) * 0.45;
}

void fragment() {
	vec2 px = floor(UV * body_size);
	float surface = max(wave_height * 0.5, 0.0) + surface_offset(px.x) * wave_height * 0.5;
	float depth = px.y - surface;
	if (depth < 0.0) {
		COLOR = vec4(0.0);
	} else {
		float normalized = clamp(depth / max(body_size.y, 1.0), 0.0, 1.0);
		vec3 body = mix(shallow_color, deep_color, smoothstep(0.05, 1.0, normalized));
		// Drifting caustic bands, quantised to a hard step so they stay pixel art
		// instead of turning into a smooth gradient.
		float c1 = sin(px.x * 0.34 + px.y * 0.21 - time_seconds * 1.15);
		float c2 = sin(px.x * 0.17 - px.y * 0.29 + time_seconds * 0.83);
		float caustic = step(0.70, c1 * c2);
		body += caustic * caustic_strength * (1.0 - normalized) * foam_color;
		if (depth < surface_thickness) {
			body = mix(body, surface_color, 0.92);
		}
		COLOR = vec4(body * tint.rgb, body_alpha * tint.a);
	}
}
