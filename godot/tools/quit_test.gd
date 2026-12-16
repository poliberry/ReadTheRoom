extends "res://tools/chaos_test.gd"
## Closes the window (as the close button does) on one screen and lets the engine shut down, to catch crashes on exit.
## RTR_QUIT_AT = home | lobby | game | results | pause. A clean exit prints "QUITTEST closing" and then nothing from the
## crash handler; check the exit code too.
##   RTR_AUTOTEST=res://tools/quit_test.gd RTR_QUIT_AT=game xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot


func _ready() -> void:
	Api.set_script(FakeApi)
	_api = Api as Node
	Auth.me = {"id": "me", "name": "Dillon", "cardPoints": 12}
	Auth.status = Auth.Status.SIGNED_IN
	Auth.changed.emit()
	await _frames(20)
	var at := OS.get_environment("RTR_QUIT_AT") if OS.get_environment("RTR_QUIT_AT") else "game"
	if at != "home":
		var lobby := _view("lobby", {"round": 0, "prompt": null, "czarId": null})
		lobby.erase("chaos")
		_push(lobby, [])
		await _frames(30)
	if at in ["game", "results", "pause"]:
		_push(_view("submitting", {"round": 1}), _hand(), _mine())
		await _frames(90)
	if at == "pause":
		var e := InputEventAction.new()
		e.action = "ui_cancel"
		e.pressed = true
		Input.parse_input_event(e)
		await _frames(30)
	if at == "results":
		_push(_view("gameOver", {"round": 6, "history": [], "winnerId": "p1"}), [], _mine())
		await _frames(90)
	print("QUITTEST closing at ", at)
	if OS.get_environment("RTR_ORPHANS") == "1":
		print("QUITTEST orphans before closing:")
		Node.print_orphan_nodes()
	# what the window's close button does: every node hears the close request, then the tree quits
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
	get_tree().quit()
