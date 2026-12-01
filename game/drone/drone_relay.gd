class_name DroneRelay
extends Node

## Owns the player ⇄ drone handover for the whole session.
##
## It reads `interact` once, decides short press (switch / world interaction) from
## long press (deploy / recall), drives the camera target, the room tracking node
## and the save state, and feeds the hold ring in the HUD.
##
## Why one reader: the player's own `PlayerInteractionController` also listens for
## `interact`. The relay turns that off (`route_input = false`) so a press can
## never be consumed twice, and forwards the short press to it instead.
##
## The drone is one node for the whole session — releasing and recalling only flip
## its deployed/active flags. Nothing is instantiated or freed, because destroying
## the player would drop the camera, HUD and save bindings; the observable
## behaviour (player parked in the old room, drone parked where it was left, both
## restored on load) is identical.

signal view_changed(drone_view: bool)

## Entity-state key for the parked drone. Stable across rooms on purpose: the
## drone's own room lives inside the value, so moving it never leaves a stale key
## behind.
const DRONE_STATE_KEY := "drone"
const ACTION := &"interact"
const HOLD_SECONDS := DroneLink.HOLD_SECONDS
## Release point: four tiles above the player, the drone pops out upwards.
const DEPLOY_LIFT := 32.0
## If that point is inside terrain, try eight pixels higher, three times.
const DEPLOY_STEP := 8.0
const DEPLOY_TRIES := 3
const TERRAIN_MASK := 25

@export var player_path := NodePath("../Player")
@export var drone_path := NodePath("../Drone")
@export var camera_path := NodePath("../PixelCamera2D")
@export var runtime_path := NodePath("../WorldRuntime")
@export var ring_path := NodePath("../../../../HUD/HoldRing")

var link: DroneLink = DroneLink.new()

var _player: Node2D
var _drone: Node2D
var _camera: Node
var _runtime: Node
var _ring: Node
var _interaction: Node
var _holding := false
var _held := 0.0
var _fired := false
## False until the session's save has been read once. Nothing may be written
## before that: the save manager commits the snapshot as soon as a slot is
## activated, which happens *before* `world_ready`, and writing then would
## overwrite the parked drone with "stowed" and lose it.
var _restored := false


func _ready() -> void:
	_player = get_node_or_null(player_path) as Node2D
	_drone = get_node_or_null(drone_path) as Node2D
	_camera = get_node_or_null(camera_path)
	_runtime = get_node_or_null(runtime_path)
	_ring = _resolve_ring()
	if _player != null:
		_interaction = _player.get_node_or_null("InteractionController")
		if _interaction != null and "route_input" in _interaction:
			_interaction.set("route_input", false)
	if _runtime != null and _runtime.has_signal("current_room_changed"):
		_runtime.connect("current_room_changed", _on_room_changed)
	var session := get_parent()
	if session != null and session.has_signal("world_ready"):
		session.connect("world_ready", _restore_from_save)
	var manager := _save_manager()
	if manager != null and manager.has_signal("snapshot_committing"):
		# The save file is written from the snapshot, so capture the live drone
		# pose right before every commit; otherwise a save taken while flying
		# stores the position from the last switch.
		manager.connect("snapshot_committing", _on_snapshot_committing)
	_restore_from_save()


func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _drone == null:
		return
	# Self-healing restore: `world_ready` can fire before this node is wired in
	# some entry paths, so keep trying until the session has a room.
	if not _restored:
		_restore_from_save()
		if not _restored:
			return
	if get_tree().paused:
		_cancel_hold()
		return
	var pressed := Input.is_action_pressed(ACTION)
	if pressed and not _holding:
		_holding = true
		_held = 0.0
		_fired = false
	if pressed and _holding:
		_held += delta
		if not _fired and _held >= HOLD_SECONDS:
			_fired = true
			_apply_long_press()
		_update_ring()
	elif not pressed and _holding:
		var completed := _fired
		_cancel_hold()
		if not completed:
			_apply_short_press()


## HUD ring state, for runtime digests and tests.
func get_ring_state() -> Dictionary:
	var ring_visible := false
	if _ring != null and is_instance_valid(_ring):
		ring_visible = bool(_ring.get("visible"))
	return {
		"holding": _holding,
		"held": _held,
		"fired": _fired,
		"visible": ring_visible,
		"progress": clampf(_held / HOLD_SECONDS, 0.0, 1.0),
	}


