# The Mason's buildings

Models the Mason made for its new buildings (DECISIONS 187), one `<name>.glb` each, built **in the sandbox** from its
scripts in [`tools/blender/mason/`](../../../tools/blender/mason/README.md) by the Agora server
(`sidecar/agora_sidecar/blender.py`). Same contract as W2's buildings ([`../buildings/README.md`](../buildings/README.md)):
metres, Y up, the front facing -Z, the origin at the centre of the footprint at floor level, `Collision-colonly`,
`Marker_*` and `Lamp_*` nodes, materials from `../materials/materials.json` by name, no images.

- The folder has a `.gdignore`: Godot's editor never imports these files (so there is no `.import` file and no import
  script). The bake reads each with `GLTFDocument` (`scripts/nordic/buildings.gd` `mason_model()`) and saves the
  building into the baked world as plain meshes; `tests/nordic_buildings_test.gd` reads them the same way.
- They are data. Loading one is safe; the scripts that make them are not: see the rule in `tools/blender/mason/`.
- A task never writes these files with its tools; only the sandboxed Blender run does. The server checks each one
  before any commit and merge (`workspace.glb_problems`: one well-formed binary glTF 2.0 that names no other file) and
  caps them (8 MB a file, 24 MB a change).
- Don't edit them by hand: change the script and let the Mason (or `tools/blender/mason.sh <name>`) build it again.
