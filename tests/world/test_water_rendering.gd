extends Node

## Water render layering and the submerged overlay.
##
## The hero draws at z 10, so a water body on z 1 (the old arrangement) was always
## behind him: he stood in a pool and looked like he was in front of it. The fix
## is a second pass of the *same* surface drawn at z 11: the body keeps the pool's
## depth behind the hero, and the overlay draws the water between him and the
## camera - a translucent tint below the waterline plus a bright surface line, so
## a submerged sprite reads as being under water and the line the hero crosses is
## exactly the line the body draws.
##
## Headless cannot render the shader, so these cases prove the wiring that makes
## the look possible:
##
##   1. every water renderer builds both passes, in the right draw order relative
##      to the player, with the overlay material told to run the overlay branch;
##   2. both passes share the surface data (the same column/cell texture), so they
##      cannot drift apart;
##   3. the light map, the palette and splash ripples reach the overlay material
##      too (an overlay with stale ripple uniforms would show a still waterline
##      while the body under it waves);
##   4. clear_room drops the overlay with the body.

const STATIC_WATER := preload("res://addons/fluid_kit/runtime/water/static_water.gd")
const WATER_FIELD := preload("res://addons/fluid_kit/runtime/water/water_field.gd")
const WATER_GRID := preload("res://addons/fluid_kit/runtime/water/water_grid.gd")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")

const CASCADE_ROOM := preload("res://resources/rooms/generated/water_cascade.tres")
const CASCADE_RUNTIME := preload("res://scenes/rooms/generated/water_cascade/runtime.tscn")
const CASCADE_TERRAIN := preload("res://scenes/rooms/generated/water_cascade/terrain.tscn")
const GRID_ROOM := preload("res://resources/rooms/generated/water_grid.tres")
const GRID_RUNTIME := preload("res://scenes/rooms/generated/water_grid/runtime.tscn")
const GRID_TERRAIN := preload("res://scenes/rooms/generated/water_grid/terrain.tscn")

## The room sits off the world origin, so a room-anchored quad is not accidentally
## correct because its origin is zero.
const ORIGIN_CHUNK := Vector2i(2, 1)
const CHUNK_PIXELS := Vector2(320.0, 180.0)


func run() -> Array[String]:
	var failures: Array[String] = []
	_assert_overlay_sits_in_front_of_the_player(failures)
	failures.append_array(_assert_static_water_layers())
	failures.append_array(_assert_water_field_layers())
	failures.append_array(_assert_water_grid_layers())
	return failures


# ------------------------------------------------------------------ draw order

func _assert_overlay_sits_in_front_of_the_player(failures: Array[String]) -> void:
	var player := PLAYER_SCENE.instantiate() as Node2D
	if player.z_index != 10:
		failures.append("the player moved off z 10 (now %d): the water overlay's z is tuned to it" % player.z_index)
	player.free()
	for entry: Array in [
		["StaticWater", STATIC_WATER.BODY_Z, STATIC_WATER.OVERLAY_Z],
		["WaterField", WATER_FIELD.BODY_Z, WATER_FIELD.OVERLAY_Z],
		["WaterGrid", WATER_GRID.BODY_Z, WATER_GRID.OVERLAY_Z],
	]:
		var body_z: int = entry[1]
		var overlay_z: int = entry[2]
		if body_z >= 10:
			failures.append("%s: the body (z %d) no longer draws behind the hero" % [entry[0], body_z])
		if overlay_z <= 10:
			failures.append("%s: the overlay (z %d) does not draw in front of the hero" % [entry[0], overlay_z])
		if overlay_z <= body_z:
			failures.append("%s: the overlay is not above the body" % entry[0])
		if overlay_z >= 120:
			failures.append("%s: the overlay would cover the debug overlay" % entry[0])


# ----------------------------------------------------------------- static water

func _assert_static_water_layers() -> Array[String]:
	var failures: Array[String] = []
	var host := Node2D.new()
	add_child(host)
	var water := STATIC_WATER.new() as Node2D
	water.set("size_cells", Vector2i(4, 3))
	water.position = Vector2(16.0, 16.0)
	host.add_child(water)

	var body := water.get_node_or_null("Body") as Sprite2D
	var overlay := water.get_node_or_null("Overlay") as Sprite2D
	if body == null or overlay == null:
		failures.append("StaticWater did not build both passes (body/overlay)")
		host.free()
		return failures
	_assert_pass_pair(body, overlay, "StaticWater", failures)
	if body.texture != overlay.texture:
		failures.append("StaticWater's passes use different body textures")
	if overlay.scale != body.scale:
		failures.append("StaticWater's overlay was not scaled with the body")
	var material := overlay.material as ShaderMaterial
	if material == null:
		failures.append("StaticWater's overlay has no material")
	else:
		if material.get_shader_parameter("overlay_shallow") == null:
			failures.append("StaticWater's overlay never received its shallow tint")
		if material.get_shader_parameter("overlay_deep") == null:
			failures.append("StaticWater's overlay never received its deep tint")
	var state: Dictionary = water.call("_mcp_state")
	if int(state.get("overlay_z", -1)) != STATIC_WATER.OVERLAY_Z:
		failures.append("StaticWater's debug state does not report the overlay layer")
	host.free()
	return failures


