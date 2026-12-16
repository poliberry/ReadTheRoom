extends Node
## Chaos with no server: stands a fake API behind Room and feeds it the views and snapshots the server would send, through the
## same code the real ones take (Room._enter / _apply, the lobby and game screens). Checks what each action sends and the music
## cues, and saves a screenshot of every Chaos moment: the lobby control, the draft, the perk sheet, the Puppet Master picker,
## each event's card and banner, Hot Potato, Blackout, Sudden Death, the votes, and the stamps and chips on the piles.
## RTR_CALM=1 turns on Reduce motion, RTR_QUALITY picks low | medium | high, RTR_TAG prefixes the file names.
##   RTR_AUTOTEST=res://tools/chaos_test.gd RTR_SHOTS=/tmp/chaos \
##   xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30


## The API with the network taken out: records what's posted and answers with the staged snapshot.
class FakeApi extends "res://core/api.gd":
	var snapshot := {}
	var sent := []  ## [path, body]
	var version := 1

	## The server's clock runs on frames here, so a slow machine films the same countdowns.
	func server_now() -> float:
		return 1.8e12 + Engine.get_process_frames() * 1000.0 / 30.0

	func request(method: String, path: String, body: Variant = null, _auth := true, _extra := PackedStringArray()) -> Result:
		await get_tree().process_frame
		var r := Result.new()
		r.ok = true
		r.status = 200
		r.data = {}
		if not path.begins_with("/rooms/room-1"):
			r.ok = false
			r.status = 404
			r.error = "Not here"
			return r
		if path.ends_with("/live"):
			r.data = {"sealed": null}
		elif method == "GET" or path.ends_with("/tick"):
			r.data = snapshot.duplicate(true)
		else:
			sent.append([path.trim_prefix("/rooms/room-1/"), body])
			# the server answers an action with a newer snapshot
			version += 1
			snapshot.view.version = version
			r.data = snapshot.duplicate(true)
		return r


const NAMES := ["Priya", "Marcus", "Jo", "Sam"]
const HAND := ["A tech CEO's shirtless sauna podcast.", "Ripped pants during a wedding dance.", "Being the only one who showed up in costume.", "The garter toss.", "A dorm room that smells like feet and ramen.", "Microdosing.", "An inflatable T. rex costume."]
const ANSWERS := ["Doing my taxes drunk.", "A ferret in my pants.", "Sixty feet of bubble wrap.", "The Loch Ness Monster's dating profile."]

var _shots := ""
var _tag := ""
var _api: FakeApi
var _errors := 0
var _seq := 0
var _feed := []
var _keep := {}


func _ready() -> void:
	_shots = OS.get_environment("RTR_SHOTS")
	_tag = OS.get_environment("RTR_TAG")
	DirAccess.make_dir_recursive_absolute(_shots)
	for k in ["reduceMotion", "tableTheme", "quality", "cardTheme", "tableHints", "musicVolume", "sfxVolume"]:
		_keep[k] = Prefs.get_value(k)
	Prefs.set_value("reduceMotion", OS.get_environment("RTR_CALM") == "1")
	Prefs.set_value("quality", OS.get_environment("RTR_QUALITY") if OS.get_environment("RTR_QUALITY") else "high")
	Prefs.set_value("tableHints", true)

	Api.set_script(FakeApi)
	_api = Api as Node
	Auth.me = {"id": "me", "name": "Dillon", "cardPoints": 12}
	Auth.status = Auth.Status.SIGNED_IN
	Auth.changed.emit()
	await _frames(20)

	# RTR_ONLY=votes,reveal runs just those scenes
	var only := OS.get_environment("RTR_ONLY").split(",", false)
	var scenes := {"lobby": _lobby, "draft": _draft, "perks": _perks, "puppet": _puppet, "events": _events, "hot_potato": _hot_potato,
		"blackout": _blackout, "sudden_death": _sudden_death, "piles": _piles, "votes": _votes, "reveal": _reveal, "pad": _pad}
	for name in scenes:
		if only.is_empty() or only.has(name):
			await scenes[name].call()
	_cues()

	for k in _keep:
		Prefs.set_value(k, _keep[k])
	print("CHAOSTEST done, errors=%d" % _errors)
	get_tree().quit(1 if _errors else 0)


# ---------------------------------------------------------------- staging

