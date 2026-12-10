extends Node
## Discord Rich Presence, and its "Join" button (autoload `Discord`). Ports the desktop app's
## src-tauri/src/discord.rs (Discord's local IPC protocol, the `discord-<client id>://` launch link)
## and src/lib/discord.ts (what to show).
##
## Shows what you're doing ("Online · Round 4", "Judging", "In the lobby 3/8") with an elapsed
## timer. In an online room (with "Discord join button" on) the room code is the join secret:
## Discord shows friends a "Join" button and hands the code only to the game of whoever clicks it.
##
## All the talking to Discord happens on its own thread, so a missing or slow Discord never stalls
## the game. While Discord isn't running, the latest presence is kept and retried every few
## seconds. Without a client ID (project setting rtr/discord/client_id, or the
## RTR_DISCORD_CLIENT_ID environment variable) everything here is a no-op.

## A friend's "Join" (or a launch from Discord) handed us this room code.
signal join_requested(code: String)

const SETTING := "rtr/discord/client_id"
## Images are served from the repo (assets/discord), so nothing has to be uploaded to the Discord
## Developer Portal. Badges show as the small circle on the corner of the logo.
const ART := "https://raw.githubusercontent.com/poliberry/ReadTheRoom/main/assets/discord"
const LOGO := ART + "/logo.png"
const DOWNLOAD := "https://github.com/poliberry/ReadTheRoom/releases/latest"
const RETRY_MS := 8000
## How often to check for join requests in sync mode (Windows).
const POLL_MS := 2000
## How long to wait for Discord's answer to the handshake (Unix; Windows reads block).
const READY_TIMEOUT_MS := 5000

## The Discord application ID; "" disables everything.
var client_id := ""
## The room "Play vs bots" made. Every Godot game runs on the server, so this is how a bots game is
## told apart from an online one (the web's ctl.mode); home sets it.
var bots_room_id := ""
## The room code from the last join request, kept until we're signed in (discord_take_join).
var pending_join := ""
## The game was started by Discord (a `discord-<id>://` argument).
var launched_by_discord := false

var _session_start := 0
var _game_start := 0  # 0 = not in a game
var _last := ""  # the presence last sent, as JSON
var _timer: Timer
var _asked_sign_in := ""

# shared with the IPC thread, under _mutex
var _mutex := Mutex.new()
var _stop := false
var _changed := false
var _want: Variant = null  # the activity to show (Discord's JSON shape), or null to clear

# the IPC thread's own
var _thread: Thread
var _pipe: Pipe
var _nonce := 0
var _sync := false
var _register := false


func _ready() -> void:
	client_id = str(ProjectSettings.get_setting(SETTING, "")).strip_edges()
	var env := OS.get_environment("RTR_DISCORD_CLIENT_ID").strip_edges()
	if env:
		client_id = env
	if client_id and not _digits(client_id):
		push_warning("discord: the client ID should be the application's numeric ID")
		client_id = ""
	if not available():
		set_process(false)
		return
	_session_start = _now()
	_read_launch_args()
	_sync = OS.get_name() == "Windows" or OS.has_environment("RTR_DISCORD_SYNC_READS")
	# a dev build runs the editor binary: don't make that Discord's way of starting the game
	_register = OS.has_feature("template") or OS.get_environment("RTR_DISCORD_REGISTER") == "1"
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_push)
	add_child(_timer)
	Room.updated.connect(_schedule)
	Room.left.connect(func(_reason): _schedule())
	Nav.changed.connect(_schedule)
	Prefs.changed.connect(func(_key): _schedule())
	Auth.changed.connect(_schedule)
	Auth.changed.connect(_try_join)
	_thread = Thread.new()
	_thread.start(_run)
	_push()
	_try_join()


## This build has a Discord application ID (the settings show the Discord switches only then).
func available() -> bool:
	return client_id != ""


func _exit_tree() -> void:
	if not _thread:
		return
	_mutex.lock()
	_stop = true
	_mutex.unlock()
	# give it time to clear the presence and say goodbye; never hang the exit on a stuck Discord
	var end := Time.get_ticks_msec() + 2000
	while _thread.is_alive() and Time.get_ticks_msec() < end:
		OS.delay_msec(10)
	if not _thread.is_alive():
		_thread.wait_to_finish()


