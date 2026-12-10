class_name Packs
## Card packs (the web's src/lib/packs.ts plus the pack calls and list cache from src/lib/api.ts).
##
## Static on purpose (no autoload): the official packs' summaries, the last list fetched for each
## tab and search, and the cards of every pack loaded so far.
##
##   var r := await Packs.list("public", "chat")   # Api.Result; r.data is an Array of PackSummary
##   var cached = Packs.cached_list("mine")         # last good result, or null
##   var data := await Packs.load_packs(["base"])   # Array of PackData ({} for one that failed)

## The official packs that ship with the game (the web's virtual:pack-index).
const INDEX := [
	{"id": "base", "name": "Read The Room: Base Pack", "nsfw": false, "promptCount": 179, "responseCount": 733,
		"description": "The original deck: awkward, crude, absurd, and absolutely not safe for your in-laws."},
	{"id": "office", "name": "Read The Room: After Hours at the Office", "nsfw": false, "promptCount": 58, "responseCount": 201,
		"description": "Workplace, remote-work, and corporate-life chaos for anyone who has survived a meeting that should have been an email."},
	{"id": "afterdark", "name": "Read The Room: After Dark", "nsfw": true, "promptCount": 150, "responseCount": 600,
		"description": "The filthy one. Hookups, dating apps, kinks, toys, and bedroom disasters. Strictly 18+, and strictly not for game night with your parents."},
	{"id": "hangover", "name": "Read The Room: Hangover", "nsfw": true, "promptCount": 100, "responseCount": 400,
		"description": "Booze, bad decisions, bodily functions, and the morning after. 18+ only. Hydrate between rounds."},
]

static var _lists := {}  # "scope|q" -> Array of PackSummary (last good result)
static var _data := {}  # pack id -> PackData


## Official packs as PackSummary dictionaries (the web's BUNDLED).
static func bundled() -> Array:
	var out := []
	for p in INDEX:
		var s: Dictionary = p.duplicate()
		s.merge({"ownerId": null, "ownerName": "Read The Room", "isPublic": true, "isOfficial": true, "playCount": 0, "updatedAt": ""})
		out.append(s)
	return out


static func is_bundled(id: String) -> bool:
	return INDEX.any(func(p): return p.id == id)


static func is_nsfw(p: Dictionary) -> bool:
	if p.get("nsfw", false):
		return true
	return INDEX.any(func(x): return x.id == p.get("id") and x.nsfw)


# ---------------------------------------------------------------- lists


static func _key(scope: String, q: String) -> String:
	return scope + "|" + q


## The last successful list for this tab and search, or null.
static func cached_list(scope: String, q := "") -> Variant:
	return _lists.get(_key(scope, q))


## GET /packs?scope=public|mine&q=... (remembered for cached_list).
static func list(scope: String, q := "") -> Api.Result:
	var r: Api.Result = await Api.get_json("/packs?scope=%s&q=%s" % [scope, q.uri_encode()])
	if r.ok and r.data is Array:
		_lists[_key(scope, q)] = r.data
	elif r.ok:
		r.ok = false
		r.error = "Request failed"
	return r


## Drop the remembered lists (after making, changing or deleting a pack).
static func forget_lists() -> void:
	_lists.clear()


## Every pack a room can use: official, public, your own (the web's usePackChoices). Starts from
## the remembered lists; pass fetch = true to refresh them first.
static func choices(fetch := false) -> Array:
	if fetch:
		await list("public")
		if Auth.signed_in():
			await list("mine")
	var seen := {}
	var out := []
	var mine: Array = cached_list("mine") if Auth.signed_in() and cached_list("mine") != null else []
	var pub: Array = cached_list("public") if cached_list("public") != null else []
	for p in bundled() + pub + mine:
		if not seen.has(p.id):
			seen[p.id] = true
			out.append(p)
	return out


# ---------------------------------------------------------------- cards


## One pack's cards (cached). r.data is the PackData.
static func get_pack(id: String) -> Api.Result:
	if _data.has(id):
		var hit := Api.Result.new()
		hit.ok = true
		hit.status = 200
		hit.data = _data[id]
		return hit
	var r: Api.Result = await Api.get_json("/packs/" + id.uri_encode())
	if r.ok and r.data is Dictionary:
		_data[id] = r.data
	return r


