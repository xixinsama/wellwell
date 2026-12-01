class_name PauseMenu
extends Control

## In-game pause menu.
##
## Esc (the built-in `ui_cancel` action) opens it while a world is running and
## closes it again. The menu owns the pause it takes, so closing it restores
## whatever pause state it found. It lives in `main.tscn`'s HUD, outside the
## gameplay SubViewport, so the panel draws at window resolution and stays sharp.
##
## Esc is shared with the screens that already close on it. The pause menu listens
## in `_input`, before any `_unhandled_input`, so it can decline to open while
## another screen owns the pause instead of stacking on top of it.

signal opened
signal closed
signal return_to_menu_requested

const CANCEL_ACTION := &"ui_cancel"

@onready var _resume_button: Button = %ResumeButton
@onready var _settings_button: Button = %SettingsButton
@onready var _main_menu_button: Button = %MainMenuButton
@onready var _quit_button: Button = %QuitButton

var _was_paused := false
var _opened_settings := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_resume_button.pressed.connect(close)
	_settings_button.pressed.connect(_open_settings)
	_main_menu_button.pressed.connect(_return_to_menu)
	_quit_button.pressed.connect(_quit_game)
	var buttons: Array[Button] = [_resume_button, _settings_button, _main_menu_button, _quit_button]
	for button: Button in buttons:
		button.mouse_entered.connect(button.grab_focus)
	_resume_button.focus_neighbor_top = _resume_button.get_path_to(_quit_button)
	_quit_button.focus_neighbor_bottom = _quit_button.get_path_to(_resume_button)
	var settings := _settings()
	if settings != null:
		settings.back_requested.connect(_on_settings_back)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	if not event.is_action_pressed(CANCEL_ACTION):
		return
	if visible:
		get_viewport().set_input_as_handled()
		close()
		return
	if not can_open():
		return
	get_viewport().set_input_as_handled()
	open()


## True when nothing else already owns the screen: another menu, an open map or
## collection screen, or a pause the game itself took.
func can_open() -> bool:
	if not is_inside_tree():
		return false
	if get_tree().paused:
		return false
	var main_menu := _sibling("MainMenu") as Control
	if main_menu != null and main_menu.visible:
		return false
	var settings := _settings()
	if settings != null and settings.visible:
		return false
	var collection := _sibling("CollectionScreen") as CollectionScreen
	if collection != null and collection.is_open():
		return false
	var map_host := _sibling("MapHost") as MapHost
	if map_host != null:
		var screen := map_host.get_screen()
		if screen != null and screen.is_open():
			return false
	return true


## Opens the menu and freezes the world. The pause state is restored on close, so
## a caller that opens it over an already-paused tree does not unpause on exit.
func open() -> void:
	if visible:
		return
	_was_paused = get_tree().paused
	get_tree().paused = true
	show()
	_resume_button.grab_focus()
	opened.emit()


func close() -> void:
	if not visible:
		return
	hide()
	get_tree().paused = _was_paused
	closed.emit()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func is_open() -> bool:
	return visible


func _open_settings() -> void:
	var settings := _settings()
	if settings == null:
		return
	_opened_settings = true
	hide()
	settings.open_menu()


func _on_settings_back() -> void:
	if not _opened_settings:
		return
	_opened_settings = false
	show()
	_resume_button.grab_focus()


func _return_to_menu() -> void:
	_commit_progress()
	close()
	return_to_menu_requested.emit()


func _quit_game() -> void:
	_commit_progress()
	close()
	get_tree().quit()


## Flushes the active slot before leaving the session, so a checkpoint taken while
## the queued save was still pending is not lost on the way out.
func _commit_progress() -> void:
	var manager := get_node_or_null("/root/SaveManager")
	if manager != null and manager.has_method("commit"):
		manager.call("commit")


func _settings() -> SettingsMenu:
	return get_node_or_null("../Settings") as SettingsMenu


func _sibling(node_name: String) -> Node:
	return get_node_or_null(NodePath("../" + node_name))
