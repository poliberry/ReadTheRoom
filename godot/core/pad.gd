extends Node
## Controllers and button prompts (autoload `Pad`).
##
## Every control the game answers to is an action in ACTIONS, bound to a keyboard key and a pad
## button, with the glyph to show for each (godot/ui/glyphs, drawn by assets/glyphs/make_glyphs.py).
## Pad also:
##   - tells which device was used last, and which prompts to show: "keyboard", "xbox" or
##     "playstation" (the "buttonPrompts" setting can pin one), emitting `prompts_changed`;
##   - keeps menus usable with a pad: with nothing focused (a screen or dialog just opened), it
##     focuses the first control there; it scrolls the focused control into view, closes dialogs
##     and goes back a page with B;
##   - hides the mouse pointer while a pad is in use;
##   - rumbles, if the "rumble" setting is on.
##
## Screens choose where pad focus goes by defining `pad_focus_root() -> Control`: return the part
## of the screen to focus in, or null when the screen drives the pad itself (the game's table).

signal prompts_changed(style: String)
signal input_changed(kind: String)  ## "mouse", "keyboard" or "pad"

## Directions and the face buttons double as Godot's ui_* actions (menu navigation), added in _ready.
const ACTIONS := {
	# in the game
	"rtr_left": {"label": "Previous card", "key": KEY_LEFT, "button": JOY_BUTTON_DPAD_LEFT, "axis": [JOY_AXIS_LEFT_X, -1], "glyph": ["left", "dpad_left", "dpad_left"]},
	"rtr_right": {"label": "Next card", "key": KEY_RIGHT, "button": JOY_BUTTON_DPAD_RIGHT, "axis": [JOY_AXIS_LEFT_X, 1], "glyph": ["right", "dpad_right", "dpad_right"]},
	"rtr_select": {"label": "Pick card", "key": KEY_SPACE, "button": JOY_BUTTON_A, "glyph": ["space", "a", "cross"]},
	"rtr_confirm": {"label": "Play / crown", "key": KEY_ENTER, "button": JOY_BUTTON_Y, "glyph": ["enter", "y", "triangle"]},
	"rtr_back": {"label": "Clear / back", "key": KEY_BACKSPACE, "button": JOY_BUTTON_B, "glyph": ["backspace", "b", "circle"]},
	"rtr_favourite": {"label": "Favourite", "key": KEY_F, "button": JOY_BUTTON_X, "glyph": ["f", "x", "square"]},
	"rtr_react": {"label": "React", "key": KEY_R, "button": JOY_BUTTON_LEFT_SHOULDER, "glyph": ["r", "lb", "l1"]},
	"rtr_chat": {"label": "Chat", "key": KEY_C, "button": JOY_BUTTON_RIGHT_SHOULDER, "glyph": ["c", "rb", "r1"]},
	"rtr_hud": {"label": "Action bar", "key": KEY_TAB, "button": JOY_BUTTON_BACK, "glyph": ["tab", "view", "create"]},
	"rtr_pause": {"label": "Menu", "key": KEY_ESCAPE, "button": JOY_BUTTON_START, "glyph": ["esc", "menu", "options"]},
}

## Glyphs for things that aren't one action (shown in the controls list).
const EXTRA_GLYPHS := {
	"move": ["left_right", "dpad_left_right", "dpad_left_right"],
	"navigate": ["up_down", "dpad", "dpad"],
	"accept": ["enter", "a", "cross"],
	"cancel": ["esc", "b", "circle"],
	"numbers": ["1", "", ""],
}

const STYLES := ["keyboard", "xbox", "playstation"]
const DEADZONE := 0.5
const REPEAT_DELAY := 0.38  ## a held stick or d-pad repeats after this...
const REPEAT_EVERY := 0.11  ## ...this often

var last_input := "mouse"  ## "mouse", "keyboard" or "pad"
var pad_style := "xbox"  ## the kind of pad last used ("xbox" or "playstation")
var _style := "keyboard"
var _mouse_moved := 0.0
var _textures := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for name in ACTIONS:
		_bind(name, ACTIONS[name])
	_pad_ui()
	Input.joy_connection_changed.connect(_on_joy)
	Prefs.changed.connect(func(key: String):
		if key == "buttonPrompts":
			_update_style())
	get_viewport().gui_focus_changed.connect(_on_focus)
	_update_style()


