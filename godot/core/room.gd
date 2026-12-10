extends Node
## The online room this player is in: the latest snapshot from the server, and the actions they
## can take. Mirrors src/game/online.ts in the web version.
##
## Updates arrive by polling. Bot moves and deadlines only advance when some client calls /tick,
## so this also ticks when the server says a timer is due (and as a heartbeat).

signal updated  ## view, hand or submitted changed
signal left(reason: String)  ## the room ended for us; reason is "" when we chose to leave
signal failed(message: String)  ## an action was refused

const POLL_MS := 2000
const HEARTBEAT_MS := 15000

var room_id := ""
var code := ""
var is_public := false
## The server's PublicView (see shared/types.ts).
var view: Dictionary = {}
var hand: Array = []
var submitted: Array = []
var connection := "live"  # "live" | "reconnecting"
## The pause menu is open (the web's useUI paused). Only this player pauses: the game goes on.
var paused := false

var _last_request := 0
var _last_tick := 0
var _busy := false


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


# ---------------------------------------------------------------- entering and leaving


func create(public: bool, settings := {}) -> String:
	return _enter(await Api.post("/rooms", {"isPublic": public, "settings": settings}))


func join(room_code: String) -> String:
	return _enter(await Api.post("/rooms/join", {"code": room_code.strip_edges().to_upper()}))


func quick_match() -> String:
	return _enter(await Api.post("/rooms/quick"))


func rejoin(id: String) -> String:
	return _enter(await Api.post("/rooms/join", {"roomId": id}))


## Back after a crash or a lost connection (the web's App.tsx): straight into a game of ours
## that's still being played. A lobby or a finished game is left to the Home "Rejoin" button.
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
	return ""


func _reset() -> void:
	room_id = ""
	code = ""
	view = {}
	hand = []
	submitted = []
	connection = "live"
	paused = false


# ---------------------------------------------------------------- actions


func start() -> void:
	await run("start")


func add_bot() -> void:
	await run("bot")


func kick(player_id: String) -> void:
	await run("kick", {"playerId": player_id})


func submit(card_ids: Array) -> void:
	# show the move straight away; the server's answer replaces it
	var played := hand.filter(func(c): return card_ids.has(c.id))
	hand = hand.filter(func(c): return not card_ids.has(c.id))
	submitted = played
	for p in view.get("players", []):
		if p.id == Auth.my_id():
			p.submitted = true
	updated.emit()
	await run("submit", {"cardIds": card_ids})


func choose_prompt(index: int) -> void:
	await run("prompt", {"index": index})


func judge(index: int) -> void:
	await run("judge", {"index": index})


func set_settings(patch: Dictionary) -> void:
	await run("settings", patch)


func chat(text: String) -> void:
	await run("say", {"text": text})


## Votes for a rematch at game over, or takes the vote back. Once every person still here has
## voted, the next game starts.
func rematch() -> void:
	var votes = view.get("rematch")
	if votes is Array:
		# show the vote straight away; the server's answer replaces it
		var me_id := Auth.my_id()
		view.rematch = votes.filter(func(id): return id != me_id) if votes.has(me_id) else votes + [me_id]
		updated.emit()
	await run("rematch")


func i_voted_rematch() -> bool:
	return (view.get("rematch", []) as Array).has(Auth.my_id())


## Puts a reaction (one of the web's REACTIONS) on a played card, or takes it off (same emoji again, or null).
func react(index: int, emoji: Variant) -> void:
	var subs: Array = view.get("submissions", [])
	if index >= 0 and index < subs.size() and subs[index].get("reactions") is Dictionary:
		var r: Dictionary = subs[index].reactions
		var me_id := Auth.my_id()
		var had: Variant = null
		for e in r.keys():
			if (r[e] as Array).has(me_id):
				had = e
			r[e] = (r[e] as Array).filter(func(id): return id != me_id)
			if (r[e] as Array).is_empty():
				r.erase(e)
		if emoji != null and emoji != had:
			r[emoji] = (r.get(emoji, []) as Array) + [me_id]
		updated.emit()
	await run("react", {"index": index, "emoji": emoji})


## This round's favourite (one per player): +1 Card Point for whoever played it. Again to take it back.
func favourite(index: int) -> void:
	var subs: Array = view.get("submissions", [])
	if index >= 0 and index < subs.size() and subs[index].get("favouritedBy") is Array:
		var me_id := Auth.my_id()
		var want := not (subs[index].favouritedBy as Array).has(me_id)
		for s in subs:
			if s.get("favouritedBy") is Array:
				s.favouritedBy = (s.favouritedBy as Array).filter(func(id): return id != me_id)
		if want:
			subs[index].favouritedBy.append(me_id)
		updated.emit()
	await run("favourite", {"index": index})


## Reports a player-written card (reason: free text, up to 200 characters).
func report(text: String, reason: String) -> void:
	await run("report", {"text": text, "reason": reason})


## A quick table emote (shared/types.ts EMOTES).
func emote(e: String) -> void:
	await run("emote", {"emote": e})


## A table effect paid for with Card Points (shared/types.ts EFFECTS).
func effect(e: String) -> void:
	await run("effect", {"effect": e})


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


## Any room action; the reply is the new snapshot.
func run(action: String, body: Variant = {}) -> bool:
	if not in_room():
		return false
	_last_request = Time.get_ticks_msec()
	var r := await Api.post("/rooms/%s/%s" % [room_id, action], body)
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
		# undo any optimistic change by reloading
		_poll()
		failed.emit(r.error)
	return false


# ---------------------------------------------------------------- staying in sync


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
	elif now - _last_request > POLL_MS:
		_poll()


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
	var cur_version := int(view.get("version", -1))
	if int(next.get("version", 0)) < cur_version:
		return  # stale
	view = next
	hand = snap.get("hand", [])
	submitted = snap.get("submitted", [])
	updated.emit()


func _online() -> void:
	if connection == "reconnecting":
		connection = "live"
		updated.emit()


func _kicked(message: String) -> void:
	_reset()
	left.emit(message if message else "You're no longer in that room.")
