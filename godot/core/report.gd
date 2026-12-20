extends Node
## Wildmouth error and problem reports, for the desktop game.
##
## Errors: every engine and script error this game logs (push_error, a failed call, a missing
## node) goes to Wildmouth game services (POST /v1/errors), where GameCentral shows it. Each error
## is sent once a session, at most 25 a session, and never from the editor or a headless run.
##
## Problems: Report.open() shows a "Report a problem" dialog (F8 opens it anywhere), and
## Report.make_button() gives a menu a plain text button that opens it. The note goes to POST /v1/reports with the room code and the
## errors this session sent, so GameCentral can line them up.
##
## Set WM_REPORTS=off to switch sending off, or WM_REPORTS=on to send from the editor too.
## WM_REPORTS_API points it at another copy of game services (a local one, sandbox, training).
## The same file is in every Wildmouth Godot game; only GAME differs.

const GAME := "read-the-room"
const DEFAULT_API := "https://api.wildmouth.games"
const MAX_PER_SESSION := 25
const FLUSH_SECONDS := 2.0

var api := DEFAULT_API
var build := ""
var platform := ""
var enabled := false

var _mutex := Mutex.new()
var _pending: Array = []
var _seen := {}
var _count := 0
var _recent_ids: Array = []
var _errors_http: HTTPRequest
var _report_http: HTTPRequest
var _sending := false
var _since_flush := 0.0
var _catcher: Logger
var _layer: CanvasLayer
var _note: TextEdit
var _email: LineEdit
var _status: Label
var _send: Button


class _Catcher extends Logger:
	var report: Object

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING or report == null:
			return
		var message := rationale if rationale != "" else code
		var stack := "at %s (%s:%d)" % [function, file, line]
		for b in script_backtraces:
			if b != null and not b.is_empty():
				stack += "\n" + b.format()
		report.call("_take", message, stack, "%s:%d" % [file, line])

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	build = str(ProjectSettings.get_setting("application/config/version", "0"))
	if OS.is_debug_build():
		build += " debug"
	var info := Engine.get_version_info()
	platform = "%s %s (Godot %d.%d)" % [OS.get_name(), OS.get_version(), info.major, info.minor]
	api = _api_from_config()
	var env_api := OS.get_environment("WM_REPORTS_API")
	if env_api != "":
		api = env_api
	api = api.trim_suffix("/")
	var flag := OS.get_environment("WM_REPORTS").to_lower()
	enabled = flag == "on" or (flag != "off" and not OS.has_feature("editor") and DisplayServer.get_name() != "headless" and not _is_test_run())
	_errors_http = _new_http()
	_errors_http.request_completed.connect(_on_errors_sent)
	_report_http = _new_http()
	_report_http.request_completed.connect(_on_report_sent)
	if enabled:
		_catcher = _Catcher.new()
		_catcher.set("report", self)
		OS.add_logger(_catcher)


func _exit_tree() -> void:
	if _catcher:
		OS.remove_logger(_catcher)
		_catcher.set("report", null)
		_catcher = null


func _process(delta: float) -> void:
	_since_flush += delta
	if _since_flush >= FLUSH_SECONDS:
		_since_flush = 0.0
		flush()


## The room code this player is in now, if the game has one open.
func room_code() -> String:
	for n in ["Net", "Room", "Game", "Api"]:
		var node := get_node_or_null("/root/" + n)
		if node != null and "code" in node:
			var c = node.get("code")
			if c is String and c != "":
				return c.to_upper()
	return ""


## Sends an error that the game caught itself.
func capture(message: String, where := "") -> void:
	_take(message, where, where)


## Called from any thread by the logger.
func _take(message: String, stack: String, key: String) -> void:
	if not enabled or message.strip_edges() == "":
		return
	_mutex.lock()
	var fp := message.left(200) + "|" + key
	if not _seen.has(fp) and _count < MAX_PER_SESSION:
		_seen[fp] = true
		_count += 1
		_pending.append({"message": message.left(1000), "stack": stack.left(8000)})
	_mutex.unlock()


## Sends what's waiting now (it also goes every couple of seconds by itself).
func flush() -> void:
	if _sending or not is_inside_tree():
		return
	_mutex.lock()
	var batch := _pending.slice(0, 20)
	_pending = _pending.slice(20)
	_mutex.unlock()
	if batch.is_empty():
		return
	var code := room_code()
	var errors := []
	for e in batch:
		var item := {"source": "desktop", "game": GAME, "build": build, "platform": platform, "message": e.message, "stack": e.stack}
		if code != "":
			item["roomCode"] = code
		errors.append(item)
	_sending = true
	var err := _errors_http.request(api + "/v1/errors", ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify({"errors": errors}))
	if err != OK:
		_sending = false


