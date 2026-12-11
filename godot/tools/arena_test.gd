extends Node
## The bot arena: opens it from the home screen's "Bot arena" link, then watches the bots play. Checks
## the watch screen says it's the arena and that the game moves on with only this watcher ticking it.
## Run: tools/run_local.sh res://tools/arena_test.gd /tmp/arena 200

var shots := OS.get_environment("RTR_SHOTS")
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.5)
	var link := _find_link(get_tree().root, "Bot arena")
	if link == null:
		_fail("no Bot arena link on the home screen")
		_quit(1)
		return
	await shot("00-home")
	link.pressed.emit()
	await _until(func(): return Nav.page == "watch", 20)
	if Nav.page != "watch":
		_fail("the arena didn't open")
		_quit(1)
		return
	var screen: Node = _screen()
	await _until(func(): return screen and not screen._snap.is_empty(), 20)
	var states := {}
	var end := Time.get_ticks_msec() + 80 * 1000
	var i := 0
	while Time.get_ticks_msec() < end:
		await _wait(8.0)
		i += 1
		var v: Dictionary = screen._snap.get("view", {})
		var eyebrow: String = screen._eyebrow.text if screen._eyebrow else ""
		states["%s %s" % [v.get("phase"), v.get("round")]] = true
		print("ARENA %d %s | %s | chat %d" % [i, eyebrow, screen._head.text if screen._head else "", (v.get("chat", []) as Array).size()])
		if not eyebrow.begins_with("BOT ARENA"):
			_fail("eyebrow says " + eyebrow)
		await shot("%02d" % i)
	if states.size() < 3:
		_fail("the arena didn't move on: " + str(states.keys()))
	print("ARENA states ", states.keys())
	print("ARENA done, errors=%d" % errors)
	_quit(1 if errors else 0)


func _screen() -> Node:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with("screens/watch.gd"):
			return n
	return null


func _find_link(n: Node, text: String) -> LinkButton:
	if n is LinkButton and n.text == text and n.is_visible_in_tree():
		return n
	for c in n.get_children():
		var f := _find_link(c, text)
		if f:
			return f
	return null


func _fail(msg: String) -> void:
	errors += 1
	print("ARENA FAIL ", msg)


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout: float) -> void:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _quit(code: int) -> void:
	get_tree().quit(code)
