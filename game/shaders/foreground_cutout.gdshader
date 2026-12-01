shader_type canvas_item;
render_mode unshaded;

// Foreground sheet: a pixel curtain that sits in front of the player, with a
// circular hole punched around him so he stays visible, and a 4x4 Bayer dither
// ring fading the hole into the curtain instead of a hard circle.
//
// Two looks share this shader:
//   mode 0  falling water: vertical strands of beads, one phase per column,
//           brightness 0.10 .. 1.0 so the curtain is see-through.
//   mode 1  drifting sand: the same idea turned 90 degrees, one phase per 2x2
//           grain block, brightness 0.14 .. 1.0, plus a slow vertical banding.
//
// Everything is computed on whole sheet pixels (px = floor(UV * sheet_size)),
// so the pattern is discrete pixel art and never a smooth gradient.

uniform vec2 sheet_size = vec2(20.0, 56.0);
uniform vec2 player_local = vec2(-9999.0);
uniform float hole_radius = 11.0;
uniform float hole_feather = 5.0;
uniform float time_seconds = 0.0;
uniform int mode = 0;
uniform float opacity = 0.85;
uniform vec3 tint = vec3(0.42, 0.68, 0.92);
uniform float drift_speed = 1.0;

// Standard ordered 4x4 Bayer matrix: 0, 8, 2, 10 / 12, 4, 14, 6 / ...
const float BAYER[16] = float[16](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
);

// Integer hash (no sin(), so it is identical on every driver).
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Falling water: each column has its own seed, hence its own speed and length.
// `phase` walks down the column; a bead is the bright middle of one cycle and
// the gap between two beads stays almost transparent.
float pattern_water(vec2 px, float t) {
	float column = hash12(vec2(px.x, 3.0));
	float speed = 55.0 * drift_speed * (0.6 + 0.8 * column);
	float period = 4.0 + column * 6.0;
	float phase = fract((px.y + t * speed) / period);
	float bead = step(0.30, phase) * (1.0 - step(0.86, phase));
	// Break the bead ends per column so the curtain does not read as a grid.
	float uneven = hash12(vec2(px.x, floor(px.y / period)));
	// A little grain inside each column, re-rolled 8 times per second.
	float grain = hash12(px + vec2(floor(t * 8.0), 11.0));
	float lum = mix(0.18, 1.0, bead);
	lum *= mix(0.72, 1.0, uneven);
	lum *= mix(0.80, 1.0, grain);
	return clamp(lum, 0.18, 1.0);
}

// Drifting sand: the water curtain turned horizontal, with 2x2 grain blocks so
// the curtain reads as grains instead of rows, and one broad wave travelling
// down it.
float pattern_sand(vec2 px, float t) {
	vec2 block = floor(px / 2.0);
	float row = hash12(vec2(block.y, 9.0));
	float speed = 26.0 * drift_speed * (0.5 + 0.9 * row);
	float period = 6.0 + row * 8.0;
	float phase = fract((px.x + t * speed) / period);
	float streak = step(0.22, phase) * (1.0 - step(0.80, phase));
	float grain = hash12(block + vec2(floor(t * 6.0), 5.0));
	float band = 0.5 + 0.5 * sin(px.y * 0.42 + t * 0.9);
	float lum = mix(0.14, 1.0, streak);
	lum *= mix(0.70, 1.0, grain);
	lum *= mix(0.78, 1.10, band);
	return clamp(lum, 0.14, 1.0);
}

void fragment() {
	vec2 px = floor(UV * sheet_size);
	float t = time_seconds;
	float curtain = mode == 1 ? pattern_sand(px, t) : pattern_water(px, t);

	// Circular hole around the player. `ring` is 0 inside the hole, 1 outside.
	float d = distance(px + vec2(0.5), player_local);
	float ring = clamp((d - hole_radius) / max(hole_feather, 0.001), 0.0, 1.0);
	float a = curtain;
	if (ring <= 0.0) {
		// Inside the hole: fully clear, the player is visible.
		a = 0.0;
	} else if (ring < 1.0) {
		// The ring: keep only the pixels the Bayer threshold lets through, and
		// re-roll that threshold 8 times a second so the edge shimmers. The
		// floor keeps the ring legible on the faint water pattern, where the
		// curtain itself is only a few percent alpha.
		float b = BAYER[int(mod(px.y, 4.0)) * 4 + int(mod(px.x, 4.0))] / 16.0;
		float jit = (hash12(px + vec2(floor(t * 8.0), 0.0)) - 0.5) * 0.30;
		float edge = step(b, clamp(ring + jit, 0.0, 1.0));
		a = edge * max(a, 0.35);
	}
	COLOR = vec4(tint, a * opacity);
}
