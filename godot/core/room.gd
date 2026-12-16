extends Node
## The online room this player is in: the latest server snapshot and the actions they can take.

signal updated  ## view, hand or submitted changed
signal left(reason: String)  ## the room ended for us; reason is "" when we chose to leave
signal failed(message: String)  ## an action was refused

const POLL_MS := 2000
const HEARTBEAT_MS := 15000

var room_id := ""
var code := ""
var is_public := false
## The server's PublicView.
var view: Dictionary = {}
var hand: Array = []
var submitted: Array = []
## Room Temperature: your own picks this round ({predicted, reacted}, plus the spotlight's `choices`).
## They come with snapshots, not the live feed, so they are carried across live updates.
var temp: Dictionary = {}
## Chaos rooms: your own perks, draft, peek and ballot (the server's ChaosMine). Like `temp`, it comes with snapshots only.
var chaos: Dictionary = {}
var connection := "polling"  # "live" | "polling" | "reconnecting"
## The pause menu is open. Only this player pauses.
var paused := false
## Watching a room we're not in (the bot arena): no hand, and in_room() stays false so we don't poll or tick.
var watching := false

var _last_request := 0
var _last_tick := 0
var _busy := false
## While one of our own actions is in flight, a snapshot no newer than the one we acted on is ignored,
## and newer ones get our move put back on top until the server confirms it.
var _live: LiveQuery
var _pending_base := -1
var _pending_predict := Callable()
var _choices_for := -1
var _chaos_key := ""  ## what the table looked like when `chaos` was last fetched


func watch_view(v: Dictionary, room_code: String, conn: String) -> void:
	watching = true
	code = room_code
	var changed: bool = int(v.get("version", -1)) != int(view.get("version", -2)) or conn != connection
	view = v
	hand = []
	submitted = []
	temp = {}
	chaos = {}
	connection = conn
	if changed:
		updated.emit()


func stop_watching() -> void:
	if not watching:
		return
	watching = false
	code = ""
	view = {}
	hand = []
	submitted = []
	temp = {}
	chaos = {}
	_chaos_key = ""
	connection = "polling"
	paused = false


func in_room() -> bool:
	return room_id != ""


func phase() -> String:
	return str(view.get("phase", ""))


func me() -> Dictionary:
	for p in view.get("players", []):
		if p.id == Auth.my_id():
			return p
	return {}


func player(id: Variant) -> Dictionary:
	for p in view.get("players", []):
		if p.id == id:
			return p
	return {}


func is_host() -> bool:
	return view.get("hostId") == Auth.my_id()


func is_judge() -> bool:
	return view.get("czarId") == Auth.my_id()


func is_temperature() -> bool:
	return view.get("temperature") is Dictionary


func temp_view() -> Dictionary:
	return view.get("temperature") if view.get("temperature") is Dictionary else {}


func chaos_view() -> Dictionary:
	return view.get("chaos") if view.get("chaos") is Dictionary else {}


## A Mutiny has no judge: the judge plays and votes like everyone else.
func judge_sits(id: Variant = null) -> bool:
	var who: Variant = Auth.my_id() if id == null else id
	return view.get("czarId") == who and chaos_view().get("event") != "mutiny"


## Sudden Death: only the players on match point play.
func benched(id: Variant = null) -> bool:
	var who: Variant = Auth.my_id() if id == null else id
	var sd = chaos_view().get("suddenDeath")
	return sd is Array and not (sd as Array).has(who)


func create(public: bool, settings := {}) -> String:
	return _enter(await Api.post("/rooms", {"isPublic": public, "settings": settings}))


func join(room_code: String) -> String:
	return _enter(await Api.post("/rooms/join", {"code": room_code.strip_edges().to_upper()}))


func quick_match(mode := "classic") -> String:
	return _enter(await Api.post("/rooms/quick", {"mode": mode}))


func rejoin(id: String) -> String:
	return _enter(await Api.post("/rooms/join", {"roomId": id}))


## Back after a crash or lost connection: straight into a game of ours that's still being played.
func resume_running(id: String) -> bool:
	var r := await Api.get_json("/rooms/" + id)
	if not r.ok or in_room() or not (r.data is Dictionary):
		return false
	var phase := str(r.data.get("view", {}).get("phase", ""))
	if phase in ["", "lobby", "gameOver"]:
		return false
	return _enter(r) == ""


func leave() -> void:
	if not in_room():
		return
	var id := room_id
	_reset()
	left.emit("")
	Api.post("/rooms/%s/leave" % id)


