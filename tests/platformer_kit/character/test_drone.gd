extends Node

## DroneMotion 的无重力 / 对称 / 水体阻挡契约，外加世界场景里的接线检查。

const DRONE_MOTION: Script = preload("res://addons/platformer_kit/character/drone/drone_motion.gd")
const DRONE_ACTOR_PATH := "res://addons/platformer_kit/character/drone/drone_actor.gd"
const WORLD_ROOT_PATH := "res://scenes/runtime/world_root.tscn"

const MAX_SPEED := 96.0
const ACCELERATION := 900.0
const FRICTION := 700.0
## 与项目 physics_ticks_per_second=120 对齐。
const STEP_SECONDS := 1.0 / 120.0


func run() -> Array[String]:
	var failures: Array[String] = []
	_assert_no_gravity(failures)
	_assert_speed_cap(failures)
	_assert_eight_way_symmetry(failures)
	_assert_water_blocking(failures)
	_assert_probe_offsets(failures)
	_assert_world_wiring(failures)
	return failures


## 1. 零输入悬停 120 步，y 分量必须严格为 0（没有重力项）。
func _assert_no_gravity(failures: Array[String]) -> void:
	var current := Vector2.ZERO
	for _step_index: int in range(120):
		current = DRONE_MOTION.step(current, Vector2.ZERO, STEP_SECONDS, MAX_SPEED, ACCELERATION, FRICTION)
	if current.y != 0.0:
		failures.append("idle drone drifted vertically: velocity.y=%s" % current.y)


## 2. 持续输入必须朝目标方向加速，且不超过 max_speed。
func _assert_speed_cap(failures: Array[String]) -> void:
	var current := Vector2.ZERO
	for _step_index: int in range(240):
		current = DRONE_MOTION.step(current, Vector2.RIGHT, STEP_SECONDS, MAX_SPEED, ACCELERATION, FRICTION)
	if absf(current.x) > MAX_SPEED + 0.001:
		failures.append("horizontal speed exceeded the cap: %s" % current.x)
	if current.x <= 0.0:
		failures.append("right input produced no rightward velocity")


## 3. 八方向对称：某轴无输入时该轴严格为 0，有输入时符号必须跟输入一致。
func _assert_eight_way_symmetry(failures: Array[String]) -> void:
	var directions: Array[Vector2] = [
		Vector2.RIGHT,
		Vector2.LEFT,
		Vector2.DOWN,
		Vector2.UP,
		Vector2(1.0, 1.0),
		Vector2(1.0, -1.0),
		Vector2(-1.0, 1.0),
		Vector2(-1.0, -1.0),
	]
	for direction: Vector2 in directions:
		var current := Vector2.ZERO
		for _step_index: int in range(60):
			current = DRONE_MOTION.step(current, direction, STEP_SECONDS, MAX_SPEED, ACCELERATION, FRICTION)
		if direction.x == 0.0 and current.x != 0.0:
			failures.append("vertical-only input leaked into x for %s" % direction)
		if direction.x > 0.0 and current.x <= 0.0:
			failures.append("rightward input did not move right for %s" % direction)
		if direction.x < 0.0 and current.x >= 0.0:
			failures.append("leftward input did not move left for %s" % direction)
		if direction.y == 0.0 and current.y != 0.0:
			failures.append("horizontal-only input leaked into y for %s" % direction)
		if direction.y > 0.0 and current.y <= 0.0:
			failures.append("downward input did not move down for %s" % direction)
		if direction.y < 0.0 and current.y >= 0.0:
			failures.append("upward input did not move up for %s" % direction)


## 4. 分轴拒绝：只有横向撞水时，纵向位移必须保留。
func _assert_water_blocking(failures: Array[String]) -> void:
	var probes: Array[Vector2] = DRONE_MOTION.probe_offsets(3.0)
	# 水位线：x > 10 的区域是水。机体停在 (5, 0)，向右一步就会进水。
	var flooded := func(point: Vector2) -> bool: return point.x > 10.0
	var horizontal: Vector2 = DRONE_MOTION.resolve_water(
		Vector2(10.0, 0.0), flooded, probes, Vector2(5.0, 0.0)
	)
	if horizontal != Vector2.ZERO:
		failures.append("water did not reject horizontal motion: %s" % horizontal)
	var diagonal: Vector2 = DRONE_MOTION.resolve_water(
		Vector2(10.0, 3.0), flooded, probes, Vector2(5.0, 0.0)
	)
	if diagonal != Vector2(0.0, 3.0):
		failures.append("blocked x also dropped the allowed y of a diagonal move: %s" % diagonal)
	var dry: Vector2 = DRONE_MOTION.resolve_water(
		Vector2(5.0, 3.0), flooded, probes, Vector2.ZERO
	)
	if dry != Vector2(5.0, 3.0):
		failures.append("dry motion was rejected: %s" % dry)
	var never := func(_point: Vector2) -> bool: return false
	if DRONE_MOTION.resolve_water(Vector2(4.0, 4.0), never, probes, Vector2(20.0, 0.0)) != Vector2(4.0, 4.0):
		failures.append("water callback that never blocks still blocked motion")
	if DRONE_MOTION.resolve_water(Vector2(4.0, 4.0), Callable(), probes, Vector2(20.0, 0.0)) != Vector2(4.0, 4.0):
		failures.append("empty water callback blocked motion")


## 5. 探针形状：中心 + 四向，共 5 个。
func _assert_probe_offsets(failures: Array[String]) -> void:
	var probes: Array[Vector2] = DRONE_MOTION.probe_offsets(3.0)
	if probes.size() != 5:
		failures.append("probe_offsets returned %d probes instead of 5" % probes.size())
	if not probes.has(Vector2.ZERO):
		failures.append("probe_offsets is missing the center probe")


## 6. 会话级接线：Drone 必须是 WorldRoot 的直接子节点，并且用水体阻挡者、地形层。
## 只实例化不进场，所以不会启动整个世界。
func _assert_world_wiring(failures: Array[String]) -> void:
	var packed := load(WORLD_ROOT_PATH) as PackedScene
	if packed == null:
		failures.append("world_root.tscn could not be loaded")
		return
	var scene_root := packed.instantiate()
	if scene_root == null:
		failures.append("world_root.tscn could not be instantiated")
		return
	var drone := scene_root.get_node_or_null("Drone")
	if drone == null:
		failures.append("world_root.tscn has no Drone node")
	elif drone.get_parent() != scene_root:
		failures.append("Drone is not a direct child of the world session")
	elif not (drone is CharacterBody2D):
		failures.append("Drone is not a CharacterBody2D")
	else:
		var drone_script := drone.get_script() as Script
		if drone_script == null or drone_script.resource_path != DRONE_ACTOR_PATH:
			failures.append("Drone does not run drone_actor.gd")
		if drone.collision_mask != 25:
			failures.append("Drone collision_mask is not 25 (world + void + one_way)")
		if drone.collision_layer != 32:
			failures.append("Drone collision_layer is not its own free layer (32)")
		if drone.get_node_or_null("CollisionShape2D") == null:
			failures.append("Drone has no CollisionShape2D")
		if NodePath(drone.get("water_blocker_path")) != NodePath("../WaterGrid"):
			failures.append("Drone water_blocker_path does not point at WaterGrid")
		var grid := scene_root.get_node_or_null("WaterGrid")
		if grid == null or not grid.has_method("is_water_at"):
			failures.append("WaterGrid is not available as a water blocker")
	scene_root.free()