## Full pack data for each id, in order (the web's loadPacks). Returns [] if any can't load;
## `error` (optional) gets the message.
static func load_packs(ids: Array, error: Array = []) -> Array:
	var out := []
	for id in ids:
		var r := await get_pack(str(id))
		if not r.ok:
			error.append(r.error)
			return []
		out.append(r.data)
	return out


# ---------------------------------------------------------------- your packs


## draft: {name, description, isPublic, nsfw, prompts: [{text, pick}], responses: [String]}
static func create(draft: Dictionary) -> Api.Result:
	var r: Api.Result = await Api.post("/packs", draft)
	if r.ok:
		forget_lists()
	return r


static func update(id: String, draft: Dictionary) -> Api.Result:
	var r: Api.Result = await Api.request("PUT", "/packs/" + id.uri_encode(), draft)
	if r.ok:
		forget_lists()
		_data.erase(id)
	return r


static func delete(id: String) -> Api.Result:
	var r: Api.Result = await Api.request("DELETE", "/packs/" + id.uri_encode())
	if r.ok:
		forget_lists()
		_data.erase(id)
	return r


static func report(id: String, reason: String) -> Api.Result:
	return await Api.post("/packs/%s/report" % id.uri_encode(), {"reason": reason})


# ---------------------------------------------------------------- import


## Parses pack JSON in our format or the common community one ({black: [{text, pick}], white:
## [string | {text}]}), or plain text (lines with "_" or ending in "?" are prompts).
## Returns {prompts, responses, name?, description?}, or {error} when the JSON doesn't parse.
static func parse_import(raw: String) -> Dictionary:
	var trimmed := raw.strip_edges()
	var prompts := []
	var responses := []
	if trimmed.begins_with("{") or trimmed.begins_with("["):
		var json := JSON.new()
		if json.parse(trimmed) != OK:
			return {"error": "That isn't valid JSON (line %d: %s)." % [json.get_error_line(), json.get_error_message()]}
		var packs: Array = json.data if json.data is Array else [json.data]
		var out := {}
		for p in packs:
			if not p is Dictionary:
				continue
			if not out.has("name") and p.get("name") != null:
				out.name = str(p.name)
			if not out.has("description") and p.get("description") != null:
				out.description = str(p.description)
			var black = _first(p, ["prompts", "black", "blackCards"])
			var white = _first(p, ["responses", "white", "whiteCards"])
			for b in black:
				var text := _normalize(b if b is String else str(b.get("text", "")) if b is Dictionary else "")
				if text:
					var pick := int(float(b.get("pick", 0))) if b is Dictionary and str(b.get("pick", "")).is_valid_float() else 0
					prompts.append({"text": text, "pick": pick if pick else maxi(1, text.count("_"))})
			for w in white:
				var text: String = (w if w is String else str(w.get("text", "")) if w is Dictionary else "").strip_edges()
				if text:
					responses.append(text)
		out.prompts = prompts
		out.responses = responses
		return out
	var blanks := RegEx.create_from_string("_+")
	for line in trimmed.split("\n"):
		var t := line.strip_edges()
		if not t:
			continue
		if t.contains("_") or t.ends_with("?"):
			prompts.append({"text": _normalize(t), "pick": maxi(1, blanks.search_all(t).size())})
		else:
			responses.append(t)
	return {"prompts": prompts, "responses": responses}


static func _first(p: Dictionary, keys: Array) -> Array:
	for k in keys:
		if p.get(k) is Array:
			return p[k]
	return []


## Trims and turns runs of underscores into one blank.
static func _normalize(t: String) -> String:
	return RegEx.create_from_string("_{2,}").sub(t.strip_edges(), "_", true)


## How many blanks a prompt has.
static func count_blanks(text: String) -> int:
	return text.count("_")


## A prompt as shown on a card: each blank drawn as a long line.
static func show_blanks(text: String) -> String:
	return RegEx.create_from_string("_+").sub(text, "______", true)