func _bind(name: String, a: Dictionary) -> void:
	if not InputMap.has_action(name):
		InputMap.add_action(name, DEADZONE)
	var k := InputEventKey.new()
	k.keycode = a.key  # the key with that label (the glyph shows the label)
	InputMap.action_add_event(name, k)
	if a.key == KEY_ENTER:
		var kp := InputEventKey.new()
		kp.keycode = KEY_KP_ENTER
		InputMap.action_add_event(name, kp)
	var b := InputEventJoypadButton.new()
	b.button_index = a.button
	InputMap.action_add_event(name, b)
	if a.has("axis"):
		var m := InputEventJoypadMotion.new()
		m.axis = a.axis[0]
		m.axis_value = a.axis[1]
		InputMap.action_add_event(name, m)


## Menus: the d-pad and left stick move focus, A presses, B backs out (Godot's own ui_* actions
## have most of these; make sure of all of them).
func _pad_ui() -> void:
	var add_button := func(action: String, button: int):
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadButton and e.button_index == button:
				return
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		InputMap.action_add_event(action, ev)
	var add_axis := func(action: String, axis: int, dir: float):
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadMotion and e.axis == axis and signf(e.axis_value) == dir:
				return
		var ev := InputEventJoypadMotion.new()
		ev.axis = axis
		ev.axis_value = dir
		InputMap.action_add_event(action, ev)
	add_button.call("ui_accept", JOY_BUTTON_A)
	add_button.call("ui_cancel", JOY_BUTTON_B)
	add_button.call("ui_up", JOY_BUTTON_DPAD_UP)
	add_button.call("ui_down", JOY_BUTTON_DPAD_DOWN)
	add_button.call("ui_left", JOY_BUTTON_DPAD_LEFT)
	add_button.call("ui_right", JOY_BUTTON_DPAD_RIGHT)
	add_axis.call("ui_up", JOY_AXIS_LEFT_Y, -1.0)
	add_axis.call("ui_down", JOY_AXIS_LEFT_Y, 1.0)
	add_axis.call("ui_left", JOY_AXIS_LEFT_X, -1.0)
	add_axis.call("ui_right", JOY_AXIS_LEFT_X, 1.0)
	for a in ["ui_up", "ui_down", "ui_left", "ui_right"]:
		InputMap.action_set_deadzone(a, DEADZONE)


# ---------------------------------------------------------------- which device


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		_used_pad(event.device)
	elif event is InputEventJoypadMotion and absf(event.axis_value) > DEADZONE:
		_used_pad(event.device)
	elif event is InputEventKey and event.pressed:
		_set_input("keyboard")
	elif event is InputEventMouseButton and event.pressed:
		_set_input("mouse")
	elif event is InputEventMouseMotion:
		# a nudge of the mouse isn't enough: the pad user might have bumped the desk
		_mouse_moved += event.relative.length()
		if _mouse_moved > 24.0:
			_set_input("mouse")


func _used_pad(device: int) -> void:
	_mouse_moved = 0.0
	var kind := style_of(Input.get_joy_name(device))
	if kind != pad_style:
		pad_style = kind
		_update_style()
	_set_input("pad")


## "xbox" or "playstation", from the name the pad reports. Other pads use the Xbox layout
## (that's how SDL maps them).
static func style_of(joy_name: String) -> String:
	var n := joy_name.to_lower()
	if n.contains("xbox") or n.contains("xinput"):
		return "xbox"  # ("Xbox Wireless Controller": not Sony's plain "Wireless Controller")
	for w in ["playstation", "dualsense", "dualshock", "ps3", "ps4", "ps5", "sony", "wireless controller"]:
		if n.contains(w):
			return "playstation"
	return "xbox"


func _set_input(kind: String) -> void:
	if kind == last_input:
		return
	last_input = kind
	if kind != "pad":
		_mouse_moved = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if kind == "pad" else Input.MOUSE_MODE_VISIBLE
	_update_style()
	input_changed.emit(kind)


func using_pad() -> bool:
	return last_input == "pad"


## The prompts to show: the setting, or the device in use ("keyboard" also covers the mouse).
func style() -> String:
	return _style


