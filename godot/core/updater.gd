extends Node
## Auto-updates for the desktop builds (the web's src/lib/updater.ts).
##
## On launch, and every few hours while the game is open, look on GitHub for a newer
## "vX.Y.Z-stable" release: those are this app's releases (the old Tauri app's are plain
## "vX.Y.Z"). Its godot.json lists one build per platform with a SHA-256. With "Download updates
## automatically" on, the build downloads in the background; nothing restarts on its own, so a game
## in progress is never interrupted. "Restart now" quits, and a small script swaps the new build in
## where this one is and starts it.
##
## Test hooks (never set in real use): RTR_UPDATE_FEED replaces the GitHub releases URL,
## RTR_UPDATE_FORCE=1 allows updates from the editor, RTR_UPDATE_AUTOINSTALL=1 restarts as soon as
## a download is ready.

signal changed

const REPO := "poliberry/ReadTheRoom"
const CHECK_EVERY_S := 4 * 60 * 60
const DIR := "user://updates"
const TAG := "^v(\\d+)\\.(\\d+)\\.(\\d+)-stable$"

## unsupported | idle | checking | upToDate | available | downloading | ready | installing | error
var status := "unsupported"
var current := str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
var version := ""
var notes := ""
var progress := 0.0  ## 0..1 while downloading
var error := ""
var dismissed := false
## The game server says this build is too old to play (its /config minVersion): the notice can't be
## put off, and the update downloads straight away.
var required := false
var min_version := ""

var _asset: Dictionary = {}  ## this platform's entry from godot.json: name, url, sha256, size
var _file := ""  ## the downloaded build, once checked
var _download: HTTPRequest


func _ready() -> void:
	_clean_old()
	_check_min_version.call_deferred()
	if not supported():
		return
	status = "idle"
	get_tree().create_timer(4.0).timeout.connect(func(): check(true))
	var t := Timer.new()
	t.wait_time = CHECK_EVERY_S
	t.autostart = true
	t.timeout.connect(func(): check(true))
	add_child(t)


## Exported desktop builds update themselves; the editor and other platforms don't.
func supported() -> bool:
	if platform_key() == "":
		return false
	return OS.has_feature("template") or OS.get_environment("RTR_UPDATE_FORCE") == "1"


## The key for this build in godot.json. On Linux the game comes as an AppImage, or as the plain
## program (for installs like the old .deb's in /usr/bin, where an AppImage would need FUSE).
static func platform_key() -> String:
	match OS.get_name():
		"Windows":
			return "windows-x86_64"
		"macOS":
			return "macos-universal"
		"Linux":
			return "linux-x86_64-appimage" if _appimage_wanted() else "linux-x86_64"
	return ""


## Linux: running as an AppImage, or as the plain program from a file named like one (the old
## app's move put the plain program in place of its AppImage).
static func _appimage_wanted() -> bool:
	return OS.get_environment("APPIMAGE") != "" or install_path().to_lower().ends_with(".appimage")


## The plain program sitting where an AppImage was: the current release's AppImage replaces it,
## even with no newer version out.
static func _needs_repack() -> bool:
	return OS.get_name() == "Linux" and OS.get_environment("APPIMAGE") == "" and _appimage_wanted()


## The file an update replaces. Inside an AppImage the running program is an unpacked copy, so
## it's the AppImage itself.
static func install_path() -> String:
	var appimage := OS.get_environment("APPIMAGE")
	return appimage if appimage != "" else OS.get_executable_path()


## quiet: a background check, so failures (offline etc.) don't nag the player.
func check(quiet := false) -> void:
	if status in ["unsupported", "checking", "downloading", "installing"]:
		return
	if status == "ready" or (status == "available" and not _asset.is_empty()):
		if not quiet:
			dismissed = false
			changed.emit()
		return
	_to("checking")
	error = ""
	var found := await _latest()
	if found.has("error"):
		error = found.error
		_to("idle" if quiet else "error")
		return
	if found.is_empty():
		_to("upToDate")
		return
	version = found.version
	notes = found.notes
	_asset = found.asset
	dismissed = false
	_to("available")
	if Prefs.get_value("autoUpdate") or required:
		download()


