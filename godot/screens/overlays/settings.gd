extends "res://screens/overlays/overlay_modal.gd"
## The web's SettingsModal (src/screens/Overlays.tsx): Audio, Look, Graphics, Gameplay and System
## tabs over Prefs (the same keys as src/lib/settings.ts), "Reset to defaults" and Done.

const Kit := preload("res://screens/overlays/kit.gd")
const LookTab := preload("res://screens/overlays/look_tab.gd")

var _tab := "audio"
var _content: VBoxContainer


func _init() -> void:
	super("Settings", "Options")
	var top := UI.vbox(10)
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
	foot.add_child(UI.spacer())
	var done := UI.button("Done", "dark")
	done.pressed.connect(close)
	foot.add_child(done)
	body.add_child(foot)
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
		Kit.row("Music style", "Shuffle picks a different one each game", _seg("musicStyle", [["chill", "Chill"], ["pop", "Pop"], ["edm", "EDM"], ["shuffle", "Shuffle"]])),
		Kit.row("Room YouTube music", "In private rooms, play the YouTube playlist the host picked instead", _switch("roomMusic")),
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
	])


## The web's SystemTab, as the desktop app shows it. This build can't update itself or talk to
## Discord yet, so those controls are shown switched off and disabled (as the web does when the
## desktop app lacks them).
func _system() -> void:
	var version := str(ProjectSettings.get_setting("application/config/version"))
	var check := Kit.icon_first(UI.button("Check now", "card", "sm", "refresh"))
	check.disabled = true
	var auto := _switch("autoUpdate")
	auto.disabled = true
	var discord := Switch.new(false)
	discord.disabled = true
	var join := Switch.new(false)
	join.disabled = true
	_add([
		Kit.row("Version " + version, "This build doesn't update itself. Grab new versions from the releases page.", check),
		Kit.row("Download updates automatically", "You'll still choose when to restart", auto),
		Kit.row("Discord status", "Not in this version of the desktop app yet", discord),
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


func _seg(key: String, options: Array) -> Seg:
	var s := Seg.new(options, str(Prefs.get_value(key)))
	s.changed.connect(func(v: String): Prefs.set_value(key, v))
	return s
