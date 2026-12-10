class_name SoundPackModal
extends "res://screens/overlays/overlay_modal.gd"
## The web's <SoundPackModal> (src/screens/SoundPacks.tsx): one sound pack. Listen to its sounds;
## its maker also renames it, makes it public, uploads and removes files and deletes it here.
##   var m := SoundPackModal.new(pack_id)
##   m.changed.connect(reload)
##   Nav.show_modal(m)

signal changed  ## the pack was edited, added to or deleted

const SoundUI := preload("res://ui/sound/sound_ui.gd")
const Kit := preload("res://screens/overlays/kit.gd")
const PackUI := preload("res://ui/pack_ui.gd")
const ReportModal := preload("res://screens/overlays/report.gd")
const AUDIO_FILTER := "*.mp3, *.ogg, *.oga, *.wav, *.flac, *.m4a, *.aac, *.opus, *.webm ; Audio files"

var pack: Dictionary = {}
var _id := ""
var _can_upload := false
var _confirm_delete := false
var _uploads: Array = []  ## [{key, name, progress, stage, error}]
var _title: Label
var _eyebrow: Label
var _content: VBoxContainer
var _files_col: VBoxContainer
var _listen := {}  ## file id -> its listen button
var _upload_rows := {}  ## upload key -> {row, meta, bar}
var _foot: HBoxContainer
var _seq := 0


func _init(id: String) -> void:
	super("Sound pack", "Sound packs", true)
	_id = id
	for l in find_children("*", "Label", true, false):
		if l.text == "SOUND PACKS":
			_eyebrow = l
		elif l.text == "SOUND PACK":
			_title = l
	_content = UI.vbox(0)
	body.add_child(_content)
	var c := CenterContainer.new()
	c.custom_minimum_size.y = 120
	c.add_child(Spinner.new())
	_content.add_child(c)
	SoundPacks.events.preview_changed.connect(_on_preview)
	SoundPacks.events.preview_failed.connect(func(k):
		if _listen.has(k):
			UI.toast_main(self, "That one wouldn't play.", true))


func _ready() -> void:
	super()
	_load()


func _exit_tree() -> void:
	SoundPacks.stop_preview()


func _load() -> void:
	var r := await SoundPacks.get_pack(_id)
	_can_upload = (await SoundPacks.config()).uploads
	if not is_inside_tree():
		return
	if not r.ok:
		UI.toast_main(self, r.error, true)
		close()
		return
	pack = r.data
	_build()


func _mine() -> bool:
	return Auth.signed_in() and pack.get("ownerId") != null and pack.get("ownerId") == Auth.my_id()


func _is_youtube() -> bool:
	return pack.get("youtube") is Dictionary


# ---------------------------------------------------------------- building