## Finds the newest stable release that's newer than this build and has a build for this
## platform: {version, notes, asset}, {} when we're up to date, or {error}.
func _latest() -> Dictionary:
	var feed := OS.get_environment("RTR_UPDATE_FEED")
	var url := feed if feed else "https://api.github.com/repos/%s/releases?per_page=30" % REPO
	var r := await _fetch(url)
	if r.error:
		return {"error": r.error}
	var list = JSON.parse_string(r.text)
	if not (list is Array):
		return {"error": "The releases list didn't make sense."}
	var re := RegEx.create_from_string(TAG)
	var best: Dictionary = {}
	var best_v := _parse(current)
	var repack := _needs_repack()
	for rel in list:
		if not (rel is Dictionary) or rel.get("draft") or rel.get("prerelease"):
			continue
		var m := re.search(str(rel.get("tag_name", "")))
		if m == null:
			continue  # an old-app release (vX.Y.Z), or something else
		var v := [int(m.get_string(1)), int(m.get_string(2)), int(m.get_string(3))]
		if _newer(v, best_v) or (repack and best.is_empty() and v == best_v):
			best_v = v
			best = rel
	if best.is_empty():
		return {}
	var manifest_url := ""
	for a in best.get("assets", []):
		if a is Dictionary and a.get("name") == "godot.json":
			manifest_url = str(a.get("browser_download_url", ""))
	if manifest_url == "":
		return {}  # still uploading: next time
	var m2 := await _fetch(manifest_url)
	if m2.error:
		return {"error": m2.error}
	var manifest = JSON.parse_string(m2.text)
	if not (manifest is Dictionary) or not (manifest.get("platforms") is Dictionary):
		return {"error": "The update's details didn't make sense."}
	var asset = manifest.platforms.get(platform_key())
	if asset == null and platform_key() == "linux-x86_64-appimage" and not repack:
		asset = manifest.platforms.get("linux-x86_64")  # a release from before the AppImage
	if not (asset is Dictionary) or not asset.get("url") or not asset.get("sha256"):
		return {}  # no build for this platform in that release
	return {"version": "%d.%d.%d" % best_v, "notes": str(best.get("body", "")), "asset": asset}


func download() -> void:
	if _asset.is_empty() or status in ["downloading", "ready", "installing"]:
		return
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := DIR.path_join(str(_asset.get("name", "update.bin")).get_file())
	progress = 0.0
	_to("downloading")
	_download = HTTPRequest.new()
	_download.download_file = path
	_download.use_threads = true
	add_child(_download)
	var err := _download.request(str(_asset.url), PackedStringArray(["User-Agent: ReadTheRoom-Updater"]))
	if err != OK:
		_fail("Couldn't start the download.")
		return
	var res: Array = await _download.request_completed
	_download.queue_free()
	_download = null
	if res[0] != HTTPRequest.RESULT_SUCCESS or int(res[1]) >= 400:
		_fail("The download didn't finish. Are you online?")
		return
	if FileAccess.get_sha256(path) != str(_asset.sha256).to_lower():
		DirAccess.remove_absolute(path)
		_fail("The download was damaged. Try again.")
		return
	_file = path
	progress = 1.0
	_to("ready")
	if OS.get_environment("RTR_UPDATE_AUTOINSTALL") == "1":
		install_and_restart()


func _process(_d: float) -> void:
	if _download and status == "downloading":
		var total := _download.get_body_size()
		if total > 0:
			var p := clampf(float(_download.get_downloaded_bytes()) / total, 0.0, 1.0)
			if absf(p - progress) >= 0.01:
				progress = p
				changed.emit()


## Quits, and a small script puts the new build where this one is, then starts it.
func install_and_restart() -> void:
	if status == "available":
		await download()
	if status != "ready" or _file == "":
		return
	_to("installing")
	var err := _launch_installer(ProjectSettings.globalize_path(_file))
	if err:
		_fail(err)
		return
	get_tree().quit()


func dismiss() -> void:
	if required:
		return
	dismissed = true
	changed.emit()


## Asks the game server which builds may still play. Too old: the update is required.
func _check_min_version() -> void:
	var r: Api.Result = await Api.get_json("/config", false)
	if not (r.ok and r.data is Dictionary):
		return
	var need := str(r.data.get("minVersion", ""))
	if need == "" or not older(current, need):
		return
	min_version = need
	required = true
	dismissed = false
	changed.emit()
	if not supported():
		return
	if status == "available":
		download()
	else:
		check(false)


## True when version a comes before version b ("0.9.1" < "0.10.0").
static func older(a: String, b: String) -> bool:
	var x := a.split(".")
	var y := b.split(".")
	for i in range(maxi(x.size(), y.size())):
		var p := int(x[i]) if i < x.size() else 0
		var q := int(y[i]) if i < y.size() else 0
		if p != q:
			return p < q
	return false


# ---------------------------------------------------------------- swapping the build in


