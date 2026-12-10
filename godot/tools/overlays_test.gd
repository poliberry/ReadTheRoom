extends Node
## Opens each dialog (settings tabs, how to play, profile, hall of fame), exercises the photo
## upload and share image, then plays onto the table in non-default looks, saving screenshots.
## Run: RTR_SHOTS_DIR=<dir> tools/run_local.sh res://tools/overlays_test.gd
## Look settings are changed in memory only (not saved), so other runs keep their own.

var shots := OS.get_environment("RTR_SHOTS")
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	if not Auth.signed_in():
		print("OVERLAYS not signed in")
		return _quit(1)
	var only := OS.get_environment("RTR_ONLY")
	if only == "" or only.contains("settings"):
		await _settings()
	if only == "" or only.contains("help"):
		await _help()
	if only == "" or only.contains("profile"):
		await _profile()
	if only == "" or only.contains("hall"):
		await _hall()
	if only == "" or only.contains("table"):
		await _table()
	print("OVERLAYS done, errors=", errors)
	_quit(0 if errors == 0 else 1)


func _settings() -> void:
	Nav.open("settings")
	await _wait(0.8)
	await shot("settings-audio")
	var m: Node = _top()
	for tab in ["look", "graphics", "gameplay", "system"]:
		m.show_tab(tab)
		await _wait(0.5)
		await shot("settings-" + tab)
	m.show_tab("look")
	await _wait(0.3)
	var look: Node = m.find_children("*", "VBoxContainer", true, false).filter(func(n): return n.get_script() and str(n.get_script().resource_path).ends_with("look_tab.gd"))[0]
	look._picking = "cardFont"
	look._rebuild()
	await _wait(0.6)
	_scroll_to_bottom(m)
	await _wait(0.3)
	await shot("settings-look-picker")
	look._picking = ""
	_pref("cardTheme", "neon")
	_pref("tableTheme", "casino")
	_pref("cardStyle", "framed")
	await _wait(0.5)
	await shot("settings-look-neon")
	_pref("cardTheme", "skyline")
	_pref("cardFont", "robotoMono")
	_pref("cardStyle", "centered")
	_pref("uiFont", "fraunces")
	await _wait(0.5)
	await shot("settings-look-skyline-uifont")
	_reset_look()
	m.close()
	await _wait(0.5)


func _help() -> void:
	Nav.open("help")
	await _wait(0.8)
	await shot("help")
	_top().close()
	await _wait(0.4)


func _profile() -> void:
	Nav.open("profile")
	await _wait(1.0)
	await shot("profile")
	var m: Node = _top()
	# a wide test picture: the photo is cropped to its middle square and shrunk to 192px
	var img := Image.create(400, 240, false, Image.FORMAT_RGBA8)
	for y in 240:
		for x in 400:
			img.set_pixel(x, y, Color(x / 400.0, 0.4, 1.0 - y / 240.0) if (x / 40 + y / 40) % 2 == 0 else Color(0.95, 0.9, 0.3))
	var src := shots.path_join("test-photo.png")
	img.save_png(src)
	var err: String = m.use_photo_file(src)
	print("OVERLAYS photo pick: ", err if err else "ok", " data len=", str(m._photo).length())
	var bad: String = m.use_photo_file(shots.path_join("notes.txt"))
	print("OVERLAYS non-image: ", bad)
	m._avatar = 4
	m._refresh_avatar()
	await _wait(0.8)
	await shot("profile-photo")
	var saved: String = await m.save()
	print("OVERLAYS profile save: ", saved if saved else "ok", " photo=", Auth.me.get("photo"), " avatar=", Auth.me.get("avatar"))
	if saved != "" or not Auth.me.get("photo"):
		errors += 1
	m.close()
	await _wait(0.5)
	Nav.open("profile")
	await _wait(1.5)
	await shot("profile-saved")
	m = _top()
	m._photo = null
	m._refresh_avatar()
	saved = await m.save()
	print("OVERLAYS photo removed: ", saved if saved else "ok", " photo=", Auth.me.get("photo"))
	m.close()
	await _wait(0.4)


