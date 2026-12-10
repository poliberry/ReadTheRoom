class_name TableLayout
## Where every card goes for the current game state. A port of the web version's
## src/three/layout.ts, so the two place cards the same way.
##
## Each spec is a Dictionary: key, kind, text, pick, pack, pose, spawn (optional),
## spawn_from (optional key), interactive, hover_lift, narrow, order, glow (Color), dim.
## A pose is {space: "world" | "camera", pos: Vector3, rot: Vector3 (XYZ euler), face_up, scale}.

const FOV := 40.0
const CARD_W := 1.0
const CARD_H := 1.4
const PROMPT_DECK := Vector3(-3.3, 0.05, -0.6)
const RESPONSE_DECK := Vector3(3.3, 0.05, -0.6)
const PILE_CENTER := Vector3(0.9, 0.03, -0.2)
const GOLD := Color("#e9b23a")
const RED := Color("#e8472b")
const NONE := Color(0, 0, 0, 0)


static func _tan() -> float:
	return tan(deg_to_rad(FOV / 2.0))


static func hash01(s: String) -> float:
	# FNV-1a, as in the web version, so piles scatter the same way
	var h := 2166136261
	for b in s.to_utf8_buffer():
		h = ((h ^ b) * 16777619) & 0xffffffff
	return float(h % 1000) / 1000.0


static func world_flat(pos: Vector3, yaw := 0.0, face_up := false, scale := 1.0) -> Dictionary:
	return {"space": "world", "pos": pos, "rot": Vector3(-PI / 2, 0, yaw), "face_up": face_up, "scale": scale}


static func cam(pos: Vector3, rot := Vector3.ZERO, face_up := true, scale := 1.0) -> Dictionary:
	return {"space": "camera", "pos": pos, "rot": rot, "face_up": face_up, "scale": scale}


static func _pack(view: Dictionary, pack_id: Variant) -> String:
	if pack_id == null:
		return ""
	return str(view.get("packNames", {}).get(pack_id, ""))


