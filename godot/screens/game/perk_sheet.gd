extends Modal
## Your perks, as cards on the table: draft one of three, use the ones you hold, see what you peeked at, buy another (Chaos on Lots).
## Each use goes to the server and the sheet closes; what's allowed when follows shared/chaos.ts, and the server has the last word.

## id -> [icon, name, what it does], as shared/chaos.ts has them.
const PERKS := {
	"pickpocket": ["🫳", "Pickpocket", "Swap a card from your hand with a random face-down answer on the table."],
	"double": ["🎲", "Double or Nothing", "A gold chip on your pile: 2 points if it wins, lose 1 if it doesn't."],
	"veto": ["✋", "Veto", "Throw out the judge's prompt. They pick again from 2 new ones."],
	"peek": ["👀", "Peek", "See one random answer that's been played (not whose it is)."],
	"bribe": ["💰", "Bribe", "Pin 1–3 Card Points to your pile. If it wins, the judge keeps them."],
	"puppet": ["🎭", "Puppet Master", "See 3 of a player's cards and choose which one they play."],
	"object": ["⚖️", "I Object!", "Lost a round? Call a vote between the winner and your card."],
	"armour": ["🛡️", "Plot Armour", "Blocks the next Pickpocket, Puppet Master or Bankrupt aimed at you."],
}

var _selected: Array = []
var _targeting := false
var _key := ""


func _init(selected: Array) -> void:
	_selected = selected.duplicate()
	var c := Room.chaos_view()
	super("Draft a perk" if Room.chaos.get("draft") is Array else "Your perks", "Chaos · %s" % ("Lots" if c.get("level") == "lots" else "Some"), true)
	_fill()


func _ready() -> void:
	super()
	Room.updated.connect(_on_update)


func _on_update() -> void:
	if Room.chaos.is_empty() or Room.phase() in ["lobby", "gameOver", ""]:
		close()
		return
	_fill()


func _go(req: Dictionary) -> void:
	Sfx.play("play")
	Room.perk(req)
	close()


