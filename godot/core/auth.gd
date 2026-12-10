extends Node
## Signing in: the same accounts as the web version. A long-lived session id is kept on this
## computer; short-lived tokens for each request are fetched from it as needed.

signal changed  ## status or the profile changed

enum Status { LOADING, SIGNED_OUT, SIGNED_IN }

const SESSION_FILE := "user://session.cfg"

var status := Status.LOADING
## The signed-in player's profile (the server's /me): name, avatar, photo, cardPoints, ...
var me: Dictionary = {}

var _session := ""
var _jwt := ""
var _jwt_exp := 0.0  # unix ms
var _refreshing := false


func _ready() -> void:
	TauriImport.run()
	Api.token_provider = _token
	var cfg := ConfigFile.new()
	if cfg.load(SESSION_FILE) == OK:
		_session = cfg.get_value("auth", "session", "")
	if OS.get_environment("RTR_TEST_USER"):
		_session = "test"  # the local test server signs us in from headers
	if _session:
		await refresh_me()
	else:
		_set_status(Status.SIGNED_OUT)


func signed_in() -> bool:
	return status == Status.SIGNED_IN


func my_id() -> String:
	return str(me.get("id", ""))


func sign_in(email: String, password: String) -> String:
	var r := await Api.request("POST", "/auth/sign-in", {"email": email.strip_edges(), "password": password}, false)
	return await _finish(r)


func sign_up(email: String, password: String, name: String) -> String:
	var r := await Api.request("POST", "/auth/sign-up", {"email": email.strip_edges(), "password": password, "name": name.strip_edges()}, false)
	return await _finish(r)


func sign_out() -> void:
	if _session and _session != "test":
		Api.request("POST", "/auth/sign-out", {"session": _session}, false)
	_session = ""
	_jwt = ""
	me = {}
	_save()
	_set_status(Status.SIGNED_OUT)


## Reloads the profile; signs out if the session is no longer valid.
func refresh_me() -> void:
	var r := await Api.get_json("/me")
	if r.ok:
		me = r.data
		_set_status(Status.SIGNED_IN)
	elif r.status == 401:
		sign_out()
	elif status == Status.LOADING:
		# offline at start: keep the session, show the sign-in screen's error state
		_set_status(Status.SIGNED_OUT)


## Returns "" on success, or a message for the player.
func _finish(r: Api.Result) -> String:
	if not r.ok:
		return r.error
	_session = str(r.data.get("session", ""))
	_jwt = str(r.data.get("jwt", ""))
	_jwt_exp = _decode_exp(_jwt)
	_save()
	await refresh_me()
	return "" if signed_in() else "Signed in, but couldn't load your profile. Try again."


func _token() -> String:
	if not _session or _session == "test":
		return "test" if _session == "test" else ""
	if _jwt and _jwt_exp - Api.server_now() > 60_000:
		return _jwt
	while _refreshing:
		await get_tree().process_frame
	if _jwt and _jwt_exp - Api.server_now() > 60_000:
		return _jwt
	_refreshing = true
	var r := await Api.request("POST", "/auth/token", {"session": _session}, false)
	_refreshing = false
	if r.ok:
		_jwt = str(r.data.get("jwt", ""))
		_jwt_exp = _decode_exp(_jwt)
		return _jwt
	if r.status == 401:
		sign_out()
	return ""


func _decode_exp(token: String) -> float:
	var parts := token.split(".")
	if parts.size() < 2:
		return Api.server_now() + 5 * 60_000
	var b64 := parts[1].replace("-", "+").replace("_", "/")
	while b64.length() % 4:
		b64 += "="
	var payload = JSON.parse_string(Marshalls.base64_to_utf8(b64))
	if payload is Dictionary and payload.has("exp"):
		return float(payload.exp) * 1000.0
	return Api.server_now() + 5 * 60_000


func _save() -> void:
	if _session == "test":
		return
	var cfg := ConfigFile.new()
	cfg.set_value("auth", "session", _session)
	cfg.save(SESSION_FILE)


func _set_status(s: Status) -> void:
	status = s
	changed.emit()
