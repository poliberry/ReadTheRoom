extends Node
## Player settings kept on this computer.

signal changed(key: String)

const FILE := "user://settings.cfg"
const DEFAULTS := {
	"volume": 0.8,
	"music": 0.5,
	"sfx": 0.8,
	"fullscreen": false,
	"quality": "high",
	"reduce_motion": false,
}

var _cfg := ConfigFile.new()


func _ready() -> void:
	_cfg.load(FILE)
	if get_value("fullscreen"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func get_value(key: String) -> Variant:
	return _cfg.get_value("prefs", key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	_cfg.set_value("prefs", key, value)
	_cfg.save(FILE)
	if key == "fullscreen":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)
	changed.emit(key)
