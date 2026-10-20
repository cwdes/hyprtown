# Building a new building (the Mason's guide)

How the Mason adds a building to the Nordic world end to end (DECISIONS 187): its model, its place on a plot, its
room, its residents, and the checks it must pass. Read `docs/ART_DIRECTION.md` for the look and
`assets/nordic/buildings/README.md` for the models' contract; this is the short version with the steps.

## The look: one family, not boxes

Every building is a **concrete-and-glass pavilion** of the Lab's family (after
*Ex Machina*'s Juvet hotel): a long wall of grey board-formed concrete (form-tie holes on a grid), one or two walls of
floor-to-ceiling glass in thin black steel with a transom at 2.6 m, the opposite side clad in black timber battens, a
flat roof of weathered timber over an oak soffit that **oversails the glass by about 1.3 m**, an oak floor, a timber
deck before the door on the levelled rock, warm light strips at the glass heads. Floor 0, ceiling 3.5, roof top 3.95.
What changes from one to the next is proportion, which sides are glass, the roof's north-light slot, and the inside.
No ornament, no pitched roofs, no lanterns outside, no colour beyond the materials' own. Warm lamps inside are the
brightest warm thing in the frame.

## 1. The model: `tools/blender/mason/<name>.py`

A Blender script you write, built **only in the sandbox** by the server (no network, no home folder, no other
programs): before each `look`, `run_checks` and `finish`, every script you changed is built into
`assets/nordic/mason/<model>.glb`. You never write a `.glb`. Use the kit, which you can read but not change:

- `tools/blender/mason_parts.py`: `Pavilion(width, depth, door=(x0, x1))` and its modules, in this order:
  `floor`, `back_wall` (+Z concrete), `side_wall(-1|+1, clad=True, openings=[(z0, z1, y0, y1)])` and/or
  `glass_side(-1|+1)`, `front_glass` (the -Z glass with the door), `roof(slot=True|False)`, `deck`, `light_strip`,
  `lamps([(x, z), ...])`, `council(seats=5)` for a council chamber (below), and last `colliders`. `floors()` returns
  what to copy into the layout. `preview(width, depth)` gives a preview camera.
- `tools/blender/nordic_kit.py` underneath it: `box`, `prism`, `wall` (with openings), `glazing`, `boards`, `battens`,
  `ties`, `steps` (with a ramp collider), `beam`, `post`, `quad`, `marker`, `collide`, `collide_ramp`.

```python
from nordic_kit import Kit
import mason_parts as parts

def chamber(kit: Kit):
    p = parts.Pavilion(width=11.0, depth=9.0, door=(-0.7, 0.7))
    p.floor(kit); p.back_wall(kit); p.side_wall(kit, -1); p.glass_side(kit, +1)
    p.front_glass(kit); p.roof(kit, slot=True); p.deck(kit); p.light_strip(kit)
    p.lamps(kit, [(-2.5, 0.0), (2.5, 0.0)])
    p.council(kit, seats=5)
    p.colliders(kit)

MODELS = {"council_chamber": {"build": chamber, "preview": parts.preview(11.0, 9.0)}}
```

The contract (`assets/nordic/buildings/README.md`): metres, Y up, the front (glass and door) facing -Z, the origin at
the footprint's centre at floor level; materials only from `assets/nordic/materials/materials.json`; nodes `Shell`,
`Glass`, `Frames`, `Deck`, `Lights`, `Collision-colonly`, `Marker_Entrance` (on the deck before the door) and `Lamp_<n>`;
steps rise at most 0.18 m and every flight has a ramp collider no steeper than 37 degrees; doorways at least 1.27 m
clear. Limits: 8 MB a model, 24 MB a change, about 20,000 triangles for a pavilion.

## 2. Its place: `scripts/nordic/layout.gd`

- A plot: `Layout.free_plots()` lists the free ones (`PLOTS` without `used_by`; plot 4 on the crown north-west of the
  lodge is 12 x 10 m, plot 1 north-west 9 x 8 m). Give the plot `"used_by": "<model>"`. **Always leave one plot free**
  for the next agent Genesis drafts (`tests/nordic_test.gd` seats one there): if yours takes the last, add a plot too:
  a `PLOTS` entry on land clear of the ways, a footpath in `PATHS` that starts on an existing path's point (not at a
  junction another path climbs from), and its `PLOT_WAYS` entry (the walk probe refuses a plot without one).
- `BUILDINGS["<model>"] = {"at": Vector3(x, floor height, z), "facing": degrees, "size": Vector3(w, h, d)}`: the
  key is the model's name. The floor height is the rock's at the plot's middle (look, then adjust); `facing` points the
  glass front down the path that arrives.
- `MODEL_FLOORS` (the deck), `ROOM_FLOORS` (the room), `MODEL_MARKERS` (at least `Marker_Entrance`), and `DOORWAYS`
  (just inside the door, and a clear spot in the room: the walk probe walks in there). `Pavilion.floors()` prints the
  rectangles.
