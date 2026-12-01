@tool
class_name StaticWater
extends Node2D

## A rectangle of water that stays exactly where it is put.
##
## Unlike [FluidRegion] nothing is simulated: the body never falls, never spreads
## and never spills, so a block can hang in mid-air, sit inside a wall, or be
## stacked. It is the authoring primitive for "put water here".
##
## [WaterGrid] collects these on room entry and answers the swimming, drone and
## splash queries for them, so the player swims in static water through the same
## path as a simulated pool. The body draws itself; the grid's texture is only
## used for simulated pools.
##
## Place instances under `RoomContent/Entities` so they bake with the room.

signal splash_requested(world_position: Vector2, power: float)

const CELL_PIXELS := 8
const STATIC_GROUP := &"static_water"
const BODY_NODE_NAME := "Body"

const PREVIEW_WATER := Color(0.24, 0.66, 0.95, 0.30)
const PREVIEW_BORDER := Color(0.55, 0.9, 1.0, 0.95)
const PREVIEW_SURFACE := Color(0.85, 0.98, 1.0, 0.95)

const WATER_SHADER := preload("res://addons/fluid_kit/runtime/water/static_water.gdshader")

## Body size in 8 px cells. The rectangle starts at this node's origin.
@export var size_cells := Vector2i(8, 4):
	set(value):
		size_cells = Vector2i(maxi(value.x, 1), maxi(value.y, 1))
		_sync_body()
		queue_redraw()
@export var water_id := ""
## Depth tint: the top of the body and its bottom.
@export var shallow_color := Color(0.24, 0.66, 0.95):
	set(value):
		shallow_color = value
		_push_uniforms()
@export var deep_color := Color(0.04, 0.16, 0.42):
	set(value):
		deep_color = value
		_push_uniforms()
@export var surface_color := Color(0.85, 0.97, 1.0):
	set(value):
		surface_color = value
		_push_uniforms()
@export_range(0.0, 1.0, 0.01) var body_alpha := 0.86:
	set(value):
		body_alpha = value
		_push_uniforms()
@export_group("Surface")
## Surface wobble amplitude in pixels. 0 gives a dead-flat surface.
@export_range(0.0, 8.0, 0.5) var wave_height := 2.0:
	set(value):
		wave_height = value
		_push_uniforms()
@export_range(4.0, 120.0, 1.0) var wave_length := 26.0:
	set(value):
		wave_length = value
		_push_uniforms()
@export_range(0.0, 6.0, 0.05) var wave_speed := 1.35:
	set(value):
		wave_speed = value
		_push_uniforms()
@export_range(0.0, 1.0, 0.05) var caustic_strength := 0.10:
	set(value):
		caustic_strength = value
		_push_uniforms()
@export_group("Feedback")
@export var splash_scene: PackedScene

var _body: Sprite2D
var _material: ShaderMaterial
var _elapsed := 0.0
var _pushed: Dictionary = {}


func _ready() -> void:
	add_to_group(STATIC_GROUP)
	if water_id.is_empty():
		water_id = String(name)
	_build_body()
	_sync_body()
	_push_uniforms()
	queue_redraw()


func _exit_tree() -> void:
	remove_from_group(STATIC_GROUP)


func _process(delta: float) -> void:
	# The wobble is part of the authoring preview, so it animates in the editor
	# too; it is one uniform write per frame.
	if _material == null:
		return
	_elapsed += delta
	_material.set_shader_parameter("time_seconds", _elapsed)


# ------------------------------------------------------------------------- queries

func is_ready() -> bool:
	return is_inside_tree() and size_cells.x > 0 and size_cells.y > 0


func get_world_rect() -> Rect2:
	return Rect2(global_position, Vector2(size_cells) * CELL_PIXELS)


func get_cell_rect() -> Rect2i:
	return Rect2i(Vector2i(global_position) / CELL_PIXELS, size_cells)


func is_water_at(point: Vector2) -> bool:
	return get_world_rect().has_point(point)


## The surface of this body at the point: its top edge when the point is inside.
## INF otherwise, so a body above the swimmer never answers for it.
func get_surface_y_at_point(point: Vector2) -> float:
	if not get_world_rect().has_point(point):
		return INF
	return global_position.y


# Static water never flows.
func get_flow_velocity_at_point(_point: Vector2) -> float:
	return 0.0


