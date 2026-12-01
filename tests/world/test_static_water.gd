extends Node

## StaticWater: a block of water that never moves.
##
## Three promises, checked headless:
##   1. the node answers the water queries for exactly its rectangle and nothing
##      else (a block in mid-air does not leak water below itself);
##   2. it does not fall or drift: no physics, no gravity, the rect is the authored
##      rect forever;
##   3. WaterGrid answers for it even when the room has no simulated pool, so the
##      player, the drone and the splash effect all work in a static-only room.

const STATIC_WATER := preload("res://addons/fluid_kit/runtime/water/static_water.gd")
const WATER_GRID := preload("res://addons/fluid_kit/runtime/water/water_grid.gd")
const ROOM_DATA := preload("res://resources/rooms/generated/room_00_00.tres")
const RUNTIME_SCENE := preload("res://scenes/rooms/generated/room_00_00/runtime.tscn")
const TERRAIN_SCENE := preload("res://scenes/rooms/generated/room_00_00/terrain.tscn")

## The two authored blocks in room_00_00, in room-local pixels.
const FLOAT_RECT := Rect2(136.0, 84.0, 64.0, 32.0)
const POOL_RECT := Rect2(200.0, 136.0, 64.0, 16.0)

var _splash_hits := 0


func run() -> Array[String]:
	var failures: Array[String] = []
	_assert_query_contract(failures)
	_assert_it_does_not_move(failures)
	_assert_grid_answers_without_a_simulation(failures)
	_assert_splash_reaches_the_body(failures)
	return failures


# ------------------------------------------------------------------ node contract

func _assert_query_contract(failures: Array[String]) -> void:
	var host := Node2D.new()
	add_child(host)
	var body := STATIC_WATER.new() as Node2D
	body.set("size_cells", Vector2i(8, 4))
	body.position = Vector2(16.0, 16.0)
	host.add_child(body)

	var rect: Rect2 = body.call("get_world_rect")
	if rect != Rect2(16.0, 16.0, 64.0, 32.0):
		failures.append("static water rect is %s, expected (16,16) 64x32" % str(rect))
	if not bool(body.call("is_ready")):
		failures.append("a sized static water body is not ready")

	var inside := Vector2(40.0, 30.0)
	if not bool(body.call("is_water_at", inside)):
		failures.append("a point inside the body is not water")
	if bool(body.call("is_water_at", Vector2(40.0, 60.0))):
		failures.append("a point below the body counts as water (it would leak)")
	if bool(body.call("is_water_at", Vector2(10.0, 30.0))):
		failures.append("a point left of the body counts as water")

	var surface := float(body.call("get_surface_y_at_point", inside))
	if not is_equal_approx(surface, 16.0):
		failures.append("surface inside the body is %s, expected its top edge 16" % surface)
	if float(body.call("get_surface_y_at_point", Vector2(40.0, 80.0))) != INF:
		failures.append("a point below the body reported a surface")

	if not is_zero_approx(float(body.call("get_flow_velocity_at_point", inside))):
		failures.append("static water reported a flow")
	if not is_equal_approx(float(body.call("get_depth_at_point", inside)), 32.0):
		failures.append("static water reported the wrong depth")

	host.free()


# --------------------------------------------------------------------- it floats

func _assert_it_does_not_move(failures: Array[String]) -> void:
	var host := Node2D.new()
	add_child(host)
	var body := STATIC_WATER.new() as Node2D
	body.set("size_cells", Vector2i(4, 3))
	body.position = Vector2(100.0, 40.0)
	host.add_child(body)
	if body is CharacterBody2D or body is RigidBody2D:
		failures.append("static water is a physics body: it would fall")
	var start := body.global_position
	var start_rect: Rect2 = body.call("get_world_rect")
	for _step in 20:
		body.call("_process", 0.05)
	if body.global_position != start:
		failures.append("static water drifted from %s to %s" % [str(start), str(body.global_position)])
	if (body.call("get_world_rect") as Rect2) != start_rect:
		failures.append("static water changed its rect over time")
	if start_rect.position.y > start_rect.end.y:
		failures.append("static water rect is inverted")
	host.free()


