extends Node2D
class_name BackdropField

## Paints the soft backdrop behind every room, under the room's `Background`
## container (see WorldTerrainRuntime._is_valid_terrain_root).
##
## A room that fits in one chunk gets exactly the historical backdrop: one
## 320x180 plate in the room's `Background`, unscaled, un-tiled, fully opaque, so
## its pixels are the same pixels it always drew.
##
## A room whose `room_size_chunks` spans more than one chunk gets one opaque plate
## plus two translucent haze curtains drawn *over* the plate (still under every
## tile layer). All three tile across the whole room rect, so the part of the room
## that used to be empty is covered; the curtains drift at 0.6 and 0.35 of the
## world speed, so they visibly slide in front of the plate and the backdrop has
## depth instead of scrolling as one flat sheet.
##
## The backdrop is its own layer: every tilemap layer is left untouched and
## crisp. `background_tilemap_alpha` exists only as an escape hatch for rooms
## whose background layer is a flat opaque fill that would hide the plate.

const BACKDROP_TEXTURE: Texture2D = preload("res://assets/images/backdrop_well.png")
const DRIFT_SHADER: Shader = preload("res://game/shaders/backdrop_drift.gdshader")
## Referenced by path, not by its global class name, so this script resolves even
## before the editor has refreshed its global class cache.
const PARALLAX := preload("res://game/world/backdrop_parallax.gd")
const PLATE_NAME := "BackdropPlate"
const ROOMS_PATH := NodePath("../TerrainRoot")

## Layer bookkeeping per room. A world re-bake frees the room node, so every
## read of `room` goes through is_instance_valid() in the per-frame pass.
class RoomLayers extends RefCounted:
	var room: Node
	var room_rect := Rect2()
	var single_screen := true
	var layers: Array[Sprite2D] = []
	var factors: Array[float] = []
	var offsets: Array[Vector2] = []


## Tint and treatment. Plate colour is deliberately pale blue so the room's gas
## veil (a warm/cool overlay) decides the final hue.
@export var backdrop_texture: Texture2D = BACKDROP_TEXTURE
@export_range(0.0, 4.0, 0.05) var blur_radius := 1.2
## Horizontal travel of one scanline, in source pixels (keep it under a pixel).
@export_range(0.0, 4.0, 0.05) var sway_amount := 0.75
## Waves per scanline: higher is denser. 0.22 is about one wave every 4 rows.
@export_range(0.02, 1.0, 0.01) var sway_frequency := 0.22
## Wave cycles per second.
@export_range(0.0, 3.0, 0.01) var sway_speed := 0.35
@export var tint := Color(0.62, 0.9, 1.0)
@export_range(0.0, 3.0, 0.01) var brightness := 2.5
@export_range(0.0, 1.5, 0.01) var vignette := 0.22
## Ordered-dither posterise of the plate, so the backdrop is banded pixel art
## instead of a smooth blurred photo.
@export_range(0.0, 1.0, 0.01) var dither_strength := 0.6
@export_range(2.0, 32.0, 1.0) var dither_levels := 8.0
## Alpha kept by the room's background tilemap. 1 = untouched and crisp.
@export_range(0.0, 1.0, 0.01) var background_tilemap_alpha := 1.0

## Shared material of the one-screen plates. It never receives a parallax offset,
## so those plates sample exactly what they sampled before this node grew layers.
var _plate_material: ShaderMaterial
var _decorated_rooms: Array[Node] = []
var _room_states: Array[RoomLayers] = []
var _last_offsets: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _last_layer_names: Array[String] = []
var _last_room_size := Vector2.ZERO
var _last_camera_center := Vector2.ZERO


func _ready() -> void:
	_build_materials()
	var world := get_parent()
	if world != null and world.has_signal("world_ready"):
		if not world.is_connected("world_ready", decorate_rooms):
			world.connect("world_ready", decorate_rooms)
	decorate_rooms()


## Adds a backdrop to every loaded room. Safe to call repeatedly; the world
## session re-bakes terrain on each start.
func decorate_rooms() -> void:
	if _plate_material == null:
		_build_materials()
	var rooms := _resolve_rooms_root()
	if rooms == null:
		return
	_decorated_rooms.clear()
	_room_states.clear()
	for room: Node in rooms.get_children():
		if _decorate_room(room):
			_decorated_rooms.append(room)


func get_plate_for_room(room: Node) -> Sprite2D:
	if room == null:
		return null
	var background := room.get_node_or_null("Background")
	if background == null:
		return null
	return background.get_node_or_null(PLATE_NAME) as Sprite2D


func get_decorated_room_count() -> int:
	return _decorated_rooms.size()


