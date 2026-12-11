class_name CardText
## How a card's words are laid out, as on the web (src/three/cardText.ts): one size, wrapped to
## the card's width, a word too long for a line broken across lines (with a hyphen), and anything
## past the last line that fits cut off with "…".

const ELLIPSIS := "\u2026"
## The text size on hand cards (in 500-wide card pixels, before the font's own scale).
const HAND_SIZE := 36
const HYPHEN := "-"

const MIN_HEAD := 2
const MIN_TAIL := 3

static var _letters_re: RegEx
static var _alnum_re: RegEx


## How many letters and digits a piece has.
static func _letters(piece: String) -> int:
	if not _letters_re:
		_letters_re = RegEx.create_from_string("(*UCP)[\\p{L}\\p{N}]")
	return _letters_re.search_all(piece).size()


static func _alnum_end() -> RegEx:
	if not _alnum_re:
		_alnum_re = RegEx.create_from_string("(*UCP)[\\p{L}\\p{N}]$")
	return _alnum_re


## Lines for text at a fixed font size: at most max_lines, each no wider than max_width.
static func layout(text: String, font: Font, size: int, max_width: float, max_lines: int) -> PackedStringArray:
	var measure := func(s: String) -> float:
		return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	return layout_with(text, measure, max_width, max_lines)


## A word split after each of its hyphens (not a trailing one): "hand-me-down" is
## "hand-", "me-", "down".
static func _parts(word: String) -> PackedStringArray:
	var parts := PackedStringArray()
	var start := 0
	var at := word.find(HYPHEN)
	while at != -1 and at < word.length() - 1:
		parts.append(word.substr(start, at + 1 - start))
		start = at + 1
		at = word.find(HYPHEN, start)
	parts.append(word.substr(start))
	return parts


## The same, with any measure (a Callable giving a string's width).
static func layout_with(text: String, measure: Callable, max_width: float, max_lines: int) -> PackedStringArray:
	var words := RegEx.create_from_string("\\s+").sub(text.replace("\u2009", " "), " ", true).split(" ", false)
	var lines := PackedStringArray()
	var line := ""
	for word in words:
		# a word's own hyphens ("hand-me-down") are places it may break, as in a browser
		var parts := _parts(word)
		for i in parts.size():
			var part: String = parts[i]
			var test: String = (line + (" " if i == 0 else "") + part) if line else part
			if measure.call(test) <= max_width:
				line = test
				continue
			if line:
				lines.append(line)
			# a piece wider than the card: break it with a hyphen where it reaches the edge
			var rest := part
			while measure.call(rest) > max_width and rest.length() > 1:
				var n := rest.length() - 1
				while n > 1 and measure.call(rest.left(n) + HYPHEN) > max_width:
					n -= 1
				# as a typesetter would: at least 2 letters before the hyphen and 3 after it
				# (not counting punctuation), so no "personalit-y."
				while n > MIN_HEAD and _letters(rest.substr(n)) < MIN_TAIL and _letters(rest) >= MIN_HEAD + MIN_TAIL:
					n -= 1
				var piece := rest.left(n)
				lines.append(piece + HYPHEN if n > 1 and _alnum_end().search(piece) != null else piece)
				rest = rest.substr(n)
			line = rest
	if line:
		lines.append(line)
	max_lines = maxi(1, max_lines)
	if lines.size() <= max_lines:
		return lines
	var kept := lines.slice(0, max_lines)
	var last := kept[max_lines - 1]
	# drop whole words to make room while there are several, else letters
	while last.length() > 0 and measure.call(last.strip_edges(false, true) + ELLIPSIS) > max_width:
		var space := last.strip_edges(false, true).rfind(" ")
		last = last.left(space) if space > 0 else last.left(-1)
	kept[max_lines - 1] = last.strip_edges(false, true) + ELLIPSIS
	return kept
