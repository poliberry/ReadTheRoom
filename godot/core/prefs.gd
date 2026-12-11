extends Node
## Player settings kept on this computer. Same names and defaults as the web version's settings
## (src/lib/settings.ts), so the two can be compared line by line.

signal changed(key: String)

const FILE := "user://settings.cfg"
const DEFAULTS := {
	"volume": 0.7,  # 0..1
	"musicVolume": 0.6,  # 0..1, relative to volume
	"musicStyle": "chill",  # chill | pop | edm | shuffle
	"roomMusic": true,  # play a private room's music when the host has picked some
	"sfxVolume": 0.8,  # 0..1, relative to volume
	"uiSounds": true,  # hover/click/toggle sounds in menus
	"autoUpdate": true,
	"discordPresence": true,
	"discordJoin": true,
	"hallNsfw": false,  # show 18+ rounds in the hall of fame
	"muted": false,
	"quality": "high",  # low | medium | high
	"reduceMotion": false,
	"fullscreen": false,
	"doubleClickPlay": true,
	"confirmLeave": true,
	"tableHints": true,
	"buttonPrompts": "auto",  # auto | keyboard | xbox | playstation: which button glyphs to show
	"rumble": true,  # controller vibration
	"cardTheme": "classic",
	"cardFont": "archivo",
	"cardStyle": "classic",
	"tableTheme": "navy",
	"uiFont": "archivo",
}

var _cfg := ConfigFile.new()


func _ready() -> void:
	TauriImport.run()
	_cfg.load(FILE)
	if get_value("fullscreen"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func get_value(key: String) -> Variant:
	return _cfg.get_value("prefs", key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if get_value(key) == value:
		return
	_cfg.set_value("prefs", key, value)
	_cfg.save(FILE)
	if key == "fullscreen":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)
	changed.emit(key)


## Puts every setting back to its default.
func reset() -> void:
	for key in DEFAULTS:
		set_value(key, DEFAULTS[key])
