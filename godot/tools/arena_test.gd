extends Node
## The bot arena: opens it from the home screen's "Bot arena" tile, then watches the bots play at the
## game table, read-only. Checks there's nothing to press, the game moves on with only this watcher
## ticking it, the results offer only "Stop watching", and leaving lets go of the arena.
## Run: tools/run_local.sh res://tools/arena_test.gd /tmp/arena 300

var shots := OS.get_environment("RTR_SHOTS")
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.5)
	var link := _find_tile(get_tree().root, "arena")
	if link == null:
		_fail("no Bot arena tile on the home screen")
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
	await _until(func(): return screen and is_instance_valid(screen._game), 20)
	var game: Node = screen._game if screen else null
	if game == null:
		_fail("the arena didn't come up at the game table")
		_quit(1)
		return
	if not Room.watching or Room.in_room():
		_fail("Room isn't in watch mode (watching=%s in_room=%s)" % [Room.watching, Room.in_room()])
	if _main()._backdrop.is_inside_tree():
		_fail("the menus' backdrop is still behind the table")
	# read-only: the table chat and nothing else in the action bar, no reaction buttons
	var chat: Node = game._chat_slot.get_child(0)
	if not chat.read_only:
		_fail("the chat isn't read-only")
	for slot in [game._emote_slot, game._extras_slot, game._soundboard_slot, game._write_slot]:
		if slot.get_child_count():
			_fail("the action bar has " + str(slot.name))
	if not game._pile_tags.read_only:
		_fail("the pile tags aren't read-only")
	var states := {}
	var end := Time.get_ticks_msec() + 240 * 1000
	var i := 0
	var tried_back := false
	var seen_results := false
	while Time.get_ticks_msec() < end:
		await _wait(4.0)
		i += 1
		var v: Dictionary = Room.view
		var phase := str(v.get("phase"))
		var key := "%s %s" % [phase, v.get("round")]
		var callout := " ".join(_texts(game._callout))
		if game._can_play() or game._can_judge() or game._can_choose() or not game._targets().is_empty():
			_fail("something to press at " + key)
		if game._dock.get_child_count() and game._dock.is_visible_in_tree():
			for b in game._dock.find_children("*", "Button", true, false):
				if b.is_visible_in_tree():
					_fail("a button in the dock at " + key)
		for b in game._pile_tags.find_children("*", "Button", true, false):
			# (the count chips are buttons too, for their tooltips, but do nothing; Sfx hooks every button)
			if not b.disabled and b.is_visible_in_tree() and b.pressed.get_connections().any(func(c): return c.callable.get_object() != Sfx):
				_fail("a live button at %s: %s \"%s\" %s" % [key, b.get_class(), b.tooltip_text, b.get_parent().get_class()])
		if phase == "submitting" and callout.contains("PLAY A CARD"):
			_fail("the banner asks the watcher to play")
		if not states.has(key):
			states[key] = true
			print("ARENA %d %s | %s | plates %d | chat %d" % [i, key, callout, game._plates.get_child_count(), (v.get("chat", []) as Array).size()])
			await shot("%02d" % i)
		# B does nothing at the table (it mustn't drop the watcher out of the arena)
		if not tried_back:
			tried_back = true
			_press("rtr_back")
			await _wait(0.5)
			if Nav.page != "watch":
				_fail("B left the arena")
		if phase == "gameOver" and not seen_results:
			await _wait(1.5)
			var res: Node = game._results
			var labels := " ".join(_texts(res)) if res else ""
			print("ARENA results: ", labels.right(60))
			if not labels.contains("Stop watching") and not labels.contains("STOP WATCHING"):
				_fail("the results have no Stop watching")
			for word in ["Rematch", "Play again", "Main menu"]:
				if labels.contains(word):
					_fail("the results offer " + word)
			await shot("results")
			seen_results = true
		elif seen_results and phase != "gameOver" and states.size() >= 4:
			break  # the arena dealt the next game by itself
	if states.size() < 4:
		_fail("the arena didn't move on: " + str(states.keys()))
	# the menu: stop watching goes back, and Room lets go of the arena
	game._set_paused(true)
	await _wait(0.6)
	var pause_text := " ".join(_texts(game._pause))
	print("ARENA pause: ", pause_text)
	if not pause_text.to_lower().contains("stop watching"):
		_fail("the menu has no Stop watching")
	await shot("pause")
	game._pause.quit.emit()
	await _until(func(): return Nav.page != "watch", 5)
	await _wait(0.6)
	if Nav.page == "watch":
		_fail("Stop watching didn't leave")
	if Room.watching or not Room.view.is_empty():
		_fail("Room still holds the arena")
	if not _main()._backdrop.is_inside_tree():
		_fail("the menus' backdrop didn't come back")
	await shot("after")
	print("ARENA states ", states.keys())
	print("ARENA done, errors=%d" % errors)
	_quit(1 if errors else 0)


func _press(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)


func _texts(n: Node) -> Array:
	var out := []
	if n == null:
		return out
	for c in n.find_children("*", "", true, false):
		if (c is Label or c is Button) and c.is_visible_in_tree() and str(c.text) != "":
			out.append(str(c.text))
	return out


func _main() -> Node:
	for c in get_tree().root.get_children():
		if "_backdrop" in c:
			return c
	return null


func _screen() -> Node:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with("screens/watch.gd"):
			return n
	return null


func _find_tile(n: Node, mode: String) -> BaseButton:
	if n is BaseButton and n.get_meta("mode", "") == mode and n.is_visible_in_tree():
		return n
	for c in n.get_children():
		var f := _find_tile(c, mode)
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
