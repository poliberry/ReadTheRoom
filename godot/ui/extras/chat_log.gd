class_name ChatLog
extends ScrollContainer
## The web's <ChatLog> (src/ui/TableExtras.tsx): the room's chat lines, newest at the bottom.
## Players' names are in their avatar colour ("You" for your own), bots get a small "bot" tag,
## and the room's own lines (joins, leaves) are muted italics.
##   var log := ChatLog.new()          # compact = true: up to 180px tall instead of 260
##   log.show_chat(view.chat, view.players, Auth.my_id())

var compact := false
var _col: VBoxContainer
var _shown := ""  ## what's on screen, so it only rebuilds on change

static var _italic: FontVariation


func _init(is_compact := false) -> void:
	compact = is_compact
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 0 if compact else 260
	_col = UI.vbox(5)
	_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(UI.margin(_col, 2, 2, 2, 6))
	get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL


func show_chat(chat: Array, players: Array, me_id: String) -> void:
	var sig := "%s|%d|%s" % [me_id, chat.size(), str(chat.back().get("seq")) if chat.size() else ""]
	for p in players:
		sig += "|%s:%s" % [p.get("id"), p.get("avatar")]
	if sig == _shown:
		return
	_shown = sig
	for c in _col.get_children():
		c.queue_free()
	if chat.is_empty():
		var empty := _muted("No messages yet. Say hi!")
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_col.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
		_col.add_child(empty)
	for m in chat:
		if m.get("by") == null:
			_col.add_child(_muted(str(m.get("text", ""))))
		else:
			_col.add_child(_line(m, players, me_id))
	if compact:
		custom_minimum_size.y = minf(_col.get_combined_minimum_size().y + 8, 180)
	_to_bottom.call_deferred()


func _to_bottom() -> void:
	await get_tree().process_frame
	if is_inside_tree():
		scroll_vertical = int(get_v_scroll_bar().max_value)


## A player's line: bold name (in their colour, darkened as the web's filter does), then the text.
func _line(m: Dictionary, players: Array, me_id: String) -> RichTextLabel:
	var avatar := 0
	for p in players:
		if p.get("id") == m.by:
			avatar = int(p.get("avatar", 0))
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.add_theme_font_override("normal_font", UI.font(600))
	r.add_theme_font_override("bold_font", UI.font(850))
	r.add_theme_font_size_override("normal_font_size", 14)  # 13.5px on the web
	r.add_theme_font_size_override("bold_font_size", 14)
	r.add_theme_color_override("default_color", UI.INK)
	var mine: bool = m.by == me_id
	var name := "You" if mine else str(m.get("name", ""))
	var bb := "[b][color=#%s]%s[/color][/b]" % [name_color(avatar).to_html(false), _esc(name)]
	if m.get("bot", false):
		# .chat-bot: a small grey caps tag
		bb += " [font_size=9][bgcolor=#16130f1a][color=#%s] BOT [/color][/bgcolor][/font_size] " % UI.MUTED.to_html(false)
	bb += " " + _esc(str(m.get("text", "")))
	r.text = bb
	return r


## .chat-msg b: the avatar colour through `filter: brightness(0.75) saturate(1.3)`.
static func name_color(avatar: int) -> Color:
	var c := UI.avatar_color(avatar)
	c = Color(c.r * 0.75, c.g * 0.75, c.b * 0.75)
	# CSS saturate() matrix
	var s := 1.3
	var r := (0.213 + 0.787 * s) * c.r + (0.715 - 0.715 * s) * c.g + (0.072 - 0.072 * s) * c.b
	var g := (0.213 - 0.213 * s) * c.r + (0.715 + 0.285 * s) * c.g + (0.072 - 0.072 * s) * c.b
	var b := (0.213 - 0.213 * s) * c.r + (0.715 - 0.715 * s) * c.g + (0.072 + 0.928 * s) * c.b
	return Color(clampf(r, 0, 1), clampf(g, 0, 1), clampf(b, 0, 1))


## .chat-sys / .chat-empty: 12px, 700, muted, italic.
static func _muted(text: String) -> Label:
	var l := UI.label(text, 12, 700, UI.MUTED)
	l.add_theme_font_override("font", italic())
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## Archivo has no italic, so (like the browser) slant the upright face.
static func italic() -> FontVariation:
	if _italic == null:
		_italic = FontVariation.new()
		_italic.base_font = UI.base_font()
		_italic.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 700}
		# a slant, as in the FontVariation docs (xx, xy, yx, yy)
		_italic.variation_transform = Transform2D(Vector2(1, 0.22), Vector2(0, 1), Vector2.ZERO)
	return _italic


static func _esc(t: String) -> String:
	return t.replace("[", "[lb]")
