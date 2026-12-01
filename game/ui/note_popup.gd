extends Control
## Reading popup for notes, built from the same proven structure as the interaction
## prompt: a PanelContainer with a rounded StyleBoxFlat holding a Label, plus a
## small polygon tail that points at the world object.
##
## It lives in the HUD, outside the gameplay SubViewport, so the world camera never
## scales or clips it. The note hands it a *screen* point; the popup converts that
## into its own space, keeps itself inside the window and flips the tail when there
## is no room above.

const LATIN_FONT := "res://assets/fonts/JetBrainsMono-Regular.ttf"
const CJK_FONT := "res://assets/fonts/SourceHanSerifCN-Regular-1.otf"
const GROUP := &"note_popup"

const MAX_WIDTH := 220.0
const MIN_WIDTH := 84.0
const GAP := 7.0
const SCREEN_MARGIN := 8.0

@onready var _bubble: PanelContainer = %Bubble
@onready var _text: Label = %Text
@onready var _tail: Polygon2D = get_node_or_null("Tail")

var _body := ""


func _ready() -> void:
	add_to_group(GROUP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_apply_font()


## Show [param text] with the tail pointing at [param screen_point].
func open(text: String, screen_point: Vector2) -> void:
	_body = text
	_text.text = text
	_text.add_theme_font_size_override("font_size", 12)
	visible = true
	modulate.a = 1.0
	_layout(screen_point)


func close() -> void:
	visible = false


func is_open() -> bool:
	return visible


func get_text() -> String:
	return _body


func get_panel_rect() -> Rect2:
	if _bubble == null:
		return Rect2()
	return _bubble.get_global_rect()


func _apply_font() -> void:
	# The CJK face carries latin glyphs too, so it renders both without relying on
	# Font.fallbacks (which was silently dropping the Chinese glyphs here).
	var cjk := load(CJK_FONT) as Font
	if cjk == null:
		cjk = load(LATIN_FONT) as Font
	if cjk != null:
		_text.add_theme_font_override("font", cjk)


func _layout(screen_point: Vector2) -> void:
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(MIN_WIDTH, 0.0)
	_text.size = Vector2(MIN_WIDTH, 0.0)
	_bubble.reset_size()
	var natural := _bubble.get_combined_minimum_size()
	var width := clampf(natural.x, MIN_WIDTH, MAX_WIDTH)
	_bubble.size = Vector2(width, natural.y)
	_bubble.reset_size()
	var local := _to_local(screen_point)
	var screen := Rect2(Vector2.ZERO, get_viewport_rect().size).grow(-SCREEN_MARGIN)
	var panel_size := _bubble.get_combined_minimum_size()
	panel_size.x = clampf(panel_size.x, MIN_WIDTH, minf(MAX_WIDTH, screen.size.x))
	_bubble.size = panel_size
	var above := local.y - panel_size.y - GAP - 8.0
	var bubble_position := Vector2(local.x - panel_size.x * 0.5, above)
	if above < screen.position.y:
		bubble_position.y = local.y + GAP + 8.0
	bubble_position.x = clampf(
		bubble_position.x, screen.position.x, screen.end.x - panel_size.x
	)
	bubble_position.y = clampf(
		bubble_position.y, screen.position.y, screen.end.y - panel_size.y
	)
	_bubble.position = bubble_position.round()
	if _tail != null:
		_tail.visible = true
		var bottom := bubble_position.y + panel_size.y
		var tip_x := clampf(
			local.x, bubble_position.x + 7.0, bubble_position.x + panel_size.x - 7.0
		)
		if bubble_position.y > local.y:
			_tail.position = Vector2(tip_x, bubble_position.y)
			_tail.rotation = PI
		else:
			_tail.position = Vector2(tip_x, bottom)
			_tail.rotation = 0.0


func _to_local(screen_point: Vector2) -> Vector2:
	var to_screen := get_viewport().get_screen_transform() * get_global_transform_with_canvas()
	return to_screen.affine_inverse() * screen_point