## Starts the script that waits for us to close, swaps the build in and starts it. "" when it's
## on its way; otherwise what went wrong.
func _launch_installer(new_file: String) -> String:
	var exe := OS.get_executable_path()
	var pid := OS.get_process_id()
	var dir := ProjectSettings.globalize_path(DIR)
	match OS.get_name():
		"Windows":
			var target := exe.replace("/", "\\")
			var src := new_file.replace("/", "\\")
			var elevate := not _writable(exe.get_base_dir())
			# Started elevated (an install in Program Files), "start" would run the game as admin
			# too, so it's started through Explorer, which runs it as the player.
			var run_cmd := ('explorer.exe "%s"' % target) if elevate else ('start "" "%s"' % target)
			var script := "\r\n".join([
				"@echo off",
				":wait",
				"tasklist /FI \"PID eq %d\" 2>NUL | find \"%d\" >NUL && (timeout /t 1 /nobreak >NUL & goto wait)" % [pid, pid],
				"move /Y \"%s\" \"%s\" >NUL || exit /b 1" % [src, target],
				run_cmd,
				"",
			])
			var cmd := dir.path_join("install.cmd").replace("/", "\\")
			if not _write(cmd, script):
				return "Couldn't prepare the update."
			if elevate:
				OS.create_process("powershell.exe", ["-NoProfile", "-WindowStyle", "Hidden", "-Command",
					"Start-Process cmd.exe -ArgumentList '/c','\"%s\"' -Verb RunAs -WindowStyle Hidden" % cmd])
			else:
				OS.create_process("cmd.exe", ["/c", cmd])
			return ""
		"macOS":
			var bundle := _app_bundle(exe)
			if bundle == "":
				return "Couldn't find where the game is installed."
			var unpacked := dir.path_join("new")
			# the swap on its own, so it can run as admin when the app's folder needs that
			var swap_path := dir.path_join("swap.sh")
			var swap := "\n".join([
				"#!/bin/sh",
				"APP=$(find %s -maxdepth 1 -name '*.app' | head -n 1)" % _sh(unpacked),
				"[ -n \"$APP\" ] || exit 1",
				"rm -rf %s && mv \"$APP\" %s" % [_sh(bundle), _sh(bundle)],
				"",
			])
			var run_swap := ("/bin/sh %s" % _sh(swap_path)) if _writable(bundle.get_base_dir()) \
				else ("osascript -e 'do shell script \"/bin/sh \\\"%s\\\"\" with administrator privileges'" % swap_path)
			var lines := [
				"#!/bin/sh",
				"while kill -0 %d 2>/dev/null; do sleep 0.5; done" % pid,
				"rm -rf %s && ditto -x -k %s %s || exit 1" % [_sh(unpacked), _sh(new_file), _sh(unpacked)],
				run_swap + " || exit 1",
				"xattr -dr com.apple.quarantine %s 2>/dev/null" % _sh(bundle),
				"rm -rf %s %s" % [_sh(unpacked), _sh(new_file)],
				"open %s" % _sh(bundle),
			]
			var path := dir.path_join("install.sh")
			if not _write(swap_path, swap) or not _write(path, "\n".join(lines) + "\n"):
				return "Couldn't prepare the update."
			OS.create_process("/bin/sh", [path])
			return ""
		"Linux":
			var target := install_path()
			var swap := "mv -f %s %s && chmod 755 %s" % [_sh(new_file), _sh(target), _sh(target)]
			var lines := [
				"#!/bin/sh",
				# started from inside an AppImage: none of its settings belong to the new build
				"unset APPIMAGE APPDIR ARGV0 OWD",
				"while kill -0 %d 2>/dev/null; do sleep 0.5; done" % pid,
				(swap if _writable(target.get_base_dir()) else "pkexec sh -c %s" % _sh(swap)) + " || exit 1",
				"%s >/dev/null 2>&1 &" % _sh(target),
			]
			var path := dir.path_join("install.sh")
			if not _write(path, "\n".join(lines) + "\n"):
				return "Couldn't prepare the update."
			OS.create_process("/bin/sh", [path])
			return ""
	return "This computer can't update the game by itself."


## The .app around an executable at …/Name.app/Contents/MacOS/name.
static func _app_bundle(exe: String) -> String:
	var i := exe.find(".app/Contents/")
	return exe.substr(0, i + 4) if i > 0 else ""


static func _sh(s: String) -> String:
	return "'" + s.replace("'", "'\\''") + "'"


static func _writable(dir: String) -> bool:
	var probe := dir.path_join(".rtr-write-test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true


static func _write(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


## Last run's leftovers: a finished download, the install script.
func _clean_old() -> void:
	var d := DirAccess.open(DIR)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)


# ---------------------------------------------------------------- helpers


func _to(s: String) -> void:
	status = s
	changed.emit()


func _fail(message: String) -> void:
	error = message
	_to("error")


static func _parse(v: String) -> Array:
	var parts := v.split(".")
	var out := [0, 0, 0]
	for i in mini(3, parts.size()):
		out[i] = int(parts[i])
	return out


static func _newer(a: Array, b: Array) -> bool:
	for i in 3:
		if a[i] != b[i]:
			return a[i] > b[i]
	return false


## A small GET with GitHub's required User-Agent: {text, error}.
func _fetch(url: String) -> Dictionary:
	var h := HTTPRequest.new()
	add_child(h)
	var err := h.request(url, PackedStringArray(["User-Agent: ReadTheRoom-Updater", "Accept: application/vnd.github+json"]))
	if err != OK:
		h.queue_free()
		return {"text": "", "error": "Couldn't check for updates. Are you online?"}
	var res: Array = await h.request_completed
	h.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS or int(res[1]) >= 400:
		return {"text": "", "error": "Couldn't check for updates. Are you online?"}
	return {"text": (res[3] as PackedByteArray).get_string_from_utf8(), "error": ""}
