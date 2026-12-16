extends "res://tools/chaos_test.gd"
## Frame times through a whole game with no server: home, lobby, the game starting, the results, and back home.
## Prints each stage's worst frames and how many went over 50 ms. No --fixed-fps, so the times are wall-clock.
## With RTR_SHOTS set it also saves the menus before the game, the table in play, and the menus after it.
##   RTR_AUTOTEST=res://tools/lag_probe.gd xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot

var _stage := ""
var _times := {}  ## stage -> [ms per frame]
var _last_us := 0


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for k in ["reduceMotion", "quality"]:
		_keep[k] = Prefs.get_value(k)
	Prefs.set_value("quality", OS.get_environment("RTR_QUALITY") if OS.get_environment("RTR_QUALITY") else "high")
	Api.set_script(FakeApi)
	_api = Api as Node
	Auth.me = {"id": "me", "name": "Dillon", "cardPoints": 12}
	Auth.status = Auth.Status.SIGNED_IN
	Auth.changed.emit()
	_last_us = Time.get_ticks_usec()
	set_process(true)

	_shots = OS.get_environment("RTR_SHOTS")
	if _shots:
		DirAccess.make_dir_recursive_absolute(_shots)
	await _run("home", 90)
	await _snap("lag-1-home")
	var lobby := _view("lobby", {"round": 0, "prompt": null, "czarId": null})
	lobby.erase("chaos")
	_timed("enter lobby", func(): _push(lobby, []))
	await _run("lobby", 90)
	_timed("start game", func(): _push(_view("choosing", {"round": 1, "czarId": "p3", "prompt": null}), _hand(), _mine()))
	await _run("game start", 150)
	_push(_view("submitting", {"round": 1}), _hand(), _mine())
	await _run("round 1", 90)
	await _snap("lag-2-game")
	var over := _view("gameOver", {"round": 6, "history": [], "winnerId": "p1"})
	_timed("game over", func(): _push(over, [], _mine()))
	await _run("game over", 150)
	_timed("leave", func():
		Room._reset()
		Room.left.emit(""))
	await _run("back home", 150)
	await _snap("lag-3-home-again")

	for k in _keep:
		Prefs.set_value(k, _keep[k])
	print("LAG done")
	get_tree().quit()


func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	if _stage != "":
		_times[_stage].append((now - _last_us) / 1000.0)
	_last_us = now


func _snap(name: String) -> void:
	if _shots:
		await _shot(name)


func _timed(what: String, f: Callable) -> void:
	var t0 := Time.get_ticks_usec()
	f.call()
	print("LAG   %s took %.0f ms" % [what, (Time.get_ticks_usec() - t0) / 1000.0])


func _run(stage: String, frames: int) -> void:
	_stage = stage
	_times[stage] = []
	await _frames(frames)
	var t: Array = _times[stage]
	var sorted := t.duplicate()
	sorted.sort()
	sorted.reverse()
	var slow := t.filter(func(x): return x > 50.0).size()
	var first := []
	for i in mini(8, t.size()):
		first.append("%.0f" % t[i])
	print("LAG %-10s worst %s | over50 %d | first %s | median %.1f" % [stage, ", ".join(sorted.slice(0, 4).map(func(x): return "%.0f" % x)), slow, " ".join(first), sorted[sorted.size() / 2]])
