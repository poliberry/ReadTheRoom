class_name Look
extends RefCounted
## Card and table appearance (the web's src/three/look.ts): card colour themes, card fonts, card
## layouts and table themes, read from Prefs. Anything drawn in the current look connects to
##   Look.bus().changed  (card / table look changed)   and   Look.bus().ui_font_changed
## and redraws itself.

signal changed  ## cardTheme, cardFont, cardStyle or tableTheme changed
signal ui_font_changed  ## uiFont changed

## Each theme: prompt and response faces (bg, fg, edge, footer), the backs, paper grain, the
## selection glow, the card corner radius and (Skyline) the font picked along with it.
const CARD_THEMES := {
	"classic": {
		"name": "Classic",
		"prompt": {"bg": Color("#e8472b"), "fg": Color("#fbf8f1"), "edge": Color("#b8361f"), "footer": Color(0.984, 0.973, 0.945, 0.85)},
		"response": {"bg": Color("#fbf8f1"), "fg": Color("#16130f"), "edge": Color("#e4dccb"), "footer": Color(0.086, 0.075, 0.059, 0.55)},
		"backPrompt": Color("#e8472b"), "backResponse": Color("#16130f"), "backInk": Color("#fbf8f1"), "backAccent": Color("#e8472b"),
		"grain": 0.06, "glow": Color("#e8472b"),
	},
	"ink": {
		"name": "Ink",
		"prompt": {"bg": Color("#1a1714"), "fg": Color("#f6f1e7"), "edge": Color("#0d0b09"), "footer": Color("#f6f1e799")},
		"response": {"bg": Color("#f6f1e7"), "fg": Color("#1a1714"), "edge": Color("#d9d1c2"), "footer": Color("#1a171480")},
		"backPrompt": Color("#1a1714"), "backResponse": Color("#2b2620"), "backInk": Color("#f6f1e7"), "backAccent": Color("#c9a227"),
		"grain": 0.05, "glow": Color("#c9a227"),
	},
	"pastel": {
		"name": "Pastel",
		"prompt": {"bg": Color("#8f7cf0"), "fg": Color("#ffffff"), "edge": Color("#7262cf"), "footer": Color("#ffffffcc")},
		"response": {"bg": Color("#fff4ea"), "fg": Color("#3b2f4a"), "edge": Color("#f1dccb"), "footer": Color("#3b2f4a80")},
		"backPrompt": Color("#8f7cf0"), "backResponse": Color("#f59fb5"), "backInk": Color("#ffffff"), "backAccent": Color("#ffd66b"),
		"grain": 0.03, "glow": Color("#f59fb5"),
	},
	"neon": {
		"name": "Neon",
		"prompt": {"bg": Color("#ff2e88"), "fg": Color("#120d1c"), "edge": Color("#c41b66"), "footer": Color("#120d1cb3")},
		"response": {"bg": Color("#120d1c"), "fg": Color("#e8ff59"), "edge": Color("#2a2040"), "footer": Color("#e8ff598c")},
		"backPrompt": Color("#ff2e88"), "backResponse": Color("#120d1c"), "backInk": Color("#e8ff59"), "backAccent": Color("#29e0ff"),
		"grain": 0.0, "glow": Color("#29e0ff"),
	},
	"kraft": {
		"name": "Kraft",
		"prompt": {"bg": Color("#2f5d50"), "fg": Color("#f5ecd7"), "edge": Color("#234539"), "footer": Color("#f5ecd7bf")},
		"response": {"bg": Color("#d9bb8c"), "fg": Color("#2a1d10"), "edge": Color("#b99a6b"), "footer": Color("#2a1d108c")},
		"backPrompt": Color("#2f5d50"), "backResponse": Color("#8a6a43"), "backInk": Color("#f5ecd7"), "backAccent": Color("#e0a040"),
		"grain": 0.16, "glow": Color("#e0a040"),
	},
	"ocean": {
		"name": "Ocean",
		"prompt": {"bg": Color("#1f6fb2"), "fg": Color("#ffffff"), "edge": Color("#17578c"), "footer": Color("#ffffffcc")},
		"response": {"bg": Color("#eef6fb"), "fg": Color("#0e2a3d"), "edge": Color("#cfe2ee"), "footer": Color("#0e2a3d80")},
		"backPrompt": Color("#1f6fb2"), "backResponse": Color("#0e2a3d"), "backInk": Color("#eef6fb"), "backAccent": Color("#5fd3c6"),
		"grain": 0.03, "glow": Color("#5fd3c6"),
	},
	# white panels, square corners, Roboto Mono, near-black ink and a deep teal accent
	"skyline": {
		"name": "Skyline",
		"prompt": {"bg": Color("#007595"), "fg": Color("#ffffff"), "edge": Color("#005a72"), "footer": Color("#ffffffbf")},
		"response": {"bg": Color("#ffffff"), "fg": Color("#090b0c"), "edge": Color("#e3e7e8"), "footer": Color("#007595")},
		"backPrompt": Color("#007595"), "backResponse": Color("#090b0c"), "backInk": Color("#ffffff"), "backAccent": Color("#1aa6c8"),
		"grain": 0.035, "glow": Color("#1aa6c8"), "corner": 0.012, "font": "robotoMono",
	},
}

