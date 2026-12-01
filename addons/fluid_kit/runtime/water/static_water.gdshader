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
//
// StaticWater builds this shader twice: `overlay_pass = 0` is the body itself
// (z 1, behind the hero), `overlay_pass = 1` is the submerged overlay drawn in
// front of everything below the surface (z 11), so a hero wading into a block is
// seen through the water instead of in front of it.
//
// The painted look (depth bands, caustic web, sparkles, motes) lives in
// water_look.gdshaderinc and is shared with WaterField and WaterGrid.

#include "res://addons/fluid_kit/runtime/water/water_look.gdshaderinc"

uniform vec2 body_size = vec2(64.0, 32.0);
uniform float time_seconds = 0.0;

uniform vec3 shallow_color = vec3(0.24, 0.66, 0.95);
uniform vec3 mid_color = vec3(0.16, 0.48, 0.86);
uniform vec3 deep_color = vec3(0.04, 0.16, 0.42);
uniform vec3 abyss_color = vec3(0.03, 0.12, 0.32);
uniform vec3 surface_color = vec3(0.85, 0.97, 1.0);
uniform vec3 foam_color = vec3(0.96, 1.0, 1.0);
uniform vec3 caustic_color = vec3(0.72, 0.93, 1.0);
uniform float body_alpha = 0.86;
uniform vec4 tint : source_color = vec4(1.0);
// 0 = the body behind the hero, 1 = the submerged overlay in front of him.
uniform float overlay_pass = 0.0;
uniform vec4 overlay_shallow : source_color = vec4(0.22, 0.58, 0.86, 0.34);
uniform vec4 overlay_deep : source_color = vec4(0.05, 0.20, 0.46, 0.58);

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
	} else if (overlay_pass > 0.5) {
		// The submerged overlay: what the water in front of a sprite looks like.
		// A static body has no light map, so the tint runs at full strength.
		vec4 water = wl_overlay_color(depth, depth / max(body_size.y, 1.0),
			1.0, overlay_shallow, overlay_deep);
		if (depth < surface_thickness) {
			// The surface line itself, dense enough to read on top of a sprite.
			water = vec4(surface_color, 0.88);
		} else {
			float web = wl_caustic(px, time_seconds);
			if (web > 0.45 && depth > 2.0) {
				float gain = caustic_strength * 2.6 * clamp(1.0 - depth / max(body_size.y, 1.0), 0.0, 1.0);
				water.rgb = mix(water.rgb, caustic_color, gain);
				water.a = min(water.a + gain * 0.5, 0.8);
			}
		}
		COLOR = water;
	} else {
		// Body: flat depth bands with a dithered seam, so the block reads as
		// layered water instead of a vertical gradient.
		vec4 band = wl_band_color(depth, px,
			vec4(shallow_color, body_alpha),
			vec4(mid_color, min(body_alpha + 0.05, 1.0)),
			vec4(deep_color, min(body_alpha + 0.09, 1.0)),
			vec4(abyss_color, min(body_alpha + 0.11, 1.0)));
		vec3 body = band.rgb;
		float alpha = band.a;
		if (depth < surface_thickness) {
			body = mix(body, surface_color, 0.92);
		} else {
			// The pixel under the waterline catches the room light.
			if (depth < 2.0) {
				body = mix(body, caustic_color, 0.20);
			}
			// Drifting caustic web, strongest near the surface.
			float web = wl_caustic(px, time_seconds);
			float fade = clamp(1.0 - depth / max(body_size.y, 1.0) * 1.3, 0.0, 1.0);
			if (web > 0.35) {
				body = mix(body, caustic_color, caustic_strength * 1.9 * fade);
			}
			// One-pixel surface sparkles.
			if (depth < 4.0 && wl_sparkle(px, time_seconds) > 0.5) {
				body = mix(body, surface_color, 0.85);
			}
			// Slow motes in the deep half.
			if (depth > body_size.y * 0.5 && wl_mote(px, time_seconds) > 0.5) {
				body = mix(body, caustic_color, 0.3);
			}
			// Contact edge: one pixel of darker water against the walls and the
			// bottom of the block.
			float shade = 1.0;
			if (px.x < 1.0 || body_size.x - px.x < 2.0) {
				shade = 0.84;
			}
			if (body_size.y - px.y < 1.0) {
				shade = min(shade, 0.88);
			}
			body *= shade;
		}
		COLOR = vec4(body * tint.rgb, alpha * tint.a);
	}
}
