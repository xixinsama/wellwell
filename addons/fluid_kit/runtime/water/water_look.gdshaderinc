// Painted look shared by the three water renderers.
//
// `WaterField` (one-row column texture), `WaterGrid` (cell texture) and
// `StaticWater` (authored rectangle) all draw with the same vocabulary, so a
// puddle, a simulated basin and a hand-placed block read as the same material:
//
//   * flat depth bands with a dithered seam, so the body reads as layered water
//     instead of one smooth gradient (a 320x180 pixel-art frame shows a smooth
//     vertical ramp as a dirty blur);
//   * a thin contour caustic web that drifts with time, fading with depth;
//   * one-pixel surface sparkles and sparse deep motes for life;
//   * the "submerged" overlay: the same water drawn in front of everything below
//     its surface, which is what puts the hero *inside* the pool instead of on
//     top of it.
//
// Everything is evaluated on whole world pixels on purpose. A pattern that
// interpolates across a pixel is a blur at this resolution.
//
// Pure functions only: each shader keeps its own uniforms, this file adds no
// state. Prefix `wl_` keeps them out of the way of the shaders' own helpers.

float wl_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Smooth value noise, one cell per `p` unit. Used at world-pixel scale.
float wl_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = wl_hash(i);
	float b = wl_hash(i + vec2(1.0, 0.0));
	float c = wl_hash(i + vec2(0.0, 1.0));
	float d = wl_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Colour of the water `below_surface` px below its surface.
//
// Four flat steps (shallow, mid, deep, abyss) instead of a gradient, one step per
// 12 px of depth, with a dithered 30% seam at the bottom of each step: the seam is
// what keeps the banding from reading as hard contour lines, and the dither is per
// world pixel so it stays pixel art. The band boundaries wobble by a few pixels
// along x, because a wide pool banded on exact rows reads as a ruler.
vec4 wl_band_color(
	float below_surface, vec2 world_px,
	vec4 shallow, vec4 mid, vec4 deep, vec4 abyss
) {
	float wobble = wl_noise(vec2(world_px.x * 0.017, 0.0)) * 5.0;
	float scaled = max(below_surface + wobble, 0.0) / 12.0;
	float level = min(floor(scaled), 3.0);
	float fraction = scaled - level;
	vec4 color = level < 1.0 ? shallow
		: (level < 2.0 ? mid : (level < 3.0 ? deep : abyss));
	vec4 next = level < 1.0 ? mid : (level < 2.0 ? deep : abyss);
	if (fraction > 0.70 && wl_hash(world_px + vec2(level * 13.0, 5.0)) < 0.46) {
		color = next;
	}
	return color;
}

// Thin bright contour where two drifting noise fields cross: the 2D read of
// caustics. Roughly 1-2 px wide at world scale, so it stays a line and not a
// glow. Returns 0..1, 1 on the contour.
float wl_caustic(vec2 world, float time_s) {
	vec2 p = world * vec2(0.055, 0.043);
	float drift = time_s * 0.055;
	float a = wl_noise(p + vec2(drift, drift * 0.35));
	float b = wl_noise(p * 1.7 - vec2(drift * 0.8, drift * 0.25) + vec2(11.0, 5.0));
	float crossing = abs(a - b);
	return 1.0 - smoothstep(0.0, 0.085, crossing);
}

// One-pixel specular dashes on the surface. They change a few times a second and
// never move smoothly, which is what a glint on a pixel-art waterline does.
float wl_sparkle(vec2 world, float time_s) {
	vec2 cell = floor(world);
	float phase = cell.x * 0.37 + cell.y * 1.7 + floor(time_s * 3.0) * 0.61;
	return step(0.93, wl_hash(vec2(phase, cell.y * 0.29 + cell.x * 0.11)));
}

// Sparse plankton drifting in the deep half, one pixel each.
float wl_mote(vec2 world, float time_s) {
	vec2 drift = vec2(sin(time_s * 0.4 + world.y * 0.07) * 2.0, -time_s * 2.2);
	return step(0.995, wl_hash(floor(world + drift)));
}

// The submerged overlay's colour: what the water in front of a sprite looks
// like. `below_surface` is px under the surface, `t` the normalized depth in the
// body, `lit` the room light at the pixel (0 dark, 1 lit).
//
// The tint is weak right under the surface and settles to the deep colour with
// depth. Its colour falls off harder than its opacity in a dark room: a dark pool
// must not paint a flat blue sheet, but the hero has to stay visibly *under* the
// water even where the lamps are dim. The overlay is drawn after the light pass
// (z 11 over z 8), so it applies this term itself.
vec4 wl_overlay_color(float below_surface, float t, float lit, vec4 shallow, vec4 deep) {
	float light = clamp(lit, 0.0, 1.0);
	float sink = clamp(below_surface / 26.0, 0.0, 1.0);
	vec3 color = mix(shallow.rgb, deep.rgb, clamp(sink * 0.75 + t * 0.25, 0.0, 1.0));
	color *= mix(0.50, 1.0, light);
	float alpha = mix(shallow.a, deep.a, clamp(sink * 0.85 + t * 0.15, 0.0, 1.0));
	alpha *= mix(0.65, 1.0, light);
	return vec4(color, clamp(alpha, 0.0, 0.72));
}
