class_name Fonts3D
## Fonts for text drawn in 3D (card faces): signed-distance-field versions of Archivo, so card
## text stays crisp at any distance and angle.

static var _base: FontFile
static var _cache := {}


static func font(weight := 780, width := 100) -> FontVariation:
	var key := "%d/%d" % [weight, width]
	if _cache.has(key):
		return _cache[key]
	if _base == null:
		_base = (load("res://fonts/archivo.woff2") as FontFile).duplicate()
		_base.multichannel_signed_distance_field = true
		_base.msdf_pixel_range = 14
		_base.msdf_size = 64
	var f := FontVariation.new()
	f.base_font = _base
	var ts := TextServerManager.get_primary_interface()
	f.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): width}
	_cache[key] = f
	return f
