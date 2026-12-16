extends Control
## The window: the felt background and whichever screen is showing.

const AuthScreen := preload("res://screens/auth_screen.gd")
const HomeScreen := preload("res://screens/home.gd")
const LobbyScreen := preload("res://screens/lobby.gd")
const GameScreen := preload("res://screens/game.gd")

var _screen: Control
var _bg: TextureRect  ## a vignette over the menu backdrop (darkens the edges)
var _screen_kind := ""
var _layer: Control  ## screens go here, above the background
var _modals: Control  ## modals go here, above every screen
var _page := ""
var _backdrop: MenuBackdrop  ## the 3D table behind the menus; out of the scene during games


## The interface is laid out for 1280x800. "canvas_items" stretching would blow it up with the window
## (1.35x on a 1080p screen); past that size it grows at under half the rate, so a big window gives
## the table more room instead of bigger buttons. Smaller windows still shrink to fit.
func _fit_ui_scale() -> void:
	var w := get_window()
	var size := Vector2(w.size)
	var auto := minf(size.x / 1280.0, size.y / 800.0)
	if auto <= 0:
		return
	var dpi := maxf(1.0, DisplayServer.screen_get_scale(w.current_screen))
	var logical := auto / dpi
	var goal := auto if logical <= 1.0 else dpi * (1.0 + (logical - 1.0) * 0.4)
	w.content_scale_factor = goal / auto


func _ready() -> void:
	theme = UI.theme()
	get_window().size_changed.connect(_fit_ui_scale)
	_fit_ui_scale()
	# deferred: code usually sets a node's font and size just after adding it
	get_tree().node_added.connect(func(n: Node): UI.fix_text_metrics.call_deferred(n))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop = MenuBackdrop.new()
	add_child(_backdrop)
	_build_background()
	_layer = Control.new()
	_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	_modals = Control.new()
	_modals.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_modals)
	Nav.set_modal_host(_modals)
	# the update notice: above the screens, under dialogs' toasts
	add_child(UpdateNotice.new())
	Nav.changed.connect(_route)
	Nav.table_shown.connect(func(on: bool): _show_backdrop(not on))
	Auth.changed.connect(_route)
	Auth.changed.connect(_maybe_rejoin)
	_maybe_rejoin.call_deferred()
	Room.updated.connect(_route)
	Room.left.connect(_on_left)
	_route()
	if OS.get_environment("RTR_AUTOTEST"):
		var t: Node = load(OS.get_environment("RTR_AUTOTEST")).new()
		add_child(t)


func _build_background() -> void:
	# a radial vignette: the room falls off into a warm dark round the lamp's pool, and the whole backdrop sits back a little behind the menus
	var g := Gradient.new()
	g.set_color(0, Color(0.035, 0.028, 0.022, 0.14))
	g.set_color(1, Color(0.035, 0.028, 0.022, 0.8))
	g.set_offset(0, 0.3)
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.45)
	tex.fill_to = Vector2(0.5 + 0.85, 0.45)
	tex.width = 512
	tex.height = 512
	_bg = TextureRect.new()
	_bg.texture = tex
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)


## Which screen should be showing right now.
var _rejoin_tried := false


## Once signed in at launch: back into a game that's still running.
func _maybe_rejoin() -> void:
	if _rejoin_tried or not Auth.signed_in() or Room.in_room() or Nav.page == "watch":
		return
	_rejoin_tried = true
	var id := str(Auth.me.get("roomId", "")) if Auth.me.get("roomId") else ""
	if id != "" and await Room.resume_running(id):
		UI.toast_main(self, "Welcome back. You're in your game again.")


func _wanted() -> String:
	# watching needs no account and takes over from everything else
	if Nav.page == "watch":
		return "page:watch"
	if Auth.status == Auth.Status.LOADING:
		return "loading"
	if not Auth.signed_in():
		return "auth"
	if Room.in_room() and not Room.view.is_empty():
		return "lobby" if Room.phase() == "lobby" else "game"
	if Nav.page != "":
		return "page:" + Nav.page
	return "home"