## felt: centre -> edge. line: the printed circle. css: the menu backdrop behind 2D screens.
const TABLE_THEMES := {
	"navy": {"name": "Navy baize", "felt": [Color("#2a3c52"), Color("#1d2b3c"), Color("#141e2a")], "line": Color(0.953, 0.929, 0.886, 0.07), "rim": Color("#5a3422"), "body": Color("#3b2418"), "floor": Color("#0b1017"), "bg": Color("#0b1017"), "css": [Color("#1b2735"), Color("#121a24")]},
	"casino": {"name": "Casino green", "felt": [Color("#2f6b45"), Color("#1f4d31"), Color("#143322")], "line": Color(0.953, 0.929, 0.886, 0.08), "rim": Color("#4a2a1a"), "body": Color("#3a2014"), "floor": Color("#08100b"), "bg": Color("#08100b"), "css": [Color("#1b3526"), Color("#11231a")]},
	"burgundy": {"name": "Burgundy", "felt": [Color("#5e2533"), Color("#431823"), Color("#2b0f16")], "line": Color(0.953, 0.929, 0.886, 0.07), "rim": Color("#2e1a12"), "body": Color("#24140e"), "floor": Color("#120709"), "bg": Color("#120709"), "css": [Color("#341820"), Color("#220f15")]},
	"slate": {"name": "Slate", "felt": [Color("#3d434a"), Color("#2b3036"), Color("#1c1f23")], "line": Color(0.953, 0.929, 0.886, 0.06), "rim": Color("#1f1f22"), "body": Color("#18181a"), "floor": Color("#0c0d0f"), "bg": Color("#0c0d0f"), "css": [Color("#25292e"), Color("#181b1f")]},
	"midnight": {"name": "Midnight", "felt": [Color("#2e2552"), Color("#1f1839"), Color("#130f25")], "line": Color(0.784, 0.745, 1.0, 0.08), "rim": Color("#3a2a5a"), "body": Color("#1c1530"), "floor": Color("#09071a"), "bg": Color("#09071a"), "css": [Color("#1e1838"), Color("#130f25")]},
	"walnut": {"name": "Bare walnut", "felt": [Color("#7a5236"), Color("#5c3b26"), Color("#3e2718")], "line": Color(1.0, 0.902, 0.784, 0.05), "rim": Color("#3b2418"), "body": Color("#2c1b12"), "floor": Color("#0f0a07"), "bg": Color("#0f0a07"), "css": [Color("#3a2618"), Color("#24170e")]},
}

## Card fonts: the bundled file (res://fonts/<file>.woff2 plus a -ext fallback), the weight
## cards use, and the text size relative to Archivo.
const CARD_FONTS := {
	"archivo": {"name": "Archivo", "file": "", "weight": 780, "scale": 1.0},
	"bricolage": {"name": "Bricolage", "file": "look/bricolage", "weight": 720, "scale": 1.0},
	"fraunces": {"name": "Fraunces", "file": "look/fraunces", "weight": 650, "scale": 1.0},
	"caveat": {"name": "Caveat", "file": "look/caveat", "weight": 700, "scale": 1.2},
	"robotoMono": {"name": "Roboto Mono", "file": "look/roboto-mono", "weight": 600, "scale": 0.88},
	"mono": {"name": "JetBrains Mono", "file": "look/jetbrains-mono", "weight": 700, "scale": 0.86},
}

