extends Node
## Drives the card packs, pack editor, open rooms and the lobby's pack picker, saving screenshots.
## RTR_STAGE picks what to run: packs, editor, rooms, picker, or all (the default).
##   RTR_SHOTS_DIR=<dir> RTR_STAGE=packs godot/tools/run_local.sh res://tools/packs_test.gd

var shots := OS.get_environment("RTR_SHOTS")
var stage := OS.get_environment("RTR_STAGE")
var errors := 0
var my_pack := ""


func _ready() -> void:
	if stage == "":
		stage = "all"
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(0.5)
	if not Auth.signed_in():
		print("PACKTEST not signed in")
		return _quit(1)
	Room.failed.connect(func(m): print("PACKTEST room action failed: ", m))
	await _seed()
	if stage in ["all", "packs"]:
		await _packs()
	if stage in ["all", "editor"]:
		await _editor()
	if stage in ["all", "rooms"]:
		await _rooms()
	if stage in ["all", "picker"]:
		await _picker()
	# tidy up: this run's packs would show up in everyone's lists
	var mine := await Packs.list("mine")
	for p in mine.data if mine.ok else []:
		await Packs.delete(str(p.id))
	print("PACKTEST done, errors=", errors)
	_quit(0 if errors == 0 else 1)


## A private 18+ pack of our own, so "My packs" isn't empty.
func _seed() -> void:
	var r := await Packs.create({
		"name": "Office Gossip", "description": "Private jokes for the team.", "isPublic": false, "nsfw": true,
		"prompts": [{"text": "The real reason Dave left: _.", "pick": 1}, {"text": "Best excuse for missing standup: _ and _.", "pick": 2}],
		"responses": ["The printer.", "Free bagels.", "A suspicious calendar invite."]})
	_check(r.ok, "create pack: " + r.error)
	if r.ok:
		my_pack = str(r.data.id)
	r = await Packs.create({
		"name": "Road Trip", "description": "Six hours in a car with your cousins.", "isPublic": false,
		"prompts": [{"text": "Are we there yet? No, but _ is.", "pick": 1}],
		"responses": ["A gas station sushi.", "The wrong playlist."]})
	_check(r.ok, "create pack 2: " + r.error)


func _packs() -> void:
	Nav.go("packs")
	await _wait(2.5)
	await shot("01-packs-browse")
	var page := _page()
	_hover(page, "GROUP CHAT DISASTERS")
	await _wait(0.6)
	await shot("01b-packs-hover")
	var search: LineEdit = _find(page, func(n): return n is LineEdit)
	search.text = "zzzz"
	search.text_changed.emit("zzzz")
	await _wait(1.5)
	await shot("02-packs-nomatch")
	search.text = ""
	search.text_changed.emit("")
	await _wait(1.5)
	_click_tile(page, "GROUP CHAT DISASTERS")
	await _wait(2.0)
	await shot("03-preview-prompts")
	var seg: Seg = _find(Nav.modals()[-1], func(n): return n is Seg)
	seg.select("answers", true)
	await _wait(0.8)
	await shot("04-preview-answers")
	Nav.modals()[-1].close()
	await _wait(0.3)
	var tabs: Seg = _find(page, func(n): return n is Seg)
	tabs.select("mine", true)
	await _wait(2.0)
	await shot("05-packs-mine")
	page._show([])
	await _wait(0.4)
	await shot("05b-packs-mine-empty")
	page._load()
	await _wait(1.5)
	_click_tile(page, "OFFICE GOSSIP")
	await _wait(1.5)
	await shot("06-preview-mine")
	Nav.modals()[-1].close()
	await _wait(0.3)


