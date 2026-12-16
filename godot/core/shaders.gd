class_name Shaders
## One Shader per source text for the whole run. A Shader made afresh compiles afresh, so the table, the room and the menus
## built again for every game would stall their first frame; shared ones are compiled once and reused.

static var _by_code := {}


static func get_shader(code: String) -> Shader:
	var sh: Shader = _by_code.get(code)
	if not sh:
		sh = Shader.new()
		sh.code = code
		_by_code[code] = sh
	return sh


## A new material (its own parameters) on the shared shader.
static func material(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = get_shader(code)
	return m
