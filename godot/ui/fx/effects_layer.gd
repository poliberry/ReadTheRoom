class_name EffectsLayer
extends Control
## The web's <EffectsLayer> (src/ui/Effects.tsx): table effects bought with Card Points. New
## effects in the view play their sound and visual, with a "who did it" banner under the phase
## heading. Soundboard clips play their MP3 and credit their maker.
##   layer.update_effects(view.get("effects", []), view.players)

## The web's EFFECTS (shared/types.ts).
const EFFECTS := {
	"airhorn": {"kind": "sound", "name": "Air horn", "icon": "📯"},
	"drumroll": {"kind": "sound", "name": "Drum roll", "icon": "🥁"},
	"rimshot": {"kind": "sound", "name": "Ba-dum-tss", "icon": "😏"},
	"trombone": {"kind": "sound", "name": "Sad trombone", "icon": "🎺"},
	"applause": {"kind": "sound", "name": "Applause", "icon": "👏"},
	"crickets": {"kind": "sound", "name": "Crickets", "icon": "🦗"},
	"confetti": {"kind": "visual", "name": "Confetti", "icon": "🎉"},
	"fireworks": {"kind": "visual", "name": "Fireworks", "icon": "🎆"},
	"hearts": {"kind": "visual", "name": "Heart rain", "icon": "💖"},
	"money": {"kind": "visual", "name": "Make it rain", "icon": "💸"},
	"tomatoes": {"kind": "visual", "name": "Tomato toss", "icon": "🍅"},
}
const FRESH_MS := 5000  ## ignore effects older than this when they reach us
const SHOW_S := 4.2
const CLIP_MAX_S := 10.0
const CONFETTI := [Color("#e8452c"), Color("#f0b429"), Color("#2fa39a"), Color("#5b8def"), Color("#a066e8"), Color("#f2f2f2")]
const FIREWORK := [Color("#ffd166"), Color("#ef476f"), Color("#06d6a0"), Color("#73c2fb"), Color("#f78c6b")]

var _seen := -1
var _banners: VBoxContainer
var _parts: Array = []  ## particles of the visuals playing now
var _t := 0.0
var _clips: Array = []  ## soundboard clips playing now


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banners = UI.vbox(6)
	_banners.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_banners)


func update_effects(effects: Array, players: Array) -> void:
	var top := 0
	for e in effects:
		top = maxi(top, int(e.get("seq", 0)))
	if _seen < 0:
		_seen = top  # first view: whatever is already there happened before we arrived
		return
	var now := Api.server_now()
	var fresh := effects.filter(func(e):
		return int(e.get("seq", 0)) > _seen and now - float(e.get("at", 0)) < FRESH_MS \
			and (EFFECTS.has(e.get("effect")) or (e.get("effect") == "soundboard" and e.get("sound") is Dictionary)))
	_seen = maxi(_seen, top)
	for e in fresh:
		_play(e, players)


## Plays one effect now (also handy for previews and tests).
func play_effect(effect: String, who := "Someone") -> void:
	_play({"effect": effect, "by": ""}, [{"id": "", "name": who}])


func _play(e: Dictionary, players: Array) -> void:
	var who := "Someone"
	for p in players:
		if p.get("id") == e.get("by"):
			who = str(p.get("name", who))
	if e.get("effect") == "soundboard":
		var s: Dictionary = e.sound
		_play_clip(str(s.get("preview", "")))
		var credit := ""
		if s.get("pack"):
			credit = "from %s" % s.pack + (" by %s" % s.user if s.get("user") else "")
		else:
			credit = " · ".join([s.get("user") and "by %s" % s.user, s.get("license", ""), "Freesound"].filter(func(x): return x is String and x != ""))
		_banner("🔊", who, "“%s”" % s.get("name", ""), credit)
		return
	var fx: Dictionary = EFFECTS[e.effect]
	Sfx.play(str(e.effect))
	_banner(fx.icon, who, fx.name)
	if fx.kind == "visual":
		var calm: bool = Prefs.get_value("reduceMotion") or Prefs.get_value("quality") == "low"
		_build(str(e.effect), 0.35 if calm else 1.0)


