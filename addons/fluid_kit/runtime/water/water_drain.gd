@tool
extends Node2D
## Water drain platform: deletes the water that reaches it.
##
## Place it under a waterfall to make the stream end exactly there instead of
## pooling, or inside a basin to keep its level down. It is a platform in the
## sense of "water dies on this surface": the node itself does not collide with the
## player, only with water.
##
## In the editor the drain draws its rectangle, a hatched fill and its rates: the
## size in pixels and authoring cells, and how fast it pulls the local surface
## down. Without a `FluidRegion` the room's grid never starts, so the drain warns
## about it in the inspector.

const WATER_GROUP := &"water_field"
const DRAIN_GROUP := &"water_drain"
const REGION_GROUP := &"fluid_region"
## Authoring cell size (one terrain tile, the unit of FluidRegion.size_cells).
const CELL_PIXELS := 8.0
const LABEL_FONT_SIZE := 10
const HATCH_SPACING := 4.0
const ARROW_LENGTH := 5.0

const GIZMO_FILL := Color(0.95, 0.5, 0.28, 0.12)
const GIZMO_LINE := Color(1.0, 0.66, 0.38, 0.9)
const GIZMO_HATCH := Color(1.0, 0.66, 0.38, 0.3)
const LABEL_COLOR := Color(1.0, 0.92, 0.82, 0.95)
const LABEL_SHADOW := Color(0.12, 0.05, 0.02, 0.9)

## Rectangle of the drain in px. Kept as `size` for scene compatibility.
@export var size := Vector2(16.0, 6.0):
	set(value):
		size = Vector2(maxf(value.x, 0.0), maxf(value.y, 0.0))
		queue_redraw()
		_update_editor_state()
## Volume removed per second, in px^2/s. Large enough to swallow a waterfall,
## small enough to leave a lingering sheen; raise it for a completely dry grate.
@export_range(0.0, 4000.0, 10.0) var volume_per_second := 900.0:
	set(value):
		volume_per_second = value
		queue_redraw()
		_update_editor_state()
@export var show_grate := true
@export var grate_color := Color(0.22, 0.36, 0.42, 0.9)

var _grid: Node
var _removed := 0.0


func _ready() -> void:
	add_to_group(DRAIN_GROUP)
	queue_redraw()
	if Engine.is_editor_hint():
		update_configuration_warnings()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var grid := _resolve_grid()
	if grid == null:
		return
	var step := volume_per_second * delta
	_removed += step
	var drain_size := size
	grid.call("remove_water", global_position, maxf(drain_size.x, drain_size.y) * 0.5, step)


func get_removed_volume() -> float:
	return _removed


## Drop of the local surface per second, in px/s: the removed volume spread over
## the `size.x` one-pixel columns the drain covers. This is the readout to compare
## against `WaterSource.get_level_rise_per_second()`: the drain has to beat the
## source or the pool never goes down.
func get_level_drop_per_second() -> float:
	return volume_per_second / maxf(size.x, 1.0)


## Size in authoring cells (8 px), e.g. 2.0 x 0.5 for the default 16x4 px grate.
func get_size_in_cells() -> Vector2:
	return size / CELL_PIXELS


# ------------------------------------------------------------------ editor gizmo

func _draw() -> void:
	if Engine.is_editor_hint():
		# The gizmo replaces the grate preview: hatch and arrows read as a drain,
		# while the grate itself is a gameplay look.
		_draw_editor_gizmo()
		return
	if show_grate:
		_draw_grate()


func _draw_editor_gizmo() -> void:
	var drain_size := size
	var half_size := drain_size * 0.5
	var rect := Rect2(-half_size, drain_size)
	draw_rect(rect, GIZMO_FILL, true)
	# 45-degree hatch so a drain never reads as a solid platform.
	var span := drain_size.x + drain_size.y
	var offset := HATCH_SPACING
	while offset < span:
		var from := Vector2(
			maxf(offset - drain_size.y, 0.0), minf(offset, drain_size.y)
		) - half_size
		var to := Vector2(
			minf(offset, drain_size.x), maxf(offset - drain_size.x, 0.0)
		) - half_size
		draw_line(from, to, GIZMO_HATCH, 1.0)
		offset += HATCH_SPACING
	draw_rect(rect, GIZMO_LINE, false, 1.0)
	_draw_inward_arrows(half_size)

	var lines: Array[String] = [
		"%d×%dpx (%.1f×%.1f格)" % [
			roundi(drain_size.x), roundi(drain_size.y),
			drain_size.x / CELL_PIXELS, drain_size.y / CELL_PIXELS,
		],
		"-%d/s → 液面 -%.1fpx/s" % [roundi(volume_per_second), get_level_drop_per_second()],
	]
	_draw_readout(Vector2(half_size.x + 4.0, -half_size.y - 10.0), lines)


