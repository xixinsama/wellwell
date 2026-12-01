class_name ForegroundSheet
extends Node2D

## One pixel curtain drawn in front of the player: falling water or drifting
## sand, with a circular hole punched around the hero and a 4x4 Bayer dither ring
## fading the hole into the curtain.
##
## Put it under a room's `RoomContent/Foreground` container. It is part of the
## room subtree, so it is created and freed with the room and can never leak into
## another room. The node owns a single `Sprite2D` child, a runtime 1x1 white
## texture stretched to `sheet_size`, and the shared
## `game/shaders/foreground_cutout.gdshader` material.
##
## The shader draws on whole sheet pixels, so the hole and its ring are pixel
## art, not a smooth gradient. Every frame the node only pushes the uniforms that
## actually changed (`time_seconds`, plus `player_local` while the hero moves).

enum SheetMode { WATER, SAND }

const SHEET_SHADER: Shader = preload("res://game/shaders/foreground_cutout.gdshader")
const SHEET_NODE_NAME := "Sheet"
## A point no sheet can reach; the shader treats it as "no hole".
const NO_PLAYER_POINT := Vector2(-9999.0, -9999.0)
const PLAYER_GROUP := &"player"

## Draw depth. `scenes/player/player.tscn` puts the hero on `z_index = 10`, so a
## curtain can only cover him from 11 up. The light passes (8 shade, 9 glow) and
## the dust (9) hence stay under the curtain; the fog is also on 10, so a curtain
## sits above it too (only visible rooms are on screen, see docs/rendering/foreground.md).
const DEFAULT_Z_INDEX := 11

## The same ordered 4x4 Bayer matrix the shader uses, as values 0..15.
const BAYER_4X4: Array[float] = [
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0,
]

@export var sheet_mode: SheetMode = SheetMode.WATER
## Curtain size in room pixels. The pattern is generated at exactly this
## resolution: one shader pixel is one game pixel.
@export var sheet_size := Vector2i(20, 56)
@export_range(0.0, 64.0, 0.5) var hole_radius := 11.0
## Width of the dithered band around the hole, in pixels. 0 gives a hard cut.
@export_range(0.0, 32.0, 0.5) var hole_feather := 5.0
## Pushes the hole centre off the actor's origin, in pixels. The hero's node
## origin sits at its feet (the body is 6x6 with a -3 offset), so a -3 bias puts
## the hole on the sprite's middle instead of its shoes.
@export var hole_offset := Vector2(0.0, -3.0)
@export_range(0.0, 4.0, 0.05) var drift_speed := 1.0
@export_range(0.0, 1.0, 0.01) var sheet_opacity := 0.85
@export var sheet_tint := Color(0.42, 0.68, 0.92)
@export var sheet_z_index := DEFAULT_Z_INDEX

var _sheet: Sprite2D
var _shader_material: ShaderMaterial
var _elapsed := 0.0
var _player: Node2D
var _player_local := NO_PLAYER_POINT
var _pushed_values: Dictionary = {}


## Clear inside `hole_radius`, then a linear ramp to fully opaque at
## `hole_radius + feather`. Mirrors the shader's own `ring` value.
static func cutout_mask(distance_px: float, radius_px: float, feather_px: float) -> float:
	if feather_px <= 0.0:
		return 0.0 if distance_px <= radius_px else 1.0
	return clampf((distance_px - radius_px) / feather_px, 0.0, 1.0)


## One Bayer threshold, 0 .. 15/16, for the pixel at (x_px, y_px).
static func bayer4(x_px: int, y_px: int) -> float:
	var column := posmod(x_px, 4)
	var row := posmod(y_px, 4)
	return BAYER_4X4[row * 4 + column] / 16.0


## The ring as the shader draws it: 1 where the dither keeps the curtain, 0 where
## it is punched through. Strictly greater, so a fully clear pixel can never be
## kept by the matrix's zero entry.
static func dithered_mask(
	distance_px: float,
	radius_px: float,
	feather_px: float,
	x_px: int,
	y_px: int
) -> float:
	return 1.0 if cutout_mask(distance_px, radius_px, feather_px) > bayer4(x_px, y_px) else 0.0


func _ready() -> void:
	_build_sheet()


func _process(delta: float) -> void:
	_elapsed += delta
	if _sheet == null:
		_build_sheet()
	if _shader_material == null:
		return
	_sync_sheet_scale()
	_push_uniform("time_seconds", _elapsed)
	_push_uniform("player_local", _resolve_player_local())
	_push_uniform("sheet_size", Vector2(sheet_size))
	_push_uniform("mode", int(sheet_mode))
	_push_uniform("hole_radius", hole_radius)
	_push_uniform("hole_feather", hole_feather)
	_push_uniform("drift_speed", drift_speed)
	_push_uniform("opacity", sheet_opacity)
	_push_uniform("tint", Vector3(sheet_tint.r, sheet_tint.g, sheet_tint.b))


func _mcp_state() -> Dictionary:
	return {
		"mode": int(sheet_mode),
		"sheet_size": "%dx%d" % [sheet_size.x, sheet_size.y],
		"hole_radius": hole_radius,
		"hole_feather": hole_feather,
		"player_local": "%d,%d" % [int(_player_local.x), int(_player_local.y)],
		"elapsed": _elapsed,
		"material_ready": _sheet != null and _shader_material != null,
	}


func _build_sheet() -> void:
	if _sheet != null:
		return
	var pixel_image: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	pixel_image.fill(Color.WHITE)
	_shader_material = ShaderMaterial.new()
	_shader_material.shader = SHEET_SHADER
	_sheet = Sprite2D.new()
	_sheet.name = SHEET_NODE_NAME
	_sheet.texture = ImageTexture.create_from_image(pixel_image)
	_sheet.centered = false
	_sheet.position = Vector2.ZERO
	_sheet.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sheet.z_index = sheet_z_index
	_sheet.z_as_relative = false
	_sheet.scale = Vector2(sheet_size)
	_sheet.material = _shader_material
	add_child(_sheet)


## The sprite is one texel stretched over the curtain, so its scale is the
## curtain size. Follows an inspector change without rebuilding anything.
func _sync_sheet_scale() -> void:
	var wanted := Vector2(sheet_size)
	if _sheet.scale != wanted:
		_sheet.scale = wanted
	if _sheet.z_index != sheet_z_index:
		_sheet.z_index = sheet_z_index


## Writes one uniform, but only when its value really changed: a settled frame
## touches `time_seconds` alone.
func _push_uniform(uniform_name: String, value: Variant) -> void:
	if _pushed_values.has(uniform_name) and _pushed_values[uniform_name] == value:
		return
	_pushed_values[uniform_name] = value
	_shader_material.set_shader_parameter(uniform_name, value)


func _resolve_player_local() -> Vector2:
	var player := _resolve_player()
	if player == null or not is_inside_tree():
		_player_local = NO_PLAYER_POINT
		return _player_local
	_player_local = (to_local(player.global_position) + hole_offset).round()
	return _player_local


## The hero is not in any group, so the camera's `target` is the primary source
## and the group is only a fallback for scenes without a camera.
func _resolve_player() -> Node2D:
	if is_instance_valid(_player):
		return _player
	_player = null
	if is_inside_tree():
		var camera: Camera2D = get_viewport().get_camera_2d()
		if camera != null:
			var camera_target: Variant = camera.get("target")
			if camera_target is Node2D and is_instance_valid(camera_target):
				_player = camera_target
		if _player == null:
			_player = get_tree().get_first_node_in_group(PLAYER_GROUP) as Node2D
	return _player
