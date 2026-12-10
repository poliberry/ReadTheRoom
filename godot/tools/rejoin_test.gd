extends Node
## Rejoin at launch: start a bots game, drop out of it locally (as a crash would), then check the
## launch-time rejoin puts us straight back in with the welcome toast.
## Run: tools/run_local.sh res://tools/rejoin_test.gd /tmp/rejoin 200

var shots := OS.get_environment("RTR_SHOTS")


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	while Auth.status == Auth.Status.LOADING:
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var err: String = await Room.create(false, {"pointsToWin": 3, "smartBots": false})
	for i in 3:
		await Room.add_bot()
	await Room.start()
	await get_tree().create_timer(2.0).timeout
	var id := Room.room_id
	var phase := Room.phase()
	# "crash": forget the room without leaving it
	Room._reset()
	Room.left.emit("")
	await get_tree().create_timer(1.5).timeout
	var main := get_tree().current_scene
	Auth.me["roomId"] = id
	main._rejoin_tried = false
	await main._maybe_rejoin()
	await get_tree().create_timer(2.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join("rejoined.png"))
	var ok := err == "" and Room.room_id == id and Room.phase() not in ["", "lobby"]
	print("REJOINTEST was %s, back in=%s phase=%s" % [phase, Room.room_id == id, Room.phase()])
	print("REJOINTEST done ", "ok" if ok else "FAILED")
	await Room.leave()
	get_tree().quit(0 if ok else 1)