# --------------------------------------------------------------- grid as a facade

func _assert_grid_answers_without_a_simulation(failures: Array[String]) -> void:
	var runtime := RUNTIME_SCENE.instantiate() as Node2D
	var terrain := TERRAIN_SCENE.instantiate() as Node2D
	add_child(runtime)
	add_child(terrain)
	var grid := WATER_GRID.new() as Node2D
	add_child(grid)
	if not bool(grid.call("bind_room_with_origin", ROOM_DATA, terrain, Vector2i.ZERO)):
		failures.append("water grid refused a room that only holds static water")
		_cleanup(grid, runtime, terrain)
		return

	var state: Dictionary = grid.call("get_debug_state")
	if not bool(state.get("ready", false)):
		failures.append("the grid is not ready in a static-only room (the player would not swim)")
	if int(state.get("static_bodies", 0)) != 2:
		failures.append("the grid collected %d static bodies, expected 2" % int(state.get("static_bodies", 0)))
	if not bool(grid.call("is_ready")):
		failures.append("is_ready() is false with two static bodies in the room")

	var inside_float := FLOAT_RECT.position + FLOAT_RECT.size * 0.5
	var inside_pool := POOL_RECT.position + POOL_RECT.size * 0.5
	var between := Vector2(160.0, 132.0)
	if not bool(grid.call("is_water_at", inside_float)):
		failures.append("the grid does not report the floating block as water")
	if not bool(grid.call("is_water_at", inside_pool)):
		failures.append("the grid does not report the floor pool as water")
	if bool(grid.call("is_water_at", between)):
		failures.append("the grid reports water between the two blocks")

	var float_surface := float(grid.call("get_surface_y_at_point", inside_float))
	if not is_equal_approx(float_surface, FLOAT_RECT.position.y):
		failures.append("floating block surface is %s, expected %s" % [float_surface, FLOAT_RECT.position.y])
	if float(grid.call("get_surface_y_at_point", between)) != INF:
		failures.append("the grid reports a surface in the dry gap between blocks")
	if float(grid.call("get_surface_y_at", inside_float.x)) != FLOAT_RECT.position.y:
		failures.append("the column query does not see the floating block")
	if float(grid.call("get_depth_at", inside_float.x)) <= 0.0:
		failures.append("the depth query does not see the floating block")
	if not is_zero_approx(float(grid.call("get_flow_velocity_at_point", inside_float))):
		failures.append("a swimmer inside static water would be pushed by a flow")
	_cleanup(grid, runtime, terrain)


func _assert_splash_reaches_the_body(failures: Array[String]) -> void:
	var runtime := RUNTIME_SCENE.instantiate() as Node2D
	var terrain := TERRAIN_SCENE.instantiate() as Node2D
	add_child(runtime)
	add_child(terrain)
	var grid := WATER_GRID.new() as Node2D
	add_child(grid)
	if not bool(grid.call("bind_room_with_origin", ROOM_DATA, terrain, Vector2i.ZERO)):
		failures.append("water grid refused the static room for the splash case")
		_cleanup(grid, runtime, terrain)
		return
	var body := runtime.find_child("FloatWater", true, false)
	if body == null:
		failures.append("the baked room lost its floating water block")
		_cleanup(grid, runtime, terrain)
		return
	_splash_hits = 0
	body.connect(&"splash_requested", Callable(self, "_on_splash"))
	grid.call("request_splash_at", FLOAT_RECT.position + FLOAT_RECT.size * 0.5, 260.0)
	if _splash_hits != 1:
		failures.append("the grid dropped a splash that landed in static water")
	_cleanup(grid, runtime, terrain)


func _on_splash(_world_position: Vector2, _power: float) -> void:
	_splash_hits += 1


func _cleanup(grid: Node, runtime: Node, terrain: Node) -> void:
	# Free immediately: a queued-free grid stays in the "water_field" group until
	# the end of the frame and the next case would resolve it as the active field.
	grid.free()
	runtime.free()
	terrain.free()
