class_name Fonts3D
## Fonts for text drawn in 3D (card faces): signed-distance-field versions of Archivo, so card
## text stays crisp at any distance and angle. card_font() is the Look's card font, in the same way.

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
## that font's weight. Archivo gives exactly font(780).
static func card_font(id: String) -> Font:
	var info := Look.font_for(id)
	var file := Look.font_file(id)
	if file == UI.base_font():
		return font(int(info.weight))
	var key := "card " + id
	if _cache.has(key):
		return _cache[key]
	var sdf: Font
	if file is SystemFont:
		var sf := (file as SystemFont).duplicate() as SystemFont
		sf.multichannel_signed_distance_field = true
		sf.msdf_pixel_range = 14
		sf.msdf_size = 64
		sf.fallbacks = [font(780).base_font]
		sdf = sf
	else:
		var ff := (file as FontFile).duplicate() as FontFile
		ff.multichannel_signed_distance_field = true
		ff.msdf_pixel_range = 14
		ff.msdf_size = 64
		ff.fallbacks = [font(780).base_font]
		sdf = ff
	var f := FontVariation.new()
	f.base_font = sdf
	var ts := TextServerManager.get_primary_interface()
	f.variation_opentype = {ts.name_to_tag("wght"): int(info.weight)}
	_cache[key] = f
	return f
