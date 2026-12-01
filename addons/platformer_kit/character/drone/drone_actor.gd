class_name DroneActor
extends CharacterBody2D

## 会话级无重力飞行体（玩家释放出来的无人机机体）。
##
## 它是 WorldRoot 的直接子节点（和 Player 同级）：地形一次装载后常驻，而房间实体
## [RoomRuntime] 会随房间切换被 `free()`，所以无人机不能住在房间里。
##
## 三种状态，由 [DroneRelay] 驱动：
## - `deployed == false`（默认）：收在包里，不显示、不模拟。
## - `deployed == true, active == false`：停在世界里，悬停不动，可见（只在它自己的
##   房间是当前房间时显示），可以被玩家走过去、也可以随时切换接管。
## - `deployed == true, active == true`：被玩家操控，吃方向键。
##
## 手感参数全部导出，改完不用动代码。

const DRONE_MOTION: Script = preload("res://addons/platformer_kit/character/drone/drone_motion.gd")

const BODY_COLOR := Color(0.72, 0.79, 0.86)
const ROTOR_COLOR := Color(0.33, 0.37, 0.44)
const LIGHT_ON_COLOR := Color(1.0, 0.62, 0.22)
const LIGHT_OFF_COLOR := Color(0.36, 0.25, 0.16)

## 指示灯翻转周期（毫秒）。
const BLINK_PERIOD_MS := 400
## 可见时的重绘节流间隔（帧）。无人机只有 3 个矩形会动，不需要每帧重画。
const REDRAW_INTERVAL := 6

@export_group("Handling")
## 巡航速度上限（px/s）。玩家跑速是 100，无人机略慢一点才像"飞行器"。
@export var max_speed := 96.0
## 起步加速度（px/s²）。
@export var acceleration := 900.0
## 松手后的减速度（px/s²）。
@export var friction := 700.0
## 机体探针半径（px），决定它离水面/墙面能贴多近。
@export var body_radius := 3.0
## 悬停呼吸幅度（px），纯视觉，不参与碰撞。
@export var hover_bob := 1.0
## 悬停呼吸周期（秒）。
@export var hover_period := 0.8

@export_group("Wiring")
@export var water_blocker_path: NodePath

var _room_id := ""
var _current_room_id := ""
var _drone_deployed := false
var _active := false
var _water_blocked := false
var _submerged := false
var _water_blocker: Node = null
var _water_block_callable := Callable()
var _world_runtime: Node = null
var _probes: Array[Vector2] = []
var _redraw_counter := 0
var _bob_phase := 0.0


func _ready() -> void:
	_probes = DRONE_MOTION.probe_offsets(body_radius)
	_water_block_callable = Callable(self, "_blocks_water_at")
	set_water_blocker(_resolve_blocker())
	_world_runtime = _resolve_world_runtime()
	set_deployed(false)


func _physics_process(delta: float) -> void:
	if not _drone_deployed:
		return
	_refresh_rooms()
	# 停放时完全不参与物理：不积分、也不让 move_and_slide 做重叠回弹，否则停在墙边的
	# 无人机每帧被推开一点点，存档里的"原位"就对不上了。
	if not _active:
		_update_visibility()
		return
	# 只有**机体中心**在水里才解除阻挡。探针参与“会不会进水”的判定，不能同时用来
	# 判断“已经在水里”：机体一格外的探针先碰到水面时，若把它当成已淹没，阻挡就被
	# 关掉，无人机会直接穿过水帘。
	_submerged = _is_water_point(global_position)
	var next_velocity: Vector2 = DRONE_MOTION.step(
		velocity, _read_direction(), delta, max_speed, acceleration, friction
	)
	var motion := next_velocity * delta
	var allowed: Vector2 = DRONE_MOTION.resolve_water(
		motion, _water_block_callable, _probes, global_position
	)
	_water_blocked = not allowed.is_equal_approx(motion)
	if allowed.x != motion.x:
		next_velocity.x = 0.0
	if allowed.y != motion.y:
		next_velocity.y = 0.0
	velocity = next_velocity
	move_and_slide()
	_update_visibility()
	_update_bob(delta)


func _process(_delta: float) -> void:
	if not visible:
		return
	_redraw_counter += 1
	if _redraw_counter < REDRAW_INTERVAL:
		return
	_redraw_counter = 0
	queue_redraw()


## 6×5 像素机体：浅灰蓝主体、两侧旋翼、底部暖橙指示灯（约 400 ms 翻转一次）。
## 呼吸动画通过 draw 的 y 偏移实现，不移动节点本身（碰撞体保持静止）。
func _draw() -> void:
	var lift := roundf(-hover_bob * (0.5 + 0.5 * sin(_bob_phase)))
	draw_rect(Rect2(-3.0, -2.0 + lift, 6.0, 4.0), BODY_COLOR)
	draw_rect(Rect2(-5.0, -2.0 + lift, 2.0, 1.0), ROTOR_COLOR)
	draw_rect(Rect2(3.0, -2.0 + lift, 2.0, 1.0), ROTOR_COLOR)
	draw_rect(Rect2(0.0, 2.0 + lift, 1.0, 1.0), LIGHT_ON_COLOR if _is_light_on() else LIGHT_OFF_COLOR)


