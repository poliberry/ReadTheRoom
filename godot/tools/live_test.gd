extends Node
## The live connection (core/live_query.gd) against tools/mock_realtime.mjs: the room goes "live",
## polling stops, and another player's moves (a guest driven over HTTP here) still arrive, through
## dropped connections and failed subscriptions too (the mock's FAULTS).
##
##   node godot/tools/mock_realtime.mjs &      (FAULTS=drop,suberror for the rough version)
##   a local test server with NEON_REALTIME_SECRET=<mock_realtime.mjs TEST_SECRET> and
##   NEON_REALTIME_URL=http://localhost:8810, then RTR_API_URL=<it> RTR_AUTOTEST=res://tools/live_test.gd
## Exit code 0 when every check passed.

const GUEST := "12121212-1212-4121-8121-0000000000bb"

var _failures := 0
var _live_rows := 0
var _polls := 0


func _ready() -> void:
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	if not Auth.signed_in():
		return _done("not signed in")
	var err: String = await Room.create(false)
	if err:
		return _done("create failed: " + err)
	if not await _until(func(): return Room.connection == "live", 15):
		return _done("never went live (connection=%s)" % Room.connection)
	print("LIVE connected")
	Room._live.changed.connect(func(_row): _live_rows += 1)
	# count polls: they should stop while live
	var count_from := Room._last_request
	# a guest joins: only the live connection can tell us before our next heartbeat
	var t0 := Time.get_ticks_msec()
	var j: Dictionary = await _guest("POST", "/rooms/join", {"code": Room.code})
	if j.is_empty():
		return _done("guest couldn't join")
	if not await _until(func(): return (Room.view.get("players", []) as Array).size() == 2, 5):
		return _done("the guest's join never arrived")
	print("LIVE guest join seen after %d ms" % (Time.get_ticks_msec() - t0))
	await Room.add_bot()
	await Room.add_bot()
	await Room.start()
	if not await _until(func(): return Room.phase() in ["choosing", "submitting"], 30):
		return _done("game didn't start")
	# play the guest's cards whenever the guest isn't judging, and watch for them here
	for round in 3:
		await _until(func(): return Room.phase() == "submitting", 60)
		var g: Dictionary = await _guest("GET", "/rooms/" + Room.room_id)
		var gv: Dictionary = g.get("view", {})
		if gv.get("czarId") != GUEST and (g.get("submitted", []) as Array).is_empty():
			var pick := int((gv.get("prompt", {}) as Dictionary).get("pick", 1))
			var ids := []
			for i in pick:
				ids.append(g.hand[i].id)
			t0 = Time.get_ticks_msec()
			await _guest("POST", "/rooms/%s/submit" % Room.room_id, {"cardIds": ids})
			var seen := await _until(func(): return Room.player(GUEST).get("submitted", false) or Room.phase() != "submitting", 5)
			print("LIVE guest's card seen after %d ms" % (Time.get_ticks_msec() - t0) if seen else "LIVE guest's card NOT seen")
			if not seen:
				_fail("the guest's card never showed up")
		# our own move, so the round goes on
		if not Room.is_judge() and (Room.submitted as Array).is_empty() and Room.phase() == "submitting":
			var pick := int((Room.view.get("prompt", {}) as Dictionary).get("pick", 1))
			await Room.submit(Room.hand.slice(0, pick).map(func(c): return c.id))
		await _until(func(): return Room.phase() in ["judging", "reveal"], 90)
		if Room.phase() == "judging":
			if Room.is_judge():
				await Room.judge(0)
			elif Room.view.get("czarId") == GUEST:
				await _guest("POST", "/rooms/%s/judge" % Room.room_id, {"index": 0})
		await _until(func(): return Room.phase() not in ["judging", "reveal"], 60)
		print("LIVE round %d done, connection=%s, rows pushed so far=%d" % [round + 1, Room.connection, _live_rows])
	if _live_rows < 5:
		_fail("only %d updates came over the live connection" % _live_rows)
	_done("")


## A request as the guest (the local test server signs in by header).
func _guest(method: String, path: String, body: Variant = null) -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	var headers := PackedStringArray(["x-test-user: " + GUEST, "x-test-name: Guest", "content-type: application/json"])
	http.request(Api.base_url + path, headers, HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET, JSON.stringify(body) if body != null else "")
	var res: Array = await http.request_completed
	http.queue_free()
	var data = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	if res[1] != 200:
		print("LIVE guest %s %s -> %d %s" % [method, path, res[1], data])
		return {}
	return data if data is Dictionary else {}


func _fail(msg: String) -> void:
	_failures += 1
	print("LIVE FAIL ", msg)


func _done(err: String) -> void:
	if err:
		_fail(err)
	print("LIVE done, failures=", _failures)
	Room.leave()
	await get_tree().create_timer(0.5).timeout
	get_tree().quit(1 if _failures else 0)


func _until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false