func _players(submitted := [], scores := [2, 3, 1, 4, 2]) -> Array:
	var out := [{"id": "me", "name": "Dillon", "score": scores[0], "submitted": submitted.has("me"), "connected": true, "cardPoints": 12}]
	for i in NAMES.size():
		out.append({"id": "p%d" % i, "name": NAMES[i], "score": scores[i + 1], "submitted": submitted.has("p%d" % i), "connected": true, "isBot": i > 1})
	return out


func _chaos(extra := {}) -> Dictionary:
	var c := {"level": "lots", "event": null, "worth": 1, "matchPoint": [], "suddenDeath": null,
		"held": {"me": 2, "p0": 1, "p1": 2, "p2": 0, "p3": 1}, "armour": ["p1"], "drafting": [], "vetoBy": null, "bankrupt": null,
		"pot": 0, "vote": null, "verdict": null, "feed": _feed.duplicate(true), "shop": 5}
	c.merge(extra, true)
	return c


func _view(phase: String, extra := {}, chaos := {}) -> Dictionary:
	var v := {"phase": phase, "round": 4, "hostId": "me", "czarId": "p3", "players": _players(),
		"settings": {"handSize": 7, "pointsToWin": 5, "submitSeconds": 60, "judgeSeconds": 60, "maxPlayers": 8, "choosePrompt": true, "chaos": "lots", "packIds": []},
		"prompt": {"id": "pr", "text": "My dating profile says I love hiking, but what I really love is _.", "pick": 1, "packId": "base"},
		"promptChoices": [], "submissions": [], "packNames": {"base": "Base pack"}, "sharedPacks": [], "doubles": [],
		"promptsLeft": 60, "responsesLeft": 300, "deadline": null, "nextTimerAt": null, "audience": 4,
		"effects": [], "emotes": [], "chat": [], "winningIndex": null, "roundWinnerId": null, "chaos": _chaos(chaos)}
	v.merge(extra, true)
	return v


func _hand(blind := false, without := []) -> Array:
	var out := []
	for i in HAND.size():
		if without.has(i):
			continue
		out.append({"id": "blind:%d" % out.size(), "text": ""} if blind else {"id": "c%d" % i, "text": HAND[i], "packId": "base"})
	return out


func _mine(extra := {}) -> Dictionary:
	var m := {"perks": ["double", "bribe"], "draft": null, "used": [], "peek": null, "peeked": false, "blind": false,
		"puppet": null, "puppetedBy": null, "ballot": null, "canVote": false, "objected": false}
	m.merge(extra, true)
	return m


## A snapshot arrives, as an action's reply or a poll would bring it.
func _push(view: Dictionary, hand: Array, mine: Variant = null, submitted := []) -> void:
	_api.version += 1
	view.version = _api.version
	var snap := {"room": {"id": "room-1", "code": "WXYZ", "isPublic": false}, "view": view, "hand": hand, "submitted": submitted}
	if view.get("chaos") is Dictionary and mine is Dictionary:
		snap.chaos = mine
	_api.snapshot = snap
	if Room.in_room():
		Room._apply(snap.duplicate(true))
	else:
		var r := Api.Result.new()
		r.ok = true
		r.data = snap.duplicate(true)
		Room._enter(r)
		Room.updated.emit()


func _note(body: Dictionary) -> void:
	_seq += 1
	body.seq = _seq
	body.at = Api.server_now()
	_feed.append(body)


func _subs(n: int, up: bool, chaos := {}) -> Array:
	var out := []
	for i in n:
		var s := {"cards": [{"id": "a%d" % i, "text": ANSWERS[i], "packId": "base"}] if up else null, "reactions": {}, "favouritedBy": []}
		if chaos.has(i):
			s.chaos = chaos[i]
		out.append(s)
	return out


# ---------------------------------------------------------------- scenes

func _lobby() -> void:
	var v := _view("lobby", {"round": 0, "prompt": null, "czarId": null, "chaos": null})
	v.erase("chaos")
	v.settings.chaos = "some"
	_push(v, [])
	await _frames(40)
	_check(Nav.screen != null and Nav.screen.get("_chaos") is Seg, "the lobby has a Chaos control")
	var seg: Seg = Nav.screen._chaos
	_check(seg.value == "some", "it shows the room's level (got %s)" % seg.value)
	await _shot("01-lobby")
	seg.select("lots", true)
	await _frames(10)
	_check(_last() == ["settings", {"chaos": "lots"}], "picking Lots sends the setting (sent %s)" % [_last()])
	seg.select("off", true)
	await _frames(10)
	_check(_last() == ["settings", {"chaos": "off"}], "Off is sent as \"off\" (sent %s)" % [_last()])


