class_name DroneLink
extends RefCounted

## Control state machine for the player ⇄ drone pair.
##
## Pure logic: no tree, no input, no nodes. [DroneRelay] owns the timing and the
## node side effects, this class owns which body the player is driving and
## whether the drone exists in the world at all.
##
## Vocabulary:
## `deployed` — the drone is out in the world (visible, or parked in another
## room). `stowed` — default, the drone is not in the world at all.
## `view` — which body the camera and the movement input are attached to.
##
## Short press switches control to the other body when it is available. Long
## press toggles the drone's deployed state: deploy it (and take control) or
## recall it (which always ends with the player in control).

enum View { PLAYER, DRONE }
enum LongAction { NONE, DEPLOY, RECALL }

## Hold time that turns an `interact` press into a long press.
const HOLD_SECONDS := 0.55

var view: int = View.PLAYER
var drone_deployed := false


func is_drone_view() -> bool:
	return view == View.DRONE


## Long press while the player drives: deploy the drone, or recall it when it is
## already out. Long press while the drone drives: always recall.
##
## [param can_deploy] is the world-side gate (the player must be standing on the
## floor); it only matters on the deploy branch.
func resolve_long(can_deploy: bool) -> int:
	if view == View.DRONE:
		drone_deployed = false
		view = View.PLAYER
		return LongAction.RECALL
	if drone_deployed:
		drone_deployed = false
		return LongAction.RECALL
	if not can_deploy:
		return LongAction.NONE
	drone_deployed = true
	view = View.DRONE
	return LongAction.DEPLOY


## Short press: switch to the other body. [param can_switch_to_drone] is false
## while the drone is stowed or parked in a room the player cannot see, so a
## short press never hands control to an off-screen drone.
## Returns true when control actually moved.
func resolve_short(can_switch_to_drone: bool) -> bool:
	if view == View.DRONE:
		view = View.PLAYER
		return true
	if drone_deployed and can_switch_to_drone:
		view = View.DRONE
		return true
	return false


## Drops the drone from the world and hands control back. Used when the session
## restarts under a save that has no deployed drone.
func stow() -> void:
	drone_deployed = false
	view = View.PLAYER


func to_dictionary() -> Dictionary:
	return {
		"view": "drone" if view == View.DRONE else "player",
		"drone_deployed": drone_deployed,
	}
