extends Node

## Backdrop parallax: the pure rules, then the real wiring.
##
## The math half is pure input/output (BackdropParallax), so it is fully provable
## headless. The wiring half builds a fake world session with one room and a real
## BackdropField on top of it, then drives a camera and reads the shader uniforms
## back. That is how the wide-room path is checked without a screenshot: layer
## names, draw order, tiling rect, wrap mode, alpha, tint and the offsets each
## layer gets for a known camera position.

const BACKDROP_SCRIPT: Script = preload("res://game/world/backdrop_field.gd")
const PARALLAX := preload("res://game/world/backdrop_parallax.gd")

const PLATE_NAME := "BackdropPlate"
const NEAR_HAZE_NAME := "BackdropHazeNear"
const FAR_HAZE_NAME := "BackdropHazeFar"

## One chunk, snapped to the 8 px cell grid: 40x23 cells.
const SINGLE_ROOM_RECT := Rect2(0.0, 0.0, 320.0, 184.0)
const WIDE_ROOM_RECT := Rect2(0.0, 0.0, 640.0, 184.0)
const WIDE_ROOM_CENTER := Vector2(320.0, 92.0)
## Rightmost ROOM_LOCKED camera for a 640x184 room seen through a 320x180 frame.
const CAMERA_X := 480.0
const CAMERA_Y := 92.0
const FRAME := Vector2(320.0, 180.0)


func run() -> Array[String]:
	var failures: Array[String] = []
	failures.append_array(_assert_math())
	failures.append_array(_assert_single_screen_room())
	failures.append_array(_assert_wide_room())
	return failures


func _assert_math() -> Array[String]:
	var failures: Array[String] = []
	# 1. A camera sitting on the room's centre never moves anything.
	for factor: float in PARALLAX.LAYER_FACTORS:
		if PARALLAX.layer_offset(SINGLE_ROOM_RECT.get_center(), SINGLE_ROOM_RECT, factor) != Vector2.ZERO:
			failures.append("a centred camera moved the single-screen backdrop (factor %s)" % factor)
	# 2. The opaque plate follows the world exactly, so its compensation is always 0.
	for camera_center: Vector2 in [Vector2(-900.0, -400.0), Vector2(120.0, 30.0), Vector2(9000.0, 4000.0)]:
		if PARALLAX.layer_offset(camera_center, WIDE_ROOM_RECT, PARALLAX.NEAR_FACTOR) != Vector2.ZERO:
			failures.append("the plate left the world at %s" % camera_center)
	# 3. Offsets are the part of the camera travel a layer cancels, so they grow as
	#    the factor shrinks: plate 0 < near curtain 0.4 * travel < far curtain 0.65.
	var camera_center := Vector2(CAMERA_X, CAMERA_Y)
	var travel := camera_center - WIDE_ROOM_CENTER
	var plate := PARALLAX.layer_offset(camera_center, WIDE_ROOM_RECT, 1.0)
	var near := PARALLAX.layer_offset(camera_center, WIDE_ROOM_RECT, 0.6)
	var far := PARALLAX.layer_offset(camera_center, WIDE_ROOM_RECT, 0.35)
	if not (plate.length() < near.length() and near.length() < far.length()):
		failures.append("layer offsets are not ordered plate < near < far (%s, %s, %s)" % [plate, near, far])
	# The screen travel must still run the other way: the far curtain is the slow one.
	if not (absf(travel.x) > absf(travel.x - near.x) and absf(travel.x - near.x) > absf(travel.x - far.x)):
		failures.append("the far curtain is not the slowest layer on screen")
	# 4. Offsets are whole pixels even for a fractional camera position.
	var fractional := PARALLAX.layer_offset(Vector2(613.3, 77.6), WIDE_ROOM_RECT, 0.35)
	if fractional != fractional.round():
		failures.append("parallax offset %s is not snapped to whole pixels" % fractional)
	# 5. The tiled plate covers the room, and a one-screen room keeps the source size.
	if PARALLAX.plate_rect(WIDE_ROOM_RECT).size != WIDE_ROOM_RECT.size:
		failures.append("the wide-room plate does not cover the room rect")
	if PARALLAX.plate_rect(SINGLE_ROOM_RECT).size != FRAME:
		failures.append("a one-screen room must keep the 320x180 source plate size")
	if PARALLAX.plate_rect(WIDE_ROOM_RECT).size.x < FRAME.x:
		failures.append("the backdrop plate is narrower than one game frame")
	# 6. Moving the camera right keeps every curtain offset positive (same direction).
	if near.x <= 0.0 or far.x <= 0.0:
		failures.append("a curtain offset went the opposite way from the camera")
	# 7. Alpha and draw order: opaque plate at the bottom, thinner curtains above.
	if not is_equal_approx(PARALLAX.LAYER_ALPHAS[0], 1.0):
		failures.append("the base plate must stay opaque")
	if not (PARALLAX.LAYER_ALPHAS[0] > PARALLAX.LAYER_ALPHAS[1] and PARALLAX.LAYER_ALPHAS[1] > PARALLAX.LAYER_ALPHAS[2]):
		failures.append("curtain alpha must fall with distance (%s)" % [PARALLAX.LAYER_ALPHAS])
	for index: int in PARALLAX.LAYER_Z_INDEX.size() - 1:
		if PARALLAX.LAYER_Z_INDEX[index] >= PARALLAX.LAYER_Z_INDEX[index + 1]:
			failures.append("layer %d does not draw under layer %d" % [index, index + 1])
	if PARALLAX.LAYER_Z_INDEX[PARALLAX.LAYER_Z_INDEX.size() - 1] >= 0:
		failures.append("a backdrop layer escaped in front of the tile layers")
	if not is_equal_approx(PARALLAX.layer_alpha(1.0), 1.0):
		failures.append("layer_alpha(1.0) is not the opaque plate")
	if not is_equal_approx(PARALLAX.layer_alpha(0.6), PARALLAX.LAYER_ALPHAS[1]):
		failures.append("layer_alpha(0.6) does not match the near curtain")
	if not is_equal_approx(PARALLAX.layer_alpha(0.35), PARALLAX.LAYER_ALPHAS[2]):
		failures.append("layer_alpha(0.35) does not match the far curtain")
	return failures