func _mcp_state() -> Dictionary:
	return {
		"decorated_rooms": _decorated_rooms.size(),
		"room_names": _decorated_rooms.map(func(room: Node) -> String: return String(room.name)),
		"plate_texture": String(backdrop_texture.resource_path) if backdrop_texture != null else "",
		"plate_size": "%dx%d" % [backdrop_texture.get_width(), backdrop_texture.get_height()] if backdrop_texture != null else "",
		"blur_radius": blur_radius,
		"sway_amount": sway_amount,
		"sway_frequency": sway_frequency,
		"sway_speed": sway_speed,
		"background_tilemap_alpha": background_tilemap_alpha,
		"layer_count": _total_layer_count(),
		"layer_names": ",".join(_last_layer_names),
		"last_offsets": _format_offsets(),
		"room_size": "%dx%d" % [int(_last_room_size.x), int(_last_room_size.y)],
		"camera_center": "%s" % str(_last_camera_center),
	}


## Idle time on purpose: the camera moves in `_physics_process`, so by the time
## this frame is drawn the camera position is final and the layers match it.
func _process(_delta: float) -> void:
	if _room_states.is_empty():
		return
	var camera := _resolve_camera()
	if camera == null:
		return
	var camera_center := camera.global_position
	_last_camera_center = camera_center
	var active: RoomLayers = null
	for index: int in range(_room_states.size() - 1, -1, -1):
		var state: RoomLayers = _room_states[index]
		if not is_instance_valid(state.room) or state.layers.is_empty():
			_room_states.remove_at(index)
			continue
		if _apply_offsets(state, camera_center) and active == null:
			active = state
	if active != null:
		_last_room_size = active.room_rect.size
		_last_offsets.assign(active.offsets)
		_last_layer_names.clear()
		for layer: Sprite2D in active.layers:
			if is_instance_valid(layer):
				_last_layer_names.append(String(layer.name))


## Writes each layer's parallax offset for this camera position. Returns true
## when the camera stands inside the room, i.e. this is the room being scrolled.
## A camera outside the room, or a one-screen room, always means offset zero.
func _apply_offsets(state: RoomLayers, camera_center: Vector2) -> bool:
	var inside := state.room_rect.has_point(camera_center)
	for index: int in state.layers.size():
		var desired := Vector2.ZERO
		if inside and not state.single_screen:
			desired = PARALLAX.layer_offset(camera_center, state.room_rect, state.factors[index])
		if desired == state.offsets[index]:
			continue
		state.offsets[index] = desired
		var layer := state.layers[index]
		if not is_instance_valid(layer):
			continue
		var shader_material := layer.material as ShaderMaterial
		if shader_material != null:
			shader_material.set_shader_parameter("parallax_offset", desired)
	return inside


func _decorate_room(room: Node) -> bool:
	if room == null:
		return false
	var background := room.get_node_or_null("Background")
	if background == null:
		return false
	var room_rect := _resolve_room_rect(room)
	var state := RoomLayers.new()
	state.room = room
	state.room_rect = room_rect
	state.single_screen = PARALLAX.is_single_screen(room_rect)
	if state.single_screen:
		_drop_layer(background, PARALLAX.LAYER_NAMES[1])
		_drop_layer(background, PARALLAX.LAYER_NAMES[2])
		var plate := _ensure_layer(background, PLATE_NAME)
		_sync_single_screen_plate(plate)
		state.layers.append(plate)
		state.factors.append(PARALLAX.NEAR_FACTOR)
		state.offsets.append(Vector2.ZERO)
	else:
		for index: int in range(PARALLAX.LAYER_FACTORS.size()):
			var layer := _ensure_layer(background, PARALLAX.LAYER_NAMES[index])
			_sync_parallax_layer(layer, room_rect, index)
			state.layers.append(layer)
			state.factors.append(PARALLAX.LAYER_FACTORS[index])
			state.offsets.append(Vector2.ZERO)
	_room_states.append(state)
	_apply_background_alpha(room)
	return true


## The historical plate, untouched: source size, no region, no wrap, full alpha.
func _sync_single_screen_plate(plate: Sprite2D) -> void:
	if plate == null:
		return
	plate.region_enabled = false
	plate.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	plate.texture = backdrop_texture
	plate.material = _plate_material
	plate.modulate = Color.WHITE
	plate.z_index = PARALLAX.PLATE_LEGACY_Z_INDEX


## A wide room's layer: it covers the whole room rect by tiling the plate instead
## of stretching it, and it owns its material because every layer carries a
## different parallax offset.
## One layer of a wide room's stack: it covers the whole room rect by tiling the
## plate instead of stretching it, it owns its material (every layer carries a
## different parallax offset), and the two haze curtains get their own tint and
## brightness so the depth is readable instead of one blurry double.
func _sync_parallax_layer(layer: Sprite2D, room_rect: Rect2, index: int) -> void:
	if layer == null:
		return
	var shader_material := ShaderMaterial.new()
	shader_material.shader = DRIFT_SHADER
	_push_parameters(shader_material)
	_push_layer_treatment(shader_material, index)
	shader_material.set_shader_parameter("parallax_offset", Vector2.ZERO)
	layer.texture = backdrop_texture
	layer.material = shader_material
	layer.centered = false
	layer.position = Vector2.ZERO
	layer.region_enabled = true
	layer.region_rect = PARALLAX.plate_rect(room_rect)
	layer.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	layer.z_index = PARALLAX.LAYER_Z_INDEX[index]
	layer.modulate = Color(1.0, 1.0, 1.0, PARALLAX.LAYER_ALPHAS[index])