func _mcp_state() -> Dictionary:
	var camera_target := ""
	if _camera != null:
		var target: Variant = _camera.get("target")
		if target is Node:
			camera_target = String((target as Node).name)
	return {
		"view": "drone" if bool(link.is_drone_view()) else "player",
		"drone_deployed": link.drone_deployed,
		"drone_active": bool(_drone.call("is_driving")) if _drone != null else false,
		"drone_visible": _drone.visible if _drone != null else false,
		"drone_position": _drone.global_position if _drone != null else Vector2.ZERO,
		"player_locked": bool(_player.get("control_locked")) if _player != null else false,
		"camera_target": camera_target,
		"ring": get_ring_state(),
	}


# --------------------------------------------------------------------- presses

func _cancel_hold() -> void:
	_holding = false
	_fired = false
	_held = 0.0
	if _ring != null and _ring.has_method("hide_ring"):
		_ring.call("hide_ring")


func _apply_long_press() -> void:
	var action := int(link.resolve_long(_can_deploy()))
	match action:
		DroneLink.LongAction.DEPLOY:
			if not _place_drone():
				# No clear space above the player: put the drone back in the bag.
				link.stow()
				_drone.call("set_deployed", false)
				_mark_stowed()
				_apply_view()
				return
			_apply_view()
		DroneLink.LongAction.RECALL:
			_drone.call("set_deployed", false)
			_mark_stowed()
			_apply_view()
		_:
			_update_ring()


func _apply_short_press() -> void:
	if bool(link.is_drone_view()):
		link.resolve_short(true)
		_apply_view()
		return
	# Player view: a door, a note or a pickup still owns the press. Only in open
	# space does the press mean "hop into the drone".
	if _interaction != null and is_instance_valid(_interaction) and bool(_interaction.call("has_candidate")):
		_interaction.call("try_interact")
		return
	if bool(link.resolve_short(_drone_is_here())):
		_apply_view()

func _can_deploy() -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	if _player.has_method("is_on_floor") and not bool(_player.call("is_on_floor")):
		return false
	return true


## Is the drone out in the room the player is standing in? Derived from the live
## position, never from a cached room id: the actor only refreshes its own room
## on a physics tick, and a short press can land before that.
func _drone_is_here() -> bool:
	if _drone == null or not bool(link.drone_deployed):
		return false
	if _runtime == null or not _runtime.has_method("get_room_id_at"):
		return false
	var room := String(_runtime.call("get_room_id_at", _drone.global_position))
	if room.is_empty():
		return false
	return room == String(_runtime.call("get_current_room_id"))


# ----------------------------------------------------------------- making space

## Puts the drone four tiles above the player. Returns false when all three
## candidates are inside terrain.
func _place_drone() -> bool:
	if _drone == null:
		return false
	var spot: Vector2 = _player.global_position + Vector2(0.0, -DEPLOY_LIFT)
	for _attempt in DEPLOY_TRIES:
		if not _point_blocked(spot):
			_drone.global_position = spot
			_drone.set("velocity", Vector2.ZERO)
			_drone.call("set_deployed", true)
			if _runtime != null and _runtime.has_method("get_room_id_at"):
				_drone.call("set_room_hint", String(_runtime.call("get_room_id_at", spot)))
			_persist()
			return true
		spot.y -= DEPLOY_STEP
	return false


func _point_blocked(point: Vector2) -> bool:
	var world := get_viewport().world_2d
	if world == null:
		return false
	var space := world.direct_space_state
	if space == null:
		return false
	var params := PhysicsPointQueryParameters2D.new()
	params.position = point
	params.collision_mask = TERRAIN_MASK
	params.collide_with_bodies = true
	params.collide_with_areas = false
	return not space.intersect_point(params, 1).is_empty()


# --------------------------------------------------------------------- handover

func _apply_view() -> void:
	var drone_view := bool(link.is_drone_view())
	if drone_view:
		if _player.has_method("set_control_locked"):
			_player.call("set_control_locked", true)
		_player.set("velocity", Vector2.ZERO)
		_player.visible = false
		_drone.call("set_deployed", true)
		_drone.call("set_active", true)
	else:
		_drone.call("set_active", false)
		if _player.has_method("set_control_locked"):
			_player.call("set_control_locked", false)
		_player.visible = true
	var actor: Node2D = _drone if drone_view else _player
	if _camera != null and _camera.has_method("bind_target"):
		_camera.call("bind_target", actor)
	if _runtime != null and _runtime.has_method("bind_player"):
		_runtime.call("bind_player", actor)
		_runtime.call("update_player_room")
	if _camera != null and _camera.has_method("snap_to_room"):
		_camera.call("snap_to_room")
	_persist()
	view_changed.emit(drone_view)