func _enter(r: Api.Result) -> String:
	if not r.ok:
		return r.error
	var room: Dictionary = r.data.get("room", {})
	room_id = str(room.get("id", ""))
	code = str(room.get("code", ""))
	is_public = bool(room.get("isPublic", false))
	view = {}
	_apply(r.data)
	_start_live()
	return ""


func _reset() -> void:
	_stop_live()
	room_id = ""
	_pending_base = -1
	_pending_predict = Callable()
	_choices_for = -1
	code = ""
	view = {}
	hand = []
	submitted = []
	temp = {}
	chaos = {}
	_chaos_key = ""
	connection = "polling"
	paused = false


func start() -> void:
	await run("start")


func add_bot() -> void:
	await run("bot")


func kick(player_id: String) -> void:
	await run("kick", {"playerId": player_id})


func submit(card_ids: Array) -> void:
	await _optimistic("submit", {"cardIds": card_ids}, func(st: Dictionary) -> bool:
		var played := []
		for id in card_ids:
			var i := (st.hand as Array).find_custom(func(c): return c.id == id)
			if i < 0:
				return false  # not in the hand (any more): the server has it
			played.append(st.hand[i])
		st.hand = (st.hand as Array).filter(func(c): return not card_ids.has(c.id))
		st.submitted = played
		for p in st.view.get("players", []):
			if p.id == Auth.my_id():
				p.submitted = true
		return true)


func choose_prompt(index: int) -> void:
	await _optimistic("prompt", {"index": index}, func(st: Dictionary) -> bool:
		var v: Dictionary = st.view
		var choices: Array = v.get("promptChoices", []) if v.get("promptChoices") is Array else []
		if v.get("phase") != "choosing" or v.get("czarId") != Auth.my_id() or index < 0 or index >= choices.size():
			return false
		v.prompt = choices[index]
		v.promptChoices = []
		v.phase = "submitting"
		v.deadline = null  # the server sets the round timer
		v.lastEvent = {"type": "promptChosen", "round": v.get("round")}
		return true)


func judge(index: int) -> void:
	await run("judge", {"index": index})


func pitch(prompt_index: int, card_ids: Array) -> void:
	await _optimistic("pitch", {"promptIndex": prompt_index, "cardIds": card_ids}, func(st: Dictionary) -> bool:
		var v: Dictionary = st.view
		var choices: Array = st.temp.get("choices", []) if st.temp.get("choices") is Array else []
		if v.get("phase") != "pitch" or v.get("czarId") != Auth.my_id() or prompt_index < 0 or prompt_index >= choices.size() or not (v.get("temperature") is Dictionary):
			return false
		var cards := []
		for id in card_ids:
			var i := (st.hand as Array).find_custom(func(c): return c.id == id)
			if i < 0:
				return false
			cards.append(st.hand[i])
		st.hand = (st.hand as Array).filter(func(c): return not card_ids.has(c.id))
		v.prompt = choices[prompt_index]
		v.phase = "predict"
		v.deadline = null  # the server sets the timer
		v.temperature.line = {"prompt": choices[prompt_index], "cards": cards}
		st.temp = {"predicted": null, "reacted": null}
		return true)


func predict(reaction: String) -> void:
	await _optimistic("predict", {"reaction": reaction}, func(st: Dictionary) -> bool:
		var t = st.view.get("temperature")
		if st.view.get("phase") != "predict" or not (t is Dictionary) or st.temp.get("predicted") == reaction:
			return false
		st.temp.predicted = reaction
		var ids: Array = t.get("predicted", [])
		if not ids.has(Auth.my_id()):
			t.predicted = ids + [Auth.my_id()]
		return true)


func tap(reaction: String) -> void:
	await _optimistic("tap", {"reaction": reaction}, func(st: Dictionary) -> bool:
		var t = st.view.get("temperature")
		if st.view.get("phase") != "react" or not (t is Dictionary) or st.temp.get("reacted") == reaction:
			return false
		st.temp.reacted = reaction
		var ids: Array = t.get("reacted", [])
		if not ids.has(Auth.my_id()):
			t.reacted = ids + [Auth.my_id()]
		return true)


## Lobby settings show at once.
func set_settings(patch: Dictionary) -> void:
	await _optimistic("settings", patch, func(st: Dictionary) -> bool:
		var s: Dictionary = st.view.get("settings", {})
		var changed := false
		for k in patch:
			if k == "isPublic":
				continue  # the room's listing, not a game rule: the server answers for it
			if s.get(k) != patch[k]:
				s[k] = patch[k]
				changed = true
		st.view.settings = s
		return changed)


