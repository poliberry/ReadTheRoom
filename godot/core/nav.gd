extends Node
## Which menu page is showing (when not in a room), and the layer modals open on.
## Pages: "" (home), "packs", "editor", "soundpacks", "rooms", "watch". Each reads its arguments from Nav.args; being in a room always wins.

signal changed
## A page put the game table up (the bot arena) or took it down: main.gd swaps the menu backdrop.
signal table_shown(on: bool)

## Script for each page.
const PAGES := {
	"packs": "res://screens/packs.gd",
	"editor": "res://screens/pack_editor.gd",
	"soundpacks": "res://screens/sound_packs.gd",
	"rooms": "res://screens/rooms.gd",
	"watch": "res://screens/watch.gd",
}

## Dialogs that open over any screen, each a Modal subclass.
const OVERLAYS := {
	"settings": "res://screens/overlays/settings.gd",
	"help": "res://screens/overlays/help.gd",
	"profile": "res://screens/overlays/profile.gd",
	"hall": "res://screens/overlays/hall_of_fame.gd",
}

var page := ""
var args := {}
var _history: Array = []
var screen: Control
var _modal_host: Control  ## set by main: modals and pickers open here, above every screen


## Opens a page; args are handed to it.
func go(to: String, with_args := {}) -> void:
	if page != "":
		_history.append([page, args])
	page = to
	args = with_args
	changed.emit()


func back() -> void:
	if _history.is_empty():
		home()
		return
	var prev: Array = _history.pop_back()
	page = prev[0]
	args = prev[1]
	changed.emit()


func home() -> void:
	_history.clear()
	page = ""
	args = {}
	changed.emit()


## Puts a modal above everything; it removes itself when closed.
func show_modal(node: Control) -> void:
	if _modal_host:
		_modal_host.add_child(node)


func modals() -> Array:
	return _modal_host.get_children() if _modal_host else []


func set_modal_host(host: Control) -> void:
	_modal_host = host


func open(name: String) -> void:
	for m in modals():
		if m.get_meta("overlay", "") == name:
			return
	var path: String = OVERLAYS.get(name, "")
	var m: Modal
	if path != "" and ResourceLoader.exists(path):
		m = load(path).new()
	else:
		m = Modal.new("Coming soon")
		m.body.add_child(UI.label("This part of the game is still being built.", 15, 600, UI.MUTED))
	m.set_meta("overlay", name)
	show_modal(m)