# ---------------------------------------------------------------- banners


func _banner(icon: String, who: String, what: String, credit := "") -> void:
	var b := PanelContainer.new()
	var st := UI.box(UI.PAPER, 999)
	st.shadow_color = Color(0, 0, 0, 0.35)
	st.shadow_size = 10
	st.shadow_offset = Vector2(0, 6)
	b.add_theme_stylebox_override("panel", UI.pad(st, 12, 7))
	var row := UI.hbox(8)
	row.add_child(UI.label(icon, 20, 500, Color.WHITE))
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.autowrap_mode = TextServer.AUTOWRAP_OFF
	text.scroll_active = false
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_theme_font_override("normal_font", UI.font(600))
	text.add_theme_font_override("bold_font", UI.font(850))
	text.add_theme_font_size_override("normal_font_size", 14)
	text.add_theme_font_size_override("bold_font_size", 14)
	text.add_theme_color_override("default_color", UI.INK)
	var esc := func(s: String) -> String: return s.replace("[", "[lb]")
	text.text = "[b]%s[/b] played %s" % [esc.call(who), esc.call(what)]
	if credit != "":
		text.text += "  [color=#7c7468][font_size=11]%s[/font_size][/color]" % esc.call(credit)
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(text)
	b.add_child(row)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banners.add_child(b)
	while _banners.get_child_count() > 4:
		_banners.get_child(0).free()
	# fx-banner: drop in, hold, lift away
	b.modulate.a = 0
	b.pivot_offset = Vector2(120, 18)
	b.scale = Vector2(0.9, 0.9)
	var tw := b.create_tween()
	tw.set_parallel()
	tw.tween_property(b, "modulate:a", 1.0, SHOW_S * 0.08)
	tw.tween_property(b, "scale", Vector2.ONE, SHOW_S * 0.08)
	tw.chain().tween_interval(SHOW_S * 0.77)
	tw.chain().tween_property(b, "modulate:a", 0.0, SHOW_S * 0.15)
	tw.chain().tween_callback(b.queue_free)


# ---------------------------------------------------------------- soundboard clips


func _play_clip(url: String) -> void:
	var muted: bool = Prefs.get_value("muted")
	if url == "" or muted or float(Prefs.get_value("volume")) * float(Prefs.get_value("sfxVolume")) <= 0:
		return
	# keep at most three going at once
	_clips = _clips.filter(func(p): return is_instance_valid(p))
	while _clips.size() > 2:
		var old: AudioStreamPlayer = _clips.pop_front()
		old.stop()
		old.queue_free()
	var bytes: PackedByteArray = await Api.fetch_bytes(url)
	if bytes.is_empty() or not is_inside_tree():
		return
	var mp3 := AudioStreamMP3.new()
	mp3.data = bytes
	var p := Sfx.play_stream(mp3)
	_clips.append(p)
	# uploaded clips are checked when they go up, but cut anything long off anyway
	get_tree().create_timer(CLIP_MAX_S).timeout.connect(func():
		if is_instance_valid(p):
			p.queue_free())


# ---------------------------------------------------------------- visuals


func _build(effect: String, density: float) -> void:
	var vp := get_viewport_rect().size
	var n := func(k: int) -> int: return maxi(4, roundi(k * density))
	match effect:
		"confetti":
			_fall(null, n.call(90), vp)
		"hearts":
			_fall(["💖", "💕", "❤️", "💘"].pick_random(), n.call(34), vp)
		"money":
			_fall("💸", n.call(30), vp)
		"fireworks":
			for b in n.call(5):
				var color: Color = FIREWORK[b % FIREWORK.size()]
				var at := Vector2(randf_range(0.15, 0.85) * vp.x, randf_range(0.15, 0.55) * vp.y)
				for i in 22:
					var a := float(i) / 22 * TAU
					var r := randf_range(90, 150)
					_parts.append({"type": "spark", "start": _t + b * 0.38, "dur": 1.5, "at": at, "to": Vector2(cos(a) * r, sin(a) * r), "c": color})
		"tomatoes":
			for i in n.call(6):
				var at := Vector2(randf_range(0.12, 0.88) * vp.x, randf_range(0.18, 0.7) * vp.y)
				_parts.append({"type": "tomato", "start": _t + i * 0.28, "dur": 0.55, "at": at, "from": Vector2(vp.x / 2, vp.y * 1.1), "r": deg_to_rad(randf_range(-200, 200))})
				_parts.append({"type": "splat", "start": _t + i * 0.28 + 0.55, "dur": 3.0, "at": at, "seed": randf()})


