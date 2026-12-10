extends Node
## A screenshot of the home screen (with the backdrop), then quits.

func _ready() -> void:
	var shots := OS.get_environment("RTR_SHOTS")
	DirAccess.make_dir_recursive_absolute(shots)
	while Auth.status == Auth.Status.LOADING:
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(2.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join("home.png"))
	get_tree().quit(0)