func share_pack(p: Dictionary) -> void:
	await _optimistic("share", {"packId": p.id}, func(st: Dictionary) -> bool:
		var ids: Array = st.view.get("settings", {}).get("packIds", [])
		if ids.has(p.id):
			return false
		ids.append(p.id)
		var mine := me()
		var shared: Array = st.view.get("sharedPacks", [])
		shared.append({"id": p.id, "name": p.get("name", ""), "nsfw": p.get("nsfw", false),
			"promptCount": p.get("promptCount", 0), "responseCount": p.get("responseCount", 0),
			"isPublic": p.get("isPublic", false), "sharedBy": Auth.my_id(), "sharedByName": mine.get("name", "")})
		st.view.sharedPacks = shared
		return true)


func unshare_pack(pack_id: String) -> void:
	await _optimistic("unshare", {"packId": pack_id}, func(st: Dictionary) -> bool:
		var s: Dictionary = st.view.get("settings", {})
		var ids: Array = s.get("packIds", [])
		if not ids.has(pack_id):
			return false
		s.packIds = ids.filter(func(x): return x != pack_id)
		st.view.sharedPacks = (st.view.get("sharedPacks", []) as Array).filter(func(x): return x.id != pack_id)
		return true)


func chat(text: String) -> void:
	await run("say", {"text": text})


## Host ends the game for everyone: nobody wins.
func end_game() -> bool:
	return await run("end")


func rematch() -> void:
	var me_id := Auth.my_id()
	var want := [null]  # fixed on the first run, so a re-run can't toggle it back
	await _optimistic("rematch", {}, func(st: Dictionary) -> bool:
		var votes = st.view.get("rematch")
		if not (votes is Array):
			return false
		if want[0] == null:
			want[0] = not votes.has(me_id)
		if votes.has(me_id) == want[0]:
			return false  # already there
		st.view.rematch = votes + [me_id] if want[0] else votes.filter(func(id): return id != me_id)
		return true)


## Puts a reaction on a played card, or takes it off (same emoji again, or null).
func react(index: int, emoji: Variant) -> void:
	var me_id := Auth.my_id()
	var want := [false, null]  # [decided, emoji]: fixed on the first run
	await _optimistic("react", {"index": index, "emoji": emoji}, func(st: Dictionary) -> bool:
		var subs: Array = st.view.get("submissions", [])
		if index < 0 or index >= subs.size() or not (subs[index].get("reactions") is Dictionary):
			return false
		var r: Dictionary = subs[index].reactions
		var had: Variant = null
		for e in r.keys():
			if (r[e] as Array).has(me_id):
				had = e
		if not want[0]:
			want[0] = true
			want[1] = emoji if emoji != null and emoji != had else null
		if had == want[1]:
			return false  # already there
		for e in r.keys():
			r[e] = (r[e] as Array).filter(func(id): return id != me_id)
			if (r[e] as Array).is_empty():
				r.erase(e)
		if want[1] != null:
			r[want[1]] = (r.get(want[1], []) as Array) + [me_id]
		return true)


## This round's favourite (one per player): +1 Card Point for whoever played it. Again to take it back.
func favourite(index: int) -> void:
	var me_id := Auth.my_id()
	var want := [null]  # fixed on the first run
	await _optimistic("favourite", {"index": index}, func(st: Dictionary) -> bool:
		var subs: Array = st.view.get("submissions", [])
		if index < 0 or index >= subs.size() or not (subs[index].get("favouritedBy") is Array):
			return false
		if want[0] == null:
			want[0] = not (subs[index].favouritedBy as Array).has(me_id)
		if (subs[index].favouritedBy as Array).has(me_id) == want[0]:
			return false  # already there
		for s in subs:
			if s.get("favouritedBy") is Array:
				s.favouritedBy = (s.favouritedBy as Array).filter(func(id): return id != me_id)
		if want[0]:
			subs[index].favouritedBy = (subs[index].favouritedBy as Array) + [me_id]
		return true)


## Reports a player-written card (reason: free text, up to 200 characters).
func report(text: String, reason: String) -> void:
	await run("report", {"text": text, "reason": reason})


## A quick table emote.
func emote(e: String) -> void:
	await run("emote", {"emote": e})


## A table effect paid for with Card Points.
func effect(e: String) -> void:
	await run("effect", {"effect": e})


