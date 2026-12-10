extends Control
## The window: the felt background and whichever screen is showing.

const AuthScreen := preload("res://screens/auth_screen.gd")
const HomeScreen := preload("res://screens/home.gd")
const LobbyScreen := preload("res://screens/lobby.gd")
const GameScreen := preload("res://screens/game.gd")

var _screen: Control
var _bg: TextureRect  ## the felt backdrop behind 2D screens (the game draws its own 3D table)
var _screen_kind := ""
var _layer: Control  ## screens go here, above the background


func _ready() -> void:
	theme = UI.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_background()
	_layer = Control.new()
	_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	Auth.changed.connect(_route)
	Room.updated.connect(_route)
	Room.left.connect(_on_left)
	_route()
	if OS.get_environment("RTR_AUTOTEST"):
		var t: Node = load(OS.get_environment("RTR_AUTOTEST")).new()
		add_child(t)


func _build_background() -> void:
	var g := Gradient.new()
	g.set_color(0, UI.FELT)
	g.set_color(1, Color("#0b1017"))
	g.add_point(0.7, UI.FELT_2)
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.4)
	tex.fill_to = Vector2(1.1, 1.05)
	tex.width = 256
	tex.height = 256
	_bg = TextureRect.new()
	var bg := _bg
	bg.texture = tex
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)


## Which screen should be showing right now.
func _wanted() -> String:
	if Auth.status == Auth.Status.LOADING:
		return "loading"
	if not Auth.signed_in():
		return "auth"
	if Room.in_room() and not Room.view.is_empty():
		return "lobby" if Room.phase() == "lobby" else "game"
	return "home"


func _route() -> void:
	var want := _wanted()
	if want == _screen_kind:
		return
	if _screen:
		_screen.queue_free()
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
		_:
			_screen = Control.new()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_screen)
	_bg.visible = want != "game"


func _on_left(reason: String) -> void:
	_route()
	if reason:
		UI.toast(self, reason, true)


## Shows a short message over whatever screen is up.
func toast(text: String, error := false) -> void:
	UI.toast(self, text, error)
