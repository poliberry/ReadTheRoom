class_name LiveQuery
extends Node
## A live query over Neon Realtime (the web's @neon/realtime/client): the server seals a query,
## this subscribes to it over a WebSocket and hands over the result each time it changes.
##
## Only what this game's queries need: one row each (the room's view plus our hand). Every change
## carries whole rows, and the row's "version" lets the caller ignore anything older than what it
## shows, so ticks are applied as they commit rather than reconciled against MVCC snapshots. When
## anything looks off (a hole in the ticks, an error, a dropped connection) it subscribes afresh;
## the caller polls meanwhile.
##
## Add it to the tree, then start(). Signals:
##   changed(row)   the result: the row as a Dictionary (column name -> value), or null when the
##                  query returns nothing (not a member any more, or the room has gone)
##   status(s)      "connecting", "live" or "error"

signal changed(row: Variant)
signal status(s: String)

const SUBPROTOCOL := "neon.realtime.v3"
## seals expire after about a minute (RTR_LIVE_RENEW_MS: tests renew sooner)
var RENEW_MS := int(OS.get_environment("RTR_LIVE_RENEW_MS")) if OS.get_environment("RTR_LIVE_RENEW_MS") else 40000
const IDLE_PING_MS := 20000  ## quiet this long: ping the proxy
const PING_TIMEOUT_MS := 10000  ## and give up if it doesn't answer
const RETRY_MS := 3000

static var _url := ""  ## the realtime proxy's WebSocket URL ("" = not looked up, "-" = none)

var _seal: Callable  ## async () -> the sealed query (a Dictionary with "capability"), or null
var _ws: WebSocketPeer
var _state := "idle"  # idle | connecting | open | ready | live | error | stopped
var _live_id := ""
var _epoch := ""
var _columns: Array = []  ## [{name, type_oid, codec}]
var _rows := {}  ## row_key -> values
var _baseline := {}  ## the baseline being received: attempt, scope, rows, held (ticks meanwhile)
var _bodies := {}  ## publication_id -> bodies waiting for their commit
var _holding := false  ## a tick has a hole: ignore ticks until the round that fills it
var _last_in := 0
var _ping_sent := 0
var _renew_at := 0
var _retry_at := 0
var _request := 0
var _shown := false


## Starts (or restarts) the subscription. `seal` fetches a fresh sealed query from the game server.
func start(seal: Callable) -> void:
	_seal = seal
	_connect()


func stop() -> void:
	_state = "stopped"
	if _ws:
		if _live_id and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_send({"type": "unsubscribe", "live_id": _live_id})
		_ws.close(1000, "done")
	_ws = null


func is_live() -> bool:
	return _state == "live"


## The realtime proxy's URL, from the game server's /config ("" when it has none).
static func url() -> String:
	if _url == "":
		var r: Api.Result = await Api.get_json("/config", false)
		if r.ok and r.data is Dictionary and r.data.get("realtimeUrl"):
			_url = str(r.data.realtimeUrl).replace("https://", "wss://").replace("http://", "ws://")
		elif r.ok:
			_url = "-"
		else:
			return ""  # couldn't ask: try again next time
	return "" if _url == "-" else _url


func _connect() -> void:
	if _state == "stopped":
		return
	_reset_session()
	_set_state("connecting")
	var u: String = await url()
	if _state == "stopped":
		return
	if u == "":
		_fail(30000)  # no realtime here (or the server is unreachable): polling covers it
		return
	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray([SUBPROTOCOL])
	_ws.inbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 4096
	if _ws.connect_to_url(u) != OK:
		_fail()
		return
	_last_in = Time.get_ticks_msec()


func _reset_session() -> void:
	if _ws:
		_ws.close()
	_ws = null
	_live_id = ""
	_epoch = ""
	_columns = []
	_baseline = {}
	_bodies = {}
	_holding = false
	_ping_sent = 0
	_retry_at = 0


func _set_state(s: String) -> void:
	_state = s
	status.emit("live" if s == "live" else ("error" if s == "error" else "connecting"))


## Drops the connection and tries again a little later, with a fresh seal.
func _fail(after_ms := RETRY_MS) -> void:
	if _state == "stopped":
		return
	if _ws:
		_ws.close()
	_ws = null
	_set_state("error")
	_retry_at = Time.get_ticks_msec() + after_ms


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _state == "error" and _retry_at and now >= _retry_at:
		_retry_at = 0
		_connect()
		return
	if not _ws:
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if _state == "connecting":
				_state = "open"
			while _ws and _ws.get_available_packet_count() > 0:
				var pkt := _ws.get_packet()
				if not _ws.was_string_packet():
					_fail()
					return
				_last_in = now
				_ping_sent = 0
				_receive(pkt.get_string_from_utf8())
			if not _ws:
				return
			if _ping_sent and now - _ping_sent > PING_TIMEOUT_MS:
				_fail()
				return
			if not _ping_sent and now - _last_in > IDLE_PING_MS and _state in ["ready", "live"]:
				_ping_sent = now
				_send({"type": "ping", "token": "c%d" % now})
			if _live_id and _renew_at and now >= _renew_at:
				_renew_at = 0
				_renew()
		WebSocketPeer.STATE_CLOSED:
			_fail()
		WebSocketPeer.STATE_CONNECTING:
			if now - _last_in > 15000:
				_fail()


func _send(msg: Dictionary) -> void:
	if _ws and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(msg))