func _draft() -> void:
	var draft := ["double", "veto", "puppet"]
	_push(_view("choosing", {"round": 1, "czarId": "p0", "prompt": null, "chaos": _chaos({"drafting": ["me", "p0"], "held": {"me": 0}})}), _hand(), _mine({"perks": [], "draft": draft}))
	await _frames(70)
	_check(Nav.modals().size() == 1, "the draft opens by itself")
	await _shot("02-draft")
	var keep := _buttons(Nav.modals()[-1], "KEEP")
	_check(keep.size() == 3, "three perks to choose from (got %d)" % keep.size())
	if keep.size() == 3:
		keep[1].pressed.emit()
	await _frames(12)
	_check(_last() == ["perk", {"draft": "veto"}], "keeping one sends {draft} (sent %s)" % [_last()])
	_check(Nav.modals().is_empty(), "and the sheet closes")


func _perks() -> void:
	_push(_view("submitting", {"submissions": _subs(2, false), "players": _players(["p0", "p1"])}), _hand(), _mine())
	await _frames(70)
	await _shot("03-round")
	_key(KEY_P)
	await _frames(25)
	_check(Nav.modals().size() == 1, "P opens the perk sheet")
	await _shot("04-perk-sheet")
	var sheet: Node = Nav.modals()[-1] if Nav.modals().size() else null
	if sheet:
		var two := _buttons(sheet, "2")
		if two.size():
			two[0].pressed.emit()
		await _frames(12)
		_check(_last() == ["perk", {"use": "bribe", "amount": 2}], "a bribe sends its amount (sent %s)" % [_last()])
	_key(KEY_P)
	await _frames(20)
	var use := _buttons(Nav.modals()[-1], "USE") if Nav.modals().size() else []
	if use.size():
		use[0].pressed.emit()
	await _frames(12)
	_check(_last() == ["perk", {"use": "double"}], "Use sends {use} (sent %s)" % [_last()])

	# Pickpocket takes the hand card you picked; Puppet Master asks whose card; a peek shows what you saw
	Nav.screen._toggle("c3")
	_push(_view("submitting", {"submissions": _subs(2, false), "players": _players(["p0", "p1"])}), _hand(), _mine({"perks": ["pickpocket", "puppet"]}))
	await _frames(10)
	_key(KEY_P)
	await _frames(20)
	use = _buttons(Nav.modals()[-1], "USE") if Nav.modals().size() else []
	if use.size() == 2:
		use[1].pressed.emit()
		await _frames(12)
		await _shot("05-puppet-target")
		var who := _buttons(Nav.modals()[-1], "JO")
		_check(who.size() == 1, "Puppet Master offers the players still to play")
		if who.size():
			who[0].pressed.emit()
		await _frames(12)
		_check(_last() == ["perk", {"use": "puppet", "target": "p2"}], "choosing a target sends it (sent %s)" % [_last()])
	_key(KEY_P)
	await _frames(20)
	use = _buttons(Nav.modals()[-1], "USE") if Nav.modals().size() else []
	if use.size():
		use[0].pressed.emit()
	await _frames(12)
	_check(_last() == ["perk", {"use": "pickpocket", "card": "c3"}], "Pickpocket sends the picked card (sent %s)" % [_last()])

	_push(_view("submitting", {"submissions": _subs(2, false), "players": _players(["p0", "p1"])}), _hand(), _mine({"perks": ["armour"], "used": ["peek"], "peek": [{"id": "a1", "text": ANSWERS[1]}]}))
	await _frames(30)
	_check(Nav.modals().size() == 1, "a peek opens the sheet with what you saw")
	await _shot("06-peek")
	var buy := _buttons(Nav.modals()[-1], "BUY A RANDOM PERK · 5 CARD POINTS") if Nav.modals().size() else []
	_check(buy.size() == 1, "Lots sells a perk")
	if buy.size():
		buy[0].pressed.emit()
	await _frames(12)
	_check(_last() == ["perk", {"buy": true}], "buying sends {buy} (sent %s)" % [_last()])