func _build() -> void:
	var kind := str(pack.kind)
	_title.text = str(pack.name).to_upper()
	_eyebrow.text = ("%s pack · %s" % [SoundPacks.KIND_NAME[kind], "Official" if pack.get("isOfficial") else "by " + (str(pack.ownerName) if pack.get("ownerName") else "Anonymous")]).to_upper()
	for c in _content.get_children():
		c.queue_free()
	_listen.clear()
	_upload_rows.clear()
	var mine := _mine()
	if mine:
		_content.add_child(_edit_fields())
	elif pack.get("description"):
		var d := UI.label(str(pack.description), 16, 600, UI.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_content.add_child(UI.margin(d, 0, -6, 0, 14))
	if _is_youtube():
		_content.add_child(_youtube_tile())
	else:
		_content.add_child(_files_section(mine))
	_foot = UI.hbox(10)
	_content.add_child(UI.margin(_foot, 0, 18, 0, 0))
	_build_foot()


## Name, description and Public, for the pack's maker.
func _edit_fields() -> Control:
	var col := UI.vbox(10)
	var row := UI.hbox(10)
	var name_in := PackUI.paper_input("", str(pack.name), 60)
	var name_f := UI.field("Name", name_in)
	name_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_f.size_flags_stretch_ratio = 1.0
	row.add_child(name_f)
	var desc_in := PackUI.paper_input("", str(pack.get("description", "")), 240)
	var desc_f := UI.field("Description", desc_in)
	desc_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_f.size_flags_stretch_ratio = 2.0
	row.add_child(desc_f)
	col.add_child(row)
	# saved when you leave the box (onBlur), or on Enter
	var save_name := func(_t = null):
		var v := name_in.text.strip_edges()
		if v != "" and v != str(pack.name):
			_save({"name": name_in.text})
	var save_desc := func(_t = null):
		if desc_in.text != str(pack.get("description", "")):
			_save({"description": desc_in.text})
	name_in.focus_exited.connect(save_name)
	name_in.text_submitted.connect(save_name)
	desc_in.focus_exited.connect(save_desc)
	desc_in.text_submitted.connect(save_desc)
	var sw := Switch.new(bool(pack.get("isPublic", false)))
	sw.changed.connect(func(v: bool): _save({"isPublic": v}))
	col.add_child(UI.setting_row("Public", "Anyone can find and use it. Only share sounds you have the right to share", sw))
	return UI.margin(col, 0, 0, 0, 14)


func _youtube_tile() -> Control:
	var yt: Dictionary = pack.youtube
	var url := "https://www.youtube.com/%s%s" % ["playlist?list=" if yt.get("kind") == "playlist" else "watch?v=", yt.get("id")]
	var p := Kit.tile(14)
	var row := UI.hbox(12)
	row.add_child(Kit.icon("music", 22, UI.INK))
	var t := RichTextLabel.new()
	t.bbcode_enabled = true
	t.fit_content = true
	t.scroll_active = false
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.add_theme_font_override("normal_font", UI.font(600))
	t.add_theme_font_override("bold_font", UI.font(700))
	t.add_theme_font_size_override("normal_font_size", 16)
	t.add_theme_font_size_override("bold_font_size", 16)
	t.add_theme_color_override("default_color", UI.MUTED)
	t.text = "[b][color=#16130f]Plays a YouTube %s.[/color][/b] Hosts pick it under Room music in a private room's lobby." % yt.get("kind", "playlist")
	row.add_child(t)
	var open := SoundUI.sm_button("Open on YouTube")
	open.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	open.pressed.connect(func(): OS.shell_open(url))
	row.add_child(open)
	p.add_child(row)
	return p


func _files_section(mine: bool) -> Control:
	var kind := str(pack.kind)
	var limits: Dictionary = SoundPacks.LIMITS[kind]
	var files: Array = pack.get("files", [])
	var col := UI.vbox(0)
	var head := UI.hbox(10)
	var count := UI.eyebrow("%d %s%s" % [files.size(), "track" if kind == "music" else "clip", "" if files.size() == 1 else "s"])
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(count)
	if mine and _can_upload and files.size() < int(limits.files):
		var add := SoundUI.sm_button("Add tracks" if kind == "music" else "Add clips", "dark", "upload")
		add.pressed.connect(_pick_files)
		head.add_child(add)
	head.custom_minimum_size.y = 34
	col.add_child(UI.margin(head, 0, 0, 0, 8))
	if mine and not _can_upload:
		col.add_child(UI.margin(SoundUI.note("Uploads aren't set up on this server yet."), 0, 0, 0, 8))
	if mine and _can_upload:
		var hint := "Any audio file: it's turned into an MP3 so everyone can play it. "
		if kind == "music":
			hint += "Up to %d MB each as an MP3, %d tracks per pack." % [int(limits.fileBytes) / 1024 / 1024, int(limits.files)]
		else:
			hint += "Up to %d seconds and 1 MB each, %d clips per pack." % [int(limits.seconds), int(limits.files)]
		var h := UI.label(hint, 12, 650, UI.MUTED)
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(UI.margin(h, 0, 0, 0, 8))
	var old := files.filter(func(f): return not _is_mp3_url(str(f.url)))
	if mine and _can_upload and not old.is_empty() and not _uploads.any(func(u): return str(u.key).begins_with("cv-") and not u.get("error")):
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel", UI.pad(Kit.tile_box(0), 0, 0))
		var r := UI.hbox(10)
		var l := UI.label("%d file%s might not play for everyone. MP3 plays everywhere." % [old.size(), " isn't an MP3, so it" if old.size() == 1 else "s aren't MP3s, so they"], 12, 700, UI.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		var cv := SoundUI.sm_button("Convert to MP3", "dark")
		cv.pressed.connect(_convert_old)
		r.add_child(cv)
		tile.add_child(UI.margin(r, 12, 8, 8, 8))
		col.add_child(UI.margin(tile, 0, 0, 0, 8))
	var vp := get_viewport_rect().size if is_inside_tree() else Vector2(1280, 800)
	var list := SoundUI.scroll_list(minf(340.0, vp.y * 0.42))
	_files_col = list[1]
	col.add_child(list[0])
	_fill_files()
	return col


func _fill_files() -> void:
	for c in _files_col.get_children():
		c.queue_free()
	_listen.clear()
	_upload_rows.clear()
	var mine := _mine()
	var kind := str(pack.kind)
	var files: Array = pack.get("files", [])
	for f in files:
		var parts := SoundUI.row()
		var r: HBoxContainer = parts[1]
		var key := "f:%d" % int(f.id)
		var b := SoundUI.listen_button(str(f.name))
		SoundUI.set_listening(b, SoundPacks.previewing() == key, str(f.name))
		b.pressed.connect(func():
			SoundPacks.toggle_preview(key, str(f.url), "Music" if kind == "music" else "SFX", SoundPacks.CLIP_SECONDS if kind == "board" else 0.0))
		_listen[key] = [b, str(f.name)]
		r.add_child(b)
		r.add_child(SoundUI.text(str(f.name), "%s · %s" % [SoundPacks.format_time(float(f.get("duration", 0))), SoundPacks.format_size(int(f.get("bytes", 0)))]))
		if mine:
			var del := SoundUI.small_button("trash", "Remove")
			del.pressed.connect(_remove_file.bind(int(f.id)))
			r.add_child(del)
		_files_col.add_child(parts[0])
	for u in _uploads:
		_files_col.add_child(_upload_row(u))
	if files.is_empty() and _uploads.is_empty():
		var l := UI.label("Nothing in here yet. Add some sounds." if mine else "Nothing in here yet.", 15, 650, UI.MUTED)
		_files_col.add_child(UI.margin(l, 4, 18, 4, 18))


func _upload_row(u: Dictionary) -> Control:
	var parts := SoundUI.row()
	var r: HBoxContainer = parts[1]
	r.add_child(Kit.icon("upload", 15, UI.INK))
	var t := SoundUI.text(str(u.name), "")
	var meta := UI.label("", 11, 650, UI.MUTED)
	t.add_child(meta)
	var bar := SoundUI.progress_bar()
	t.add_child(UI.margin(bar, 0, 4, 0, 0))
	r.add_child(t)
	if u.get("error"):
		meta.text = str(u.error)
		meta.add_theme_color_override("font_color", UI.ACCENT_2)
		meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bar.get_parent().visible = false
		var x := SoundUI.small_button("close", "Dismiss")
		x.pressed.connect(func():
			_uploads.erase(u)
			_fill_files())
		r.add_child(x)
	else:
		meta.text = "Converting to MP3…" if u.get("stage") == "converting" else "Uploading…" if u.get("stage") == "uploading" else "Waiting…"
		bar.get_node("Fill").anchor_right = float(u.get("progress", 0.0))
	_upload_rows[u.key] = {"meta": meta, "bar": bar}
	return parts[0]


func _build_foot() -> void:
	for c in _foot.get_children():
		c.queue_free()
	var mine := _mine()
	if not mine and not pack.get("isOfficial") and Auth.signed_in():
		var rep := SoundUI.sm_button("Report", "card", "flag")
		rep.tooltip_text = "Report this pack"
		rep.pressed.connect(_report)
		_foot.add_child(rep)
	if mine:
		if _confirm_delete:
			var q := UI.label("Delete this pack and its sounds?", 15, 700, UI.INK)
			q.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_foot.add_child(q)
			var yes := SoundUI.sm_button("Delete", "danger")
			yes.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			yes.pressed.connect(_delete_pack)
			_foot.add_child(yes)
			var keep := SoundUI.sm_button("Keep")
			keep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			keep.pressed.connect(func():
				_confirm_delete = false
				_build_foot())
			_foot.add_child(keep)
		else:
			var del := SoundUI.sm_button("Delete pack", "card", "trash")
			del.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			del.pressed.connect(func():
				_confirm_delete = true
				_build_foot())
			_foot.add_child(del)
	_foot.add_child(UI.spacer())
	var close_b := UI.button("Close", "dark")
	close_b.set_meta("sfx", "none")
	close_b.pressed.connect(close)
	_foot.add_child(close_b)


# ---------------------------------------------------------------- actions


func _on_preview(key: Variant) -> void:
	for k in _listen:
		var e: Array = _listen[k]
		if is_instance_valid(e[0]):
			SoundUI.set_listening(e[0], key == k, e[1])


func _save(patch: Dictionary) -> void:
	var r := await SoundPacks.update(str(pack.id), patch)
	if not is_inside_tree():
		return
	if not r.ok:
		UI.toast_main(self, r.error, true)
		return
	pack = r.data
	_title.text = str(pack.name).to_upper()
	changed.emit()


func _remove_file(file_id: int) -> void:
	if SoundPacks.previewing() == "f:%d" % file_id:
		SoundPacks.stop_preview()
	var r := await SoundPacks.delete_file(str(pack.id), file_id)
	if not is_inside_tree():
		return
	if not r.ok:
		UI.toast_main(self, r.error, true)
		return
	pack = r.data
	_build()
	changed.emit()


func _delete_pack() -> void:
	var r := await SoundPacks.delete(str(pack.id))
	if not r.ok:
		UI.toast_main(self, r.error, true)
		return
	changed.emit()
	UI.toast_main(self, "Sound pack deleted.")
	close()


func _report() -> void:
	var id := str(pack.id)
	Nav.show_modal(ReportModal.new(str(pack.name), func(reason: String) -> String:
		var r := await SoundPacks.report(id, reason)
		return "" if r.ok else r.error))


## The system's file picker for audio files (several at once).
func _pick_files() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray([AUDIO_FILTER])
	fd.title = "Add tracks" if pack.kind == "music" else "Add clips"
	fd.use_native_dialog = true
	for dir in [OS.get_system_dir(OS.SYSTEM_DIR_MUSIC), OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), OS.get_environment("HOME"), OS.get_environment("USERPROFILE")]:
		if dir and DirAccess.dir_exists_absolute(dir):
			fd.current_dir = dir
			break
	add_child(fd)
	fd.files_selected.connect(func(paths: PackedStringArray):
		fd.queue_free()
		add_files(Array(paths)))
	fd.canceled.connect(fd.queue_free)
	fd.popup_centered_ratio(0.6)


## Uploads files one at a time (so a slow connection isn't split many ways), each with its own
## progress row. Public so tests can hand it paths.
func add_files(paths: Array) -> void:
	var room: int = int(SoundPacks.LIMITS[str(pack.kind)].files) - pack.get("files", []).size()
	var list := paths.slice(0, maxi(room, 0))
	var rows := []
	_seq += 1
	for i in list.size():
		var u := {"key": "%d-%d-%d" % [Time.get_ticks_msec(), _seq, i], "name": str(list[i]).get_file(), "progress": 0.0}
		rows.append(u)
		_uploads.append(u)
	_fill_files()
	for i in list.size():
		await _upload_one(rows[i], str(list[i]))


func _upload_one(u: Dictionary, path: String) -> bool:
	var r := await SoundPacks.upload(pack, path, func(p: float, stage: String):
		u.progress = p
		var changed_stage: bool = u.get("stage") != stage
		u.stage = stage
		var parts: Variant = _upload_rows.get(u.key)
		if parts and is_instance_valid(parts.meta):
			if changed_stage:
				parts.meta.text = "Converting to MP3…" if stage == "converting" else "Uploading…"
			SoundUI.set_progress(parts.bar, p))
	if not is_inside_tree():
		return r.ok
	if r.ok:
		pack = r.data
		_uploads.erase(u)
		_build()
		changed.emit()
	else:
		u.error = r.error
		_fill_files()
	return r.ok


## Swaps files uploaded in other formats for MP3s, one by one (the original stays until its MP3 is in).
func _convert_old() -> void:
	var old: Array = pack.get("files", []).filter(func(f): return not _is_mp3_url(str(f.url)))
	var rows := []
	for f in old:
		var u := {"key": "cv-%d" % int(f.id), "name": str(f.name), "progress": 0.0, "stage": "converting"}
		rows.append(u)
		_uploads.append(u)
	_build()
	for i in old.size():
		var f: Dictionary = old[i]
		var u: Dictionary = rows[i]
		var bytes := await Api.fetch_bytes(str(f.url))
		if bytes.is_empty():
			u.error = "%s: couldn't download it." % f.name
			_fill_files()
			continue
		var tmp := OS.get_user_data_dir().path_join("convert-src.%s" % str(f.url).get_extension())
		var fa := FileAccess.open(tmp, FileAccess.WRITE)
		fa.store_buffer(bytes)
		fa.close()
		# a full pack needs the old file out first
		if pack.get("files", []).size() >= int(SoundPacks.LIMITS[str(pack.kind)].files):
			var d := await SoundPacks.delete_file(str(pack.id), int(f.id))
			if d.ok:
				pack = d.data
		var named := OS.get_user_data_dir().path_join(str(f.name) + "." + tmp.get_extension())
		DirAccess.rename_absolute(tmp, named)
		var ok := await _upload_one(u, named)
		DirAccess.remove_absolute(named)
		if ok and pack.get("files", []).any(func(x): return int(x.id) == int(f.id)):
			var d := await SoundPacks.delete_file(str(pack.id), int(f.id))
			if d.ok:
				pack = d.data
				_build()


## Files from before uploads were all converted to MP3.
static func _is_mp3_url(url: String) -> bool:
	return url.get_slice("?", 0).to_lower().ends_with(".mp3")
