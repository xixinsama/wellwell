@tool
extends Node2D
## Infinite water source: feeds the room's water grid every physics tick.
##
## Drop one at the lip of a cliff to build a waterfall, or inside a basin to keep a
## pool topped up. The amount is per second, so a big [member volume_per_second]
## fills fast and a small one trickles; nothing is ever "used up", hence infinite.
##
## The grid is found through the `water_field` group, so it works in any room the
## water plugin streams in. In the editor the source draws its radius, the column
## width and the numbers that matter: the surface rise per second and how long the
## room's fluid region takes to fill. A room with no `FluidRegion` keeps the grid
## inert, so the source warns about it in the inspector unless it carries its own
## region through [member implicit_region_cells].

const WATER_GROUP := &"water_field"
const SOURCE_GROUP := &"water_source"
const REGION_GROUP := &"fluid_region"
## Authoring cell size (one terrain tile, the unit of FluidRegion.size_cells).
const CELL_PIXELS := 8.0
const LABEL_FONT_SIZE := 10
const DRAW_ARROW_LENGTH := 10.0

const GIZMO_FILL := Color(0.35, 0.75, 1.0, 0.12)
const GIZMO_LINE := Color(0.45, 0.85, 1.0, 0.9)
const GIZMO_SOFT := Color(0.45, 0.85, 1.0, 0.55)
const LABEL_COLOR := Color(0.86, 0.97, 1.0, 0.95)
const LABEL_SHADOW := Color(0.02, 0.06, 0.12, 0.9)

@export_range(1.0, 40.0, 1.0) var radius := 6.0:
	set(value):
		radius = value
		queue_redraw()
		_update_editor_state()
@export_range(0.0, 600.0, 1.0) var volume_per_second := 90.0:
	set(value):
		volume_per_second = value
		queue_redraw()
		_update_editor_state()
## Clamp: stop feeding once the local surface is this close to the source.
@export_range(0.0, 200.0, 1.0) var max_fill_headroom := 0.0
## Region the source stands in for when the room has no `FluidRegion`: a fall of
## the radius width, `implicit_region_cells.y` cells tall, starting at the source.
## `x` 0 means "as wide as the fall"; `(0, 24)` is the default. `Vector2i.ZERO`
## disables it. Like a `FluidRegion`, the rectangle starts filled with water.
@export var implicit_region_cells := Vector2i(0, 24):
	set(value):
		implicit_region_cells = Vector2i(maxi(value.x, 0), maxi(value.y, 0))
		_sync_region_group()
		queue_redraw()
		_update_editor_state()

var _grid: Node
var _fed := 0.0


func _ready() -> void:
	add_to_group(SOURCE_GROUP)
	_sync_region_group()
	queue_redraw()
	if Engine.is_editor_hint():
		update_configuration_warnings()


func _process(_delta: float) -> void:
	# The gizmo reads the room around it, and neither the room nor its regions
	# emits a signal the node could listen to. Editor only: a running game must not
	# redraw this canvas item.
	if Engine.is_editor_hint():
		queue_redraw()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var grid := _resolve_grid()
	if grid == null:
		return
	if max_fill_headroom > 0.0:
		var surface: float = float(grid.call("get_surface_y_at", global_position.x))
		if surface != INF and surface < global_position.y - max_fill_headroom:
			return
	# Feed the volume of this tick, not the running total: volume_per_second has to
	# mean px^2 per second, and the gizmo readout promises exactly that.
	var step := volume_per_second * delta
	_fed += step
	grid.call("add_water", global_position, radius, step)


func get_fed_volume() -> float:
	return _fed


# ------------------------------------------------------------------ authoring API

## Rise of the local surface per second, in px/s. The injected volume is spread over
## the `2 * radius + 1` one-pixel columns the fall covers, so this is the number a
## gizmo or a doc should quote next to [member volume_per_second].
func get_level_rise_per_second() -> float:
	return volume_per_second / maxf(2.0 * radius + 1.0, 1.0)


## Seconds the authored fluid region takes to fill at this rate, or -1.0 when there
## is no region. The area is the rectangle's geometric area in px^2 (walls inside
## the region are not subtracted), so it is the same unit as [member volume_per_second].
func get_seconds_to_fill() -> float:
	if volume_per_second <= 0.0:
		return -1.0
	var area := _get_region_area()
	if area <= 0.0:
		return -1.0
	return area / volume_per_second


## Width of the fall in authoring cells (8 px), e.g. 1.4 cells for radius 5.
func get_fall_width_in_cells() -> float:
	return (2.0 * radius + 1.0) / CELL_PIXELS


