class_name DroneMotion
extends RefCounted

## 无重力飞行体的速度解算与探针辅助。
##
## 纯数学，不碰节点、物理服务器或任何可选 addon。水体阻挡通过 [Callable]
## 注入，所以 kit 不需要知道 fluid_kit 是否存在（见 [method resolve_water]）。

## 判为零输入的阈值（长度平方，省一次开方）。
const DIRECTION_EPSILON := 0.000001


## 一步速度解算。垂直与水平完全对称：函数里没有任何重力项，y 分量只可能由
## [param direction] 产生。
##
## [param direction] 为零向量时速度按 `friction * delta` 衰减到 0；否则朝
## `direction.normalized() * max_speed` 以 `acceleration * delta` 逼近，并把
## 长度夹到 [param max_speed]。
static func step(
	velocity: Vector2,
	direction: Vector2,
	delta: float,
	max_speed: float,
	acceleration: float,
	friction: float
) -> Vector2:
	var elapsed := maxf(delta, 0.0)
	if direction.length_squared() <= DIRECTION_EPSILON:
		return velocity.move_toward(Vector2.ZERO, friction * elapsed)
	var target := direction.normalized() * max_speed
	var next := velocity.move_toward(target, acceleration * elapsed)
	var cap_squared := max_speed * max_speed
	if max_speed > 0.0 and next.length_squared() > cap_squared:
		next = next.normalized() * max_speed
	return next


## 机体探针：中心加四个方向各一个，用于水体阻挡判定。
static func probe_offsets(radius: float) -> Array[Vector2]:
	var offsets: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(radius, 0.0),
		Vector2(-radius, 0.0),
		Vector2(0.0, radius),
		Vector2(0.0, -radius),
	]
	return offsets


## 分轴拒绝本帧位移：先试 `(motion.x, 0)`，再试 `(0, motion.y)`。
##
## 每个探针在**移动后**的位置上查询一次 [param blocked]（`origin + probe + 该轴位移`），
## 命中就把这一轴清零，另一轴不受影响。查落点而不是查当前位置有两个好处：
## 机体停在水面边缘而不是陷进去，也不会因为边缘接触而失去另一轴的自由度。
## [param blocked] 为空 Callable 时一律不挡。
static func resolve_water(
	motion: Vector2,
	blocked: Callable,
	probes: Array[Vector2],
	origin: Vector2
) -> Vector2:
	var allowed := Vector2.ZERO
	if not _is_axis_blocked(Vector2(motion.x, 0.0), blocked, probes, origin):
		allowed.x = motion.x
	if not _is_axis_blocked(Vector2(0.0, motion.y), blocked, probes, origin):
		allowed.y = motion.y
	return allowed


## 该轴位移的落点是否落在水里。
static func _is_axis_blocked(
	axis_motion: Vector2,
	blocked: Callable,
	probes: Array[Vector2],
	origin: Vector2
) -> bool:
	if blocked.is_null() or axis_motion == Vector2.ZERO:
		return false
	for probe: Vector2 in probes:
		if bool(blocked.call(origin + probe + axis_motion)):
			return true
	return false