func _route() -> void:
	var want := _wanted()
	if want == _screen_kind and not (want.begins_with("page:") and _page_args_changed()):
		return
	_page_args = Nav.args
	if _screen:
		if _screen_kind == "game":
			# the backdrop's table comes straight back in the same spot; the game's would sit in it while it fades
			(_screen as GameScreen).hide_table()
		_fade_out(_screen, 0.3 if _screen_kind == "loading" else 0.16)
	_screen_kind = want
	match want:
		"auth":
			_screen = AuthScreen.new()
		"home":
			_screen = HomeScreen.new()
		"lobby":
			_screen = LobbyScreen.new()
		"game":
			_screen = GameScreen.new()
		"loading":
			_screen = _make_loading()
		_:
			_screen = _make_page(Nav.page) if want.begins_with("page:") else Control.new()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_screen)
	Nav.screen = _screen
	_fade_in(_screen, want != "game")
	# the menus sit over the 3D backdrop; the game brings its own table (and lights)
	var in_game := want == "game"
	_show_backdrop(not in_game)
	if not in_game:
		# "intermission" in the lobby, quiet in the menus (the game picks its own)
		Sfx.set_cue({"scene": "lobby" if want == "lobby" else "off"})


var _page_args := {}


## The menus' 3D backdrop, or nothing behind the screen (the game's table brings its own).
func _show_backdrop(on: bool) -> void:
	if not on and _backdrop.is_inside_tree():
		remove_child(_backdrop)
	elif on and not _backdrop.is_inside_tree():
		add_child(_backdrop)
		move_child(_backdrop, 0)
		_backdrop.take_set()
	_bg.visible = on
	if on:
		_backdrop.camera.make_current()


func _page_args_changed() -> bool:
	return _page_args != Nav.args


## The loading screen: the wordmark and a spinner on the felt while the saved sign-in is checked. The boot splash (boot_splash.png)
## draws the same wordmark in the same place, so the window shows it from the moment it opens.
func _make_loading() -> Control:
	return LoadingScreen.new()


## Fades the old screen out over the one that replaces it, then drops it. It is frozen first,
## so it can't be clicked or carry on working while it goes.
func _fade_out(c: Control, secs: float) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.process_mode = Node.PROCESS_MODE_DISABLED
	c.z_index = 1  # over the new screen, which is added after it
	var t := create_tween()
	t.tween_property(c, "modulate:a", 0.0, secs).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.tween_callback(c.queue_free)


## The new screen eases in, rising a little into place (just a fade with Reduce motion on).
func _fade_in(c: Control, rise: bool) -> void:
	c.modulate.a = 0.0
	var t := c.create_tween().set_parallel()
	t.tween_property(c, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if rise and not Prefs.get_value("reduceMotion"):
		c.position.y = 14.0
		t.tween_property(c, "position:y", 0.0, 0.34).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)


## A menu page (Nav.PAGES), or a placeholder while that page isn't built yet.
func _make_page(page: String) -> Control:
	var path: String = Nav.PAGES.get(page, "")
	if path != "" and ResourceLoader.exists(path):
		return load(path).new()
	var c := CenterContainer.new()
	var col := UI.vbox(18)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var h := UI.heading("Coming soon", 48)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(h)
	var b := UI.button("Back", "card", "md", "back")
	b.set_meta("sfx", "back")
	b.pressed.connect(Nav.back)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(b)
	c.add_child(col)
	return c


func _on_left(reason: String) -> void:
	_route()
	if reason:
		UI.toast(self, reason, true)


## Shows a short message over whatever screen is up.
func toast(text: String, error := false) -> void:
	UI.toast(self, text, error)


func _exit_tree() -> void:
	if is_instance_valid(_backdrop) and not _backdrop.is_inside_tree():
		_backdrop.free()
