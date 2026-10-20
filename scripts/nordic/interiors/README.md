# The Nordic interiors

The furnished insides of the Nordic homes (ART_DIRECTION, DECISIONS 65; the owner's rule in
[`docs/reference/nordic/round2/README.md`](../../../docs/reference/nordic/round2/README.md): outside every home is
Nordic, inside each is designed around its agent's job, and whatever needn't be special stays Nordic: grey board-formed
concrete, pale oak, black steel and timber, the lamps warm pools in the overcast's cool light). They furnish the shells in [`assets/nordic/buildings/`](../../../assets/nordic/buildings/README.md).
Renders: [`docs/images/nordic/interiors/`](../../../docs/images/nordic/interiors).

| Building | Scene | What it is | Driven by |
| --- | --- | --- | --- |
| `builders_hall` | `scenes/nordic/interiors/builders_hall.tscn` | The Mason's hall, the Well (DECISIONS 193): at the door end the bar: a long oak table freestanding down its middle (the job card on it), the plan shelves and the oak partition behind them (the back of the bar behind it the store), the press where a change is committed, the plan chest with the mug and the armillary sphere; the work board in the glass; the agent screen on the end wall. Then the threshold into the well room: the world's map at 1:18, 8.6 by 6.6 m, the map being the room (`scripts/nordic/world_map.gd`, made from the world at every bake, its table baked with it; the aerial style: the world's own ground, the forest's own impostor trees, a teal sea, the fjord's face a low relief at the cliff end) in a concrete well with an oak rim at waist height under the rooflight, lying the way the world does (its fjord's face at the west end, as the real one stands behind the hall); on it, from records, a pin where each agent is, a home's windows lit while its agent is reported at work, each home's name on the rim; under the loft shelving with the studio's library; at the well's east rim the Mason's standing desk with its console, facing the map, a plan chest and a stool beside it; on the loft (up the stair at the far end) three drafting boards; the balcony out from the loft over the world's middle on a glass deck (lean on its end rail and the whole world lies below); by the glass a lounge chair and the samples of the world's materials round a plaster capital | Run events (the work board, the map's windows), jobs, the residents |
| `correspondent_post` | `scenes/nordic/interiors/correspondent_post.tscn` | The mail room (`07`): a tall wall of pale-oak pigeonholes in three bays over a cabinet, a long oak sorting table under a dome pendant with three trays IMPORTANT / LATER / PROMOTIONS, a stool, a jute rug, the library ladder; by the west glass a stamp and sorting desk, along the east wall a sideboard with archive boxes and a lamp, archive boxes and blank paper by the pigeonholes, a basket of rolled maps, plants | The mail desk's counts |
| `lodge` | `scenes/nordic/interiors/lodge.tscn` | Your living room: by the fireplace (a fire with a real fire light) a deep, soft sofa, an armchair and a leather lounge chair round a low table on a wool rug; a chair by the glass; a long oak dining table and six chairs; the kitchen (a counter on the inner wall, a block with a sink and three stools); facing the live window a dark sofa, a lounge chair, an armchair and a bookcase; in the back wing a reading corner, a long cushioned bench under the ribbon window and a low bookcase; olive trees and plants, floor and table lamps, pendants. Its **private wing**, the owner's home base (`home_wing.gd`, added as `HomeWing`, DECISIONS 103): a living room (a sofa facing the TV over an oak console, a linear fire in the concrete media wall, a lounge chair and an armchair, a record cabinet, a drinks cabinet, a linen drum pendant) and an office (a desk and desk chair facing the wall screen, an architect's lamp, built-in oak shelves, a reading chair by the glass, a bar pendant) | The live window: a camera on Builder's benches; the wing's TV and wall screen are the world browser's (`scripts/browser/screens.gd`) |
| `claude_code` | `scripts/nordic/interiors/claude_code.gd` (a script, no scene) | The Workshop, the owner's coding room (DECISIONS 273): six oak benches on black steel trestles, three on each side wall, each under a pegboard of tools with a vise, a parts tray, a stool before it facing the wall and a black steel pendant; at the west end on a polished concrete dais the foreman's walnut desk facing the door, its dark glass screen (`claude_code_screen.gd`) square to the desk chair's eye, which the screen key frames from the chair; inside the door the board of sessions (SESSIONS over six ruled rows), a tool chest opposite; over the door outside, a lantern | Nothing yet: the bench lamps, the door lamp and the board's rows wait for Claude Code's own reports (`show_sessions()`), so all are dark and blank |
| `council_hall` | `scenes/nordic/interiors/council_hall.tscn` | The owner's council (DECISIONS 191): in the round chamber the walnut round table with its marble roundel, six oak klismos chairs and the owner's walnut one at its head under the bust in the niche, the bronze ring lamp, a jute rug, the bema (a marble disc in the floor) where a speaker stands; the stone benches' seats round the chamber; west the reading room (a long oak table with books, scrolls and brass lamps, shelves on the blind wall, a lectern with an open book, an amphora); east the alcove by the glass (three klismos round a small marble table under a pendant) and the exedra (a curved stone bench round a bronze lampstand, an olive tree, an amphora); a bench and a lantern on the stoa's east end; a bronze plaque by the door with the frieze's words in English; behind the drum (DECISIONS 195) a gallery of studies off a walk along its curved back, each a member's corner furnished as its own time and place (`tools/blender/props/eras.py`): the Contrarian's (a chess endgame with Capablanca open beside it, a slate with one chalked power law, a rack of nineteen index cards), the Toolmaker's (an early home computer, a snowboard, a shop counter with a parcel, a pegboard of chalk-outlined tools, a trust gauge), the Athenian corner (a kline with a purple-bordered mattress, a trapeza, a capsa of scrolls, a krater and kylix, an oil lamp, Aristotle's specimens and scroll pigeonholes), the hearth with its lounge on the axis, Grant's headquarters (a campaign desk and camp chair, a field chest, a map board with pins, a tin lantern, a canvas screen), the Deployer's (a camp table with a field laptop and a pinned map, a wax bench, skis, a bee frame), Rockefeller's office (a roll-top desk with Ledger A, a swivel chair, the stock ticker, an iron safe, a barrister bookcase with Tarbell's History on its shelf); Nietzsche's desk under the west window with the writing ball | Nothing (it declares the council's seats, speaker's place, side-conversation places and reading place for `scripts/council.gd`, and the studies and the hearth for `scripts/council_residents.gd`) |
| `genesis_cliff_house` | `scenes/nordic/interiors/genesis_cliff_house.tscn` | A miniature classical library and hall: oak shelves of books (the props' atlas: real-looking spines and covers), leather reading chairs with candles lit between them, a navy rug with a brass compass rose, an armillary sphere and a globe; in the tall reading room, shelves to the ceiling with a ladder, a walnut table with a printed map of the Nordic world held down by a brass reading lamp and a candelabra, a lectern before the tall window, a basket of rolled maps, a brass ring of light | Nothing (it is static) |

The furniture and the things on it are the Blender props in [`assets/nordic/props/`](../../../assets/nordic/props/README.md)
(made by `tools/blender/props/`), merged into each room's mesh a surface per material (`InteriorMesh.prop()`, placed by
`Kit.place_prop()`, which also takes each solid prop's collider box); a soft warm light (`PropLight_<n>`, never
shadowed, fading with distance) hangs at the `Marker_Light` of each lamp and candle (`Kit.prop_lights()`). Books on the
shelves (`books.gd`) show the props' paper atlas. What only needs to be part of a room (the hall's benches and shelving,
the pigeonholes, the shelves of the cliff house's library, the fire) is still drawn here.

## The light

The references keep the rooms' materials honest (grey concrete, pale oak, black steel and charcoal textiles) and the
warmth in the lamps, as pools, not a filter over everything (`interior_kit.gd`):

- **Colours:** lamps, pendants and the props' lamps `Kit.WARM` (about 3000 K on screen), ceiling lights and the shell's
  light slots `Kit.NEUTRAL` (a warm white, about 3400 K: `Kit.dress_shell()` gives the slots' emission that white), what
  lights for a reason the server reported (Builder's pads and task lamps, the mail room's trays) `Kit.AMBER`, candles
  and fire warmer still.
- **The sky through the glass:** `Kit.window_fill()`, wide, soft, cool spots from just inside each glass wall, unshadowed.
  In Ultra the global illumination (SDFGI) ignores the environment's ambient fill, so the cool side of a room is a
  real light there; in Fast it adds to the ambient.
- **The building's own lights:** the bake hangs a warm `InteriorLight_*` at every `Lamp_` marker
  (`scripts/nordic/buildings.gd`; they make the windows glow from afar, where the rooms' own lights have faded out).
  `Kit.building_lights()` makes them each room's soft neutral fill (their `authored_energy`, which
  `scripts/nordic/light.gd` scales by the light's `windows` share, so a change of light keeps them).
- **Bounce:** `Kit.LAMP_BOUNCE`: lamps carry 0.55 of their light into the global illumination's bounce, so a warm lamp
  bounced between an oak floor and an oak ceiling does not turn a room orange; the sky's light bounces in full.
- **Reflections and indoor ambient:** `Kit.reflections()`, a box-projected probe per room captured once, so floors,
  glass and brass reflect the room rather than the open sky (Fast has no screen-space reflections; in Ultra they lie
  over it); without global illumination it also gives the room an indoor ambient (`Kit.INDOOR_AMBIENT`, a fraction of
  the open sky's), switched with the quality by `indoor_ambient.gd`.
- **Glass:** `Kit.dress_shell()` takes the sun's direct highlight off the shell's glass (the overcast sun is broad, and
  on a pane that smooth it showed as a large white disc through every glass wall); its reflections stay. It is less
  opaque than the bare shell's (`Kit.GLASS_ALPHA`), so a lit room glows through it from the deck.
- **Strength in each light** (LOOK_PLAYBOOK action 1, DECISIONS 90): a lit room is the brightest, warmest thing in the
  frame, about a stop over the concrete beside it in the overcast and two to three at dusk. `Kit.room_light()` marks
  each room light's kind ("lamps": lamps, pendants, downlights, the props' lamps; "sky": `window_fill()`), and
  `scripts/nordic/light.gd` sets it to the light's `rooms` share of that kind (stronger lamps, a weaker sky through the
  glass at dusk); the probe's indoor ambient is the sky's part plus the lamps' bounce (`Kit.LAMP_FILL`, a warm grey),
  each at its share. Builder's pads, task lamps and the mail trays (`Kit.AMBER`) and the fire keep their own energy.
- The rooms' ceiling lights are `RoomLight_<n>`, not `LampLight` (the outdoor lamps' prefix, which
  `scripts/nordic/light.gd` dims by day).

## The pattern

**One scene per interior, instanced as a child of its building at the building's origin, beside the shell.** Each
scene is a `Node3D` with its script (`scripts/nordic/interiors/<building>.gd`); in `_ready()` the script finds its
shell (its sibling `Model`, as the world places buildings at `Environment/Buildings/<Name>/Model`, or its parent),
reads the shell's markers (`Lamp_*`, `Marker_ModelPlinth`, `Marker_Fire`, the lodge's `WindowScreen`; constants from
the Blender scripts stand in when it is alone) and builds its furniture as merged meshes: one surface per material
(`interior_mesh.gd`), no `MultiMesh`, a few draw calls a room. A warm light hangs at every `Lamp_*` marker (interiors
are warmer than outside), each fading out beyond 45 m so far homes cost nothing. Furniture has box colliders, and a
player walks in past it (the test walks each).

Interiors are **runtime nodes**: their scripts listen to the Agora server, so they are never baked into a saved
world (baked scenes carry no scripts). The world adds them after it loads:

```gdscript
const NordicInteriors = preload("res://scripts/nordic/interiors/interiors.gd")
var interiors := NordicInteriors.new()
interiors.name = "Interiors"
add_child(interiors)
interiors.setup(self)   # self: scripts/world.gd (its `sidecar` and `player`), with $Environment/Buildings/<Name>
```

`interiors.gd` instances each interior whose building the world has (`Lodge`, `BuildersHall`, `CorrespondentPost`,
`GenesisCliffHouse`, the names `scripts/nordic/buildings.gd` gives them), calls `bind(sidecar)` on the live ones,
gives the lodge the player as its `viewer` and points its window at Builder's hall (`watch(hall)`).

## Real data only

- **Builder's hall**: on the map table a home's windows glow only while `WorkSigns.status()` says its agent is busy
  (offline: none), a grant piece shows only while the world shows it, and the pins stand where the residents' bodies
  are. The work board (`work_board.gd`) says what the hall is working on, from the run's record. Nothing else in the
  hall lights for work: the instruments, machines and parts on the benches are static props, their screens dark glass,
  none with a light or a glow of its own.
- **The mail room** listens to `sidecar.mail_changed` and `state_changed` and reads only `status` and `counts` (the
  report `scripts/ui/pages/mail.gd` draws; `sidecar/agora_sidecar/mail.py` `snapshot()`): one lit pigeonhole per
  message in its category's bay (up to the bay's 128 cells), a card stack in its tray, the tray lit while it holds any,
  and the count engraved small on the tray. No sender, subject or any mail text ever reaches the room. The room's other
  things (the desk, the boxes, the blank paper) stay out of the pigeonholes and the trays, so nothing but the counts
  fills them. As the Mail
  tab: dark and empty with no desk, Gmail not set up, no password, `mail.read` off or an inbox never read; while the
  server is offline the stacks stay as last seen and nothing is lit; the offline test model's made-up mailbox shows
  its counts with a card on the table saying "Sample mailbox from the offline test model".