## Four arrows pointing into the rectangle, so the "water dies here" direction is
## readable at a glance.
func _draw_inward_arrows(half_size: Vector2) -> void:
	var reach := maxf(minf(half_size.x, half_size.y) - 1.0, 2.0)
	_draw_arrow(Vector2(-half_size.x, 0.0), Vector2(-half_size.x + reach, 0.0))
	_draw_arrow(Vector2(half_size.x, 0.0), Vector2(half_size.x - reach, 0.0))
	_draw_arrow(Vector2(0.0, -half_size.y), Vector2(0.0, -half_size.y + reach))
	_draw_arrow(Vector2(0.0, half_size.y), Vector2(0.0, half_size.y - reach))


func _draw_arrow(from: Vector2, to: Vector2) -> void:
	draw_line(from, to, GIZMO_LINE, 1.0)
	var direction := (to - from).normalized()
	if direction == Vector2.ZERO:
		return
	var normal := Vector2(-direction.y, direction.x)
	var head := to - direction * 3.0
	draw_line(to, head + normal * 2.0, GIZMO_LINE, 1.0)
	draw_line(to, head - normal * 2.0, GIZMO_LINE, 1.0)


func _draw_grate() -> void:
	var drain_size := size
	var half_size := drain_size * 0.5
	draw_rect(Rect2(-half_size, drain_size), grate_color, false, 1.0)
	var teeth := maxi(2, int(drain_size.x / 4.0))
	for index: int in range(teeth):
		var x := -half_size.x + (float(index) + 0.5) * (drain_size.x / float(teeth))
		draw_line(
			Vector2(x, -half_size.y + 1.0), Vector2(x, half_size.y - 1.0),
			Color(grate_color.r, grate_color.g, grate_color.b, 0.55), 1.0
		)


func _draw_readout(origin: Vector2, lines: Array[String]) -> void:
	var font := ThemeDB.fallback_font
	for index: int in lines.size():
		var baseline := origin + Vector2(0.0, float(index) * (LABEL_FONT_SIZE + 2.0))
		draw_string(
			font, baseline + Vector2.ONE, lines[index],
			HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FONT_SIZE, LABEL_SHADOW
		)
		draw_string(
			font, baseline, lines[index],
			HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FONT_SIZE, LABEL_COLOR
		)


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	var regions := _collect_region_nodes()
	if regions.is_empty():
		warnings.append("这个房间没有 FluidRegion：运行时不会排水")
	elif not _intersects_region(regions):
		warnings.append("排水闸在 FluidRegion 矩形之外，水会直接漏掉")
	if size.x <= 0.0 or size.y <= 0.0:
		warnings.append("尺寸有 0 分量：永不生效")
	return warnings


# ------------------------------------------------------------------ room lookups

## See water_source.gd: `owner` climbs to the room root, so a drain only sees the
## regions of its own room and not every other loaded room.
func _collect_region_nodes() -> Array[Node]:
	var result: Array[Node] = []
	var room_root := _find_room_root()
	if room_root == null:
		return result
	var pending: Array[Node] = [room_root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node.is_in_group(REGION_GROUP) and node.has_method(&"get_world_rect"):
			result.append(node)
		for child: Node in node.get_children():
			pending.append(child)
	return result


func _find_room_root() -> Node:
	var node: Node = self
	var guard := 0
	while node.owner != null and guard < 64:
		node = node.owner
		guard += 1
	return node


func _intersects_region(regions: Array[Node]) -> bool:
	var drain_rect := Rect2(global_position - size * 0.5, size)
	for node: Node in regions:
		var rect: Rect2 = node.call("get_world_rect")
		if rect.size.x > 0.0 and rect.size.y > 0.0 and drain_rect.intersects(rect):
			return true
	return false


func _update_editor_state() -> void:
	if Engine.is_editor_hint():
		update_configuration_warnings()


## See water_source.gd: the group holds the field and the grid, and only the
## grid answers remove_water().
func _resolve_grid() -> Node:
	if _grid != null and is_instance_valid(_grid):
		return _grid
	if get_tree() == null:
		return null
	for node: Node in get_tree().get_nodes_in_group(WATER_GROUP):
		if node.has_method(&"remove_water"):
			_grid = node
			return _grid
	return null
