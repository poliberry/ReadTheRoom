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
| `tex/felt_normal.png` | Baize fibre normal map, tiling | Generated from filtered noise by `tools/blender/make_textures.py` (numpy) | Self-made |
| `tex/leather_normal.png` | Pebbled leather normal map, tiling | As above | Self-made |
| `tex/wood.png` | Wood grain: tone / roughness / pores in R / G / B, tiling | As above | Self-made |

The baize, floorboards, glass, contact shadows, reflections sky and dust are shaders and
primitive meshes in `table/table.gd`, `table/table_set.gd` and `table/card3d.gd`, not files.

The Chaos deck's cards, the event card and the gold Double or Nothing chip (`chip.glb` in gold) are
built in `table/chaos_set.gd`.

To regenerate: `pip install bpy numpy pillow`, run the three scripts above, then
`godot --headless --import --path godot`. The textures' `.import` files turn mipmaps on; keep that.
