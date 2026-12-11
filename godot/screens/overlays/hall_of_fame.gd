extends "res://screens/overlays/overlay_modal.gd"
## The web's HallOfFame (src/screens/Overlays.tsx): the funniest winning cards this week, of all
## time, or your own, with the 18+ filter (the hallNsfw pref), sharing as an image and reporting.

const Kit := preload("res://screens/overlays/kit.gd")
const ReportModal := preload("res://screens/overlays/report.gd")
const ShareCard := preload("res://screens/overlays/share_card.gd")

var _scope := "week"
var _seg: Seg
var _list_scroll: ScrollContainer
var _list: VBoxContainer
var _load_id := 0
var rows: Variant = null  ## the entries shown (null while loading)


func _init() -> void:
	super("Hall of fame", "The funniest winning cards", true)
	var head := UI.hbox(10)
	_seg = Seg.new([["week", "This week"], ["all", "All time"], ["me", "Mine"]], _scope)
	_seg.changed.connect(func(v: String):
		if v == "me" and not Auth.signed_in():
			_seg.select(_scope)
			UI.toast_main(self, "Sign in to see your own winning cards.")
			return
		_scope = v
		_load())
	head.add_child(_seg)
	head.add_child(UI.spacer())
	head.add_child(UI.label("Show 18+", 13, 750, UI.INK))
	var nsfw := Switch.new(bool(Prefs.get_value("hallNsfw")))
	nsfw.changed.connect(func(on: bool): Prefs.set_value("hallNsfw", on))
	head.add_child(nsfw)
	body.add_child(head)

	_list_scroll = ScrollContainer.new()
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = UI.vbox(8)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.add_child(_list)
	body.add_child(_list_scroll)


func _ready() -> void:
	super()
	Prefs.changed.connect(func(key: String):
		if key == "hallNsfw":
			_load())
	_load()


## Picks This week / All time / Mine.
func set_scope(scope: String) -> void:
	_seg.select(scope)
	_scope = scope
	_load()


func _process(d: float) -> void:
	# the list scrolls on its own, at most min(58% of the window, 560px) tall
	var want := minf(_list.get_combined_minimum_size().y, minf(get_viewport_rect().size.y * 0.58, 560.0))
	if absf(_list_scroll.custom_minimum_size.y - want) > 0.5:
		_list_scroll.custom_minimum_size.y = want
	super(d)


func _load() -> void:
	_load_id += 1
	var id := _load_id
	rows = null
	_clear()
	var sp := Spinner.new()
	_list.add_child(UI.margin(_centered(sp), 0, 30, 0, 30))
	var nsfw: bool = Prefs.get_value("hallNsfw")
	var path := "/hall?scope=%s%s" % [_scope, "&nsfw=1" if nsfw else ""]
	var r: Api.Result = await Api.request("GET", path, null, _scope == "me")
	if id != _load_id or not is_inside_tree():
		return
	_clear()
	if not r.ok:
		var e := UI.label(r.error, 14, 700, UI.ACCENT_2)
		e.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(e)
		return
	rows = r.data if r.data is Array else []
	_render()


func _render() -> void:
	_clear()
	if rows.is_empty():
		var msg := "None of your winning cards here yet. Win a round online that people react to!" if _scope == "me" else "Nothing here yet. Go make people laugh."
		var l := UI.label(msg, 15, 700, UI.MUTED)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(UI.margin(l, 20, 20, 20, 20))
		return
	for i in rows.size():
		_list.add_child(_row(i, rows[i]))


func _clear() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()


func _centered(c: Control) -> Control:
	var cc := CenterContainer.new()
	cc.add_child(c)
	return cc


## The prompt with the winning answers in its blanks (or after it).
static func fill(h: Dictionary) -> String:
	var prompt := str(h.get("prompt", ""))
	var answers: Array = h.get("answers", [])
	if not prompt.contains("_"):
		return "%s %s" % [prompt, " / ".join(answers.map(func(a): return str(a)))]
	var clean := answers.map(func(a): return str(a).trim_suffix("."))
	var out := ""
	var i := 0
	var re := RegEx.create_from_string("_+")
	var last := 0
	for m in re.search_all(prompt):
		out += prompt.substr(last, m.get_start() - last)
		out += str(clean[i]) if i < clean.size() else "____"
		i += 1
		last = m.get_end()
	return out + prompt.substr(last)


## One entry (.tile.flat.highlight): rank, the filled-in card, who won it, share and report.
func _row(i: int, h: Dictionary) -> Control:
	var t := PanelContainer.new()
	var sb := Kit.tile_box(12)
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	t.add_theme_stylebox_override("panel", sb)
	var row := UI.hbox(12)
	var n := Kit.display(str(i + 1), 26)
	n.modulate.a = 0.5
	n.custom_minimum_size.x = 34
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(n)
	var col := UI.vbox(3)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var text := UI.label(fill(h), 15, 800, UI.INK)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_constant_override("line_spacing", 2)
	col.add_child(text)
	var meta := UI.hbox(6)
	var who := "You" if h.get("winnerId") and str(h.get("winnerId")) == Auth.my_id() else str(h.get("winnerName", ""))
	var line := "%s · picked by %s" % [who, h.get("judgeName", "")]
	var favs := int(h.get("favourites", 0))
	var reacts := int(h.get("reactions", 0))
	var crowd := int(h.get("crowd", 0))
	if favs:
		line += " · %d ♥" % favs
	if reacts:
		line += " · %d reactions" % reacts
	if crowd:
		line += " · %d audience vote%s" % [crowd, "" if crowd == 1 else "s"]
	var m := UI.label(line, 12, 700, UI.MUTED)
	m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL if not h.get("nsfw", false) else Control.SIZE_FILL
	meta.add_child(m)
	if h.get("nsfw", false):
		var tag := UI.tag("18+", Color(0, 0, 0, 0), Color("#ff5a3c"), Color("#ff5a3c"))
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		meta.add_child(tag)
	col.add_child(meta)
	row.add_child(col)

	var share := UI.button("", "card", "sm", "share")
	share.tooltip_text = "Share this card as an image"
	share.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	share.add_theme_constant_override("h_separation", 0)
	share.add_theme_constant_override("icon_max_width", 15)
	share.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	share.pressed.connect(func():
		share.disabled = true
		var msg: String = await ShareCard.share(self, {"prompt": h.get("prompt", ""), "answers": h.get("answers", []), "winnerName": h.get("winnerName", ""), "judgeName": h.get("judgeName", "")})
		if is_instance_valid(share):
			share.disabled = false
		if msg != "":
			UI.toast_main(self, msg))
	row.add_child(share)
	if Auth.signed_in():
		# the same raised square as share beside it
		var flag := UI.button("", "card", "sm", "flag")
		flag.tooltip_text = "Report"
		flag.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		flag.add_theme_constant_override("h_separation", 0)
		flag.add_theme_constant_override("icon_max_width", 15)
		flag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		flag.pressed.connect(func(): _report(h))
		row.add_child(flag)
	t.add_child(row)
	return t


func _report(h: Dictionary) -> void:
	var m := ReportModal.new("Hall of fame card", func(reason: String) -> String:
		var r: Api.Result = await Api.post("/hall/%s/report" % h.get("id", ""), {"reason": reason})
		if not r.ok:
			return r.error
		if rows is Array:
			rows = rows.filter(func(x): return x.get("id") != h.get("id"))
			_render()
		return "")
	Nav.show_modal(m)