func _puppet() -> void:
	var cards := [{"id": "x1", "text": "A sad handjob."}, {"id": "x2", "text": "Grandma's secret OnlyFans."}, {"id": "x3", "text": "Unseasoned chicken."}]
	_push(_view("submitting", {"submissions": _subs(1, false), "players": _players(["p0"])}), _hand(), _mine({"perks": ["double"], "used": ["puppet"], "puppet": {"target": "p2", "cards": cards, "until": Api.server_now() + 14000}}))
	await _frames(30)
	_check(Nav.modals().size() == 1, "the Puppet Master picker opens")
	await _shot("07-puppet-picker")
	var b := _buttons(Nav.modals()[-1], cards[1].text) if Nav.modals().size() else []
	if b.size():
		b[0].pressed.emit()
	await _frames(12)
	_check(_last() == ["perk", {"puppet": "x2"}], "picking a card sends {puppet} (sent %s)" % [_last()])
	_push(_view("submitting", {"submissions": _subs(2, false), "players": _players(["p0", "p2"])}), _hand(), _mine({"perks": ["double"]}))
	await _frames(10)
	_check(Nav.modals().is_empty(), "and it closes once the card's played")


func _events() -> void:
	var round_n := 5
	for e in TableChaos.EVENTS:
		round_n += 1
		_note({"kind": "event", "event": e})
		var chaos := {"event": e}
		var extra := {"round": round_n, "czarId": "p0", "prompt": null, "promptChoices": [{"id": "q1", "text": "", "pick": 1}, {"id": "q2", "text": "", "pick": 1}, {"id": "q3", "text": "", "pick": 1}]}
		if e == "suddenDeath":
			chaos.suddenDeath = ["p1", "p3"]
			extra.players = _players([], [2, 3, 4, 1, 4])
		if e == "bankrupt":
			chaos.bankrupt = "p3"
			chaos.pot = 1
			_note({"kind": "bankrupt", "playerId": "p3"})
		_push(_view("choosing", extra, chaos), _hand(e == "blackout"), _mine({"blind": e == "blackout"}))
		await _frames(48)
		await _shot("10-event-%s" % e)
		_check(Nav.screen._chaos.banner_showing(), "%s has its title card" % e)
		if e in ["doublePoints", "bankrupt"]:
			await _frames(80)
			await _shot("11-chip-%s" % e)
			_check(not Nav.screen._chaos.banner_showing(), "the title gives way to a chip")
		else:
			await _frames(12)


func _hot_potato() -> void:
	_push(_view("submitting", {"round": 20, "deadline": Api.server_now() + 15000, "submissions": _subs(2, false), "players": _players(["p0", "p1"])}, {"event": "hotPotato"}), _hand(), _mine())
	await _frames(150)
	await _shot("20-hot-potato")
	await _frames(170)
	await _shot("21-hot-potato-late")
	_check(Nav.screen._chaos._fuse != null, "Hot Potato shows its fuse")


func _blackout() -> void:
	_push(_view("submitting", {"round": 21, "submissions": _subs(1, false), "players": _players(["p0"])}, {"event": "blackout"}), _hand(true), _mine({"blind": true}))
	await _frames(80)
	await _shot("22-blackout")
	_key(KEY_3)
	await _frames(20)
	await _shot("23-blackout-picked")
	_key(KEY_ENTER)
	await _frames(12)
	_check(_last() == ["submit", {"cardIds": ["blind:2"]}], "a blind card is played by its place (sent %s)" % [_last()])


func _sudden_death() -> void:
	_push(_view("submitting", {"round": 22, "czarId": "p0", "submissions": _subs(1, false), "players": _players(["p1"], [2, 3, 4, 1, 4])}, {"event": "suddenDeath", "suddenDeath": ["p1", "p3"]}), _hand(), _mine())
	await _frames(80)
	await _shot("24-sudden-death")
	_check(not Nav.screen._can_play(), "a player off match point sits Sudden Death out")
	# Mutiny: the judge plays too
	_push(_view("submitting", {"round": 23, "czarId": "me", "submissions": _subs(1, false), "players": _players(["p1"])}, {"event": "mutiny"}), _hand(), _mine())
	await _frames(90)
	_check(Nav.screen._can_play(), "in a Mutiny the judge plays")
	await _shot("25-mutiny-judge-plays")


func _piles() -> void:
	var stamps := {0: {"chip": true}, 1: {"bribe": 2}, 2: {"grudge": "p2"}}
	_push(_view("judging", {"round": 24, "submissions": _subs(4, true, stamps), "players": _players(["me", "p0", "p1", "p2"])}, {"event": "doublePoints", "worth": 2, "vetoBy": "p2", "matchPoint": ["p3"]}), _hand(false, [2]), _mine({"perks": ["object"]}))
	await _frames(80)
	await _shot("30-judging-chips")