func _editor() -> void:
	Nav.go("editor", {"packId": my_pack})
	await _wait(2.5)
	await shot("07-editor-existing")
	var page := _page()
	_press(page, "Import")
	await _wait(0.8)
	var m: Modal = Nav.modals()[-1]
	var te: TextEdit = _find(m, func(n): return n is TextEdit)
	te.text = "What's that smell?\nI got fired for _.\nA lukewarm pizza pocket."
	te.text_changed.emit()
	await _wait(0.6)
	await shot("08-import")
	# the file picker (the system's own where there is one; Godot's under xvfb)
	_press(m, "Choose file")
	await _wait(1.0)
	var fd: FileDialog = _find(page, func(n): return n is FileDialog)
	_check(fd != null, "file dialog opened")
	await shot("08a-file-dialog")
	if fd:
		fd.hide()
		fd.canceled.emit()
	await _wait(0.3)
	_press(m, "Import")
	await _wait(0.6)
	_check(page._draft.prompts.size() == 4 and page._draft.responses.size() == 4, "import merged: %s" % [page._draft])
	await shot("08b-imported")
	_press(page, "Delete")
	await _wait(0.8)
	await shot("09-delete")
	Nav.modals()[-1].close()
	await _wait(0.4)
	Nav.back()
	await _wait(0.5)
	Nav.go("editor", {})
	await _wait(1.5)
	page = _page()
	await shot("10-editor-new")
	var inputs: Array = _all(page, func(n): return n is LineEdit)
	# name, description, prompt, answer
	inputs[2].text = "I never leave home without __ and _."
	inputs[2].text_submitted.emit(inputs[2].text)
	inputs[3].text = "A tiny horse."
	inputs[3].text_submitted.emit(inputs[3].text)
	await _wait(0.6)
	await shot("11-editor-new-filled")
	_check(page._draft.prompts.size() == 1 and int(page._draft.prompts[0].pick) == 2, "pick 2 prompt")
	_check(page._save.disabled, "save disabled while invalid")
	inputs[3].text = "six seven"
	inputs[3].text_submitted.emit(inputs[3].text)
	await _wait(0.4)
	await shot("11b-nope")
	_check(page._draft.responses.size() == 1, "67 refused")
	await _wait(2.4)
	inputs[0].text = "Test Pack From Godot"
	inputs[0].text_changed.emit(inputs[0].text)
	inputs[3].text = "Two left shoes."
	inputs[3].text_submitted.emit(inputs[3].text)
	await _wait(0.4)
	_check(not page._save.disabled, "save enabled when valid")
	await shot("11c-editor-valid")
	page._save.pressed.emit()
	await _wait(2.5)
	var r := await Packs.list("mine")
	_check(r.ok and r.data.any(func(p): return p.name == "Test Pack From Godot"), "saved pack listed")
	await shot("11d-after-save")
	# delete it again through the editor's Delete button
	var made: Array = r.data.filter(func(p): return p.name == "Test Pack From Godot") if r.ok else []
	if made:
		Nav.go("editor", {"packId": made[0].id})
		await _wait(2.0)
		_press(_page(), "Delete")
		await _wait(0.6)
		_press(Nav.modals()[-1], "Delete pack")
		await _wait(2.0)
		var after := await Packs.list("mine")
		_check(after.ok and not after.data.any(func(p): return p.id == made[0].id), "pack deleted")
		_check(Nav.page == "packs", "back on the packs page after delete")


func _rooms() -> void:
	Nav.go("rooms")
	await _wait(2.5)
	await shot("12-rooms")
	var page := _page()
	page._show([])
	await _wait(0.4)
	await shot("12b-rooms-empty")
	page._shown_sig = ""
	page._load()
	await _wait(1.5)
	var tile := _find(page, func(n): return n is Label and n.text.ends_with("'S ROOM") and n.is_visible_in_tree())
	if tile:
		_click_tile(page, tile.text)
		var joined := await _until(func(): return Room.in_room() and not Room.view.is_empty(), 15)
		_check(joined, "joined a room from the list")
		await _wait(1.5)
		await shot("12c-joined-lobby")
	else:
		print("PACKTEST no open room to join (run seed.cjs with 'room' first)")