func _update_style() -> void:
	var pinned := str(Prefs.get_value("buttonPrompts"))
	var s := pinned if pinned in STYLES else (pad_style if last_input == "pad" else "keyboard")
	if s != _style:
		_style = s
		prompts_changed.emit(s)


func _on_joy(device: int, connected: bool) -> void:
	if connected:
		pad_style = style_of(Input.get_joy_name(device))
		_update_style()
	if Engine.get_main_loop() and is_inside_tree():
		var host: Node = get_tree().root
		UI.toast_main(host, "Controller connected" if connected else "Controller disconnected")


# ---------------------------------------------------------------- glyphs


## The glyph for an action (or an EXTRA_GLYPHS name) in a style (default: the current one).
func glyph(action: String, in_style := "") -> Texture2D:
	var s := in_style if in_style != "" else _style
	var names: Array = ACTIONS[action].glyph if ACTIONS.has(action) else EXTRA_GLYPHS.get(action, [])
	var i := STYLES.find(s)
	if names.is_empty() or i < 0 or str(names[i]) == "":
		return null
	return texture(s, str(names[i]))


func texture(set_name: String, name: String) -> Texture2D:
	var path := "res://ui/glyphs/%s/%s.svg" % [set_name, name]
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]


func label(action: String) -> String:
	return str(ACTIONS[action].label) if ACTIONS.has(action) else action


# ---------------------------------------------------------------- menus with a pad


func _process(_delta: float) -> void:
	if last_input == "mouse":
		return
	var root := focus_root()
	if root == null:
		return
	var vp := get_viewport()
	var f := vp.gui_get_focus_owner()
	if f == null or not f.is_visible_in_tree() or not root.is_ancestor_of(f):
		focus_first(root)


## Where pad focus belongs now: the top dialog, else what the screen asks for (null: nowhere).
func focus_root() -> Control:
	var modals := Nav.modals()
	for i in range(modals.size() - 1, -1, -1):
		var m: Node = modals[i]
		if m is Control and m.is_visible_in_tree():
			return m
	var screen: Control = Nav.screen
	if screen == null or not is_instance_valid(screen) or not screen.is_inside_tree():
		return null
	if screen.has_method("pad_focus_root"):
		return screen.pad_focus_root()
	return screen


## Focuses the first control that takes focus inside `root` (in reading order). Returns it.
func focus_first(root: Control) -> Control:
	var c := first_focusable(root)
	if c:
		c.grab_focus()
	return c


static func first_focusable(root: Node) -> Control:
	for c in root.get_children():
		if not (c is Control) or not c.visible:
			continue
		if c.focus_mode == Control.FOCUS_ALL and not (c is BaseButton and c.disabled) and c.is_visible_in_tree():
			return c
		var inner := first_focusable(c)
		if inner:
			return inner
	return null


## Keep the focused control in view inside any scroll container it sits in.
func _on_focus(c: Control) -> void:
	if c == null or last_input == "mouse":
		return
	var p := c.get_parent()
	while p:
		if p is ScrollContainer:
			p.ensure_control_visible(c)
		p = p.get_parent()


## B outside a dialog goes back a page (dialogs close themselves on ui_cancel).
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B):
		return
	if not Nav.modals().is_empty() or Room.in_room():
		return
	if Nav.page != "":
		get_viewport().set_input_as_handled()
		Nav.back()


## A held stick or d-pad direction, as presses that repeat: true on the first frame and then every
## REPEAT_EVERY seconds after REPEAT_DELAY. Call once per frame per action.
var _held := {}


func repeating(action: String, delta: float) -> bool:
	if not Input.is_action_pressed(action):
		_held.erase(action)
		return false
	if not _held.has(action):
		_held[action] = -REPEAT_DELAY
		return true
	_held[action] += delta
	if _held[action] >= REPEAT_EVERY:
		_held[action] = 0.0
		return true
	return false


# ---------------------------------------------------------------- rumble


## A short buzz on every connected pad (if the "rumble" setting is on and a pad is in use).
func rumble(weak: float, strong: float, secs: float) -> void:
	if last_input != "pad" or not Prefs.get_value("rumble"):
		return
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, weak, strong, secs)
