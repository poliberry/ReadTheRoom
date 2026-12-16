extends Node
## Times the room: the menu backdrop on its own, then the table in play, as average milliseconds per frame over the same
## staged run (no --fixed-fps, so it's wall-clock). With RTR_SHOTS set it also saves the backdrop at a few points of its swing.
## RTR_THEME, RTR_QUALITY and RTR_CALM=1 as for room3d_test.gd.
##   RTR_AUTOTEST=res://tools/room_bench.gd RTR_SHOTS=/tmp/shots RTR_TAG=after \
##   xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot

const WARM := 30
const RUN := 120

var _shots := ""
var _tag := ""


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_shots = OS.get_environment("RTR_SHOTS")
	_tag = OS.get_environment("RTR_TAG")
	if _shots:
		DirAccess.make_dir_recursive_absolute(_shots)
	_pref("reduceMotion", OS.get_environment("RTR_CALM") == "1")
	_pref("tableTheme", OS.get_environment("RTR_THEME") if OS.get_environment("RTR_THEME") else "navy")
	_pref("quality", OS.get_environment("RTR_QUALITY") if OS.get_environment("RTR_QUALITY") else "high")
	_pref("cardTheme", "classic")
	var main := get_parent()
	for c in main.get_children():
		if c != self and c is CanvasItem and not (c is TextureRect):
			c.visible = false
	var backdrop: MenuBackdrop
	for c in main.get_children():
		if c is MenuBackdrop:
			backdrop = c
	await _frames(WARM)
	print("BENCH backdrop %.1f ms/frame" % await _time(RUN))
	if _shots and backdrop:
		for t in [0.0, 35.0, 70.0, 105.0]:
			backdrop._t = t
			backdrop._drift(t)
			await _frames(3)
			await _shot("backdrop-%03d" % int(t))

	# the table in play, as room3d_test stages it
	if backdrop:
		main.remove_child(backdrop)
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
		players.append({"id": "p%d" % i, "name": "P%d" % i, "submitted": i < 3})
	var view := {"phase": "submitting", "round": 3, "players": players, "settings": {"handSize": 7},
		"prompt": {"id": "p", "text": "My dating profile says I love hiking, but what I really love is _.", "pick": 1, "packId": "base"},
		"submissions": [{"cards": null}, {"cards": null}, {"cards": null}], "packNames": {"base": "Base pack"}, "czarId": "p3",
		"promptsLeft": 70, "responsesLeft": 52}
	var hand := []
	for s in ["One.", "Two.", "Three.", "Four.", "Five.", "Six.", "Seven."]:
		hand.append({"id": s.md5_text(), "text": s, "packId": "base"})
	t.show_state(view, hand, "me", [], [], -1)
	await _frames(90)
	print("BENCH table %.1f ms/frame" % await _time(RUN))
	print("BENCH done")
	get_tree().quit()


func _time(n: int) -> float:
	await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	for i in n:
		await RenderingServer.frame_post_draw
	return (Time.get_ticks_usec() - start) / 1000.0 / n


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "%s%s.png" % [(_tag + "-") if _tag else "", name]
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file))
	print("BENCH shot ", file)


func _pref(key: String, value: Variant) -> void:
	Prefs._cfg.set_value("prefs", key, value)
	Prefs.changed.emit(key)
