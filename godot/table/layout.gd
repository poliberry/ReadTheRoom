class_name TableLayout
## Where every card goes for the current game state.
## Each spec is a Dictionary: key, kind, text, pick, pack, pose, spawn (optional),
## spawn_from (optional key), interactive, hover_lift, narrow, order, glow (Color), dim.
## A pose is {space: "world" | "camera", pos: Vector3, rot: Vector3 (XYZ euler), face_up, scale}.

const FOV := 40.0
const CARD_W := 1.0
const CARD_H := 1.4
const PROMPT_DECK := Vector3(-3.3, 0.05, -0.6)
const RESPONSE_DECK := Vector3(3.3, 0.05, -0.6)
const PILE_CENTER := Vector3(0.9, 0.03, -0.2)
const CAM_POS := Vector3(0, 7.4, 7.6)  ## where Table3D's camera sits
const SEAT_R := 5.85  ## the others sit out on the rail, clear of the cards in play
const SEAT_BAND := 0.3  ## the top of the window the seats use: cards held up to you stay below it
const GOLD := Color("#e9b23a")
const RED := Color("#e8472b")
const NONE := Color(0, 0, 0, 0)


static func _tan() -> float:
	return tan(deg_to_rad(FOV / 2.0))


static func hash01(s: String) -> float:
	# FNV-1a hash, so piles scatter the same way every time
	var h := 2166136261
	for b in s.to_utf8_buffer():
		h = ((h ^ b) * 16777619) & 0xffffffff
	return float(h % 1000) / 1000.0


static func world_flat(pos: Vector3, yaw := 0.0, face_up := false, scale := 1.0) -> Dictionary:
	return {"space": "world", "pos": pos, "rot": Vector3(-PI / 2, 0, yaw), "face_up": face_up, "scale": scale}


static func cam(pos: Vector3, rot := Vector3.ZERO, face_up := true, scale := 1.0) -> Dictionary:
	return {"space": "camera", "pos": pos, "rot": rot, "face_up": face_up, "scale": scale}


## The other players, in seat order: clockwise round the table from your left.
static func seats(players: Array, me_id: String) -> Array:
	var ids := players.map(func(p): return str(p.id))
	var at := ids.find(me_id)
	if at < 0:
		return ids
	var out := []
	for k in range(1, ids.size()):
		out.append(ids[(at + k) % ids.size()])
	return out


## Where seat i of k sits on the table (y = felt), at distance r from the middle. You sit at the
## near edge (your hand); the others spread over the far side, left to right.
static func seat_point(i: int, k: int, r := SEAT_R) -> Vector3:
	var span := clampf(36.0 * (k - 1), 0.0, 110.0)  # wider, and the side seats drop down among the cards
	var deg := 90.0 + span / 2 - (span * i / float(k - 1) if k > 1 else 0.0)
	var a := deg_to_rad(deg)
	return Vector3(cos(a) * r, 0.02, -sin(a) * r * 0.94 + 0.15)


## A card held in a fan at a seat, its back to you. (Held upright they'd show you a sliver from
## up here, so the fan turns to face the camera.)
static func _held(seat: Vector3, i: int, n: int) -> Dictionary:
	var z := (seat + Vector3(0, 0.3, 0) - CAM_POS).normalized()  # the face looks away from you
	var x := Vector3.UP.cross(z).normalized()
	var y := z.cross(x).normalized()  # up the card, and so up the screen
	var spread := minf(0.15, 1.2 / maxf(n, 1))
	var held := Basis(x, y, z)
	var s := 0.46
	var r := CARD_H * s * 0.75  # the cards turn about a point below their middle, like a held fan
	var pivot := seat + Vector3(0, 0.25, 0) - y * r
	# held up clear of the felt: the outer cards of a wide fan reach down by a corner
	var low := INF
	for k in ([0, n - 1] if n > 1 else [0]):
		var bk := held * Basis(Vector3(0, 0, 1), -(k - (n - 1) / 2.0) * spread)
		var c := pivot + bk.y * r
		low = minf(low, c.y - absf(bk.x.y) * CARD_W * s / 2 - absf(bk.y.y) * CARD_H * s / 2)
	pivot.y += maxf(0.0, 0.04 - low)
	var a := (i - (n - 1) / 2.0) * spread
	var b := held * Basis(Vector3(0, 0, 1), -a)
	var pos := pivot + b.y * r - z * (i * 0.007)  # a card's thickness apart: the fan turns them in their own plane, so they never cross
	return {"space": "world", "pos": pos, "rot": b.get_euler(EULER_ORDER_XYZ), "face_up": true, "scale": s}