func _votes() -> void:
	var options := [{"pile": 0, "label": "Card 1"}, {"pile": 1, "label": "Card 2"}, {"pile": 2, "label": "Card 3"}, {"pile": 3, "label": "Card 4"}]
	var vote := {"kind": "mutiny", "options": options, "pick": null, "by": null, "ends": Api.server_now() + 12000, "voters": ["me", "p0", "p1", "p2", "p3"], "voted": ["p1"], "crowd": 0}
	var view := _view("vote", {"round": 25, "submissions": _subs(4, true), "players": _players(["me", "p0", "p1", "p2"])}, {"event": "mutiny", "vote": vote})
	_push(view, _hand(false, [2]), _mine({"canVote": true}), [{"id": "a2", "text": ANSWERS[2]}])
	await _frames(80)
	await _shot("40-vote-mutiny")
	await _tap(KEY_RIGHT)
	await _tap(KEY_RIGHT)
	_check(Nav.screen._chaos.vote_panel().cursor == 1, "the arrows move between the choices (on %d)" % Nav.screen._chaos.vote_panel().cursor)
	_key(KEY_SPACE)
	await _frames(12)
	_check(_last() == ["ballot", {"option": 1}], "Space casts the ballot (sent %s)" % [_last()])
	_key(KEY_3)
	await _frames(12)
	_check(_last() == ["ballot", {"option": 1}], "you can't vote for your own card (sent %s)" % [_last()])
	vote.voted = ["p1", "me", "p0"]
	_push(_view("vote", {"round": 25, "submissions": _subs(4, true), "players": _players(["me", "p0", "p1", "p2"])}, {"event": "mutiny", "vote": vote}), _hand(false, [2]), _mine({"canVote": true, "ballot": 1}), [{"id": "a2", "text": ANSWERS[2]}])
	await _frames(40)
	await _shot("41-vote-mutiny-voted")

	vote = {"kind": "corrupt", "options": [{"pile": null, "label": "Corrupt!"}, {"pile": null, "label": "Fair"}], "pick": 1, "by": "p1", "ends": Api.server_now() + 6000, "voters": ["me", "p0", "p2"], "voted": [], "crowd": 3}
	_push(_view("vote", {"round": 26, "winningIndex": 1, "roundWinnerId": "p1", "submissions": _subs(4, true, {1: {"bribe": 2}}), "players": _players(["me", "p0", "p1", "p2"])}, {"vote": vote}), _hand(false, [2]), _mine({"canVote": true}))
	await _frames(70)
	await _shot("42-vote-corrupt")
	_key(KEY_1)
	await _frames(12)
	_check(_last() == ["ballot", {"option": 0}], "1 votes Corrupt (sent %s)" % [_last()])

	vote = {"kind": "appeal", "options": [{"pile": 1, "label": "Card 2"}, {"pile": 3, "label": "Card 4"}], "pick": 0, "by": "p2", "ends": Api.server_now() + 8000, "voters": ["me", "p0"], "voted": ["p0"], "crowd": 2}
	var subs := _subs(4, true)
	for i in subs.size():
		subs[i].playerId = ["me", "p1", "p0", "p2"][i]
	_note({"kind": "perk", "perk": "object", "by": "p2"})
	_push(_view("vote", {"round": 27, "winningIndex": 1, "roundWinnerId": "p1", "submissions": subs, "players": _players(["me", "p0", "p1", "p2"])}, {"vote": vote}), _hand(false, [2]), _mine({"canVote": true}))
	await _frames(70)
	await _shot("43-vote-appeal")

	vote = {"kind": "overrule", "options": options, "pick": 2, "by": null, "ends": Api.server_now() + 6000, "voters": [], "voted": [], "crowd": 5}
	_push(_view("vote", {"round": 28, "winningIndex": 2, "roundWinnerId": "p0", "submissions": _subs(4, true), "players": _players(["me", "p0", "p1", "p2"])}, {"event": "overrule", "vote": vote}), _hand(false, [2]), _mine())
	await _frames(70)
	await _shot("44-vote-overrule")
	_check(not Nav.screen._chaos.voting(), "the audience's vote isn't yours to cast")


