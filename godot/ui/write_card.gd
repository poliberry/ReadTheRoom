class_name WriteCardModal
extends "res://screens/overlays/overlay_modal.gd"
## The web's <WriteCardModal> (src/ui/WriteCard.tsx): spend Card Points on a card of your own,
## an answer or a prompt, for this room's deck. A little preview card shows it as you type.
##   Nav.show_modal(WriteCardModal.new())

const CARD_COST := {"response": 10, "prompt": 10}  # shared/types.ts

var _kind := "response"
var _eyebrow: Label
var _blurb: Label
var _seg: Seg
var _mini: PanelContainer
var _mini_text: Label
var _mini_foot: Label
var _field_label: Label
var _box: TextEdit
var _count: Label
var _need: Label
var _create: Button
var _busy := false


func _init() -> void:
	super("Write a card", _points_text(_points()))
	# the eyebrow Modal made: keep its Card Points count current
	for l in find_children("*", "Label", true, false):
		if l.text == _points_text(_points()).to_upper():
			_eyebrow = l
			break

	_blurb = UI.label("", 14, 600, UI.MUTED)
	_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_blurb.custom_minimum_size.x = 460  # wrap at the dialog's width from the first frame
	_blurb.add_theme_constant_override("line_spacing", 4)
	body.add_child(_blurb)

	_seg = Seg.new([["response", "Answer · %d pts" % CARD_COST.response], ["prompt", "Prompt · %d pts" % CARD_COST.prompt]], _kind)
	_seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL  # .seg: full width, options at their own size
	_seg.changed.connect(func(v: String):
		_kind = v
		_update())
	body.add_child(_seg)

	# .write-card-row: the preview card beside the text box
	var row := UI.hbox(16)
	_mini = PanelContainer.new()
	_mini.custom_minimum_size = Vector2(132, 132 * 7 / 5.0)
	_mini.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_mini.rotation = deg_to_rad(-2)
	_mini.resized.connect(func(): _mini.pivot_offset = _mini.size / 2)
	var mcol := UI.vbox(0)
	_mini_text = UI.label("", 13, 800, UI.INK)
	_mini_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mini_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mcol.add_child(_mini_text)
	_mini_foot = UI.label("READ THE ROOM", 8, 850, UI.INK)
	_mini_foot.add_theme_font_override("font", UI.font(850, 75, 0))
	mcol.add_child(_mini_foot)
	_mini.add_child(mcol)
	# (a plain holder: containers undo their children's rotation)
	var holder := Control.new()
	holder.custom_minimum_size = _mini.custom_minimum_size
	holder.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	holder.add_child(_mini)
	_mini.size = _mini.custom_minimum_size
	row.add_child(holder)

	var field := UI.vbox(6)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field_label = UI.eyebrow("")
	_field_label.add_theme_font_override("font", UI.font(800, 100, 1))
	field.add_child(_field_label)
	_box = TextEdit.new()
	_box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_box.custom_minimum_size.y = 4 * 22 + 6  # rows = 4
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.text_changed.connect(_on_text)
	_box.gui_input.connect(_on_key)
	DockPop.focus_ring(_box)
	field.add_child(_box)
	_count = UI.label("", 12, 600, UI.MUTED)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	field.add_child(_count)
	row.add_child(field)
	body.add_child(UI.margin(row, 0, 2, 0, 0))

	# footer: what's missing, Cancel, Create
	var foot := UI.hbox(10)
	_need = UI.label("", 13, 700, UI.MUTED)
	_need.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_need)
	foot.add_child(UI.spacer())
	var cancel := UI.button("Cancel")
	cancel.pressed.connect(close)
	foot.add_child(cancel)
	_create = UI.button("Create", "primary", "md", "sparkle")
	_create.pressed.connect(_make)
	foot.add_child(_create)
	body.add_child(UI.margin(foot, 0, 2, 0, 0))
	_update()