## Chaos: {draft: perk}, {use: perk, card?, target?, amount?}, {puppet: cardId} or {buy: true}.
## Not shown ahead of the server: a perk can land as the phase turns.
func perk(req: Dictionary) -> bool:
	return await run("perk", req)


## Chaos: your ballot in a vote window (an index into the vote's options).
func ballot(option: int) -> bool:
	return await run("ballot", {"option": option})


## A Card Points purchase: "swap", "double" or "blank" (text = the blank card's words).
func buy(item: String, text := "") -> void:
	await run("buy", {"item": item, "text": text})


## Plays a soundboard clip at the table (a Freesound clip by id, or one from a sound pack).
func sound(id: int, clip := false) -> bool:
	return await run("sound", {"clip": id} if clip else {"id": id})


## The host's room music: a music pack.
func room_music_pack(pack_id: String) -> bool:
	return await run("music", {"pack": pack_id})


## Clears the room's music (back to the built-in music).
func clear_room_music() -> bool:
	return await run("music", {"input": ""})


## Shows an action's result at once, then confirms it with the server. `predict` edits a copy of
## {view, hand, submitted} and returns false when it can't apply or the state already has it
## (it re-runs on every newer snapshot until ours is confirmed). If the server refuses, the old state returns.
func _optimistic(action: String, body: Variant, predict: Callable) -> bool:
	if watching:
		return false
	if view.is_empty() or _pending_base >= 0:
		return await run(action, body)
	var before := {"view": view, "hand": hand, "submitted": submitted, "temp": temp}
	var next := _copy_state(view, hand, submitted, temp)
	if not predict.call(next):
		return await run(action, body)  # couldn't predict: just wait for the server
	var id := room_id
	_pending_base = int(view.get("version", -1))
	_pending_predict = predict
	view = next.view
	hand = next.hand
	submitted = next.submitted
	temp = next.temp
	updated.emit()
	var ok := await run(action, body)
	if id != room_id:
		return ok
	_pending_base = -1
	_pending_predict = Callable()
	# only roll back if nothing newer has arrived in the meantime
	if not ok and int(view.get("version", -1)) == int(before.view.get("version", -1)):
		view = before.view
		hand = before.hand
		submitted = before.submitted
		temp = before.temp
		updated.emit()
	return ok


static func _copy_state(v: Dictionary, h: Array, s: Array, t: Dictionary = {}) -> Dictionary:
	return {"view": v.duplicate(true), "hand": h.duplicate(), "submitted": s.duplicate(), "temp": t.duplicate(true)}


## Your Room Temperature picks, kept across a live update (which doesn't carry them).
func _carry_temp(next: Dictionary) -> Dictionary:
	if not (next.get("temperature") is Dictionary):
		return {}
	if temp.is_empty() or int(view.get("round", -1)) != int(next.get("round", -2)):
		return {"predicted": null, "reacted": null}
	var out := {"predicted": temp.get("predicted"), "reacted": temp.get("reacted")}
	if next.get("phase") == "pitch" and temp.get("choices") is Array:
		out.choices = temp.choices
	return out


## Any room action; the reply is the new snapshot.
func run(action: String, body: Variant = {}) -> bool:
	if not in_room():
		return false
	var id := room_id
	_last_request = Time.get_ticks_msec()
	var r := await Api.post("/rooms/%s/%s" % [id, action], body)
	if id != room_id:
		return false  # left (or moved rooms) meanwhile
	if r.ok:
		_online()
		_apply(r.data)
		return true
	if r.status == 0:
		connection = "reconnecting"
		updated.emit()
	elif r.status == 403 or r.status == 404:
		_kicked(r.error)
	else:
		_poll()
		failed.emit(r.error)
	return false


func _process(_delta: float) -> void:
	if not in_room() or _busy:
		return
	var now := Time.get_ticks_msec()
	var next_timer = view.get("nextTimerAt")
	var due: bool = next_timer != null and Api.server_now() >= float(next_timer) + 250 and now - _last_tick > 1200
	var heartbeat := now - _last_request > HEARTBEAT_MS
	if (due or heartbeat) and connection != "reconnecting":
		_last_tick = now
		_busy = true
		await run("tick")
		_busy = false
	elif now - _last_request > POLL_MS and not (_live and _live.is_live()):
		_poll()


## A snapshot now, even while something else is in flight (the spotlight's prompts).
func _poll_now() -> void:
	var id := room_id
	var r := await Api.get_json("/rooms/" + id)
	if id != room_id:
		return
	if r.ok:
		_apply(r.data)
	else:
		_choices_for = -1