- **The lodge's live window** is a `SubViewport` (640 x 384, 5:3 like the 3 x 1.8 m screen) whose camera's picture is
  the `WindowScreen`'s material (`material_override`, unshaded). It renders only while the `viewer` is in or near the
  lodge (its floor plan, deck and a few metres round); otherwise it is off and keeps its last picture. It renders in
  the world's light without global illumination, screen-space reflections or volumetric fog (`window_environment()`). `watch(node)`
  points it at a node with `window_view()` (the Mason's studio: a view over the map table to the drafting boards on the loft) or
  at any node; `set_window_view(transform, fov)` sets it outright. It shows what is really there, nothing more.

## Previews, tests and renders

- `scripts/nordic/interiors/preview.gd` stands an interior on its shell alone (with the bake's `InteriorLight_*`), a
  stand-in outside, the world's own light (`scripts/nordic/light.gd`: "overcast" as the game opens, or "dusk"; at
  "fast" or "ultra" as `scripts/nordic/quality.gd`'s presets, the viewport's anti-aliasing and scale included) and an Agora
  server connection that never connects; tests and renders feed it the server's own messages through `sidecar.handle()`, the path real ones take
  (`test_run()`, `test_mail()` make them; they are test feeds, never shown as real).
- `scenes/nordic/interiors/previews/<building>.tscn` opens one in the editor (its `feed` export: none, run or mail;
  the lodge's stands Builder's hall across the water so its window has something to show).
- `tests/nordic_interiors_test.gd` (in `tools/run_tests.sh`): each interior on its shell, a light at every `Lamp_`
  marker, no MultiMesh, within its triangle budget (the hall's 110,000), walkable; its glass without a sun's
  highlight, the building's lights as its fill, its reflections and the sky's light; furnished with the props it is
  meant to have, merged, a light at each lamp and candle, books on the atlas, no prop glowing in Builder's hall and
  none in the pigeonholes; nothing in the hall glowing or lit for work with no run; the mail room's lights
  following the counts and its honest states; the lodge's window rendering only while the viewer is near; and
  `interiors.gd` furnishing a world laid out as the bake lays it out.
- `tools/previews/nordic_interiors_shot.gd` (a real window) renders the views in `docs/images/nordic/interiors/`
  at 1920 x 1080, JPEGs of at most 400 KB, with a caption burned in on every one that shows a test feed or sample
  data, and prints each view's draw calls, triangles and GPU time.
