# UI style: the card room

The table is a dim card room: navy baize under a warm lamp, a stitched leather rail on lacquered
wood with a brass inlay, chips, a tumbler. The interface is made of the same things, kept flat
enough to read from a sofa: card stock, smoked glass, dark leather, and thin brass edges.

Everything below lives in `ui/ui.gd` (class `UI`). Use the helpers; don't build boxes by hand
unless a helper can't do it, and then start from `UI.box()` plus `UI.shadow()`.

## Palette

| Name | Value | Use |
| --- | --- | --- |
| `INK` / `INK_2` / `INK_3` | `#16130f` `#26211b` `#3a332b` | Text on paper; the dark button face |
| `PAPER` / `CARD` | `#f3ede2` `#fbf8f1` | Text on dark; card stock panels, text boxes |
| `MUTED` / `MUTED_2` | `#7c7468` `#a59d90` | Hints: `MUTED` on paper only, `MUTED_2` on dark only |
| `ACCENT` / `ACCENT_2` | `#e8472b` `#c93a20` | The brand red: "on" states, the primary button, alerts |
| `MUSTARD` | `#e9b23a` | Focus rings, the gold button, the judge |
| `BRASS` / `BRASS_HI` / `BRASS_LO` | `#c9a25a` `#f0d79a` `#96733a` | Edges. `BRASS` on dark, `BRASS_LO` on paper, `BRASS_HI` for hover and highlights |
| `LEATHER` / `LEATHER_2` | `#2a1b13` `#3b271b` | Solid dark panels (prefer `UI.leather_color()`, which follows the table theme) |
| `EDGE` | `#2c1f15` | The outline of small things on paper (swatches, switches, sliders) where black ink used to be |
| `SLAB` | warm black, 82% | Smoked glass over the felt |
| `OK`, `TEAL` | `#3f9b5c` `#2f8f83` | Success, music |

Contrast (WCAG): `INK` on `CARD` 17:1, `MUTED` on `CARD` 4.3:1 (hints only, 13px and up, weight 600
or more), `PAPER` on `SLAB` or leather 14:1 or more, `MUTED_2` on leather 6:1, `BRASS` on leather
7:1, `CARD` on the primary button's red 4.2:1 and on the green 4.3:1 (bold caps, 12px and up).
Don't put `MUTED` on dark or `BRASS` text on paper.

## Type

- Body and controls: `UI.font(weight, width)` (Archivo, or the player's interface font).
- Big caps (`UI.heading`, the wordmark, buttons, `UI.eyebrow`): condensed Archivo, upper case.
  Keep these for game-show moments: mode names, scores, callouts.
- Titles of dialogs and pages: `UI.title(text, size, color)`, Fraunces (bundled, OFL, see
  `fonts/look/OFL.txt`) in sentence case. One per surface. 24 to 32px.
- An eyebrow over a title is `MUTED` on paper and `BRASS` on dark.

## Surfaces

| Surface | Helper | Recipe |
| --- | --- | --- |
| Card stock (dialogs, forms, pop-outs) | `UI.paper(padding, radius)`; box only: `UI.paper_box(radius)` | `CARD`, 2px `BRASS_LO` edge, soft shadow, paper grain |
| Smoked glass (HUD panels over the felt) | `UI.slab(padding, radius)`; box only: `UI.slab_box(radius)` | `SLAB`, 1px `BRASS` edge at 50% |
| Leather (toasts, empty states, bars, tooltips) | `UI.leather(padding, radius)`; box only: `UI.leather_box(radius)` | the rail's leather in shadow, 1px `BRASS` edge, soft shadow |
| A tile on paper | `PackUI.tile(...)` | `CARD`, 2px `BRASS_LO` edge on a 4px brass lift |
| A text box | theme default; box only: `UI.field_box(focused)` | `PAPER`, faint edge; focused: ink edge and a mustard halo |

- Shadows are soft: `UI.shadow(box, size, drop, alpha)`. No hard black "lift" shadows and no 2px
  black outlines: where the old look used `UI.INK` as a border, use `BRASS_LO` on paper,
  `Color(UI.BRASS, 0.5)` on dark, or `EDGE` for small marks.
- `UI.grain(control, inset)` puts paper grain on any panel you built yourself. It turns itself off on
  low quality.
- `UI.rule()` is a thin brass line under a title (`UI.rule(false)` on dark).
- Dark panels follow the table theme through `UI.leather_box()` / `UI.leather_color()`; the modal's
  dim does too. Brass, paper and the accent stay the same in every theme.

## Controls

- Buttons: `UI.button(text, kind, size, icon)`. Kinds: `card` (ivory, brass edge), `primary` (red),
  `dark` (ink, brass edge), `mustard`, `ok`. They are chips: a face on a darker edge of its own
  colour, a soft shadow, a line of light along the top. One `primary` per surface.
- Icon buttons: `UI.icon_button(icon, tip, on_paper, size)`: smoked glass with a brass rim on the
  felt, a faint outline on paper.
- Round HUD buttons: `DockButton` (`ui/extras/dock_button.gd`). Pop-outs: `DockPop.paper_panel()`.
- `Seg` (tabs: a tray with the picked option as a chip; pass `dark = true` on the felt), `Switch`,
  `Stepper`, `UI.slider`, `UI.check`, `Spinner`.
- Dialogs: `Modal` (title in Fraunces, a brass rule, the room dimmed and blurred behind).

## Focus, motion, quality

- Controller focus is a 3px `MUSTARD` ring with a dark halo (`UI._focus_ring()`); text boxes get an
  ink edge and a mustard halo. Never set a focusable control's `focus` stylebox to empty unless it
  draws its own ring.
- Check `Prefs.get_value("reduceMotion")` before any tween that moves or scales; fades are fine.
- On `quality == "low"`: no grain, no wall lights in the menu backdrop, and `TableSet` drops its
  own detail. Don't add blur or per-frame redraws to HUD panels.

## The menu backdrop

`ui/menu_backdrop.gd` is the real table (`TableSet`, the baize, cards left on it) seen from a low
camera that swings slowly round one end; `main.gd` lays a warm vignette over it. Screens over it
should leave it visible: put text on a surface (or give it a shadow, as the wordmark has), not
straight on the picture, when it is smaller than a heading.

## The table HUD and the lobby

`game.gd`, `screens/game/*` and `lobby.gd` follow the same recipes:

- Seat plates, pile tags, the room code tag and the small pills are smoked glass (`UI.SLAB`) with a
  thin brass rim, brighter round your own plate. The judge's plate and the lobby's code button are
  card white on a `BRASS_LO` lift.
- The banner over your hand is a plaque: ink with a brass rim, or the accent or mustard on a darker
  edge of its own colour (`#7c2413`, `#86621f`), with a soft shadow. It stays in `UI.heading`, as do
  scores, the timer and the Chaos banner.
- The answer sheet, results and perk cards are `UI.paper_box` with grain. Lobby title, vote panel
  title and perk names are `UI.title`.
- Reaction buttons sit on a `BRASS_LO` lift; picked, the edge is a darkened shade of the fill.

Layout rules that keep things from covering each other:

- At the reveal the winner's banner hangs over the answer sheet's top edge (`Reveal.TAB`), clear of
  the name tags above it.
- The button hints bar wraps onto more rows to stay right of the banner and the answer sheet
  (`_controls_room` in `game.gd`).

`tools/hud_look_test.gd` stages all of it without a server and re-shoots the home screen's mode
pictures (`ui/modes/*.webp`, 960x600) with `RTR_MODES=ui/modes`.
