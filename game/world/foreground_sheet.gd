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

@export var sheet_mode: SheetMode = SheetMode.WATER:
	set(value):
		sheet_mode = value
		# Switching the mode installs that mode's shipped look, so a fresh sheet
		# dropped into a room is already sand or already water. Scene overrides of
		# the pattern fields are written after this line and win.
		apply_mode_preset()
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
@export_range(0.0, 1.0, 0.01) var sheet_opacity := 0.9
## Final multiplier on the shader's own water/sand colour. White keeps it as-is.
@export var sheet_tint := Color.WHITE
@export var sheet_z_index := DEFAULT_Z_INDEX

@export_group("Falling lines")
## Horizontal distance between the start of two lines, in px. Lead lines are
## `line_width` px wide, so the gap is `line_period - line_width`.
@export_range(1.0, 32.0, 0.5) var line_period := 6.0
@export_range(1.0, 8.0, 0.5) var line_width := 1.0
## Dash pattern down a line: `dash_on` px solid, `dash_off` px empty.
@export_range(0.5, 64.0, 0.5) var dash_on := 16.0
@export_range(0.5, 64.0, 0.5) var dash_off := 16.0
## Fall speed in px/s.
@export_range(0.0, 400.0, 1.0) var fall_speed := 68.0
## How far apart two neighbouring lines start their fall, in px. 0 drops every
## line in step; a value near the dash cycle makes them alternate.
@export_range(0.0, 64.0, 0.5) var line_stagger := 26.0
## Per-line speed variation, as a fraction of `fall_speed`. 0 gives every line the
## same speed; 0.5 lets them drift between half and one and a half.
@export_range(0.0, 0.9, 0.01) var line_speed_spread := 0.5

@export_group("Veil strands")
## Opacity of the extra strands that sit between the bright ones. 0 disables the
## tier; this is the light/dark depth of the curtain.
@export_range(0.0, 1.0, 0.01) var veil_alpha := 0.30
## Sideways offset of the veil tier, in px. Half a `line_period` puts every veil
## strand exactly between two bright ones.
@export_range(0.0, 32.0, 0.5) var veil_offset := 3.0
@export_range(0.5, 96.0, 0.5) var veil_dash_on := 22.0
@export_range(0.5, 96.0, 0.5) var veil_dash_off := 10.0
@export_range(0.0, 400.0, 1.0) var veil_speed := 52.0
@export_range(0.0, 96.0, 0.5) var veil_stagger := 30.0
@export_range(0.0, 0.9, 0.01) var veil_spread := 0.55

@export_group("Grain strands")
## Opacity of the dense, very faint shimmer. 0 disables the tier.
@export_range(0.0, 1.0, 0.01) var grain_alpha := 0.14
## One grain strand every `grain_period` px.
@export_range(1.0, 8.0, 1.0) var grain_period := 2.0
@export_range(0.5, 32.0, 0.5) var grain_dash_on := 3.0
@export_range(0.5, 32.0, 0.5) var grain_dash_off := 5.0
@export_range(0.0, 400.0, 1.0) var grain_speed := 40.0
@export_range(0.0, 32.0, 0.5) var grain_stagger := 4.0
@export_range(0.0, 0.9, 0.01) var grain_spread := 0.8

@export_group("Waves")
## Layer 1: how far the grain tier's dash phase is pushed up or down, in px.
@export_range(0.0, 12.0, 0.5) var wave_amp := 2.5
## Layer 1: horizontal length of that sine wave, in px.
@export_range(4.0, 96.0, 1.0) var wave_length := 18.0
## Layer 1: how fast that wave animates, in radians per second.
@export_range(0.0, 12.0, 0.1) var wave_rate := 2.0
## Layer 3: sideways push of the whole pattern, in px. Below 0.5 disables it.
@export_range(0.0, 4.0, 0.5) var drift_amp := 1.0
## Layer 3: vertical length of that long wave, in px.
@export_range(8.0, 160.0, 1.0) var drift_length := 44.0
## Layer 3: how fast that wave travels downward, in px/s.
@export_range(0.0, 200.0, 1.0) var drift_wave_speed := 26.0