## Rectangle this source stands in for when the room has no `FluidRegion`.
##
## A `WaterGrid` room with no region is inert, and the source cannot fake one with
## an empty rect: the grid collects regions with this very method. Empty when
## [member implicit_region_cells] disables the fallback.
func get_world_rect() -> Rect2:
	if implicit_region_cells == Vector2i.ZERO or implicit_region_cells.y <= 0:
		return Rect2()
	var width_px := maxf(ceilf((2.0 * radius + 1.0) / CELL_PIXELS) * CELL_PIXELS, CELL_PIXELS)
	if implicit_region_cells.x > 0:
		width_px = float(implicit_region_cells.x) * CELL_PIXELS
	return Rect2(
		global_position + Vector2(-width_px * 0.5, 0.0),
		Vector2(width_px, float(implicit_region_cells.y) * CELL_PIXELS)
	)


# ------------------------------------------------------------------ editor gizmo

## Editor readout: the radius is the only thing you need to place it, so show it
## plus the two numbers that are otherwise guesswork (px/s and seconds to fill).
func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	draw_circle(Vector2.ZERO, radius, GIZMO_FILL)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, GIZMO_LINE, 1.0)
	draw_line(Vector2(-2.0, 0.0), Vector2(2.0, 0.0), LABEL_COLOR, 1.0)
	draw_line(Vector2(0.0, -2.0), Vector2(0.0, 2.0), LABEL_COLOR, 1.0)
	var fall_end := Vector2(0.0, maxf(radius, DRAW_ARROW_LENGTH))
	draw_line(Vector2.ZERO, fall_end, GIZMO_SOFT, 1.0)
	draw_line(fall_end, fall_end + Vector2(-2.0, -3.0), GIZMO_SOFT, 1.0)
	draw_line(fall_end, fall_end + Vector2(2.0, -3.0), GIZMO_SOFT, 1.0)

	var lines: Array[String] = [
		"r=%dpx (%.1f格)" % [roundi(radius), radius / CELL_PIXELS],
		"+%d/s → 液面 %.1fpx/s" % [roundi(volume_per_second), get_level_rise_per_second()],
	]
	var seconds := get_seconds_to_fill()
	if seconds > 0.0:
		lines.append("灌满全池还需 ~%ds" % roundi(seconds))
	_draw_readout(Vector2(radius + 4.0, -radius - 10.0), lines)


## Three lines of small text above and right of the node, with a 1 px dark offset
## behind the bright text so it stays readable over terrain.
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
	var has_implicit := implicit_region_cells != Vector2i.ZERO and implicit_region_cells.y > 0
	if regions.is_empty() and not has_implicit:
		warnings.append(
			"这个房间没有 FluidRegion：运行时不会注水（水源可设 implicit_region_cells 自带区域）"
		)
	elif not regions.is_empty() and not _intersects_region(regions):
		warnings.append("水源在 FluidRegion 矩形之外，水会直接漏掉")
	if radius < CELL_PIXELS:
		warnings.append("半径不到一格（8px），水柱会很细")
	return warnings


# ------------------------------------------------------------------ room lookups

## Region markers in the same scene subtree as this source. The room is either the
## scene root of the open room (editor) or the instantiated runtime root (game);
## `owner` climbs to exactly that root, while the whole tree would also see the
## regions of every other loaded room.
func _collect_region_nodes() -> Array[Node]:
	var result: Array[Node] = []
	var room_root := _find_room_root()
	if room_root == null:
		return result
	var pending: Array[Node] = [room_root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node != self and node.is_in_group(REGION_GROUP) and node.has_method(&"get_world_rect"):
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
	var fall_rect := Rect2(
		global_position - Vector2(radius, 0.0),
		Vector2(radius * 2.0, maxf(radius * 2.0, CELL_PIXELS))
	)
	for node: Node in regions:
		var rect: Rect2 = node.call("get_world_rect")
		if rect.size.x > 0.0 and rect.size.y > 0.0 and fall_rect.intersects(rect):
			return true
	return false


## Total authored region area in px^2. Falls back to this source's implicit region
## when the room has no marker, matching what the grid will actually fill.
func _get_region_area() -> float:
	var area := 0.0
	for node: Node in _collect_region_nodes():
		var rect: Rect2 = node.call("get_world_rect")
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			area += rect.size.x * rect.size.y
	if area > 0.0:
		return area
	if implicit_region_cells != Vector2i.ZERO:
		var own := get_world_rect()
		return own.size.x * own.size.y
	return 0.0


func _sync_region_group() -> void:
	if implicit_region_cells == Vector2i.ZERO:
		remove_from_group(REGION_GROUP)
		return
	if not is_in_group(REGION_GROUP):
		add_to_group(REGION_GROUP)


func _update_editor_state() -> void:
	if Engine.is_editor_hint():
		update_configuration_warnings()


## The water group holds both the WaterField and the WaterGrid; only the grid
## answers add_water(), so pick by capability instead of by group order.
func _resolve_grid() -> Node:
	if _grid != null and is_instance_valid(_grid):
		return _grid
	if get_tree() == null:
		return null
	for node: Node in get_tree().get_nodes_in_group(WATER_GROUP):
		if node.has_method(&"add_water"):
			_grid = node
			return _grid
	return null
