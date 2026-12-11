class_name WriteCardButton
extends DockButton
## The table dock's "Write a card" button (the web's <WriteCardButton>, src/ui/WriteCard.tsx):
## a round pencil button with your Card Points on a mustard badge. It keeps the count up to
## date from Room by itself; connect `pressed` to open the write-a-card dialog.


func _init() -> void:
	super("edit", "Write a card with Card Points")
	# the badge in Card Point mustard, not the unread red
	_badge.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.MUSTARD, 999, 2, UI.INK), 5, 0))
	_badge_label.add_theme_color_override("font_color", UI.INK)


func _ready() -> void:
	Room.updated.connect(refresh)
	refresh()


## Shows the current Card Points (called on every room update).
func refresh() -> void:
	var n := int(Room.me().get("cardPoints", 0))
	tooltip_text = "Write a card with Card Points (you have %d)" % n
	if _badge_label.text != str(n):
		set_badge(str(n))
