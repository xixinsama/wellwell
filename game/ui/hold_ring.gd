class_name HoldRing
extends Control

## Radial progress ring for the hold-to-deploy / hold-to-recall gesture.
##
## Lives in the HUD, outside the gameplay SubViewport, so the ring is drawn at
## window resolution instead of being upscaled with the 320x180 frame. The world
## anchor is the controlled actor's transform converted with the SubViewport's
## screen transform — the same conversion `InteractionPrompt` uses.
##
## The ring is visible from the first frame of the hold (track only, no fill) so
## the player sees that something is charging before 1% has elapsed.

## Ring radius and stroke, in HUD pixels.
const RADIUS := 11.0
const WIDTH := 2.5
## Pixels above the actor origin.
const ANCHOR_LIFT := Vector2(0.0, -18.0)
const TRACK_COLOR := Color(0.62, 0.84, 1.0, 0.22)
const FILL_COLOR := Color(0.78, 0.95, 1.0, 0.95)
## Colour used when the long press would do nothing (player in the air, for one).
const MUTED_COLOR := Color(1.0, 0.45, 0.4, 0.9)
const SEGMENTS := 24

var _actor: Node2D
var _progress := 0.0
var _muted := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(RADIUS * 2.0 + 4.0, RADIUS * 2.0 + 4.0)
	visible = false


func show_progress_for(actor: Node2D, progress: float, muted: bool) -> void:
	if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
		hide_ring()
		return
	_actor = actor
	_progress = clampf(progress, 0.0, 1.0)
	_muted = muted
	_follow_actor()
	visible = true
	queue_redraw()


func hide_ring() -> void:
	visible = false
	_actor = null
	_progress = 0.0


func get_progress() -> float:
	return _progress


func is_muted() -> bool:
	return _muted


func _follow_actor() -> void:
	if _actor == null or not is_instance_valid(_actor):
		return
	var anchor: Vector2 = _actor.get_global_transform_with_canvas().origin + ANCHOR_LIFT
	var screen_point: Vector2 = _actor.get_viewport().get_screen_transform() * anchor
	# The ring is a direct child of the HUD CanvasLayer, so its own transform must
	# stay out of this chain: including it made the target depend on the position
	# being computed (the ring drifted a full actor-height below the actor).
	var self_to_screen := get_viewport().get_screen_transform()
	position = (self_to_screen.affine_inverse() * screen_point - size * 0.5).round()


func _draw() -> void:
	var center := size * 0.5
	draw_arc(center, RADIUS, -PI * 0.5, PI * 1.5, SEGMENTS, TRACK_COLOR, WIDTH, true)
	if _progress <= 0.0:
		return
	var color := MUTED_COLOR if _muted else FILL_COLOR
	draw_arc(center, RADIUS, -PI * 0.5, -PI * 0.5 + TAU * _progress, SEGMENTS, color, WIDTH, true)
