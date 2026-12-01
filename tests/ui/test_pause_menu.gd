extends Node

## Pause menu: Esc opens it during play, Esc resumes, and it never stacks on top
## of a screen that already owns the pause.

const PAUSE_SCENE := preload("res://scenes/ui/pause_menu.tscn")
const MAIN_SCENE_PATH := "res://scenes/app/main.tscn"
const REQUIRED_NODES: Array[String] = [
	"Dim", "Panel", "Title", "ResumeButton", "SettingsButton", "MainMenuButton", "QuitButton"
]
const REQUIRED_KEYS: Array[String] = [
	"PAUSE_TITLE",
	"PAUSE_HINT",
	"PAUSE_RESUME",
	"PAUSE_SETTINGS",
	"PAUSE_MAIN_MENU",
	"PAUSE_QUIT",
]


func run() -> Array[String]:
	var failures: Array[String] = []
	_assert_contract(failures)
	_assert_toggle(failures)
	_assert_layering(failures)
	_assert_return_to_menu(failures)
	_assert_app_wiring(failures)
	get_tree().paused = false
	return failures


func _assert_contract(failures: Array[String]) -> void:
	var menu := PAUSE_SCENE.instantiate() as PauseMenu
	add_child(menu)
	for node_name: String in REQUIRED_NODES:
		if menu.find_child(node_name, true, false) == null:
			failures.append("pause menu is missing node %s" % node_name)
	if menu.visible:
		failures.append("pause menu starts visible")
	if menu.process_mode != Node.PROCESS_MODE_ALWAYS:
		failures.append("pause menu must keep processing while the tree is paused")
	for key: String in REQUIRED_KEYS:
		if String(tr(key)) == key:
			failures.append("pause menu translation key is missing: %s" % key)
	menu.free()


func _assert_toggle(failures: Array[String]) -> void:
	var host := Control.new()
	host.name = "Hud"
	add_child(host)
	var menu := PAUSE_SCENE.instantiate() as PauseMenu
	host.add_child(menu)
	get_tree().paused = false

	menu.call("_input", _cancel_event())
	if not menu.visible:
		failures.append("ui_cancel did not open the pause menu")
	if not get_tree().paused:
		failures.append("pause menu did not freeze the game")
	var resume := menu.find_child("ResumeButton", true, false) as Button
	if resume != null and not resume.has_focus():
		failures.append("pause menu did not focus Resume")

	menu.call("_input", _cancel_event())
	if menu.visible:
		failures.append("ui_cancel did not close the pause menu")
	if get_tree().paused:
		failures.append("closing the pause menu did not resume the game")

	# A menu opened over an already-paused tree must not resume it on close.
	menu.call("open")
	menu.call("open")
	if not menu.visible:
		failures.append("opening the pause menu directly did nothing")
	menu.call("close")
	if get_tree().paused:
		failures.append("pause menu resumed a game it did not pause")

	host.free()
	get_tree().paused = false


func _assert_layering(failures: Array[String]) -> void:
	var host := Control.new()
	host.name = "Hud"
	add_child(host)
	var title := Control.new()
	title.name = "MainMenu"
	host.add_child(title)
	var menu := PAUSE_SCENE.instantiate() as PauseMenu
	host.add_child(menu)
	get_tree().paused = false

	if bool(menu.call("can_open")):
		failures.append("pause menu claims the pause while the title menu is up")
	menu.call("_input", _cancel_event())
	if menu.visible:
		failures.append("pause menu opened over the title menu")

	title.hide()
	get_tree().paused = true
	if bool(menu.call("can_open")):
		failures.append("pause menu claims the pause while the tree is already paused")
	menu.call("_input", _cancel_event())
	if menu.visible:
		failures.append("pause menu stacked on a pause owned by another screen")

	get_tree().paused = false
	host.free()


func _assert_return_to_menu(failures: Array[String]) -> void:
	var host := Control.new()
	host.name = "Hud"
	add_child(host)
	var menu := PAUSE_SCENE.instantiate() as PauseMenu
	host.add_child(menu)
	get_tree().paused = false
	menu.call("open")
	var requested := [0]
	menu.return_to_menu_requested.connect(func() -> void: requested[0] += 1)
	var candidate := menu.find_child("MainMenuButton", true, false) as Button
	if candidate == null:
		failures.append("pause menu has no return-to-title button")
	else:
		candidate.pressed.emit()
	if requested[0] != 1:
		failures.append("return to title did not request a scene change")
	if menu.visible:
		failures.append("return to title left the pause menu visible")
	if get_tree().paused:
		failures.append("return to title left the game paused")
	host.free()


func _assert_app_wiring(failures: Array[String]) -> void:
	var packed := load(MAIN_SCENE_PATH) as PackedScene
	if packed == null:
		failures.append("main scene could not be loaded")
		return
	var main := packed.instantiate()
	var menu := main.find_child("PauseMenu", true, false) as PauseMenu
	var gameplay_viewport := main.find_child("SubViewport", true, false) as SubViewport
	if menu == null:
		failures.append("main scene has no pause menu")
	elif gameplay_viewport != null and gameplay_viewport.is_ancestor_of(menu):
		failures.append("pause menu must live outside the gameplay SubViewport")
	if not main.has_method("_on_return_to_menu_requested"):
		failures.append("app shell does not handle returning to the title menu")
	main.free()


func _cancel_event() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	return event