func get_depth_at_point(point: Vector2) -> float:
	var rect := get_world_rect()
	if not rect.has_point(point):
		return 0.0
	return rect.end.y - rect.position.y


func request_splash_at(point: Vector2, impact_speed: float) -> void:
	var rect := get_world_rect()
	if not rect.has_point(point):
		return
	var energy := clampf(impact_speed / 300.0, 0.0, 1.4)
	var power := 0.35 + energy * 1.2
	splash_requested.emit(Vector2(point.x, rect.position.y), power)
	if splash_scene == null:
		return
	var fx := splash_scene.instantiate() as Node2D
	if fx == null:
		return
	fx.top_level = true
	fx.z_as_relative = false
	fx.z_index = 3
	fx.set("autoplay", false)
	fx.set("free_when_done", true)
	fx.set("options", {"power": power})
	add_child(fx)
	fx.global_position = Vector2(point.x, rect.position.y)
	if fx.has_method("play"):
		fx.call("play")


func _mcp_state() -> Dictionary:
	return {
		"water_id": water_id,
		"size_cells": "%dx%d" % [size_cells.x, size_cells.y],
		"world_rect": str(get_world_rect()),
		"ready": is_ready(),
		"body_visible": _body != null and _body.visible,
	}


# ------------------------------------------------------------------------- render

func _build_body() -> void:
	if _body != null:
		return
	var pixel_image: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	pixel_image.fill(Color.WHITE)
	_material = ShaderMaterial.new()
	_material.shader = WATER_SHADER
	_body = Sprite2D.new()
	_body.name = BODY_NODE_NAME
	_body.texture = ImageTexture.create_from_image(pixel_image)
	_body.centered = false
	_body.position = Vector2.ZERO
	_body.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Behind the player (z 10) and the foreground sheets, in front of terrain.
	_body.z_index = 1
	_body.z_as_relative = false
	_body.material = _material
	add_child(_body)


func _sync_body() -> void:
	if _body == null:
		return
	_body.scale = Vector2(size_cells) * CELL_PIXELS


func _push_uniforms() -> void:
	if _material == null:
		return
	_set_uniform("body_size", Vector2(size_cells) * CELL_PIXELS)
	_set_uniform("shallow_color", Vector3(shallow_color.r, shallow_color.g, shallow_color.b))
	_set_uniform("deep_color", Vector3(deep_color.r, deep_color.g, deep_color.b))
	_set_uniform("surface_color", Vector3(surface_color.r, surface_color.g, surface_color.b))
	_set_uniform("body_alpha", body_alpha)
	_set_uniform("wave_height", wave_height)
	_set_uniform("wave_length", wave_length)
	_set_uniform("wave_speed", wave_speed)
	_set_uniform("caustic_strength", caustic_strength)


func _set_uniform(uniform_name: String, value: Variant) -> void:
	if _pushed.has(uniform_name) and _pushed[uniform_name] == value:
		return
	_pushed[uniform_name] = value
	_material.set_shader_parameter(uniform_name, value)


# ------------------------------------------------------------------------- editor

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var rect := Rect2(Vector2.ZERO, Vector2(size_cells) * CELL_PIXELS)
	draw_rect(rect, PREVIEW_WATER, true)
	draw_rect(rect, PREVIEW_BORDER, false, 1.0)
	var dip := maxf(wave_height, 0.0) * 0.5
	draw_line(Vector2(0.0, dip), Vector2(rect.size.x, dip), PREVIEW_SURFACE, 1.0)
	draw_string(
		ThemeDB.fallback_font,
		Vector2(2, -2),
		"static water %dx%d %s" % [size_cells.x, size_cells.y, water_id],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		8,
		Color(1.0, 1.0, 1.0, 0.85)
	)


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if size_cells.x < 1 or size_cells.y < 1:
		warnings.append("water body has no cells: set size_cells to at least 1x1")
	if is_inside_tree():
		for node: Node in get_tree().get_nodes_in_group(&"fluid_region"):
			if node == self or not node.has_method("get_world_rect"):
				continue
			var region: Rect2 = node.call("get_world_rect")
			if region.intersects(get_world_rect()):
				warnings.append(
					"overlaps the simulated pool '%s': static water and a FluidRegion in the same place fight for the same pixels"
					% String(node.name)
				)
				break
	return warnings