# ------------------------------------------------------------------ column field

func _assert_water_field_layers() -> Array[String]:
	var failures: Array[String] = []
	var origin := Vector2(ORIGIN_CHUNK) * CHUNK_PIXELS
	var runtime := CASCADE_RUNTIME.instantiate() as Node2D
	var terrain := CASCADE_TERRAIN.instantiate() as Node2D
	runtime.position = origin
	terrain.position = origin
	add_child(runtime)
	add_child(terrain)
	var field := WATER_FIELD.new() as Node2D
	add_child(field)
	if not bool(field.call("bind_room_with_origin", CASCADE_ROOM, terrain, ORIGIN_CHUNK)):
		failures.append("WaterField refused the cascade room")
		_cleanup(field, runtime, terrain)
		return failures

	var body := field.get_node_or_null("WaterSurface") as MeshInstance2D
	var overlay := field.get_node_or_null("WaterSurfaceOverlay") as MeshInstance2D
	if body == null or overlay == null:
		failures.append("WaterField did not build both passes (WaterSurface/WaterSurfaceOverlay)")
		_cleanup(field, runtime, terrain)
		return failures
	_assert_pass_pair(body, overlay, "WaterField", failures)
	var body_material := body.material as ShaderMaterial
	var overlay_material := overlay.material as ShaderMaterial
	if body_material == null or overlay_material == null:
		failures.append("WaterField's passes have no shader material")
		_cleanup(field, runtime, terrain)
		return failures
	if body_material.get_shader_parameter("column_texture") == null:
		failures.append("WaterField's body was not given its column texture")
	if not is_same(
		body_material.get_shader_parameter("column_texture"),
		overlay_material.get_shader_parameter("column_texture")
	):
		failures.append("WaterField's passes read different column textures: the waterline would drift")
	if body_material.get_shader_parameter("field_origin") != overlay_material.get_shader_parameter("field_origin"):
		failures.append("WaterField's passes disagree on the field origin")

	# The light map has to reach the overlay: it multiplies its own alpha by the
	# light, so an unbound map would make the tint glow in a dark room.
	var light := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	field.call("set_light_field", light, Vector2i(320, 180), Vector2i.ZERO)
	if float(overlay_material.get_shader_parameter("light_ready")) < 0.5:
		failures.append("the light map never reached the overlay material")
	if not is_same(overlay_material.get_shader_parameter("light_tex"), light):
		failures.append("the overlay material did not receive the room light map")
	if float(body_material.get_shader_parameter("reflection_strength")) <= 0.0:
		failures.append("the body lost its surface reflection after a light map arrived")

	# A splash has to move the overlay's surface as well, or the hero has a still
	# waterline in front of a waving pool.
	var columns := int(field.get("_columns"))
	var wet_x := -1.0
	for index: int in columns:
		var column: Dictionary = field.call("get_column_debug", index)
		if not bool(column.get("blocked", true)) and float(column.get("depth", 0.0)) > 4.0:
			wet_x = float(column.get("x", 0.0)) + 4.0
			break
	if wet_x < 0.0:
		failures.append("the cascade room has no wet column to splash in")
	else:
		field.call("request_splash", wet_x, 240.0)
		var body_ripple := (body_material.get_shader_parameter("ripple_0") as Vector4).w
		var overlay_ripple := (overlay_material.get_shader_parameter("ripple_0") as Vector4).w
		if body_ripple <= 0.0:
			failures.append("a splash did not reach the body material")
		if not is_equal_approx(overlay_ripple, body_ripple):
			failures.append("the overlay ripple does not match the body ripple")

	field.call("clear_room")
	if field.get("_overlay") != null or field.get("_quad") != null:
		failures.append("clear_room kept the water quads alive")
	_cleanup(field, runtime, terrain)
	return failures


# -------------------------------------------------------------------- cell grid

