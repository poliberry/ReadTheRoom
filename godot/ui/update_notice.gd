class_name UpdateNotice
extends Control
## The web's <UpdateNotice> (src/ui/UpdateNotice.tsx): a card at the top middle when a new version
## is out, downloading, or ready to restart into. "Later" hides it until the next check.

var _card: PanelContainer
var _icon: TextureRect
var _title: Label
var _sub: Label
var _bar: Control
var _bar_fill: Panel
var _buttons: HBoxContainer
var _shown_key := ""
var _dim: ColorRect


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# behind the card while an update is required: the game can't be played until then
	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0, 0, 0, 0.6)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.visible = false
	add_child(_dim)
	_card = PanelContainer.new()
	var s := UI.box(UI.CARD, 14, 2, UI.INK, 6)
	s.content_margin_left = 14
	s.content_margin_top = 14
	s.content_margin_right = 16
	s.content_margin_bottom = 16
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 18
	s.shadow_offset = Vector2(0, 10)
	_card.add_theme_stylebox_override("panel", s)
	_card.custom_minimum_size.x = 340
	add_child(_card)

	var row := UI.hbox(14)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", UI.box(UI.ACCENT, 10, 2, UI.INK))
	badge.custom_minimum_size = Vector2(42, 42)
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(22, 22)
	_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon.modulate = UI.CARD
	badge.add_child(_icon)
	row.add_child(badge)

	var col := UI.vbox(2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = UI.label("", 16, 850, UI.INK)
	col.add_child(_title)
	_sub = UI.label("", 13, 650, UI.MUTED)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_sub)
	# .update-bar: 8px tall, ink border, accent fill
	_bar = Panel.new()
	_bar.custom_minimum_size.y = 8
	_bar.add_theme_stylebox_override("panel", UI.box(UI.PAPER, 99, 2, UI.INK))
	_bar_fill = Panel.new()
	_bar_fill.add_theme_stylebox_override("panel", UI.box(UI.ACCENT, 99))
	_bar.add_child(_bar_fill)
	col.add_child(UI.margin(_bar, 0, 8, 0, 0))
	_buttons = UI.hbox(8)
	col.add_child(UI.margin(_buttons, 0, 8, 0, 0))
	row.add_child(col)
	_card.add_child(row)

	Updates.changed.connect(_render)
	resized.connect(_place)
	_card.resized.connect(_place)
	_render()


func _render() -> void:
	var u := Updates
	var show: bool = u.required or (not u.dismissed and u.status in ["available", "downloading", "ready", "installing"])
	var was_hidden := not _card.visible
	_card.visible = show
	_dim.visible = u.required
	if not show:
		_shown_key = ""
		return
	var pct := roundi(u.progress * 100)
	var title := "Version %s is out" % u.version
	var sub := "Download it now, or it'll wait until you're ready."
	match u.status:
		"downloading":
			title = "Downloading %s" % u.version
			sub = ("%d%%" % pct) if pct > 0 else "Starting…"
		"ready":
			title = "Update ready"
			sub = "Restart to play %s." % u.version
		"installing":
			title = "Installing…"
			sub = "The game will restart in a moment."
	if u.required:
		match u.status:
			"available", "downloading", "ready", "installing":
				if u.status == "available":
					title = "Update needed to play"
					sub = "This version can't reach the game server any more. Get %s to keep playing." % u.version
			"error":
				title = "Update needed to play"
				sub = "The update didn't download. Check your connection, or get it from the releases page."
			_:
				title = "Update needed to play"
				sub = "This version can't reach the game server any more. Get the newest one from the releases page." if u.status == "unsupported" else "Looking for the update…"
	_title.text = title
	_sub.text = sub
	_icon.texture = UI.icon("sparkle" if u.status == "ready" else "download")
	_bar.get_parent().visible = u.status == "downloading"
	_bar_fill.position = Vector2(2, 2)
	_bar_fill.size = Vector2(maxf(4, pct) / 100.0 * maxf(0, _bar.size.x - 4), maxf(0, _bar.size.y - 4))

	var key := u.status + u.version + str(u.required)
	if key != _shown_key:
		_shown_key = key
		for c in _buttons.get_children():
			c.queue_free()
		_buttons.get_parent().visible = u.status in ["available", "ready"] or (u.required and u.status in ["error", "unsupported", "idle", "upToDate"])
		if u.required and u.status in ["error", "unsupported", "idle", "upToDate"]:
			var page := UI.button("Open releases page", "primary", "sm", "download")
			page.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			page.pressed.connect(func(): OS.shell_open("https://github.com/poliberry/ReadTheRoom/releases/latest"))
			_buttons.add_child(page)
		if u.status == "ready":
			var restart := UI.button("Restart now", "primary", "sm")
			restart.pressed.connect(func(): Updates.install_and_restart())
			_buttons.add_child(restart)
		elif u.status == "available":
			var dl := UI.button("Download", "primary", "sm", "download")
			dl.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			dl.pressed.connect(func(): Updates.download())
			_buttons.add_child(dl)
		if u.status in ["available", "ready"] and not u.required:
			var later := UI.button("Later", "card", "sm")
			later.pressed.connect(func(): Updates.dismiss())
			_buttons.add_child(later)
	_place()
	if was_hidden and not Prefs.get_value("reduceMotion"):
		# update-in: drops in from 24px above
		_card.modulate.a = 0.0
		var tw := create_tween().set_parallel()
		tw.tween_property(_card, "modulate:a", 1.0, 0.3)
		_slide = -24.0
		tw.tween_method(func(v: float): _slide = v; _place(), -24.0, 0.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


var _slide := 0.0


func _place() -> void:
	_card.reset_size()
	_card.position = Vector2(round((size.x - _card.size.x) / 2), 22 + _slide)
