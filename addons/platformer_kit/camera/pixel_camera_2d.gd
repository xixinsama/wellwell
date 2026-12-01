class_name PixelCamera2D
extends Camera2D

enum CameraMode { FREE, ROOM_LOCKED }

## One chunk of authored world. Rooms are rectangles of these.
const CHUNK_SIZE_PIXELS := Vector2(320.0, 180.0)

@export var target_path: NodePath
@export var camera_mode: CameraMode = CameraMode.FREE
## The frame the camera composes in world pixels at zoom 1: the safe design frame,
## never the gameplay SubViewport's size.
##
## The project renders into a 322x182 SubViewport with 320x180 as the visible
## frame, so there is one hidden bleed pixel on every side against edge sampling.
## That border is not part of the composition: counting it here would give a
## one-chunk room 2 px of slack, and the camera would drift one or two pixels
## while the player walks - the very jitter the border was added to prevent.
@export var frame_size := CHUNK_SIZE_PIXELS
## Glide to a new room instead of cutting to it.
##
## The glide is Godot's built-in position smoothing, and it is exactly what makes a
## room switch look half-built: the camera spends ~0.3 s travelling while every
## overlay (light shade, glow, gas, fog) has already rebound to the *new* room rect,
## so the part of the screen still showing the old room is lit and fogged by the
## wrong room. Rooms in this game are one screen, so the default is a hard cut.
@export var smooth_room_transition := false

var target: Node2D
var smoothed_position := Vector2.ZERO
var shake_frames_remaining := 0
var shake_amplitude := 0.0
var shake_sign := 1
## The room's content rect: the 8 px cell-snapped rectangle every other room
## system binds to (a one-chunk room is 320x184 or 320x176, not 320x180).
var room_bounds := Rect2()
## How many chunk pages the room spans, derived from [member room_bounds].
var room_page_count := Vector2i.ONE
## True while the room is a single chunk, i.e. the camera cannot move at all.
var room_lock_is_fixed := false
var _target_is_explicitly_bound := false


func _ready() -> void:
	if not _target_is_explicitly_bound and target_path != NodePath():
		target = get_node_or_null(target_path) as Node2D
	if target != null:
		smoothed_position = target.global_position
		global_position = smoothed_position.round()
	position_smoothing_enabled = smooth_room_transition
	make_current()


## Switches between gliding into a room and cutting to it. Cutting also drops the
## engine's own smoothing, so the next `set_room_bounds` lands on the final camera
## position within the same frame instead of easing towards it.
func set_smooth_room_transition(value: bool) -> void:
	smooth_room_transition = bool(value)
	position_smoothing_enabled = smooth_room_transition
	if not smooth_room_transition:
		reset_smoothing()


func is_smooth_room_transition() -> bool:
	return smooth_room_transition


## Jumps the camera onto the room it is bound to, right now. Used by the room
## session for an instant switch: every overlay is already on the new room, so the
## camera has to be there too before the frame is presented.
func snap_to_room() -> void:
	if not room_bounds.has_area() or target == null:
		return
	var target_position := get_room_camera_target(target.global_position)
	smoothed_position = target_position
	global_position = target_position.round()
	reset_smoothing()


func bind_target(new_target: Node2D) -> void:
	_target_is_explicitly_bound = true
	target = new_target
	if target != null:
		smoothed_position = target.global_position
		global_position = smoothed_position.round()


func set_camera_mode(mode: CameraMode) -> void:
	camera_mode = mode


## Binds the room the camera composes. [param bounds] is the room's content rect,
## i.e. [method WorldData.get_room_pixel_rect], so one chunk of this game's world is
## 320x184 on an even chunk row and 320x176 on an odd one - never exactly 320x180.
## The page count is therefore derived by snapping that rect to the chunk grid
## instead of comparing its size against a screen.
func set_room_bounds(bounds: Rect2) -> void:
	room_bounds = bounds
	room_page_count = _derive_page_count(bounds)
	room_lock_is_fixed = room_page_count == Vector2i.ONE
	if camera_mode == CameraMode.ROOM_LOCKED:
		var clamped_target := get_room_camera_target(smoothed_position)
		smoothed_position = clamped_target
		global_position = clamped_target.round()


