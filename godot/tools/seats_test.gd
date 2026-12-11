extends Node
## Seats round the table, the hand spreading under the pointer, and double-click to play.
## Starts a game with RTR_BOTS bots (default 7: a full table), then checks that every other player
## has a fan of cards at their seat, that hovering a hand card spreads its neighbours, and that a
## double-click plays the card onto the table face up, even after others have played.
## Saves screenshots of each step to RTR_SHOTS.
## Run: tools/run_local.sh res://tools/seats_test.gd /tmp/rtr-seats 300

var shots := OS.get_environment("RTR_SHOTS")
var bots := int(OS.get_environment("RTR_BOTS")) if OS.get_environment("RTR_BOTS") else 7
var fails := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	await Room.create(false, {"pointsToWin": 2, "revealSeconds": 5, "smartBots": false})
	for i in bots:
		await Room.add_bot()
	await Room.start()
	# wait until it's our turn to play and at least one bot has already played
	await _until(func(): return Room.phase() == "submitting" and not Room.is_judge() and Room.view.players.any(func(p): return p.id != Auth.my_id() and p.get("submitted", false)), 90)
	await _wait(2.5)
	await _shot("1-seats")
	var t: Table3D = get_tree().current_scene.get("_screen")._table
	# a fan at every other seat
	for p in Room.view.players:
		if p.id != Auth.my_id():
			_check(t._cards.has("seat-%s-0" % p.id), "a fan of cards at %s's seat" % p.name)

	# hover: the hovered card's right-hand neighbour moves right
	var key: String = Room.hand[4].id
	var right: String = Room.hand[5].id
	var before: float = t.card_screen_rect(right).position.x
	var r: Rect2 = t.card_screen_rect(key)
	var at := r.position + Vector2(r.size.x * 0.3, 30)
	for k in 8:
		_move(at + Vector2(k, 0))
		await _wait(0.1)
	await _wait(0.8)
	_check(t._hovered_key == key, "the pointer's card is hovered")
	_check(t.card_screen_rect(right).position.x > before + 20, "its right-hand neighbour moved over")
	await _shot("2-hover")

	# double-click: the card leaves the hand and lands on the table face up
	_click(at, false)
	await _wait(0.12)
	_click(at, true)
	await _wait(1.6)
	_check(Room.submitted.size() == 1 and Room.submitted[0].id == key, "double-click played the card")
	var mine := "pile-%d-m0-0" % int(Room.view.get("round", 0))
	if Room.phase() == "submitting":
		_check(t._cards.has(mine) and not bool(t._specs[mine].pose.face_up), "the played card is on the table, face down")
	else:
		print("SEATSTEST skip: everyone had played, so the round went straight to judging")
	await _shot("3-played")
	print("SEATSTEST %s (%d failed)" % ["passed" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails else 0)


func _check(ok: bool, what: String) -> void:
	print("SEATSTEST %s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _move(p: Vector2) -> void:
	# move the display's own pointer too: under xvfb its position wins over a parsed motion event
	Input.warp_mouse(p)
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	Input.parse_input_event(m)


func _click(p: Vector2, dbl: bool) -> void:
	Input.warp_mouse(p)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = p
	e.global_position = p
	e.pressed = true
	e.double_click = dbl
	Input.parse_input_event(e)
	var u := e.duplicate()
	u.pressed = false
	u.double_click = false
	Input.parse_input_event(u)


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(n + ".png"))


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false
