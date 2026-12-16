extends "res://screens/overlays/overlay_modal.gd"
## The four steps of a round and the shortcuts.

const Kit := preload("res://screens/overlays/kit.gd")
const STEPS := [
	["01", "Flip a prompt", "Each round, one player is the judge. A red prompt card is flipped over."],
	["02", "Play your answers", "Everyone else plays a card from their hand. Some prompts ask for two cards."],
	["03", "Judge picks a winner", "The answers are shuffled so nobody knows who played what. The judge picks their favorite."],
	["04", "Next judge", "The winner gets a point and the next player becomes judge. First to the target score wins."],
]


func _init() -> void:
	super("How to play", "Rules", true)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	for s in STEPS:
		var tile := Kit.tile(16)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := UI.hbox(12)
		var n := Kit.display(s[0], 38, UI.ACCENT)
		n.custom_minimum_size.x = 48
		n.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(n)
		var text := UI.vbox(4)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_child(UI.label(s[1], 16, 800, UI.INK))
		var d := UI.label(s[2], 14, 600, UI.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.add_theme_constant_override("line_spacing", 3)
		text.add_child(d)
		row.add_child(text)
		tile.add_child(row)
		grid.add_child(tile)
	body.add_child(grid)
	body.add_child(_chaos())
	body.add_child(_controls())

	var foot := UI.hbox(4)
	foot.add_child(UI.label("Shortcuts: ", 13, 600, UI.MUTED))
	foot.add_child(Kit.kbd("1"))
	foot.add_child(UI.label("–", 13, 600, UI.MUTED))
	foot.add_child(Kit.kbd("9"))
	foot.add_child(UI.label(" select a card · ", 13, 600, UI.MUTED))
	foot.add_child(Kit.kbd("Enter"))
	foot.add_child(UI.label(" play · ", 13, 600, UI.MUTED))
	foot.add_child(Kit.kbd("Esc"))
	foot.add_child(UI.label(" menu", 13, 600, UI.MUTED))
	foot.add_child(UI.spacer())
	var ok := UI.button("Got it", "dark")
	ok.pressed.connect(close)
	foot.add_child(ok)
	body.add_child(UI.margin(foot, 0, 4, 0, 0))


## The controls on the keyboard and on Xbox and PlayStation controllers, as their glyphs.
const CONTROLS := [
	["move", "Move between cards"], ["rtr_select", "Pick a card"], ["rtr_confirm", "Play / crown"],
	["rtr_back", "Clear your pick"], ["rtr_favourite", "Favourite"], ["rtr_react", "React"],
	["rtr_chat", "Chat"], ["rtr_hud", "Action bar"], ["rtr_pause", "Menu"], ["cancel", "Back"],
	["rtr_perk", "Perks (Chaos)"],
]


## Chaos, for rooms that turn it on.
func _chaos() -> Control:
	var tile := Kit.tile(14)
	var col := UI.vbox(6)
	var head := UI.hbox(8)
	head.add_child(UI.label("Chaos", 16, 800, UI.INK))
	head.add_child(UI.spacer())
	head.add_child(UI.label("A lobby setting: Off  ·  Some  ·  Lots", 12, 700, UI.MUTED))
	col.add_child(head)
	for line in [
		["Perks.", "Draft one of three at the start and hold up to two. Only you see which; your plate shows how many. Open them with the ⚡ button by your plate: a gold chip to double or nothing, a veto, a peek, a bribe, a pickpocket and more."],
		["Table events.", "Some rounds a card flips off the red Chaos deck: Double Points, Hot Potato (15 seconds, and the last card played scores nothing), Blackout (your hand is face down), Mutiny (no judge: everyone votes) and others."],
		["Votes.", "When a vote opens, pick a choice on its panel, or the answer itself on the table. You can change it until the clock runs out."],
		["Match point.", "If two players start a round one point from winning, it's Sudden Death: only they play, and the winner takes the game."],
	]:
		var l := RichTextLabel.new()
		l.bbcode_enabled = true
		l.fit_content = true
		l.scroll_active = false
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_override("normal_font", UI.font(600))
		l.add_theme_font_override("bold_font", UI.font(800))
		l.add_theme_font_size_override("normal_font_size", 13)
		l.add_theme_font_size_override("bold_font_size", 13)
		l.add_theme_color_override("default_color", UI.MUTED)
		l.text = "[b][color=#%s]%s[/color][/b] %s" % [UI.INK.to_html(false), line[0], line[1]]
		col.add_child(l)
	tile.add_child(col)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return UI.margin(tile, 0, 14, 0, 0)


func _controls() -> Control:
	var tile := Kit.tile(14)
	var col := UI.vbox(8)
	var head := UI.hbox(8)
	head.add_child(UI.label("Controls", 16, 800, UI.INK))
	head.add_child(UI.spacer())
	head.add_child(UI.label("Keyboard  ·  Xbox  ·  PlayStation", 12, 700, UI.MUTED))
	col.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 8  # two lists side by side: what it does, then its three glyphs
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	for c in CONTROLS:
		var l := UI.label(c[1], 13, 700, UI.INK)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		grid.add_child(l)
		for style in Pad.STYLES:
			var g := Glyph.new(c[0], 24, style)
			var box := CenterContainer.new()  # (keeps the cell when a style has no glyph)
			box.custom_minimum_size = Vector2(40, 26)
			box.add_child(g)
			grid.add_child(box)
	col.add_child(grid)
	tile.add_child(col)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return UI.margin(tile, 0, 14, 0, 0)
