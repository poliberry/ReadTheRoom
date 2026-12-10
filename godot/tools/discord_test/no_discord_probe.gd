extends Node
## With Discord missing (no socket, or one a crashed Discord left behind), core/discord.gd must not
## stall the game: runs 20 s across a few retries and prints the longest frame.
## Run headless with RTR_AUTOTEST=res://tools/discord_test/no_discord_probe.gd and
## RTR_DISCORD_CLIENT_ID set (see run.sh for the rest of the environment).

var _worst := 0.0
var _end := 0


func _ready() -> void:
	var d: Node = get_node_or_null("/root/Discord")
	if not d:
		add_child(load("res://core/discord.gd").new())
	_end = Time.get_ticks_msec() + 20000


func _process(delta: float) -> void:
	if Time.get_ticks_msec() < 2000:
		return  # start-up
	_worst = maxf(_worst, delta)
	if Time.get_ticks_msec() > _end:
		print("NO_DISCORD worst frame: %d ms" % int(_worst * 1000))
		set_process(false)
		get_tree().quit()