func _poll() -> void:
	if _busy:
		return
	_busy = true
	_last_request = Time.get_ticks_msec()
	var id := room_id
	var r := await Api.get_json("/rooms/" + id)
	_busy = false
	if id != room_id:
		return
	if r.ok:
		_online()
		_apply(r.data)
	elif r.status == 0:
		if connection != "reconnecting":
			connection = "reconnecting"
			updated.emit()
	elif r.status == 403 or r.status == 404:
		_kicked(r.error)


func _apply(snap: Dictionary) -> void:
	var next: Dictionary = snap.get("view", {})
	if next.is_empty():
		return
	var version := int(next.get("version", 0))
	var cur_version := int(view.get("version", -1))
	if version < cur_version:
		return  # stale
	if _pending_base >= 0 and version <= _pending_base:
		return  # from before our move, which is already showing
	var t: Dictionary = (snap.temp if snap.temp is Dictionary else {}) if snap.has("temp") else _carry_temp(next)
	# your perks come with snapshots only: the live feed keeps the last ones
	var c: Dictionary = (snap.chaos if snap.chaos is Dictionary else {}) if snap.has("chaos") else (chaos if next.get("chaos") is Dictionary else {})
	# heartbeats and polls usually bring what we already have: nothing to redraw
	if version == cur_version and _pending_base < 0 and (not snap.has("temp") or t == temp) and (not snap.has("chaos") or c == chaos):
		return
	var st := {"view": next, "hand": snap.get("hand", []), "submitted": snap.get("submitted", []), "temp": t}
	if _pending_predict.is_valid():
		# someone else's move landed before ours was confirmed: keep showing ours on top of it
		var mine := _copy_state(st.view, st.hand, st.submitted, st.temp)
		if _pending_predict.call(mine):
			st = mine
	view = st.view
	hand = st.hand
	submitted = st.submitted
	temp = st.temp
	chaos = c
	_refetch_chaos(snap.has("chaos"))
	updated.emit()
	# in the spotlight: your three prompts are private, so they come with a snapshot
	if is_temperature() and phase() == "pitch" and is_judge() and not (temp.get("choices") is Array and not (temp.choices as Array).is_empty()) and _choices_for != int(view.get("round", 0)):
		_choices_for = int(view.get("round", 0))
		_poll_now()


## The live feed can't say that your own perks changed (a draft opened, a peek, a vote you're in):
## when the table shows something they depend on has moved, ask for a snapshot.
func _refetch_chaos(fresh: bool) -> void:
	var cv := chaos_view()
	if cv.is_empty() or watching:
		_chaos_key = ""
		return
	var me_id := Auth.my_id()
	var feed: Array = cv.get("feed", []) if cv.get("feed") is Array else []
	var key := "%s|%s|%s|%s|%s|%s" % [view.get("round"), view.get("phase"), feed[-1].get("seq") if feed.size() else 0,
		(cv.get("held", {}) as Dictionary).get(me_id, 0), (cv.get("drafting", []) as Array).has(me_id), cv.get("vote") is Dictionary]
	if fresh or key == _chaos_key:
		_chaos_key = key
		return
	_chaos_key = key
	_poll_now()


func _online() -> void:
	if connection == "reconnecting":
		connection = "live" if _live and _live.is_live() else "polling"
		updated.emit()


func _start_live() -> void:
	_stop_live()
	var id := room_id
	_live = LiveQuery.new()
	add_child(_live)
	_live.changed.connect(func(row: Variant):
		if id != room_id:
			return
		if row == null:
			_poll()  # not a member any more, or the room's gone: the server says which
			return
		_online()
		_apply({"view": row.get("view", {}), "hand": row.get("cards") if row.get("cards") is Array else [], "submitted": row.get("submitted") if row.get("submitted") is Array else []}))
	_live.status.connect(func(s: String):
		if id != room_id or connection == "reconnecting":
			return
		var c := "live" if s == "live" else "polling"
		if c != connection:
			connection = c
			updated.emit())
	_live.start(func() -> Variant:
		var r := await Api.post("/rooms/%s/live" % id)
		if r.ok and r.data is Dictionary:
			return r.data.get("sealed")  # null: this server has no realtime
		return {}  # couldn't ask: try again shortly
	)


func _stop_live() -> void:
	if _live:
		_live.stop()
		_live.queue_free()
		_live = null


func _kicked(message: String) -> void:
	_reset()
	left.emit(message if message else "You're no longer in that room.")
