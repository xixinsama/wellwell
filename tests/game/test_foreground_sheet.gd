extends Node

## Foreground sheet: the falling-water / drifting-sand panels that sit in front
## of the player, plus the circular cutout and the dithered ring around it.
##
## The mask half is pure input/output (static functions on ForegroundSheet), so
## the geometry of the hole and the Bayer ring are provable headless. The scene
## half instantiates the real sheet and checks that it builds its material, which
## is what makes the panel draw at all.

const FOREGROUND_SHEET: Script = preload("res://game/world/foreground_sheet.gd")
const SHEET_SCENE: PackedScene = preload("res://scenes/world/foreground_sheet.tscn")

const RADIUS := 11.0
const FEATHER := 5.0


func run() -> Array[String]:
	var failures: Array[String] = []
	failures.append_array(_assert_cutout_mask())
	failures.append_array(_assert_bayer_table())
	failures.append_array(_assert_dither_ring())
	failures.append_array(_assert_hole_is_clear())
	failures.append_array(_assert_scene())
	return failures


## 1. Inside the hole the mask is 0, outside the ring it is 1, and it ramps
##    linearly across the feather band.
func _assert_cutout_mask() -> Array[String]:
	var failures: Array[String] = []
	if FOREGROUND_SHEET.cutout_mask(0.0, RADIUS, FEATHER) != 0.0:
		failures.append("the centre of the hole is not fully clear")
	if FOREGROUND_SHEET.cutout_mask(30.0, RADIUS, FEATHER) != 1.0:
		failures.append("a point far outside the ring is not fully covered")
	if FOREGROUND_SHEET.cutout_mask(RADIUS, RADIUS, FEATHER) != 0.0:
		failures.append("the hole edge is not where hole_radius says it is")
	if FOREGROUND_SHEET.cutout_mask(RADIUS + FEATHER, RADIUS, FEATHER) != 1.0:
		failures.append("the feather band does not end at hole_radius + hole_feather")
	var middle := float(FOREGROUND_SHEET.cutout_mask(13.5, RADIUS, FEATHER))
	if absf(middle - 0.5) > 0.15:
		failures.append("the middle of the feather band is %s, wanted about 0.5" % middle)
	return failures


## 2. The Bayer matrix is a permutation of 0..15 / 16: every threshold appears
##    exactly once, so the ring dithers evenly instead of banding.
func _assert_bayer_table() -> Array[String]:
	var failures: Array[String] = []
	var seen: Dictionary = {}
	var lowest := 1.0
	var highest := 0.0
	for y_px: int in 4:
		for x_px: int in 4:
			var value := float(FOREGROUND_SHEET.bayer4(x_px, y_px))
			seen[value] = true
			lowest = minf(lowest, value)
			highest = maxf(highest, value)
	if seen.size() != 16:
		failures.append("the Bayer matrix has %d distinct values instead of 16" % seen.size())
	if not is_zero_approx(lowest):
		failures.append("the Bayer matrix does not start at 0 (got %s)" % lowest)
	if not is_equal_approx(highest, 0.9375):
		failures.append("the Bayer matrix does not end at 15/16 (got %s)" % highest)
	for threshold: int in 16:
		if not seen.has(float(threshold) / 16.0):
			failures.append("the Bayer matrix is missing the threshold %d/16" % threshold)
	return failures


## 3. The ring really dithers: at the middle of the feather band an 8x8 patch is
##    part curtain and part hole, and the two values are strictly binary.
func _assert_dither_ring() -> Array[String]:
	var failures: Array[String] = []
	var distance_px := RADIUS + FEATHER * 0.6
	var hits := 0
	var saw_clear := false
	var saw_covered := false
	for y_px: int in 8:
		for x_px: int in 8:
			var value := float(
				FOREGROUND_SHEET.dithered_mask(distance_px, RADIUS, FEATHER, x_px, y_px)
			)
			if value == 1.0:
				hits += 1
				saw_covered = true
			elif value == 0.0:
				saw_clear = true
			else:
				failures.append("dithered_mask returned %s instead of 0 or 1" % value)
	var ratio := float(hits) / 64.0
	if ratio <= 0.25 or ratio >= 0.75:
		failures.append("the ring is not a dither: %s of the patch is covered" % ratio)
	if not (saw_clear and saw_covered):
		failures.append("the ring does not alternate between clear and covered pixels")
	return failures


## 4. Inside the hole the dither can never keep a pixel, even where the Bayer
##    threshold is its lowest value.
func _assert_hole_is_clear() -> Array[String]:
	var failures: Array[String] = []
	for distance_px: float in [0.0, 2.5, 5.0, 9.5, 10.9]:
		for y_px: int in 8:
			for x_px: int in 8:
				var value := float(
					FOREGROUND_SHEET.dithered_mask(distance_px, RADIUS, FEATHER, x_px, y_px)
				)
				if value != 0.0:
					failures.append(
						"the dither covered a pixel %s px from the hero" % distance_px
					)
					return failures
	return failures


## 5. The shipped scene builds the drawable: the right script, the WATER preset,
##    and a material on the sheet sprite once it is in the tree.
func _assert_scene() -> Array[String]:
	var failures: Array[String] = []
	if SHEET_SCENE == null:
		return ["the foreground sheet scene does not load"]
	var sheet := SHEET_SCENE.instantiate()
	if sheet == null:
		return ["the foreground sheet scene does not instantiate"]
	if sheet.get_script() != FOREGROUND_SHEET:
		failures.append("the foreground sheet scene does not carry foreground_sheet.gd")
	if not (sheet is Node2D):
		failures.append("the foreground sheet scene root is not a Node2D")
	if int(sheet.get("sheet_mode")) != 0:
		failures.append("the default sheet is not the WATER preset")
	if sheet.get("sheet_size") != Vector2i(20, 56):
		failures.append("the default sheet size changed: %s" % str(sheet.get("sheet_size")))
	if not is_equal_approx(float(sheet.get("hole_radius")), 11.0):
		failures.append("the default hole radius changed: %s" % str(sheet.get("hole_radius")))
	add_child(sheet)
	var state: Dictionary = sheet.call("_mcp_state")
	if not bool(state.get("material_ready", false)):
		failures.append("the sheet built no material, so it would not draw")
	var sprite := sheet.get_node_or_null("Sheet") as Sprite2D
	if sprite == null:
		failures.append("the sheet built no Sheet sprite")
	elif sprite.material == null:
		failures.append("the Sheet sprite has no material")
	elif not (sprite.material is ShaderMaterial):
		failures.append("the Sheet sprite material is not a ShaderMaterial")
	sheet.queue_free()
	return failures