# ---------------------------------------------------------------- what to show (discord.ts)


## The web's current(): what Discord should show right now. Field names as discord.rs's Presence.
func current() -> Dictionary:
	var base := {"large_image": LOGO, "large_text": "Read The Room", "button": ["Get the game", DOWNLOAD]}
	var view: Dictionary = Room.view
	if not Room.in_room() or view.is_empty():
		_game_start = 0
		var page := Nav.page
		var details := "Writing a card pack" if page == "editor" else "Browsing card packs" if page == "packs" else "Looking for a game" if page == "rooms" else "In the menus"
		return _with(base, {"details": details, "start": _session_start})

	var online := Room.room_id != bots_room_id
	var players: Array = view.get("players", [])
	var settings: Dictionary = view.get("settings", {})
	var max_players := int(settings.get("maxPlayers", 0))
	var humans := players.size()
	var party: Variant = [humans, max_players] if online else null
	var where := "Online" if online else "Vs bots"
	var joinable := {}
	if online and Room.code != "" and Prefs.get_value("discordJoin") and humans < max_players:
		joinable = {"party_id": Room.room_id, "join_secret": Room.code}
	var me_id := Auth.my_id()
	var me := Room.me()

	if str(view.get("phase", "")) == "lobby":
		_game_start = 0
		return _with(base, _badge("lobby", "In the lobby"), joinable, {"details": "In the lobby", "state": "Waiting for players" if online else "Setting up a game", "party": party, "start": _session_start})

	if not _game_start:
		_game_start = _now()
	var score: Variant = null
	if not me.is_empty():
		score = "%d/%d points" % [int(me.get("score", 0)), int(settings.get("pointsToWin", 0))]

	if str(view.get("phase", "")) == "gameOver":
		var won: bool = view.get("gameWinnerId") == me_id
		var place := _ranked(players).find(me_id) + 1
		var state := "Won the game" if won else "Finished " + _ordinal(place) if place > 0 else "Game over"
		return _with(base, _badge("winner", "Winner") if won else {}, joinable, {"details": where + " · Game over", "state": state, "party": party, "start": _game_start})

	var judging: bool = view.get("czarId") == me_id
	var badge := _badge("judging", "Judging") if judging else _badge("playing", "Playing online") if online else _badge("bots", "Playing vs bots")
	var state: Variant = "Judging" if judging else score
	return _with(base, badge, joinable, {"details": "%s · Round %d" % [where, int(view.get("round", 0))], "state": state, "party": party, "start": _game_start})


## discord.rs's activity(): the presence in Discord's SET_ACTIVITY shape.
static func activity(p: Dictionary) -> Dictionary:
	var a := {"details": p.details, "instance": false}
	if p.get("state") != null:
		a.state = p.state
	if p.get("start") != null:
		a.timestamps = {"start": int(p.start)}
	var party := {}
	if p.get("party_id") != null:
		party.id = p.party_id
		party.privacy = 1
	if p.get("party") != null:
		party.size = [int(p.party[0]), int(p.party[1])]
	if not party.is_empty():
		a.party = party
	var assets := {}
	for k in ["large_image", "large_text", "small_image", "small_text"]:
		if p.get(k) != null:
			assets[k] = p[k]
	if not assets.is_empty():
		a.assets = assets
	# Discord doesn't allow custom buttons together with a join secret.
	if p.get("join_secret") != null and p.get("party_id") != null:
		a.secrets = {"join": p.join_secret}
	elif p.get("button") != null:
		a.buttons = [{"label": p.button[0], "url": p.button[1]}]
	return a


## Throttled like the web: a second after the last change.
func _schedule() -> void:
	_timer.start(1.0)


## Sends the presence to the IPC thread, only when it changed.
func _push() -> void:
	var p: Variant = current() if Prefs.get_value("discordPresence") else null
	var key := JSON.stringify(p)
	if key == _last:
		return
	_last = key
	_mutex.lock()
	_want = activity(p) if p != null else null
	_changed = true
	_mutex.unlock()


func _badge(name: String, text: String) -> Dictionary:
	return {"small_image": "%s/badge-%s.png" % [ART, name], "small_text": text}


