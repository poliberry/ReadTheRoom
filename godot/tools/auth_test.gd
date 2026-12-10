extends Node
## A screenshot of the sign-in screen (run without RTR_TEST_USER).

func _ready() -> void:
	var shots := OS.get_environment("RTR_SHOTS")
	DirAccess.make_dir_recursive_absolute(shots)
	await get_tree().create_timer(2.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join("auth.png"))
	get_tree().quit(0)