func _fill() -> void:
	var m := Room.chaos
	var v := Room.view
	var c := Room.chaos_view()
	var me := Room.me()
	var points := int(me.get("cardPoints", 0))
	var key := JSON.stringify([m, v.get("phase"), c.get("vetoBy"), points, _targeting, (v.get("players", []) as Array).map(func(p): return [p.id, p.get("submitted", false)])])
	if key == _key:
		return
	_key = key
	for ch in body.get_children():
		body.remove_child(ch)
		ch.queue_free()
	var phase := Room.phase()
	var me_id := Auth.my_id()
	var draft: Variant = m.get("draft")
	var perks: Array = m.get("perks", []) if m.get("perks") is Array else []

	if m.get("peek") is Array:
		var tile := _tile(16)
		var col := UI.vbox(4)
		col.add_child(UI.eyebrow("👀 You peeked"))
		for card in m.peek:
			var l := UI.label("“%s”" % card.get("text", ""), 20, 800, UI.INK)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(l)
		tile.add_child(col)
		body.add_child(tile)

	if draft is Array:
		body.add_child(_help("Pick one to keep. Only you see which."))
		var row := UI.hbox(14)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		for p in draft:
			var id := str(p)
			var pick := UI.button("Keep", "mustard", "md")
			pick.pressed.connect(func(): _go({"draft": id}))
			row.add_child(_perk_card(id, pick))
		body.add_child(UI.margin(row, 0, 0, 0, 8))
		return

	if perks.is_empty():
		body.add_child(_help("No perks right now." + (" Win two in a row, catch up from last place, or buy one." if c.get("level") == "lots" else "")))
	else:
		var playing: bool = phase == "submitting" and not Room.judge_sits() and not Room.benched() and not me.get("waiting", false)
		var when := {
			"pickpocket": playing, "double": playing, "peek": playing, "bribe": playing, "puppet": playing,
			"veto": phase == "submitting" and v.get("czarId") != me_id and c.get("vetoBy") == null,
			"object": phase == "reveal" and not m.get("objected", false) and v.get("roundWinnerId") != me_id and v.get("czarId") != me_id,
			"armour": false,
		}
		var used: Array = m.get("used", []) if m.get("used") is Array else []
		var targets := (v.get("players", []) as Array).filter(func(p):
			return p.id != me_id and not p.get("submitted", false) and not p.get("waiting", false) and (p.id != v.get("czarId") or c.get("event") == "mutiny"))
		var row := UI.hbox(14)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		for p in perks:
			var id := str(p)
			var on: bool = when.get(id, false) and not used.has(id)
			var action: Control
			if id == "armour":
				action = UI.tag("Always on", UI.INK, UI.PAPER)
				action.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			elif id == "bribe":
				var amounts := UI.hbox(6)
				amounts.alignment = BoxContainer.ALIGNMENT_CENTER
				for n in [1, 2, 3]:
					var b := UI.button(str(n), "mustard", "sm")
					b.disabled = not on or points < n
					b.tooltip_text = "Pin %d Card Point%s to your pile" % [n, "" if n == 1 else "s"]
					b.pressed.connect(func(): _go({"use": "bribe", "amount": n}))
					amounts.add_child(b)
				action = amounts
			elif id == "puppet":
				var b := UI.button("Use", "mustard", "md")
				b.disabled = not on or targets.is_empty()
				b.pressed.connect(func():
					_targeting = not _targeting
					_fill.call_deferred())
				action = b
			else:
				var b := UI.button("Use", "mustard", "md")
				b.disabled = not on
				b.pressed.connect(func():
					var req := {"use": id}
					if id == "pickpocket" and not _selected.is_empty():
						req.card = _selected[0]  # the hand card you picked goes onto the table
					_go(req))
				action = b
			row.add_child(_perk_card(id, action))
		body.add_child(UI.margin(row, 0, 0, 0, 8))
		if _targeting:
			var tile := _tile(14)
			var col := UI.vbox(8)
			col.add_child(UI.eyebrow("Whose card do you choose?"))
			var names := HFlowContainer.new()
			names.add_theme_constant_override("h_separation", 8)
			names.add_theme_constant_override("v_separation", 8)
			for t in targets:
				var b := UI.button(str(t.get("name", "")), "card", "sm")
				var tid := str(t.id)
				b.pressed.connect(func(): _go({"use": "puppet", "target": tid}))
				names.add_child(b)
			col.add_child(names)
			tile.add_child(col)
			body.add_child(tile)

	var shop: Variant = c.get("shop")
	if shop != null and perks.size() < 2 and phase in ["choosing", "submitting"] and not (c.get("suddenDeath") is Array):
		var buy := UI.button("Buy a random perk · %d Card Points" % int(shop), "dark", "md", "bolt")
		buy.disabled = points < int(shop)
		buy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		buy.pressed.connect(func(): _go({"buy": true}))
		body.add_child(buy)
		if buy.disabled:
			body.add_child(_help("You have %d." % points))


func _help(text: String) -> Label:
	var l := UI.label(text, 14, 600, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


## A perk as a playing card: its mark, its name, what it does, and its button along the bottom.
func _perk_card(id: String, action: Control) -> Control:
	var p: Array = PERKS.get(id, ["⚡", id.capitalize(), ""])
	var card := _tile(16)
	card.custom_minimum_size = Vector2(224, 300)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var col := UI.vbox(8)
	var top := UI.hbox(6)
	top.add_child(UI.eyebrow("Perk", UI.ACCENT))
	top.add_child(UI.spacer())
	top.add_child(UI.eyebrow("⚡", UI.ACCENT))
	col.add_child(top)
	var icon := UI.label(p[0], 54, 500, Color.WHITE)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(icon)
	var nm := UI.heading(p[1], 24, UI.INK, 75)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(nm)
	var text := UI.label(p[2], 13, 600, UI.MUTED)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(text)
	action.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if action is PanelContainer else Control.SIZE_FILL
	col.add_child(action)
	card.add_child(col)
	return card


## Card stock lying on the sheet: a paper panel with a shadow shallow enough to stay inside the scroll area.
static func _tile(padding: int) -> PanelContainer:
	var p := UI.paper(padding, 14)
	UI.shadow(p.get_theme_stylebox("panel") as StyleBoxFlat, 5, 3, 0.22)
	return p