static func _pack(view: Dictionary, pack_id: Variant) -> String:
	if pack_id == null:
		return ""
	return str(view.get("packNames", {}).get(pack_id, ""))


static func compute(view: Dictionary, hand: Array, me_id: String, my_submitted: Array, selected: Array, judge_pick: int, aspect: float, hovered := "", submit_order: Array = []) -> Array:
	var specs := []
	var chaos: Dictionary = view.get("chaos") if view.get("chaos") is Dictionary else {}
	var mutiny: bool = chaos.get("event") == "mutiny"
	# a Mutiny's judge plays like everyone else
	var is_czar: bool = view.get("czarId") == me_id and not mutiny
	var benched: bool = chaos.get("suddenDeath") is Array and not (chaos.suddenDeath as Array).has(me_id)
	var prompt: Variant = view.get("prompt")
	var pick := int(prompt.get("pick", 1)) if prompt is Dictionary else 1
	var round_n := int(view.get("round", 0))
	var phase := str(view.get("phase", ""))
	var voting := false  # in a vote you have a say in: the answers are yours to pick from
	if phase == "vote":
		phase = "judging"  # a vote keeps the answers held up as they were for the judge
		var vote = chaos.get("vote")
		voting = vote is Dictionary and (vote.get("voters", []) as Array).has(me_id)
	var i_submitted := false
	for p in view.get("players", []):
		if p.id == me_id:
			i_submitted = bool(p.get("submitted", false))
	var hh_at := func(d: float) -> float: return d * _tan()
	var hw_at := func(d: float) -> float: return d * _tan() * aspect

	var hand_size := int(view.get("settings", {}).get("handSize", 10))
	var seat_ids := seats(view.get("players", []), me_id)
	var held := {}
	if phase != "lobby" and phase != "gameOver":
		for p in view.get("players", []):
			if p.id == me_id:
				continue
			var n := hand_size
			if phase in ["submitting", "judging", "reveal"] and bool(p.get("submitted", false)) and (mutiny or p.id != view.get("czarId")):
				n -= pick * (2 if (view.get("doubles", []) as Array).has(p.id) else 1)
			n = clampi(n, 0, 12)
			held[p.id] = n
			var seat := seat_point(seat_ids.find(p.id), seat_ids.size())
			for c in n:
				specs.append({
					"key": "seat-%s-%d" % [p.id, c], "kind": "response", "text": "",
					"pose": _held(seat, c, n), "spawn": world_flat(RESPONSE_DECK), "seat": true,
				})

	var choices: Array = view.get("promptChoices", [])
	if phase == "choosing" and choices.size():
		var d := 7.0
		var hw: float = hw_at.call(d)
		var n := choices.size()
		var scale := minf(1.3, (hw * 2 * 0.8) / (n * CARD_W * 1.18))
		var cy := minf(0.55, hh_at.call(d) * (1 - 2 * SEAT_BAND) - CARD_H * scale / 2 - 0.18)  # below the seats
		var gap := CARD_W * scale * 1.18
		for i in n:
			var p: Dictionary = choices[i]
			var t := i - (n - 1) / 2.0
			var picked := is_czar and judge_pick == i
			specs.append({
				"key": "choice-%s" % p.id, "kind": "prompt",
				"text": p.text if is_czar else "", "pick": int(p.get("pick", 1)),
				"pack": _pack(view, p.get("packId")) if is_czar else "",
				"pose": cam(Vector3(t * gap, cy + (0.18 if picked else 0.0), -d + (0.3 if picked else 0.0)), Vector3(0, 0, -t * 0.03), is_czar, scale),
				"spawn": world_flat(PROMPT_DECK), "interactive": is_czar, "index": i,
				"glow": GOLD if picked else NONE,
			})

	if prompt is Dictionary and phase != "gameOver":
		var d := 7.0
		var hh: float = hh_at.call(d)
		var hw: float = hw_at.call(d)
		var pose: Dictionary
		if phase == "submitting":
			pose = cam(Vector3(-minf(1.5, hw * 0.3), minf(0.35, hh * (1 - 2 * SEAT_BAND) - CARD_H * 1.25 / 2), -d), Vector3(0, 0.12, 0.02), true, 1.25)
		else:
			var s := 1.15
			pose = cam(Vector3(-hw + CARD_W * s / 2 + 0.35, hh * (1 - 2 * SEAT_BAND) - CARD_H * s / 2, -d), Vector3(0, 0.18, 0.02), true, s)
		specs.append({
			"key": "prompt-%s" % prompt.id, "kind": "prompt", "text": prompt.text, "pick": pick,
			"pack": _pack(view, prompt.get("packId")), "pose": pose,
			"spawn": world_flat(PROMPT_DECK), "spawn_from": "choice-%s" % prompt.id,
		})

	var subs: Array = view.get("submissions", [])
	if phase == "submitting":
		var pile_slot := func(j: int, s: int) -> Dictionary:
			var r := hash01("%d-%d" % [round_n, s])
			var angle := s * 2.2 + r
			var rad := 0.25 + (s % 3) * 0.28
			return world_flat(Vector3(PILE_CENTER.x + cos(angle) * rad + j * 0.18, PILE_CENTER.y + (s * pick + j) * 0.014, PILE_CENTER.z + sin(angle) * rad * 0.7 + j * 0.05), (r - 0.5) * 1.4 + j * 0.15, false, 1.05)
		var mine_piles := maxi(1, roundi(my_submitted.size() / float(pick))) if my_submitted.size() else 0
		# Your own answers lie face down in the first slots, like everyone's until the reveal. They have their own keys, so yours
		# fly out of your hand instead of taking over a card someone else already put down.
		for j in my_submitted.size():
			var c: Dictionary = my_submitted[j]
			var mine := pile_slot.call(j % pick, j / pick) as Dictionary
			specs.append({
				"key": "pile-%d-m%d-%d" % [round_n, j / pick, j % pick], "spawn_from": c.id, "kind": "response",
				"text": c.text, "pack": _pack(view, c.get("packId")), "pose": mine,
			})
		var slot := mine_piles
		for s in subs.size() - mine_piles:
			# from the hand of whoever played it (the cards leaving their fan are the last ones)
			var by: String = submit_order[s] if s < submit_order.size() else ""
			for j in pick:
				specs.append({
					"key": "pile-%d-%d-%d" % [round_n, s, j], "kind": "response", "text": "",
					"spawn_from": ("seat-%s-%d" % [by, int(held.get(by, 0)) + j]) if by else "",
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
		var top := hh * (1 - 2 * SEAT_BAND)  # below the seats
		var bottom := -hh + 0.6  # clear of the big button in the corner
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
					"spawn": world_flat(PILE_CENTER), "spawn_from": "pile-%d-m0-%d" % [round_n, j],
					"interactive": voting or (phase == "judging" and is_czar and view.get("phase") != "vote"), "index": i,
					"glow": GOLD if won else (RED if picked else NONE), "dim": lose,
				})

	if phase != "gameOver" and phase != "lobby":
		var d := 5.0
		var hh: float = hh_at.call(d)
		var hw: float = hw_at.call(d)
		var away := phase == "judging" or phase == "reveal"
		var lowered := is_czar or benched or i_submitted or away
		var n := hand.size()
		var scale := minf(0.85, (hh * 2 * 0.29) / CARD_H)
		var spacing := minf(CARD_W * scale * 0.8, (hw * 2 * 0.8) / maxi(n, 1))
		# the hovered card's neighbours lean away so it shows in full: the ones on top of it (to its
		# right) by the whole overlap, the ones under it by a little
		var hov := -1
		if not lowered:
			hov = hand.find_custom(func(h): return h.id == hovered)
		var overlap := maxf(0.0, CARD_W * scale * 1.08 - spacing)
		for i in n:
			var c: Dictionary = hand[i]
			var t := i - (n - 1) / 2.0
			var sel_idx := selected.find(c.id)
			var sel := sel_idx >= 0
			var push := 0.0
			if hov >= 0 and i != hov:
				push = overlap * (0.75 if i > hov else -0.35)
			var base_y := -hh + CARD_H * scale * 0.22 - ((1.0 if away else 0.45) if lowered else 0.0)
			if is_czar:
				base_y = -hh - CARD_H * scale * 0.75  # the judge sits this round out: hand slides off-screen
			specs.append({
				"key": c.id, "kind": "response", "text": c.text, "pack": _pack(view, c.get("packId")),
				"pose": cam(Vector3(t * spacing + push, base_y - t * t * 0.012 + (0.36 if sel else 0.0), -d + i * 0.004 + (0.1 if sel else 0.0)), Vector3(0, 0, -t * 0.035), not str(c.id).begins_with("blind:"), scale),  # Blackout: played blind
				"spawn": world_flat(RESPONSE_DECK), "interactive": not lowered, "hover_lift": true,
				"narrow": n > 4, "order": sel_idx + 1 if sel and pick > 1 else 0,
				"glow": RED if sel else NONE, "dim": false,
			})
	return specs
