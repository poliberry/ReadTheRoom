extends Node
## Screenshots the menu backdrop under a few tone-mapping variants (colour calibration).

func _ready() -> void:
	var shots := OS.get_environment("RTR_SHOTS")
	await get_tree().create_timer(2.0).timeout
	var env: Environment = _find_env(get_tree().root).environment
	var variants := {"cur": func(): pass}



	for k in variants:
		variants[k].call()
		for i in 3:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join("tone-%s.png" % k))
	get_tree().quit(0)


func _find_env(n: Node) -> WorldEnvironment:
	if n is WorldEnvironment:
		return n
	for c in n.get_children():
		var w := _find_env(c)
		if w:
			return w
	return null


func _find_lights(n: Node, out: Array) -> void:
	if n is Light3D:
		out.append(n)
	for c in n.get_children():
		_find_lights(c, out)
