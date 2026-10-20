# The Nordic buildings

The architecture of the Nordic world (ART_DIRECTION, DECISIONS 65), as glTF 2.0 binaries made in Blender by the
scripts in [`tools/blender/`](../../../tools/blender). **Do not edit the `.glb` files by hand: change a script and
rebuild.** References: [`docs/reference/nordic/round2/`](../../../docs/reference/nordic/round2/README.md); preview
renders: [`docs/images/nordic/buildings/`](../../../docs/images/nordic/buildings). The Mason's own buildings, under the
same contract, are in [`../mason/`](../mason/README.md), built only in the sandbox (DECISIONS 187).

## Rebuild

```sh
tools/blender/build.sh                  # every model (a few seconds); or name some: tools/blender/build.sh lodge jetty
tools/blender/build.sh --render         # and the preview renders (Cycles on the CPU: minutes)
tools/import_assets.sh                  # let Godot import what changed
tools/run_tests.sh nordic_buildings_test
```

`build.sh` runs Blender headless (`$BLENDER`, else `blender` on the `PATH`, else `~/.local/bin/blender`; made with
5.2.2 LTS, 4.2 or later should do). The same script gives the same file. The previews want the textures and the
overcast sky that `python3 tools/fetch_assets.py` fetches.

## Conventions

- **Metres, Y up, the front facing -Z** (the glass and the main entrance), the **origin at the centre of the
  footprint at floor level** (the interior floor is y = 0). Seen from the front (from -Z), +X is on your left.
- Walls go down below the floor (to y = -1.2 .. -1.6), and decks, jetties and boardwalks stand on posts down to
  y = -1.6 .. -3.4, so a building can sit into uneven rock and a walk into water without gaps; let the terrain
  and the water hide them.
- **Colliders** come in the file: a node named `Collision-colonly` that Godot's importer turns into a
  `StaticBody3D` named `Collision` with a trimesh shape (no visible mesh): floors, decks, walls, glass (doorways
  open), and every flight of steps as a ramp along its nosings, no steeper than 37 degrees (DECISIONS 63).
  `tests/nordic_buildings_test.gd` walks a player-sized capsule up each building's stairs and through its doors.
- **Markers** are empty nodes (`Node3D`): `Marker_*` for where things meet (stair feet, doors, the arrival point,
  the model plinth, the jetty), facing their -Z; `Lamp_*` where the world should put warm lights inside (the
  files carry emissive light strips but no lights); `End_*` at the boardwalk pieces' open edges, facing out.
- Steps rise at most 0.18 m; doorways are at least 1.27 m clear.
- No lanterns or bollard lights anywhere: the warm windows and the amber `ask` lamps are meant to be the brightest
  warm things in the frame (ART_DIRECTION). The site lamp and the mast's beacon are cool white and red.

## The models

Bounds are the visible meshes' (colliders and markers aside), checked by the test to within 10 cm (the tiling
pieces to 5 mm). Triangles are the visible meshes'.

