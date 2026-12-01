class_name BackdropParallax
extends RefCounted

## Pure parallax math for the room backdrop. Nothing here touches the scene
## tree: every function takes plain values and returns plain values, so the whole
## rule set is provable headless.
##
## A wide room's backdrop is one opaque plate plus two translucent curtains drawn
## over it (still under every tile layer). All three tile the whole room rect and
## each one slides against the world by a different amount, so the curtains drift
## at different speeds in front of the plate and read as depth. A room that fits
## in one chunk keeps the plate only, so its pixels never change.

## Draw order, bottom to top: the opaque plate, then the haze curtains. The
## curtain names are also their scroll identity: `HazeNear` drifts at 0.6 of the
## world speed, `HazeFar` at 0.35.
const LAYER_NAMES: Array[String] = ["BackdropPlate", "BackdropHazeNear", "BackdropHazeFar"]
## Scroll factor per layer, same order as [constant LAYER_NAMES]. 1.0 follows the
## world exactly: the plate never compensates, so it is the opaque base.
const LAYER_FACTORS: Array[float] = [1.0, 0.6, 0.35]
## Depth per layer, same order. All three stay behind the tile layers (0 and up).
const LAYER_Z_INDEX: Array[int] = [-3, -2, -1]
## Alpha per layer, same order: a thin curtain far, a slightly stronger near one.
const LAYER_ALPHAS: Array[float] = [1.0, 0.35, 0.22]
## Multiplier on the exported brightness for the two curtains (near, far). The
## plate is dim and dithered, so a much dimmer curtain quantises towards black and
## reads as a grey filter over the room; these keep the curtains at the plate's
## own level, which leaves the room's brightness and lets the shifted copy, not a
## dark overlay, carry the depth.
const HAZE_BRIGHTNESS_SCALE: Array[float] = [1.0, 1.2]
## Curtain tints (near, far): the far one is colder and a touch dimmer, so the two
## curtains separate into two depths instead of one blurry double.
const HAZE_TINTS: Array[Color] = [Color(0.8, 1.0, 1.0), Color(0.45, 0.68, 0.95)]
## The plate's depth in a one-screen room: the historical value, kept so a
## one-screen backdrop is the same sprite, at the same depth, as before.
const PLATE_LEGACY_Z_INDEX := -1
const NEAR_FACTOR := 1.0
## One game frame. It is both the source plate's size and the size of the
## backdrop of a one-chunk room.
const FRAME_SIZE := Vector2(320.0, 180.0)


## Largest rect that still counts as one screen. A chunk is 320x180 px, but rooms
## snap to the 8 px cell grid, so a one-chunk room is 320x184 or 320x176. The
## ceiling of one chunk (40x23 cells) is therefore the boundary.
static func max_single_screen_size() -> Vector2:
	return Vector2(RoomGrid.get_cells_per_chunk() * RoomGrid.DEFAULT_CELL_SIZE)


static func is_single_screen(room_rect: Rect2) -> bool:
	var limit := max_single_screen_size()
	return room_rect.size.x <= limit.x and room_rect.size.y <= limit.y


## How far one layer must slide, in source pixels, so that it appears to travel
## at [param factor] of the room's speed.
##
## `camera_center - room_center` is how far the camera has moved off the middle of
## the room. A layer that follows the world already covers `factor` of that
## travel, so the layer only has to make up the remaining `1 - factor`.
## The result is snapped to whole pixels: this is pixel art, and sub-pixel
## sampling would shimmer the plate against the tiles.
static func layer_offset(camera_center: Vector2, room_rect: Rect2, factor: float) -> Vector2:
	if is_single_screen(room_rect):
		return Vector2.ZERO
	var travel := camera_center - room_rect.get_center()
	return (travel * (1.0 - factor)).round()


## Alpha of one layer, interpolated over the design factors (1.0 -> 0.6 -> 0.35).
static func layer_alpha(factor: float) -> float:
	var last := LAYER_FACTORS.size() - 1
	var value := clampf(factor, LAYER_FACTORS[last], LAYER_FACTORS[0])
	for index: int in last:
		var near := LAYER_FACTORS[index]
		var far := LAYER_FACTORS[index + 1]
		if value >= far:
			return lerpf(LAYER_ALPHAS[index], LAYER_ALPHAS[index + 1], (near - value) / (near - far))
	return LAYER_ALPHAS[last]


## Sprite rect of one layer, in room-local pixels. A one-screen room keeps the
## source plate's size, so its backdrop is the same sprite it always was; a wider
## room is covered to its full rect.
static func plate_rect(room_rect: Rect2) -> Rect2:
	if is_single_screen(room_rect):
		return Rect2(Vector2.ZERO, FRAME_SIZE)
	return Rect2(Vector2.ZERO, room_rect.size)
