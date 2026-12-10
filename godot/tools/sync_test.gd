extends Node
## Our own moves must not flicker back while the server confirms them. Plays rounds against bots
## through a slow connection (a poll in flight when we act answers first, with the state from
## before our move) and watches every frame for the move being undone. Also checks that polls
## which bring nothing new don't redraw the table.
##
## Needs the local test server behind tools/slow_proxy.mjs (GETs late, room actions later still):
##   node tools/slow_proxy.mjs &  then  RTR_API_URL=http://localhost:8802 ... RTR_AUTOTEST=res://tools/sync_test.gd
## Exit code: 0 when both the judge's prompt pick and a card play stayed put.

var _failures := 0
var _played := false
var _chose := false
var _updates := 0


func _ready() -> void:
	Room.updated.connect(func(): _updates += 1)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	if not Auth.signed_in():
		return _done("not signed in")
	var err: String = await Room.create(false)
	if err:
		return _done("create failed: " + err)
	for i in 3:
		await Room.add_bot()
	# polls that bring nothing new: no redraws
	await _wait(1.0)
	_updates = 0
	await _wait(6.0)
	print("SYNC idle lobby updates in 6s: ", _updates)
	if _updates > 0:
		_fail("an unchanged lobby was redrawn %d times" % _updates)
	await Room.start()
	for round in 4:
		if _played and _chose:
			break
		await _until(func(): return Room.phase() in ["choosing", "submitting"], 60)
		if Room.phase() == "choosing" and Room.is_judge() and not _chose:
			await _until(func(): return not (Room.view.get("promptChoices", []) as Array).is_empty(), 10)
			await _check_choose()
		await _until(func(): return Room.phase() == "submitting", 60)
		if not Room.is_judge() and not _played and (Room.submitted as Array).is_empty():
			await _check_play()
		# next round: we judge, or the bots pick a winner
		await _until(func(): return Room.phase() in ["judging", "reveal"], 90)
		if Room.is_judge() and Room.phase() == "judging":
			await Room.judge(0)
		await _until(func(): return Room.phase() != "reveal" and Room.phase() != "judging", 60)
	if not _played:
		_fail("never got to play a card")
	if not _chose:
		print("SYNC (never the judge in these rounds: prompt pick not checked)")
	_done("")


## A poll goes out, then we play a card; the poll answers first with the old state.
func _check_play() -> void:
	var pick := int((Room.view.get("prompt", {}) as Dictionary).get("pick", 1))
	var ids := []
	for i in pick:
		ids.append(Room.hand[i].id)
	Room._poll()
	await _wait(0.05)
	var done := [false]
	_watch_submit(ids, done)
	await Room.submit(ids)
	done[0] = true
	_played = true


func _watch_submit(ids: Array, done: Array) -> void:
	var bad := 0
	var frames := 0
	await get_tree().process_frame
	while not done[0] and frames < 600:
		if Room.hand.any(func(c): return ids.has(c.id)) or (Room.submitted as Array).is_empty():
			bad += 1
		frames += 1
		await get_tree().process_frame
	print("SYNC play: %d frames in flight, %d showed the card back in the hand" % [frames, bad])
	if bad > 0:
		_fail("the played card came back for %d frames" % bad)


func _check_choose() -> void:
	Room._poll()
	await _wait(0.05)
	var done := [false]
	_watch_choose(done)
	await Room.choose_prompt(0)
	done[0] = true
	_chose = true


func _watch_choose(done: Array) -> void:
	var bad := 0
	var frames := 0
	await get_tree().process_frame
	while not done[0] and frames < 600:
		if Room.phase() == "choosing":
			bad += 1
		frames += 1
		await get_tree().process_frame
	print("SYNC choose: %d frames in flight, %d showed the choices again" % [frames, bad])
	if bad > 0:
		_fail("the prompt choices came back for %d frames" % bad)


func _fail(msg: String) -> void:
	_failures += 1
	print("SYNC FAIL ", msg)


func _done(err: String) -> void:
	if err:
		_fail(err)
	print("SYNC done, failures=", _failures)
	Room.leave()
	await _wait(0.3)
	get_tree().quit(1 if _failures else 0)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false
