extends Node
## Stages the menus for look-dev screenshots, with no server: the sign-in screen, home (a made-up
## signed-in player; requests just fail), every settings tab, the other dialogs, the menu pages,
## the loading screen and the bare menu backdrop.
## RTR_SHOTS is the folder, RTR_TAG a prefix for the file names, RTR_THEME a table theme,
## RTR_QUALITY low | medium | high, RTR_CALM=1 Reduce motion, RTR_ONLY a comma list of shot groups
## (auth, home, settings, dialogs, pages, backdrop).
##   RTR_API_URL=http://127.0.0.1:9 RTR_AUTOTEST=res://tools/ui_look_test.gd RTR_SHOTS=/tmp/shots RTR_TAG=after \
##   xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30

var _shots := ""
var _tag := ""
var _only := ""


func _ready() -> void:
	_shots = OS.get_environment("RTR_SHOTS")
	_tag = OS.get_environment("RTR_TAG")
	_only = OS.get_environment("RTR_ONLY")
	DirAccess.make_dir_recursive_absolute(_shots)
	_pref("reduceMotion", OS.get_environment("RTR_CALM") == "1")
	_pref("tableTheme", OS.get_environment("RTR_THEME") if OS.get_environment("RTR_THEME") else "navy")
	_pref("quality", OS.get_environment("RTR_QUALITY") if OS.get_environment("RTR_QUALITY") else "high")
	_pref("uiSounds", false)
	_pref("muted", true)
	await _frames(20)

	if _want("auth"):
		Auth.me = {}
		Auth._set_status(Auth.Status.SIGNED_OUT)
		await _frames(45)
		await _shot("01-auth")

	Auth.me = {"id": "me", "name": "Dillon", "avatar": 3, "cardPoints": 1240, "gamesPlayed": 18, "wins": 7, "email": "player@example.com"}
	Auth._set_status(Auth.Status.SIGNED_IN)
	await _frames(60)
	if _want("home"):
		await _shot("02-home")
		# controller focus: the outline has to show on the first button
		var first := _first_button(get_parent())
		if first:
			first.grab_focus()
			await _frames(10)
			await _shot("03-home-focus")
			first.release_focus()

	if _want("settings"):
		Nav.open("settings")
		await _frames(30)
		await _shot("04-settings-audio")
		var m: Node = _top()
		for tab in ["look", "graphics", "gameplay", "system"]:
			m.show_tab(tab)
			await _frames(20)
			await _shot("0%d-settings-%s" % [["look", "graphics", "gameplay", "system"].find(tab) + 5, tab])
		m.close()
		await _frames(10)

	if _want("dialogs"):
		var n := 9
		for name in ["help", "profile", "hall"]:
			Nav.open(name)
			await _frames(45)
			await _shot("%02d-%s" % [n, name])
			n += 1
			if _top():
				_top().close()
			await _frames(10)
		# a plain dialog with one of everything
		var modal := Modal.new("Leave the table?", "Are you sure")
		var l := UI.label("Your seat goes to a bot and your points stay on the board.", 15, 600, UI.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		modal.body.add_child(l)
		modal.body.add_child(UI.setting_row("Remember this", "Don't ask again on this computer", UI.check(true)))
		modal.body.add_child(UI.field("Say goodbye", UI.text_input("Type a message")))
		modal.body.add_child(UI.setting_row("Volume", "", UI.slider(0.6)))
		var row := UI.hbox(10, [UI.button("Stay", "card"), UI.button("Leave", "primary"), UI.button("Dark", "dark"), UI.button("Gold", "mustard"), UI.button("Ok", "ok")])
		var off := UI.button("Off", "card")
		off.disabled = true
		row.add_child(off)
		modal.body.add_child(row)
		Nav.show_modal(modal)
		await _frames(30)
		await _shot("12-modal")
		UI.toast(get_parent(), "Copied the room code.")
		await _frames(30)
		await _shot("13-toast")
		modal.close()
		await _frames(10)

	if _want("pages"):
		var n := 14
		for page in ["packs", "rooms", "soundpacks", "editor"]:
			Nav.go(page)
			await _frames(60)
			await _shot("%02d-%s" % [n, page])
			n += 1
		Nav.home()
		await _frames(20)

	if _want("backdrop"):
		# the loading screen, then nothing but the backdrop
		var main := get_parent()
		for c in main.get_children():
			if c is Control and c != self and c.get_child_count() and c.get_child(0) == Nav.screen:
				c.visible = false
		var ls := LoadingScreen.new()
		ls.set_anchors_preset(Control.PRESET_FULL_RECT)
		main.add_child(ls)
		await _frames(20)
		await _shot("18-loading")
		ls.queue_free()
		await _frames(5)
		await _shot("19-backdrop")
		if OS.get_environment("RTR_CALM") != "1":
			await _frames(200)
			await _shot("20-backdrop-later")

	print("UILOOK done")
	get_tree().quit()


func _want(group: String) -> bool:
	return _only == "" or group in _only.split(",")


## Sets a pref for this run only (in memory: the saved settings are left alone).
func _pref(key: String, value: Variant) -> void:
	Prefs._cfg.set_value("prefs", key, value)
	Prefs.changed.emit(key)


func _top() -> Node:
	var ms: Array = Nav.modals()
	return ms[ms.size() - 1] if ms.size() else null


func _first_button(root: Node) -> Button:
	for b in root.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree() and (b as Button).text != "" and (b as Button).focus_mode == Control.FOCUS_ALL:
			return b
	return null


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "%s%s.png" % [(_tag + "-") if _tag else "", name]
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file))
	print("UILOOK shot ", file)