## 给 runtime digest 用的状态快照。
func _mcp_state() -> Dictionary:
	return {
		"deployed": _drone_deployed,
		"active": _active,
		"room_id": _room_id,
		"current_room_id": _current_room_id,
		"position": global_position,
		"velocity": velocity,
		"water_blocked": _water_blocked,
		"visible": visible,
	}


func get_room_id() -> String:
	return _room_id


func is_deployed() -> bool:
	return _drone_deployed


func is_driving() -> bool:
	return _active


## 取出/收回：收起时不显示、不模拟、也不吃输入。
func set_deployed(value: bool) -> void:
	_drone_deployed = bool(value)
	if not _drone_deployed:
		_active = false
		velocity = Vector2.ZERO
		visible = false
		set_physics_process(false)
		return
	set_physics_process(true)
	_update_visibility()


## 谁在开它。停放（false）时仍然保留位置与可见性，只是不吃输入、速度自然归零。
func set_active(value: bool) -> void:
	_active = bool(value) and _drone_deployed
	if not _active:
		velocity = Vector2.ZERO
	_update_visibility()


## 直接告诉它自己在哪个房间，让"放出来的当帧"就有正确的可见性，不必等下一次物理帧。
func set_room_hint(room_id: String) -> void:
	_refresh_current_room()
	if room_id.is_empty():
		return
	_room_id = room_id
	_update_visibility()


## 只刷新"当前房间"，供尚未被物理帧跑过的新机体判断可见性。
func _refresh_current_room() -> void:
	if not is_instance_valid(_world_runtime):
		_world_runtime = _resolve_world_runtime()
	if _world_runtime != null and _world_runtime.has_method("get_current_room_id"):
		_current_room_id = String(_world_runtime.call("get_current_room_id"))


func set_water_blocker(blocker: Node) -> void:
	if blocker != null and not blocker.has_method("is_water_at"):
		blocker = null
	_water_blocker = blocker


func get_water_blocked() -> bool:
	return _water_blocked


func _is_light_on() -> bool:
	return int(Time.get_ticks_msec() / BLINK_PERIOD_MS) % 2 == 0


func _update_bob(delta: float) -> void:
	if hover_bob <= 0.0 or hover_period <= 0.0:
		return
	_bob_phase = fmod(_bob_phase + TAU * delta / hover_period, TAU)


func _resolve_blocker() -> Node:
	if water_blocker_path.is_empty():
		return null
	return get_node_or_null(water_blocker_path)


## WorldRoot（WorldSession）持有 WorldRuntime；按导出的路径找，再退回节点名。
func _resolve_world_runtime() -> Node:
	var session := get_parent()
	if session == null:
		return null
	var runtime: Node = null
	var runtime_path: Variant = session.get("world_runtime_path")
	if runtime_path is NodePath and not (runtime_path as NodePath).is_empty():
		runtime = session.get_node_or_null(runtime_path as NodePath)
	if runtime == null:
		runtime = session.get_node_or_null("WorldRuntime")
	return runtime


## 每帧刷新"我在哪个房间"和"当前房间"。取不到房间时保留上一帧的值。
func _refresh_rooms() -> void:
	if not is_instance_valid(_world_runtime):
		_world_runtime = _resolve_world_runtime()
		if _world_runtime == null:
			return
	if _world_runtime.has_method("get_current_room_id"):
		_current_room_id = String(_world_runtime.call("get_current_room_id"))
	if _world_runtime.has_method("get_room_id_at"):
		var resolved := String(_world_runtime.call("get_room_id_at", global_position))
		if not resolved.is_empty():
			_room_id = resolved


## 只有被操控、而且它自己的房间就是当前房间时才吃输入。
func _can_read_input() -> bool:
	return _active and _drone_deployed and not _room_id.is_empty() and _room_id == _current_room_id


## 和玩家同一套方向键：释放无人机后方向输入自动转交给它，玩家那边被 control_locked 挡住。
func _read_direction() -> Vector2:
	if not _can_read_input():
		return Vector2.ZERO
	return Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")


func _update_visibility() -> void:
	visible = _drone_deployed and not _room_id.is_empty() and _room_id == _current_room_id


## 水体阻挡的查询回调：落点在水里就算挡。
##
## 已经被水淹没时不再阻挡，否则每帧四个探针都命中，飞机会永久卡在水里。
func _blocks_water_at(point: Vector2) -> bool:
	if _submerged:
		return false
	return _is_water_point(point)


func _is_water_point(point: Vector2) -> bool:
	if not is_instance_valid(_water_blocker):
		return false
	return bool(_water_blocker.call("is_water_at", point))