func _reveal() -> void:
	var subs := _subs(4, true, {
		0: {"chip": true, "points": -1},
		1: {"bribe": 2, "stolenFrom": "p2", "points": 2},
		2: {"burnt": true, "puppetBy": "p1"},
		3: {"grudge": "p2"},
	})
	for i in subs.size():
		subs[i].playerId = ["me", "p1", "p0", "p2"][i]
	var verdict := {"kind": "appeal", "options": [{"pile": 1, "label": "Card 2"}, {"pile": 3, "label": "Card 4"}], "counts": [3, 1], "flipped": false}
	_note({"kind": "verdict", "vote": "appeal", "flipped": false})
	_note({"kind": "steal"})
	_push(_view("reveal", {"round": 28, "winningIndex": 1, "roundWinnerId": "p1", "submissions": subs, "players": _players(["me", "p0", "p1", "p2"], [1, 3, 3, 4, 2])},
		{"event": "hotPotato", "verdict": verdict, "pot": 2, "matchPoint": ["p3"]}), _hand(false, [2]), _mine({"perks": ["object"]}))
	await _frames(80)
	await _shot("50-reveal-stamps")


## The controller: the left trigger opens the perks, the d-pad and A vote.
func _pad() -> void:
	_push(_view("submitting", {"round": 30, "submissions": _subs(2, false), "players": _players(["p0", "p1"])}), _hand(), _mine())
	await _frames(40)
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	await _frames(4)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await _frames(25)
	_check(Nav.modals().size() == 1, "the left trigger opens the perk sheet")
	var f := get_viewport().gui_get_focus_owner()
	_check(f is Button and Nav.modals().size() == 1 and Nav.modals()[-1].is_ancestor_of(f), "and the pad's focus is in it")
	await _shot("60-pad-perk-sheet")
	await _btn(JOY_BUTTON_B)
	await _frames(15)
	_check(Nav.modals().is_empty(), "B closes it")
	await _frames(20)
	await _shot("61-pad-hints")

	var options := [{"pile": 0, "label": "Card 1"}, {"pile": 1, "label": "Card 2"}]
	var vote := {"kind": "appeal", "options": options, "pick": 0, "by": "p2", "ends": Api.server_now() + 8000, "voters": ["me", "p0"], "voted": [], "crowd": 0}
	_push(_view("vote", {"round": 31, "winningIndex": 0, "roundWinnerId": "p1", "submissions": _subs(4, true), "players": _players(["me", "p0", "p1", "p2"])}, {"vote": vote}), _hand(false, [2]), _mine({"canVote": true}))
	await _frames(60)
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _frames(10)
	await _shot("62-pad-vote")
	await _btn(JOY_BUTTON_A)
	await _frames(12)
	_check(_last() == ["ballot", {"option": 1}], "A casts the ballot the d-pad is on (sent %s)" % [_last()])


## The music cues, as shared/chaos.ts musicCue reads the same views.
func _cues() -> void:
	var g: GDScript = load("res://screens/game.gd")
	var cue := func(phase: String, chaos: Dictionary) -> Dictionary: return g._chaos_cue(_view(phase, {}, chaos))
	_check(cue.call("vote", {}) == {"scene": "vote"}, "a vote plays the vote scene")
	_check(cue.call("submitting", {"event": "hotPotato"}) == {"hot_potato": true}, "Hot Potato ticks while cards are played")
	_check(cue.call("judging", {"event": "hotPotato"}) == {}, "and stops for the judge")
	_check(cue.call("choosing", {"event": "blackout"}) == {"blackout": true}, "Blackout muffles the round")
	_check(cue.call("judging", {"event": "blackout"}) == {}, "until the cards are up")
	_check(cue.call("submitting", {"matchPoint": ["p1"]}) == {"match_point": true}, "match point keeps the drums up")
	_check(cue.call("submitting", {"event": "suddenDeath", "suddenDeath": ["p1", "p3"]}) == {"sudden_death": true}, "Sudden Death has its own loop")
	_check(cue.call("lobby", {"matchPoint": ["p1"]}) == {}, "nothing in the lobby")
	_check(g._chaos_cue({"phase": "submitting"}) == {}, "nothing in a classic room")


# ---------------------------------------------------------------- helpers

func _last() -> Array:
	return _api.sent[-1] if _api.sent.size() else []


func _buttons(root: Node, text: String) -> Array:
	return root.find_children("*", "Button", true, false).filter(func(b): return (b as Button).text == text and b.is_visible_in_tree())


func _check(ok: bool, what: String) -> void:
	if not ok:
		_errors += 1
		print("CHAOSTEST FAIL: ", what)
	else:
		print("CHAOSTEST ok: ", what)


func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)


## A key held for a few frames: the arrows are polled, so a press and release in one frame is never seen.
func _tap(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(4)


func _btn(button: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(3)


func _axis(axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "%s%s.png" % [(_tag + "-") if _tag else "", name]
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file))
	print("CHAOSTEST shot ", file)
