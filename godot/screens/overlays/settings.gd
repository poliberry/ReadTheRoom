extends "res://screens/overlays/overlay_modal.gd"
## Audio, Look, Graphics, Gameplay and System tabs over Prefs, "Reset to defaults" and Done.

const Kit := preload("res://screens/overlays/kit.gd")
const LookTab := preload("res://screens/overlays/look_tab.gd")

var _tab := "audio"
var _content: VBoxContainer


func _init() -> void:
	super("Settings", "Options")
	var top := UI.vbox(4)
	var seg := Seg.new([["audio", "Audio"], ["look", "Look"], ["graphics", "Graphics"], ["gameplay", "Gameplay"], ["system", "System"]], _tab, false, true)
	seg.changed.connect(func(v: String):
		_tab = v
		_show())
	top.add_child(seg)
	_content = UI.vbox(0)
	_content.custom_minimum_size.y = 180
	top.add_child(_content)
	body.add_child(top)

	var foot := UI.hbox(10)
	var reset := Kit.link("Reset to defaults")
	reset.pressed.connect(func():
		Prefs.reset()
		_show())
	foot.add_child(reset)
	var report := Kit.link("Report a problem")
	report.pressed.connect(func():
		close()
		Report.open())
	foot.add_child(report)
	foot.add_child(UI.spacer())
	var done := UI.button("Done", "dark")
	done.pressed.connect(close)
	foot.add_child(done)
	footer.add_child(foot)
	_show()


## Opens on a tab ("audio", "look", "graphics", "gameplay", "system").
func show_tab(tab: String) -> void:
	_tab = tab
	for c in body.get_child(0).get_children():
		if c is Seg:
			c.select(tab)
	_show()


func _show() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	match _tab:
		"audio":
			_audio()
		"look":
			_content.add_child(LookTab.new())
		"graphics":
			_graphics()
		"gameplay":
			_gameplay()
		"system":
			_system()


func _add(rows: Array) -> void:
	for i in rows.size():
		if i > 0:
			_content.add_child(Kit.divider())
		_content.add_child(rows[i])


func _audio() -> void:
	_add([
		_volume("Master volume", "volume"),
		_volume("Music", "musicVolume"),
		Kit.wide_row("Music style", "Shuffle picks a different one each game", _seg("musicStyle", [["score", "Score"], ["chill", "Chill"], ["pop", "Pop"], ["edm", "EDM"], ["shuffle", "Shuffle"]], true)),
		Kit.row("Room music", "In private rooms, play the music pack the host picked instead", _switch("roomMusic")),
		Kit.row("Soundboard", "Hear the clips people play from the soundboard", _switch("soundboard")),
		_volume("Effects", "sfxVolume"),
		Kit.row("Menu sounds", "Clicks and blips when you use buttons and menus", _switch("uiSounds")),
		Kit.row("Mute all sound", "", _switch("muted")),
	])


func _graphics() -> void:
	_add([
		Kit.row("Quality", "Turn this down if the game runs slowly", _seg("quality", [["low", "Low"], ["medium", "Med"], ["high", "High"]])),
		Kit.row("Fullscreen", "", _switch("fullscreen")),
		Kit.row("Reduce motion", "Turns off most menu animations", _switch("reduceMotion")),
	])


func _gameplay() -> void:
	_add([
		Kit.row("Double-click to play", "Double-click a card to play it without confirming", _switch("doubleClickPlay")),
		Kit.row("Show tips", "Small reminders under the round banner", _switch("tableHints")),
		Kit.row("Ask before leaving a game", "", _switch("confirmLeave")),
		Kit.row("Button prompts", "Auto shows the buttons of what you used last", _seg("buttonPrompts", [["auto", "Auto"], ["keyboard", "Keys"], ["xbox", "Xbox"], ["playstation", "PS"]])),
		Kit.row("Controller vibration", "A buzz on your turn and when you win", _switch("rumble")),
	])