# ------------------------------------------------------------------- persistence

## A commit may only ever record a drone that is actually out. Writing "stowed"
## from here would clobber the parked drone on every save taken before the
## session has been restored (the save manager commits as soon as a slot is
## activated, which is before `world_ready`). Recalls write the stowed state
## explicitly through [method _mark_stowed].
func _persist() -> void:
	var manager := _save_manager()
	if manager == null or not _restored or not bool(link.drone_deployed):
		return
	var position: Vector2 = _drone.global_position
	# Ask the world which room that point is in; the actor's cached room can be a
	# tick stale right after a deploy or a teleport, and an empty room id here
	# means the drone silently fails to come back later.
	var room := ""
	if _runtime != null and _runtime.has_method("get_room_id_at"):
		room = String(_runtime.call("get_room_id_at", position))
	if room.is_empty():
		room = String(_drone.call("get_room_id"))
	manager.call("set_entity_state", DRONE_STATE_KEY, {
		"deployed": true,
		"room_id": room,
		"pos_x": position.x,
		"pos_y": position.y,
	})


## Only a recall (or a failed deploy) may put the drone back in the bag.
func _mark_stowed() -> void:
	var manager := _save_manager()
	if manager == null:
		return
	manager.call("set_entity_state", DRONE_STATE_KEY, {"deployed": false})


func _read_state() -> Dictionary:
	var manager := _save_manager()
	if manager == null or not manager.has_method("get_entity_state"):
		return {}
	return manager.call("get_entity_state", DRONE_STATE_KEY)


## Rebuilds the parked drone for the room we are in. Runs once per session start
## (`world_ready`) — a room change must NOT re-read the save, or the drone jumps
## back to whatever position was written last instead of staying where it was
## left. The live node is the truth between session starts.
func _restore_from_save() -> void:
	if _drone == null or _runtime == null:
		return
	# No active snapshot yet means "not loaded", NOT "the drone is stowed": the
	# save manager activates the slot a moment after the world starts, and reading
	# early would lock in an empty state forever.
	var manager := _save_manager()
	if manager == null or manager.get("current_snapshot") == null:
		return
	var current := String(_runtime.call("get_current_room_id"))
	if current.is_empty():
		return
	if bool(link.is_drone_view()) and bool(_drone.call("is_driving")):
		_persist()
		return
	var state := _read_state()
	var deployed := bool(state.get("deployed", false))
	link.drone_deployed = deployed
	_restored = true
	if not deployed:
		_drone.call("set_deployed", false)
		return
	var position := Vector2(float(state.get("pos_x", 0.0)), float(state.get("pos_y", 0.0)))
	_drone.global_position = position
	var room := String(state.get("room_id", ""))
	if room.is_empty() and _runtime.has_method("get_room_id_at"):
		room = String(_runtime.call("get_room_id_at", position))
	_drone.call("set_deployed", true)
	_drone.call("set_active", false)
	_drone.call("set_room_hint", room)


## A room change only means "the parked drone may now be visible"; nothing to read
## from the save.
func _on_room_changed(_room_id: String) -> void:
	_persist()


func _on_snapshot_committing(_snapshot: RefCounted) -> void:
	_persist()


func _save_manager() -> Node:
	return get_node_or_null("/root/SaveManager")


## The HUD lives outside the gameplay SubViewport, so the relative path depends on
## where the relay is mounted; fall back to the scene root's HUD.
func _resolve_ring() -> Node:
	var ring := get_node_or_null(ring_path)
	if ring != null:
		return ring
	var scene := get_tree().current_scene if is_inside_tree() else null
	if scene == null:
		return null
	return scene.get_node_or_null("HUD/HoldRing")


# --------------------------------------------------------------------------- hud

func _update_ring() -> void:
	if _ring == null or not _ring.has_method("show_progress_for"):
		return
	var actor: Node2D = _drone if bool(link.is_drone_view()) else _player
	if actor == null:
		return
	var progress := clampf(_held / HOLD_SECONDS, 0.0, 1.0)
	_ring.call("show_progress_for", actor, progress, not _can_act())


## Whether the long press would do something right now (drives the ring colour).
func _can_act() -> bool:
	if bool(link.is_drone_view()):
		return true
	if bool(link.drone_deployed):
		return true
	return _can_deploy()
