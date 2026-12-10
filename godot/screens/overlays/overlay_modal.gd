extends Modal
## Modal, kept centred on the height it is about to have. (Modal._layout centres the panel on its
## size before the new minimum size has propagated, and its deal-in tween then holds that first
## position, so a dialog whose contents settle after opening ends up too high. The dialogs here
## extend this until modal.gd does the same.)

var _age := 0.0


func _centre_y() -> float:
	return roundf((get_viewport_rect().size.y - (_scroll.custom_minimum_size.y + 56)) / 2)


func _layout() -> void:
	super()
	_panel.position.y = _centre_y()


func _process(d: float) -> void:
	super(d)
	_age += d
	# after the deal-in animation, glide to the centre if the contents changed height
	if _age > 0.35:
		var want := _centre_y()
		if absf(_panel.position.y - want) > 0.5:
			_panel.position.y = lerpf(_panel.position.y, want, 1.0 - exp(-d * 24.0))
		else:
			_panel.position.y = want
