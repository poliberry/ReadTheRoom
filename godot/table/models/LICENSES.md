# Table models and textures: sources and licences

Everything in this folder was made for Read The Room; nothing was downloaded. No third-party
asset packs are used (in particular nothing from the Unity Asset Store, whose standard EULA
ties its assets to Unity projects).

| File | What it is | Source | Licence |
| --- | --- | --- | --- |
| `table_rail.glb` | Padded leather rail, wooden racetrack and apron, brass inlay ring | Modelled procedurally in Blender (bpy 5.3) by `tools/blender/make_table_props.py` | Self-made, same licence as the game |
| `chip.glb` | A poker chip (body, edge inserts, inlay as three material slots) | As above | Self-made |
| `tumbler.glb` | Whisky tumbler, its whisky, two ice cubes | As above | Self-made |
| `deck_box.glb` | The game's tuck box (the wordmark is drawn on in Godot) | As above | Self-made |
| `tex/felt_normal.png` | Baize fibre normal map, tiling | Generated from filtered noise by `tools/blender/make_textures.py` (numpy) | Self-made |
| `tex/leather_normal.png` | Pebbled leather normal map, tiling | As above | Self-made |
| `tex/wood.png` | Wood grain: tone / roughness / pores in R / G / B, tiling | As above | Self-made |

Built in Godot rather than Blender (no files): the baize, floorboards, glass, contact shadows,
the reflections sky and the dust are shaders and primitive meshes in `table/table.gd`,
`table/table_set.gd` and `table/card3d.gd`.

To regenerate: `pip install bpy numpy pillow`, run the two scripts above, then
`godot --headless --import --path godot`. The textures' `.import` files turn mipmaps on (they
tile across large surfaces); keep that if they are ever re-imported from scratch.
