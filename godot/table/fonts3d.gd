class_name Fonts3D
## Fonts for text drawn in 3D (card faces): signed-distance-field versions of Archivo for the
## labels in it (footer, badge, the back), crisp at any distance and angle; card_font() is the
## Look's card font, for the card's own words.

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


## The card text font for a card font setting (a Look.CARD_FONTS id or "system:<family>"), at
## that font's weight. Unlike font(), it is not a distance field: MSDF draws a glyph whose
## outlines overlap as blobs, and many fonts have them (Fraunces' "?", say, or any font installed
## on the player's computer). Card3D draws it at TEXT_SCALE times the size, so it stays sharp.
static func card_font(id: String) -> Font:
	var key := "card " + id
	if _cache.has(key):
		return _cache[key]
	var info := Look.font_for(id)
	var file := Look.font_file(id)
	var plain := _plain(load("res://fonts/archivo.woff2") as FontFile)
	var raster: Font
	if file == UI.base_font():
		raster = plain
	elif file is SystemFont:
		var sf := (file as SystemFont).duplicate() as SystemFont
		sf.multichannel_signed_distance_field = false
		sf.generate_mipmaps = true
		sf.fallbacks = [plain]
		raster = sf
	else:
		var ff := _plain(file as FontFile)
		ff.fallbacks = [plain]
		raster = ff
	var f := FontVariation.new()
	f.base_font = raster
	var ts := TextServerManager.get_primary_interface()
	f.variation_opentype = {ts.name_to_tag("wght"): int(info.weight)}
	_cache[key] = f
	return f


## A copy of a font file drawn as ordinary (mipmapped) glyph images, with its fallbacks the same.
static func _plain(file: FontFile) -> FontFile:
	var key := "plain " + file.resource_path + str(file.get_instance_id())
	if _cache.has(key):
		return _cache[key]
	var ff := file.duplicate() as FontFile
	ff.multichannel_signed_distance_field = false
	ff.generate_mipmaps = true
	var fallbacks := []
	for fb in file.fallbacks:
		fallbacks.append(_plain(fb) if fb is FontFile else fb)
	ff.fallbacks = fallbacks
	_cache[key] = ff
	return ff