func _receive(text: String) -> void:
	var m = JSON.parse_string(text)
	if not (m is Dictionary) or not m.has("type"):
		_fail()
		return
	var type := str(m.type)
	if type == "ping":
		_send({"type": "pong", "token": m.get("token", "")})
		return
	if _state == "open":
		if type != "ready":
			_fail()
			return
		_set_state("ready")
		var meta := {"sdk": "godot", "release_line": "0.2", "version": str(ProjectSettings.get_setting("application/config/version", "0"))}
		_send({"type": "client_info", "metadata": JSON.stringify(meta)})
		_subscribe()
		return
	match type:
		"subscribed":
			if str(m.get("request_id")) != str(_request):
				return
			_live_id = str(m.live_id)
			_epoch = str(m.epoch)
			_columns = m.get("columns", [])
			_renew_at = Time.get_ticks_msec() + RENEW_MS
		"subscribe_rejected":
			_fail(maxi(RETRY_MS, int(m.get("retry_after_ms", 0))))
		"subscription_error":
			if str(m.get("live_id")) == _live_id:
				_fail(maxi(RETRY_MS, int(m.get("retry_after_ms", 0))))
		"connection_error":
			_fail()
		"renewed":
			_renew_at = Time.get_ticks_msec() + RENEW_MS
		"baseline_sync_start":
			if _ours(m):
				_baseline = {"attempt": str(m.baseline_sync_attempt), "scope": m.get("scope", {}), "rows": [], "held": []}
		"baseline_sync_batch":
			if _ours(m) and not _baseline.is_empty() and str(m.baseline_sync_attempt) == _baseline.attempt:
				_baseline.rows.append_array(m.get("rows", []))
		"baseline_sync_end":
			if _ours(m) and not _baseline.is_empty() and str(m.baseline_sync_attempt) == _baseline.attempt:
				_install_baseline()
		"keyed_results", "segments_pending", "reset_required":
			var pid := str(m.get("publication_id"))
			if not _bodies.has(pid):
				_bodies[pid] = []
			_bodies[pid].append(m)
		"commit":
			_commit(_bodies.get(str(m.get("publication_id")), []))
			_bodies.erase(str(m.get("publication_id")))
		# open, progress, pong, client_warning, unsubscribed: nothing to do


func _ours(m: Dictionary) -> bool:
	return _live_id != "" and str(m.get("live_id")) == _live_id and str(m.get("epoch")) == _epoch


func _subscribe() -> void:
	var sealed: Variant = await _seal.call()
	if not (sealed is Dictionary) or not sealed.get("capability"):
		_fail(30000 if sealed == null else RETRY_MS)  # null: the server has no realtime
		return
	if _state != "ready":
		return
	_request += 1
	_send({"type": "subscribe", "request_id": str(_request), "authorization": sealed.capability})


func _renew() -> void:
	var sealed: Variant = await _seal.call()
	if sealed is Dictionary and sealed.get("capability") and _live_id:
		_send({"type": "renew", "live_id": _live_id, "authorization": sealed.capability})
	else:
		_renew_at = Time.get_ticks_msec() + 5000  # try again soon; the seal still has a while


func _install_baseline() -> void:
	var scope: Dictionary = _baseline.scope
	if scope.get("kind") == "all":
		_rows = {}
	else:
		# a round: replace the segments it names
		var keys := {}
		var tags := {}
		for sel in scope.get("selectors", []):
			if sel.has("row_key"):
				keys[sel.row_key] = true
			if sel.has("segment_tag"):
				tags[sel.segment_tag] = true
		for k in _rows.keys():
			if keys.has(k) or tags.has(_rows[k].get("tag", "")):
				_rows.erase(k)
	for row in _baseline.rows:
		_rows[row.row_key] = {"values": row.get("values", []), "tag": row.get("segment_tag", "")}
	var held: Array = _baseline.held
	_baseline = {}
	_holding = false
	# ticks that committed while the baseline was coming in (the version check upstream drops
	# whatever the baseline already had)
	for changes in held:
		_apply_changes(changes)
	if _state != "live":
		_set_state("live")
	_emit()


func _commit(bodies: Array) -> void:
	var touched := false
	for b in bodies:
		for t in b.get("targets", []):
			if str(t.get("live_id")) != _live_id:
				continue
			match str(b.type):
				"reset_required":
					# a fresh baseline follows in a new epoch; keep showing what we have till then
					_epoch = str(t.get("epoch"))
					_holding = false
				"segments_pending":
					if str(t.get("epoch")) == _epoch:
						_holding = true  # the round that fills the hole brings these rows
				"keyed_results":
					if str(t.get("epoch")) != _epoch or _holding:
						continue
					if not _baseline.is_empty():
						_baseline.held.append(b.get("changes", []))
					else:
						_apply_changes(b.get("changes", []))
						touched = true
	if touched:
		_emit()


func _apply_changes(changes: Array) -> void:
	for c in changes:
		match str(c.get("op")):
			"upsert":
				var tag: String = c.get("segment_tag", _rows.get(c.row_key, {}).get("tag", ""))
				_rows[c.row_key] = {"values": c.get("values", []), "tag": tag}
			"remove":
				_rows.erase(c.get("row_key"))
			# "move" only orders rows; ours has one


func _emit() -> void:
	if _rows.is_empty():
		changed.emit(null)
		return
	changed.emit(_decode(_rows.values()[0]["values"]))


## One row's cells, as their Postgres types (the ones our queries use).
func _decode(values: Array) -> Dictionary:
	var out := {}
	for i in mini(values.size(), _columns.size()):
		var col: Dictionary = _columns[i]
		var v: Variant = values[i]
		if v is Dictionary and v.has("base64"):
			v = Marshalls.base64_to_raw(v.base64)
		elif v is String:
			match int(col.get("type_oid", 0)):
				114, 3802:  # json, jsonb
					v = JSON.parse_string(v)
				20, 21, 23:  # int8, int2, int4
					v = int(v)
				700, 701, 1700:  # float4, float8, numeric
					v = float(v)
				16:  # bool
					v = v == "t"
		out[str(col.get("name", i))] = v
	return out