func _picker() -> void:
	# as a guest in someone else's room (the rooms stage joined one, or join one now)
	if not Room.in_room():
		var list := await Api.get_json("/rooms")
		for r in list.data if list.ok else []:
			if r.status == "lobby" and r.playerCount < r.maxPlayers:
				await Room.join(r.code)
				await _wait(1.0)
				break
	if Room.in_room() and not Room.is_host():
		var box := _mount_picker()
		await _wait(2.5)
		await shot("13-picker-guest")
		var picker: PackPicker = _find(box, func(n): return n is PackPicker)
		_click_tile(picker, "Road Trip")
		await _until(func(): return Room.view.get("sharedPacks", []).size() > 0, 8)
		await _wait(1.0)
		await shot("14-picker-guest-shared")
		_check(Room.view.get("sharedPacks", []).size() == 1, "guest shared a pack")
		_click_tile(picker, "Read The Room: After Dark")
		await _wait(0.6)
		await shot("15-picker-guest-not-host")
		box.queue_free()
		Room.leave()
		await _wait(1.0)
	var err: String = await Room.create(false, {"packIds": ["base"]})
	_check(err == "", "create room: " + err)
	await _wait(1.5)
	var box := _mount_picker()
	await _wait(2.5)
	await shot("16-picker-host")
	var picker: PackPicker = _find(box, func(n): return n is PackPicker)
	_click_tile(picker, "Office Gossip")
	await _until(func(): return Room.view.get("sharedPacks", []).size() > 0, 8)
	await _wait(1.0)
	_click_tile(picker, "Read The Room: After Hours at the Office")
	await _until(func(): return Room.view.settings.packIds.size() == 3, 8)
	await _wait(1.0)
	await shot("17-picker-host-picked")
	_check(Room.view.settings.packIds.size() == 3, "host picked packs: %s" % [Room.view.settings.packIds])
	picker._filter.text = "zzz"
	picker._filter.text_changed.emit("zzz")
	await _wait(0.5)
	await shot("18-picker-filter")
	picker._filter.text = "gossip"
	picker._filter.text_changed.emit("gossip")
	await _wait(0.5)
	await shot("18b-picker-filter-match")
	box.queue_free()
	await _wait(0.3)
	await shot("19-lobby")
	Room.leave()


## The picker in a test holder on the right, where the lobby's packs column is.
func _mount_picker() -> Control:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(dim)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.position = Vector2(694, 140)
	sc.size = Vector2(566, 640)
	var picker := PackPicker.new()
	picker.custom_minimum_size.x = 556
	picker.write_card.connect(func(): print("PACKTEST write card pressed"))
	sc.add_child(picker)
	host.add_child(sc)
	Nav.show_modal(host)
	return host


# ---------------------------------------------------------------- helpers


func _page() -> Control:
	return get_tree().current_scene._screen


func _find(root: Node, cond: Callable) -> Node:
	if cond.call(root):
		return root
	for c in root.get_children():
		var f := _find(c, cond)
		if f:
			return f
	return null


func _all(root: Node, cond: Callable, out: Array = []) -> Array:
	if cond.call(root):
		out.append(root)
	for c in root.get_children():
		_all(c, cond, out)
	return out


func _find_label(root: Node, text: String) -> Label:
	return _find(root, func(n): return n is Label and (n.text == text or n.text == text.to_upper()) and n.is_visible_in_tree())


## The clickable tile (PanelContainer with a pointing cursor) holding a label.
func _tile_of(root: Node, text: String) -> Control:
	var n: Node = _find_label(root, text)
	while n and not (n is Control and n.has_meta("tile")):
		n = n.get_parent()
	_check(n != null, "no tile " + text)
	return n


func _hover(root: Node, text: String) -> void:
	var t := _tile_of(root, text)
	if t:
		t.mouse_entered.emit()


func _click_tile(root: Node, text: String) -> void:
	var t := _tile_of(root, text)
	if not t:
		return
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.global_position = t.get_global_rect().get_center()
	t.gui_input.emit(e)


func _press(root: Node, text: String) -> void:
	var b: Button = _find(root, func(n): return n is Button and n.text == text.to_upper() and n.is_visible_in_tree())
	_check(b != null, "no button " + text)
	if b:
		b.pressed.emit()


func _check(ok: bool, what: String) -> void:
	if not ok:
		errors += 1
		print("PACKTEST FAIL ", what)


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))
	print("PACKTEST shot ", name)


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
