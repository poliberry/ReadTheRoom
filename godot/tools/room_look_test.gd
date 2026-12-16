extends Node
## Shoots the card room for look-dev, with no server: the menu backdrop at points of its swing, then a new game's opening
## shot (start, middle, settled) and a Sudden Death round under the red lamp. RTR_ONLY=backdrop or game for one half.
## RTR_SHOTS is the folder, RTR_TAG a prefix, RTR_THEME / RTR_QUALITY / RTR_CALM=1 as for room3d_test.gd.
## RTR_CAM="x,y,z;x,y,z[;fov]" shoots the backdrop from the first point looking at the second instead ("cam.png").
##   RTR_AUTOTEST=res://tools/room_look_test.gd RTR_SHOTS=/tmp/shots \
##   xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30

var _shots := ""
var _tag := ""


func _ready() -> void:
	_shots = OS.get_environment("RTR_SHOTS")
	_tag = OS.get_environment("RTR_TAG")
	DirAccess.make_dir_recursive_absolute(_shots)
	_pref("reduceMotion", OS.get_environment("RTR_CALM") == "1")
	_pref("tableTheme", OS.get_environment("RTR_THEME") if OS.get_environment("RTR_THEME") else "navy")
	_pref("quality", OS.get_environment("RTR_QUALITY") if OS.get_environment("RTR_QUALITY") else "high")
	_pref("cardTheme", "classic")
	var main := get_parent()
	var backdrop: MenuBackdrop
	for c in main.get_children():
		if c is MenuBackdrop:
			backdrop = c
		elif c != self and c is CanvasItem:
			c.visible = false
	if OS.get_environment("RTR_QUALITY") == "low":
		# the backdrop was built before the setting changed: build it again as a low-quality one would be
		main.remove_child(backdrop)
		backdrop.free()
		backdrop = MenuBackdrop.new()
		main.add_child(backdrop)
		main.move_child(backdrop, 0)
	await _frames(10)
	var cam := OS.get_environment("RTR_CAM")
	if cam:
		backdrop.set_process(false)
		var p := cam.split(";")
		var a := p[0].split_floats(",")
		var b := p[1].split_floats(",")
		backdrop.camera.look_at_from_position(Vector3(a[0], a[1], a[2]), Vector3(b[0], b[1], b[2]))
		if p.size() > 2:
			backdrop.camera.fov = float(p[2])
		await _frames(3)
		await _shot("cam")
	else:
		var only := OS.get_environment("RTR_ONLY")
		if only in ["", "backdrop"]:
			for t in [0.0, 30.0, 65.0, 100.0]:
				backdrop._t = t
				backdrop._drift(t)
				await _frames(3)
				await _shot("backdrop-%03d" % int(t))
		if only in ["", "game"]:
			main.remove_child(backdrop)
			backdrop.queue_free()
			await _game(main)
	print("ROOMLOOK done")
	get_tree().quit()


## A new game opening on the room, then a Sudden Death round.
func _game(main: Node) -> void:
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.add_child(vpc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	var q: String = Prefs.get_value("quality")
	vp.msaa_3d = Viewport.MSAA_4X if q == "high" else (Viewport.MSAA_2X if q == "medium" else Viewport.MSAA_DISABLED)
	vpc.add_child(vp)
	var t := Table3D.new()
	vp.add_child(t)
	await get_tree().process_frame
	var players := [{"id": "me", "name": "You", "submitted": false}]
	for i in 4:
		players.append({"id": "p%d" % i, "name": "P%d" % i, "submitted": false})
	var view := {"phase": "submitting", "round": 1, "players": players, "settings": {"handSize": 7},
		"prompt": {"id": "p", "text": "The real reason the neighbours called the police: _.", "pick": 1, "packId": "base"},
		"submissions": [], "packNames": {"base": "Base pack"}, "czarId": "p3", "promptsLeft": 80, "responsesLeft": 60}
	var hand := []
	for s in ["A karaoke duet nobody asked for.", "Interpretive dance.", "My nan's group chat.", "A suspicious amount of glitter.", "Three raccoons in a trench coat.", "The office microwave.", "Unsolicited advice."]:
		hand.append({"id": s.md5_text(), "text": s, "packId": "base"})
	t.show_state(view, hand, "me", [], [], -1)
	await _frames(1)
	await _shot("open-0")
	await _frames(25)
	await _shot("open-1")
	await _frames(27)
	await _shot("open-2")
	await _frames(60)
	await _shot("open-3-settled")
	var sd := view.duplicate(true)
	sd.round = 22
	sd.chaos = {"level": "lots", "event": "suddenDeath", "worth": 1, "matchPoint": ["p1", "p3"], "suddenDeath": ["p1", "p3"]}
	t.show_state(sd, hand, "me", [], [], -1)
	await _frames(100)
	await _shot("sudden-death")


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "%s%s.png" % [(_tag + "-") if _tag else "", name]
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file))
	print("ROOMLOOK shot ", file)


func _pref(key: String, value: Variant) -> void:
	Prefs._cfg.set_value("prefs", key, value)
	Prefs.changed.emit(key)