func _with(a: Dictionary, b: Dictionary, c := {}, d := {}) -> Dictionary:
	var out := a.duplicate()
	for part in [b, c, d]:
		out.merge(part, true)
	return out


## Player ids, highest score first (a stable sort, like the web's).
func _ranked(players: Array) -> Array:
	var order := range(players.size())
	order.sort_custom(func(i, j):
		var si := float(players[i].get("score", 0))
		var sj := float(players[j].get("score", 0))
		return si > sj or (si == sj and i < j))
	return order.map(func(i): return players[i].get("id"))


static func _ordinal(n: int) -> String:
	var s := ["th", "st", "nd", "rd"]
	var v := n % 100
	var i := (v - 20) % 10
	if i >= 0 and i < s.size():
		return str(n) + s[i]
	return str(n) + (s[v] if v < s.size() else s[0])


static func _now() -> int:
	return int(Time.get_unix_time_from_system())


static func _digits(s: String) -> bool:
	if s.is_empty():
		return false
	for c in s:
		if c < "0" or c > "9":
			return false
	return true


# ---------------------------------------------------------------- joining


## A friend clicked "Join": Discord hands us the secret we published (the room code). Joins once
## signed in; until then the code waits (when Discord starts the game, it arrives before sign-in).
func _on_join(secret: String) -> void:
	var code := ""
	for c in secret.to_upper():
		if (c >= "A" and c <= "Z") or (c >= "0" and c <= "9"):
			code += c
	if code == "":
		return
	print("discord: join request for room ", code)
	pending_join = code
	join_requested.emit(code)
	_try_join()


func _try_join() -> void:
	if pending_join == "" or Auth.status == Auth.Status.LOADING:
		return
	if not Auth.signed_in() or Auth.my_id() == "":
		if _asked_sign_in != pending_join:
			_asked_sign_in = pending_join
			UI.toast_main(self, "Sign in to join game %s." % pending_join)
		return
	var code := pending_join
	pending_join = ""
	if Room.in_room() and Room.code == code:
		return
	var err: String = await Room.join(code)
	if err:
		UI.toast_main(self, err, true)


## Discord starts the game with `discord-<id>://` (Linux and Windows: an argument; macOS: Godot
## turns the URL into --uri="..."). The join itself then comes over IPC, as for a running game.
func _read_launch_args() -> void:
	var scheme := "discord-%s://" % client_id
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		var url: String = arg.trim_prefix("--uri=").trim_prefix("\"").trim_suffix("\"")
		if not url.to_lower().begins_with(scheme):
			continue
		launched_by_discord = true
		print("discord: started by Discord")
		# not something Discord sends today, but take a secret if a link ever carries one
		var q := url.find("?")
		if q != -1:
			for pair in url.substr(q + 1).split("&"):
				var kv: PackedStringArray = pair.split("=", true, 1)
				if kv.size() == 2 and kv[0] in ["secret", "join"]:
					_on_join.call_deferred(kv[1].uri_decode())


# ---------------------------------------------------------------- the IPC thread (discord.rs)
# Frames: little-endian u32 opcode, u32 length, then JSON. 0 = handshake, 1 = frame, 2 = close,
# 3 = ping, 4 = pong.
#
# Windows named pipes (opened through FileAccess, i.e. C stdio) can't be polled for waiting
# bytes, so there reads happen only right after our own commands (Discord answers each one), and a
# SUBSCRIBE every couple of seconds while connected picks up a join sent to this game. Elsewhere
# the socket is read without blocking as data comes.