const CARD_STYLES := {
	"classic": {"name": "Classic", "hint": "Text top-left, brand mark at the bottom"},
	"framed": {"name": "Framed", "hint": "A printed border around the text"},
	"centered": {"name": "Centred", "hint": "Big text in the middle"},
	"minimal": {"name": "Minimal", "hint": "Just the words"},
}

## Font settings are a CARD_FONTS id, or "system:<family>" for a font installed on this computer.
const SYSTEM_FONT := "system:"
const CARD_KEYS := ["cardTheme", "cardFont", "cardStyle", "tableTheme"]

static var _bus: Look
static var _files := {}  # font id -> Font (bundled file or SystemFont)


## The object to connect to for look changes (created on first use).
static func bus() -> Look:
	if _bus == null:
		_bus = Look.new()
		Prefs.changed.connect(func(key: String):
			if key in CARD_KEYS:
				_bus.changed.emit()
			elif key == "uiFont":
				_bus.ui_font_changed.emit())
	return _bus


static func card_theme_id() -> String:
	var id := str(Prefs.get_value("cardTheme"))
	return id if CARD_THEMES.has(id) else "classic"


static func card_theme() -> Dictionary:
	return CARD_THEMES[card_theme_id()]


static func table_theme_id() -> String:
	var id := str(Prefs.get_value("tableTheme"))
	return id if TABLE_THEMES.has(id) else "navy"


static func table_theme() -> Dictionary:
	return TABLE_THEMES[table_theme_id()]


static func card_style() -> String:
	var id := str(Prefs.get_value("cardStyle"))
	return id if CARD_STYLES.has(id) else "classic"


## The current card theme's corner radius (Skyline is square-cornered).
static func corner() -> float:
	return float(card_theme().get("corner", 0.075))


## The font for a setting value (the web's fontFor): {name, file, weight, scale, system}.
## Unknown ids fall back to Archivo.
static func font_for(id: String) -> Dictionary:
	var sys := system_font_name(id)
	if sys != "":
		return {"name": sys, "file": "", "system": sys, "weight": 700, "scale": 1.0}
	return CARD_FONTS.get(id, CARD_FONTS.archivo)


static func card_font() -> Dictionary:
	return font_for(str(Prefs.get_value("cardFont")))


static func card_font_id() -> String:
	return str(Prefs.get_value("cardFont"))


static func ui_font_id() -> String:
	return str(Prefs.get_value("uiFont"))


## The family name in a "system:<family>" setting, or "".
static func system_font_name(id: String) -> String:
	if not id.begins_with(SYSTEM_FONT):
		return ""
	var name := id.substr(SYSTEM_FONT.length())
	for ch in ["\"", "\\", ";", "{", "}", "<", ">"]:
		name = name.replace(ch, "")
	var words := name.split(" ", false)
	return " ".join(words).left(100)


## The base font for a font setting: Archivo for "archivo" (and unknown ids), a bundled font, or
## an installed one (SystemFont, falling back to Archivo where it lacks a glyph).
static func font_file(id: String) -> Font:
	var f := font_for(id)
	var key: String = ("system:" + f.system) if f.has("system") else str(f.file)
	if key == "":
		return UI.base_font()
	if _files.has(key):
		return _files[key]
	var font: Font
	if f.has("system"):
		font = system_font(f.system, int(f.weight))
	else:
		var ff: FontFile = load("res://fonts/%s.woff2" % f.file)
		var ext := "res://fonts/%s-ext.woff2" % f.file
		ff.fallbacks = [load(ext), UI.base_font()] if ResourceLoader.exists(ext) else [UI.base_font()]
		font = ff
	_files[key] = font
	return font


## An installed font at a weight (SystemFont picks the nearest face), falling back to Archivo.
static func system_font(name: String, weight := 400) -> SystemFont:
	var key := "system:%s@%d" % [name, weight]
	if not _files.has(key):
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray([name])
		sf.font_weight = weight
		sf.fallbacks = [UI.base_font()]
		_files[key] = sf
	return _files[key]
