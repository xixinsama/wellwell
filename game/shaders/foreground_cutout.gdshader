shader_type canvas_item;
render_mode unshaded;

// Foreground sheet: vertical water strands falling in front of the player, with a
// circular hole punched around him and a 4x4 Bayer dither ring.
//
// The curtain is a field of independent 1 px strands, never a distortion of what
// is behind it: every strand has its own colour tier, its own dash rhythm, its own
// start offset and its own speed. Gaps between strands are fully transparent, so
// the player behind the water shows through untouched instead of looking warped.
//
// Three tiers, painted in this order (dimmest first):
//   grain  the dense shimmer: a strand every other pixel, short dashes, very faint;
//   veil   extra, more transparent strands sitting between the bright ones, which
//          is what gives the curtain its light/dark depth;
//   core   the bright dashed lines the eye reads as the water.
//
// Sand is the core tier alone: 1 px line every 2 px, 2 px of dash, 2 px of gap.
//
// Everything is computed on whole pixels (`px = floor(UV * sheet_size)`) and the
// scroll is floored, so the strands jump one pixel at a time.

uniform vec2 sheet_size = vec2(30.0, 72.0);
uniform vec2 player_local = vec2(-9999.0);
uniform float hole_radius = 11.0;
uniform float hole_feather = 5.0;
uniform float time_seconds = 0.0;
uniform int mode = 0;
uniform float opacity = 0.9;
uniform vec3 tint = vec3(1.0);
uniform float drift_speed = 1.0;

uniform vec3 water_color = vec3(0.36, 0.72, 0.95);
uniform vec3 sand_color = vec3(0.86, 0.70, 0.42);

// Core tier: the bright dashed lines.
uniform float line_period = 6.0;
uniform float line_width = 1.0;
uniform float dash_on = 16.0;
uniform float dash_off = 16.0;
uniform float fall_speed = 68.0;
uniform float line_stagger = 26.0;
uniform float line_speed_spread = 0.5;

// Veil tier: more transparent strands between the bright ones.
uniform float veil_alpha = 0.30;
uniform float veil_offset = 3.0;
uniform float veil_dash_on = 22.0;
uniform float veil_dash_off = 10.0;
uniform float veil_speed = 52.0;
uniform float veil_stagger = 30.0;
uniform float veil_spread = 0.55;

// Grain tier: the dense, very faint shimmer.
uniform float grain_alpha = 0.14;
uniform float grain_period = 2.0;
uniform float grain_dash_on = 3.0;
uniform float grain_dash_off = 5.0;
uniform float grain_speed = 40.0;
uniform float grain_stagger = 4.0;
uniform float grain_spread = 0.8;

// Wobble (layer 1): the grain tier's dash phase is pushed up and down by a sine
// wave that runs across the sheet, so neighbouring strands form a wave instead of
// independent noise.
uniform float wave_amp = 2.5;
uniform float wave_length = 18.0;
uniform float wave_rate = 2.0;

// Slow wave (layer 3): a long horizontal sine pushing the whole pattern sideways
// by a pixel, and the wave itself travels downward with the water.
uniform float drift_amp = 1.0;
uniform float drift_length = 44.0;
uniform float drift_wave_speed = 26.0;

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

// One tier of strands. Returns 1 on a lit strand pixel, 0 in the gaps.
//
// `offset` slides the whole tier sideways (the veil sits between the core lines),
// `seed` keeps the tiers from sharing phases, and every strand draws its own
// stagger and speed, so the curtain falls in waves instead of as one wall.
// `wave_shift` pushes the whole tier's dash phase up or down; that is the sine
// wave the grain tier rides on.
float strand(
	vec2 px,
	float offset,
	float period,
	float width,
	float on,
	float off,
	float speed,
	float stagger,
	float spread,
	float seed,
	float wave_shift
) {
	float x = px.x - offset;
	float safe_period = max(period, 1.0);
	if (mod(x, safe_period) >= max(width, 1.0)) {
		return 0.0;
	}
	float index = floor(x / safe_period);
	float phase = round((hash12(vec2(index, seed)) - 0.5) * 2.0 * stagger);
	float rate = speed * (1.0 + (hash12(vec2(index, seed + 4.0)) - 0.5) * 2.0 * spread);
	float cycle = max(on + off, 1.0);
	float scroll = floor(time_seconds * rate * drift_speed);
	float dash_phase = mod(px.y + wave_shift - scroll + phase, cycle);
	return dash_phase < on ? 1.0 : 0.0;
}

void fragment() {
	vec2 px = floor(UV * sheet_size);
	vec3 base = mode == 1 ? sand_color : water_color;

	// Layer 3: a long horizontal sine that pushes the whole pattern sideways by a
	// pixel, and the wave travels downward at `drift_wave_speed` so it falls with
	// the water instead of sitting still.
	float pattern_x = px.x;
	if (drift_amp >= 0.5 && drift_length >= 4.0) {
		float drift_phase = (px.y - time_seconds * drift_wave_speed) * TAU / drift_length;
		pattern_x += round(sin(drift_phase) * drift_amp);
	}

	// Layer 1: the grain tier rides a sine wave running across the sheet.
	float grain_wave = 0.0;
	if (grain_alpha > 0.004 && wave_amp >= 0.5 && wave_length >= 4.0) {
		grain_wave = round(sin(pattern_x * TAU / wave_length + time_seconds * wave_rate) * wave_amp);
	}

	float a_core = strand(
		vec2(pattern_x, px.y), 0.0, line_period, line_width, dash_on, dash_off,
		fall_speed, line_stagger, line_speed_spread, 11.0, 0.0
	);
	float a_veil = 0.0;
	if (veil_alpha > 0.004) {
		a_veil = strand(
			vec2(pattern_x, px.y), veil_offset, line_period, line_width,
			veil_dash_on, veil_dash_off,
			veil_speed, veil_stagger, veil_spread, 23.0, 0.0
		) * veil_alpha;
	}
	float a_grain = 0.0;
	if (grain_alpha > 0.004) {
		a_grain = strand(
			vec2(pattern_x, px.y), 0.0, grain_period, 1.0, grain_dash_on, grain_dash_off,
			grain_speed, grain_stagger, grain_spread, 37.0, grain_wave
		) * grain_alpha;
	}

	float a = max(a_core, max(a_veil, a_grain));
	// The brightest tier that covers this pixel owns its colour, so the layers read
	// as depth instead of averaging into one flat wash.
	vec3 color = base * 1.12;
	if (a_core <= 0.0) {
		color = a_veil >= a_grain ? base * 0.74 : mix(base, vec3(1.0), 0.30);
	}

	// Circular hole around the player, computed on the raw pixel coordinate.
	float d = distance(px + vec2(0.5), player_local);
	float ring = clamp((d - hole_radius) / max(hole_feather, 0.001), 0.0, 1.0);
	if (ring <= 0.0) {
		a = 0.0;
	} else if (ring < 1.0) {
		float b = BAYER[int(mod(px.y, 4.0)) * 4 + int(mod(px.x, 4.0))] / 16.0;
		float jit = (hash12(px + vec2(floor(time_seconds * 8.0), 0.0)) - 0.5) * 0.30;
		a *= step(b, clamp(ring + jit, 0.0, 1.0));
	}

	COLOR = vec4(color * tint, a * opacity);
}
