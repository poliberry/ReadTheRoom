class_name TauriImport
## One-time hand-over from the old desktop app. Its last release (src-tauri/src/migrate.rs)
## downloads this app in its place and leaves user://migrate.json behind:
## {"session": "...", "settings": {...the web's rtr.settings...}}.
## Both are taken in on the first launch and the file is removed. Anything this app already has
## (a session from signing in here, saved settings) wins over the old app's.

const FILE := "user://migrate.json"


## Called by Auth and Prefs before they read their own files; only the first call does anything.
static func run() -> void:
	if not FileAccess.file_exists(FILE):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	if not data is Dictionary:
		return
	var session = data.get("session")
	if session is String and session != "" and not FileAccess.file_exists("user://session.cfg"):
		var auth := ConfigFile.new()
		auth.set_value("auth", "session", session)
		auth.save("user://session.cfg")
	var settings = data.get("settings")
	if settings is Dictionary and not FileAccess.file_exists("user://settings.cfg"):
		var prefs := ConfigFile.new()
		for key in settings:
			var v = _like(settings[key], Prefs.DEFAULTS.get(key))
			if v != null:
				prefs.set_value("prefs", key, v)
		prefs.save("user://settings.cfg")


## value as the type of the setting's default, or null when it doesn't fit (or isn't a setting).
static func _like(value: Variant, default: Variant) -> Variant:
	match typeof(default):
		TYPE_BOOL:
			return value if value is bool else null
		TYPE_FLOAT:
			return clampf(float(value), 0.0, 1.0) if (value is float or value is int) else null
		TYPE_STRING:
			return value if value is String and value != "" else null
	return null