func _ready() -> void:
	super()
	Room.updated.connect(_update)
	_box.grab_focus.call_deferred()


static func _points() -> int:
	return int(Room.me().get("cardPoints", 0))


static func _points_text(n: int) -> String:
	return "%d Card Point%s" % [n, "" if n == 1 else "s"]


## The text as it will be made: spaces squeezed, trimmed.
func _clean() -> String:
	return RegEx.create_from_string("\\s+").sub(_box.text, " ", true).strip_edges()


func _problem(clean: String) -> String:
	if clean.length() < 2:
		return ""
	var blanks := RegEx.create_from_string("_+").search_all(clean).size()
	if _kind == "response" and blanks > 0:
		return "Answers can't have blanks."
	if _kind == "prompt" and blanks > 3:
		return "Three blanks at most."
	return ""


func _on_text() -> void:
	# maxLength 140
	if _box.text.length() > 140:
		var line := _box.get_caret_line()
		var col := _box.get_caret_column()
		_box.text = _box.text.left(140)
		_box.set_caret_line(line)
		_box.set_caret_column(col)
	_update()


## Enter makes the card (Shift+Enter is a new line), as on the web.
func _on_key(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and (e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER) and not e.shift_pressed:
		_box.accept_event()
		if not _create.disabled:
			_make()


func _update() -> void:
	if not is_instance_valid(_box):
		return
	var points := _points()
	var cost: int = CARD_COST[_kind]
	var clean := _clean()
	var problem := _problem(clean)
	var phase := Room.phase()
	var in_game := phase != "lobby" and phase != "gameOver"
	var afford := points >= cost
	if _eyebrow:
		_eyebrow.text = _points_text(points).to_upper()
	_blurb.text = ("It gets shuffled into this game's deck straight away, so anyone might draw it. It stays in the room for the next game too." if in_game else "It goes into the deck for the next game in this room.") \
		+ " You earn Card Points when your card wins a round (1-3), when you win a game (2-5), when someone favourites your card (+1), when the card you favourited wins (+1), and for every hour you play (+10)."
	var prompt := _kind == "prompt"
	# .mini-card (.prompt: red with paper text)
	var sb := UI.pad(UI.box(Color("#e8472b") if prompt else Color("#fbf8f1"), 10, 2, UI.INK), 12, 12)
	sb.shadow_color = Color(0, 0, 0, 0.18)
	sb.shadow_size = 9
	sb.shadow_offset = Vector2(0, 8)
	_mini.add_theme_stylebox_override("panel", sb)
	var fg := Color("#fbf8f1") if prompt else Color("#16130f")
	_mini_text.add_theme_color_override("font_color", fg)
	_mini_foot.add_theme_color_override("font_color", Color(fg, 0.6))
	if clean != "":
		_mini_text.text = RegEx.create_from_string("_+").sub(clean, "_____", true) if prompt else clean
	else:
		_mini_text.text = "Nobody warned me about _." if prompt else "A suspiciously damp handshake."
	_field_label.text = ("Prompt (use _ for each blank)" if prompt else "Answer").to_upper()
	_box.placeholder_text = "My therapist charges extra for _." if prompt else "Something funny, short and versatile."
	_count.text = problem if problem != "" else "%d/140" % clean.length()
	_need.visible = not afford
	var short := cost - points
	_need.text = "You need %d more point%s. Win some rounds!" % [short, "" if short == 1 else "s"]
	_create.text = ("Create for %d pt%s" % [cost, "s" if cost > 1 else ""]).to_upper()
	_create.disabled = _busy or not afford or problem != "" or clean.length() < 2


func _make() -> void:
	var clean := _clean()
	if NopeOverlay.nope(self, clean):
		return
	_busy = true
	_update()
	var ok: bool = await Room.run("write", {"kind": _kind, "text": clean})
	_busy = false
	if not is_inside_tree():
		return
	if ok:
		close()
	else:
		_update()