func _assert_water_grid_layers() -> Array[String]:
	var failures: Array[String] = []
	var origin := Vector2(ORIGIN_CHUNK) * CHUNK_PIXELS
	var runtime := GRID_RUNTIME.instantiate() as Node2D
	var terrain := GRID_TERRAIN.instantiate() as Node2D
	runtime.position = origin
	terrain.position = origin
	add_child(runtime)
	add_child(terrain)
	var grid := WATER_GRID.new() as Node2D
	add_child(grid)
	if not bool(grid.call("bind_room_with_origin", GRID_ROOM, terrain, ORIGIN_CHUNK)):
		failures.append("WaterGrid refused the grid room")
		_cleanup(grid, runtime, terrain)
		return failures
	var state: Dictionary = grid.call("get_debug_state")
	if not bool(state.get("ready", false)):
		failures.append("WaterGrid is not ready in its own demo room")

	var body := grid.get_node_or_null("WaterGridSurface") as MeshInstance2D
	var overlay := grid.get_node_or_null("WaterGridSurfaceOverlay") as MeshInstance2D
	if body == null or overlay == null:
		failures.append("WaterGrid did not build both passes (WaterGridSurface/WaterGridSurfaceOverlay)")
		_cleanup(grid, runtime, terrain)
		return failures
	_assert_pass_pair(body, overlay, "WaterGrid", failures)
	var body_material := body.material as ShaderMaterial
	var overlay_material := overlay.material as ShaderMaterial
	if body_material == null or overlay_material == null:
		failures.append("WaterGrid's passes have no shader material")
		_cleanup(grid, runtime, terrain)
		return failures
	if not is_same(
		body_material.get_shader_parameter("grid_texture"),
		overlay_material.get_shader_parameter("grid_texture")
	):
		failures.append("WaterGrid's passes read different cell textures: the overlay would lag the water")

	var room: Rect2 = grid.call("get_room_rect")
	var wet_x := 0.0
	var surface := INF
	for step: int in range(0, int(room.size.x), 8):
		var probe_x := room.position.x + float(step)
		var probe_surface := float(grid.call("get_surface_y_at", probe_x))
		if probe_surface != INF:
			wet_x = probe_x
			surface = probe_surface
			break
	if surface == INF:
		failures.append("the grid room has no water surface to splash")
	else:
		grid.call("request_splash_at", Vector2(wet_x, surface + 1.0), 240.0)
		if (body_material.get_shader_parameter("ripple_0") as Vector4).w <= 0.0:
			failures.append("a splash did not reach the grid body material")
		if (overlay_material.get_shader_parameter("ripple_0") as Vector4).w <= 0.0:
			failures.append("a splash did not reach the grid overlay material")

	grid.call("clear_room")
	if grid.get("_overlay") != null or grid.get("_quad") != null:
		failures.append("clear_room kept the grid quads alive")
	_cleanup(grid, runtime, terrain)
	return failures


# ------------------------------------------------------------------------ helpers

## The layer contract shared by all three renderers: body behind the hero,
## overlay in front of him, both absolute (a relative z would follow the room
## origin and the overlay would not be in front of a world-positioned hero), and
## the overlay material switched to the overlay branch of the shader.
func _assert_pass_pair(body: CanvasItem, overlay: CanvasItem, label: String, failures: Array[String]) -> void:
	if body.z_index != 1:
		failures.append("%s's body is on z %d, expected 1" % [label, body.z_index])
	if overlay.z_index != 11:
		failures.append("%s's overlay is on z %d, expected 11" % [label, overlay.z_index])
	if body.z_as_relative or overlay.z_as_relative:
		failures.append("%s's passes are relative to their parent: the overlay would not sort globally" % label)
	if not overlay.visible:
		failures.append("%s's overlay is hidden" % label)
	var body_material := body.material as ShaderMaterial
	var overlay_material := overlay.material as ShaderMaterial
	if body_material == null or overlay_material == null:
		failures.append("%s's passes are not driven by shader materials" % label)
		return
	if body_material.shader != overlay_material.shader:
		failures.append("%s's passes run different shaders: the waterline would drift from the body" % label)
	if not is_equal_approx(float(body_material.get_shader_parameter("overlay_pass")), 0.0):
		failures.append("%s's body material is in overlay mode" % label)
	if not is_equal_approx(float(overlay_material.get_shader_parameter("overlay_pass")), 1.0):
		failures.append("%s's overlay material is not in overlay mode" % label)


func _cleanup(field: Node, runtime: Node, terrain: Node) -> void:
	# Free immediately: a queued-free field stays in the "water_field" group until
	# the end of the frame and the next case could resolve it as the active field.
	field.remove_from_group(&"water_field")
	field.free()
	runtime.free()
	terrain.free()