func _assert_single_screen_room() -> Array[String]:
	var failures: Array[String] = []
	var session := _build_session("single_room", Vector2i.ONE)
	var room := session.get_node("TerrainRoot/single_room") as Node2D
	var background := room.get_node("Background")
	var field := _decorate(session)
	var plate := background.get_node_or_null(PLATE_NAME) as Sprite2D
	if plate == null:
		failures.append("a one-screen room got no backdrop plate")
		session.free()
		return failures
	if background.get_node_or_null(NEAR_HAZE_NAME) != null or background.get_node_or_null(FAR_HAZE_NAME) != null:
		failures.append("a one-screen room must not grow haze curtains")
	if background.get_child_count() != 1:
		failures.append("a one-screen room must keep exactly one backdrop sprite")
	if plate.region_enabled:
		failures.append("a one-screen plate must not enable a region")
	if plate.texture_repeat != CanvasItem.TEXTURE_REPEAT_DISABLED:
		failures.append("a one-screen plate must not turn on texture repeat")
	if plate.texture == null or Vector2(plate.texture.get_width(), plate.texture.get_height()) != FRAME:
		failures.append("a one-screen plate is no longer one game frame")
	if not is_equal_approx(plate.modulate.a, 1.0):
		failures.append("a one-screen plate is no longer fully opaque")
	if plate.z_index != PARALLAX.PLATE_LEGACY_Z_INDEX:
		failures.append("a one-screen plate changed its depth")
	if plate != (field.call("get_plate_for_room", room) as Sprite2D):
		failures.append("get_plate_for_room() no longer returns the plate")
	var state: Dictionary = field.call("_mcp_state")
	if int(state.get("layer_count", 0)) != 1:
		failures.append("a one-screen room reports %s layers instead of 1" % state.get("layer_count"))
	# The plate must stay the historical sprite even though the room is 320x184.
	var pixel_rect := session.world_data.get_room_pixel_rect("single_room")
	if Vector2(pixel_rect.size) != SINGLE_ROOM_RECT.size:
		failures.append("the one-screen room rect changed: %s" % [pixel_rect.size])
	session.free()
	return failures