| File | What | Footprint (walls) | Bounds min .. max | Triangles | Key nodes and markers |
| --- | --- | --- | --- | --- | --- |
| `lodge.glb` | The owner's home base (Home), the arrival point (`03`) | U, 24 x 17.7 m: x -12..12, z -8..9.66 (main wing z -8..0, back wing x -12..-3, z 0..8, private wing x 1.2..10.26, z 0.3..9.66, its roof to z 12) | (-12.0, -1.6, -14.28) .. (16.78, 4.52, 12.0) | 19,976 | `WindowFrame`, `WindowScreen`, `Marker_Arrival`, `Marker_StairFront`, `Marker_StairEast`, `Marker_Courtyard`, `Marker_Door_*`, `Marker_Fire`, `Marker_LinearFire`, `Marker_Screen_living`, `Marker_Screen_office`, `Lamp_1..7` |
| `builders_hall.glb` | Builder's hall (`04`; `05` as a shell) | 30 x 10 m: x -15..15, z -5..5 | (-16.0, -1.4, -7.9) .. (15.0, 4.65, 5.6) | 7,410 | `Marker_ModelPlinth` (top centre of the plinth), `Marker_StairFoot`, `Marker_Entrance`, `Lamp_1..5` |
| `correspondent_post.glb` | The Mailman's post (`06`; `07` as a shell) | 7 x 8 m: x -3.5..3.5, z -4..4, 6.75 m tall | (-6.03, -2.2, -7.23) .. (3.9, 6.75, 4.3) | 4,786 | `Marker_Jetty` (the deck's -X end, where the jetty meets it), `Marker_Entrance`, `Lamp_1..2` |
| `genesis_cliff_house.glb` | Genesis's house on the cliff ledge | 9 x 7 m: x -4.5..4.5, z -3.5..3.5; reading room 6.65 m tall | (-4.8, -1.2, -3.5) .. (4.5, 6.65, 3.85) | 6,866 | `Marker_Entrance` (outside the west door), `Marker_Terrace`, `Lamp_1..3` |
| `lab.glb` | The Project Lab on the north plot (DECISIONS 148) | 9.1 x 7 m: x -4.55..4.55, z -3.5..3.5; ceiling 3.5 | (-4.9, -1.2, -5.24) .. (5.15, 4.5, 3.75) | 4,146 | `Marker_Entrance` (on the deck before the door), `Marker_Board` (the back wall's inside face), `Lamp_1..2` |
| `claude_code.glb` | The Workshop on the south-west plot (`tools/blender/nordic_claude_code.py`; DECISIONS 273) | 7.4 x 9.5 m: x -3.7..3.7, z -3.9 (the glass gable) ..5.6, its frame and teeth on to z -4.9 and the deck to -5.5; soffits 2.75..3.8 | (-3.7, -4.6, -5.54) .. (3.7, 4.08, 5.85) | 5,104 | `Marker_Entrance` (on the deck before the door), `Marker_Desk` (the desk's middle on the dais), `Lamp_1..3` |
| `council_hall.glb` | The council hall on its islet south of the draft boardwalk's turn (DECISIONS 191; `tools/blender/nordic_council_hall.py`) | 21.5 x 11.5 m box (x -10.75..10.75, z -5.75..5.75) round a drum 11.5 m across, the stoa to z -9.65; ceiling 4.15, the lantern to 7.55 | (-11.2, -1.2, -10.61) .. (11.2, 7.73, 6.35) | 28,526 | `Inscription` (the frieze's bronze letters), `Marker_StairFoot` (the steps' foot, where the boardwalk ends), `Marker_Entrance` (inside the door), `Lamp_1..4` (the table, the reading table, the alcove, the exedra) |
| `jetty.glb` | Timber jetty on piles, cleats, a ladder | 3 x 20 m, deck top y = 0; shore end +Z | (-1.67, -3.4, -10.08) .. (1.67, 0.9, 10.0) | 3,802 | `Marker_ShoreEnd`, `Marker_SeaEnd`, `Marker_Boat` (where the boat lies, at a water level 0.8 m under the deck) |
| `boat.glb` | Small clinker boat under a canvas cover | 5 x 1.7 m; origin on the waterline, bow -Z | (-0.85, -0.35, -2.64) .. (0.85, 1.1, 2.64) | 3,298 | `Boat`, `Canvas`, `Marker_Bow` |
| `radio_mast.glb` | `user.notify`: 12 m lattice mast | 1.4 x 1.4 m footing | (-0.7, -0.6, -0.7) .. (0.7, 13.6, 0.7) | 2,488 | `MastLight` (the emissive red beacon), `Marker_Light` |
| `formwork.glb` | A Genesis draft: timber formwork, rebar, site lamp | 8 x 6 m: x -4..4, z -3..3 | (-5.04, -0.2, -4.76) .. (5.79, 3.0, 4.99) | 10,872 | `SiteLamp` (the lamp's cool lens), `Marker_Lamp` |
| `boardwalk_segment.glb` | 4 m straight boardwalk, 2.6 m wide (two side by side), along Z: boards over a slim fascia, stringers set back 0.32 m | x -1.3..1.3, z -2..2, deck top y = 0 | (-1.3, -3.0, -2.0) .. (1.3, 0.0, 2.0) | 762 | `End_A` (-Z), `End_B` (+Z) |
| `boardwalk_corner.glb` | 90 degree corner, open on +Z and +X | x -1.3..1.3, z -1.3..1.3 | (-1.3, -3.0, -1.3) .. (1.3, 0.0, 1.3) | 848 | `End_A` (+Z), `End_B` (+X) |
| `boardwalk_landing.glb` | 4.4 x 4.4 m landing, open on all sides | x -2.2..2.2, z -2.2..2.2 | (-2.2, -3.0, -2.2) .. (2.2, 0.0, 2.2) | 1,048 | `End_N`, `End_S`, `End_E`, `End_W` |

Levels worth knowing:

- **Lodge:** floor 0, ceiling 3.2, roof 3.62; deck -0.04; both deck stairs land at **-0.94** (5 risers of 0.18 m);
  the courtyard steps from the back wing's door land at -0.51. The roof cantilevers 3 m over the front deck. The
  private wing (DECISIONS 103): ceiling 3.5, roof 3.92, cantilevered 2.4 m west past the office's glass; doorways
  x 8.4..9.75 in the inner wall and 8.6..9.95 in the media wall (z 5.0..5.45), 2.4 m high; the screens' markers face
  out into their rooms (-Z), the TV's on the media wall at (4.7, 1.3, 5.0), the office's on the courtyard wall at
  (1.5, 1.45, 7.45).
- **Builder's hall:** floor 0, ceiling 4.2, roof 4.65; the terrace along the glass -0.03; its steps land at
  **-0.67**. The entrance block is at the +X end, the model plinth (5.2 x 4.8 m, top 0.55) at the -X end.
- **Mailman's post:** floor 0, ceiling 6.3; deck -0.04.
- **Genesis's cliff house:** floor 0; the library's glass is set back 0.9 m inside a concrete frame.
- **The Workshop:** floor 0 (polished concrete), the dais at the west end 0.45 (three risers of 0.15 on
  0.32 m treads, the full width, from z 2.46 to 3.1); a sawtooth roof of three teeth across the hall, each rising
  north from a valley at 2.75 to a ridge at 3.8, its glass upright at the ridge facing north (-X), the hall's length;
  the east gable glass at z -3.9, its door x -0.6..0.6 to 2.4; the deck -0.04; the walls and slab down to -4.6.

### Tiling

- **Boardwalk:** segments butt end to end along Z (4 m apart); a corner's open edges sit flush with a segment's
  end; a landing takes a segment at the middle of any edge, and is wide enough (4.4 m for a 2.6 m deck) that a
  segment leaving it up to about 30 degrees off square still lands on it, as the world lays them at its turns
  (`scripts/nordic/boardwalks.gd`; `Layout.DECK_WIDTH`, `LANDING_PIECE`). Turn the corner (90 degree steps) for
  other turns. The deck is 2.6 m wide since 2026-10-06 (DECISIONS 76: 1.6 m felt narrow). Since
  2026-10-07 the world lays only the segments: at its turns and junctions it builds a joint to the turn itself
  (`scripts/nordic/joints.gd`, DECISIONS 89), whose corners don't stand proud of the ways as the square landing's did,
  and carries the segments' posts on down to the rock or the sea floor.
- **The cliff's stair** is no longer a module (the stacked `cliff_stair.glb` read as a freestanding tower): the
  world cuts it into the rock face itself, flights along the face in lanes cut into the rock
  (`scripts/nordic/cliff.gd`, `fjord.gd`; DECISIONS 78).

## Materials

Every surface uses one of the materials in [`../materials/materials.json`](../materials/materials.json), by name
(`nordic_concrete`, `nordic_timber_black`, `nordic_deck`, `nordic_oak`, `nordic_glass`, `nordic_steel_black`,
...). The `.glb` files carry **plain glTF factors only** (base colour, roughness, metallic, alpha, emission), so
they look right on import without any texture; the photographed surfaces are CC0 Poly Haven textures, fetched by
`tools/fetch_assets.py` into `assets/external/` and never committed. UVs are box-projected at real scale: one UV
unit is one tile of the material's photograph (its real size, `tile` in the table), boards laid the right way
(concrete boards level, cladding upright, each deck board on one photographed plank).

To give a building its photographed surfaces in Godot:

```gdscript
const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")
var lodge: Node3D = load("res://assets/nordic/buildings/lodge.glb").instantiate()
BuildingMaterials.apply(lodge)   # ORM materials (albedo x tint, normal, AO/roughness/metallic), shared by name
```

Without the textures it keeps the plain materials (and warns once per texture). Glass, steel, light strips and
the screen keep their plain materials either way.

## The lodge's live window

`WindowScreen` is a flat 3 x 1.8 m quad in a recess of the inner concrete wall of the living room, facing -Z
(towards the glass), centred at (4.5, 1.65, 0.10), with UVs 0..1 and (0, 0) at its top left as seen from the room.
Show the live view of Builder's bench by giving it a material whose albedo is the camera's `ViewportTexture`
(`material_override` on the `WindowScreen` node), rendered only while someone can see it (ART_DIRECTION, Screens).
`WindowFrame` is the steel frame and reveal round it.

## Previews

`tools/blender/build.sh --render` writes Blender (Cycles) renders under an overcast sky to
[`docs/images/nordic/buildings/`](../../../docs/images/nordic/buildings): `lodge.jpg` (from the deck, as in `03`)
and `lodge_overview.jpg`, `builders_hall.jpg` (as in `04`), `correspondent_post.jpg` (as in `06`),
`genesis_cliff_house.jpg`, and `props.jpg` (the jetty, boat, mast, formwork and boardwalk pieces together; the render predates
the stair's removal and still shows it).
They show the models and their photographed materials with warm lamps at the `Lamp_` markers, round stand-in
granite and water; they are not engine captures, and say nothing about how the world will light them.

## Materials and licences

All textures are CC0 from [Poly Haven](https://polyhaven.com) (listed in `assets/manifest.json`):
`wood_textured_concrete` (board-formed concrete), `black_painted_planks` (cladding), `wood_planks_grey`
(decking), `oak_wood_planks` (oak), `concrete_floor_worn_001` (the hall's floor), `dark_wooden_planks` (the boat),
`plank_flooring_03` (formwork), `hessian_380` (canvas); the previews' sky is `kloofendal_overcast_puresky`. The
geometry is made by the scripts in this repository.