## Keeps Discord showing what we were last asked to show.
func _run() -> void:
	if _register:
		_register_launcher()
	var dirty := true  # connect straight away: a friend's join can be waiting for us
	var next_try := 0
	var last_poll := 0
	while true:
		_mutex.lock()
		var stop := _stop
		var want: Variant = null
		var changed := _changed
		if changed:
			want = _want
			_changed = false
		_mutex.unlock()
		if stop:
			break
		if changed:
			_w_wanted = want
			dirty = true
		var now := Time.get_ticks_msec()
		if _pipe and not _pipe.sync:
			if not _read_events():
				_drop("Discord closed the connection")
				dirty = true
				next_try = now
		elif _pipe and not dirty and now - last_poll >= POLL_MS:
			last_poll = now
			if not _call(_command("SUBSCRIBE", {}, "ACTIVITY_JOIN")):
				_drop("lost Discord")
				dirty = true
				next_try = now
		if dirty and (_pipe or now >= next_try):
			if not _pipe:
				_pipe = _connect()
			if not _pipe:
				next_try = now + RETRY_MS  # Discord isn't running: retry later
			elif _call(_command("SET_ACTIVITY", {"pid": OS.get_process_id(), "activity": _w_wanted})):
				dirty = false
				last_poll = Time.get_ticks_msec()
			else:
				_drop("Discord was closed or restarted")
				next_try = now + RETRY_MS
		OS.delay_msec(50)
	if _pipe:
		_call(_command("SET_ACTIVITY", {"pid": OS.get_process_id(), "activity": null}))
		_pipe.write_frame(2, {})
		_pipe.close()
		_pipe = null


var _w_wanted: Variant = null


## Connect, say hello, and subscribe to join requests.
func _connect() -> Pipe:
	var pipe := Pipe.open(_sync)
	if not pipe:
		return null
	if not pipe.write_frame(0, {"v": 1, "client_id": client_id}):
		pipe.close()
		return null
	var ready := pipe.read_frame(READY_TIMEOUT_MS)  # READY (or an error)
	if ready.size() < 2 or not ready[1] is Dictionary or ready[1].get("evt") != "READY":
		if ready.size() == 2 and ready[1] is Dictionary and ready[1].has("message"):
			print("discord: handshake refused: ", ready[1].message)
		pipe.close()
		return null
	_pipe = pipe
	if not _call(_command("SUBSCRIBE", {}, "ACTIVITY_JOIN")):
		pipe.close()
		_pipe = null
		return null
	print("discord: connected to ", pipe.name)
	return pipe


func _drop(why: String) -> void:
	print("discord: ", why)
	if _pipe:
		_pipe.close()
	_pipe = null


func _command(cmd: String, args: Dictionary, evt := "") -> Dictionary:
	_nonce += 1
	var v := {"cmd": cmd, "args": args, "nonce": "rtr-%d" % _nonce}
	if evt:
		v.evt = evt
	return v


## Send a command. In sync mode, also read until Discord's answer to it (handling any events first).
func _call(msg: Dictionary) -> bool:
	if not _pipe or not _pipe.write_frame(1, msg):
		return false
	if not _pipe.sync:
		return true
	while true:
		var f := _pipe.read_frame(10000)
		if f.is_empty() or f[0] == 2:
			return false
		if f[0] == 3:
			if not _pipe.write_frame(4, f[1]):
				return false
			continue
		_handle(f[1])
		if f[1] is Dictionary and f[1].get("nonce") == msg.nonce:
			return true
	return false


## Reads whatever Discord sent (without waiting). False when the connection is gone.
func _read_events() -> bool:
	if not _pipe.fill():
		return false
	while true:
		var f := _pipe.take_frame()
		if f.is_empty():
			return true
		match int(f[0]):
			1:
				_handle(f[1])
			3:
				if not _pipe.write_frame(4, f[1]):
					return false
			2, -1:
				return false
	return true


func _handle(v: Variant) -> void:
	if not v is Dictionary:
		return
	if v.get("cmd") == "DISPATCH" and v.get("evt") == "ACTIVITY_JOIN":
		var data: Variant = v.get("data")
		if data is Dictionary and data.get("secret") is String:
			_on_join.call_deferred(data.secret)
	elif v.get("evt") == "ERROR":
		var data: Variant = v.get("data")
		print("discord: %s failed: %s" % [v.get("cmd"), data.get("message", "") if data is Dictionary else data])