func _on_errors_sent(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_sending = false
	if code < 200 or code >= 300:
		return
	var j = JSON.parse_string(body.get_string_from_utf8())
	if j is Dictionary and j.get("ids") is Array:
		for id in j.ids:
			_recent_ids.append(int(id))
		while _recent_ids.size() > 10:
			_recent_ids.pop_front()


func _new_http() -> HTTPRequest:
	var h := HTTPRequest.new()
	h.timeout = 15.0
	add_child(h)
	return h


func _api_from_config() -> String:
	var f := FileAccess.open("res://game.json", FileAccess.READ)
	if f == null:
		return DEFAULT_API
	var cfg = JSON.parse_string(f.get_as_text())
	if not cfg is Dictionary:
		return DEFAULT_API
	for k in ["server", "api"]:
		var u := str(cfg.get(k, ""))
		var m := RegEx.create_from_string("^(https?://[^/]+)").search(u)
		if m:
			return m.get_string(1)
	return DEFAULT_API


func _is_test_run() -> bool:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a in ["--smoke", "--test", "--tests", "--check"] or a.begins_with("--smoke"):
			return true
	return false


# ---------- Report a problem ----------

## A plain text button for a menu or a screen's footer that opens the Report a problem dialog.
func make_button(text := "Report a problem", size := 18, color := Color(1, 1, 1, 0.75)) -> Button:
	var b := Button.new()
	b.text = text
	b.name = "ReportProblem"
	b.flat = true
	b.tooltip_text = "Tell the Wildmouth team about a problem (F8)"
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", color)
	b.add_theme_color_override("font_hover_color", Color(color, 1.0))
	b.add_theme_color_override("font_focus_color", Color(color, 1.0))
	b.add_theme_color_override("font_pressed_color", Color(color, 1.0))
	b.pressed.connect(open)
	return b


func is_open() -> bool:
	return _layer != null


func open() -> void:
	if _layer:
		return
	_layer = CanvasLayer.new()
	_layer.layer = 120
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.03, 0.06, 0.66)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("1a1426")
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(24)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 18
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := _label("Report a problem", 26)
	box.add_child(title)
	var code := room_code()
	var intro := "Tell us what went wrong and we'll look into it."
	if code != "":
		intro = "Tell us what went wrong. We'll include your room code (%s) so we can look into it." % code
	var p := _label(intro, 16)
	p.modulate = Color(1, 1, 1, 0.78)
	box.add_child(p)

	box.add_child(_label("What went wrong?", 15))
	_note = TextEdit.new()
	_note.custom_minimum_size = Vector2(0, 140)
	_note.placeholder_text = "What happened, and what were you doing when it did?"
	_note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_style_field(_note)
	box.add_child(_note)

	box.add_child(_label("Your email, if you'd like a reply (optional)", 15))
	_email = LineEdit.new()
	_email.placeholder_text = "you@example.com"
	_email.max_length = 200
	_style_field(_email)
	box.add_child(_email)

	_status = _label("", 15)
	box.add_child(_status)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var cancel := _button("Cancel", false)
	cancel.pressed.connect(close)
	row.add_child(cancel)
	_send = _button("Send", true)
	_send.pressed.connect(_send_report)
	row.add_child(_send)
	_note.grab_focus.call_deferred()


func close() -> void:
	if _layer:
		_layer.queue_free()
	_layer = null
	_note = null
	_email = null
	_status = null
	_send = null


func _input(event: InputEvent) -> void:
	if _layer and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
	elif _layer == null and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		open()
		get_viewport().set_input_as_handled()


func _send_report() -> void:
	if _note == null:
		return
	var text := _note.text.strip_edges()
	if text.length() < 3:
		_say("Tell us a little about what went wrong.", true)
		_note.grab_focus()
		return
	flush()
	var body := {
		"game": GAME,
		"build": build,
		"platform": platform,
		"note": text.left(2000),
		"errorIds": _recent_ids.slice(-5),
	}
	var code := room_code()
	if code != "":
		body["roomCode"] = code
	var mail := _email.text.strip_edges()
	if mail != "":
		body["contact"] = mail
	_send.disabled = true
	_say("Sending…", false)
	var err := _report_http.request(api + "/v1/reports", ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_send.disabled = false
		_say("We couldn't send that report. Check your connection and try again.", true)


func _on_report_sent(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _layer == null:
		return
	if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
		var box := _note.get_parent()
		for c in box.get_children():
			c.queue_free()
		box.add_child(_label("Thanks, we've got it", 26))
		var p := _label("Your report is with the Wildmouth team.", 16)
		p.modulate = Color(1, 1, 1, 0.78)
		box.add_child(p)
		var done := _button("Close", true)
		done.pressed.connect(close)
		box.add_child(done)
		done.grab_focus.call_deferred()
		return
	_send.disabled = false
	var msg := "We couldn't send that report. Check your connection and try again."
	var j = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	if j is Dictionary and str(j.get("error", "")) != "":
		msg = str(j.error)
	_say(msg, true)


func _say(text: String, bad: bool) -> void:
	if _status:
		_status.text = text
		_status.add_theme_color_override("font_color", Color("ff8a9e") if bad else Color("f2ede4"))


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(432, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color("f2ede4"))
	return l


func _style_field(c: Control) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("241c34")
	sb.border_color = Color("30264a")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(10)
	var focus := sb.duplicate() as StyleBoxFlat
	focus.border_color = Color("ff4f6d")
	c.add_theme_stylebox_override("normal", sb)
	c.add_theme_stylebox_override("focus", focus)
	c.add_theme_color_override("font_color", Color("f2ede4"))
	c.add_theme_color_override("font_placeholder_color", Color(0.95, 0.93, 0.89, 0.45))
	c.add_theme_font_size_override("font_size", 17)


func _button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 46)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("ff4f6d") if primary else Color(0.95, 0.93, 0.89, 0.12)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(10)
	var hover := sb.duplicate() as StyleBoxFlat
	hover.bg_color = sb.bg_color.lightened(0.12)
	for s in ["normal", "focus"]:
		b.add_theme_stylebox_override(s, sb)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	var ink := Color("1a1426") if primary else Color("f2ede4")
	for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(s, ink)
	b.add_theme_font_size_override("font_size", 17)
	return b
