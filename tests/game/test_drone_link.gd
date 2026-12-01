extends Node

## DroneLink 的控制状态机：短按切换、长按释放/收回、以及"无人机不在本房间时不能
## 短按接管"这条门禁。

const LINK: Script = preload("res://game/drone/drone_link.gd")


func run() -> Array[String]:
	var failures: Array[String] = []
	_assert_initial_state(failures)
	_assert_deploy_and_switch(failures)
	_assert_recall(failures)
	_assert_deploy_gate(failures)
	_assert_hold_duration(failures)
	return failures


func _assert_initial_state(failures: Array[String]) -> void:
	var link: RefCounted = LINK.new()
	if bool(link.is_drone_view()):
		failures.append("link starts in drone view")
	if bool(link.get("drone_deployed")):
		failures.append("link starts with the drone deployed")
	if bool(link.call("resolve_short", true)):
		failures.append("a short press switched control with the drone stowed")


func _assert_deploy_and_switch(failures: Array[String]) -> void:
	var link: RefCounted = LINK.new()
	var deployed := int(link.call("resolve_long", true))
	if deployed != LINK.LongAction.DEPLOY:
		failures.append("long press on the ground did not deploy (got %d)" % deployed)
	if not bool(link.is_drone_view()):
		failures.append("deploying did not hand control to the drone")
	if not bool(link.get("drone_deployed")):
		failures.append("deploying did not mark the drone as deployed")

	if not bool(link.call("resolve_short", true)):
		failures.append("short press in drone view did not switch back")
	if bool(link.is_drone_view()):
		failures.append("short press left the camera on the drone")
	if not bool(link.get("drone_deployed")):
		failures.append("short press stowed the drone (it must stay where it was left)")

	if not bool(link.call("resolve_short", true)):
		failures.append("short press did not switch back into a deployed drone")


func _assert_recall(failures: Array[String]) -> void:
	var link: RefCounted = LINK.new()
	link.call("resolve_long", true)
	var recalled := int(link.call("resolve_long", true))
	if recalled != LINK.LongAction.RECALL:
		failures.append("long press in drone view did not recall (got %d)" % recalled)
	if bool(link.get("drone_deployed")):
		failures.append("recall did not stow the drone")
	if bool(link.is_drone_view()):
		failures.append("recall did not return control to the player")

	# Long press on the player while the drone is out also recalls it.
	var other: RefCounted = LINK.new()
	other.call("resolve_long", true)
	other.call("resolve_short", true)
	if bool(other.is_drone_view()):
		failures.append("failed to switch back for the recall case")
	var action := int(other.call("resolve_long", true))
	if action != LINK.LongAction.RECALL:
		failures.append("long press with a deployed drone did not recall (got %d)" % action)
	if bool(other.get("drone_deployed")):
		failures.append("recalling from the player view left the drone deployed")
	if bool(other.is_drone_view()):
		failures.append("recalling from the player view moved the camera to the drone")


func _assert_deploy_gate(failures: Array[String]) -> void:
	var link: RefCounted = LINK.new()
	var action := int(link.call("resolve_long", false))
	if action != LINK.LongAction.NONE:
		failures.append("deployed the drone without meeting the ground gate (got %d)" % action)
	if bool(link.get("drone_deployed")):
		failures.append("the drone was marked deployed despite the failed gate")
	if bool(link.is_drone_view()):
		failures.append("control moved to a drone that was never deployed")

	# Parked in another room: the short press must not hand over control.
	link.set("drone_deployed", true)
	if bool(link.call("resolve_short", false)):
		failures.append("short press took control of a drone parked in another room")


func _assert_hold_duration(failures: Array[String]) -> void:
	if not is_equal_approx(float(LINK.HOLD_SECONDS), 0.55):
		failures.append("hold duration drifted from 0.55s: %s" % LINK.HOLD_SECONDS)