## One connection to Discord: a Unix socket, or a Windows named pipe opened through FileAccess.
class Pipe:
	const SUBS := ["", "app/com.discordapp.Discord", "snap.discord-canary", "snap.discord", ".flatpak/com.discordapp.Discord/xdg-run"]
	## Socket files we couldn't connect to (left behind by a Discord that crashed), by their
	## modified time: tried again only once Discord makes them afresh.
	static var _stale := {}

	var sync := false
	var name := ""
	var _uds: StreamPeerUDS
	var _file: FileAccess
	var _rx := PackedByteArray()

	static func open(sync_reads: bool) -> Pipe:
		var p := Pipe.new()
		p.sync = sync_reads
		if OS.get_name() == "Windows":
			for i in 10:
				var path := "\\\\?\\pipe\\discord-ipc-%d" % i
				var f := FileAccess.open(path, FileAccess.READ_WRITE)
				if f:
					p._file = f
					p.name = path
					return p
			return null
		var base := "/tmp"
		for k in ["XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"]:
			if OS.get_environment(k) != "":
				base = OS.get_environment(k)
				break
		# list each folder once rather than knocking on 50 paths (a failed connect logs an error)
		var found := {}
		for sub in SUBS:
			var dir: String = base.path_join(sub) if sub else base
			if DirAccess.dir_exists_absolute(dir):
				for f in DirAccess.get_files_at(dir):
					if f.begins_with("discord-ipc-"):
						found[dir.path_join(f)] = true
		for i in 10:
			for sub in SUBS:
				var dir: String = base.path_join(sub) if sub else base
				var path := dir.path_join("discord-ipc-%d" % i)
				if not found.has(path):
					continue
				var mtime := FileAccess.get_modified_time(path)
				if _stale.get(path, -1) == mtime:
					continue
				if p._connect_uds(path):
					_stale.erase(path)
					return p
				_stale[path] = mtime
		return null

	func _connect_uds(path: String) -> bool:
		var s := StreamPeerUDS.new()
		if s.connect_to_host(path) != OK:
			return false
		var end := Time.get_ticks_msec() + 2000
		while s.get_status() == StreamPeerSocket.STATUS_CONNECTING and Time.get_ticks_msec() < end:
			s.poll()
			OS.delay_msec(5)
		if s.get_status() != StreamPeerSocket.STATUS_CONNECTED:
			s.disconnect_from_host()
			return false
		_uds = s
		name = path
		return true

	func write_frame(op: int, data: Variant) -> bool:
		var body := JSON.stringify(data).to_utf8_buffer()
		var buf := PackedByteArray()
		buf.resize(8)
		buf.encode_u32(0, op)
		buf.encode_u32(4, body.size())
		buf.append_array(body)
		if _file:
			var ok := _file.store_buffer(buf)
			_file.flush()
			return ok
		if not _uds:
			return false
		var end := Time.get_ticks_msec() + 5000
		while not buf.is_empty():
			_uds.poll()
			if _uds.get_status() != StreamPeerSocket.STATUS_CONNECTED:
				return false
			var r: Array = _uds.put_partial_data(buf)
			if r[0] != OK:
				return false
			buf = buf.slice(r[1])
			if not buf.is_empty():
				if Time.get_ticks_msec() > end:
					return false
				OS.delay_msec(5)
		return true

	## Unix: takes whatever bytes have arrived, without waiting. False when the socket is closed.
	func fill() -> bool:
		if not _uds:
			return false
		_uds.poll()
		if _uds.get_status() != StreamPeerSocket.STATUS_CONNECTED:
			return false
		var n := _uds.get_available_bytes()
		if n > 0:
			var r: Array = _uds.get_partial_data(n)
			if r[0] != OK:
				return false
			_rx.append_array(r[1])
		return true

	## A whole frame from what has arrived: [op, data], [] when there isn't one yet, [-1] when broken.
	func take_frame() -> Array:
		if _rx.size() < 8:
			return []
		var op := _rx.decode_u32(0)
		var n := _rx.decode_u32(4)
		if n > 1 << 20:
			return [-1, null]
		if _rx.size() < 8 + n:
			return []
		var body := _rx.slice(8, 8 + n).get_string_from_utf8()
		_rx = _rx.slice(8 + n)
		return [op, JSON.parse_string(body)]

	## Waits for the next frame: [op, data], or [] on a timeout or a closed connection.
	## Windows reads block (on the IPC thread) and ignore the timeout.
	func read_frame(timeout_ms: int) -> Array:
		if _file:
			var head := _file.get_buffer(8)
			if head.size() < 8:
				return []
			var n := head.decode_u32(4)
			if n > 1 << 20:
				return []
			var body := _file.get_buffer(n) if n > 0 else PackedByteArray()
			if body.size() < n:
				return []
			return [head.decode_u32(0), JSON.parse_string(body.get_string_from_utf8())]
		var end := Time.get_ticks_msec() + timeout_ms
		while true:
			var f := take_frame()
			if f.size() == 2 and f[0] != -1:
				return f
			if not f.is_empty() or not fill() or Time.get_ticks_msec() > end:
				return []
			if _rx.size() < 8 or _rx.size() < 8 + _rx.decode_u32(4):
				OS.delay_msec(5)
		return []

	func close() -> void:
		if _uds:
			_uds.disconnect_from_host()
			_uds = null
		if _file:
			_file.close()
			_file = null


