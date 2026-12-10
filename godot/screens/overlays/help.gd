extends "res://screens/overlays/overlay_modal.gd"
## The web's HowToPlay (src/screens/Overlays.tsx): the four steps of a round and the shortcuts.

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