func _assert_wide_room() -> Array[String]:
	var failures: Array[String] = []
	var session := _build_session("wide_room", Vector2i(2, 1))
	var room := session.get_node("TerrainRoot/wide_room") as Node2D
	var background := room.get_node("Background")
	var field := _decorate(session)
	var plate := background.get_node_or_null(PLATE_NAME) as Sprite2D
	var near := background.get_node_or_null(NEAR_HAZE_NAME) as Sprite2D
	var far := background.get_node_or_null(FAR_HAZE_NAME) as Sprite2D
	if plate == null or near == null or far == null:
		failures.append("a wide room did not get the plate plus both haze curtains")
		session.free()
		return failures
	if plate != (field.call("get_plate_for_room", room) as Sprite2D):
		failures.append("get_plate_for_room() no longer returns the plate")
	var layers: Array[Sprite2D] = [plate, near, far]
	var want_rect := Rect2(Vector2.ZERO, WIDE_ROOM_RECT.size)
	for index: int in range(layers.size()):
		var layer := layers[index]
		if layer.name != PARALLAX.LAYER_NAMES[index]:
			failures.append("layer %d is named %s" % [index, layer.name])
		if not layer.region_enabled or layer.region_rect != want_rect:
			failures.append("%s does not tile the whole room (%s)" % [layer.name, layer.region_rect])
		if layer.texture_repeat != CanvasItem.TEXTURE_REPEAT_ENABLED:
			failures.append("%s does not wrap its texture" % layer.name)
		if layer.centered or layer.position != Vector2.ZERO:
			failures.append("%s is not anchored to the room origin" % layer.name)
		if layer.z_index != PARALLAX.LAYER_Z_INDEX[index]:
			failures.append("%s sits at z %d" % [layer.name, layer.z_index])
		if not is_equal_approx(layer.modulate.a, PARALLAX.LAYER_ALPHAS[index]):
			failures.append("%s alpha is %s, wanted %s" % [layer.name, layer.modulate.a, PARALLAX.LAYER_ALPHAS[index]])
		if layer.material == null:
			failures.append("%s has no drift material" % layer.name)
	# The curtains have to be visible on top of the plate, so they must differ in
	# treatment as well as in offset.
	var plate_material := plate.material as ShaderMaterial
	var near_material := near.material as ShaderMaterial
	var far_material := far.material as ShaderMaterial
	if plate_material == null or near_material == null or far_material == null:
		failures.append("a wide room layer lost its material")
	elif near_material.get_shader_parameter("tint") == plate_material.get_shader_parameter("tint"):
		failures.append("the near curtain shares the plate's tint")
	elif far_material.get_shader_parameter("tint") == near_material.get_shader_parameter("tint"):
		failures.append("the two curtains share one tint")
	else:
		# Effective weight per channel: what the shader multiplies the plate by.
		var near_light: Vector3 = _layer_light(near_material)
		var far_light: Vector3 = _layer_light(far_material)
		if far_light.x >= near_light.x or far_light.y >= near_light.y:
			failures.append("the far curtain is not dimmer and colder than the near one")
		if near_light.z < near_light.y or far_light.z < far_light.y:
			failures.append("a curtain is not blue-weighted")
	if field.call("get_decorated_room_count") != 1:
		failures.append("the field did not count the decorated room")
	# Drive a camera to the right edge of the room and read the offsets back.
	var camera := Camera2D.new()
	add_child(camera)
	camera.make_current()
	camera.global_position = Vector2(CAMERA_X, CAMERA_Y)
	field.call("_process", 0.016)
	_assert_offset(plate, Vector2.ZERO, "plate", failures)
	_assert_offset(near, Vector2(64.0, 0.0), "near curtain", failures)
	_assert_offset(far, Vector2(104.0, 0.0), "far curtain", failures)
	var state: Dictionary = field.call("_mcp_state")
	if int(state.get("layer_count", 0)) != 3:
		failures.append("a wide room reports %s layers instead of 3" % state.get("layer_count"))
	if String(state.get("last_offsets", "")) != "0,0 | 64,0 | 104,0":
		failures.append("last_offsets is %s" % state.get("last_offsets"))
	if String(state.get("room_size", "")) != "640x184":
		failures.append("room_size is %s" % state.get("room_size"))
	# Leaving the room drops every offset back to zero.
	camera.global_position = Vector2(4000.0, 4000.0)
	field.call("_process", 0.016)
	_assert_offset(near, Vector2.ZERO, "near curtain (camera outside)", failures)
	_assert_offset(far, Vector2.ZERO, "far curtain (camera outside)", failures)
	# Re-decorating updates in place instead of stacking a second set of layers.
	field.call("decorate_rooms")
	var counted := 0
	for child: Node in background.get_children():
		if String(child.name) in [PLATE_NAME, NEAR_HAZE_NAME, FAR_HAZE_NAME]:
			counted += 1
	if counted != 3:
		failures.append("re-decorating left %d backdrop layers instead of 3" % counted)
	camera.free()
	session.free()
	return failures


func _layer_light(shader_material: ShaderMaterial) -> Vector3:
	var tint: Color = shader_material.get_shader_parameter("tint")
	var brightness: float = shader_material.get_shader_parameter("brightness")
	return Vector3(tint.r, tint.g, tint.b) * brightness


func _assert_offset(layer: Sprite2D, want: Vector2, label: String, failures: Array[String]) -> void:
	var shader_material := layer.material as ShaderMaterial
	if shader_material == null:
		failures.append("%s layer lost its material" % label)
		return
	var applied: Vector2 = shader_material.get_shader_parameter("parallax_offset")
	if applied != want:
		failures.append("%s layer offset is %s, wanted %s" % [label, applied, want])


func _build_session(room_id: String, size_chunks: Vector2i) -> WorldSession:
	var session := WorldSession.new()
	session.name = "ParallaxWorld"
	var world := WorldData.new()
	world.world_id = "backdrop_parallax_test"
	var room_data := RoomData.new()
	room_data.room_id = room_id
	room_data.room_size_chunks = size_chunks
	world.rooms.append(room_data)
	session.world_data = world
	add_child(session)
	var terrain_root := Node2D.new()
	terrain_root.name = "TerrainRoot"
	session.add_child(terrain_root)
	var room := Node2D.new()
	room.name = room_id
	terrain_root.add_child(room)
	var background := Node2D.new()
	background.name = "Background"
	room.add_child(background)
	var terrain := Node2D.new()
	terrain.name = "Terrain"
	room.add_child(terrain)
	var back := TileMapLayer.new()
	back.name = "BackTiles"
	terrain.add_child(back)
	return session


func _decorate(session: WorldSession) -> Node2D:
	var field := Node2D.new()
	field.name = "BackdropField"
	field.set_script(BACKDROP_SCRIPT)
	session.add_child(field)
	return field