func _hall() -> void:
	Nav.open("hall")
	await _wait(2.0)
	await shot("hall-week")
	var m: Node = _top()
	m.set_scope("all")
	await _until(func(): return m.rows != null, 10)
	await _wait(0.6)
	await shot("hall-all")
	_pref("hallNsfw", true)
	await _until(func(): return m.rows != null, 10)
	await _wait(0.6)
	await shot("hall-all-18")
	if m.rows is Array and m.rows.size():
		var h: Dictionary = m.rows[0]
		var r := {"prompt": h.prompt, "answers": h.answers, "winnerName": h.winnerName, "judgeName": h.judgeName}
		var share := load("res://screens/overlays/share_card.gd")
		var pic: Image = await share.render(self, r)
		pic.save_png(shots.path_join("share-card.png"))
		print("OVERLAYS share image ", pic.get_size())
		m._report(h)
		await _wait(0.8)
		await shot("hall-report")
		_top().close()
		await _wait(0.3)
	m.set_scope("me")
	await _until(func(): return m.rows != null, 10)
	await _wait(0.6)
	await shot("hall-mine")
	_pref("hallNsfw", false)
	m.close()
	await _wait(0.4)


## The table in non-default looks: a live round, then a close look at the cards and decks.
func _table() -> void:
	_pref("cardTheme", "neon")
	_pref("tableTheme", "casino")
	_pref("cardStyle", "framed")
	var err: String = await Room.create(false)
	if err:
		print("OVERLAYS create failed: ", err)
		errors += 1
		return
	for i in 3:
		await Room.add_bot()
	await Room.start()
	await _until(func(): return Room.phase() in ["submitting", "choosing"], 30)
	if Room.phase() == "choosing" and Room.is_judge():
		await _wait(1.0)
		await Room.choose_prompt(0)
	await _until(func(): return Room.phase() == "submitting", 40)
	await _wait(2.0)
	await shot("table-neon-casino")
	_pref("cardTheme", "kraft")
	_pref("tableTheme", "burgundy")
	_pref("cardStyle", "centered")
	_pref("cardFont", "caveat")
	await _wait(1.5)
	await shot("table-kraft-burgundy")
	_pref("cardTheme", "skyline")
	_pref("cardFont", "robotoMono")
	_pref("tableTheme", "midnight")
	_pref("cardStyle", "minimal")
	await _wait(1.5)
	await shot("table-skyline-midnight")
	await Room.leave()
	await _wait(1.0)
	# close-ups: faces, then backs and a deck
	for ch in get_parent().get_children():
		if ch != self and ch is CanvasItem:
			ch.visible = false
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_parent().add_child(vpc)
	var vp := SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X
	vpc.add_child(vp)
	var t := Table3D.new()
	vp.add_child(t)
	_pref("cardTheme", "pastel")
	_pref("cardFont", "fraunces")
	_pref("cardStyle", "framed")
	_pref("tableTheme", "walnut")
	await get_tree().process_frame
	var view := {"phase": "submitting", "round": 1, "players": [], "prompt": {"id": "p", "text": "My dating profile says I love hiking, but what I really love is _.", "pick": 2, "packId": "base"},
		"submissions": [{"cards": null}, {"cards": null}], "packNames": {"base": "Base pack"}, "czarId": "x"}
	var hand := []
	for s in ["A tech CEO's shirtless sauna podcast.", "Ripped pants during a wedding dance.", "Being the only one who showed up in costume.", "The garter toss.", "A dorm room that smells like feet and ramen."]:
		hand.append({"id": s.md5_text(), "text": s, "packId": "base"})
	t.show_state(view, hand, "me", [], [hand[1].id], -1)
	await _wait(2.5)
	await shot("cards-pastel-walnut")
	_pref("cardFont", "system:DejaVu Serif")
	_pref("cardStyle", "minimal")
	await _wait(1.0)
	await shot("cards-system-font")
	t.camera.position = Vector3(1.6, 2.4, 2.2)
	t.camera.look_at(Vector3(1.8, 0, -0.4))
	await _wait(1.0)
	await shot("backs-pastel-walnut")
	_pref("cardTheme", "ocean")
	_pref("tableTheme", "slate")
	await _wait(0.8)
	await shot("backs-ocean-slate")
	_reset_look()
	await _wait(0.8)
	await shot("backs-classic-navy")


## Sets a pref for this run only (in memory: the settings file other runs read is left alone).
func _pref(key: String, value: Variant) -> void:
	Prefs._cfg.set_value("prefs", key, value)
	Prefs.changed.emit(key)


func _reset_look() -> void:
	for k in ["cardTheme", "cardFont", "cardStyle", "tableTheme", "uiFont"]:
		_pref(k, Prefs.DEFAULTS[k])


func _top() -> Node:
	var ms: Array = Nav.modals()
	return ms[ms.size() - 1]


func _scroll_to_bottom(m: Node) -> void:
	for sc in m.find_children("*", "ScrollContainer", true, false):
		sc.scroll_vertical = 100000


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))
	print("OVERLAYS shot ", name)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


func _quit(code: int) -> void:
	await _wait(0.2)
	get_tree().quit(code)