## The System tab: the version, checking for updates (Updates), and Discord.
func _system() -> void:
	var version_row := Kit.row("Version " + Updates.current, " ", UI.hbox(0))
	var hint: Label = version_row.get_child(0).get_child(0).get_child(1)
	var slot: Control = version_row.get_child(0).get_child(-1)
	var render := func():
		if not is_instance_valid(hint):
			return
		hint.text = _update_hint()
		for c in slot.get_children():
			c.queue_free()
		var b: Button
		match Updates.status:
			"ready":
				b = UI.button("Restart now", "primary", "sm")
				b.pressed.connect(func(): Updates.install_and_restart())
			"available":
				b = UI.button("Download", "primary", "sm")
				b.pressed.connect(func(): Updates.download())
			_:
				b = Kit.icon_first(UI.button("Check now", "card", "sm", "refresh"))
				b.disabled = Updates.status in ["unsupported", "checking", "downloading", "installing"]
				b.pressed.connect(func(): Updates.check())
		slot.add_child(b)
	Updates.changed.connect(render)
	version_row.tree_exiting.connect(func(): Updates.changed.disconnect(render))
	render.call()
	var auto := _switch("autoUpdate")
	auto.disabled = not Updates.supported()
	# Discord: live when this build has a Discord client id (Discord.available())
	var has_discord: bool = Discord.available()
	var presence_on: bool = has_discord and bool(Prefs.get_value("discordPresence"))
	var discord := Switch.new(presence_on)
	discord.disabled = not has_discord
	var join := Switch.new(presence_on and bool(Prefs.get_value("discordJoin")))
	join.disabled = not presence_on
	discord.changed.connect(func(on: bool):
		Prefs.set_value("discordPresence", on)
		join.disabled = not on
		join.on = on and bool(Prefs.get_value("discordJoin"))
		join.queue_redraw())
	join.changed.connect(func(on: bool): Prefs.set_value("discordJoin", on))
	_add([
		version_row,
		Kit.row("Download updates automatically", "You'll still choose when to restart", auto),
		Kit.row("Discord status", "Show what you're playing on your Discord profile" if has_discord else "Not in this build", discord),
		Kit.row("Discord join button", "Friends can join your online game from your Discord profile", join),
	])


## A 0-100% slider row; the hint shows the value as it moves.
func _volume(title: String, key: String) -> Control:
	var v := float(Prefs.get_value(key))
	var s := UI.slider(v)
	s.custom_minimum_size.x = 200
	var r := Kit.row(title, "%d%%" % roundi(v * 100), s)
	var hint: Label = r.get_child(0).get_child(0).get_child(1)
	s.value_changed.connect(func(nv: float):
		hint.text = "%d%%" % roundi(nv * 100)
		Prefs.set_value(key, snappedf(nv, 0.01)))
	return r


func _switch(key: String) -> Switch:
	var sw := Switch.new(bool(Prefs.get_value(key)))
	sw.changed.connect(func(on: bool): Prefs.set_value(key, on))
	return sw


func _seg(key: String, options: Array, block := false) -> Seg:
	var s := Seg.new(options, str(Prefs.get_value(key)), false, block)
	s.changed.connect(func(v: String): Prefs.set_value(key, v))
	return s


func _update_hint() -> String:
	match Updates.status:
		"unsupported":
			return "This build doesn't update itself. Grab new versions from the releases page."
		"idle":
			return "Checks for new versions when the game starts."
		"checking":
			return "Checking…"
		"available":
			return "Version %s is available." % Updates.version
		"downloading":
			return "Downloading %s… %d%%" % [Updates.version, roundi(Updates.progress * 100)]
		"ready":
			return "Version %s is ready. Restart to finish." % Updates.version
		"installing":
			return "Installing…"
		"error":
			return Updates.error if Updates.error else "Couldn't check for updates. Are you online?"
	return "You're up to date."