static func compute(view: Dictionary, hand: Array, me_id: String, my_submitted: Array, selected: Array, judge_pick: int, aspect: float) -> Array:
	var specs := []
	var is_czar: bool = view.get("czarId") == me_id
	var prompt: Variant = view.get("prompt")
	var pick := int(prompt.get("pick", 1)) if prompt is Dictionary else 1
	var round_n := int(view.get("round", 0))
	var phase := str(view.get("phase", ""))
	var i_submitted := false
	for p in view.get("players", []):
		if p.id == me_id:
			i_submitted = bool(p.get("submitted", false))
	var hh_at := func(d: float) -> float: return d * _tan()
	var hw_at := func(d: float) -> float: return d * _tan() * aspect

	# ---- prompt choices (the judge picks this round's prompt) ----
	var choices: Array = view.get("promptChoices", [])
	if phase == "choosing" and choices.size():
		var d := 7.0
		var hw: float = hw_at.call(d)
		var n := choices.size()
		var scale := minf(1.5, (hw * 2 * 0.8) / (n * CARD_W * 1.18))
		var gap := CARD_W * scale * 1.18
		for i in n:
			var p: Dictionary = choices[i]
			var t := i - (n - 1) / 2.0
			var picked := is_czar and judge_pick == i
			specs.append({
				"key": "choice-%s" % p.id, "kind": "prompt",
				"text": p.text if is_czar else "", "pick": int(p.get("pick", 1)),
				"pack": _pack(view, p.get("packId")) if is_czar else "",
				"pose": cam(Vector3(t * gap, 0.55 + (0.18 if picked else 0.0), -d + (0.3 if picked else 0.0)), Vector3(0, 0, -t * 0.03), is_czar, scale),
				"spawn": world_flat(PROMPT_DECK), "interactive": is_czar, "index": i,
				"glow": GOLD if picked else NONE,
			})

	# ---- prompt card ----
	if prompt is Dictionary and phase != "gameOver":
		var d := 7.0
		var hh: float = hh_at.call(d)
		var hw: float = hw_at.call(d)
		var pose: Dictionary
		if phase == "submitting":
			pose = cam(Vector3(-minf(1.5, hw * 0.3), 0.35, -d), Vector3(0, 0.12, 0.02), true, 1.45)
		else:
			var s := 1.25
			pose = cam(Vector3(-hw + CARD_W * s / 2 + 0.35, hh - CARD_H * s / 2 - 1.05, -d), Vector3(0, 0.18, 0.02), true, s)
		specs.append({
			"key": "prompt-%s" % prompt.id, "kind": "prompt", "text": prompt.text, "pick": pick,
			"pack": _pack(view, prompt.get("packId")), "pose": pose,
			"spawn": world_flat(PROMPT_DECK), "spawn_from": "choice-%s" % prompt.id,
		})

	# ---- submissions ----
	var subs: Array = view.get("submissions", [])
	if phase == "submitting":
		var pile_slot := func(j: int, s: int) -> Dictionary:
			var r := hash01("%d-%d" % [round_n, s])
			var angle := s * 2.2 + r
			var rad := 0.25 + (s % 3) * 0.28
			return world_flat(Vector3(PILE_CENTER.x + cos(angle) * rad + j * 0.18, PILE_CENTER.y + s * 0.006 + j * 0.013, PILE_CENTER.z + sin(angle) * rad * 0.7 + j * 0.05), (r - 0.5) * 1.4 + j * 0.15, false, 1.05)
		var mine_piles := maxi(1, roundi(my_submitted.size() / float(pick))) if my_submitted.size() else 0
		for j in my_submitted.size():
			var c: Dictionary = my_submitted[j]
			specs.append({
				"key": "pile-%d-%d-%d" % [round_n, j / pick, j % pick], "spawn_from": c.id, "kind": "response",
				"text": c.text, "pack": _pack(view, c.get("packId")), "pose": pile_slot.call(j % pick, j / pick),
			})
		var slot := mine_piles
		for s in subs.size() - mine_piles:
			for j in pick:
				specs.append({
					"key": "pile-%d-%d-%d" % [round_n, slot, j], "kind": "response", "text": "",
					"pose": pile_slot.call(j, slot),
					"spawn": cam(Vector3(fmod(slot * 1.7, 6.0) - 3, 3.2, -7), Vector3(0, 0, 0.6), false, 0.8),
				})
			slot += 1
	elif (phase == "judging" or phase == "reveal") and subs.size():
		var d := 7.0
		var hh: float = hh_at.call(d)
		var hw: float = hw_at.call(d)
		var n := subs.size()
		var left := -hw + 2.35
		var right := hw - 0.25
		var top := hh - 1.0
		var bottom := -hh + 0.25
		var STEP := 1.05
		var group_w := func(s: float) -> float: return CARD_W * s * (1 + (pick - 1) * STEP)
		var best := {"rows": 1, "per_row": n, "scale": 0.5}
		for rows in range(1, 4):
			var per_row := ceili(n / float(rows))
			var s_w := (right - left) / (per_row * (1 + (pick - 1) * STEP) * CARD_W * 1.1)
			var s_h := (top - bottom) / (rows * CARD_H * 1.08)
			var scale := minf(minf(s_w, s_h), 1.12)
			if scale > best.scale:
				best = {"rows": rows, "per_row": per_row, "scale": scale}
		var per_row: int = best.per_row
		var scale: float = best.scale
		var rows := ceili(n / float(per_row))
		var cell_w := minf((right - left) / per_row, group_w.call(scale) * 1.14)
		var cell_h := minf((top - bottom) / rows, CARD_H * scale * 1.1)
		var grid_left := left + (right - left - cell_w * per_row) / 2
		var grid_top := (top + bottom) / 2 + cell_h * rows / 2 + 0.15
		for i in n:
			var sub: Dictionary = subs[i]
			var row := i / per_row
			var col := i % per_row
			var in_row := mini(per_row, n - row * per_row)
			var row_offset := (per_row - in_row) * cell_w / 2
			var cx := grid_left + row_offset + cell_w * (col + 0.5)
			var cy := grid_top - cell_h * (row + 0.5)
			var won: bool = phase == "reveal" and view.get("winningIndex") == i
			var lose: bool = phase == "reveal" and view.get("winningIndex") != i
			var picked := phase == "judging" and judge_pick == i
			var cards: Array = sub.get("cards", []) if sub.get("cards") != null else []
			var sc := scale * 1.12 if won else scale
			var gw: float = group_w.call(sc)
			for j in maxi(cards.size(), pick):
				var c: Variant = cards[j] if j < cards.size() else null
				var x := cx - gw / 2 + CARD_W * sc / 2 + j * CARD_W * sc * STEP
				specs.append({
					"key": "pile-%d-%d-%d" % [round_n, i, j], "kind": "response",
					"text": c.text if c else "", "pack": _pack(view, c.get("packId")) if c else "",
					"pose": cam(Vector3(x, cy + (0.1 if won else 0.0), -d + j * 0.02 + (0.25 if won or picked else 0.0)), Vector3.ZERO, c != null, sc),
					"spawn": world_flat(PILE_CENTER), "interactive": phase == "judging" and is_czar, "index": i,
					"glow": GOLD if won else (RED if picked else NONE), "dim": lose,
				})

	# ---- hand ----
	if phase != "gameOver" and phase != "lobby":
		var d := 5.0
		var hh: float = hh_at.call(d)
		var hw: float = hw_at.call(d)
		var away := phase == "judging" or phase == "reveal"
		var lowered := is_czar or i_submitted or away
		var n := hand.size()
		var scale := minf(1.0, (hh * 2 * 0.36) / CARD_H)
		var spacing := minf(CARD_W * scale * 0.82, (hw * 2 * 0.86) / maxi(n, 1))
		for i in n:
			var c: Dictionary = hand[i]
			var t := i - (n - 1) / 2.0
			var sel_idx := selected.find(c.id)
			var sel := sel_idx >= 0
			var base_y := -hh + CARD_H * scale * 0.36 - ((1.2 if away else 0.55) if lowered else 0.0)
			if is_czar:
				base_y = -hh - CARD_H * scale * 0.75  # the judge sits this round out: hand slides off-screen
			specs.append({
				"key": c.id, "kind": "response", "text": c.text, "pack": _pack(view, c.get("packId")),
				"pose": cam(Vector3(t * spacing, base_y - t * t * 0.012 + (0.42 if sel else 0.0), -d + i * 0.004 + (0.1 if sel else 0.0)), Vector3(0, 0, -t * 0.035), true, scale),
				"spawn": world_flat(RESPONSE_DECK), "interactive": not lowered, "hover_lift": true,
				"narrow": n > 4, "order": sel_idx + 1 if sel and pick > 1 else 0,
				"glow": RED if sel else NONE, "dim": false,
			})
	return specs
