extends Node2D
## A readable note. Touch it, then press up to open the reading popup.
##
## The popup lives in the HUD (`game/ui/note_popup.gd`), outside the gameplay
## SubViewport, so the world camera cannot scale or clip it. Every frame the note
## converts its own world position into screen space and hands that to the popup,
## which clamps itself inside the window and points its tail back at the note.

const GROUP := &"note_popup"
const HINT_FONT := "res://assets/fonts/JetBrainsMono-Regular.ttf"

@export_multiline var note_text := "按下方向键「上」阅读这条笔记。"
@export var accent := Color(0.55, 0.92, 0.82, 1.0)
@export var paper := Color(0.93, 0.96, 0.92, 1.0)

var _near := false
var _popup: Control
var _hint: Label
var _time := 0.0


func _ready() -> void:
	add_to_group(&"note_entity")
	_build_paper()
	_build_hint()
	var area := get_node_or_null("Sensor") as Area2D
	if area != null:
		area.body_entered.connect(_on_body_entered)
		area.body_exited.connect(_on_body_exited)


func _process(delta: float) -> void:
	_time += delta
	if _hint != null and _hint.visible:
		_hint.position.y = -24.0 + sin(_time * 3.0) * 1.2
	if _popup != null and _popup.visible:
		# Keep the tail glued to the note while the camera moves.
		_popup.call("open", note_text, _screen_point())
	if not _near:
		return
	if Input.is_action_just_pressed(&"ui_up"):
		_toggle()


func is_popup_open() -> bool:
	return _popup != null and _popup.visible


func get_note_text() -> String:
	return note_text


## Screen position of the tip of the note, for the popup tail.
func _screen_point() -> Vector2:
	return get_viewport().get_screen_transform() * (get_global_transform_with_canvas().origin + Vector2(0.0, -8.0))


func _toggle() -> void:
	if is_popup_open():
		_close()
		return
	_popup = _find_popup()
	if _popup == null:
		return
	_popup.call("open", note_text, _screen_point())


func _close() -> void:
	if _popup != null:
		_popup.call("close")


func _find_popup() -> Control:
	for node: Node in get_tree().get_nodes_in_group(GROUP):
		var control := node as Control
		if control != null:
			return control
	return null


func _build_paper() -> void:
	var sheet := Polygon2D.new()
	sheet.name = "Sheet"
	sheet.color = paper
	sheet.polygon = PackedVector2Array([
		Vector2(-4.5, -7.0), Vector2(3.0, -7.0), Vector2(4.5, -5.5),
		Vector2(4.5, 4.5), Vector2(-4.5, 4.5),
	])
	add_child(sheet)
	var fold := Polygon2D.new()
	fold.name = "Fold"
	fold.color = Color(paper.r, paper.g, paper.b, 0.6)
	fold.polygon = PackedVector2Array([
		Vector2(3.0, -7.0), Vector2(4.5, -5.5), Vector2(3.0, -5.5),
	])
	add_child(fold)
	for spec: Array in [
		[Vector2(-3.0, -3.5), Vector2(2.5, -3.5), 1.0, accent],
		[Vector2(-3.0, -1.0), Vector2(1.0, -1.0), 1.0, Color(accent.r, accent.g, accent.b, 0.6)],
		[Vector2(-3.0, 1.5), Vector2(0.0, 1.5), 1.0, Color(accent.r, accent.g, accent.b, 0.35)],
	]:
		var rule := Line2D.new()
		rule.width = float(spec[2])
		rule.default_color = spec[3]
		rule.points = PackedVector2Array([spec[0], spec[1]])
		add_child(rule)


func _build_hint() -> void:
	_hint = Label.new()
	_hint.name = "Hint"
	_hint.text = "↑"
	_hint.visible = false
	_hint.add_theme_font_override("font", load(HINT_FONT) as Font)
	_hint.add_theme_font_size_override("font_size", 10)
	_hint.add_theme_color_override("font_color", accent)
	_hint.position = Vector2(-3.0, -24.0)
	add_child(_hint)


func _on_body_entered(body: Node) -> void:
	if body == null or not body.is_in_group(&"player"):
		return
	_near = true
	if _hint != null:
		_hint.visible = true


func _on_body_exited(body: Node) -> void:
	if body == null or not body.is_in_group(&"player"):
		return
	_near = false
	if _hint != null:
		_hint.visible = false
	_close()