# ---------------------------------------------------------------- launching from Discord
# When a friend presses "Join" and their game isn't running, Discord opens `discord-<client id>://`.
# Register this game as the handler, the way Discord's RPC library does. macOS gets the scheme from
# the app bundle's Info.plist instead (set at export).


## The command that starts this game. Inside an AppImage the running binary sits in a temporary
## mount, so use the AppImage file itself.
func _launch_path() -> String:
	if OS.get_name() == "Linux" and OS.get_environment("APPIMAGE") != "":
		return OS.get_environment("APPIMAGE")
	return OS.get_executable_path()


func _register_launcher() -> void:
	match OS.get_name():
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			_register_linux()
		"Windows":
			_register_windows()


func _register_linux() -> void:
	var exe := _launch_path()
	var home := OS.get_environment("HOME")
	if exe == "" or home == "":
		return
	var data := OS.get_environment("XDG_DATA_HOME")
	if data == "":
		data = home.path_join(".local/share")
	var dir := data.path_join("applications")
	var name := "discord-%s.desktop" % client_id
	# Desktop entry Exec: quote the path, escaping what the spec asks for
	exe = exe.replace("%", "%%").replace("\\", "\\\\").replace("\"", "\\\"").replace("`", "\\`").replace("$", "\\$")
	var entry := "[Desktop Entry]\nName=Read The Room\nExec=\"%s\" %%u\nType=Application\nNoDisplay=true\nCategories=Discord;Games;\nMimeType=x-scheme-handler/discord-%s;\n" % [exe, client_id]
	var path := dir.path_join(name)
	if FileAccess.file_exists(path) and FileAccess.get_file_as_string(path) == entry:
		return  # already registered
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return
	f.store_string(entry)
	f.close()
	OS.execute("xdg-mime", ["default", name, "x-scheme-handler/discord-%s" % client_id])


## HKCU\Software\Classes\discord-<id>, through `reg import`: Godot's OS.execute doesn't escape
## quotes inside arguments (and drops empty ones), so `reg add` can't be given `"<exe>" "%1"`.
func _register_windows() -> void:
	var exe := _launch_path().replace("/", "\\")
	if exe == "":
		return
	var esc := func(s: String) -> String: return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
	var key := "HKEY_CURRENT_USER\\Software\\Classes\\discord-" + client_id
	var lines := [
		"Windows Registry Editor Version 5.00",
		"",
		"[%s]" % key,
		"@=" + esc.call("URL:Run game %s protocol" % client_id),
		"\"URL Protocol\"=\"\"",
		"",
		"[%s\\DefaultIcon]" % key,
		"@=" + esc.call(exe),
		"",
		"[%s\\shell\\open\\command]" % key,
		"@=" + esc.call("\"%s\" \"%%1\"" % exe),
		"",
	]
	var text := "\r\n".join(lines)
	var done := "user://discord-link.reg"
	if FileAccess.file_exists(done) and FileAccess.get_file_as_string(done) == text:
		return  # already registered
	var reg := OS.get_user_data_dir().path_join("discord-link-import.reg")
	var f := FileAccess.open(reg, FileAccess.WRITE)
	if not f:
		return
	f.store_buffer(PackedByteArray([0xFF, 0xFE]) + text.to_utf16_buffer())  # .reg files are UTF-16
	f.close()
	var out := []
	if OS.execute("reg", ["import", reg.replace("/", "\\")], out, true) == 0:
		var mark := FileAccess.open(done, FileAccess.WRITE)
		if mark:
			mark.store_string(text)
	else:
		print("discord: couldn't register the launch link: ", "".join(out).strip_edges())
	DirAccess.remove_absolute(reg)
