# Table models and textures: sources and licences

Everything in this folder was made for Read The Room. No third-party assets are used.

| File | What it is | Source | Licence |
| --- | --- | --- | --- |
| `table_rail.glb` | Padded leather rail, wooden racetrack and apron, brass inlay ring | Modelled procedurally in Blender (bpy 5.3) by `tools/blender/make_table_props.py` | Self-made, same licence as the game |
| `chip.glb` | A poker chip (body, edge inserts, inlay as three material slots) | As above | Self-made |
| `tumbler.glb` | Whisky tumbler, its whisky, two ice cubes | As above | Self-made |
| `deck_box.glb` | The game's tuck box (the wordmark is drawn on in Godot) | As above | Self-made |
| `chaos_tray.glb` | The lacquered tray the Chaos deck sits in, with brass corners | Modelled procedurally in Blender (bpy 5.3) by `tools/blender/make_chaos_props.py` | Self-made |
| `bomb.glb` | Hot Potato's bomb and its fuse (the fuse's UVs run along it, so it can burn down) | As above | Self-made |
| `room.glb` | The card room round the table: walls, panelling, floor, ceiling, rug, window, door, bar, bookcase and books, chesterfield, club chair, lamps, picture frames, and the table's pedestal | Modelled procedurally in Blender (bpy 5.3) by `tools/blender/make_room.py` | Self-made |
| `bottles.glb` | Four bottle shapes and a rocks glass for the bar | As above | Self-made |
| `room_props.json` | Where the bottles stand and where the room's lights are | Written by `make_room.py` | Self-made |
| `tex/room_light.png` | The room's lighting, baked in Cycles from the scene above (one light group per channel) | Rendered by `make_room.py` | Self-made |
| `tex/felt_normal.png` | Baize fibre normal map, tiling | Generated from filtered noise by `tools/blender/make_textures.py` (numpy) | Self-made |
| `tex/leather_normal.png` | Pebbled leather normal map, tiling | As above | Self-made |
| `tex/wood.png` | Wood grain: tone / roughness / pores in R / G / B, tiling | As above | Self-made |
| `tex/damask.png` | Wallpaper motif and paper texture, tiling | As above | Self-made |
| `tex/rug.png` | The rug's border, ornament and wear as masks | As above | Self-made |
| `tex/city.png` | The city at night outside the window | As above | Self-made |
| `tex/paintings.png` | Four pictures for the frames | As above | Self-made |

The baize, floorboards, glass, contact shadows, reflections sky, dust and the haze under the lamp are
shaders and primitive meshes in `table/table.gd`, `table/table_set.gd`, `table/room_set.gd` and
`table/card3d.gd`, not files.

The Chaos deck's cards, the event card and the gold Double or Nothing chip (`chip.glb` in gold) are
built in `table/chaos_set.gd`.

To regenerate: `pip install bpy numpy pillow`, run the scripts above (`make_textures.py` before
`make_room.py`, which bakes for a few minutes), then `godot --headless --import --path godot`. The
textures' `.import` files turn mipmaps on; keep that. `room_light.png` is the exception: lossless, no
mipmaps and no alpha-border fix (its alpha is a light channel), so keep its `.import` as it is.