func _fall(emoji: Variant, count: int, vp: Vector2) -> void:
	for i in count:
		_parts.append({
			"type": "fall", "emoji": emoji, "start": _t + randf_range(0, 0.9), "dur": randf_range(2.2, 3.6),
			"x": randf() * vp.x, "dx": randf_range(-0.12, 0.12) * vp.x, "r": deg_to_rad(randf_range(-540, 540)),
			"s": randf_range(22, 40), "c": CONFETTI[i % CONFETTI.size()],
		})


func _process(delta: float) -> void:
	_t += delta
	if _banners.get_child_count():
		# centred under the phase heading
		_banners.size = _banners.get_combined_minimum_size()
		var w := get_viewport_rect().size.x
		_banners.position = Vector2(roundf((w - _banners.size.x) / 2), 172) - global_position
	if _parts.is_empty():
		return
	_parts = _parts.filter(func(p): return _t < p.start + p.dur)
	queue_redraw()


func _draw() -> void:
	var vp := get_viewport_rect().size
	var font := UI.font(500)
	for p in _parts:
		var k: float = (_t - p.start) / p.dur
		if k < 0:
			continue
		match p.type:
			"fall":
				var pos := Vector2(p.x + p.dx * k, -0.08 * vp.y + 1.26 * vp.y * k)
				draw_set_transform(pos, p.r * k)
				if p.emoji == null:
					draw_rect(Rect2(-4.5, -7.5, 9, 15), p.c)
				else:
					draw_string(font, Vector2(-p.s / 2, p.s / 2.8), p.emoji, HORIZONTAL_ALIGNMENT_LEFT, -1, int(p.s))
			"spark":
				var e := 1.0 - pow(1.0 - k, 3)  # fast out, slow end
				var pos: Vector2 = p.at + Vector2(p.to.x, p.to.y + 40) * e
				var a := 1.0 if k < 0.7 else 1.0 - (k - 0.7) / 0.3
				var sc := lerpf(1.2, 0.4, e)
				draw_set_transform(pos)
				draw_circle(Vector2.ZERO, 8 * sc, Color(p.c, 0.25 * a))
				draw_circle(Vector2.ZERO, 3.5 * sc, Color(p.c, a))
			"tomato":
				var e := k
				var pos: Vector2 = p.from.lerp(p.at, e)
				draw_set_transform(pos, p.r * e, Vector2.ONE * lerpf(2.2, 1.0, e))
				draw_string(font, Vector2(-23, 16), "🍅", HORIZONTAL_ALIGNMENT_LEFT, -1, 46)
			"splat":
				var sc := 0.3
				var a := 0.95
				var dy := 0.0
				if k < 0.12:
					sc = lerpf(0.3, 1.08, k / 0.12)
				elif k < 0.2:
					sc = lerpf(1.08, 1.0, (k - 0.12) / 0.08)
				else:
					sc = 1.0
					dy = 14.0 * clampf((k - 0.2) / 0.55, 0, 1) + 20.0 * clampf((k - 0.75) / 0.25, 0, 1)
				if k > 0.75:
					a = 0.9 * (1.0 - (k - 0.75) / 0.25)
				draw_set_transform(p.at + Vector2(0, dy), p.seed * 0.6, Vector2(60, 50) * sc)
				draw_circle(Vector2(0.02, 0.06), 1.0, Color(0, 0, 0, 0.25 * a))
				draw_circle(Vector2.ZERO, 1.0, Color(0.67, 0.08, 0.04, 0.85 * a))
				draw_circle(Vector2(-0.04, -0.05), 0.78, Color("#d42a1a", a))
				draw_circle(Vector2(-0.1, -0.2), 0.42, Color("#ff6a4d", a))
	draw_set_transform(Vector2.ZERO)
