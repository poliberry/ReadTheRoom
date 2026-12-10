class_name EmoteButton
extends DockPop
## The web's <EmoteButton> (src/ui/TableExtras.tsx): a dock button that opens the quick emotes.
## Picking one sends it (Room.emote); everyone sees it in a bubble under your plate for a few
## seconds (the game's Plates draws those, from view.emotes). Hidden on servers without emotes.

const EMOTES := ["👋", "⏰", "😂", "🔥", "🤔", "😤", "🫡", "GG"]  # shared/types.ts
const EMOTE_LABELS := {"👋": "Hi!", "⏰": "Hurry up!", "😂": "Haha", "🔥": "Nice one", "🤔": "Hmm…", "😤": "Rigged!", "🫡": "Respect", "GG": "Good game"}


func _init(where := "hud") -> void:
	super("emote", "Emotes", where)


func _ready() -> void:
	Room.updated.connect(_refresh)
	_refresh()


func _refresh() -> void:
	visible = Room.view.has("emotes") and Room.view.emotes != null
	if not visible and is_open:
		set_open(false)


## .emote-pop: a dark rounded grid, four across.
func _build_pop() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(14 / 255.0, 19 / 255.0, 26 / 255.0, 0.92), 16, 2, Color(UI.PAPER, 0.16)), 8, 8))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	p.add_child(grid)
	for e in EMOTES:
		grid.add_child(_emote(e))
	return p


func _emote(e: String) -> Button:
	var b := Button.new()
	b.set_meta("sfx", "none")
	b.tooltip_text = EMOTE_LABELS[e]
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(64, 0)
	var clear := UI.pad(UI.box(Color(0, 0, 0, 0), 10), 4, 6)
	clear.content_margin_bottom = 5
	var lit: StyleBox = clear.duplicate()
	(lit as StyleBoxFlat).bg_color = Color(UI.PAPER, 0.1)
	b.add_theme_stylebox_override("normal", clear)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for st in ["hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, lit)
	var col := UI.vbox(2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	# .em: 22px (GG in heavy type), .lb: 10.5px at 75%
	# (the colour emoji font draws a little small next to the browser's, so emoji go up a touch)
	var em := UI.label(e, 22 if e == "GG" else 26, 900, UI.PAPER if e == "GG" else Color.WHITE)
	em.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(em)
	var lb := UI.label(EMOTE_LABELS[e], 10, 750, Color(UI.PAPER, 0.75))
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lb.custom_minimum_size.x = 56
	col.add_child(lb)
	b.add_child(col)
	b.custom_minimum_size.y = col.get_combined_minimum_size().y + 11
	b.resized.connect(func():
		col.position = Vector2(4, 6)
		col.size = b.size - Vector2(8, 11))
	b.pressed.connect(func():
		set_open(false)
		Sfx.play("select")
		Room.emote(e))
	return b