func clear_room_bounds() -> void:
	room_bounds = Rect2()
	room_page_count = Vector2i.ONE
	room_lock_is_fixed = false


## The world area the camera composes: the safe frame, scaled by the camera zoom.
func get_composition_size() -> Vector2:
	var safe_zoom := zoom
	if safe_zoom.x <= 0.0 or safe_zoom.y <= 0.0:
		safe_zoom = Vector2.ONE
	return frame_size / safe_zoom


## Where the camera centre may be for a follow position.
##
## The camera is always centred on the room's content, and it may only travel along
## an axis that spans more than one chunk: the travel is exactly (pages - 1) chunks,
## so a two-chunk room pans 320 px and a one-chunk room does not pan at all. A
## one-chunk room is 4 px taller (even rows) or shorter (odd rows) than the frame
## because of the 8 px cell snap; that difference is cropped symmetrically instead
## of being spent on camera drift.
##
## [param frame_override] is a composition size in world units, for callers that
## preview a different frame; leave it empty to use [member frame_size].
func get_room_camera_target(follow_position: Vector2, frame_override := Vector2.ZERO) -> Vector2:
	var frame := frame_override if not frame_override.is_zero_approx() else get_composition_size()
	var center := room_bounds.get_center()
	var slack := Vector2(
		_page_slack(room_page_count.x, CHUNK_SIZE_PIXELS.x, frame.x),
		_page_slack(room_page_count.y, CHUNK_SIZE_PIXELS.y, frame.y)
	)
	return Vector2(
		clampf(follow_position.x, center.x - slack.x, center.x + slack.x),
		clampf(follow_position.y, center.y - slack.y, center.y + slack.y)
	)


func _physics_process(delta: float) -> void:
	if not _target_is_explicitly_bound and target == null and target_path != NodePath():
		target = get_node_or_null(target_path) as Node2D
	if target == null:
		return
	var desired_position := target.global_position
	if camera_mode == CameraMode.ROOM_LOCKED and room_bounds.has_area():
		desired_position = get_room_camera_target(desired_position)
	if smooth_room_transition:
		var weight := 1.0 - exp(-position_smoothing_speed * delta)
		smoothed_position = smoothed_position.lerp(desired_position, weight)
	else:
		# A hard cut: no easing, the camera is where the room says it is.
		smoothed_position = desired_position
	global_position = (smoothed_position + _consume_shake_offset()).round()


func add_shake(frames: int, amplitude: float) -> void:
	shake_frames_remaining = maxi(frames, 0)
	shake_amplitude = maxf(amplitude, 0.0)
	shake_sign = 1


## Half the travel the camera gets on one axis: (pages - 1) chunks, never a
## viewport's bleed border. One page means no travel at all.
static func _page_slack(pages: int, chunk_extent: float, frame_extent: float) -> float:
	if pages <= 1:
		return 0.0
	return maxf(float(pages) * chunk_extent - frame_extent, 0.0) * 0.5


static func _derive_page_count(bounds: Rect2) -> Vector2i:
	if not bounds.has_area():
		return Vector2i.ONE
	return Vector2i(
		maxi(roundi(bounds.size.x / CHUNK_SIZE_PIXELS.x), 1),
		maxi(roundi(bounds.size.y / CHUNK_SIZE_PIXELS.y), 1)
	)


func _consume_shake_offset() -> Vector2:
	if shake_frames_remaining <= 0 or shake_amplitude <= 0.0:
		return Vector2.ZERO
	shake_frames_remaining -= 1
	shake_sign *= -1
	return Vector2(roundf(shake_amplitude) * float(shake_sign), 0.0)
