class_name TopRight
extends HBoxContainer
## The top-right corner of the menus (the web's <TopRight>): how to play, mute, settings and the
## profile card.

var _mute: Button
var _profile: Button


func _init() -> void:
	add_theme_constant_override("separation", 10)


func _ready() -> void:
	var help := UI.icon_button("help", "How to play")
	help.pressed.connect(Nav.open.bind("help"))
	add_child(help)
	_mute = UI.icon_button("volume", "Mute")
	_mute.pressed.connect(func(): Prefs.set_value("muted", not Prefs.get_value("muted")))
	add_child(_mute)
	var gear := UI.icon_button("gear", "Settings")
	gear.pressed.connect(Nav.open.bind("settings"))
	add_child(gear)
	_profile = Button.new()
	_profile.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var st := UI.pad(UI.box(UI.SLAB, 14, 2, Color(UI.PAPER, 0.16)), 10, 8)
	_profile.add_theme_stylebox_override("normal", st)
	_profile.add_theme_stylebox_override("hover", UI.pad(UI.box(Color(UI.SLAB, 0.95), 14, 2, Color(UI.PAPER, 0.4)), 10, 8))
	_profile.add_theme_stylebox_override("pressed", st)
	_profile.add_theme_stylebox_override("focus", UI._focus_ring())
	_profile.tooltip_text = "Your profile"
	_profile.pressed.connect(Nav.open.bind("profile"))
	add_child(_profile)
	_refresh()
	Prefs.changed.connect(func(key: String): if key == "muted": _refresh())
	Auth.changed.connect(_refresh)


func _refresh() -> void:
	var muted: bool = Prefs.get_value("muted")
	_mute.icon = UI.icon("mute" if muted else "volume")
	_mute.tooltip_text = "Unmute" if muted else "Mute"
	for c in _profile.get_children():
		c.queue_free()
	var me := Auth.me
	var row := UI.hbox(10)
	row.add_child(UI.avatar(me, 38))
	var text := UI.vbox(0)
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_child(UI.label(str(me.get("name", "Guest")), 15, 800, UI.PAPER))
	var meta := "%d wins · %d games" % [int(me.get("gamesWon", 0)), int(me.get("gamesPlayed", 0))] if not me.is_empty() else "Guest"
	text.add_child(UI.label(meta, 12, 600, Color(UI.PAPER, 0.6)))
	row.add_child(text)
	var m := UI.margin(row, 10, 8, 14, 8)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	_profile.add_child(m)
	_set_ignore(m)
	_profile.custom_minimum_size = m.get_combined_minimum_size()


func _set_ignore(n: Node) -> void:
	if n is Control:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_set_ignore(c)