- `scripts/nordic/terrain.gd` `PADS`, `flora.gd` and `rocks.gd` `KEEP_CLEAR`: level the rock under the floor and deck
  and keep trees and boulders off them, as the Lab's entries do.
- A `PLACES` entry is optional (it adds the building to the ? sheet's places, which `tests/nordic_test.gd` lists, so
  adding one changes that test and asks the owner once).

## 3. Its room: `scripts/nordic/interiors/<model>.gd` (optional)

Without one, the building gets the plain room (`plain_room.gd`: its shell dressed, a warm light at each `Lamp_`
marker, the sky through its glass), and what the model holds is its only furniture. A building in the layout with a
script of that name is furnished by it (`interiors.gd` `room_sources()`): an
`extends Node3D` script built like `lab.gd`: in `_ready()`, `Kit.shell(self)`, `Kit.dress_shell(...)`,
an `InteriorMesh` for the furniture, `Kit.place_prop(m, boxes, "<prop>", at, yaw)` for each piece, `m.commit(self,
"Furniture")`, `Kit.prop_lights(self, m)`, `Kit.colliders(self, boxes)`, `Kit.building_lights(self, energy)`. The
furniture families already in the world (`assets/nordic/props/`): `desk`, `desk_chair`, `desk_lamp`, `dining_table`,
`dining_chair`, `bench`, `shop_stool`, `bar_stool`, `armchair`, `lounge_chair`, `sofa`, `sofa_dark`, `low_table`,
`coffee_table`, `side_table`, `side_cabinet`, `bookshelf`, `book_stack`, `library_ladder`, `rug`, `floor_lamp`,
`table_lamp`, `brass_lamp`, `candles`, `candelabra`, `globe`, `celestial_globe`, `armillary`, `plant_floor`,
`plant_pot`, `plant_tree`, `vase_branches`, `scrolls`, `basket_scrolls`, `paper_stack`, and more (`ls
assets/nordic/props`). Never a scene file: tasks don't write scenes.

## 4. Who lives there

Genesis can draft an agent **homed in the building** once it is merged: `propose_contractor` with `"home":
"<model>"` (the server checks that the model is in `assets/nordic/mason/` and the building in the layout; up to 12 to a
building). It then stands in the building, not on a plot: at the model's `Marker_CouncilSeat_<n>` markers in order when
it has them, else at its `DOORWAYS` room spot (`scripts/world.gd` `building_home`).

**A council chamber** (members who deliberate in turns while the owner sits in): `Pavilion.council(kit, seats=N)`
places `Marker_CouncilSpeaker` (before the back wall, facing the room), `Marker_CouncilSeat_1..N` on an arc, each
facing the speaker's spot, and `Marker_CouncilSeat_Owner` nearest the door, with a low oak stool behind each. Members
homed there take the seats in the order they were created. The world makes the room the council's (`interiors.gd`
`council_staging()`): a seat on each numbered stool in the group `council_seats`, where the council (`scripts/council.gd`,
DECISIONS 189) sits its members, the speaker's spot in `council_speaker`, and a seat you can sit on at the owner's
stool. The council seats at most six.

## 5. See it, check it, hand it over

- `look` (API engine) or a turn ending `LOOK: view:building_<model>, view:inside_<model>, view:plot_<n>` (Claude
  Code): the scripts are built, the Nordic world baked and photographed, and the pictures come back. Add `preview`
  for a Blender render of the model alone. Look before you finish.
- The checks: the Blender build, then the world's bake, smoke test and walk probe, then the
  world tests the change touches (every test it adds or edits, and `nordic_buildings_test` and
  `mason_buildings_test` for a building; `checks.TESTS_FOR`), then the **frame budget**: the Arrival and your building's views timed at Ultra, 2560x1440, in a sandboxed window; under
  66 fps (the owner's 60 with a tenth to spare) the check fails and the change does not merge. The Arrival runs at
  about 75 fps already: keep a building to a few thousand triangles, few lights (the `Lamp_` markers and a room's own),
  no shadowed lights beyond what the room needs.
- `tests/nordic_buildings_test.gd`: add your model to `CONTRACT` (bounds, triangle budget, nodes) and `WALKS` (from
  the path onto the deck, in at the door): adding entries doesn't change what the test checked before, so it still
  merges on its own.
- The review shows `view:building_<model>` and `view:inside_<model>` (after only: before the change there is no such
  building). A building on a plot is seen from its plot's way in, the spot `view:plot_<n>` stands on before and after
  (before, the plot stands empty), so name `view:plot_<n>` in VIEWS for the pair.

## The rule that keeps the owner safe

A script under `tools/blender/mason/` runs only in the sandbox. Nobody runs one with `blender --python`, from
`tools/blender/build.sh` or "just to check": to rebuild one by hand, `tools/blender/mason.sh <name>` runs it in the same
sandbox. The `.glb` it makes is data and is safe to load.
