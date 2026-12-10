extends Node
## Screenshots of the lobby: with one bot (an empty seat, "need 1 more player"), then full.

var shots := OS.get_environment("RTR_SHOTS")


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	while Auth.status == Auth.Status.LOADING:
		await get_tree().create_timer(0.2).timeout
	var err: String = await Room.create(false, {"packIds": ["base"]})
	if err:
		print("LOBBYTEST create failed: ", err)
		get_tree().quit(1)
		return
	await Room.add_bot()
	await get_tree().create_timer(1.5).timeout
	await _shot("lobby-1")
	await Room.add_bot()
	await Room.add_bot()
	await get_tree().create_timer(1.5).timeout
	await _shot("lobby-2")
	print("LOBBYTEST done")
	get_tree().quit(0)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))