## Tint and brightness for one layer of the stack. Layer 0 is the plate and keeps
## the exported values; the curtains are cooler and dimmer the further they sit.
func _push_layer_treatment(shader_material: ShaderMaterial, index: int) -> void:
	if shader_material == null or index <= 0:
		return
	var curtain := mini(index - 1, PARALLAX.HAZE_TINTS.size() - 1)
	shader_material.set_shader_parameter("tint", PARALLAX.HAZE_TINTS[curtain])
	shader_material.set_shader_parameter("brightness", brightness * PARALLAX.HAZE_BRIGHTNESS_SCALE[curtain])


func _ensure_layer(background: Node, layer_name: String) -> Sprite2D:
	var existing := background.get_node_or_null(layer_name) as Sprite2D
	if existing != null:
		return existing
	var layer := Sprite2D.new()
	layer.name = layer_name
	layer.centered = false
	layer.position = Vector2.ZERO
	layer.show_behind_parent = false
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	background.add_child(layer)
	return layer


## Removes a layer a previous bake may have left behind, e.g. when a room shrinks
## back to one screen.
func _drop_layer(background: Node, layer_name: String) -> void:
	var existing := background.get_node_or_null(layer_name)
	if existing == null:
		return
	background.remove_child(existing)
	existing.queue_free()


## Tilemap layers stay crisp by default (alpha 1). The knob only exists for a
## room whose background layer is an opaque flat fill that would hide the plate.
func _apply_background_alpha(room: Node) -> void:
	var layer := room.get_node_or_null("Terrain/BackTiles") as CanvasItem
	if layer == null:
		return
	layer.modulate = Color(1.0, 1.0, 1.0, clampf(background_tilemap_alpha, 0.0, 1.0))


func _resolve_rooms_root() -> Node:
	var rooms := get_node_or_null(ROOMS_PATH)
	if rooms != null:
		return rooms
	var parent := get_parent()
	if parent == null:
		return null
	return parent.get_node_or_null("TerrainRoot")


func _resolve_camera() -> Camera2D:
	if not is_inside_tree():
		return null
	return get_viewport().get_camera_2d()


func _resolve_world() -> WorldData:
	var session := get_parent()
	if session is WorldSession:
		return (session as WorldSession).world_data
	return null


## Room rect in world pixels: the terrain instance's position plus the room's
## size. Without world data there is nothing to measure, so it is one screen.
func _resolve_room_rect(room: Node) -> Rect2:
	var origin := Vector2.ZERO
	if room is Node2D:
		origin = (room as Node2D).position
	var world := _resolve_world()
	if world == null:
		return Rect2(origin, PARALLAX.FRAME_SIZE)
	var room_id := String(room.name)
	if not world.has_room(room_id):
		return Rect2(origin, PARALLAX.FRAME_SIZE)
	return Rect2(origin, Vector2(world.get_room_pixel_rect(room_id).size))


func _total_layer_count() -> int:
	var total := 0
	for state: RoomLayers in _room_states:
		total += state.layers.size()
	return total


func _format_offsets() -> String:
	var parts: Array[String] = []
	for layer_offset: Vector2 in _last_offsets:
		parts.append("%d,%d" % [int(layer_offset.x), int(layer_offset.y)])
	return " | ".join(parts)


func _build_materials() -> void:
	_plate_material = ShaderMaterial.new()
	_plate_material.shader = DRIFT_SHADER
	_apply_parameters()


func _apply_parameters() -> void:
	if _plate_material == null:
		return
	_push_parameters(_plate_material)
	for state: RoomLayers in _room_states:
		if state.layers.size() < 2:
			continue
		for index: int in state.layers.size():
			var layer := state.layers[index]
			if not is_instance_valid(layer):
				continue
			var shader_material := layer.material as ShaderMaterial
			if shader_material == null or shader_material == _plate_material:
				continue
			_push_parameters(shader_material)
			_push_layer_treatment(shader_material, index)


func _push_parameters(shader_material: ShaderMaterial) -> void:
	if shader_material == null:
		return
	shader_material.set_shader_parameter("blur_radius", blur_radius)
	shader_material.set_shader_parameter("sway_amount", sway_amount)
	shader_material.set_shader_parameter("sway_frequency", sway_frequency)
	shader_material.set_shader_parameter("sway_speed", sway_speed)
	shader_material.set_shader_parameter("tint", tint)
	shader_material.set_shader_parameter("brightness", brightness)
	shader_material.set_shader_parameter("vignette", vignette)
	shader_material.set_shader_parameter("dither_strength", dither_strength)
	shader_material.set_shader_parameter("dither_levels", dither_levels)


## Push the exported tuning values onto every backdrop material at runtime.
func apply_parameters() -> void:
	_apply_parameters()
