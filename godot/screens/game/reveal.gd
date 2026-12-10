extends PanelContainer
## The web's <Reveal> (src/screens/Game.tsx): after the judge picks, a sheet of paper at the
## bottom of the table with the winning sentence, the answers dropped into the prompt's blanks.

var _who: HBoxContainer
var _line: RichTextLabel
var _shown := ""


func _ready() -> void:
	add_theme_stylebox_override("panel", _style())
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := UI.vbox(8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_who = UI.hbox(8)
	_who.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(_who)
	_line = RichTextLabel.new()
	_line.bbcode_enabled = true
	_line.fit_content = true
	_line.scroll_active = false
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.add_theme_font_override("normal_font", UI.font(760))
	_line.add_theme_font_override("bold_font", UI.font(900))
	_line.add_theme_font_size_override("normal_font_size", 21)
	_line.add_theme_font_size_override("bold_font_size", 21)
	_line.add_theme_color_override("default_color", UI.INK)
	_line.add_theme_constant_override("line_separation", 4)
	col.add_child(_line)
	add_child(col)
	resized.connect(func(): pivot_offset = size / 2)


static func _style() -> StyleBox:
	var sb := UI.box(UI.CARD, 20, 2, UI.INK, 6)
	# padding 16px 22px 18px inside the 2px border, plus the 6px lift under it
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 18
	sb.content_margin_bottom = 26
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 30
	sb.shadow_offset = Vector2(0, 18)
	return sb


## The sheet's width (the web's min(720px, 64vw)); the text wraps to fit it.
func set_width(w: float) -> void:
	if absf(custom_minimum_size.x - w) < 0.5:
		return
	custom_minimum_size.x = w
	_line.custom_minimum_size.x = w - 48
	reset_size()


## Shows the round's winning answer, or hides when there isn't one.
func update_view(v: Dictionary, me_id: String) -> void:
	var idx = v.get("winningIndex")
	var subs: Array = v.get("submissions", [])
	var prompt = v.get("prompt")
	var on: bool = v.get("phase") == "reveal" and idx != null and int(idx) < subs.size() and prompt is Dictionary
	if not on:
		visible = false
		_shown = ""
		return
	var cards: Array = subs[int(idx)].get("cards", []) if subs[int(idx)].get("cards") != null else []
	var winner := {}
	for p in v.get("players", []):
		if p.id == v.get("roundWinnerId"):
			winner = p
	var key := "%s|%s|%s" % [v.get("round"), idx, winner.get("id")]
	visible = true
	if key == _shown:
		return
	_shown = key
	for c in _who.get_children():
		c.queue_free()
	if not winner.is_empty():
		_who.add_child(UI.avatar(winner, 24))
	var eb := UI.eyebrow("Your answer" if winner.get("id") == me_id else "%s's answer" % winner.get("name", "Winner"), UI.INK)
	eb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_who.add_child(eb)
	_line.text = "[center]%s[/center]" % sentence(str(prompt.text), cards.map(func(c): return str(c.text)))
	# deal-in: rises, untilts and fades up
	if not Prefs.get_value("reduceMotion"):
		modulate.a = 0
		rotation = deg_to_rad(-1.5)
		scale = Vector2(0.97, 0.97)
		var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "modulate:a", 1.0, 0.25)
		tw.tween_property(self, "rotation", 0.0, 0.45)
		tw.tween_property(self, "scale", Vector2.ONE, 0.45)


## The prompt with the answers dropped into its blanks (or after it), answers bold red underlined.
static func sentence(prompt: String, answers: Array) -> String:
	var esc := func(s: String) -> String: return s.replace("[", "[lb]")
	var clean := answers.map(func(a): return str(a).trim_suffix("."))
	var fill := func(a: String) -> String: return "[b][color=#e8472b][u]%s[/u][/color][/b]" % esc.call(a)
	if not prompt.contains("_"):
		return esc.call(prompt + " ") + fill.call(" / ".join(clean))
	var re := RegEx.create_from_string("_+")
	var out := ""
	var at := 0
	var i := 0
	for m in re.search_all(prompt):
		out += esc.call(prompt.substr(at, m.get_start() - at))
		out += fill.call(clean[i] if i < clean.size() else "____")
		at = m.get_end()
		i += 1
	return out + esc.call(prompt.substr(at))