## Sand: a 1 px line every 2 px, 2 px of dash, 2 px of gap, one line at a time.
## The veil and grain tiers are switched off: sand is the core strands alone.
const SAND_PRESET := {
	"line_period": 2.0,
	"line_width": 1.0,
	"dash_on": 2.0,
	"dash_off": 2.0,
	"fall_speed": 24.0,
	"line_stagger": 3.0,
	"line_speed_spread": 0.2,
	"veil_alpha": 0.0,
	"veil_offset": 1.0,
	"veil_dash_on": 4.0,
	"veil_dash_off": 4.0,
	"veil_speed": 18.0,
	"veil_stagger": 2.0,
	"veil_spread": 0.2,
	"grain_alpha": 0.0,
	"grain_period": 2.0,
	"grain_dash_on": 2.0,
	"grain_dash_off": 2.0,
	"grain_speed": 14.0,
	"grain_stagger": 2.0,
	"grain_spread": 0.2,
	"wave_amp": 0.0,
	"wave_length": 18.0,
	"wave_rate": 0.0,
	"drift_amp": 0.0,
	"drift_length": 44.0,
	"drift_wave_speed": 0.0,
}
## Water: 1 px line every 6 px, 16 px of dash and 16 px of gap, plus a veil tier
## of fainter strands between them and a dense grain tier for the rushing shimmer.
const WATER_PRESET := {
	"line_period": 6.0,
	"line_width": 1.0,
	"dash_on": 16.0,
	"dash_off": 16.0,
	"fall_speed": 68.0,
	"line_stagger": 26.0,
	"line_speed_spread": 0.5,
	"veil_alpha": 0.30,
	"veil_offset": 3.0,
	"veil_dash_on": 22.0,
	"veil_dash_off": 10.0,
	"veil_speed": 52.0,
	"veil_stagger": 30.0,
	"veil_spread": 0.55,
	"grain_alpha": 0.14,
	"grain_period": 2.0,
	"grain_dash_on": 3.0,
	"grain_dash_off": 5.0,
	"grain_speed": 40.0,
	"grain_stagger": 4.0,
	"grain_spread": 0.8,
	"wave_amp": 2.5,
	"wave_length": 18.0,
	"wave_rate": 2.0,
	"drift_amp": 1.0,
	"drift_length": 44.0,
	"drift_wave_speed": 26.0,
}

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
	_push_uniform("line_period", line_period)
	_push_uniform("line_width", line_width)
	_push_uniform("dash_on", dash_on)
	_push_uniform("dash_off", dash_off)
	_push_uniform("fall_speed", fall_speed)
	_push_uniform("line_stagger", line_stagger)
	_push_uniform("line_speed_spread", line_speed_spread)
	_push_uniform("veil_alpha", veil_alpha)
	_push_uniform("veil_offset", veil_offset)
	_push_uniform("veil_dash_on", veil_dash_on)
	_push_uniform("veil_dash_off", veil_dash_off)
	_push_uniform("veil_speed", veil_speed)
	_push_uniform("veil_stagger", veil_stagger)
	_push_uniform("veil_spread", veil_spread)
	_push_uniform("grain_alpha", grain_alpha)
	_push_uniform("grain_period", grain_period)
	_push_uniform("grain_dash_on", grain_dash_on)
	_push_uniform("grain_dash_off", grain_dash_off)
	_push_uniform("grain_speed", grain_speed)
	_push_uniform("grain_stagger", grain_stagger)
	_push_uniform("grain_spread", grain_spread)
	_push_uniform("wave_amp", wave_amp)
	_push_uniform("wave_length", wave_length)
	_push_uniform("wave_rate", wave_rate)
	_push_uniform("drift_amp", drift_amp)
	_push_uniform("drift_length", drift_length)
	_push_uniform("drift_wave_speed", drift_wave_speed)


func _mcp_state() -> Dictionary:
	return {
		"mode": int(sheet_mode),
		"sheet_size": "%dx%d" % [sheet_size.x, sheet_size.y],
		"hole_radius": hole_radius,
		"hole_feather": hole_feather,
		"player_local": "%d,%d" % [int(_player_local.x), int(_player_local.y)],
		"elapsed": _elapsed,
		"core": "%0.0fpx/%0.0fpx dash %0.0f/%0.0f fall %0.0f stagger %0.0f spread %0.2f" % [
			line_width, line_period, dash_on, dash_off, fall_speed, line_stagger, line_speed_spread
		],
		"veil": "alpha %0.2f offset %0.0f dash %0.0f/%0.0f speed %0.0f" % [
			veil_alpha, veil_offset, veil_dash_on, veil_dash_off, veil_speed
		],
		"grain": "alpha %0.2f period %0.0f dash %0.0f/%0.0f speed %0.0f" % [
			grain_alpha, grain_period, grain_dash_on, grain_dash_off, grain_speed
		],
		"waves": "layer1 %0.1fpx / %0.0fpx @%0.1f  layer3 %0.1fpx / %0.0fpx falling %0.0f px/s" % [
			wave_amp, wave_length, wave_rate, drift_amp, drift_length, drift_wave_speed
		],
		"material_ready": _sheet != null and _shader_material != null,
	}


## Applies the shipped look for the mode: sand is the core strands alone, water
## adds the veil and grain tiers. Runs from the `sheet_mode` setter, so switching
## the mode in the inspector installs that look immediately; the pattern fields
## stay exported and can be overridden afterwards.
func apply_mode_preset() -> void:
	var preset: Dictionary = SAND_PRESET if sheet_mode == SheetMode.SAND else WATER_PRESET
	for key: String in preset:
		set(key, preset[key])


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
